"""Learn per-voxel directional occlusion against DDA soft sun targets."""
import argparse, json, time, math
from pathlib import Path
import numpy as np
import torch
from torch import nn

D=Path(__file__).resolve().parents[1]/"data"
p=argparse.ArgumentParser()
p.add_argument('--steps',type=int,default=12000)
p.add_argument('--batch',type=int,default=16384)
args=p.parse_args()
torch.manual_seed(54)
dev='cuda' if torch.cuda.is_available() else 'cpu'
def sync():
    if dev=='cuda': torch.cuda.synchronize()
def load(name,width):
    return torch.from_numpy(np.fromfile(D/(name+'.bin'),'<f4').reshape(-1,width)).to(dev)
meta=json.loads((D/'scene.json').read_text())
n,v,t,k=[meta[s] for s in ['faces','voxel_count','train','directions']]
f=load('faces',8)
suns=load('direct_suns',4)[:,:3]
sun9=torch.cat([suns,torch.sin(math.pi*suns),torch.cos(math.pi*suns)],1)
target=load('direct_reference',n)
normal=torch.tensor([[1,0,0],[-1,0,0],[0,1,0],[0,-1,0],[0,0,1],[0,0,-1]],device=dev,dtype=torch.float32)
nid=f[:,7].long()
idx=f[:,3].long()
tr=torch.cat([torch.arange(t),torch.arange(k,len(suns))]).to(dev)
assert target.shape==(len(suns),n) and torch.cdist(suns[tr],suns[t:k]).min()>.001
# Interpolate the finite sun's unobstructed cosine response near grazing incidence.
d=suns@normal.T
unblocked=(.5*(d+torch.sqrt(d*d+.0016))-.001).clamp(0,1)
code=nn.Parameter(torch.randn((v,16),device=dev)*.05)
net=nn.Sequential(nn.Linear(28,48),nn.ReLU(),nn.Linear(48,32),nn.ReLU(),nn.Linear(32,1)).to(dev)
optim=torch.optim.Adam([{'params':[code],'lr':.018},{'params':net.parameters(),'lr':.004}],fused=dev=='cuda')
def forward(ids,ls,table):
    side=nid[ids]
    x=torch.cat([table[idx[ids]],normal[side],sun9[ls]],dim=1)
    return net(x).squeeze(1),unblocked[ls,side]
if dev=='cuda':
    torch.cuda.reset_peak_memory_stats()
sync()
start=time.perf_counter()
print('direct training',dev,len(tr),'directions',n,'faces',v,'voxels',flush=True)
for s in range(args.steps):
    rate=.035+.965*.5*(1+math.cos(math.pi*s/args.steps))
    optim.param_groups[0]['lr']=.018*rate
    optim.param_groups[1]['lr']=.004*rate
    ids=torch.randint(n,(args.batch,),device=dev)
    ls=tr[torch.randint(len(tr),(args.batch,),device=dev)]
    y=target[ls,ids]
    logits,c=forward(ids,ls,code)
    # BCE prevents the decoder from getting stuck in fully lit/shadowed regions.
    vis=(y/c.clamp_min(.025)).clamp(0,1)
    mse=(logits.sigmoid()*c-y).square().mean()
    loss=mse+.22*(nn.functional.binary_cross_entropy_with_logits(logits,vis,reduction='none')*c).mean()
    optim.zero_grad(set_to_none=True)
    loss.backward()
    optim.step()
    if s==0 or (s+1)%1000==0:
        sync()
        print(s+1,'batch RMSE',round(mse.item()**.5,6),'seconds',round(time.perf_counter()-start,2),flush=True)
sync()
training=time.perf_counter()-start
peak=torch.cuda.max_memory_allocated() if dev=='cuda' else None
with torch.no_grad():
    packed=torch.cat([torch.cat([l.weight,l.bias[:,None]],1).flatten() for l in net if isinstance(l,nn.Linear)])
    assert packed.numel()==2993
    quant=code.half().float()
    # Evaluate all 72 original directions after 16-bit feature quantization.
    ids=torch.arange(n,device=dev)
    out=[]
    for j in range(k):
        logit,c=forward(ids,torch.full_like(ids,j),quant)
        out.append(logit.sigmoid()*c)
    pred=torch.stack(out)
    diff=pred-target[:k]
    test=diff[t:k]
    ref=target[t:k]
    incidence=unblocked[t:k,nid]
    active=incidence>.10
    true_visible=ref[active]>.5*incidence[active]
    pred_visible=pred[t:k][active]>.5*incidence[active]
    gi_ref=load('reference',4).reshape(k,n,4)
    gi_est=load('predictions',4).reshape(k,n,4)
    full=gi_est[:,:,:3]-gi_ref[:,:,:3]+diff[:,:,None]*torch.tensor([1.70,1.41,1.04],device=dev)
    def scores(x):
        return dict(mae=x.abs().mean().item(),rmse=x.square().mean().sqrt().item(),
                    p95=torch.quantile(x.abs().flatten(),.95).item())
    stats=dict(seconds=training,peak_allocated_bytes=peak,train_directions=len(tr),steps=args.steps,batch=args.batch,
        feature_bytes=v*32,decoder_bytes=packed.numel()*4,held_out=scores(test),original_train=scores(diff[:t]),
        cosine_only=scores(incidence-ref),held_out_lit_side=scores(test[active]),
        shadow_class_accuracy=(pred_visible==true_visible).float().mean().item(),
        lit_fraction=true_visible.float().mean().item(),
        fully_occluded_light_leak=pred[t:k][active & (ref<.0001)].mean().item(),
        total=scores(full[t:k]),per_angle=[scores(e) for e in diff])
    assert torch.isfinite(pred).all() and stats['held_out']['rmse']<stats['cosine_only']['rmse']
    code.cpu().numpy().astype('<f2').tofile(D/'direct_features.bin')
    packed.cpu().numpy().astype('<f4').tofile(D/'direct_weights.bin')
    pred.cpu().numpy().astype('<f4').tofile(D/'direct_predictions.bin')
    (D/'direct_stats.json').write_text(json.dumps(stats,indent=2))
    print(json.dumps({k:v for k,v in stats.items() if k!='per_angle'},indent=2))
