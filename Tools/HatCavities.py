"""Carve wearable recesses from existing solid sculpted hat geometry.

+X is forward; +Z up. Only genuine hats with closed/downward-facing centers
are processed. Open shells, separate ears, rings and decorative props remain
bit-for-bit untouched by the export pipeline.
"""
import bpy
import bmesh
import math
from mathutils import Vector

# Radius along bill, radius across head, shoulder at mouth, pocket ceiling,
# matching inner fabric/lining. Dimensions are crown-relative AFTER fit scale
# in HatRemodelsC.enlarge_c. The pocket tapers smoothly into the crown, never
# through the exterior. Tall hats get deeper pockets.
CAVITIES={
 1:(.136,.126,.035,.120,0xb86e66), # Santa
 5:(.144,.136,.045,.140,0x536753), # Teemo
 6:(.145,.134,.032,.171,0x34466b), # wizard
 7:(.150,.139,.035,.171,0x42394e), # witch
 9:(.148,.135,.034,.142,0x342e30), # tricorn
10:(.147,.132,.040,.208,0x7d4b2d), # cowboy
11:(.136,.124,.028,.126,0x607592), # sailor
12:(.132,.122,.026,.090,0x963c42), # beret
13:(.153,.136,.044,.170,0x284b79), # baseball
14:(.162,.145,.070,.237,0x245a5c), # beanie
15:(.151,.134,.090,.348,0x211e28), # top hat
17:(.144,.137,.006,.159,0x747f8b), # astronaut
18:(.154,.139,.057,.240,0xbdb1a2), # chef
19:(.149,.138,.042,.188,0x776046), # kabuto
21:(.139,.131,.024,.154,0x4f8145), # frog
22:(.137,.127,.009,.182,0x776456), # ushanka
24:(.139,.129,.015,.138,0x646975), # scout
25:(.139,.132,.006,.149,0x53634c), # soldier
26:(.129,.125,-.016,.139,0x354047), # pyro
27:(.137,.128,.010,.155,0x48434e), # demoman
28:(.141,.130,.025,.175,0x53484d), # heavy
29:(.153,.143,.040,.212,0x9c722e), # engineer
30:(.144,.132,.030,.154,0xa5a7af), # medic
31:(.133,.121,.029,.132,0x69523b), # sniper
32:(.120,.113,-.020,.123,0x413d44), # spy
33:(.141,.128,.020,.148,0x6b553d), # detective
35:(.139,.126,.025,.165,0x7b7465), # viking
36:(.133,.122,.021,.132,0x75484b), # jester
40:(.136,.125,.013,.128,0xa8673f), # fox hood
41:(.143,.129,.025,.163,0x878686), # panda
42:(.138,.125,.020,.157,0x634837), # aviator
43:(.151,.136,.035,.130,0x38343f), # graduate
44:(.136,.124,.025,.120,0xa98b4d), # straw
46:(.140,.128,.018,.157,0xa9874a), # sombrero
47:(.136,.126,.036,.123,0x63785a), # Panama
48:(.155,.139,.045,.224,0x8e4033), # firefighter
49:(.142,.129,.026,.145,0x40516b), # police
50:(.121,.114,.012,.079,0x913d42), # bandana/cap
51:(.137,.127,.020,.142,0xb66b89), # party hat
}
# Existing ring, ear, horn, halo, crown, mushroom, cone, full shell, headphones,
# kasa, cake, UFO and mallard helmet were designed hollow/open or as props.

