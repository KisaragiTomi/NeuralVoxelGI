"""Construct a small sun court. Coordinates are Godot xyz, +Y up, +Z toward the viewer."""
import json
from pathlib import Path
import numpy as np

ROOT = Path(__file__).resolve().parents[1]
D = ROOT / "data"
D.mkdir(exist_ok=True)
X,Y,Z = 88,54,72
grid = np.zeros((Z,Y,X),np.uint32)
rng = np.random.default_rng(42)
colors = [0]
def block(x,y,z,w,h,d,c):
    assert x>=0 and y>=0 and z>=0 and x+w<=X and y+h<=Y and z+d<=Z, (x,y,z,w,h,d)
    if c not in colors: colors.append(c)
    grid[z:z+d,y:y+h,x:x+w] = colors.index(c)
def paint(p): return p[rng.integers(len(p))]
stone = ["cfa77a","d9b789","e3c69c","d2b287"]
pale = ["e6cda4","e7cfaa","efd7b2"]
tile = ["b14c30","a43d27","c56538","ba4927","d56a3c"]
leaf = ["274e45","2c6150","366949","487553","22584a"]
lime = ["849352","628747","94a04d","6b873c"]
rim = "fae0b4"
wood = "794934"
block(2,0,2,84,3,68,"62463e")
block(1,2,1,86,1,70,"91553b")
block(2,3,2,84,2,68,"c49365")
for x in range(2,86,6):
    for z in range(2,70,6):
        block(x,4,z,6,1,min(6,70-z),paint(pale))
for x in range(2,86,4): block(x,3,69,4,1,1,paint(stone))
for z in range(2,70,4): block(85,3,z,1,1,4,paint(stone))
# Shaded rear gallery and its projecting cornice.
block(4,5,3,78,29,2,"cf8055")
block(4,5,5,3,28,55,"dfab79")
block(4,5,5,78,1,14,"bd8354")
for x in [15,33,51,69]:
    block(x-5,6,5,11,17,1,"a95536")
    block(x-4,6,6,9,16,1,"245253")
    for k in [-3,-1,1,3]: block(x+k,6,7,1,16,1,"33645c")
    block(x-5,22,5,11,1,3,rim)
    block(x,6,7,1,16,1,"193f44")
    for k in [-1,1]: block(x+k,13,8,1,1,1,"d19846")
for x in [6,24,42,60,78]:
    block(x-2,5,14,5,4,5,paint(stone))
    block(x-2,9,14,5,1,5,rim)
    block(x-1,10,15,3,12,3,paint(pale))
    block(x-2,21,14,5,2,5,rim)
    block(x-1,23,15,3,9,3,paint(pale))
for cx in [15,33,51,69]:
    for x in range(cx-8,cx+9):
        height = int(round((max(0,7.6**2-(x-cx)**2))**0.5))
        block(x,22+height,15,1,32-22-height,3,"f0c698")
        block(x,22+height,18,1,2,1,paint(pale))
    block(cx-1,28,18,3,3,1,"ffdfae")
