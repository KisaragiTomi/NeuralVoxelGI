"""Build only the additional 3D mip levels for the blast scene's periodic noise."""
from pathlib import Path
import numpy as np

data=Path(__file__).resolve().parents[1]/'data'
grid=np.fromfile(data/'sky_noise.bin',dtype='u1').reshape(128,128,128,4)
with (data/'blast_mips.bin').open('wb') as stream:
    while grid.shape[0]>1:
        n=grid.shape[0]//2
        grid=grid.reshape(n,2,n,2,n,2,4).mean((1,3,5),dtype='f')
        grid.round().astype('u1').tofile(stream)
