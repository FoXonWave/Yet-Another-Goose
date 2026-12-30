"""Blender 4.5 catalogue refinement and packed SceneKit mesh export.

Usage: blender -b --factory-startup --python Tools/RefineHats.py -- <source> <out> <blend>
Original OBJ parts are exported by ExportHatMeshes.swift. All additions are
original geometry (rolled lips, seams, stitching, hardware and crown jewels).
"""
import bpy, bmesh, math, sys, struct, json, array
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from pathlib import Path
from collections import defaultdict
sys.path.insert(0,str(Path(__file__).resolve().parent))
from HatRemodelsA import remodel_a
from HatRemodelsB import remodel_b
from HatCavities import hollow_hat
from HatRemodelsC import remodel_c, enlarge_c
try:
    from HatRemodelsD import remodel_d
except ImportError:
    remodel_d = None

src,out,blend=map(Path,sys.argv[sys.argv.index("--")+1:sys.argv.index("--")+4])
out.mkdir(parents=True,exist_ok=True)
blend.parent.mkdir(parents=True,exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.context.scene.render.engine='BLENDER_EEVEE_NEXT'
TAU=math.pi*2
def mat(hex):
    name=f"c{hex:06x}"
    m=bpy.data.materials.get(name)
    if not m:
        m=bpy.data.materials.new(name)
        m.diffuse_color=tuple(((hex>>shift)&255)/255 for shift in (16,8,0))+(1,)
        m.use_nodes=True
        bsdf=m.node_tree.nodes.get("Principled BSDF")
        bsdf.inputs["Base Color"].default_value=m.diffuse_color
        bsdf.inputs["Roughness"].default_value=.73
    return m
def mesh_obj(name,verts,faces,material):
    mesh=bpy.data.meshes.new(name);mesh.from_pydata(verts,[],faces);mesh.update()
    ob=bpy.data.objects.new(name,mesh);bpy.context.collection.objects.link(ob)
    ob.data.materials.append(material)
    return ob
def clean_mesh(ob):
    mesh=ob.data
    bm=bmesh.new();bm.from_mesh(mesh)
    if bm.verts: bmesh.ops.remove_doubles(bm,verts=list(bm.verts),dist=.00012)
    if bm.faces: bmesh.ops.recalc_face_normals(bm,faces=list(bm.faces))
    for e in bm.edges:
        if e.is_manifold: e.smooth=e.calc_face_angle(0)<math.radians(42)
    for f in bm.faces:f.smooth=len(bm.faces)>18
    bm.to_mesh(mesh);bm.free();mesh.update()
def sphere(name,p,r,material,scale=(1,1,1)):
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=2,radius=r,location=p)
    ob=bpy.context.object;ob.name=name;ob.scale=scale;ob.data.materials.append(material)
    for poly in ob.data.polygons:poly.use_smooth=True
    return ob
def curve(name,points,width,material,cyclic=False):
    if len(points)<2:return None
    cu=bpy.data.curves.new(name,'CURVE');cu.dimensions='3D';cu.resolution_u=6
    cu.bevel_depth=width;cu.bevel_resolution=2;cu.resolution_u=2;cu.use_fill_caps=True
    spl=cu.splines.new('POLY');spl.points.add(len(points)-1)
    for p,co in zip(spl.points,points):p.co=(*co,1)
    spl.use_cyclic_u=cyclic
    ob=bpy.data.objects.new(name,cu);bpy.context.collection.objects.link(ob);ob.data.materials.append(material)
    return ob
def torus(name,center,major,minor,material,normal=(0,0,1)):
    # Explicit toroidal topology; oriented around a local tangent so curved
    # horns have delicate wrap-around grooves rather than floating bands.
    n=Vector(normal).normalized();u=n.cross(Vector((1,0,0)))
    if u.length<.01:u=n.cross(Vector((0,1,0)))
    u.normalize();v=n.cross(u);center=Vector(center)
    verts=[];faces=[];seg=56;tube=8
    for i in range(seg):
        a=TAU*i/seg;radial=u*math.cos(a)+v*math.sin(a)
        for j in range(tube):
            b=TAU*j/tube
            verts.append(center+radial*(major+minor*math.cos(b))+n*minor*math.sin(b))
    for i in range(seg):
        for j in range(tube):
            a=i*tube+j;b=((i+1)%seg)*tube+j;c=((i+1)%seg)*tube+(j+1)%tube;d=i*tube+(j+1)%tube
            faces.append((a,b,c,d))
    ob=mesh_obj(name,verts,faces,material);clean_mesh(ob);return ob

