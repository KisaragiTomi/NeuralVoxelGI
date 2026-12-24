"""Compare Godot screenshots against a 128-step reference on visible cloud pixels."""
from pathlib import Path
import numpy as np
from PIL import Image
import json

base=Path(__file__).resolve().parents[1]
root=base/'docs'/'transfer'
stats=json.loads((root/'performance.json').read_text())
report={'ms':{},'rotate':{},'poses':{}}

def read(tag):
    with Image.open(root/(tag+'.png')) as im:
        assert im.size==(1920,1080)
        return np.asarray(im.convert('RGB'),dtype=np.int16)

for shape in ['original','bands','ring']:
    variants=['march24','tap4','tap8','mix4','mix8']+(['fine'] if shape=='original' else [])
    for view in ['wide','close','side','top','low']:
        if view=='side' and shape!='original': continue
        name=shape+'_'+view
        ref=read(name+'_ref128')
        off=read(name+'_off')
        mask=np.abs(ref-off).max(2)>2
        assert mask.mean()>.01, name
        result={'coverage':float(mask.mean())}
        report['poses'][name]=result
        for key in variants:
            frame=read(name+'_'+key)
            diff=np.abs(frame-ref).astype('f')
            vals=diff[mask]
            assert np.any(frame!=off) and np.isfinite(vals).all()
            outside=diff[~mask]
            result[key]=dict(mae=float(vals.mean()),rmse=float(np.sqrt((vals**2).mean())),
                p95=float(np.percentile(vals,95)),whole_frame_mae=float(diff.mean()),
                leakage_pct=float((outside.max(1)>5).mean())*100 if len(outside) else 0.)
        print(name,round(mask.mean(),3),*(round(result[k]['mae'],3) for k in variants),flush=True)

for pose,timings in stats.items():
    if not isinstance(timings,dict) or pose.startswith('rebuild_'): continue
    assert all(t['samples']==80 for t in timings.values())
    inc={k:round(v['median']-timings['off']['median'],6) for k,v in timings.items() if k!='off'}
    if pose.startswith('rotate_'):
        for key in ['tap4','tap8','mix4','mix8']:
            cost=stats['rebuild_'+pose+'_'+key]
            assert cost['samples']>=60
            inc[key]=round(inc[key]+cost['median'],6)
        report['rotate'][pose.removeprefix('rotate_')]=inc
    else:
        report['ms'][pose]=inc
    print(pose,inc)
(root/'comparison.json').write_text(json.dumps(report,indent=2))
template=base/'tools'/'transfer_compare.html'
if template.exists():
    page=template.read_text(encoding='utf8')
    (root/'compare.html').write_text(page.replace('__RAY_RESULTS__',json.dumps(report)),encoding='utf8')
