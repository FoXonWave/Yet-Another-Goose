"""Original enlarged fantasy hats, full-head helmets and fit refinements.
Blender +X points forward to the bill, +Y is across the head, +Z is up.
"""
import math
from mathutils import Matrix
TAU=2*math.pi

# Existing OBJ imports are not globally rescaled: only specified designs.
# All components share the same object-space sizing so decorations stay attached.
ENLARGEMENTS={
 6:(1.24,1.24,1.08), # wizard: longer brim
 7:(1.25,1.25,1.28), # witch: full brim and taller curling cone
 9:(1.30,1.30,1.14), # broad pirate tricorn
 12:(1.08,1.08,1.04), # beret with a distinct large stem
 18:(1.24,1.24,1.23), # chef
 19:(1.22,1.22,1.18), # kabuto
 29:(1.22,1.22,1.18), # engineer
 30:(1.22,1.24,1.16), # medic
 43:(1.22,1.22,1.15), # graduate
 48:(1.35,1.18,1.20), # firefighter longer in direction of bill
 52:(1.38,1.38,1.35), # cake
 53:(1.38,1.38,1.30), # UFO
}

def remodel_c(i,mesh_obj,clean_mesh,sphere,curve,torus,mat):
    if i not in (34,54):return False
    def mesh(name,verts,faces,col):
        ob=mesh_obj(name,verts,faces,col);clean_mesh(ob);return ob

    def shell(name,rings,col,thickness=.012,segments=96):
        """Hollow elliptical shell; each ring defines an independent cutout.
        Ring tuple = center-X, semi-axis X/Y, elevation, front half-opening.
        Both surfaces and cut edges are real geometry.
        """
        verts=[];faces=[]
        for inner in (0,thickness):
            for cx,rx,ry,z,cut in rings:
                for k in range(segments+1):
                    a=cut+(TAU-2*cut)*k/segments
                    verts.append((cx+(rx-inner)*math.cos(a),(ry-inner)*math.sin(a),z-inner*.33))
        n=segments+1;N=n*len(rings)
        for layer in (0,N):
            for j in range(len(rings)-1):
                for k in range(segments):
                    a=layer+j*n+k;f=(a,a+1,a+n+1,a+n)
                    faces.append(f if layer==0 else tuple(reversed(f)))
        for j in (0,len(rings)-1):
            for k in range(segments):
                a=j*n+k;faces.append((a,a+N,a+1+N,a+1))
        for k in (0,segments):
            for j in range(len(rings)-1):
                a=j*n+k;faces.append((a,a+n,a+n+N,a+N))
        return mesh(name,verts,faces,col)

    def band(name,profile,material,cx=0,sy=1):
        verts=[];faces=[];n=96
        for r,z in profile:
            for i in range(n):
                a=TAU*i/n;verts.append((cx+r*math.cos(a),sy*r*math.sin(a),z))
        for j in range(len(profile)-1):
            for k in range(n):
                a=j*n+k;b=j*n+(k+1)%n;faces.append((a,b,b+n,a+n))
        return mesh(name,verts,faces,material)

    if i==34:
        # A full great-helm follows the skull down to its neck, not simply
        # an open cap on top. The broad visor has a real bill aperture and
        # narrow recessed eye-slit, so the real goose bill remains usable.
        steel=mat(0x91a3ad);dark=mat(0x566a75);bright=mat(0xdbe7e8)
        black=mat(0x28363d);gold=mat(0xc7a05b);red=mat(0xa82d37)
        rings=[(-.045,.177,.176,-.275,.80),(-.035,.226,.223,-.221,.68),
               (-.025,.245,.225,-.128,.65),(-.020,.242,.221,-.027,.62),
               (-.026,.226,.204,.069,.45),(-.040,.196,.174,.152,.22),
               (-.050,.125,.113,.213,.05),(-.05,.027,.027,.246,.015)]
        shell("Full hollow tournament great-helm",rings,steel,thickness=.017)
        # Visor plates bridge the front. High dark channel separates two plates.
        def visor(name,rows,col):
            verts=[];faces=[];n=40
            for z,rx,span in rows:
                for k in range(n+1):
                    a=-span+2*span*k/n
                    verts.append((-.02+rx*math.cos(a),.218*math.sin(a),z-.015*math.cos(a)))
            for j in range(len(rows)-1):
                for k in range(n):
                    a=j*(n+1)+k;faces.append((a,a+1,a+n+2,a+n+1))
            # Real 1.2mm outer sheet with narrow rolled edges.
            obj=mesh(name,verts,faces,col);mod=obj.modifiers.new("Visor thickness",'SOLIDIFY');mod.thickness=.012
            return verts
        upper=visor("Armoured brow",[(.060,.230,.68),(.020,.252,.75),(-.043,.266,.78)],bright)
        # Lower visor starts after eye slit and terminates above bill.
        lower=visor("Lower slotted faceplate",[(-.081,.263,.78),(-.120,.263,.70),(-.151,.238,.52)],steel)
        for z,r,span in [(-.043,.266,.78),(-.081,.263,.78),(-.151,.238,.52)]:
            curve("Rolled visor edge",[(-.02+r*math.cos(a),.218*math.sin(a),z-.015*math.cos(a)) for a in [-span+2*span*k/40 for k in range(41)]],.007,bright)
        # A blackened inner eye channel shows beneath the intentional eye slit.
        visor("Recessed visor eye channel",[(-.042,.248,.77),(-.085,.248,.77)],black)
        for s in (-1,1):
            sphere("Riveted visor hinge",(-.025,.211*s,-.027),1,dark,(.043,.022,.043))
            sphere("Gold hinge pin",(-.025,.229*s,-.027),.018,gold,(1,.45,1))
            edge=[(cx+rx*math.cos(cut),s*ry*math.sin(cut),z) for cx,rx,ry,z,cut in rings[:5]]
            curve("Rolled cheek / bill opening rim",edge,.009,bright)
            for z in (-.201,-.145):
                sphere("Flush cheek rivet",(-.11,s*.206,z),.011,gold,(1,.45,1))
        # Narrow red plume, swept to rear, leaves dome clearly readable.
        curve("Raised steel crown ridge",[(-.22,0,.129),(-.17,0,.203),(-.052,0,.251),(.06,0,.207)],.015,dark)
        for j in range(13):
            t=j/12; x=-.052-.20*t;z=.249+.103*math.sin(t*math.pi*.85)
            sphere("Crimson overlapping crest feather",(x,0,z),1,red,(.045,.025,.058))
        return True

    if i==54:
        # A larger drake helmet with a true short neck, white collar and
        # substantial golden bill. It envelops the goose's own bill in the
        # neutral pose instead of stacking a little decoy above it.
        emerald=mat(0x226951);green=mat(0x34886b);deep=mat(0x175849)
        creme=mat(0xf6efe0);warm=mat(0xe8b842);amber=mat(0xc58a22)
        black=mat(0x172628);glint=mat(0xf6f4dc)
        rings=[(-.189,.153,.158,-.490,.014),(-.176,.157,.164,-.450,.014),
               (-.160,.161,.169,-.409,.014),(-.136,.168,.173,-.370,.014),(-.126,.174,.181,-.338,.014),
               (-.105,.183,.192,-.294,.09),(-.075,.220,.222,-.240,.38),
               (-.045,.266,.258,-.164,.53),(-.031,.280,.270,-.063,.54),
               (-.031,.277,.261,.054,.24),(-.040,.247,.238,.140,.08),
               (-.055,.207,.197,.214,.035),(-.062,.146,.145,.268,.025),
               (-.060,.065,.062,.299,.018),(-.055,.009,.009,.307,.01)]
        hood=shell("Hollow larger emerald drake helmet and short neck",rings,emerald,thickness=.015)
        # The extension below the green head is an integral warm-white
        # collar, not an extra green neck ending in a narrow white stripe.
        # Color the lower faces of the same manifold shell so the boundary
        # is flush and there are no overlapping surfaces or gaps.
        hood.data.materials.append(creme)
        for face in hood.data.polygons:
            if max(hood.data.vertices[index].co.z for index in face.vertices)<=-.293:
                face.material_index=1
        # Smooth head silhouette without ears or exposed feather bumps.
        # The only remaining additions are the minimal dark eyes.
        for s in (-1,1):
            sphere("Moulded drake eye",(.111,s*.249,-.025),1,black,(.046,.025,.046))
            sphere("Eye light",(.128,s*.270,-.008),.012,glint,(1,.55,1))
        # Rounded duck bill built as one closed loft. The lower face is deeper
        # underneath the head to surround the original orange bill all the way
        # to its tip. At the far front it turns up subtly, like a mallard.
        # (x, z-centre, half-width across face, half-height)
        bill=[(.120,-.169,.030,.045),(.151,-.176,.108,.074),(.197,-.182,.150,.082),
              (.248,-.191,.163,.085),(.315,-.204,.161,.094),(.373,-.219,.151,.098),
              (.425,-.228,.140,.090),(.477,-.232,.126,.069),(.526,-.230,.102,.047),
              (.548,-.225,.070,.032),(.560,-.220,.025,.016),(.562,-.219,.004,.004)]
        verts=[];faces=[];n=72
        for x,z,w,h in bill:
            for k in range(n):
                a=TAU*k/n
                verts.append((x,w*math.cos(a),z+h*math.sin(a)))
        for j in range(len(bill)-1):
            for k in range(n):
                a=j*n+k;q=j*n+(k+1)%n;faces.append((a,q,q+n,a+n))
        faces.extend([tuple(reversed(range(n))),tuple(range((len(bill)-1)*n,len(bill)*n))])
        mesh("Large full-length moulded golden mallard bill",verts,faces,warm)
        # A restrained rounded seam suggests upper/lower lip without adding
        # any second beak geometry, and paired nostrils are shallow marks.
        for s in (-1,1):
            curve("Subtle drake mouth seam",[(.208,s*.143,-.210),(.261,s*.154,-.224),(.318,s*.152,-.237),(.374,s*.142,-.255),(.422,s*.134,-.258),(.474,s*.120,-.256),(.528,s*.093,-.244)],.0036,amber)
            sphere("Recessed sculpted nostril",(.264,s*.076,-.118),1,amber,(.023,.012,.005))
        return True
    return False

