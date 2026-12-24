"""Build seamless noise tables only. Actual 3D density evolves on the GPU."""
from pathlib import Path
import numpy as np
from scipy.ndimage import map_coordinates
from scipy.spatial import cKDTree

root=Path(__file__).resolve().parents[1]/'data'
rng=np.random.default_rng(85179)

def lattice(dim,size,period):
    points=np.indices([size]*dim,dtype=np.float32)*np.float32(period/size)
    return map_coordinates(rng.standard_normal([period]*dim,dtype=np.float32),
                           points,order=3,mode='grid-wrap')
def fbm(dim,size,period,n,decay):
    v=sum(lattice(dim,size,period*2**i)*decay**i for i in range(n))
    return (v-v.mean())/v.std()
def worley(size,period):
    cells=np.indices([period]*3).reshape(3,-1).T
    kd=cKDTree(cells+rng.random(cells.shape),boxsize=period)
    vals=[]
    for start in range(0,size,8):
        points=np.indices((8,size,size),dtype=np.float32).reshape(3,-1).T
        points[:,0]+=start
        vals.append(kd.query(points*(period/size),workers=6)[0])
    return 1-np.concatenate(vals).reshape((size,)*3).astype('f')
def pack(name,channels):
    a=np.stack(channels,-1)
    print(name,a.shape,flush=True)
    (255*a.clip(0,1)).round().astype('u1').tofile(root/(name+'.bin'))

pack('sky_weather',[.5+.18*fbm(2,512,p,n,d) for p,n,d in [(4,6,.57),(7,6,.53),(13,5,.60),(23,5,.67)]])
w=.62*worley(128,6)+.26*worley(128,12)+.12*worley(128,24)
pack('sky_noise',[.5+.16*fbm(3,128,5,5,.52),w,.5+.17*fbm(3,128,10,4,.62),.5+.17*fbm(3,128,5,5,.52)])
