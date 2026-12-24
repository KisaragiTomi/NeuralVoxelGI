"""Learn one shared irradiance decoder and a table of sparse voxel codes."""
import argparse, json, math, time
from pathlib import Path
import numpy as np
import torch
from torch import nn

D = Path(__file__).resolve().parents[1]/'data'
args = argparse.ArgumentParser()
args.add_argument('--steps',type=int,default=5000)
args.add_argument('--batch',type=int,default=16384)
args.add_argument('--seed',type=int,default=71)
args.add_argument('--dims',type=int,default=16,choices=(4,8,16,32))
args.add_argument('--study',action='store_true',help='Write metrics only. Preserve the playable model.')
opt=args.parse_args()
if opt.dims!=16 and not opt.study: args.error('The live shader expects 16 channels. Use --study for other sizes.')
assert opt.steps>0 and opt.batch>0
torch.manual_seed(opt.seed)
cuda=torch.cuda.is_available()
device='cuda' if cuda else 'cpu'
def sync():
    if cuda: torch.cuda.synchronize()
def read(name,cols):
    return torch.from_numpy(np.fromfile(D/(name+'.bin'),'<f4').reshape(-1,cols)).to(device)
m=json.loads((D/'scene.json').read_text())
N,K,V,T=(int(m[key]) for key in ('faces','directions','voxel_count','train'))
faces=read('faces',8)
ref=read('reference',4).reshape(K,N,4)[:,:,:3].contiguous()
sun=read('suns',4)[:,:3]
assert torch.isfinite(ref).all() and ref.std()>.01 and 0<T<K
directions=torch.tensor([[1,0,0],[-1,0,0],[0,1,0],[0,-1,0],[0,0,1],[0,0,-1]],device=device,dtype=torch.float)
normal=directions[faces[:,7].long()]
row=faces[:,3].long()
assert row.min()==0 and row.max()==V-1 and len(faces)==N
# All voxels share these layers. Only the indexed parameter rows are scene-specific.
code=nn.Parameter(torch.empty(V,opt.dims,device=device).normal_(0,.035))
net=nn.Sequential(nn.Linear(opt.dims+6,32),nn.ReLU(),nn.Linear(32,32),nn.ReLU(),nn.Linear(32,3)).to(device)
optimizer=torch.optim.Adam([{'params':[code],'lr':.016},{'params':net.parameters(),'lr':.004}],fused=cuda)
scale=3.0
def train_step():
    i=torch.randint(N,(opt.batch,),device=device)
    j=torch.randint(T,(opt.batch,),device=device)
    pred=net(torch.cat([code[row[i]],normal[i],sun[j]],1))
    err=pred-ref[j,i]*scale
    loss=(err**2).mean()
    optimizer.zero_grad(set_to_none=True)
    loss.backward()
    optimizer.step()
    return loss.detach()
if cuda: torch.cuda.reset_peak_memory_stats()
print(f"device={device} samples={N*T} held_out={N*(K-T)} voxels={V} features={opt.dims} steps={opt.steps} batch={opt.batch}",flush=True)
sync()
start=time.perf_counter()
curve=[]
for step in range(opt.steps):
    fraction=step/opt.steps
    factor=.035+.965*.5*(1+math.cos(math.pi*fraction))
    optimizer.param_groups[0]['lr']=factor*.016
    optimizer.param_groups[1]['lr']=factor*.004
    loss=train_step()
    if step==0 or (step+1)%500==0 or step+1==opt.steps:
        sync()
        secs=time.perf_counter()-start
        curve.append([step+1,math.sqrt(loss.item())/scale,secs])
        print(f"{step+1:5d} mini-batch RMSE {curve[-1][1]:.5f} time {secs:.2f}s",flush=True)
sync()
elapsed=time.perf_counter()-start
peak=torch.cuda.max_memory_allocated() if cuda else None
with torch.no_grad():
    # Fold output normalization into the final weights. Export row-major per-neuron [w..., b].
    net[-1].weight.div_(scale)
    net[-1].bias.div_(scale)
    packed=torch.cat([torch.cat([a.weight,a.bias[:,None]],1).flatten() for a in net if isinstance(a,nn.Linear)])
    assert packed.numel()==1891+32*(opt.dims-16)
    def infer(features):
        x=torch.cat([features[row],normal],1)
        return torch.stack([net(torch.cat([x,s.expand(N,-1)],1)).clamp_min(0) for s in sun])
    pred=infer(code.half().float())
    def metrics(err):
        rmse=err.square().mean().sqrt().item()
        return dict(mae=err.abs().mean().item(),rmse=rmse,psnr_unit=-20*math.log10(max(rmse,1e-10)),
                    p95_abs=torch.quantile(err.abs().flatten(),.95).item())
    scores=[metrics(p-t) for p,t in zip(pred,ref)]
    err=pred-ref
    stats=dict(device=torch.cuda.get_device_name() if cuda else 'cpu',torch=torch.__version__,args=vars(opt),
        train_seconds=elapsed,peak_allocated_bytes=peak,feature_bytes=V*opt.dims*2,decoder_bytes=packed.numel()*4,
        train=metrics(err[:T]),held_out=metrics(err[T:]),mean_baseline=metrics(ref[:T].mean(0)-ref[T:]),
        shuffled_codes=metrics(infer(code.roll(1,0))[T:]-ref[T:]),fp16_max_effect=(infer(code)-pred).abs().max().item(),
        per_angle=scores,curve=curve)
    assert torch.isfinite(pred).all()
    if opt.study:
        (D/f'study_{opt.dims}.json').write_text(json.dumps(stats,indent=2))
    else:
        packed.cpu().numpy().astype('<f4').tofile(D/'weights.bin')
        code.half().cpu().numpy().astype('<f2').tofile(D/'features.bin')
        torch.nn.functional.pad(pred,(0,1)).cpu().numpy().astype('<f4').tofile(D/'predictions.bin')
        (D/'stats.json').write_text(json.dumps(stats,indent=2))
    print(json.dumps({k:v for k,v in stats.items() if k not in ('per_angle','curve')},indent=2))
