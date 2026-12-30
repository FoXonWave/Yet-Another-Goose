import AppKit
import SceneKit
import simd

/// Stable, user-facing catalogue. Model nodes are built only for a chosen hat.
enum GooseHat: Int, CaseIterable {
    case none, santa, devil, halo, goat, teemo, wizard, witch, crown, pirate, cowboy
    case sailor, beret, baseball, beanie, topHat, mushroom, astronaut, chef, samurai, flowers
    var title:String {
        ["Без головного убора","Колпак Санты","Красные рожки","Нимб","Козлиные рога","Шапка Тимо","Колпак мага","Шляпа ведьмы","Корона","Треуголка","Ковбойская шляпа","Бескозырка","Берет","Бейсболка","Вязаная шапка","Цилиндр","Мухомор","Шлем астронавта","Колпак повара","Кабуто","Венок"][rawValue]
    }
    /// +X points toward the bill, +Y up. Origin lies on the crown of the head.
    static func make(_ hat:GooseHat)->SCNNode? {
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
