"""Compare GPU readbacks and reduce timestamp samples from the flight scene."""
from pathlib import Path
import json
import numpy as np

base=Path(__file__).resolve().parents[1]
root=base/'docs'/'sky'
folder=base/'logs'/'sky_rays'
methods=['march24','net4','net8','mix4','mix8','low48']
poses=['dawn','drift','above','sunset','blue']
measurements=json.loads((root/'frames.json').read_text())
stats={'gpu':measurements['gpu'],'ms':{},'images':{},'motion':{}}

def read(pose,mode,small=False):
    a=np.fromfile(folder/(pose+'_'+mode+'.bin'),'<f2').reshape(-1,4).astype('f')
    assert len(a)==(960*540 if small else 1920*1080)
    assert np.isfinite(a).all() and a.min()>=0 and a.max()<=1
    return a

def compare(pose):
    ref=read(pose,'ref128')
    off=read(pose,'off')
    mask=(np.abs(ref[:,:3]-off[:,:3]).max(1)>2/255)
    assert mask.mean()>.05
    metrics={'coverage':float(mask.mean())}
    for k in methods:
        frame=read(pose,k)
        assert not np.array_equal(frame,off)
        d=np.abs(frame-ref)
        rgb=d[mask,:3]*255
        metrics[k]=dict(mae=float(rgb.mean()),p95=float(np.percentile(rgb,95)),
                        t_mae=float(d[mask,3].mean()),mae_all=float(d[:,:3].mean()*255))
    return metrics

def motion():
    # Delta vs. the exact same trajectory rendered at 128 steps.
    sums={}
    last={}
    for i in range(16):
        tag=f'motion{i:02d}'
        ref=read(tag,'ref128',True)
        off=read(tag,'off',True)
        mask=np.abs(ref[:,:3]-off[:,:3]).max(1)>2/255
        batch={k:read(tag,k,True) for k in methods}
        batch['stream48']=read(f'stream{i:02d}','low48',True)
        batch['density_low48']=batch['stream48']
        batch['stream8']=read(f'stream{i:02d}','mix8',True)
        batch['stream128']=read(f'stream{i:02d}','ref128',True)
        batch['density_only']=batch['stream8']
        for k,v in batch.items():
            target={'density_only':batch['mix8'],'density_low48':batch['low48']}.get(k,ref)
            error=v-target
            if k not in sums: sums[k]=[[],[],[]]
            sums[k][0].append(np.abs(error[mask,:3]).mean()*255.)
            sums[k][1].append(np.abs(error[mask,3]).mean())
            if i>0:
                sums[k][2].append(np.abs((error-last[k])[mask,:3]).mean()*255.)
            last[k]=error
    return {k:dict(zip(['mae','t_mae','delta_mae'],map(lambda s:float(np.mean(s)),v))) for k,v in sums.items()}

for tag,rows in measurements['timings'].items():
    key,mode=tag.split('/')
    a=np.array(rows)
    assert len(rows)>=60 and np.isfinite(a).all() and a.min()>=0
    assert np.allclose(a[:,0],a[:,1:].sum(axis=1))
    p10,m,p90=np.percentile(a,[10,50,90],axis=0)
    stats['ms'].setdefault(key,{})[mode]=dict(ms=m[0],samples=len(a),p10=p10[0],p90=p90[0],
                          density=m[1],planes=m[2],draw=m[3])
assert len(stats['ms'])==9
for config,group in stats['ms'].items():
    assert len(group)==8
    print(config,{k:round(float(v['ms']),4) for k,v in group.items()})
for pose in poses:
    stats['images'][pose]=compare(pose)
    print(pose,*(round(stats['images'][pose][m]['mae'],3) for m in methods),flush=True)
stats['motion']=motion()
print('Interpolation error:',stats['motion']['density_low48'])
(root/'comparison.json').write_text(json.dumps(stats,indent=2))
template=base/'tools'/'sky_compare.html'
if template.exists():
    (root/'compare.html').write_text(template.read_text(encoding='utf8').replace('__SKY_STATS__',json.dumps(stats)),encoding='utf8')