def crown():
    # Royal crown: continuous, thin hollow gold wall with a scalloped crest
    # and individual stones. No intersecting cone stack.
    gold=mat(0xe9b638);highlight=mat(0xffdc79);shadow=mat(0xb87c1f)
    n=96;verts=[];faces=[]
    def height(a):
        peak=(1+math.cos(a*8))/2
        return .073+.112*peak**3
    for i in range(n):
        a=TAU*i/n;h=height(a)
        for r,z in [(.174,-.019),(.174,.039),(.169,h),(.154,h-.004),(.156,.039),(.156,-.019)]:
            # Slight outward crown flare only along the gold shoulder.
            rr=r+(.016 if z>.06 else 0)
            verts.append((rr*math.cos(a),rr*math.sin(a),z))
    for i in range(n):
        for j in range(6):
            faces.append((i*6+j,((i+1)%n)*6+j,((i+1)%n)*6+(j+1)%6,i*6+(j+1)%6))
    ob=mesh_obj("Hollow sculpted gold crown",verts,faces,gold);clean_mesh(ob)
    top=[Vector(((.185)*math.cos(TAU*i/n),(.185)*math.sin(TAU*i/n),height(TAU*i/n))) for i in range(n)]
    curve("Raised crest edge",top,.0038,highlight,True)
    torus("Rolled crown foot",(0,0,-.015),.174,.007,shadow)
    torus("Gold lower piping",(0,0,.031),.177,.007,highlight)
    for i in range(8):
        a=TAU*i/8
        sphere("Rounded gold finial",(.185*math.cos(a),.185*math.sin(a),.185),.018,highlight)
        gempos=(.18*math.cos(a),.18*math.sin(a),.048)
        sphere("Gem setting",gempos,.024,shadow,scale=(1,1,1.15))
        p=(.194*math.cos(a),.194*math.sin(a),.051)
        jewel=sphere("Inset faceted gemstone",p,.017,mat(0xc32f3e if i%2==0 else 0x2d78ba),scale=(1,1,1.18))
        for f in jewel.data.polygons:f.use_smooth=False
    return

# Distinct design cues by hat: restrained, made to read at desktop-pet scale.
# Horizontal heights are in the original crown-relative coordinates.
seams={
  5:(.045,.108,0x617a48),6:(.061,.17,0x477ab4),7:(.058,.14,0x58445f),
  9:(.04,.10,0xb68b4b),10:(.038,.10,0xa56b3d),11:(.035,.10,0x9caed0),
  12:(.018,.062,0xaa3339),13:(.023,.072,0x5779b6),14:(.041,.106,0x55878a),
  15:(.056,.15,0x53525c),16:(.037,.102,0xf5d49b),17:(.027,.104,0xa0aab6),
  18:(.041,.087,0xdacfc0),19:(.024,.09,0xa86748),20:(.028,.065,0x729b53),
  21:(.023,.091,0x79a84d),22:(.039,.116,0xa58c78),23:(.087,.151,0xd85d1a),
  24:(.023,.075,0x6e7073),25:(.025,.089,0x899470),26:(.042,.105,0x5c5862),
  27:(.024,.081,0x5c5d67),28:(.034,.105,0x8d6a53),29:(.036,.112,0xf2c25d),
  30:(.026,.104,0xbdb5aa),31:(.032,.095,0xa68a68),32:(.036,.105,0xc06556),
  33:(.018,.103,0xb29472),34:(.027,.098,0xd1dbe0),35:(.032,.093,0xb69b72),
  36:(.035,.091,0xe8bb6c),37:(-.052,.07,0xc0a9f2),38:(.016,.066,0x56515a),
  39:(.027,.109,0xd6c7bb),40:(.023,.097,0xb65f24),41:(.042,.105,0xcac3b9),
  42:(.027,.10,0xb58a64),43:(.039,.127,0x696771),44:(.023,.104,0xb38847),
  45:(.039,.092,0xcfa660),46:(.025,.103,0xbd955d),47:(.035,.116,0x677f6b),
  48:(.028,.102,0xa52f30),49:(.033,.097,0x647c9a),50:(.022,.068,0xa93136),
  51:(.035,.117,0xd7589d),52:(.036,.083,0xc38f59),53:(.054,.10,0x8094a4)
}
hard={17,19,23,25,26,29,34,35,37,43,48,49,53}
cloth={5,6,7,9,10,11,12,13,14,15,18,21,22,24,27,28,30,31,32,33,36,38,39,40,41,42,43,47,49,50,51}
def surface_bvh(objects):
    verts=[];faces=[]
    for ob in objects:
        if ob.type!='MESH':continue
        base=len(verts);verts.extend(ob.matrix_world@v.co for v in ob.data.vertices)
        faces.extend(tuple(base+i for i in f.vertices) for f in ob.data.polygons if len(f.vertices)>=3)
    return BVHTree.FromPolygons(verts,faces,all_triangles=False)
