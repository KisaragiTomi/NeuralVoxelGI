"""Convert aligned Raffo VFX EmberGen .vdb frames to independently seekable GPU blocks.
Requires Python OpenVDB, NumPy and zstandard. No original grids are modified.
"""
from pathlib import Path
import argparse
import struct
import numpy as np
import openvdb
import zstandard as zstd

ROOT=Path(__file__).resolve().parents[1]/"data"/"raffo"
SIZE=352
LIMIT=24*1024**2

def pack_frame(source,output):
    grids={g.name:g for g in openvdb.readAll(str(source))[0]}
    for name in ['density','temperature','flames']:
        g=grids[name]
        if not np.allclose(g.transform.indexToWorld((0,0,0)),(-17.6,-17.6,0)) or not np.allclose(
                g.transform.indexToWorld((351,351,351)),(17.5,17.5,35.1)):
            raise ValueError(f'{source} requires a different world-space transform')
        if g.activeVoxelCount():
            low,high=g.evalActiveVoxelBoundingBox()
            if min(low)<0 or max(high)>=SIZE:raise ValueError('Grid outside fixed bounds')
    # Source [x,y,z]. GPU blocks are indexed z-major with x changing fastest,
    # and use the source z-axis as height in Godot.
    field=np.zeros((SIZE,)*3,dtype='f')
    g=grids['density']
    g.copyToArray(field)
    def blocks():
        return field.transpose(1,2,0).reshape(88,4,88,4,88,4).transpose(0,2,4,1,3,5).reshape(-1,64)
    d=blocks()
    mask=d>0
    counts=mask.sum(1,dtype=np.uint32)
    ids=np.flatnonzero(counts).astype('<u4')
    # One block header per occupied 4^3 cube, then tightly packed RG8 values.
    head=np.empty((len(ids),4),dtype='<u4')
    head[:,0]=ids
    head[:,1]=np.cumsum(counts,dtype=np.uint32)[ids]-counts[ids]
    head[:,2:]=np.packbits(mask[ids],axis=1,bitorder='little').view('<u4')
    value=d[mask]
    del d
    rg=np.empty((len(value)+(len(value)&1),2),'u1')
    if len(value)&1:rg[-1]=0
    rg[:len(value),0]=np.rint(25.5*np.log2(1.+100.*value)).clip(1,255)
    del value
    grids['temperature'].copyToArray(field)
    t=blocks()[mask]
    flame=grids['flames']
    if flame.activeVoxelCount():
        lo,hi=map(np.asarray,flame.evalActiveVoxelBoundingBox())
        xyz=tuple(slice(x,y+1) for x,y in zip(lo,hi))
        field.fill(0)
        f=np.zeros(tuple(hi-lo+1),'f')
        flame.copyToArray(f,tuple(map(int,lo)))
        field[xyz]=f
        t+=blocks()[mask]*1450.
    rg[:len(t),1]=np.rint(t*(255./8500.)).clip(0,255)
    header=struct.pack('<4I',len(ids),len(t),SIZE,1)
    raw=header+head.tobytes()+rg.tobytes()
    if len(raw)>LIMIT:raise ValueError('Frame exceeds GPU staging capacity')
    buf=zstd.ZstdCompressor(level=2,write_checksum=True).compress(raw)
    assert zstd.ZstdDecompressor().decompress(buf)==raw
    tmp=output.with_suffix('.tmp')
    tmp.write_bytes(struct.pack('<I',len(raw))+buf)
    tmp.replace(output)
    return len(ids),len(t),len(raw),len(buf)

if __name__=='__main__':
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('folder',type=Path)
    args=ap.parse_args()
    files=sorted(args.folder.glob('nuclear explosion_*.vdb'))
    if not files:ap.error('Expected nuclear explosion_NNNN.vdb files')
    ROOT.mkdir(parents=True,exist_ok=True)
    for path in files:
        idx=int(path.stem.split('_')[-1])
        print(idx,pack_frame(path, ROOT/f'{idx:04d}.zst'),flush=True)
