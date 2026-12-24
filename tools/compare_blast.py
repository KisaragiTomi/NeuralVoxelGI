"""GPU intervals, image quality and motion error of the Godot VFX scene."""
import json
from pathlib import Path
import numpy as np
from PIL import Image

base=Path(__file__).resolve().parents[1]
out=base/'docs'/'blast'
gpu=json.loads((out/'frames.json').read_text(encoding='utf8'))
report={'device':gpu['device'],'timing':{},'image':{},'motion':{}}
modes=['fast','balanced','fine','qhd','uhd']
poses=['quiet','flash','fire','roll','crown','ash']
for pose in poses:
    data={}
    for mode in modes:
        a=np.asarray(gpu['timings'][pose+'/'+mode])
        assert a.shape[0]>=56 and (a[:,0]>0).all()
        assert np.isfinite(a).all() and np.allclose(a[:,0],a[:,1:].sum(axis=1))
        p10,med,p90=np.percentile(a,[10,50,90],axis=0)
        data[mode]=dict(median=med[0],p10=p10[0],p90=p90[0],samples=len(a),field=med[1],trace=med[2],post=med[3])
    report['timing'][pose]=data
    print(pose, [round(float(data[m]['median']),3) for m in modes],flush=True)
    def image(mode):
        with Image.open(out/(pose+'_'+mode+'.png')) as im:
            assert im.size==(1920,1080)
            return np.asarray(im.crop((480,54,1440,918)).convert('RGB'),dtype=np.int16)
    ref=image('ref')
    assert ref.std()>5
    result={}
    for mode in modes[:3]:
        delta=np.abs(image(mode)-ref)
        result[mode]=dict(mae=float(delta.mean()),p95=float(np.percentile(delta,95)))
    report['image'][pose]=result

raw=np.memmap(base/'logs'/'blast_motion.bin',mode='r',dtype=np.uint8).reshape(3,12,4,864,960,3)
for i,pose in enumerate(['fire','crown','ash']):
    series={}
    for j,mode in enumerate(modes[:3]):
        err=raw[i,:,j].astype(np.int16)-raw[i,:,3]
        delta=np.abs(np.diff(err,axis=0))
        series[mode]=dict(delta_mae=float(delta.mean()),p95=float(np.percentile(delta,95)))
    report['motion'][pose]=series
    print('Motion',pose,[round(series[m]['delta_mae'],3) for m in modes[:3]])
(out/'results.json').write_text(json.dumps(report,indent=2))
page=(base/'tools'/'blast_compare.html').read_text(encoding='utf8')
(out/'compare.html').write_text(page.replace('__BLAST_DATA__',json.dumps(report)),encoding='utf8')