def radial(tree,a,z,offset=.0023):
    axis=Vector((math.cos(a),math.sin(a),0));o=axis*.80+Vector((0,0,z))
    loc,n,_,_=tree.ray_cast(o,-axis,1.0)
    return loc+n*offset if loc is not None else None
def above(tree,x,y,offset=.0024):
    loc,n,_,_=tree.ray_cast(Vector((x,y,.65)),Vector((0,0,-1)),1.0)
    return loc+n*offset if loc is not None else None
def stroke_samples(name,pts,width,material,maxgap=.05):
    chunk=[]
    for p in pts+[None]:
        if p is None or (chunk and (p-chunk[-1]).length>maxgap):
            if len(chunk)>=2:curve(name,chunk,width,material)
            chunk=[]
        if p is not None:chunk.append(p)
def stitch_ring(tree,z,material,n=22,width=.0028):
    for i in range(n):
        a=TAU*i/n
        pts=[radial(tree,a+delta,z,.0027) for delta in (-.044,0,.044)]
        if all(p is not None for p in pts) and (pts[2]-pts[0]).length<.045:
            curve("Inset seam stitch",pts,width,material)
def ring_seam(tree,z,material,width=.0035):
    pts=[radial(tree,TAU*i/64,z) for i in range(65)]
    stroke_samples("Rounded welt seam",pts,width,material)
def crown_panels(tree,material):
    # Surface-projected curved seams follow the actual crown contour.
    for side in (-1,1):
        pts=[above(tree,x,side*.045*(.5+math.cos(x*8.5)*.6)) for x in [(-.135+i*.012) for i in range(23)]]
        stroke_samples("Tailored crown panel",pts,.0027,material,.038)
def rivets(tree,z,material,n=8):
    for i in range(n):
        p=radial(tree,TAU*i/n,z,.0015)
        if p is not None:sphere("Small flush rivet",p,.0075,material)
