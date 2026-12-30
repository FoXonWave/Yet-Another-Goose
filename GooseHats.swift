import AppKit
import SceneKit
import simd

/// Stable, user-facing catalogue. Model nodes are built only for a chosen hat.
enum GooseHat: Int, CaseIterable {
    case none, santa, devil, halo, goat, teemo, wizard, witch, crown, pirate, cowboy
    case sailor, beret, baseball, beanie, topHat, mushroom, astronaut, chef, samurai, flowers
    case frog, ushanka, trafficCone
    case tfScout,tfSoldier,tfPyro,tfDemoman,tfHeavy,tfEngineer,tfMedic,tfSniper,tfSpy
    case detective,knight,viking,jester,headphones,catEars,bunnyEars,foxHood,panda,aviator,graduate,straw,kasa,sombrero,bucket,firefighter,police,bandana,party,cake,ufo
    var title:String {
        ["Без головного убора","Колпак Санты","Красные рожки","Нимб","Козлиные рога","Шапка Тимо","Колпак мага","Шляпа ведьмы","Корона","Треуголка","Ковбойская шляпа","Бескозырка","Берет","Бейсболка","Вязаная шапка","Цилиндр","Мухомор","Шлем астронавта","Колпак повара","Кабуто","Венок","Лягушачья шапка","Ушанка","Дорожный конус","Разведчик · TF2","Солдат · TF2","Поджигатель · TF2","Подрывник · TF2","Пулемётчик · TF2","Инженер · TF2","Медик · TF2","Снайпер · TF2","Шпион · TF2","Детектив","Рыцарский шлем","Шлем викинга","Колпак шута","Наушники","Кошачьи ушки","Заячьи ушки","Лисий капюшон","Панда","Лётчик","Академическая шапочка","Соломенная шляпа","Каса","Сомбреро","Панама","Пожарный","Фуражка","Бандана","Праздничный колпак","Торт","НЛО"][rawValue]
    }
    var isTF2:Bool {(GooseHat.tfScout.rawValue...GooseHat.tfSpy.rawValue).contains(rawValue)}
    /// Tight crown-relative fit for every head, including helmets and eyewear.
    /// The bone's own scale already follows the five living body presets.
    var mountHeight:Float {
        switch self {
        case .halo:return 0.15
        case .tfScout,.tfEngineer,.tfMedic,.tfSniper,.aviator,.headphones,.tfDemoman:return 0.125
        case .tfPyro,.tfSpy,.knight:return 0.115
        case .devil,.goat,.catEars,.bunnyEars,.flowers:return 0.135
        default:return 0.118
        }
    }
    static func make(_ hat:GooseHat)->SCNNode? {
        if let refined=GooseHatMeshLibrary.make(hat){return refined}
        return makeProcedural(hat)
    }
    /// +X points toward the bill, +Y up. Origin lies on the crown of the head.
    /// Retained as a resilient fallback and as the input for Blender authoring.
    static func makeProcedural(_ hat:GooseHat)->SCNNode? {
        guard hat != .none else{return nil}
        let root=SCNNode();root.name="Hat: \(hat.title)"
        func mat(_ hex:UInt32)->SCNMaterial {
            let m=SCNMaterial();m.diffuse.contents=NSColor(srgbRed:CGFloat((hex>>16)&255)/255,green:CGFloat((hex>>8)&255)/255,blue:CGFloat(hex&255)/255,alpha:1)
            m.lightingModel = .lambert;m.isDoubleSided=false;return m
        }
        let red=mat(0xe34742),darkRed=mat(0x9b2529),white=mat(0xfff8e8),black=mat(0x26272d),gold=mat(0xf4bd43)
        let teal=mat(0x235366),blue=mat(0x3261a3),brown=mat(0x8d5635),tan=mat(0xdeaf70),purple=mat(0x73499c),green=mat(0x467343)
        func put(_ g:SCNGeometry,_ m:SCNMaterial,_ pos:SIMD3<Float>,_ scale:SIMD3<Float> = SIMD3(repeating:1))->SCNNode {
            g.firstMaterial=m;let n=SCNNode(geometry:g);n.simdPosition=pos;n.simdScale=scale;root.addChildNode(n);return n
        }
        @discardableResult func sphere(_ m:SCNMaterial,_ pos:SIMD3<Float>,_ scale:SIMD3<Float>)->SCNNode {
            let g=SCNSphere(radius:1);g.segmentCount=24;return put(g,m,pos,scale)
        }
        @discardableResult func disk(_ m:SCNMaterial,_ pos:SIMD3<Float>,_ radius:CGFloat,_ height:CGFloat,_ xz:SIMD2<Float>=SIMD2(1,1))->SCNNode {
            let g=SCNCylinder(radius:radius,height:height);g.radialSegmentCount=36;return put(g,m,pos,SIMD3(xz.x,1,xz.y))
        }
        @discardableResult func ring(_ m:SCNMaterial,_ pos:SIMD3<Float>,_ radius:CGFloat,_ pipe:CGFloat)->SCNNode {
            let t=SCNTorus(ringRadius:radius,pipeRadius:pipe);t.ringSegmentCount=42;t.pipeSegmentCount=10;return put(t,m,pos)
        }
        @discardableResult func cone(_ m:SCNMaterial,_ pos:SIMD3<Float>,_ base:CGFloat,_ tip:CGFloat,_ height:CGFloat)->SCNNode {
            let g=SCNCone(topRadius:tip,bottomRadius:base,height:height);g.radialSegmentCount=32;return put(g,m,pos)
        }
        @discardableResult func box(_ m:SCNMaterial,_ pos:SIMD3<Float>,_ size:SIMD3<Float>,_ bevel:CGFloat=0.008)->SCNNode {
            put(SCNBox(width:CGFloat(size.x),height:CGFloat(size.y),length:CGFloat(size.z),chamferRadius:bevel),m,pos)
        }
        // Closed tapered tube. The basis tracks the local tangent, so curved
        // horns and soft caps are one mesh rather than a stack of primitives.
        @discardableResult func tube(_ m:SCNMaterial,_ controls:[SIMD3<Float>],_ controlRadii:[Float],_ squash:Float=1)->SCNNode {
            var points:[SIMD3<Float>]=[],radii:[Float]=[]
            for j in 0..<controls.count-1 {
                let a=controls[max(0,j-1)],b=controls[j],c=controls[j+1],d=controls[min(controls.count-1,j+2)]
                for k in 0..<6 {
                    let t=Float(k)/6,t2=t*t,t3=t2*t
                    let q0=b*2
                    let q1=(c-a)*t
                    let q2=(a*2-b*5+c*4-d)*t2
                    let q3=(-a+b*3-c*3+d)*t3
                    points.append((q0+q1+q2+q3)*0.5)
                    radii.append(controlRadii[j]*(1-t)+controlRadii[j+1]*t)
                }
            }
            points.append(controls.last!);radii.append(controlRadii.last!)
            var vertices:[SCNVector3]=[],normals:[SCNVector3]=[],indices:[Int32]=[]
            let sides=24
            for j in points.indices {
                let t=simd_normalize(points[min(points.count-1,j+1)]-points[max(0,j-1)])
                let reference:SIMD3<Float>=abs(t.z)>0.85 ? SIMD3(1,0,0):SIMD3(0,0,1)
                let a=simd_normalize(simd_cross(reference,t)),b=simd_normalize(simd_cross(t,a))
                for k in 0..<sides {
                    let angle=Float(k)*2*Float.pi/Float(sides)
                    let normal=simd_normalize(a*cos(angle)+b*sin(angle)/max(0.01,squash))
                    let p=points[j]+radii[j]*(a*cos(angle)+b*sin(angle)*squash)
                    vertices.append(SCNVector3(p.x,p.y,p.z));normals.append(SCNVector3(normal.x,normal.y,normal.z))
                }
                if j>0 {
                    for k in 0..<sides {
                        let a=Int32((j-1)*sides+k),b=Int32((j-1)*sides+(k+1)%sides),c=a+Int32(sides),d=b+Int32(sides)
                        indices += [a,b,c,b,d,c]
                    }
                }
            }
            // Both end disks keep open surface geometry out of the silhouette.
            for k in 1..<(sides-1) {indices += [0,Int32(k+1),Int32(k)]}
            let e=Int32((points.count-1)*sides)
            for k in 1..<(sides-1) {indices += [e,e+Int32(k),e+Int32(k+1)]}
            let g=SCNGeometry(sources:[SCNGeometrySource(vertices:vertices),SCNGeometrySource(normals:normals)],elements:[SCNGeometryElement(indices:indices,primitiveType:.triangles)])
            return put(g,m,.zero)
        }
        func band(_ color:SCNMaterial,_ y:Float,_ radius:CGFloat=0.177,_ height:CGFloat=0.042){disk(color,SIMD3(0,y,0),radius,height)}
        func frontJewel(_ color:SCNMaterial,_ p:SIMD3<Float>,_ size:Float){
            sphere(color,p,SIMD3(0.015,size,size))
        }
        func star(_ color:SCNMaterial,_ center:SIMD3<Float>,_ size:Float){
            // low-poly five-point badge panel in the YZ plane, towards bill
            var v=[SCNVector3(center.x,center.y,center.z)],i:[Int32]=[]
            for k in 0..<10 {let a=Float(k)*Float.pi/5;let r=k%2==0 ? size:size*0.42
                v.append(SCNVector3(center.x,center.y+r*cos(a),center.z+r*sin(a)))
            }
            for k in 0..<10{i += [0,Int32(k+1),Int32((k+1)%10+1)]}
            let g=SCNGeometry(sources:[SCNGeometrySource(vertices:v)],elements:[SCNGeometryElement(indices:i,primitiveType:.triangles)])
            let material=color.copy() as! SCNMaterial;material.isDoubleSided=true;_ = put(g,material,.zero)
        }
        switch hat {
        case .none: break
        case .santa:
            tube(red,[SIMD3(0,0.025,0),SIMD3(-0.015,0.12,0),SIMD3(-0.055,0.24,0),SIMD3(-0.145,0.28,0),SIMD3(-0.24,0.18,0)],[0.176,0.141,0.095,0.051,0.012])
            band(white,0.018,0.185,0.064);sphere(white,SIMD3(-0.243,0.168,0),SIMD3(repeating:0.055))
        case .devil:
            for z:Float in [-1,1] {
                tube(red,[SIMD3(-0.025,0.025,0.13*z),SIMD3(-0.026,0.145,0.18*z),SIMD3(0.018,0.24,0.205*z),SIMD3(0.075,0.265,0.19*z)],[0.058,0.045,0.022,0.002])
            }
        case .halo:
            let m=mat(0xffd95e);m.emission.contents=NSColor(srgbRed:0.24,green:0.16,blue:0.02,alpha:1)
            let halo=ring(m,SIMD3(0,0.21,0),0.175,0.019);halo.simdEulerAngles.z=0.13
        case .goat:
            let horn=mat(0x534a48),ridges=mat(0x76645b)
            for z:Float in [-1,1] {
                let p=[SIMD3(-0.015,0.01,0.125*z),SIMD3(-0.08,0.103,0.19*z),SIMD3(-0.18,0.16,0.25*z),SIMD3(-0.275,0.22,0.23*z),SIMD3(-0.25,0.29,0.15*z)]
                tube(horn,p,[0.075,0.065,0.047,0.029,0.004])
                for j in 1...2 {let n=ring(ridges,p[j],j==1 ? 0.058:0.042,0.008);n.simdOrientation=simd_quatf(from:SIMD3(0,1,0),to:simd_normalize(p[j+1]-p[j-1]))}
            }
        case .teemo:
            let fur=mat(0xd4b68c),lens=mat(0xd94d42),leather=mat(0x6d4337)
            sphere(green,SIMD3(-0.025,0.055,0),SIMD3(0.193,0.142,0.171))
            disk(green,SIMD3(0.055,0.02,0),0.19,0.045,SIMD2(1.27,1))
            for z:Float in [-1,1] {
                sphere(fur,SIMD3(-0.055,0.173,0.15*z),SIMD3(0.050,0.085,0.050))
                sphere(leather,SIMD3(0.13,0.095,0.081*z),SIMD3(0.046,0.060,0.066))
                sphere(lens,SIMD3(0.168,0.097,0.081*z),SIMD3(0.018,0.042,0.050))
                frontJewel(white,SIMD3(0.183,0.113,0.061*z),0.012)
            }
        case .wizard:
            disk(blue,SIMD3(0,0.01,0),0.235,0.035)
            tube(blue,[SIMD3(0,0.03,0),SIMD3(-0.02,0.14,0),SIMD3(-0.075,0.265,0.02),SIMD3(-0.12,0.40,0.04)],[0.163,0.115,0.065,0.003])
            band(teal,0.061,0.158,0.045);star(gold,SIMD3(0.10,0.16,0),0.052)
        case .witch:
            disk(black,SIMD3(0,0.012,0),0.25,0.038)
            tube(black,[SIMD3(0,0.03,0),SIMD3(-0.028,0.13,0),SIMD3(-0.085,0.26,0),SIMD3(-0.155,0.327,0),SIMD3(-0.22,0.28,0)],[0.165,0.119,0.067,0.031,0.002])
            band(purple,0.061,0.166,0.055);box(gold,SIMD3(0.17,0.061,0),SIMD3(0.026,0.056,0.065));box(black,SIMD3(0.187,0.061,0),SIMD3(0.009,0.029,0.039))
        case .crown:
            band(gold,0.024,0.19,0.064)
            for k in 0..<8 {let a=Float(k)*Float.pi/4
                let spike=cone(gold,SIMD3(0.148*cos(a),0.095,0.148*sin(a)),0.077,0.008,0.145)
                spike.simdOrientation=simd_quatf(angle:0.20,axis:SIMD3(-sin(a),0,cos(a)))
                sphere(gold,SIMD3(0.163*cos(a),0.172,0.163*sin(a)),SIMD3(repeating:0.025))
            }
            frontJewel(red,SIMD3(0.192,0.031,0),0.031)
        case .pirate:
            let felt=mat(0x3a3435),trim=mat(0xc89542)
            sphere(felt,SIMD3(0,0.055,0),SIMD3(0.176,0.12,0.163))
            // Broad tricorn brims with lighter raised edge piping.
            for k in 0..<3 {let a=Float(k)*2*Float.pi/3
                let v=SIMD3<Float>(cos(a),0,sin(a)),t=SIMD3<Float>(-sin(a),0,cos(a))
                let wing=sphere(felt,v*0.145+SIMD3(0,0.085,0),SIMD3(0.215,0.108,0.055))
                wing.simdOrientation=simd_quatf(angle:-a-Float.pi/2,axis:SIMD3(0,1,0))
                tube(trim,[v*0.145-t*0.185+SIMD3(0,0.10,0),v*0.19-t*0.10+SIMD3(0,0.163,0),v*0.19+SIMD3(0,0.19,0),v*0.19+t*0.10+SIMD3(0,0.163,0),v*0.145+t*0.185+SIMD3(0,0.10,0)],[0.009,0.01,0.01,0.01,0.009])
            }
            ring(gold,SIMD3(0,0.014,0),0.177,0.012)
            sphere(white,SIMD3(0.23,0.095,0),SIMD3(0.018,0.038,0.041))
            for z:Float in [-1,1] {sphere(black,SIMD3(0.245,0.105,0.013*z),SIMD3(repeating:0.009))}
            box(white,SIMD3(0.235,0.059,0),SIMD3(0.017,0.026,0.045))
        case .cowboy:
            let brim=disk(tan,SIMD3(0,0.018,0),0.24,0.035,SIMD2(1.18,1))
            brim.simdEulerAngles.z=0.06
            for z:Float in [-1,1] {let curl=sphere(tan,SIMD3(0,0.045,0.19*z),SIMD3(0.23,0.042,0.056));curl.simdEulerAngles.x=z*0.54}
            sphere(brown,SIMD3(0,0.072,0),SIMD3(0.16,0.135,0.145));band(black,0.05,0.159,0.033)
            star(gold,SIMD3(0.165,0.083,0),0.044)
        case .sailor:
            disk(blue,SIMD3(0,0.02,0),0.177,0.059);disk(white,SIMD3(0,0.08,0),0.198,0.075)
            sphere(white,SIMD3(0,0.13,0),SIMD3(0.185,0.043,0.182))
            frontJewel(gold,SIMD3(0.186,0.026,0),0.021)
            for z:Float in [-1,1] {let ribbon=box(blue,SIMD3(-0.16,-0.033,0.055*z),SIMD3(0.03,0.12,0.037));ribbon.simdEulerAngles.z = -0.38}
        case .beret:
            let cap=sphere(red,SIMD3(-0.025,0.052,0),SIMD3(0.215,0.080,0.190));cap.simdEulerAngles.z = -0.17
            band(darkRed,0.018,0.163,0.035);sphere(darkRed,SIMD3(-0.03,0.14,0.01),SIMD3(0.018,0.035,0.018))
        case .baseball:
            sphere(blue,SIMD3(-0.021,0.045,0),SIMD3(0.173,0.14,0.163))
            let visor=sphere(blue,SIMD3(0.145,0.012,0),SIMD3(0.175,0.025,0.141));visor.simdEulerAngles.z = -0.10
            star(white,SIMD3(0.135,0.105,0),0.040);sphere(white,SIMD3(-0.02,0.185,0),SIMD3(repeating:0.018))
        case .beanie:
            sphere(teal,SIMD3(0,0.083,0),SIMD3(0.178,0.174,0.166))
            band(blue,0.03,0.186,0.07)
            for i in 0..<16 {let a=Float(i)*2*Float.pi/16
                let stitch=box(teal,SIMD3(0.181*cos(a),0.03,0.181*sin(a)),SIMD3(0.013,0.047,0.019),0.003)
                stitch.simdEulerAngles.y = -a
            }
            sphere(white,SIMD3(0,0.285,0),SIMD3(repeating:0.059))
        case .topHat:
            disk(black,SIMD3(0,0.012,0),0.24,0.040)
            cone(black,SIMD3(0,0.145,0),0.156,0.173,0.25);band(red,0.058,0.161,0.047)
        case .mushroom:
            let cream=mat(0xffe3ad)
            sphere(cream,SIMD3(0,0.04,0),SIMD3(0.19,0.06,0.182))
            let top=sphere(red,SIMD3(0,0.105,0),SIMD3(0.245,0.135,0.228))
            _=top
            let spots:[SIMD3<Float>]=[SIMD3(0.09,0.21,0.03),SIMD3(-0.10,0.202,-0.07),SIMD3(0.15,0.164,0.13),SIMD3(-0.18,0.161,0.09),SIMD3(0.13,0.16,-0.14),SIMD3(0.0,0.233,0)]
            for (i,p) in spots.enumerated(){let spot=sphere(white,p,SIMD3(0.036+Float(i%2)*0.009,0.014,0.039));spot.simdEulerAngles.z = -p.x*3;spot.simdEulerAngles.x=p.z*3}
        case .astronaut:
            // Open face with a tinted raised visor, so the real eyes/bill remain visible.
            sphere(white,SIMD3(-0.038,0.055,0),SIMD3(0.193,0.165,0.191))
            let visor=mat(0x4b7795)
            let panel=sphere(visor,SIMD3(0.105,0.108,0),SIMD3(0.101,0.100,0.177));panel.simdEulerAngles.z=0.24
            for z:Float in [-1,1] {let n=disk(white,SIMD3(-0.04,0.04,0.19*z),0.054,0.030);n.simdEulerAngles.x=Float.pi/2
                sphere(blue,SIMD3(-0.04,0.04,0.215*z),SIMD3(0.029,0.029,0.012))
            }
            ring(gold,SIMD3(0,0.006,0),0.184,0.012)
        case .chef:
            band(white,0.075,0.155,0.145)
            for k in 0..<6 {let a=Float(k)*Float.pi/3
                sphere(white,SIMD3(0.087*cos(a),0.185,0.087*sin(a)),SIMD3(0.099,0.108,0.099))
            }
            sphere(white,SIMD3(0,0.226,0),SIMD3(0.105,0.11,0.105))
        case .samurai:
            sphere(black,SIMD3(0,0.06,0),SIMD3(0.183,0.154,0.171))
            for j in 0..<3 {let offset=Float(j)*0.028
                for z:Float in [-1,1] {let plate=box(darkRed,SIMD3(-0.075,0.025-offset,0.165*z+offset*z),SIMD3(0.16,0.037,0.050));plate.simdEulerAngles.x=z*0.30}
            }
            band(red,0.032,0.181,0.035)
            for z:Float in [-1,1] {tube(gold,[SIMD3(0.15,0.085,0.02*z),SIMD3(0.16,0.14,0.077*z),SIMD3(0.13,0.24,0.13*z)],[0.037,0.025,0.003])}
            frontJewel(gold,SIMD3(0.181,0.10,0),0.037)
        case .frog:
            let lime=mat(0x9bd365),deep=mat(0x528443),eye=mat(0xfffde9)
            sphere(lime,SIMD3(-0.015,0.073,0),SIMD3(0.199,0.144,0.190))
            band(deep,0.016,0.182,0.044)
            for z:Float in [-1,1] {
                sphere(lime,SIMD3(0.037,0.195,0.122*z),SIMD3(0.082,0.093,0.081))
                sphere(eye,SIMD3(0.092,0.221,0.124*z),SIMD3(0.049,0.058,0.049))
                sphere(black,SIMD3(0.128,0.225,0.125*z),SIMD3(0.020,0.024,0.023))
            }
            tube(deep,[SIMD3(0.173,0.07,-0.063),SIMD3(0.181,0.056,0),SIMD3(0.173,0.07,0.063)],[0.006,0.008,0.006])
        case .ushanka:
            let wool=mat(0x8c766b),fur=mat(0xc9b6a1),seam=mat(0x6c594e)
            sphere(wool,SIMD3(-0.02,0.085,0),SIMD3(0.196,0.17,0.185))
            band(seam,0.035,0.181,0.044)
            let brow=box(fur,SIMD3(0.145,0.09,0),SIMD3(0.078,0.133,0.298),0.037)
            brow.simdEulerAngles.z = -0.09
            for z:Float in [-1,1] {
                let flap=sphere(fur,SIMD3(-0.04,-0.055,0.183*z),SIMD3(0.114,0.139,0.047))
                flap.simdEulerAngles.x=z*0.13
                tube(seam,[SIMD3(-0.04,-0.13,0.183*z),SIMD3(-0.075,-0.20,0.193*z),SIMD3(-0.055,-0.226,0.18*z)],[0.009,0.006,0.002])
            }
        case .trafficCone:
            let safety=mat(0xf47b27),reflector=mat(0xfff8df),rubber=mat(0x45423d)
            box(rubber,SIMD3(0,0.012,0),SIMD3(0.39,0.04,0.39),0.021)
            cone(safety,SIMD3(0,0.22,0),0.159,0.023,0.39)
            cone(reflector,SIMD3(0,0.118,0),0.145,0.123,0.066)
            cone(reflector,SIMD3(0,0.257,0),0.099,0.078,0.060)
        case .tfScout:
            let cap=mat(0x47494b),trim=mat(0x35363c),audio=mat(0x767a80)
            sphere(cap,SIMD3(-0.02,0.06,0),SIMD3(0.183,0.135,0.169))
            sphere(trim,SIMD3(0.16,0.018,0),SIMD3(0.171,0.026,0.144))
            for z:Float in [-1,1] {
                tube(audio,[SIMD3(-0.05,-0.045,0.173*z),SIMD3(-0.08,0.06,0.18*z),SIMD3(-0.09,0.15,0.12*z),SIMD3(-0.08,0.19,0.02*z)],[0.017,0.016,0.014,0.010])
                sphere(audio,SIMD3(-0.045,-0.048,0.183*z),SIMD3(0.061,0.079,0.026))
            }
            tube(trim,[SIMD3(-0.01,-0.06,0.20),SIMD3(0.09,-0.12,0.189),SIMD3(0.18,-0.16,0.13)],[0.009,0.008,0.012])
        case .tfSoldier:
            let helmet=mat(0x555c3e),rim=mat(0x424832)
            let dome=sphere(helmet,SIMD3(-0.022,0.04,0),SIMD3(0.212,0.164,0.198))
            dome.simdEulerAngles.z = -0.14
            disk(rim,SIMD3(0.006,-0.018,0),0.207,0.044,SIMD2(1.15,1))
            band(helmet,0.025,0.197,0.045)
            for z:Float in [-1,1]{tube(rim,[SIMD3(-0.046,-0.03,0.17*z),SIMD3(-0.04,-0.17,0.13*z),SIMD3(0.04,-0.20,0.10*z)],[0.014,0.013,0.007])}
        case .tfPyro:
            let hood=mat(0x37333b),lens=mat(0xd4d7bf),metal=mat(0x777676),rubber=mat(0x252329)
            sphere(hood,SIMD3(-0.03,0.002,0),SIMD3(0.205,0.20,0.184))
            for z:Float in [-1,1] {
                let bezel=sphere(metal,SIMD3(0.073,-0.073,0.162*z),SIMD3(0.062,0.057,0.035))
                bezel.simdEulerAngles.y = z*0.16
                sphere(lens,SIMD3(0.090,-0.073,0.188*z),SIMD3(0.045,0.041,0.012))
            }
            let filter=disk(rubber,SIMD3(0.17,-0.134,0.02),0.068,0.08);filter.simdEulerAngles.z = -.pi/2
            let end=disk(metal,SIMD3(0.216,-0.134,0.02),0.052,0.012);end.simdEulerAngles.z = -.pi/2
        case .tfDemoman:
            let knit=mat(0x2b2b32),seam=mat(0x474951)
            sphere(knit,SIMD3(-0.025,0.066,0),SIMD3(0.178,0.145,0.166))
            band(seam,0.017,0.176,0.057)
            let strap=ring(black,SIMD3(0,-0.064,0),0.158,0.011);strap.simdEulerAngles.z = -0.18
            sphere(black,SIMD3(0.085,-0.105,0.152),SIMD3(0.054,0.059,0.023))
        case .tfHeavy:
            let leather=mat(0x65423b),fur=mat(0x9c785d),badge=mat(0xcaa342)
            sphere(leather,SIMD3(-0.03,0.073,0),SIMD3(0.209,0.158,0.192))
            box(fur,SIMD3(0.129,0.067,0),SIMD3(0.103,0.135,0.304),0.037)
            for z:Float in [-1,1] {sphere(fur,SIMD3(-0.043,-0.021,0.187*z),SIMD3(0.118,0.106,0.041))}
            star(badge,SIMD3(0.192,0.071,0),0.047)
        case .tfEngineer:
            let hard=mat(0xe8ad32),bandColor=mat(0x6c4c25),lens=mat(0x455664)
            sphere(hard,SIMD3(-0.022,0.058,0),SIMD3(0.201,0.174,0.184))
            disk(hard,SIMD3(0.014,0.004,0),0.213,0.036,SIMD2(1.16,1))
            box(hard,SIMD3(0,0.17,0),SIMD3(0.23,0.08,0.037),0.015)
            for z:Float in [-1,1] {sphere(bandColor,SIMD3(0.081,-0.07,0.161*z),SIMD3(0.063,0.056,0.026));sphere(lens,SIMD3(0.096,-0.07,0.181*z),SIMD3(0.046,0.041,0.012))}
        case .tfMedic:
            let cap=mat(0xf3efe5),rim=mat(0xbbb9b4),lens=mat(0x96aebb)
            disk(cap,SIMD3(0,0.06,0),0.171,0.12)
            sphere(cap,SIMD3(0,0.117,0),SIMD3(0.171,0.053,0.17))
            box(red,SIMD3(0.171,0.075,0),SIMD3(0.012,0.077,0.024),0.003)
            box(red,SIMD3(0.171,0.075,0),SIMD3(0.012,0.024,0.077),0.003)
            for z:Float in [-1,1] {sphere(rim,SIMD3(0.081,-0.082,0.153*z),SIMD3(0.049,0.047,0.025));sphere(lens,SIMD3(0.094,-0.082,0.17*z),SIMD3(0.038,0.037,0.010))}
        case .tfSniper:
            let felt=mat(0x826446),strap=mat(0x493a2f),sunglass=mat(0x52392a)
            let brim=disk(felt,SIMD3(0.015,0.01,0),0.24,0.033,SIMD2(1.24,1))
            brim.simdEulerAngles.z = -0.06
            sphere(felt,SIMD3(-0.028,0.079,0),SIMD3(0.158,0.125,0.141))
            band(strap,0.035,0.155,0.041)
            let flap=sphere(felt,SIMD3(-0.03,0.064,0.192),SIMD3(0.19,0.038,0.056));flap.simdEulerAngles.x = -0.57
            for z:Float in [-1,1]{sphere(strap,SIMD3(0.09,-0.085,0.152*z),SIMD3(0.045,0.044,0.023));sphere(sunglass,SIMD3(0.107,-0.084,0.17*z),SIMD3(0.035,0.033,0.01))}
        case .tfSpy:
            let balaclava=mat(0xa8443b),seam=mat(0x7f302f)
            sphere(balaclava,SIMD3(-0.055,-0.01,0),SIMD3(0.187,0.185,0.173))
            // Open face and bill keep the goose recognizable.
            for z:Float in [-1,1]{let side=sphere(balaclava,SIMD3(-0.077,-0.118,0.128*z),SIMD3(0.092,0.123,0.045));side.simdEulerAngles.x=z*0.12}
            tube(seam,[SIMD3(-0.15,-0.105,0),SIMD3(-0.235,-0.018,0),SIMD3(-0.072,0.175,0),SIMD3(0.095,0.13,0)],[0.008,0.008,0.006,0.003])
        case .detective:
            let tweed=mat(0x947756),trim=mat(0x65513f)
            sphere(tweed,SIMD3(-0.01,0.07,0),SIMD3(0.186,0.135,0.173))
            for x:Float in [-1,1]{sphere(trim,SIMD3(0.14*x,0.017,0),SIMD3(0.14,0.025,0.13))}
            for z:Float in [-1,1] {sphere(tweed,SIMD3(-0.04,-0.025,0.15*z),SIMD3(0.10,0.07,0.032))}
            for i in -2...2 {let z=Float(i)*0.047;tube(trim,[SIMD3(-0.15,0.07,z),SIMD3(0,0.175,z),SIMD3(0.15,0.07,z)],[0.005,0.005,0.005])}
            sphere(trim,SIMD3(-0.025,0.196,0),SIMD3(0.025,0.013,0.040))
        case .knight:
            let steel=mat(0x8e9ba6),edge=mat(0xe5edf0),slit=mat(0x263038)
            sphere(steel,SIMD3(-0.024,0.055,0),SIMD3(0.199,0.185,0.183))
            box(steel,SIMD3(0.13,0.016,0),SIMD3(0.12,0.17,0.265),0.032)
            box(slit,SIMD3(0.192,0.057,0),SIMD3(0.015,0.040,0.235),0.008)
            for z:Float in [-1,0,1] {box(slit,SIMD3(0.193,-0.004,z*0.058),SIMD3(0.015,0.064,0.016),0.003)}
            band(edge,0.02,0.185,0.025)
            let crest=sphere(red,SIMD3(-0.06,0.221,0),SIMD3(0.18,0.065,0.045));crest.simdEulerAngles.z = -0.25
        case .viking:
            let bronze=mat(0x99815c),ivory=mat(0xf1ddb0)
            sphere(black,SIMD3(0,0.058,0),SIMD3(0.185,0.158,0.177))
            band(bronze,0.032,0.192,0.049)
            box(bronze,SIMD3(0.168,0.071,0),SIMD3(0.035,0.14,0.036))
            for z:Float in [-1,1] {tube(ivory,[SIMD3(-0.02,0.075,0.15*z),SIMD3(-0.018,0.15,0.23*z),SIMD3(-0.07,0.25,0.25*z),SIMD3(-0.11,0.33,0.21*z)],[0.067,0.055,0.033,0.003]);sphere(bronze,SIMD3(-0.023,0.09,0.16*z),SIMD3(0.052,0.066,0.043))}
        case .jester:
            let jade=mat(0x339e83)
            sphere(purple,SIMD3(0,0.035,0),SIMD3(0.18,0.087,0.164))
            for i in 0..<3 {
                let a=Float(i)*2*Float.pi/3,v=SIMD3<Float>(cos(a),0,sin(a))
                let tip=v*0.235+SIMD3(0,0.20,0)
                tube([red,purple,jade][i],[v*0.05+SIMD3(0,0.06,0),v*0.09+SIMD3(0,0.23,0),v*0.19+SIMD3(0,0.29,0),tip],[0.085,0.072,0.038,0.004])
                sphere(gold,tip,SIMD3(repeating:0.035))
            };band(gold,0.023,0.18,0.035)
        case .headphones:
            let pad=mat(0x383945),accent=mat(0x9f87dd)
            tube(accent,[SIMD3(0,-0.05,-0.179),SIMD3(0,0.14,-0.17),SIMD3(0,0.225,0),SIMD3(0,0.14,0.17),SIMD3(0,-0.05,0.179)],[0.018,0.022,0.027,0.022,0.018],0.65)
            for z:Float in [-1,1] {sphere(pad,SIMD3(0,-0.05,0.171*z),SIMD3(0.066,0.083,0.037));sphere(accent,SIMD3(0,-0.05,0.198*z),SIMD3(0.052,0.065,0.017))}
        case .catEars:
            let pink=mat(0xf0a8c0)
            band(black,0.016,0.164,0.025)
            for z:Float in [-1,1] {let ear=cone(black,SIMD3(-0.03,0.132,0.128*z),0.088,0.002,0.222);ear.simdScale=SIMD3(0.76,1,1.1);ear.simdEulerAngles.x=z*0.20
                let inset=cone(pink,SIMD3(0.013,0.137,0.129*z),0.059,0.001,0.145);inset.simdScale=SIMD3(0.15,1,1)}
        case .bunnyEars:
            let pink=mat(0xf4aac7)
            band(white,0.025,0.169,0.044)
            for z:Float in [-1,1] {let ear=sphere(white,SIMD3(-0.035,0.213,0.10*z),SIMD3(0.048,0.203,0.066));ear.simdEulerAngles.x=z*0.16
                let inside=sphere(pink,SIMD3(0.007,0.214,0.118*z),SIMD3(0.010,0.151,0.043));inside.simdEulerAngles.x=z*0.16}
        case .foxHood:
            let orange=mat(0xdf782d),cream=mat(0xffe8c4),nose=mat(0x2c292e)
            sphere(orange,SIMD3(-0.02,0.046,0),SIMD3(0.19,0.14,0.18))
            for z:Float in [-1,1]{let ear=cone(orange,SIMD3(-0.04,0.18,0.14*z),0.09,0.003,0.24);ear.simdEulerAngles.x=z*0.19
                let inner=cone(cream,SIMD3(0.006,0.18,0.144*z),0.057,0.001,0.15);inner.simdScale=SIMD3(0.13,1,1)
                sphere(cream,SIMD3(0.103,0.038,0.087*z),SIMD3(0.071,0.039,0.074))}
            sphere(nose,SIMD3(0.175,0.049,0),SIMD3(0.025,0.018,0.031))
        case .panda:
            sphere(white,SIMD3(0,0.07,0),SIMD3(0.19,0.15,0.18))
            for z:Float in [-1,1]{sphere(black,SIMD3(-0.06,0.192,0.14*z),SIMD3(0.067,0.069,0.056));sphere(black,SIMD3(0.135,0.065,0.079*z),SIMD3(0.035,0.047,0.042));frontJewel(white,SIMD3(0.164,0.077,0.078*z),0.012)}
            sphere(black,SIMD3(0.18,0.017,0),SIMD3(0.022,0.019,0.025))
        case .aviator:
            let hide=mat(0x875939),glass=mat(0x58798e),trim=mat(0xb38a55)
            sphere(hide,SIMD3(-0.035,0.06,0),SIMD3(0.188,0.157,0.179))
            for z:Float in [-1,1]{sphere(hide,SIMD3(-0.035,-0.075,0.15*z),SIMD3(0.105,0.132,0.049));sphere(trim,SIMD3(0.12,0.073,0.08*z),SIMD3(0.047,0.061,0.067));sphere(glass,SIMD3(0.154,0.078,0.08*z),SIMD3(0.018,0.049,0.052))}
            band(trim,0.032,0.183,0.023)
        case .graduate:
            sphere(black,SIMD3(0,0.043,0),SIMD3(0.16,0.087,0.15))
            let board=box(black,SIMD3(0,0.127,0),SIMD3(0.39,0.035,0.39));board.simdEulerAngles.y=Float.pi/4
            sphere(gold,SIMD3(0,0.154,0),SIMD3(repeating:0.024))
            tube(gold,[SIMD3(0,0.154,0),SIMD3(0.12,0.153,0.14),SIMD3(0.18,0.125,0.18),SIMD3(0.19,0.01,0.19)],[0.009,0.008,0.008,0.013])
        case .straw:
            let straw=mat(0xd8b66e),reed=mat(0xc59b50)
            disk(straw,SIMD3(0,0.018,0),0.257,0.027,SIMD2(1.05,1))
            sphere(straw,SIMD3(0,0.073,0),SIMD3(0.158,0.125,0.149))
            band(red,0.049,0.159,0.041)
            for i in 0...4 {ring(reed,SIMD3(0,0.033,0),0.18+CGFloat(i)*0.018,0.004)}
        case .kasa:
            let straw=mat(0xe1c083),reed=mat(0xbd9350)
            cone(straw,SIMD3(0,0.108,0),0.277,0.013,0.21)
            ring(reed,SIMD3(0,0.012,0),0.265,0.008)
            for i in 0..<16{let a=Float(i)*2*Float.pi/16;let v=SIMD3<Float>(cos(a),0,sin(a));tube(reed,[SIMD3(0,0.207,0),v*0.14+SIMD3(0,0.106,0),v*0.269+SIMD3(0,0.017,0)],[0.003,0.004,0.004])}
        case .sombrero:
            let straw=mat(0xe4c686),reed=mat(0xa25038)
            let brim=sphere(straw,SIMD3(0,0.019,0),SIMD3(0.29,0.042,0.27));brim.simdEulerAngles.z=0.025
            sphere(straw,SIMD3(0,0.09,0),SIMD3(0.14,0.175,0.132))
            band(reed,0.055,0.146,0.05);ring(red,SIMD3(0,0.025,0),0.255,0.009);ring(green,SIMD3(0,0.025,0),0.235,0.008)
            for i in 0..<12{let a=Float(i)*2*Float.pi/12;sphere(gold,SIMD3(0.147*cos(a),0.058,0.147*sin(a)),SIMD3(repeating:0.012))}
        case .bucket:
            let canvas=mat(0x91a68d),trim=mat(0x647b67)
            cone(canvas,SIMD3(0,0.092,0),0.168,0.151,0.165)
            cone(canvas,SIMD3(0,0.024,0),0.234,0.172,0.058)
            ring(trim,SIMD3(0,0.034,0),0.172,0.006);ring(trim,SIMD3(0,-0.003,0),0.226,0.006)
        case .firefighter:
            let visor=mat(0xae3335),stripe=mat(0xf4d465)
            sphere(red,SIMD3(-0.02,0.075,0),SIMD3(0.204,0.174,0.184))
            disk(visor,SIMD3(-0.045,0.018,0),0.215,0.035,SIMD2(1.30,1))
            box(red,SIMD3(-0.008,0.178,0),SIMD3(0.28,0.077,0.043),0.02)
            box(gold,SIMD3(0.159,0.087,0),SIMD3(0.026,0.086,0.092),0.01);star(stripe,SIMD3(0.184,0.087,0),0.039)
        case .police:
            let navy=mat(0x273a56)
            sphere(navy,SIMD3(-0.018,0.079,0),SIMD3(0.198,0.116,0.18))
            sphere(black,SIMD3(0.14,0.019,0),SIMD3(0.162,0.024,0.146));band(black,0.036,0.176,0.04);star(gold,SIMD3(0.175,0.076,0),0.052)
        case .bandana:
            sphere(red,SIMD3(-0.04,0.038,0),SIMD3(0.175,0.109,0.158));band(darkRed,0.019,0.167,0.036)
            sphere(red,SIMD3(-0.185,0.012,0),SIMD3(0.049,0.038,0.053))
            for z:Float in [-1,1]{tube(red,[SIMD3(-0.19,0.012,0.02*z),SIMD3(-0.24,-0.038,0.055*z),SIMD3(-0.28,-0.092,0.08*z)],[0.034,0.027,0.003],0.55)}
        case .party:
            let candy=mat(0xf28fc1)
            cone(candy,SIMD3(0,0.18,0),0.16,0.007,0.35)
            band(purple,0.027,0.163,0.037);sphere(gold,SIMD3(0,0.36,0),SIMD3(repeating:0.038))
            for j in 0..<3{let r=Float(0.124-Float(j)*0.039);let y=Float(0.08+Float(j)*0.09)
                for i in 0..<6{let a=Float(i)*2*Float.pi/6+Float(j)*0.4;sphere(i%2==0 ? white:purple,SIMD3(r*cos(a),y,r*sin(a)),SIMD3(repeating:0.018))}}
        case .cake:
            let sponge=mat(0xe1ae77),icing=mat(0xffd7dc)
            disk(sponge,SIMD3(0,0.048,0),0.179,0.085);disk(icing,SIMD3(0,0.099,0),0.184,0.035)
            for i in 0..<12{let a=Float(i)*2*Float.pi/12;sphere(icing,SIMD3(0.177*cos(a),0.087,0.177*sin(a)),SIMD3(0.024,0.037,0.025))}
            for z:Float in [-1,0,1]{disk(z==0 ? blue:purple,SIMD3(0.035,0.168,0.09*z),0.016,0.10);sphere(gold,SIMD3(0.035,0.231,0.09*z),SIMD3(0.017,0.030,0.017))}
        case .ufo:
            let alloy=mat(0xa5b7c7),light=mat(0x97e7b6),dome=mat(0x487e88)
            sphere(alloy,SIMD3(0,0.065,0),SIMD3(0.27,0.055,0.25))
            sphere(dome,SIMD3(0,0.115,0),SIMD3(0.124,0.117,0.120));ring(alloy,SIMD3(0,0.08,0),0.124,0.015)
            for i in 0..<12{let a=Float(i)*2*Float.pi/12;sphere(i%2==0 ? light:gold,SIMD3(0.238*cos(a),0.066,0.221*sin(a)),SIMD3(repeating:0.024))}
            for z:Float in [-1,1] {sphere(light,SIMD3(0.102,0.142,0.050*z),SIMD3(0.014,0.032,0.023));sphere(black,SIMD3(0.113,0.142,0.050*z),SIMD3(0.009,0.022,0.013))}
        case .flowers:
            let leaf=mat(0x60864b),pink=mat(0xe27d95),lavender=mat(0xb494cf)
            ring(green,SIMD3(0,0.025,0),0.161,0.020)
            for k in 0..<7 {
                let a=Float(k)*2*Float.pi/7;let center=SIMD3<Float>(0.167*cos(a),0.052,0.167*sin(a))
                let l=sphere(leaf,center+SIMD3(-sin(a)*0.038,0.004,cos(a)*0.038),SIMD3(0.052,0.015,0.021));l.simdEulerAngles.y = -a
                for j in 0..<5 {let b=Float(j)*2*Float.pi/5
                    let p=center+SIMD3(cos(b)*0.027,0.015,sin(b)*0.027)
                    sphere(k%3==0 ? pink:k%3==1 ? lavender:white,p,SIMD3(0.027,0.018,0.027))
                }
                sphere(gold,center+SIMD3(0,0.032,0),SIMD3(repeating:0.021))
            }
        }
        return root
    }
}

