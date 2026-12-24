"""Read rendered frames, measure errors, and summarize the GPU timestamp samples."""
import json
from pathlib import Path
import numpy as np
from PIL import Image

D=Path(__file__).resolve().parents[1]/'docs'
def read(name):
    with Image.open(D/(name+'.png')) as image:
        return np.asarray(image.convert('RGB'),dtype=np.int16)
def metrics(err):
    e=np.abs(err).astype('f')
    return dict(mae=float(e.mean()),rmse=float(np.sqrt(np.mean(e*e))),p95=float(np.percentile(e,95)))
perf=json.loads((D/'performance.json').read_text())
report={'unit':'8-bit screenshot RGB differences and GPU milliseconds', 'views':{}}
for suffix in ('','_near'):
    tag='1920x1080'+suffix+'_'
    ref=read(tag+'128')
    base=read(tag+'0')
    # Only pixels changed by the cloud pass in the reference image, excluding sub-LSB changes.
    mask=np.abs(ref-base).max(2)>2
    assert mask.mean()>.01
    errors={steps:metrics((read(tag+str(steps))-ref)[mask]) for steps in [12,24,48]}
    assert errors[48]['rmse']<errors[12]['rmse']
    timings={}
    for size in ('1920x1080','2560x1440','3840x2160'):
        vals=perf[size+suffix]
        assert all(rec['count']==54 for rec in vals.values())
        base=vals['reflections']['median']
        timings[size]=dict(reflections=base-vals['matte']['median'],
            **{key:vals[key]['median']-base for key in ['cloud12','cloud24','cloud48']})
    report['views']['near' if suffix else 'wide']=dict(coverage=mask.mean(),cloud_error=errors,additional_ms=timings)
report['pool_extra_ms']={size:perf[size+'_pool']['reflections']['median']-perf[size+'_pool']['matte']['median']
                         for size in ('1920x1080','2560x1440','3840x2160')}
report['pool_change_gt10_fraction']=float((np.abs(read('pool_close')-read('pool_flat')).max(2)>10).mean())
refl=read('reflection')
matte=read('matte')
diff=np.abs(refl-matte).max(2)
assert (diff>10).mean()>.005
report['reflection_change_gt10_fraction']=float((diff>10).mean())
# DDA and learned sunlight, same GI and reflected-ray implementation. Exclude all UI.
a=read('neural')[78:789,22:1112]
b=read('traced')[78:789,22:1112]
mask=np.any(b!=b[0,0,:],axis=2)
report['sun_rgb_vs_dda']=metrics((a-b)[mask])
assert report['sun_rgb_vs_dda']['rmse']>0.
(D/'quality.json').write_text(json.dumps(report,indent=2))
print(json.dumps(report,indent=2))
