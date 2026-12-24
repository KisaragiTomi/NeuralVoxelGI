"""Check one-frame brightness reversals in the Godot blast scene, before encoding."""
from pathlib import Path
import json
import numpy as np

root=Path(__file__).resolve().parents[1]
docs=root/'docs'/'blast'
names=('wave','roll','crown','ash','orbit')


def measure(path):
    raw=np.memmap(path,mode='r',dtype='u1').reshape(len(names),36,768,1920,3)
    result={}
    for name,frames in zip(names,raw):
        # Filter within each frame only. Each block spans four output pixels
        # per axis, so the statistic is insensitive to single-pixel dither.
        blocks=frames[:,:,512:1408].reshape(36,192,4,224,4,3)
        mean=blocks.mean((2,4),dtype='f')
        y=mean@np.asarray([.2126,.7152,.0722],dtype='f')
        assert np.isfinite(y).all() and y.std()>10 and np.diff(y,axis=0).std()>.3
        # Distance of the middle sample outside the range of its neighbors.
        a,b,c=y[:-2],y[1:-1],y[2:]
        pulse=np.maximum(0,np.maximum(b-np.maximum(a,c),np.minimum(a,c)-b))
        result[name]=dict(mean=float(pulse.mean()),p999=float(np.percentile(pulse,99.9)),
                          above5_pct=float((pulse>5).mean()*100),peak=float(pulse.max()))
    return result


if __name__=='__main__':
    old=json.loads((docs/'pulses_before.json').read_text(encoding='utf-8'))
    new=measure(root/'logs'/'blast_pulses.bin')
    data={}
    for name in names:
        drop=100*(1-new[name]['mean']/old[name]['mean'])
        print(f"{name:6s}  {old[name]['mean']:.4f} -> {new[name]['mean']:.4f}  reduction {drop:.1f}%")
        data[name]=dict(before=old[name],after=new[name],mean_reduction_pct=drop)
        if drop<40 or new[name]['p999']>=old[name]['p999']:
            raise RuntimeError(f'Brightness pulse regression in {name}')
    (docs/'pulses.json').write_text(json.dumps(data,indent=2)+'\n',encoding='utf-8')
