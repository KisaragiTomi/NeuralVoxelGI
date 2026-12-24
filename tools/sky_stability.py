"""Temporal stability of the horizon against the same trajectory at 768 samples."""
from pathlib import Path
import json
import numpy as np
base=Path(__file__).resolve().parents[1]
folder=base/'logs'/'sky_test'
out=base/'docs'/'stability'
report={'temporal':{},'ms':{}}
h=np.tan(np.deg2rad(28))
px=((np.arange(1920)+.5)/960-1)*h*16/9
def read(kind,i,n):
    frame=np.fromfile(folder/f'{kind}_{i}_{n:02d}.bin',dtype='<f2').reshape(400,1920,4).astype('f')
    assert np.isfinite(frame).all() and frame.min()>=0 and frame.max()<=1
    return frame

for kind in ['turn','wind','flight','flight4','flight9']:
    row0={'flight4':160,'flight9':0}.get(kind,350)
    py=(1-(np.arange(row0,row0+400)+.5)/540)*h
    norm=np.sqrt(1+px[None,:]**2+py[:,None]**2)
    metrics={}
    prev={}
    for n in range(36):
        t=n/60+{"flight4":4,"flight9":9}.get(kind,0)
        pitch={'turn':.163+.048*t,'wind':.163}.get(kind,.163+.145*np.sin(.18*t)+.28*(1-np.cos(.107*t)))
        down=(np.sin(pitch)-py[:,None]*np.cos(pitch))/norm
        band=(down>.08)&(down<.25)
        oracle=read(kind,9,n)
        for mode,i in [('low48',6),('stable',8)]:
            error=read(kind,i,n)-oracle
            row=metrics.setdefault(mode,{'mae':[],'delta':[],'p95':[],'t_delta':[]})
            row['mae'].append(float(np.abs(error[band,:3]).mean()*255))
            if n:
                d=np.abs((error-prev[mode])[band])
                row['delta'].append(float(d[:,:3].mean()*255))
                row['p95'].append(float(np.percentile(d[:,:3],95)*255))
                row['t_delta'].append(float(d[:,3].mean()))
            prev[mode]=error
    result={m:{k:float(np.mean(a)) for k,a in v.items()} for m,v in metrics.items()}
    report['temporal'][kind]=result
    print(kind,result,flush=True)
    if result['stable']['delta']>=result['low48']['delta']:
        raise AssertionError('Far cloud instability: '+kind)
samples=json.loads((out/'frames.json').read_text())
assert len(samples)==6
for k,v in samples.items():
    a=np.asarray(v)
    assert len(a)>=110 and np.all(a[:,0]>0)
    report['ms'][k]=dict(samples=len(a),median=float(np.median(a[:,0])),p90=float(np.percentile(a[:,0],90)),integration=float(np.median(a[:,2])))
    print(k,report['ms'][k])
(out/'result.json').write_text(json.dumps(report,indent=2))
