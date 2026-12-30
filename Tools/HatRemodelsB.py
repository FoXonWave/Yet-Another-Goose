"""Original rebuilt accessories for the desktop goose (Blender coordinate space).

Crown attachment is z=0; forward toward bill is +x, sides +/-y.
All parts are actual closed meshes or small bevelled curves, never textures.
"""
import math
from mathutils import Vector

TAU=2*math.pi

def remodel_b(i,mesh_obj,clean_mesh,sphere,curve,torus,mat):
    if i not in {16,23,33,34,37,38}: return False

    def mesh(name,verts,faces,col):
        obj=mesh_obj(name,verts,faces,col)
        clean_mesh(obj)
        return obj

    def spin(name, profile, col, xy=(1,1), offset=(0,0,0), seg=64, closed=False):
        # profile is a connected radial cross-section (radius,z), optionally a
        # closed loop for hollow pieces. Leave small nonzero radii on tiny tips.
        verts=[(offset[0]+r*xy[0]*math.cos(TAU*j/seg),
                offset[1]+r*xy[1]*math.sin(TAU*j/seg),offset[2]+z)
               for r,z in profile for j in range(seg)]
        faces=[]
        for k in range(len(profile) if closed else len(profile)-1):
            l=(k+1)%len(profile)
            for j in range(seg):
                q=(j+1)%seg
                faces.append((k*seg+j,k*seg+q,l*seg+q,l*seg+j))
        if not closed:
            faces += [tuple(range(seg-1,-1,-1)),tuple((len(profile)-1)*seg+j for j in range(seg))]
        return mesh(name,verts,faces,col)

    def elliptical_tube(name,path,radii,col,squash=1,seg=16):
        # Path cross-section perpendicular to tangent; no detached primitives.
        verts=[];faces=[]
        for j,p in enumerate(path):
            p=Vector(p)
            t=Vector(path[min(j+1,len(path)-1)])-Vector(path[max(j-1,0)])
            t.normalize()
            a=Vector((1,0,0)).cross(t)
            if a.length<.01:a=Vector((0,1,0)).cross(t)
            a.normalize();b=t.cross(a).normalized()
            for k in range(seg):
                ph=TAU*k/seg
                co=p+radii[j]*(a*math.cos(ph)+b*math.sin(ph)*squash)
                verts.append(tuple(co))
        for j in range(len(path)-1):
            for k in range(seg):
                q=(k+1)%seg;faces.append((j*seg+k,j*seg+q,(j+1)*seg+q,(j+1)*seg+k))
        faces.extend([tuple(range(seg-1,-1,-1)),tuple((len(path)-1)*seg+k for k in range(seg))])
        return mesh(name,verts,faces,col)

    def lens(name,center,radii,col,axis_y=True,steps=36):
        # Rounded thick oval earcup. Axis lies across the goose's head.
        x,y,z=center; rx,depth,rz=radii
        prof=[(.0,-1),(.63,-1),(.92,-.83),(1,-.4),(1,.4),(.92,.83),(.63,1),(.0,1)]
        verts=[]
        for rr,h in prof:
            for j in range(steps):
                a=TAU*j/steps
                verts.append((x+rx*rr*math.cos(a),y+depth*h,z+rz*rr*math.sin(a)))
        faces=[]
        for k in range(len(prof)-1):
            for j in range(steps):
                q=(j+1)%steps;faces.append((k*steps+j,k*steps+q,(k+1)*steps+q,(k+1)*steps+j))
        return mesh(name,verts,faces,col)

    if i==16:
        # Thick red cap has soft scalloped underside and actual radial gills.
        cap=mat(0xd73735); capLight=mat(0xe84b42);cream=mat(0xffe7c0);gill=mat(0xd4ad7c);spot=mat(0xfff9e6)
        # Compact open underside cup fits onto the head, supporting wide cap.
        spin("Mushroom fitted underside",[(.118,-.019),(.155,-.018),(.184,.012),(.219,.043),(.239,.053),(.219,.063),(.177,.051),(.148,.025),(.116,.008)],cream,xy=(1,.96),closed=True)
        spin("Sculpted fly agaric cap",[(.014,.267),(.065,.263),(.118,.246),(.171,.213),(.220,.166),(.247,.114),(.255,.075),(.251,.058),(.236,.054),(.211,.072),(.168,.118),(.093,.152),(.014,.158)],cap,xy=(1,.94),closed=True)
        torus("Cream rolled cap lip",(0,0,.057),.238,.010,cream)
        # Gills remain under the rim; interior uses curved broad lines subtly.
        for j in range(26):
            a=TAU*j/26
            curve("Mushroom radial gill",[(r*math.cos(a),r*.94*math.sin(a),z) for r,z in ((.130,.017),(.160,.022),(.190,.035),(.220,.049),(.232,.054))],.0027,gill)
        # Raised ivory spots conform to profile, not detached balls. Variable
        # sizes and staggered distribution make them mushroom-like at 40px.
        def capz(r):
            pts=[(0,.267),(.065,.263),(.118,.246),(.171,.213),(.220,.166),(.247,.114),(.255,.075)]
            for (a,za),(b,zb) in zip(pts,pts[1:]):
                if r<=b:return za+(zb-za)*(r-a)/(b-a)
            return .080
        for r,a,rr in [(0.034,.62,.037),(.087,3.17,.028),(.120,1.70,.029),(.155,5.16,.033),(.183,.39,.030),(.207,2.54,.025),(.201,3.90,.034),(.211,5.95,.020),(.125,3.93,.024)]:
            x,y=r*math.cos(a),r*.94*math.sin(a)
            verts=[(x,y,capz(r)+.007)]
            for n in range(24):
                t=TAU*n/24
                px=x+rr*math.cos(t)*(1+.07*math.sin(t*3))
                py=y+rr*.94*math.sin(t)*(1+.08*math.cos(t*5))
                verts.append((px,py,capz(math.hypot(px,py/.94))+.0024))
            faces=[(0,1+n,1+(n+1)%24) for n in range(24)]
            # Thin raised patches follow the curvature of the dome.
            ob=mesh("Raised fly agaric ivory spot",verts,faces,spot)
        return True

    if i==23:
        # The foot, bevel, round shoulder and hollow cone are one continuous
        # injection-moulded shell. The cross-section changes from rounded
        # square to circle gradually, eliminating the previous annular gap.
        orange=mat(0xf57c26);darkOrange=mat(0xca4d19);rubberEdge=mat(0xde5d17);reflector=mat(0xfff8e2)
        # radius, elevation, superellipse exponent (0.40 square, 1 round).
        # Outer profile up to open tip, then inner wall back to underside.
        profile=[
            (.225,-.023,.40),(.238,-.021,.40),(.245,-.012,.40),(.245,.018,.40),
            (.240,.026,.40),(.231,.034,.40),(.222,.038,.54),(.209,.041,.73),
            (.196,.050,.92),(.187,.061,1.0),(.181,.070,1.0),
            (.165,.095,1.0),(.143,.165,1.0),(.108,.264,1.0),
            (.068,.367,1.0),(.031,.461,1.0),(.025,.475,1.0),
            (.019,.478,1.0),(.013,.475,1.0),(.012,.459,1.0),
            (.055,.365,1.0),(.095,.262,1.0),(.132,.160,1.0),
            (.155,.091,1.0),(.168,.043,1.0),(.172,.005,1.0),
            (.174,-.016,1.0),(.179,-.023,1.0)
        ]
        n=96;verts=[];faces=[]
        for radius,z,exponent in profile:
            for j in range(n):
                a=TAU*j/n;c=math.cos(a);ss=math.sin(a)
                verts.append((radius*math.copysign(abs(c)**exponent,c),radius*math.copysign(abs(ss)**exponent,ss),z))
        for k in range(len(profile)):
            for j in range(n):
                q=(j+1)%n;l=(k+1)%len(profile)
                faces.append((k*n+j,k*n+q,l*n+q,l*n+j))
        mesh("Continuous moulded orange cone and square foot",verts,faces,orange)
        # Reflective bands use the same exact cone profile with a tiny
        # positive offset, including slope breaks. No coplanar triangles
        # flicker at the edge of either stripe.
        flank=[(r,z) for r,z,e in profile[9:17]]
        def cone_radius(z):
            for (ra,za),(rb,zb) in zip(flank,flank[1:]):
                if za<=z<=zb:return ra+(rb-ra)*(z-za)/(zb-za)
            raise ValueError("Band outside cone")
        def stripe(name,z0,z1):
            levels=[z0]+[z for _,z in flank if z0<z<z1]+[z1]
            outer=[(cone_radius(z)+.003,z) for z in levels]
            inner=[(cone_radius(z)-.001,z) for z in reversed(levels)]
            spin(name,outer+inner,reflector,seg=n,closed=True)
        stripe("Broad upper reflective stripe",.262,.337)
        stripe("Broad lower reflective stripe",.125,.195)
        torus("Rounded orange open lip",(0,0,.473),.019,.006,darkOrange)
        # four small rubber corner ridges, softly modelled.
        for x in (-1,1):
            for y in (-1,1):
                curve("Rubber corner grip",[(x*.185,y*.229,.022),(x*.212,y*.212,.025),(x*.229,y*.185,.022)],.0035,rubberEdge)
        return True

    if i==33:
        # Recognizable double-peaked Sherlock deerstalker with lobed sewn
        # tweed dome and back/front peaks, matching the bill direction.
        tweed=mat(0x987b56);shade=mat(0x856746);light=mat(0xad916b);welt=mat(0x69513b);stitch=mat(0xc0a47a);dark=mat(0x5b4434)
        # Slightly elongated ellipsoid dome, not spherical cap.
        sphere("Tweed fitted six panel shell",(-.015,0,.066),1,tweed,(.190,.170,.131))
        # double pointed crescent-shaped peaked visors. Profile alternates
        # inner circle/outer crescent to show real brim thickness and curvature.
        for sign in (-1,1):
            verts=[];faces=[];n=25
            for t in (0,.45,1):
                for j in range(n):
                    a=-math.pi*.48+j*math.pi*.96/(n-1)
                    rad=.142+t*.104*math.cos(a)**.52
                    x=-.012+sign*rad*math.cos(a);y=rad*.77*math.sin(a)
                    z=.018-.022*t+.009*(a/math.pi)**2
                    verts.append((x,y,z))
            for k in range(2):
                for j in range(n-1):
                    a=k*n+j;faces.append((a,a+1,a+n+1,a+n))
            for p in list(verts):verts.append((p[0],p[1],p[2]-.011))
            base=3*n
            faces += [tuple(a+base for a in reversed(f)) for f in list(faces)]
            for a,b in [(j,j+1) for j in range(n-1)]+[(2*n+j,2*n+j+1) for j in range(n-1)]+[(0,n),(n,2*n),(n-1,2*n-1),(2*n-1,3*n-1)]:
                faces.append((a,b,b+base,a+base))
            mesh("Front bill brim" if sign==1 else "Rear deerstalker peak",verts,faces,shade)
            curve("Rolled peak trim",verts[2*n:3*n],.0038,welt)
            curve("Peak thread seam",[(p[0]*.965,p[1]*.965,p[2]+.003) for p in verts[2*n:3*n]],.0015,stitch)
        # six panel seams are curved over an ellipsoid (front and rear).
        for j in range(6):
            a=TAU*j/6
            pts=[]
            for q in range(21):
                t=.07+q*1.37/20
                pts.append((-.015+.191*math.sin(t)*math.cos(a),.172*math.sin(t)*math.sin(a),.067+.131*math.cos(t)))
            curve("Curved sewn crown panel",pts,.0023,welt)
            for k in range(2,19,3):
                p=Vector(pts[k]);v=Vector((-.003*math.sin(a),.003*math.cos(a),.0015))
                curve("Small lockstitch",[p-v,p+v],.0014,stitch)
        # hanging ear flaps meet actual side of crown; neatly edged.
        for sign in (-1,1):
            sphere("Folded side ear flap",(-.045,sign*.160,-.012),1,shade,(.103,.024,.076))
            pts=[(-.045+.101*math.cos(a),sign*(.178-.014*math.cos(a)**2),-.012+.071*math.sin(a)) for a in [TAU*k/40 for k in range(40)]]
            curve("Ear flap stitching",pts,.0023,welt,True)
            curve("Tied earflap ribbon",[(-.048,sign*.17,.065),(-.082,sign*.11,.145),(-.05,sign*.020,.196)],.0050,welt)
        sphere("Crown cloth knot",(-.05,0,.198),1,dark,(.028,.023,.016))
        return True

    if i==34:
        # Open tournament helmet with articulated lifted visor, real shell
        # around head and side cheek plates; eyes and bill remain unobstructed.
        steel=mat(0x91a3ad);steelLight=mat(0xdce6e8);steelDark=mat(0x5e747e);inner=mat(0x394952);brass=mat(0xc7a05b);slit=mat(0x263038);red=mat(0xac363e);redHi=mat(0xd95250)
        # open-faced curved shell. At crown the arc is nearly closed; face
        # opening is wide below z=.115. Layers create visible rolled rim.
        n=57;verts=[];faces=[]
        profiles=[(.168,.143,-.063,.84),(.190,.174,-.005,.84),(.198,.175,.064,.79),(.183,.164,.128,.50),(.146,.133,.183,.20),(.085,.078,.223,.06),(.014,.014,.237,.015)]
        for thickness in (0,.012):
            for rx,ry,z,opening in profiles:
                for j in range(n):
                    a=opening+(TAU-2*opening)*j/(n-1)
                    verts.append((-.029+max(.003,rx-thickness)*math.cos(a),max(.003,ry-thickness)*math.sin(a),z-thickness*.45))
        ln=n*len(profiles)
        for layer in (0,ln):
            for k in range(len(profiles)-1):
                for j in range(n-1):
                    a=layer+k*n+j;f=(a,a+1,a+n+1,a+n);faces.append(f if layer==0 else tuple(reversed(f)))
        for b in (0,(len(profiles)-1)*n):
            for j in range(n-1):faces.append((b+j,b+j+1,b+ln+j+1,b+ln+j))
        for j in (0,n-1):
            for k in range(len(profiles)-1):
                a=k*n+j;faces.append((a,a+n,a+n+ln,a+ln))
        mesh("Open sculpted steel helmet shell",verts,faces,steel)
        # Edging around the cutout leaves a wide face opening.
        for sign in (-1,1):
            pp=[(-.029+rx*math.cos(op),sign*ry*math.sin(op),z) for rx,ry,z,op in profiles]
            curve("Polished open face edging",pp,.008,steelLight)
            # Small lower hinge and hanging cheek guard behind actual eyes.
            sphere("Rounded articulated hinge",(.020,sign*.169,.079),1,steelDark,(.034,.018,.034))
            sphere("Brass hinge pin",(.024,sign*.184,.079),.012,brass,(1,.5,1))
            sphere("Articulated side cheek plate",(-.075,sign*.156,-.025),1,steelDark,(.091,.021,.071))
            for z in (-.021,.018):
                sphere("Cheek plate rivet",(-.095,sign*.178,z),.010,steelLight,(1,.5,1))
        # movable visor resting above the eyes: rounded wedge shape with
        # decorative slots (this is raised, not a mask across the beak).
        verts=[];faces=[];n=37
        for row in range(5):
            t=row/4
            for j in range(n):
                a=-1.12+2.24*j/(n-1)
                rx=.167+.053*math.sin(math.pi*t*.8)
                x=.005+rx*math.cos(a);y=.152*math.sin(a);z=.098+t*.065+.030*math.cos(a)
                verts.append((x,y,z))
        for row in range(4):
            for j in range(n-1):
                a=row*n+j;faces.append((a,a+1,a+n+1,a+n))
        mesh("Raised articulated forehead visor",verts,faces,steelLight)
        curve("Visor polished rim",verts[0:n],.007,steelDark)
        for y in (-.091,-.060,-.030,0,.030,.060,.091):
            x=.005+.219*math.sqrt(max(0,1-(y/.152)**2))
            curve("Recessed visor vent",[(x-.006,y,.158),(x+.002,y,.177)],.0032,slit)
        # A narrow cardinal ridge and raised red plume down the back.
        curve("Polished sagittal crest",[(-.185,0,.087),(-.174,0,.145),(-.126,0,.202),(-.054,0,.239),(.020,0,.234),(.082,0,.198)],.009,steelLight)
        path=[(-.151,0,.196),(-.119,0,.244),(-.077,0,.276),(-.018,0,.294),(.035,0,.276),(.061,0,.239)]
        elliptical_tube("Curving crimson plume",path,[.009,.026,.033,.031,.023,.005],red,1.28)
        curve("Plume colored stitch",[(-.152,-.018,.206),(-.113,-.021,.252),(-.076,-.022,.279),(-.018,-.022,.294),(.034,-.014,.276)],.0029,redHi)
        return True

    if i==37:
        # Proper over-ear headphones: an arced flat spring band, separate
        # inner padding, extension rails, hinge yokes and layered cups.
        shell=mat(0x343843);dark=mat(0x22252e);pad=mat(0x55555d);soft=mat(0x6b6571);violet=mat(0xa88ce8);edge=mat(0xcbb8f5);metal=mat(0x8b9aa7)
        # Flat band swept through points in the y/z plane. Width projects in
        # x along the head, unlike a simple circular cord.
        def arch(name,r,zcenter,thick,width,col,a0=.10,a1=math.pi-.10):
            verts=[];faces=[];n=52
            for j in range(n):
                a=a0+(a1-a0)*j/(n-1)
                for rd,x in ((r-thick,-width/2),(r+thick,-width/2),(r+thick,width/2),(r-thick,width/2)):
                    verts.append((-.025+x,rd*math.cos(a),zcenter+rd*math.sin(a)))
            for j in range(n-1):
                for k in range(4):
                    q=(k+1)%4;faces.append((j*4+k,j*4+q,(j+1)*4+q,(j+1)*4+k))
            faces += [(3,2,1,0),tuple((n-1)*4+k for k in range(4))]
            return mesh(name,verts,faces,col)
        arch("Flat amplified spring headband",.202,.009,.009,.052,shell)
        arch("Soft inner crown cushion",.181,.009,.010,.044,pad,.38,math.pi-.38)
        arch("Violet metallic top inset",.212,.009,.0028,.035,violet,.24,math.pi-.24)
        for sign in (-1,1):
            # Adjustable arms and pivot ends sit outside the cheek/eye.
            curve("Exposed adjustment rails",[(-.025,sign*.198,.043),(-.024,sign*.198,-.008),(-.038,sign*.208,-.060)],.011,metal)
            curve("Moulded cup connector",[(-.029,sign*.213,-.001),(-.085,sign*.218,-.053),(-.082,sign*.223,-.090)],.010,shell)
            center=(-.038,sign*.194,-.056)
            lens("Over-ear cushioned oval",(-.038,sign*.172,-.056),(.071,.026,.087),pad)
            lens("Acoustic inner pad seam",(-.038,sign*.162,-.056),(.059,.008,.073),soft)
            lens("Outer earcup housing",center,(.073,.028,.087),shell)
            lens("Accent oval metallic plate",(-.038,sign*.222,-.056),(.060,.010,.071),violet)
            lens("Recessed speaker emblem",(-.038,sign*.229,-.056),(.036,.005,.041),dark)
            pts=[(-.038+.043*math.cos(TAU*k/42),sign*.232,-.056+.049*math.sin(TAU*k/42)) for k in range(42)]
            curve("Slim ring around emblem",pts,.0032,edge,True)
            for x,z in [(-.057,-.120),(-.035,-.120),(-.013,-.120)]:
                sphere("Small acoustic grille detail",(x,sign*.223,z),.0045,dark,(1,.5,1))
        return True

    if i==38:
        # Separate plush swept ears with thick softly rounded profiles and
        # face-facing inset pink panels. NO band, disk, platform or crossbar.
        fur=mat(0x35343d);inner=mat(0xe195b0);innerHi=mat(0xf2bccb);rim=mat(0x56515d)
        # Each ear has an asymmetric taper (forward axis +x), wide round-ish
        # roots and slightly outward tips. The two roots independently inset
        # into the top of the goose's head.
        for sign in (-1,1):
            # (z, centerX, centerY, depth X, halfwidth Y)
            rows=[(-.025,-.023,sign*.078,.042,.049),(.009,-.027,sign*.089,.051,.062),(.072,-.028,sign*.113,.048,.060),(.140,-.035,sign*.137,.037,.044),(.209,-.047,sign*.163,.024,.025),(.263,-.057,sign*.180,.011,.011),(.284,-.061,sign*.185,.003,.003)]
            verts=[];faces=[];n=32
            for z,x,y,rx,ry in rows:
                for j in range(n):
                    a=TAU*j/n;verts.append((x+rx*math.cos(a),y+ry*math.sin(a),z))
            for k in range(len(rows)-1):
                for j in range(n):
                    q=(j+1)%n;faces.append((k*n+j,k*n+q,(k+1)*n+q,(k+1)*n+j))
            faces.extend([tuple(range(n-1,-1,-1)),tuple((len(rows)-1)*n+j for j in range(n))])
            mesh("Independent sculpted velvet cat ear",verts,faces,fur)
            # Pink insert follows the tapering front (positive x) at each row;
            # actual thin surface with round edge and inset highlight.
            pts=[(.018,-.027,sign*.093,.052,.040),(.067,-.028,sign*.112,.050,.044),(.132,-.034,sign*.135,.039,.029),(.198,-.046,sign*.161,.026,.016),(.248,-.055,sign*.176,.012,.004)]
            verts=[];faces=[];n=9
            for z,x,y,rx,ry in pts:
                for j in range(n):
                    t=-1+j*2/(n-1)
                    verts.append((x+rx*math.sqrt(max(.15,1-.49*t*t))+.0015,y+ry*t,z))
            for k in range(len(pts)-1):
                for j in range(n-1):
                    a=k*n+j;faces.append((a,a+1,a+n+1,a+n))
            mesh("Chamfered pink inner ear inset",verts,faces,inner)
            curve("Soft inner ear fold",[(p[1]+p[3]+.0025,p[2]+sign*p[4]*.28,p[0]+.005) for p in pts[1:]],.003,innerHi)
        return True
