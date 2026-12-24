"""Share the same small ray decoder across density volumes. CUDA training, fp32 export."""
import json
import time
import torch
from torch import nn
import torch.nn.functional as F
import cloud_rays as c

D, dev, original = c.D, c.DEVICE, c.DENSITY
CONFIGS = {4: (12, 8), 8: (16, 12)}
H = (torch.arange(48, device=dev) + .5) / 48
A = torch.tensor([.17,.25,.38], device=dev)
B = torch.tensor([.34,.39,.46], device=dev)
L = torch.tensor([.68,.57,.41], device=dev)

def now():
    torch.cuda.synchronize()
    return time.perf_counter()

def volume(seed, kind="train"):
    gen = torch.Generator(device=dev).manual_seed(seed)
    def rnd(*shape):
        return torch.rand(*shape, device=dev, generator=gen)
    z,y,x = torch.meshgrid(*[torch.linspace(-1,1,n,device=dev) for n in [192,48,256]], indexing='ij')
    def noise(r):
        v=rnd(1,1,3*r,r+2,4*r)
        return F.interpolate(v, size=(192,48,256), mode="trilinear",align_corners=False)[0,0]-.5
    n = sum(a*noise(r) for r,a in zip([2,4,9,18,34],[.54,.45,.27,.16,.09]))
    if kind=="bands":
        s = torch.cos(16*(.82*z+.32*x+.1*torch.sin(6*x)))
        profile = .18 + .24*s - 1.38*(y-.08*torch.sin(8*z))**2
    elif kind=="ring":
        r = (((x+.21)*1.29)**2+((z-.28)*.96)**2).sqrt()
        profile = .5 - 11*(r-.45)**2 - 1.13*(y-.18*torch.sin(8*x))**2
    else:
        a=rnd(14,6)
        profile=torch.full_like(x,-2.)
        for u in a:
            dist=((x-1.9*(u[0]-.5))/(.15+.49*u[3]))**2 + ((y-.76*(u[1]-.5))/(.32+.62*u[4]))**2 + ((z-1.9*(u[2]-.5))/(.17+.45*u[5]))**2
            profile=profile.maximum(.58-.56*dist)
    edge = torch.maximum(x.abs(),z.abs()).maximum(y.abs())
    field = ((profile+n*(.8+rnd(1)*1.25))*(.6+1.6*rnd(1))).clamp(0,1)
    return ((field*((1-edge)*12).clamp(0,1)*255).round()/255)[None,None]

@torch.no_grad()
def features(rays):
    mid,slope=c.coords(rays)
    xz=mid[:,None]+slope[:,None]*(H[None,:,None]-.5)
    p=torch.stack([xz[:,:,0],H.expand(len(mid),-1),xz[:,:,1]],dim=2)
    d=c.sample(p)
    d=torch.where(d>.002,d,0.)
    dl=(rays[:,5:8]/c.SIZE)[:,None]
    light=torch.exp(-.18*(3*c.sample(p+1.8*dl)+4*c.sample(p+5.2*dl)+7*c.sample(p+11*dl)))
    return torch.stack([d,d*light],2).view(len(mid),16,3,2).mean(2)

