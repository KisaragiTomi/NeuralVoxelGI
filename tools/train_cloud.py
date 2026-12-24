"""Fit one complete ray -> premultiplied RGB + transmittance function per preset."""
import argparse, math, time, json
import numpy as np
import torch
from torch import nn
import torch.nn.functional as F
from cloud_rays import D,DEVICE,DENSITY,coords,teacher,random_rays,dataset,unit,ROOT

# planes, width, height, first and second hidden layer
CONFIGS={'compact':(16,192,144,12,8),'fine':(24,176,132,16,12)}

class RayModel(nn.Module):
    def __init__(self,cfg):
        super().__init__()
        layers,w,h,a,b=cfg
        self.register_buffer('heights',((torch.arange(layers,device=DEVICE)+.5)/layers-.5)[:,None,None])
        # Start with two per-slab moments. Both channels are then learned jointly with the MLP.
        r=DENSITY[0,0].permute(1,0,2).reshape(layers,-1,192,256)
        dy=torch.linspace(-1,1,r.shape[1],device=DEVICE)[None,:,None,None]
        z=torch.stack([r.mean(1),(r*dy).mean(1)],1)
        z=F.interpolate(z,(h,w),mode='bilinear',align_corners=False)
        self.register_buffer('mask',(F.max_pool2d(z[:,:1],5,1,2)>0).float())
        self.mask[:,:,[0,-1],:]=0
        self.mask[:,:,:,[0,-1]]=0
        self.register_buffer('seed',z.clone())
        self.z=nn.Parameter(z)
        self.mlp=nn.Sequential(nn.Linear(2*layers+8,a),nn.ReLU(),nn.Linear(a,b),nn.ReLU(),nn.Linear(b,4)).to(DEVICE)
        with torch.no_grad():
            self.mlp[-1].bias.copy_(torch.tensor([.83,.865,.936,0.],device=DEVICE))
            self.mlp[-1].weight.mul_(.15)
    def forward(self,rays,fp16=False):
        mid,slope=coords(rays)
        v,l=rays[:,2:5],rays[:,5:8]
        uv=(mid[None]+slope[None]*self.heights)*2-1
        z=self.z*self.mask
        if fp16: z=z.half().float()
        x=F.grid_sample(z,uv[:,:,None,:],align_corners=False,padding_mode='border').squeeze(-1).flatten(0,1).T
        mu=(v*l).sum(1,keepdim=True)
        features=torch.cat((x,v,l,mu,v[:,1:2].sqrt()),1)
        y=self.mlp(features)
        # Residual output layer. One linear skip through the first feature channel.
        tau=3.6*x[:,::2].mean(1,keepdim=True)+.35*y[:,3:]
        a=1-torch.exp(-F.relu(tau)/v[:,1:2].clamp_min(.04))
        color=y[:,:3].clamp(0,1.5)*a
        return torch.cat((color,a),1),tau
    def export(self,name):
        z=(self.z*self.mask).detach().permute(0,2,3,1).cpu().numpy().astype('<f2')
        # Pad border for bilinear filtering when packing all planes into one atlas.
        z=np.pad(z,((0,0),(1,1),(1,1),(0,0)),mode='edge')
        z.tofile(D/(name+'_atlas.bin'))
        # Store weights grouped by 4 output channels followed by a bias vector.
        packed=[]
        for l in self.mlp:
            if not isinstance(l,nn.Linear): continue
            t=torch.cat([l.weight,l.bias[:,None]],1).detach()
            packed.append(t.view(-1,4,t.size(1)).transpose(1,2).contiguous().flatten())
        weights=torch.cat(packed).cpu().numpy().astype('<f4')
        weights.tofile(D/(name+'_net.bin'))
        return dict(atlas_bytes=z.nbytes,weight_bytes=weights.nbytes)
def score(output,ref):
    delta=output-ref
    mask=ref[:,3]>.02
    def metric(x):
        return {'mae':x.abs().mean().item(),'rmse':x.square().mean().sqrt().item(),
                'p95':torch.quantile(x.abs().flatten(),.95).item()}
    return dict(premul=metric(delta[mask,:3]),transmittance=metric(delta[mask,3]),all=metric(delta),
                empty_alpha=output[ref[:,3]<.001,3].mean().item())