def refine(i,original):
    if i in (34,54):
        for ob in original:bpy.data.objects.remove(ob,do_unlink=True)
        assert remodel_c(i,mesh_obj,clean_mesh,sphere,curve,torus,mat)
        return
    if i in (10,13,14,15) and remodel_d is not None:
        for ob in original:bpy.data.objects.remove(ob,do_unlink=True)
        assert remodel_d(i,mesh_obj,clean_mesh,sphere,curve,torus,mat)
        return
    if i in (45,47,52,53):
        for ob in original:bpy.data.objects.remove(ob,do_unlink=True)
        assert remodel_a(i,mesh_obj,clean_mesh,sphere,curve,torus,mat)
        return
    if i in (16,23,33,34,37,38):
        for ob in original:bpy.data.objects.remove(ob,do_unlink=True)
        assert remodel_b(i,mesh_obj,clean_mesh,sphere,curve,torus,mat)
        return
    if i==8:
        for ob in original:bpy.data.objects.remove(ob,do_unlink=True)
        crown();return
    for ob in original:
        if ob.type=='MESH':clean_mesh(ob)
    # OBJ has already been converted into Blender's +Y forward / +Z
    # up local convention by our exporter. Do not apply a second 180° turn.
    tree=surface_bvh(original)
    if i==39:
        # Bunny model is two soft ears only, with their inner pink inserts.
        # No circumferential seam, base disk, or ring is added.
        return
    if i==1:
        # Scalloped plush cuff and tufted pom, rather than bare cylinders.
        for k in range(22):
            a=TAU*k/22
            sphere("Plush rolled cuff",(.176*math.cos(a),.176*math.sin(a),.019),.0145,mat(0xfff1df),(1,1,1.6))
        for k in range(9):
            a=TAU*k/9
            sphere("Pom-pom tuft",(-.243+.043*math.cos(a),.043*math.sin(a),.171+.013*math.cos(a*3)),.014,mat(0xfff8e8))
        return
    if i==2:
        for z in (-1,1):
            torus("Horn root collar",(-.025,-.13*z,.039),.053,.004,mat(0xad2b32),normal=(0,-.25*z,1))
            torus("Fine horn ridge",(-.026,-.18*z,.145),.044,.0038,mat(0xb93239),normal=(.23,-.35*z,1))
        return
    if i==3:
        # A thin, high-polish inner rim and a gentle outer highlight.
        torus("Halo inner golden edge",(0,0,.21),.163,.0036,mat(0xffec9b),normal=(-.13,0,1))
        return
    if i==4:
        for sign in (-1,1):
            for loc,r in [((-.114,-.211*sign,.125),.058),((-.214,-.243*sign,.19),.039),((-.266,-.197*sign,.25),.020)]:
                torus("Carved horn ridge",loc,r,.0045,mat(0x8b766a),normal=(-.70,-.2*sign,.65))
        return
    z1,z2,h=seams[i]; m=mat(h)
    ring_seam(tree,z1,m,.0036)
    if i in cloth:
        stitch_ring(tree,z2,m,20,.0030)
        if i in (5,12,13,14,22,24,27,28,30,32,33,40,41,42,47,49,50):
            crown_panels(tree,m)
    elif i in hard:
        rivets(tree,z2,mat(0xe9cf87 if i in (19,35,48,49) else h),10)
        if i in (17,25,29,34,48,53):ring_seam(tree,z2,m,.0027)
    else:
        stitch_ring(tree,z2,m,18,.0027)
    # Additional woven bands, shell edging, and distinct local accents.
    if i in (44,45,46):
        for z in (z1+.013,z1+.024,z2+.025):ring_seam(tree,z,mat(0xd6b478),.0024)
    if i==16:
        ring_seam(tree,.047,mat(0xe3b478),.003)
    if i==20:
        for j in range(7):
            a=TAU*j/7
            p=radial(tree,a,.058,.003)
            if p is not None:sphere("Flower centre bead",p,.009,mat(0xffd56a))
    if i==23:
        for z in (.084,.151,.227,.287):ring_seam(tree,z,mat(0xf6a859),.003)
    if i==26:
        for j in range(6):
            a=TAU*j/6
            sphere("Filter ventilation",(.222,-(.02+.035*math.sin(a)),-.134+.035*math.cos(a)),.006,mat(0x24272b))
    if i==37:
        for sign in (-1,1):
            torus("Ear cup trim",(0,-.205*sign,-.05),.050,.004,mat(0xd7c1ff),normal=(0,sign,0))
    if i==43:
        for sign in (-1,1):curve("Tassel frays",[(.19,.19*sign,.015),(.186,.188*sign,-.008),(.192,.19*sign,-.027)],.003,mat(0xf6d071))
    if i==52:
        ring_seam(tree,.074,mat(0xeeb2b9),.0038)
    if i==53:
        torus("Saucer thin luminous trim",(0,0,.07),.235,.003,mat(0xc9ece6))

