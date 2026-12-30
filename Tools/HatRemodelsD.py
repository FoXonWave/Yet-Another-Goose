"""Four sculpted original accessories. Coordinate space: +X forward, +Z up.

Seams and silhouette details are modeled rather than relying on a texture,
so the same geometry can be used by the SceneKit mesh library and thumbnails.
"""
import math
from mathutils import Vector

TAU=math.tau

def remodel_d(i,mesh_obj,clean_mesh,sphere,curve,torus,mat):
    if i not in {10,13,14,15}:
        return False

    def mesh(name,verts,faces,col):
        obj=mesh_obj(name,verts,faces,col)
        clean_mesh(obj)
        return obj

    def rings(name,rows,col,seg=80,closed=False,caps=True):
        """Rows are ring parametrizations with matching sample counts."""
        verts=[p(TAU*j/seg) for p in rows for j in range(seg)]
        faces=[]
        for k in range(len(rows) if closed else len(rows)-1):
            l=(k+1)%len(rows)
            for j in range(seg):
                q=(j+1)%seg
                faces.append((k*seg+j,k*seg+q,l*seg+q,l*seg+j))
        if not closed and caps:
            faces += [tuple(range(seg-1,-1,-1)),tuple((len(rows)-1)*seg+j for j in range(seg))]
        return mesh(name,verts,faces,col)

    def spin(name,profile,col,xy=(1,1),offset=(0,0,0),seg=80,closed=False):
        return rings(name,[(lambda a,r=r,z=z:(offset[0]+r*xy[0]*math.cos(a),offset[1]+r*xy[1]*math.sin(a),z+offset[2])) for r,z in profile],col,seg,closed)

    def outline(name,fn,col,width=.0035,n=80):
        return curve(name,[fn(TAU*j/n) for j in range(n)],width,col,True)

    def stitch_ring(name,fn,col,width=.0015,n=38):
        for j in range(n):
            a=TAU*j/n
            curve(name,[fn(a+TAU*t/n) for t in (-.25,0,.25)],width,col)

    if i==10:
        # Full cattleman-style western hat: a continuous sculpted leather
        # brim with rolled sides, concave saddle front, and dented tall crown.
        leather=mat(0xab6d38);crown=mat(0x9b5e30);underside=mat(0x85502c)
        rolled=mat(0x754026);welt=mat(0xc48b50);thread=mat(0xe2b17a)
        strap=mat(0x493126);buckle=mat(0xd3a052);pin=mat(0xf1cb86)
        def brim(t,a,dz=0):
            x=(.168+.177*t)*math.cos(a)
            y=(.151+.137*t)*math.sin(a)
            z=.010+.130*(t**2.55)*(abs(math.sin(a))**4)-.043*t*t*math.cos(a)**2+.010*t*math.cos(a)+dz
            return (x,y,z)
        n=80
        rows=[(lambda a,t=t,dz=dz:brim(t,a,dz)) for t,dz in [(0,-.012),(.25,-.012),(.55,-.012),(.78,-.011),(.94,-.010),(1,-.006),(1,.001),(.97,.007),(.83,.010),(.59,.010),(.30,.009),(0,.007)]]
        rings("Continuous sculpted turned western brim",rows,leather,n,True)
        outline("Dark burnished rolled leather edge",lambda a:brim(.994,a,.002),rolled,.007)
        outline("Fine brim leather welt",lambda a:brim(.94,a,.011),welt,.004)
        stitch_ring("Western hat brim saddle stitch",lambda a:brim(.905,a,.013),thread,.0015,60)
        # sculpt the crown with cheek dents and the long crease down its top.
        # z values at the uppermost crown vary by angle; no floating cap.
        def crownrow(rx,ry,z,crease=0,pinch=0,offset=0):
            def fn(a):
                c,s=math.cos(a),math.sin(a)
                # The forward crease pinches both sides of the front crown.
                pin=1-pinch*max(0,c)**2*abs(s)
                return (offset+rx*c,ry*s*pin,z-crease*(abs(c)**2)+.008*pinch*c)
            return fn
        profiles=[
            (.155,.145,-.013,0,0,0),(.185,.162,.018,0,0,0),
            (.183,.160,.049,0,.02,0),(.177,.155,.103,0,.12,-.004),
            (.171,.148,.177,.005,.26,-.007),(.170,.148,.244,.014,.30,-.012),
            (.151,.136,.286,.022,.28,-.017),(.125,.108,.300,.033,.20,-.020),
            (.084,.068,.294,.038,.1,-.023),(.040,.036,.276,.035,0,-.025),
            (.007,.007,.247,.006,0,-.026)]
        rings("Tall hand-creased cattleman crown",[crownrow(*p) for p in profiles],crown,80)
        # Two curved highlights follow the parallel creases on the top.
        for s in (-1,1):
            curve("Shaped cattleman crown crease", [(-.142,s*.044,.271),(-.099,s*.060,.283),(-.037,s*.072,.286),(.03,s*.061,.282),(.090,s*.045,.269)],.004,welt)
        band=[(.180,.042),(.184,.049),(.182,.084),(.177,.091),(.174,.087),(.178,.049)]
        spin("Fitted dark leather hat band",band,strap,xy=(1,.898),offset=(-.003,0,0),closed=True)
        for z,r in ((.050,.184),(.084,.182)):
            outline("Hatband stitched piping",lambda a,z=z,r=r:(-.003+r*math.cos(a),r*.902*math.sin(a),z),welt,.0034)
        stitch_ring("Contrasting hatband stitches",lambda a:(-.003+.183*math.cos(a),.167*math.sin(a),.064),thread,.0017,34)
        # Oval side buckle with inset brass pin. Kept on one side so the
        # silhouette does not look like a flat decorative frontal badge.
        curve("Oval brass belt buckle",[(.040+.037*math.cos(TAU*j/36),-.171,.067+.022*math.sin(TAU*j/36)) for j in range(36)],.0055,buckle,True)
        curve("Buckle pin",[(.008,-.177,.067),(.075,-.177,.067)],.0031,pin)
        sphere("Hatband rivet",(.128,-.123,.068),.007,buckle,(1,1,.65))
        return True

    if i==13:
        # Full six-panel cap with a true extended curved bill, overlapping
        # underside, fine double parallel topstitching, button and vents.
        fabric=mat(0x365c91);front=mat(0x416fa7);seam=mat(0x25446f)
        stitch=mat(0x91acd4);bill=mat(0x31578a);rim=mat(0x244568)
        inner=mat(0x172c45);white=mat(0xefeee8)
        cx=-.017;rx=.200;ry=.178;height=.205
        def cap(t,a,delta=0):
            # slight sewn panel channels between each sixth of the cap
            scallop=1-.012*(1+math.cos(6*a))
            return (cx+(rx*math.sin(t)*scallop+delta)*math.cos(a),
                    (ry*math.sin(t)*scallop+delta)*math.sin(a),
                    .024+(height+delta)*math.cos(t)-.006*math.sin(t)*math.cos(a))
        # Generate crown topology from crown to a slight flared hem.
        rows=[(lambda a,t=t:cap(t,a)) for t in [.035,.12,.26,.40,.55,.70,.86,1.02,1.17,1.32,1.44,1.53,1.57,1.61]]
        rings("Soft six panel baseball cap crown",rows,fabric,96)
        # subtle bottom cuff ends just around the goose head
        spin("Tailored lower sweatband",[(.192,-.010),(.198,-.005),(.198,.019),(.192,.024),(.187,.018),(.187,-.008)],seam,xy=(1,.89),offset=(cx,0,0),closed=True)
        # Long bill front: true shape, taper at the corner, curvature across
        # the width. Inner arc covers part of crown, outer expands only near +X.
        def visor(t,a,dz=0):
            c=math.cos(a);q=math.sin(a)
            extend=.198+(.19*t*(max(0,c)**.65))
            x=cx+extend*c
            y=(.171+.023*t)*q
            z=.011-.021*t-.046*abs(q)**2*t+.018*math.cos(a)+dz
            return (x,y,z)
        n=49
        v=[visor(t,-1.29+2.58*j/(n-1),dz) for t,dz in [(0,.006),(.25,.008),(.55,.008),(.82,.007),(1,.003)] for j in range(n)]
        top=len(v)
        v += [(x,y,z-.014) for x,y,z in v]
        faces=[(k*n+j,k*n+j+1,(k+1)*n+j+1,(k+1)*n+j) for k in range(4) for j in range(n-1)]
        faces += [tuple(top+x for x in reversed(f)) for f in list(faces)]
        for a,b in [(j,j+1) for j in range(n-1)]+[(4*n+j,4*n+j+1) for j in range(n-1)]+[(j*n,(j+1)*n) for j in range(4)]+[(j*n+n-1,(j+1)*n+n-1) for j in range(4)]:
            faces.append((a,b,b+top,a+top))
        mesh("Sculpted extended baseball visor",v,faces,bill)
        curve("Soft visor rim",[visor(1,-1.29+2.58*j/60,-.003) for j in range(61)],.0045,rim)
        for t in (.78,.88,.95):
            curve("Fine concentric topstitched visor",[visor(t,-1.19+2.38*j/50,.010) for j in range(51)],.0019,stitch)
        for j in range(6):
            a=TAU*j/6+math.pi/6
            curve("Tailored panel seam",[cap(t,a,.0029) for t in [.07+k*1.49/34 for k in range(35)]],.0032,seam)
            for offset in (-.026,.026):
                curve("Fine parallel panel topstitching",[cap(t,a+offset,.0033) for t in [.18+k*1.36/30 for k in range(31)]],.00125,stitch)
            # Round embroidered ventilation eyelet flush to the panel.
            theta=.84;vent=Vector(cap(theta,a+.18,.0035));normal=Vector((math.sin(theta)*math.cos(a+.18),math.sin(theta)*math.sin(a+.18),math.cos(theta))).normalized()
            torus("Embroidered ventilation eyelet",vent,.008,.0018,seam,normal=normal)
            sphere("Vent interior",vent,.005,inner,(1,1,.5))
        sphere("Cloth-covered crown button",(cx,0,.230),.021,bill,(1,1,.48))
        # Minimal embroidered chevron logo at the center of front panel.
        def logo(y,z):
            t=math.acos(max(-1,min(1,(z-.024)/height)))
            a=math.asin(max(-.9,min(.9,y/(ry*math.sin(t)))))
            return cap(t,a,.005)
        for dy in (-.026,.026):
            curve("Original small embroidery logo",[logo(-.021+dy,.125),logo(dy,.163),logo(.021+dy,.125)],.005,white)
        return True

    if i==14:
        # A chunky winter beanie with continuous real ribbing and cable knit.
        # Knitted surface contours are integrated into crown vertices; yarn
        # stitches and pom tuft shapes remain readable even at tiny scale.
        wool=mat(0x2c7776);woolDark=mat(0x235b60);woolLight=mat(0x428d88)
        cuff=mat(0x315f85);rib=mat(0x4b789b);thread=mat(0x74a9ac)
        cream=mat(0xf1e6cc);creamShade=mat(0xd3c8b4);creamLight=mat(0xfff3da)
        def knitrow(rx,ry,z,wave=.006,phase=0,center=0):
            def fn(a):
                r=wave*math.cos(28*a+phase)
                return (center+(rx+r)*math.cos(a),(ry+r)*math.sin(a),z)
            return fn
        rows=[(.167,.158,-.022,.004,0,0),(.195,.181,.016,.007,0,-.004),
              (.202,.189,.060,.007,.15,-.009),(.205,.190,.114,.008,.55,-.012),
              (.203,.190,.166,.007,.9,-.019),(.186,.173,.220,.008,1.1,-.029),
              (.151,.143,.269,.006,1.3,-.039),(.110,.100,.298,.004,1.5,-.047),
              (.054,.052,.317,.003,1.8,-.051),(.009,.009,.322,.001,2,-.051)]
        rings("Chunky rounded wool cap with ribbed profile",[knitrow(*p) for p in rows],wool,112)
        # A distinct folded twice cuff, ring profiles are physically ribbed.
        cuffrows=[(.190,.177,-.026,.004,0,-.004),(.212,.197,-.016,.006,0,-.004),
                  (.217,.201,-.003,.007,0,-.004),(.218,.202,.051,.007,0,-.005),
                  (.213,.197,.073,.006,0,-.005),(.201,.186,.082,.004,0,-.005),
                  (.193,.178,.064,.003,0,-.005),(.187,.174,-.014,.002,0,-.004)]
        rings("Thick soft rolled knit cuff",[knitrow(*p) for p in cuffrows],cuff,112,True)
        for j in range(28):
            a=TAU*j/28
            curve("Raised wool cuff rib",[(-.005+r*math.cos(a),r*.94*math.sin(a),z) for r,z in ((.211,-.014),(.225,-.002),(.227,.024),(.224,.052),(.217,.064))],.0049,rib)
        # knit-like V loops arranged in a staggered pattern around the crown.
        for level,(rx,ry,z,phase,center) in enumerate([(.204,.191,.091,.4,-.011),(.206,.192,.124,.7,-.014),(.204,.190,.157,.9,-.018),(.196,.185,.191,1.0,-.024),(.179,.169,.225,1.2,-.030),(.151,.143,.259,1.3,-.039),(.115,.109,.285,1.5,-.044)]):
            for j in range(24 if level<4 else 18):
                a=TAU*(j+0.5*(level%2))/(24 if level<4 else 18)
                # stitch sits on the outer surface of the wool: generous
                # consistent offset allowing for sculpted rib fluctuations.
                def pt(d,zoff):
                    th=a+d
                    r=.009+.004*math.cos(28*th+phase)
                    return (center+(rx+r)*math.cos(th),(ry+r)*math.sin(th),z+zoff)
                col=woolLight if (j+level)%3 else thread
                curve("Soft V-shaped knit loop",[pt(-.043,.012),pt(-.02,.003),pt(0,-.007),pt(.022,.004),pt(.043,.012)],.0024,col)
        # Pom-pom is a single plush silhouette with small restrained tufts.
        sphere("Full round wool pom",(-.052,0,.338),.069,cream,(1,1,.98))
        for j in range(20):
            z=1-2*(j+.5)/20;a=j*math.pi*(3-math.sqrt(5))
            r=math.sqrt(max(0,1-z*z));x=r*math.cos(a);y=r*math.sin(a)
            sphere("Lush sculpted pom tuft",(-.052+x*.051,y*.051,.338+z*.051),.024,creamLight if j%3 else creamShade,(1,1,1.10))
        return True

    if i==15:
        # Tall, weighty, formal Victorian top hat, with a gently concave
        # waist, slightly wider crest and curled brim. Dark felt material
        # has a contrasting wine grosgrain band and understated ribbon bow.
        felt=mat(0x28252e);feltLight=mat(0x3c3743);feltShadow=mat(0x1e1c24)
        red=mat(0x873848);redLight=mat(0xb6525d);redDark=mat(0x562432)
        def brim(t,a,dz=0):
            c,s=math.cos(a),math.sin(a)
            return ((.165+.107*t)*c,(.151+.095*t)*s,.012+.045*t*t*s*s-.020*t*t*c*c+dz)
        rows=[(lambda a,t=t,dz=dz:brim(t,a,dz)) for t,dz in [(0,-.015),(.30,-.014),(.62,-.014),(.88,-.012),(.99,-.007),(1,0),(.97,.007),(.80,.011),(.48,.010),(0,.008)]]
        rings("Turned broad formal felt brim",rows,felt,88,True)
        outline("Rounded polished brim welt",lambda a:brim(.994,a,.002),feltLight,.006)
        outline("Fine inset brim binding",lambda a:brim(.90,a,.009),feltShadow,.0034)
        # tall crown has carefully beveled top and bottom, comfortable opening
        # at base is implied by its inner lip; no flattened cylinders.
        profile=[(.151,-.020),(.172,-.018),(.182,.002),(.185,.031),(.180,.066),
                 (.173,.117),(.169,.185),(.172,.252),(.181,.321),(.195,.371),
                 (.202,.391),(.199,.402),(.188,.415),(.149,.421),(.070,.423),(.006,.423)]
        spin("High sculpted felt crown",profile,felt,xy=(1,.91))
        outline("Soft crown rolled top edge",lambda a:(.194*math.cos(a),.1765*math.sin(a),.406),feltLight,.0045)
        band=[(.184,.040),(.186,.046),(.182,.095),(.179,.105),(.175,.102),(.179,.048)]
        spin("Wide satin claret ribbon",band,red,xy=(1,.92),closed=True)
        for r,z in [(.186,.048),(.181,.097)]:
            outline("Ribbon piping",lambda a,r=r,z=z:(r*math.cos(a),r*.92*math.sin(a),z),redLight,.0028)
        # Small realistic folded grosgrain ribbon loops near the side.
        for sign in (-1,1):
            sphere("Grosgrain tied bow fold",(-.04+sign*.044,-.174,.076),1,redDark,(.045,.013,.027))
            curve("Silk bow fold gleam",[(-.04+sign*.020,-.184,.075),(-.04+sign*.047,-.185,.091),(-.04+sign*.078,-.176,.079)],.003,redLight)
        sphere("Ribbon knot",(-.04,-.185,.075),1,red,(.017,.015,.020))
        return True
