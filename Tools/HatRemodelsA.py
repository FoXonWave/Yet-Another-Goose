"""Hand-shaped decorative hats. Coordinates: +X bill, +Y lateral, +Z up."""
import math
from mathutils import Vector
TAU=2*math.pi

def remodel_a(i, mesh_obj, clean_mesh, sphere, curve, torus, mat):
    if i not in (45,47,52,53):return False
    def lathe(name,profile,material,seg=64,wave=0,cap=True):
        verts=[];faces=[]
        for j,(r,z) in enumerate(profile):
            for k in range(seg):
                a=TAU*k/seg
                # Fade the slight fabric wave towards the middle of the crown.
                y=z+wave*(r/max(t[0] for t in profile))**3*math.cos(a*3+.4)
                verts.append((r*math.cos(a),r*math.sin(a),y))
        for j in range(len(profile)-1):
            for k in range(seg):
                a=j*seg+k;b=j*seg+(k+1)%seg;c=(j+1)*seg+(k+1)%seg;d=(j+1)*seg+k
                faces.append((a,b,c,d))
        if cap:
            faces.append(tuple(reversed(range(seg))))
            faces.append(tuple(range((len(profile)-1)*seg,len(profile)*seg)))
        ob=mesh_obj(name,verts,faces,material);clean_mesh(ob);return ob
    def ring_path(name,r,z,width,material,wave=0):
        pts=[(r*math.cos(TAU*j/72),r*math.sin(TAU*j/72),z+wave*math.cos(TAU*j/72*3+.4)) for j in range(72)]
        return curve(name,pts,width,material,True)
    def poly_shell(name,rings,material,seg=72):
        verts=[];faces=[]
        for r,zfun in rings:
            for k in range(seg):
                a=TAU*k/seg;verts.append((r*math.cos(a),r*math.sin(a),zfun(a)))
        for j in range(len(rings)-1):
            for k in range(seg):
                a=j*seg+k;b=j*seg+(k+1)%seg;c=(j+1)*seg+(k+1)%seg;d=(j+1)*seg+k
                faces.append((a,b,c,d))
        faces.append(tuple(reversed(range(seg))));faces.append(tuple(range((len(rings)-1)*seg,len(rings)*seg)))
        ob=mesh_obj(name,verts,faces,material);clean_mesh(ob);return ob

    if i==45: # Kasa: genuinely curved hollow straw shell, layered weave.
        straw=mat(0xe0b66d);reed=mat(0xb68d4b);light=mat(0xf3d39b);dark=mat(0x825b31)
        top=[(.002,.190),(.026,.184),(.062,.169),(.109,.144),(.164,.111),(.224,.069),(.28,.022),(.295,.008),(.298,.001)]
        inside=[(.294,-.006),(.272,.008),(.218,.049),(.157,.089),(.105,.123),(.059,.152),(.025,.170),(.002,.177)]
        lathe("Curved hollow woven kasa",top+inside,straw,seg=96)
        # Outer wrapped binding and shallow crown support hidden beneath shell.
        torus("Wrapped rolled edge",(0,0,.003),.293,.007,reed)
        torus("Internal crown support",(0,0,.025),.139,.012,dark)
        torus("Knotted apex",(0,0,.183),.018,.006,reed)
        def z_at(r):
            for (r0,z0),(r1,z1) in zip(top,top[1:]):
                if r0<=r<=r1:return z0+(z1-z0)*(r-r0)/(r1-r0)
            return .004
        # Fluted curved radial ribs and concentric bamboo stitches.
        for k in range(30):
            a=TAU*k/30
            pts=[(r*math.cos(a+.012*r/.3),r*math.sin(a+.012*r/.3),z_at(r)+.003) for r in [.025,.06,.105,.16,.22,.275,.291]]
            curve("Woven radial bamboo strip",pts,.0024,light if k%2==0 else reed)
        for k in range(1,10):
            r=.029*k
            ring_path("Concentric straw weave",r,z_at(r)+.003,.0022,reed if k%2 else light)
        # Back tie ends, anchored at each side of the support.
        for side in (-1,1):
            curve("Kasa hanging braided tie",[( -.038,.133*side,.016),(-.068,.147*side,-.028),(-.089,.123*side,-.078),(-.121,.103*side,-.11)],.006,dark)
        return True
    if i==47: # Panama: floppy cotton bucket hat, stepped brim and visible stitches.
        cotton=mat(0xdac8a5);inner=mat(0xc1aa81);band=mat(0x85947b);stitch=mat(0xb39d78);patch=mat(0x576958)
        # Rounded crown, slightly taller and cylindrical instead of a pointed cone.
        crown=[(.166,.013),(.168,.031),(.162,.073),(.156,.119),(.151,.137),(.145,.149),(.126,.155),(.085,.159),(.001,.16)]
        lathe("Rounded soft cotton crown",crown,cotton,seg=80)
        outer=[(.163,.031),(.174,.025),(.192,.013),(.217,-.008),(.241,-.026),(.252,-.032),(.255,-.038),(.251,-.043),(.241,-.040),(.214,-.022),(.185,.002),(.166,.019)]
        lathe("Gently drooping fabric brim",outer,cotton,seg=96,wave=.007,cap=False)
        # Shallow seam lines follow the cloth waves rather than floating above.
        for r,z in ((.179,.023),(.199,.009),(.223,-.011),(.242,-.027),(.252,-.036)):
            ring_path("Double-stitched brim",r,z+.002,.0022,stitch,wave=.007*(r/.255)**3)
        lathe("Sage crown tape",[(.167,.026),(.169,.029),(.166,.054),(.164,.057)],band,cap=False)
        ring_path("Crown welt",.163,.059,.0024,stitch)
        # Six panel seams follow the crown's interpolated profile.
        for k in range(6):
            a=TAU*k/6+.2
            pts=[(r*math.cos(a),r*math.sin(a),z+.002) for r,z in [( .158,.068),(.155,.112),(.149,.137),(.139,.151),(.108,.158),(.046,.163)]]
            curve("Curved panel seam",pts,.0025,stitch)
        # Small front cloth patch with sewn border; subtle side ventilation.
        patchpts=[(.161,-.037,.038),(.163,.037,.038),(.158,.037,.067),(.157,-.037,.067)]
        ob=mesh_obj("Sewn scout label",patchpts,[(0,1,2,3)],patch)
        curve("Patch stitched edge",patchpts,.0022,stitch,True)
        for side in (-1,1):
            for x in (-.055,.026):
                torus("Ventilation eyelet",(x,.155*side,.106),.007,.0021,inner,normal=(0,side,0))
        return True
    if i==52: # Strawberry layer cake with drippy icing, rosettes, berries and candles.
        sponge=mat(0xe8b774);cream=mat(0xffedd4);pink=mat(0xf6a9ba);berry=mat(0xc9394a);seed=mat(0xffd58f);leaf=mat(0x4d8957);gold=mat(0xffc353)
        lathe("Scalloped cake plate",[(.17,-.015),(.192,-.012),(.194,-.005),(.19,.005),(.001,.008)],mat(0xe3c4a7))
        lathe("Soft layered vanilla sponge",[(.162,.002),(.174,.012),(.178,.031),(.176,.059),(.174,.086),(.17,.111),(.162,.125),(.001,.127)],sponge)
        lathe("Cream filling ribbon",[(.177,.048),(.18,.05),(.178,.063),(.175,.068)],cream,cap=False)
        # Upper icing is a continuous variable-height skin with soft drips.
        drip=lambda a:.109-.030*(.5+.5*math.cos(a*7+.3))**3
        poly_shell("Flowing strawberry icing",[(.176,drip),(.18,lambda a:.122),(.172,lambda a:.144),(.153,lambda a:.152),(.001,lambda a:.155)],pink)
        ring_path("Bottom frosting border",.168,.014,.010,cream)
        for k in range(7):
            a=TAU*k/7;px=.117*math.cos(a);py=.117*math.sin(a)
            # Whipped cream rosettes sculpted as a short tapering swirl.
            pts=[(px+.020*(1-t)*math.cos(TAU*1.8*t),py+.020*(1-t)*math.sin(TAU*1.8*t),.151+.023*t) for t in [j/25 for j in range(26)]]
            curve("Whipped cream rosette",pts,.008,cream)
            if k%2==0:
                sphere("Fresh strawberry",(px,py,.189),.023,berry,(.82,.82,1.15))
                for j in range(5):
                    b=TAU*j/5
                    sphere("Strawberry seed",(px+.017*math.cos(b),py+.017*math.sin(b),.190+.006*(j%2)),.0025,seed)
                for j in range(4):
                    b=TAU*j/4
                    sphere("Small berry leaf",(px+.010*math.cos(b),py+.010*math.sin(b),.211),.007,leaf,(1,1,.33))
        candles=[(.025,.0,.100,0x81b7e2),(-.047,-.053,.073,0xd17bb7),(-.042,.055,.081,0x86af83)]
        for x,y,h,c in candles:
            lathe_profile=[(.012,.151),(.014,.156),(.013,.151+h),(.01,.154+h)]
            # Move a local lathed cylinder as a single object.
            ob=lathe("Rounded birthday candle",lathe_profile,mat(c),seg=24);ob.location.x=x;ob.location.y=y
            pts=[(x+.0133*math.cos(TAU*t*2.8),y+.0133*math.sin(TAU*t*2.8),.155+(h-.006)*t) for t in [j/42 for j in range(43)]]
            curve("Spiral candle stripe",pts,.0026,cream)
            sphere("Little warm candle flame",(x,y,.167+h),.013,gold,(.72,.72,1.48))
            sphere("Flame warm core",(x+.006,y,.163+h),.007,mat(0xf28a3e),(1,.78,1.3))
        return True
    if i==53: # Classic saucer, layered alloy, inset lights, rounded cockpit.
        alloy=mat(0xa8bdce);edge=mat(0xdce8f0);shadow=mat(0x62788b);dark=mat(0x334852);cyan=mat(0x83e4da);gold=mat(0xf7c960);glass=mat(0x408eaa);glint=mat(0x92d7e1)
        lathe("Streamlined saucer hull",[(.002,-.027),(.095,-.023),(.164,-.009),(.225,.016),(.259,.032),(.281,.046),(.28,.058),(.264,.072),(.211,.087),(.145,.102),(.09,.112),(.001,.113)],alloy,seg=96)
        torus("Bright alloy rim",(0,0,.048),.275,.008,edge)
        torus("Dark underside trim",(0,0,.012),.222,.008,shadow)
        torus("Engine ring",(0,0,-.014),.103,.012,cyan)
        lathe("Recessed central thruster",[(.001,-.033),(.074,-.030),(.095,-.020),(.098,-.013),(.001,-.008)],dark,seg=48)
        ring_path("Saucer upper panel boundary",.183,.097,.003,shadow)
        # Cockpit dome, emphasized by a metallic collar and a slender glass
        # highlight rather than a featureless opaque hemisphere.
        lathe("Bubble cockpit",[(.118,.095),(.125,.105),(.117,.146),(.100,.178),(.073,.202),(.038,.216),(.001,.220)],glass,seg=80)
        torus("Cockpit silver collar",(0,0,.102),.12,.010,edge)
        curve("Cockpit glass reflection",[(-.050,-.086,.157),(-.046,-.069,.181),(-.038,-.046,.203),(-.024,-.024,.214)],.006,glint)
        # Alien peeks forward through the stylized cockpit window.
        sphere("Alien face near forward glass",(.104,0,.158),.044,mat(0xa7da83),(.62,1,.86))
        for side in (-1,1):
            sphere("Alien oval eye",(.130,.019*side,.166),.012,mat(0x233b38),(.45,.72,1.18))
            sphere("Eye glint",(.135,.016*side,.170),.004,mat(0xe6fff1),(.55,.72,1.0))
        curve("Tiny cheerful mouth",[(.132,-.011,.148),(.136,0,.144),(.132,.011,.148)],.0028,mat(0x527943))
        for k in range(14):
            a=TAU*k/14
            p=(.251*math.cos(a),.251*math.sin(a),.078)
            sphere("Inset dark light bezel",p,.016,shadow,(1,1,.46))
            sphere("Navigation light",(p[0],p[1],p[2]+.007),.011,cyan if k%3 else gold,(1,1,.55))
            if k%2==0:
                a+=TAU/28
                curve("Small radial hull groove",[(.145*math.cos(a),.145*math.sin(a),.101),(.18*math.cos(a),.18*math.sin(a),.094),(.218*math.cos(a),.218*math.sin(a),.083)],.002,shadow)
        return True
    return False