def _cutter(i,values,mat):
    rx,ry,shoulder,ceiling,lining=values
    n=80
    # Beveled mouth and elliptical dome, closed well below the lowest head
    # fitting. The smooth profile keeps a visibly recessed underside.
    rows=[(-.74,1), (shoulder-.014,1), (shoulder,1)]
    for j in range(1,17):
        a=math.pi/2*j/17
        rows.append((shoulder+(ceiling-shoulder)*math.sin(a),math.cos(a)))
    rows.append((ceiling,.002))
    verts=[(rx*r*math.cos(math.tau*j/n),ry*r*math.sin(math.tau*j/n),z) for z,r in rows for j in range(n)]
    faces=[]
    for k in range(len(rows)-1):
        for j in range(n):
            q=(j+1)%n;faces.append((k*n+j,k*n+q,(k+1)*n+q,(k+1)*n+j))
    faces.extend([tuple(range(n-1,-1,-1)),tuple((len(rows)-1)*n+j for j in range(n))])
    m=bpy.data.meshes.new("Head pocket cutting solid");m.from_pydata(verts,[],faces);m.update()
    bm=bmesh.new();bm.from_mesh(m);bmesh.ops.recalc_face_normals(bm,faces=list(bm.faces));bm.to_mesh(m);bm.free()
    ob=bpy.data.objects.new("Temporary head pocket",m)
    bpy.context.scene.collection.objects.link(ob)
    for poly in m.polygons:poly.use_smooth=len(poly.vertices)==4
    m.materials.append(mat(lining))
    return ob

def hollow_hat(i,objects,mat):
    if i not in CAVITIES:return 0
    values=CAVITIES[i];rx,ry,shoulder,ceiling,lining=values
    tool=_cutter(i,values,mat)
    count=0
    cutIndex=0
    bpy.context.view_layer.update()
    try:
        for ob in list(objects):
            if ob.type!='MESH' or not ob.data.polygons:continue
            bounds=[ob.matrix_world@Vector(co) for co in ob.bound_box]
            lo=Vector(tuple(min(v[k] for v in bounds) for k in range(3)))
            hi=Vector(tuple(max(v[k] for v in bounds) for k in range(3)))
            if lo.x>=rx or hi.x<=-rx or lo.y>=ry or hi.y<=-ry or lo.z>=ceiling or hi.z<=-.74:continue
            # Avoid cutting outer trim touching only a corner of the AABB;
            # boolean disjoint results are otherwise geometrically identical.
            # Compound cloth hats can have overlapping crown lobes. Offset
            # successive cutting surfaces by a sub-millimetric amount so
            # separate materials never leave coplanar duplicate lining faces.
            shift=(cutIndex%12)*.0007
            tool.location.z=shift
            tool.scale=Vector((1+shift*2,1+shift*2,1))
            cutIndex+=1
            bpy.context.view_layer.update()
            old=ob.data
            oldCount=len(old.polygons)
            mod=ob.modifiers.new("Head-shaped inner recess","BOOLEAN")
            mod.object=tool;mod.operation='DIFFERENCE';mod.solver='EXACT'
            if hasattr(mod,'use_hole_tolerant'):mod.use_hole_tolerant=True
            if hasattr(mod,'material_mode'):mod.material_mode='TRANSFER'
            bpy.context.view_layer.objects.active=ob
            try:
                bpy.ops.object.modifier_apply(modifier=mod.name)
            except RuntimeError as err:
                print("CAVITY_SKIP",i,ob.name,str(err),flush=True)
                if mod.name in ob.modifiers:ob.modifiers.remove(mod)
                continue
            if len(ob.data.polygons)==0:
                # A wholly internal patch is entirely clipped. Preserve
                # distinct exterior pieces if a non-manifold boolean failed.
                inside=all(v.z<ceiling and (v.x/rx)**2+(v.y/ry)**2<1.0 for v in bounds)
                if inside:
                    objects.remove(ob);bpy.data.objects.remove(ob,do_unlink=True);count+=1
                else:
                    # Blender usually won't produce an empty result unless
                    # the part is entirely inside; don't silently drop trim.
                    print("CAVITY_EMPTY",i,ob.name,oldCount,flush=True)
                    if old.name in bpy.data.meshes:ob.data=old
            elif len(ob.data.polygons)!=oldCount:
                count+=1
    finally:
        bpy.data.objects.remove(tool,do_unlink=True)
    print("HAT_CAVITY",i,count,flush=True)
    return count