def prepare(z,dirs,k):
    z=z.view(-1,2*k,8//k,2).mean(2)
    z=(z*255).round()/255
    d,s=z.unbind(2)
    density=d.mean(1)
    total=d.sum(1).clamp_min(1.e-5)
    height=(d*((torch.arange(2*k,device=dev)+.5)/(2*k))).sum(1)/total
    direct=s.sum(1)/total
    vy=dirs[:,1]
    mu=(dirs[:,:3]*dirs[:,3:]).sum(1)
    aux=torch.stack([vy,vy.sqrt(),mu,dirs[:,4],density,s.mean(1),direct,height],1)
    phase=.22*(-mu).clamp_min(0)**3
    prior=A+B*height[:,None]+L*direct[:,None]+phase[:,None]
    return torch.cat([z.flatten(1),aux,prior],1)

def decode(net,x):
    # Optical thickness is additive. The residual models early termination
    # and the relative contribution of near and far illuminated layers.
    v=net(x[:,:-3]) if net is not None else torch.zeros(len(x),4,device=dev)
    d=x[:,-7:-6]
    tau=(3.6*d+.35*d*v[:,3:4]).clamp_min(0.)
    alpha=1-torch.exp(-tau/x[:,-11:-10])
    color=(x[:,-3:]+v[:,:3]).clamp(0,1.5)
    return torch.cat([color*alpha,alpha],1)

def score(rgb,gt):
    err=(rgb-gt).abs()
    return dict(rgb=err[:,:3].mean().item(), t=err[:,3].mean().item(),
                t95=torch.quantile(err[:,3],.95).item())

def export(net,name):
    blocks=[]
    for layer in net[::2]:
        weights=torch.cat([layer.weight,layer.bias[:,None]],1)
        blocks.append(weights.reshape(-1,4,weights.size(1)).transpose(1,2).flatten())
    blob=torch.cat(blocks).detach().cpu().numpy().astype('<f4')
    blob.tofile(D/(name+'_net.bin'))
    return blob.nbytes

def main():
    torch.manual_seed(726)
    torch.set_float32_matmul_precision('high')
    n=32768
    start=now()
    train=[]
    for i in range(16):
        c.DENSITY=volume(i+1300)
        for _ in range(6):
            rays=c.random_rays(n)
            out=c.teacher(rays)
            train.append(torch.cat([features(rays).flatten(1),rays[:,2:],out],1))
        if i%4==3: print('Training volumes',i+1,'time',round(now()-start,2),flush=True)
    data=torch.cat(train)
    train.clear()
    build_time=now()-start
    tests={}
    for i,key in enumerate(['original','bands','ring']):
        c.DENSITY=original if i==0 else volume(3200+i,key)
        if i: (c.DENSITY*255).round().byte().cpu().numpy().tofile(D/('clouds_'+key+'.bin'))
        rays=c.random_rays(65536)
        tests[key]=(features(rays),rays[:,2:],c.teacher(rays),c.teacher(rays,24))
    c.DENSITY=original
    for k,(w,h) in CONFIGS.items():
        name='transfer'+str(k)
        net=nn.Sequential(nn.Linear(4*k+8,w),nn.ReLU(),nn.Linear(w,h),nn.ReLU(),nn.Linear(h,4)).to(dev)
        optim=torch.optim.Adam(net.parameters(),lr=.004,fused=True)
        steps=7000
        scheduler=torch.optim.lr_scheduler.CosineAnnealingLR(optim,steps,eta_min=.00015)
        t0=now()
        x=prepare(data[:,:32],data[:,32:38],k)
        for it in range(steps):
            ids=torch.randint(len(x),(8192,),device=dev)
            err=decode(net,x[ids])-data[ids,38:]
            loss=(err.square()+1.e-6).sqrt().mean()
            optim.zero_grad(set_to_none=True)
            loss.backward()
            optim.step()
            scheduler.step()
            if it%1750==0: print(k,it,'loss',loss.item(),flush=True)
        stats=dict(config=[k,w,h],train_volumes=16,ray_count=len(x),teacher_seconds=build_time,
                   train_seconds=now()-t0,steps=steps,weight_bytes=export(net,name),tests={})
        torch.set_float32_matmul_precision("highest")
        with torch.no_grad():
            for key,(z,dirs,gt,ref) in tests.items():
                inputs=prepare(z,dirs,k)
                pred=decode(net,inputs)
                valid=gt[:,3]>.02
                assert pred.isfinite().all() and valid.any()
                stats['tests'][key]=dict(count=int(valid.sum()),march24=score(ref[valid],gt[valid]),
                    prior=score(decode(None,inputs)[valid],gt[valid]),net=score(pred[valid],gt[valid]))
                if key=='original':
                    probe=torch.cat([inputs[:,:4*k],dirs,torch.zeros(len(dirs),2,device=dev),pred],1)[valid][:8192]
                    assert len(probe)==8192
                    probe.cpu().numpy().astype('<f4').tofile(D/(name+'_probe.bin'))
        torch.set_float32_matmul_precision("high")
        (D/(name+'.json')).write_text(json.dumps(stats,indent=2))
        print(name,stats['train_seconds'],stats['tests']['original'],flush=True)

if __name__=='__main__':
    main()