def train(name,data,tests,opt):
    torch.manual_seed(126)
    cfg=CONFIGS[name]
    model=RayModel(cfg)
    optim=torch.optim.Adam([dict(params=[model.z],lr=.003),dict(params=model.mlp.parameters(),lr=.003)],fused=True)
    torch.cuda.reset_peak_memory_stats()
    torch.cuda.synchronize()
    start=time.perf_counter()
    curve=[]
    for it in range(opt.steps):
        rate=.02+.98*.5*(1+math.cos(math.pi*it/opt.steps))
        optim.param_groups[0]['lr']=.00125*rate
        optim.param_groups[1]['lr']=.003*rate
        batch=data[torch.randint(len(data),(opt.batch,),device=DEVICE)]
        pred,tau=model(batch[:,:8])
        delta=pred-batch[:,8:]
        # Penalize alpha separately to preserve transmission over different backgrounds.
        err=delta.square()+.025*delta.abs()
        loss=err.mean()+err[:,3].mean()+.015*(F.relu(-tau).square()).mean()
        loss=loss+.0002*(model.z-model.seed).square().mean()
        optim.zero_grad(set_to_none=True)
        loss.backward()
        optim.step()
        if it==0 or (it+1)%1000==0 or it+1==opt.steps:
            torch.cuda.synchronize()
            record=[it+1,round(delta.square().mean().sqrt().item(),6),round(time.perf_counter()-start,3)]
            print(name,record,flush=True)
            curve.append(record)
    torch.cuda.synchronize()
    dur=time.perf_counter()-start
    stats=dict(config=cfg,steps=opt.steps,batch=opt.batch,train_seconds=dur,peak_bytes=torch.cuda.max_memory_allocated(),
               curve=curve,**model.export('ray_'+name))
    with torch.no_grad():
        for case,(rays,ref,low) in tests.items():
            pred=model(rays,True)[0]
            assert torch.isfinite(pred).all()
            stats[case]=score(pred,ref)
            print(name,case,stats[case],flush=True)
        rays=tests['random'][0][:8192]
        torch.cat([rays,model(rays,True)[0]],1).cpu().numpy().astype('<f4').tofile(D/('ray_'+name+'_probe.bin'))
    (D/('ray_'+name+'.json')).write_text(json.dumps(stats,indent=2))
    return stats

if __name__=='__main__':
    ap=argparse.ArgumentParser()
    ap.add_argument('--steps',type=int,default=13000)
    ap.add_argument('--batch',type=int,default=8192)
    ap.add_argument('--chunks',type=int,default=192)
    ap.add_argument('--model',choices=['both',*CONFIGS],default='both')
    opt=ap.parse_args()
    torch.manual_seed(78)
    data,secs=dataset(opt.chunks)
    print('teacher time',secs,flush=True)
    tests={}
    baseline={}
    torch.manual_seed(6301)
    for case in ['random','default','grazing','overhead']:
        rays=random_rays(32768)
        if case!='random':
            yaw,pitch,az,elev={'default':(.46,.53,45,53),'grazing':(-1.1,.16,105,25),
                               'overhead':(1.44,1.14,315,25)}[case]
            view=unit(torch.tensor(yaw),torch.tensor(pitch)).to(DEVICE)
            sun=unit(torch.tensor(math.radians(az)),torch.tensor(math.radians(elev))).to(DEVICE)
            rays[:,:2]=torch.rand_like(rays[:,:2])
            rays[:,2:5]=view
            rays[:,5:]=sun
        ref=teacher(rays)
        low=teacher(rays,24)
        tests[case]=(rays,ref,low)
        baseline[case]=score(low,ref)
    (D/'ray_teacher.json').write_text(json.dumps(dict(rays=len(data),teacher_seconds=secs,baseline=baseline),indent=2))
    for name in (CONFIGS if opt.model=='both' else [opt.model]):
        train(name,data,tests,opt)
