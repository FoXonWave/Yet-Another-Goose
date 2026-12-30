"""Regression check for the actual packed 3D assets consumed by SceneKit.

Usage: python3 Tools/VerifyHatCavities.py <before> <after>
Checks the central recess is geometrically open from below, projected top
silhouette/bounds survive, and excluded accessories remain untouched.
"""
import ast
from pathlib import Path
import struct
import sys

src=Path(__file__).with_name("HatCavities.py")
cavities=next(ast.literal_eval(n.value) for n in ast.parse(src.read_text()).body
              if isinstance(n,ast.Assign) and any(isinstance(t,ast.Name) and t.id=="CAVITIES" for t in n.targets))

def read(path):
    data=path.read_bytes()
    assert data[:4]==b"YAGH"
    k,=struct.unpack_from("<I",data,4);offset=8
    verts=[];faces=[]
    assert 1<=k<=128
    for _ in range(k):
        color,n,ix=struct.unpack_from("<III",data,offset);offset+=12
        assert 3<=n<=250000 and 3<=ix<=1000000 and ix%3==0
        start=len(verts)
        verts.extend(v[:3] for v in struct.iter_unpack("<6f",data[offset:offset+24*n]));offset+=24*n
        seq=struct.unpack_from(f"<{ix}I",data,offset);offset+=4*ix
        assert all(i<n for i in seq)
        faces.extend((start+a,start+b,start+c) for a,b,c in zip(seq[::3],seq[1::3],seq[2::3]))
    assert offset==len(data)
    return verts,faces

def vertical_hits(mesh,samples):
    verts,faces=mesh
    hits=[[] for _ in samples]
    for a,b,c in faces:
        p,q,r=verts[a],verts[b],verts[c]
        den=(q[2]-r[2])*(p[0]-r[0])+(r[0]-q[0])*(p[2]-r[2])
        if abs(den)<1e-11:continue
        for i,(x,z) in enumerate(samples):
            u=((q[2]-r[2])*(x-r[0])+(r[0]-q[0])*(z-r[2]))/den
            v=((r[2]-p[2])*(x-r[0])+(p[0]-r[0])*(z-r[2]))/den
            w=1-u-v
            if min(u,v,w)>=-1e-7:hits[i].append(u*p[1]+v*q[1]+w*r[1])
    return hits

def extent(mesh):
    return [(min(v[i] for v in mesh[0]),max(v[i] for v in mesh[0])) for i in range(3)]

if __name__=="__main__":
    before,after=map(Path,sys.argv[1:3])
    failures=[];count=0
    for i,(rx,ry,shoulder,roof,lining) in cavities.items():
        a=read(before/f"Hat-{i}.hat");b=read(after/f"Hat-{i}.hat")
        # Center + four points safely inside the mouth, not bordering edges.
        samples=[(0,0),(.45*rx,0),(-.45*rx,0),(0,.45*ry),(0,-.45*ry)]
        old=vertical_hits(a,samples);new=vertical_hits(b,samples)
        bad=any(not o or not n or min(n)-min(o)<.045 or min(n)<roof-.065 for o,n in zip(old,new))
        x1,y1,z1=extent(a);x2,y2,z2=extent(b)
        # A hollow bottom may remove the central low tip of a dome. Preserve
        # upper extent and both horizontal silhouette extents of every hat.
        drift=max(*(abs(x-y) for x,y in zip(x1,x2)),abs(y1[1]-y2[1]),*(abs(x-y) for x,y in zip(z1,z2)))
        if drift>.015:bad=True
        if len(new[0])==0 or len(old[0])==0:bad=True
        if bad:failures.append(i)
        count+=1
        print(f'Hat {i:02d}: center {min(old[0]) if old[0] else float("nan"):+.3f} -> {min(new[0]) if new[0] else float("nan"):+.3f}, exterior drift={drift:.4f}, {"FAIL" if bad else "OK"}')
    # Untouched accessories must remain byte-identical in the installed
    # catalogue; source meshes may regenerate with another triangle order.
    untouched=[i for i in range(1,55) if i not in cavities]
    for i in untouched:
        if (before/f"Hat-{i}.hat").read_bytes()!=(after/f"Hat-{i}.hat").read_bytes():
            failures.append(i);print("UNTOUCHED ACCESSORY CHANGED",i)
    print("HAT_CAVITIES",count,"recesses,",len(untouched),"untouched", "PASS" if not failures else f"FAIL {failures}")
    raise SystemExit(1 if failures else 0)