/// Blender-refined meshes are packed in a compact, validated format with
/// sRGB palette groups, smooth corner normals and shared cached geometry.
/// No Blender installation or heavyweight interchange parser at runtime.
enum GooseHatMeshLibrary {
    private static let cache:NSCache<NSNumber,SCNNode>={
        let c=NSCache<NSNumber,SCNNode>();c.countLimit=54;c.totalCostLimit=64*1024*1024;return c
    }()
    private static func source(_ hat:GooseHat)->URL? {
        if let path=ProcessInfo.processInfo.environment["GOOSE_HAT_ASSET_DIR"] {
            return URL(fileURLWithPath:path).appendingPathComponent("Hat-\(hat.rawValue).hat")
        }
        return Bundle.main.url(forResource:"Hat-\(hat.rawValue)",withExtension:"hat",subdirectory:"Hats3D")
    }
    static func make(_ hat:GooseHat)->SCNNode? {
        guard hat != .none else{return nil}
        let key=NSNumber(value:hat.rawValue)
        if let existing=cache.object(forKey:key){return existing.clone()}
        guard let url=source(hat),let data=try? Data(contentsOf:url),data.count>=8,data.count<8*1024*1024,
              data.prefix(4)==Data("YAGH".utf8) else{return nil}
        var cursor=4
        func readUInt()->Int? {
            guard cursor+4<=data.count else{return nil}
            let n=data.withUnsafeBytes{$0.loadUnaligned(fromByteOffset:cursor,as:UInt32.self)}
            cursor+=4;return Int(UInt32(littleEndian:n))
        }
        guard let groups=readUInt(),(1...128).contains(groups) else{return nil}
        let root=SCNNode();root.name="Blender hat: \(hat.title)"
        for _ in 0..<groups {
            guard let hex=readUInt(),hex<=0xffffff,
                let count=readUInt(),(3...250000).contains(count),
                let indexCount=readUInt(),(3...1000000).contains(indexCount),indexCount%3==0,
                cursor+count*24+indexCount*4<=data.count else{return nil}
            let verts=data.subdata(in:cursor..<cursor+count*24);cursor+=count*24
            let faces=data.subdata(in:cursor..<cursor+indexCount*4);cursor+=indexCount*4
            let valid=faces.withUnsafeBytes{raw in
                (0..<indexCount).allSatisfy{Int(UInt32(littleEndian:raw.loadUnaligned(fromByteOffset:$0*4,as:UInt32.self)))<count}
            }
            guard valid else{return nil}
            let vertex=SCNGeometrySource(data:verts,semantic:.vertex,vectorCount:count,usesFloatComponents:true,componentsPerVector:3,bytesPerComponent:4,dataOffset:0,dataStride:24)
            let normal=SCNGeometrySource(data:verts,semantic:.normal,vectorCount:count,usesFloatComponents:true,componentsPerVector:3,bytesPerComponent:4,dataOffset:12,dataStride:24)
            let element=SCNGeometryElement(data:faces,primitiveType:.triangles,primitiveCount:indexCount/3,bytesPerIndex:4)
            let geometry=SCNGeometry(sources:[vertex,normal],elements:[element])
            let material=SCNMaterial()
            material.diffuse.contents=NSColor(srgbRed:CGFloat((hex>>16)&255)/255,green:CGFloat((hex>>8)&255)/255,blue:CGFloat(hex&255)/255,alpha:1)
            material.lightingModel = .lambert;material.isDoubleSided=true
            if hat == .halo {material.emission.contents=NSColor(srgbRed:0.19,green:0.12,blue:0.02,alpha:1)}
            geometry.firstMaterial=material;root.addChildNode(SCNNode(geometry:geometry))
        }
        guard cursor==data.count else{return nil}
        cache.setObject(root,forKey:key,cost:data.count)
        return root.clone()
    }
    static func catalogueFixtureChecks()->Bool {
        GooseHat.allCases.filter{$0 != .none}.allSatisfy { hat in
            guard let model=make(hat),model.childNodes.count>0 else{return false}
            let b=model.boundingBox
            return b.max.x-b.min.x>0.02 && b.max.y-b.min.y>0.015 && b.max.z-b.min.z>0.02 &&
                max(b.max.x-b.min.x,b.max.y-b.min.y,b.max.z-b.min.z)<0.95
        }
    }
}
