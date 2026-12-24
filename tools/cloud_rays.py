"""Random orthographic rays and a numerical teacher matching clouds.gdshader."""
from pathlib import Path
import torch
import torch.nn.functional as F
import numpy as np
import math, time

ROOT=Path(__file__).resolve().parents[1]
D=ROOT/'data'
DEVICE='cuda'
SIZE=torch.tensor([144.,24.,108.],device=DEVICE)
DENSITY=torch.as_tensor(np.fromfile(D/'clouds.bin',dtype='u1').reshape(192,48,256),device=DEVICE).float()[None,None]/255.
CLOUD_CENTERS=torch.tensor([[-37,22],[42,1],[-13,-29],[2,43],[47,33]],device=DEVICE,dtype=torch.float32)
def unit(azimuth,elevation):
    c=elevation.cos()
    return torch.stack([c*azimuth.sin(),elevation.sin(),c*azimuth.cos()],-1)

def random_rays(count):
    def rnd(): return torch.rand(count,device=DEVICE)
    # Test poses are fixed, training pose and lighting are sampled continuously.
    pitch=.08+1.42*rnd()
    view=unit(math.tau*rnd(),pitch)
    sun=unit(math.tau*rnd(),math.pi/180*(18+56*rnd()))
    xz=torch.rand(count,2,device=DEVICE)
    sub=count//2
    center=CLOUD_CENTERS[torch.randint(5,(sub,),device=DEVICE)]
    xz[:sub]=.5+(center+torch.randn_like(center)*torch.tensor([13.,8.],device=DEVICE))/SIZE[::2]
    xz=xz.clamp(.0001,.9999)
    slope=view[:,::2]/view[:,1:2]*(SIZE[1]/SIZE[::2])
    mid=xz+(rnd()[:,None]-.5)*slope
    return torch.cat([mid,view,sun],1)

def coords(rays):
    mid=rays[:,:2]
    v=rays[:,2:5]
    slope=v[:,::2]/v[:,1:2]*(SIZE[1]/SIZE[::2])
    return mid,slope

def sample(pos):
    return F.grid_sample(DENSITY,(pos*2-1)[None,None],mode='bilinear',padding_mode='border',
                         align_corners=False)[0,0,0]

@torch.no_grad()
def teacher(rays,steps=128):
    # Slab intersection parameterized by normalized vertical coordinate.
    mid,slope=coords(rays)
    view,sun=rays[:,2:5],rays[:,5:8]
    slope=torch.where(slope.abs()<1e-7,1e-7,slope)
    t0,t1=-mid/slope,(1-mid)/slope
    hi=torch.minimum(t0.maximum(t1).amin(1),torch.tensor(.5,device=DEVICE))
    lo=torch.maximum(t0.minimum(t1).amax(1),torch.tensor(-.5,device=DEVICE))
    span=(hi-lo).clamp_min(0.)
    ds=span*24./(steps*view[:,1])
    h=hi[:,None]-span[:,None]*((torch.arange(steps,device=DEVICE)+.5)/steps)
    xz=mid[:,None,:]+slope[:,None,:]*h[:,:,None]
    p=torch.stack([xz[:,:,0],h+.5,xz[:,:,1]],2)
    density=sample(p)
    dl=(sun/SIZE)[:,None]
    optical=sample(p+dl*1.8)*3+sample(p+dl*5.2)*4+sample(p+dl*11.)*7
    direct=torch.exp(-.18*optical)
    dt=torch.where(density>.002,density,0.)*(.15*ds[:,None])
    trans=torch.exp(-(dt.cumsum(1)-dt))
    weight=(1-torch.exp(-dt))*trans*(trans>=.012)
    alpha=weight.sum(1)
    height=(weight*(h+.5)).sum(1)
    scatter=(weight*direct).sum(1)
    phase=.22*(-sun*view).sum(1).clamp_min(0.)**3
    rgb=(torch.tensor([.17,.25,.38],device=DEVICE)+phase[:,None])*alpha[:,None]
    rgb+=torch.tensor([.34,.39,.46],device=DEVICE)*height[:,None]
    rgb+=torch.tensor([.68,.57,.41],device=DEVICE)*scatter[:,None]
    return torch.cat([rgb,alpha[:,None]],1)

def dataset(chunks=192,chunk=32768):
    torch.cuda.synchronize()
    start=time.perf_counter()
    samples=torch.empty((chunks*chunk,12),device=DEVICE)
    for i in range(chunks):
        rays=random_rays(chunk)
        samples[i*chunk:(i+1)*chunk]=torch.cat([rays,teacher(rays)],1)
        if (i+1)%32==0:
            torch.cuda.synchronize()
            print('Teacher',i+1,'/',chunks,'seconds',round(time.perf_counter()-start,2),flush=True)
    torch.cuda.synchronize()
    assert torch.isfinite(samples).all()
    return samples,time.perf_counter()-start