def enlarge_c(i,objects,sphere,mat):
    """Shared whole-model sizing preserves seams, patches and decorations."""
    if i==12:
        # Larger visible top stem, with a rounded dark-red wool end.
        stem=sphere("Pronounced soft beret top stem",(-.030,-.010,.150),1,mat(0x9b2529),(.033,.031,.049))
        objects.append(stem)
    if i==30:
        # Larger, continuous red medical emblem. Its shallow relief makes it
        # distinguishable on the small desktop model rather than lost in white.
        import bpy
        # Construct true beveled boxes directly in the Blender coordinates.
        for name,scale in [("Large vertical red-cross bar",(.012,.020,.073)),("Large horizontal red-cross bar",(.012,.073,.020))]:
            bpy.ops.mesh.primitive_cube_add(size=2,location=(.181,0,.078))
            ob=bpy.context.object;ob.name=name;ob.scale=scale;ob.data.materials.append(mat(0xe34742))
            mod=ob.modifiers.new("Rounded red emblem edge",'BEVEL');mod.width=.12;mod.segments=3
            objects.append(ob)
    if i in ENLARGEMENTS:
        import bpy
        bpy.context.view_layer.update()
        m=Matrix.Diagonal((*ENLARGEMENTS[i],1))
        for ob in objects:
            ob.matrix_world=m@ob.matrix_world
