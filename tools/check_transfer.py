"""Validate pre-blend GPU rays including the actual sampler and cached RGBA8 data."""
from pathlib import Path
import json
import numpy as np

root=Path(__file__).resolve().parents[1]
rays=np.fromfile(root/'logs'/'transfer_rays.bin',dtype='<f4').reshape(3,3,2,192*256,4,4)
assert np.isfinite(rays).all()
assert rays[...,3].min()>=0 and rays[...,3].max()<=1
np.testing.assert_allclose(rays[:,:,0,:,:2],rays[:,:,1,:,:2],atol=1e-5)

def measure(block):
    block=block.reshape(-1,2,192*256,4,4)
    ref=block[:,0,:,0]
    mask=ref[:,:,3]<.98
    results={'count':int(mask.sum())}
    assert mask.mean()>.01
    for key,k,j in [('march24',0,1),('tap4',0,2),('tap8',1,2),('mix4',0,3),('mix8',1,3)]:
        delta=np.abs(block[:,k,:,j]-ref)
        values=delta[mask]
        results[key]=dict(rgb_mae=float(values[:,:3].mean()),t_mae=float(values[:,3].mean()),
                          t_p95=float(np.percentile(values[:,3],95)),t_all=float(delta[:,:,3].mean()))
        assert values[:,3].mean()<.03 and values[:,:3].mean()<.06, (key,results[key])
    return results

summary={'all':measure(rays)}
for i,name in enumerate(['original','bands','ring']):
    for p,angle in enumerate(['normal','top','low']):
        summary[name+'_'+angle]=measure(rays[i,p])
(root/'docs'/'transfer'/'rays.json').write_text(json.dumps(summary,indent=2))
print("Raw GPU rays",summary['all'])