block(3,32,2,80,2,18,"eed2a4")
block(2,34,1,82,1,20,wood)
for x in range(2,84):
    for z in range(1,21):
        block(x,35,z,1,1+min(z-1,20-z)//2,1,paint(tile))
for x in range(2,84,2):
    for z in range(1,21):
        block(x,36+min(z-1,20-z)//2,z,1,1,1,paint(tile))
block(2,40,10,82,2,2,"d67140")
# Side wall niches, pergola and stairs.
for z in [28,41,54]:
    block(7,7,z-4,1,14,9,"b25f43")
    block(8,8,z-3,1,12,7,"874733")
    block(7,6,z-5,3,2,11,rim)
    block(7,21,z-5,2,1,11,rim)
for z in [19,38,58]:
    block(19,5,z,3,3,3,"d5a574")
    block(20,8,z+1,1,16,1,wood)
block(19,24,18,3,2,44,wood)
for z in range(20,63,4): block(3,26,z,22,2,2,"955633")
block(3,33,20,5,1,41,rim)
for i in range(3): block(26,5,19+i,35,1,1,paint(stone))
# Blue tiled reflecting pool with a double limestone lip.
block(28,5,29,34,2,24,"b77855")
block(27,7,28,36,1,26,rim)
block(29,7,30,32,1,22,"196671")
for x in range(30,60):
    for z in range(31,51):
        block(x,7,z,1,1,1,paint(["32969b","388f94","338b94","258790","318d98"]))
for x in range(28,62,3):
    for z in [29,52]: block(x,7,z,1,1,1,"c39960")
# Small stepped fountain and basin.
for r,y,h,c in [(4,8,1,"287681"),(3,9,1,rim),(2,10,4,"cca16b"),(4,14,1,"d8b684"),(3,15,1,"3d9999"),(1,16,3,"f3dbb4")]:
    block(45-r,y,40-r,r*2+1,h,r*2+1,c)
for x,z in [(0,4),(0,-4),(-4,0),(4,0)]: block(45+x,9,40+z,1,6,1,"61bbc0")
def pot(x,z,r):
    block(x-r+1,5,z-r+1,2*r-1,4,2*r-1,"ad4f31")
    block(x-r,9,z-r,2*r+1,2,2*r+1,"d27543")
    block(x-r+1,10,z-r+1,2*r-1,1,2*r-1,"533b2e")
def tree(x,z,height,r):
    pot(x,z,4)
    block(x-1,11,z-1,3,9,3,wood)
    for h in range(height):
        f=h/height
        radius=r*(0.8+0.24*np.sin(f*5)-0.53*f**3)
        for a in range(-r-1,r+2):
            for b in range(-r-1,r+2):
                if a*a+b*b<(radius+rng.uniform(-.9,.75))**2:
                    block(x+a,16+h,z+b,1,1,1,paint(leaf if f<.85 else leaf[1:]))
for x,z,h,r in [(73,27,26,5),(77,42,19,4),(14,52,20,5),(14,28,14,4)]: tree(x,z,h,r)
for x,z in [(27,60),(68,56),(57,24),(22,25),(11,63),(73,61),(17,63)]:
    pot(x,z,2)
    for j in range(12):
        dx,dz=rng.integers(-2,3,size=2)
        h=int(rng.integers(1,5))
        block(x+dx,11,z+dz,1,h,1,paint(lime))
        if j%2: block(x+dx,11+h,z+dz,1,1,1,paint(["ff8163","e64648","ffc757"]))
for x in [34,50]:
    for i in [0,9]: block(x+i,5,60,2,3,4,wood)
    for i in [0,2]: block(x-1,8,60+i,13,1,2,"b97848")
# One feature row per occupied boundary cell, shared across exposed faces.
normals=np.array([[1,0,0],[-1,0,0],[0,1,0],[0,-1,0],[0,0,1],[0,0,-1]],int)
solid=grid>0
visible=np.stack([solid & ~np.roll(solid,tuple(-n[::-1]),axis=(0,1,2)) for n in normals],-1)
visible[:,0,:,3]=False
cells=visible.any(-1)
ids=np.cumsum(cells.ravel()).reshape(grid.shape)-1
z,y,x,k=np.where(visible)
idx=np.full(visible.shape,-1,'<i4')
idx[z,y,x,k]=np.arange(x.size)
palette=np.array([[int(c[i:i+2],16) for i in (0,2,4)] if c else [0]*3 for c in colors])/255
alb=np.where(palette<.04045,palette/12.92,((palette+.055)/1.055)**2.4)
faces=np.column_stack((x,y,z,ids[z,y,x],alb[grid[z,y,x]],k)).astype('<f4')
faces.tofile(D/'faces.bin')
idx.tofile(D/'face_index.bin')
solid.astype('<u4').tofile(D/'solid.bin')
angles=[(a,e) for e in (18,32,46,60,74) for a in range(0,360,30)]
train=len(angles)
angles.extend((a,25 if i%2==0 else 53) for i,a in enumerate(range(15,360,30)))
sun=[]
for az,el in angles:
    a,e=np.radians([az,el])
    sun.append([np.sin(a)*np.cos(e),np.sin(e),np.cos(a)*np.cos(e),0.])
np.array(sun,'<f4').tofile(D/'suns.bin')
meta=dict(size=[X,Y,Z],voxel_count=int(cells.sum()),faces=len(faces),directions=len(sun),train=train,
          angles=angles,rays=128,soft_samples=12,bounces=2)
(D/'scene.json').write_text(json.dumps(meta,indent=1))
print({k:v for k,v in meta.items() if k!='angles'})
