"""Generate a deterministic, softly eroded cumulus density field (R8, ZYX)."""
from pathlib import Path
import numpy as np
from scipy.ndimage import zoom

rng=np.random.default_rng(337)
Z,Y,X=192,48,256
z,y,x=np.ogrid[-54:54:192j,-12:12:48j,-72:72:256j]
field=np.full((Z,Y,X),-100,np.float32)
def puff(px,py,pz,rx,ry,rz):
    # Smooth union, with a flatter lower surface.
    dist=(1-np.sqrt(((x-px)/rx)**2+((y-py)/ry)**2+((z-pz)/rz)**2))*min(rx,ry,rz)
    h=np.maximum(0,1.25-np.abs(field-dist))
    field[:]=np.maximum(field,dist)+h*h/5

def bank(px,py,pz,r):
    puff(px,py-2*r,pz,23*r,4.3*r,10*r)
    for i in range(22):
        off=rng.uniform(-19,19)
        size=rng.uniform(4,9)*(1-.36*abs(off)/19)
        puff(px+off*r,py+(size-6+rng.uniform(-.7,1.2))*r,pz+r*rng.uniform(-6,6),
             r*size*1.2,r*size*.88,r*size)
bank(-37,1,22,1.05)
bank(42,-2,1,1.)
bank(-13,0,-29,.86)
bank(2,-4,43,.50)
bank(47,1,33,.42)
def noise(a):
    shape=np.array(field.shape)
    dims=np.maximum(2,np.rint(shape/a)).astype(int)
    return zoom(rng.standard_normal(dims).astype('f'),shape/dims,order=1,mode='reflect')
for step,strength in [(12,2.05),(6,1.2),(3,.72),(1.5,.39)]:
    field+=noise(step)*strength
border=np.minimum(np.minimum(12-abs(y),72-abs(x)),54-abs(z))
density=np.clip((field+1.3)*.225,0,1)*np.clip((border-.6)/1.5,0,1)
data=np.rint(255*density).astype('u1')
data.tofile(Path(__file__).resolve().parents[1]/'data/clouds.bin')
print('R8 cloud density',data.shape,'bytes',data.nbytes,'occupied',np.mean(data>0))
