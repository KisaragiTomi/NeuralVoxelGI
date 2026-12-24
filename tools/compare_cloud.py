"""Measure final rendered frames. No image processing is used for the display frames."""
from pathlib import Path
import numpy as np
from PIL import Image
import json
base=Path(__file__).resolve().parents[1]
root=base/'docs'/'raynet'
def read(tag):
    with Image.open(root/(tag+'.png')) as im:
        return np.asarray(im.convert('RGB'),dtype=np.int16)
stats=json.loads((root/'performance.json').read_text())
report={}
variants=['march24','compact','fine']
for view in ['wide','close','side','top','low']:
    ref=read(view+'_ref128')
    base_img=read(view+'_off')
    mask=np.abs(ref-base_img).max(2)>2
    assert mask.mean()>.01
    report[view]={'coverage':mask.mean()}
    for key in variants:
        frame=read(view+'_'+key)
        diff=np.abs(frame-ref).astype('f')
        vals=diff[mask]
        assert np.any(frame!=base_img) and np.isfinite(vals).all()
        report[view][key]=dict(mae=float(vals.mean()),rmse=float(np.sqrt((vals**2).mean())),
                p95=float(np.percentile(vals,95)),whole_frame_mae=float(diff.mean()),
                leakage_pct=float((diff[~mask].max(1)>5).mean())*100)
    print(view,round(mask.mean(),3), [(key,round(report[view][key]['mae'],3),round(report[view][key]['leakage_pct'],3)) for key in variants])
report['ms']={}
for pose,timings in stats.items():
    if not isinstance(timings,dict):continue
    assert all(t['samples']==80 for t in timings.values())
    inc={k:round(timings[k]['median']-timings['off']['median'],5) for k in variants}
    report['ms'][pose]=inc
    print(pose,inc)
(root/'comparison.json').write_text(json.dumps(report,indent=2))
page=(base/'tools'/'cloud_compare.html').read_text(encoding='utf8')
(root/'compare.html').write_text(page.replace('__RAY_RESULTS__',json.dumps(report)),encoding='utf8')