def hex_color(mat):
    if mat:
        n=mat.name.split('.')[0]
        if n.startswith('c') and len(n)==7:
            try:return int(n[1:],16)
            except ValueError:pass
    return 0xffffff
def export_hat(i,objects):
    # Packed mesh groups are keyed by the original sRGB material. 3 float
    # positions + 3 normals per vertex, little endian indices, no runtime OBJ.
    groups={}
    dg=bpy.context.evaluated_depsgraph_get()
    for ob in objects:
        if ob.type not in {'MESH','CURVE'}:continue
        evalob=ob.evaluated_get(dg);mesh=evalob.to_mesh()
        if not mesh:continue
        mesh.calc_loop_triangles()
        world=evalob.matrix_world; normalmatrix=world.to_3x3().inverted_safe().transposed()
        corners=mesh.corner_normals
        for tri in mesh.loop_triangles:
            m=mesh.materials[tri.material_index] if tri.material_index<len(mesh.materials) else None
            color=hex_color(m)
            data=groups.setdefault(color,[[],[],{}])
            verts,indices,seen=data
            for li in tri.loops:
                vertex=mesh.vertices[mesh.loops[li].vertex_index]
                p=world@vertex.co; n=(normalmatrix@corners[li].vector).normalized()
                value=(p.x,p.z,-p.y,n.x,n.z,-n.y)
                key=tuple(round(v,6) for v in value)
                idx=seen.get(key)
                if idx is None:
                    idx=len(verts)//6;seen[key]=idx;verts.extend(value)
                indices.append(idx)
        evalob.to_mesh_clear()
    path=out/f'Hat-{i}.hat'
    with path.open('wb') as f:
        f.write(struct.pack('<4sI',b'YAGH',len(groups)))
        for color,(verts,indices,_) in sorted(groups.items()):
            f.write(struct.pack('<III',color,len(verts)//6,len(indices)))
            f.write(array.array('f',verts).tobytes())
            f.write(array.array('I',indices).tobytes())
    count=sum(len(v[1])//3 for v in groups.values())
    return count, path.stat().st_size

ids=sorted(set(int(p.stem.split('-')[-1]) for p in src.glob('Hat-*.obj')) | {54})
wanted=set(map(int,sys.argv[sys.argv.index("--")+4:])) if len(sys.argv)>sys.argv.index("--")+4 else set(ids)
manifest={}
for i in sorted(wanted):
    existing=set(bpy.context.scene.objects)
    if (src/f'Hat-{i}.obj').exists():
        bpy.ops.wm.obj_import(filepath=str(src/f'Hat-{i}.obj'),forward_axis='Y',up_axis='Z')
    original=list(set(bpy.context.scene.objects)-existing)
    bpy.context.view_layer.update()
    refine(i,original)
    bpy.context.view_layer.update()
    current=[o for o in bpy.context.scene.objects if o not in existing]
    enlarge_c(i,current,sphere,mat)
    bpy.context.view_layer.update()
    hollow_hat(i,current,mat)
    bpy.context.view_layer.update()
    count,size=export_hat(i,current)
    # Organize editable Blender source in separate collections, arranged as
    # a catalogue only after exporting unchanged crown-relative coordinates.
    collection=bpy.data.collections.new(f'Hat {i:02d}')
    bpy.context.scene.collection.children.link(collection)
    for ob in current:
        for coll in list(ob.users_collection):coll.objects.unlink(ob)
        collection.objects.link(ob)
        ob.location.x+=((i-1)%9)*.85
        ob.location.y+=((i-1)//9)*.85
    manifest[str(i)]={'triangles':count,'bytes':size,'objects':len(current)}
    print(f'HAT_BLENDER {i:02d} triangles={count} bytes={size} objects={len(current)}',flush=True)
(out/'manifest.json').write_text(json.dumps(manifest,indent=2))
if len(wanted)==len(ids):
    bpy.ops.wm.save_as_mainfile(filepath=str(blend),compress=True)
print(f'BLENDER_HATS_OK {len(manifest)}',flush=True)
