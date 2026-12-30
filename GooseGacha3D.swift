import AppKit
@preconcurrency import SceneKit
import simd
import SwiftUI

/// Orthographic camera roll about a world-space contact point. The base
/// remains stationary in the viewport rather than orbiting the view centre.
enum GooseGachaRock {
    static let pivot=SIMD3<Float>(0,0.15,0)
    static func pose(position:SIMD3<Float>,orientation:simd_quatf,angle:Float)->(SIMD3<Float>,simd_quatf) {
        let axis=orientation.act(SIMD3<Float>(0,0,1))
        let roll=simd_quatf(angle:angle,axis:axis)
        return (pivot+roll.act(position-pivot),roll*orientation)
    }
    static func fixtureChecks()->Bool {
        let position=SIMD3<Float>(3,3.94,8.8)
        let orientation=simd_quatf(angle:0.31,axis:SIMD3<Float>(0,1,0))*simd_quatf(angle:-0.16,axis:SIMD3<Float>(1,0,0))
        func view(_ point:SIMD3<Float>,_ c:SIMD3<Float>,_ q:simd_quatf)->SIMD3<Float>{q.inverse.act(point-c)}
        let restBase=view(pivot,position,orientation)
        let top=SIMD3<Float>(0,4.66,0)
        let restTop=view(top,position,orientation)
        for angle:Float in [-0.035,0.035] {
            let (p,q)=pose(position:position,orientation:orientation,angle:angle)
            guard simd_length(view(pivot,p,q)-restBase)<0.0001,
                abs(view(top,p,q).x-restTop.x)>0.13 else{return false}
        }
        return true
    }
}

/// Native SceneKit cabinet, rigid capsule hemispheres, real accessory meshes,
/// physics bodies and animated prize. All geometry is created locally.
@MainActor final class GooseGachaScene {
    let scene=SCNScene()
    let camera=SCNNode()
    private let cabinet=SCNNode()
    private let knob=SCNNode()
    private var cameraRestPosition=SIMD3<Float>.zero
    private var cameraRestOrientation=simd_quatf(angle:0,axis:SIMD3<Float>(0,0,1))
    private let ballRadius:CGFloat=0.255
    private let floorY:Float=2.43
    private var balls:[SCNNode]=[]
    private var prizeRoot:SCNNode?
    private var prizeTop:SCNNode?
    private var prizeBottom:SCNNode?
    private var prizeHat:SCNNode?
    private var phase:GooseGachaPhase?
    private var owned:[Int]
    private var selectedPrize:GooseHat?
    private var openedPrize=false
    private var prizeFX:SCNNode?
    private let coinEffects=SCNNode()
    var onSpin:(()->Void)?
    private let palette:[UInt32]=[0xf8f4ef,0xb9dfbe,0xa3c9f8,0xf7c592,0xf5a5a8]

    init(owned:[Int]) {
        self.owned=owned
        scene.background.contents=NSColor.clear
        scene.physicsWorld.gravity=SCNVector3(0,-9.81,0)
        scene.rootNode.addChildNode(cabinet);cabinet.addChildNode(coinEffects)
        makeCabinet();makeLights();makePile()
    }
    private static func rgb(_ c:UInt32,alpha:CGFloat=1)->NSColor {
        NSColor(srgbRed:CGFloat((c>>16)&255)/255,green:CGFloat((c>>8)&255)/255,blue:CGFloat(c&255)/255,alpha:alpha)
    }
    private func material(_ color:UInt32,metal:CGFloat=0,rough:CGFloat=0.34,emission:UInt32?=nil)->SCNMaterial {
        let m=SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents=Self.rgb(color);m.metalness.contents=metal;m.roughness.contents=rough
        if let emission {m.emission.contents=Self.rgb(emission)}
        return m
    }
    private func glass(_ color:UInt32,opacity:CGFloat)->SCNMaterial {
        let m=SCNMaterial();m.lightingModel = .blinn;m.diffuse.contents=Self.rgb(color)
        m.specular.contents=NSColor.white;m.shininess=0.85;m.transparency=opacity
        m.blendMode = .alpha;m.writesToDepthBuffer=false;m.isDoubleSided=true
        return m
    }
    private func node(_ geo:SCNGeometry,_ mat:SCNMaterial,_ pos:SIMD3<Float>,parent:SCNNode?=nil,name:String?=nil)->SCNNode {
        geo.firstMaterial=mat
        let n=SCNNode(geometry:geo);n.simdPosition=pos;n.name=name
        (parent ?? cabinet).addChildNode(n)
        return n
    }
    @discardableResult private func box(_ w:CGFloat,_ h:CGFloat,_ d:CGFloat,_ radius:CGFloat,_ pos:SIMD3<Float>,_ mat:SCNMaterial,parent:SCNNode?=nil,name:String?=nil)->SCNNode {
        node(SCNBox(width:w,height:h,length:d,chamferRadius:radius),mat,pos,parent:parent,name:name)
    }
    @discardableResult private func plate(_ w:CGFloat,_ h:CGFloat,_ r:CGFloat,_ depth:CGFloat,_ pos:SIMD3<Float>,_ mat:SCNMaterial,parent:SCNNode?=nil,name:String?=nil)->SCNNode {
        let path=NSBezierPath(roundedRect:CGRect(x:-w/2,y:-h/2,width:w,height:h),xRadius:r,yRadius:r)
        let g=SCNShape(path:path,extrusionDepth:depth);g.chamferRadius=min(0.012,depth/3)
        return node(g,mat,pos,parent:parent,name:name)
    }
    @discardableResult private func disc(_ radius:CGFloat,_ depth:CGFloat,_ pos:SIMD3<Float>,_ mat:SCNMaterial,parent:SCNNode?=nil,name:String?=nil)->SCNNode {
        let g=SCNCylinder(radius:radius,height:depth);g.radialSegmentCount=48
        let n=node(g,mat,pos,parent:parent,name:name);n.simdEulerAngles.x=Float.pi/2;return n
    }
    @discardableResult private func ring(_ radius:CGFloat,_ width:CGFloat,_ pos:SIMD3<Float>,_ mat:SCNMaterial,parent:SCNNode?=nil,name:String?=nil)->SCNNode {
        let geo=SCNTorus(ringRadius:radius,pipeRadius:width);geo.ringSegmentCount=52;geo.pipeSegmentCount=12
        let n=node(geo,mat,pos,parent:parent,name:name);n.simdEulerAngles.x=Float.pi/2;return n
    }
    private func label(_ text:String,width:CGFloat,position:SIMD3<Float>,color:SCNMaterial,parent:SCNNode?=nil)->SCNNode {
        let geom=SCNText(string:text,extrusionDepth:0.004);geom.font=NSFont.systemFont(ofSize:12,weight:.heavy);geom.flatness=0.2
        let n=node(geom,color,position,parent:parent)
        let (lo,hi)=n.boundingBox
        let scale=Float(width)/max(0.001,Float(hi.x-lo.x))
        n.simdScale=SIMD3(repeating:scale)
        n.pivot=SCNMatrix4MakeTranslation((lo.x+hi.x)/2,(lo.y+hi.y)/2,0)
        return n
    }
    private func wall(width:CGFloat,height:CGFloat,length:CGFloat,position:SIMD3<Float>) {
        let n=SCNNode();n.simdPosition=position
        n.physicsBody=SCNPhysicsBody(type:.static,shape:SCNPhysicsShape(geometry:SCNBox(width:width,height:height,length:length,chamferRadius:0),options:nil))
        n.physicsBody?.restitution=0.15;n.physicsBody?.friction=0.64
        scene.rootNode.addChildNode(n)
    }

    private func makeCabinet() {
        let white=material(0xf4f2ef,metal:0.10,rough:0.32)
        let whiteEdge=material(0xe0e3e7,metal:0.26,rough:0.36)
        let chrome=material(0xc3d0d8,metal:0.75,rough:0.25)
        let whiteMetal=material(0xf0f5f7,metal:0.46,rough:0.29)
        let ink=material(0x18232a,rough:0.58)
        let dark=material(0x1a232b,metal:0.16,rough:0.44)
        let lightBlue=material(0xbfe7ff,rough:0.22,emission:0x7597c4)
        let lavender=material(0xd8d8ff,rough:0.3,emission:0x8f8cd8)
        let redGlow=material(0xff5c5e,rough:0.28,emission:0xd64245)
        let lacquer=material(0xc92236,metal:0.08,rough:0.28)
        let redTrim=material(0xe9444d,metal:0.18,rough:0.29)
        let mintGlow=material(0xbbf6df,rough:0.25,emission:0x69b5ab)
        // White cabinet with softened edges and the characteristic separate
        // top housing, glass middle and tall lower control face.
        box(2.69,2.26,1.65,0.14,SIMD3(0,1.25,0),white)
        box(2.75,0.20,1.73,0.06,SIMD3(0,0.19,0),lacquer)
        box(2.75,0.17,1.67,0.05,SIMD3(0,2.40,0),redTrim)
        box(2.64,0.32,1.61,0.12,SIMD3(0,4.66,0),lacquer)
        box(2.48,2.03,0.10,0.035,SIMD3(0,3.54,-0.77),whiteEdge)
        // The acrylic bin is truly volumetric. Its front panel bows out in
        // the same rounded, softly illuminated spirit as the reference.
        let acrylic=glass(0xd8efff,opacity:0.13)
        let sideAcrylic=glass(0xe0e8ff,opacity:0.19)
        let front=plate(2.53,2.02,0.24,0.035,SIMD3(0,3.52,0.86),acrylic)
        front.renderingOrder=100;front.castsShadow=false
        for side:Float in [-1,1] {
            let n=plate(1.49,2.02,0.15,0.03,SIMD3(side*1.27,3.52,0.04),sideAcrylic)
            n.simdEulerAngles.y=side*Float.pi/2;n.renderingOrder=98;n.castsShadow=false
            box(0.045,1.92,0.055,0.015,SIMD3(side*1.263,3.52,0.76),whiteMetal)
        }
        box(2.48,0.07,1.50,0.025,SIMD3(0,2.48,0),white)
        box(2.45,0.06,1.54,0.02,SIMD3(0,4.46,0),lavender)
        box(2.35,0.032,0.07,0.016,SIMD3(0,4.40,0.70),lightBlue)
        let topText=label("QUACK CAPSULE",width:1.36,position:SIMD3(-0.12,4.66,0.814),color:white)
        topText.renderingOrder=2
        disc(0.053,0.020,SIMD3(1.00,4.66,0.825),redGlow)
        // Curved face, illuminated display panel, real knob assembly.
        plate(1.70,0.45,0.19,0.038,SIMD3(-0.12,2.025,0.835),chrome)
        plate(1.64,0.39,0.17,0.043,SIMD3(-0.12,2.025,0.859),lightBlue)
        _=label("QUACK",width:0.46,position:SIMD3(-0.12,2.025,0.888),color:whiteMetal)
        // Panel controls use an actual 3D round face and rotated handle.
        knob.name="gacha-knob";knob.simdPosition=SIMD3(-0.13,1.34,0.87);cabinet.addChildNode(knob)
        disc(0.415,0.065,SIMD3(0,0,0),dark,parent:knob)
        ring(0.367,0.033,SIMD3(0,0,0.046),redTrim,parent:knob)
        disc(0.325,0.09,SIMD3(0,0,0.052),whiteMetal,parent:knob)
        let lever=plate(0.15,0.51,0.074,0.092,SIMD3(0,0,0.143),white,parent:knob)
        lever.simdEulerAngles.z = -0.34
        for i in 0..<8{
            let a=Float(i)*Float.pi/4
            let tick=plate(0.012,0.055,0.005,0.012,SIMD3(cos(a)*0.374,sin(a)*0.374,0.070),white,parent:knob)
            tick.simdEulerAngles.z=a-Float.pi/2
        }
        let coin=SCNNode();coin.name="gacha-knob";coin.simdPosition=SIMD3(0.76,1.32,0.84);cabinet.addChildNode(coin)
        plate(0.34,0.55,0.035,0.055,SIMD3(0,0,0),dark,parent:coin)
        plate(0.25,0.25,0.022,0.035,SIMD3(0,0.12,0.041),mintGlow,parent:coin)
        _=label(String(GooseGacha.cost),width:0.19,position:SIMD3(0,0.12,0.075),color:ink,parent:coin)
        plate(0.21,0.045,0.013,0.029,SIMD3(0,-0.095,0.048),ink,parent:coin)
        disc(0.045,0.016,SIMD3(-0.83,1.55,0.846),redGlow)
        // Outlet on the lower-left front, like the reference. A dark
        // recessed circular hatch is large enough for an actual capsule.
        disc(0.345,0.035,SIMD3(-0.62,0.65,0.846),dark)
        ring(0.335,0.039,SIMD3(-0.62,0.65,0.872),redTrim)
        disc(0.288,0.017,SIMD3(-0.62,0.65,0.871),ink)
        ring(0.274,0.012,SIMD3(-0.62,0.65,0.884),lightBlue)
        _=label("CAPSULE",width:0.52,position:SIMD3(0.51,0.72,0.849),color:ink)
        _=label("QUACK",width:0.48,position:SIMD3(0.51,0.57,0.849),color:ink)
        _=label("OPEN",width:0.24,position:SIMD3(-0.62,0.26,0.848),color:ink)
        plate(0.60,0.10,0.05,0.028,SIMD3(0,0.185,0.881),redGlow)
        // Tiny real caster wheels and axles.
        for x:Float in [-1.0,1.0] {for z:Float in [-0.54,0.54]{
            let g=SCNCylinder(radius:0.105,height:0.095);g.radialSegmentCount=24
            let caster=node(g,dark,SIMD3(x,0.066,z));caster.simdEulerAngles.z = Float.pi/2
            let hub=node(SCNCylinder(radius:0.047,height:0.102),chrome,SIMD3(x,0.066,z));hub.simdEulerAngles.z=Float.pi/2
        }}
        // Invisible static colliders delimit the physical capsule bin.
        wall(width:2.51,height:0.14,length:1.55,position:SIMD3(0,2.39,0.02))
        wall(width:0.11,height:2.13,length:1.61,position:SIMD3(-1.28,3.49,0.02))
        wall(width:0.11,height:2.13,length:1.61,position:SIMD3(1.28,3.49,0.02))
        wall(width:2.60,height:2.13,length:0.105,position:SIMD3(0,3.49,-0.79))
        wall(width:2.60,height:2.13,length:0.105,position:SIMD3(0,3.49,0.87))
        wall(width:2.60,height:0.11,length:1.61,position:SIMD3(0,4.53,0.02))
        // Floating product style ground shadow, no opaque ground or backdrop.
        let shadow=SCNMaterial();shadow.lightingModel = .shadowOnly;shadow.diffuse.contents=NSColor.white;shadow.writesToDepthBuffer=false;shadow.isDoubleSided=true
        let floor=node(SCNPlane(width:9,height:8),shadow,SIMD3(0,-0.043,0),parent:scene.rootNode)
        floor.simdEulerAngles.x = -Float.pi/2;floor.castsShadow=false
    }
    private func makeLights(){
        camera.camera=SCNCamera();camera.camera!.usesOrthographicProjection=true;camera.camera!.orthographicScale=3.0;camera.camera!.zNear=0.1;camera.camera!.zFar=40
        camera.simdPosition=SIMD3(3.0,3.94,8.8);camera.look(at:SCNVector3(0,2.45,0));cameraRestPosition=camera.simdPosition;cameraRestOrientation=camera.simdOrientation;scene.rootNode.addChildNode(camera)
        func light(_ type:SCNLight.LightType,_ color:UInt32,_ intensity:CGFloat,_ pos:SIMD3<Float>)->SCNNode{
            let n=SCNNode();n.light=SCNLight();n.light!.type=type;n.light!.color=Self.rgb(color);n.light!.intensity=intensity;n.simdPosition=pos;scene.rootNode.addChildNode(n);return n
        }
        _=light(.ambient,0xf2f3ff,430,.zero)
        let key=light(.directional,0xfffbf2,630,SIMD3(-3,7,5));key.look(at:SCNVector3(0,2.4,0))
        key.light?.castsShadow=true;key.light?.shadowMode = .forward;key.light?.shadowRadius=9;key.light?.shadowSampleCount=8;key.light?.shadowMapSize=CGSize(width:1024,height:1024);key.light?.orthographicScale=4.7;key.light?.shadowColor=NSColor.black.withAlphaComponent(0.24)
        let rim=light(.directional,0xd2e6ff,240,SIMD3(4,3,-5));rim.look(at:SCNVector3(0,2.7,0))
        let interior=light(.omni,0xd3d5ff,170,SIMD3(0,4.30,0.12));interior.light?.attenuationStartDistance=0.2;interior.light?.attenuationEndDistance=3
    }

    private func hemisphere(radius:CGFloat,upper:Bool,inside:Bool=false)->SCNGeometry {
        let sides=32,rings=14
        var verts=[SCNVector3](),normals=[SCNVector3](),indices=[Int32]()
        for j in 0...rings {
            let theta=(upper ? 0:Float.pi/2)+Float(j)/Float(rings)*Float.pi/2
            for i in 0...sides {
                let phi=Float(i)/Float(sides)*2*Float.pi
                let n=SIMD3<Float>(sin(theta)*cos(phi),cos(theta),sin(theta)*sin(phi))
                let p=n*Float(radius);verts.append(SCNVector3(p.x,p.y,p.z));normals.append(inside ? SCNVector3(-n.x,-n.y,-n.z) : SCNVector3(n.x,n.y,n.z))
            }
        }
        let stride=sides+1
        for j in 0..<rings {for i in 0..<sides {
            let a=Int32(j*stride+i),b=a+1,c=a+Int32(stride),d=c+1
            indices += inside ? [a,c,b,b,c,d] : [a,b,c,b,d,c]
        }}
        return SCNGeometry(sources:[SCNGeometrySource(vertices:verts),SCNGeometrySource(normals:normals)],elements:[SCNGeometryElement(indices:indices,primitiveType:.triangles)])
    }
    private func capsule(_ hat:GooseHat,radius:CGFloat,actualRarity:Bool)->(SCNNode,SCNNode,SCNNode,SCNNode) {
        let root=SCNNode();root.name="capsule-\(hat.rawValue)"
        let shade=actualRarity ? hat.rarity.colorHex:palette[hat.rarity.rawValue]
        let lowerMaterial=material(shade,rough:0.19)
        let bottom=node(hemisphere(radius:radius,upper:false),lowerMaterial,.zero,parent:root)
        // Thin hollow bowl: reverse-facing inner skin and a narrow rounded
        // lip, with no solid equatorial disk hiding the accessory.
        _=node(hemisphere(radius:radius*0.962,upper:false,inside:true),
               material(shade,rough:0.32),.zero,parent:bottom)
        let rimGeo=SCNTorus(ringRadius:radius*0.981,pipeRadius:radius*0.020);rimGeo.ringSegmentCount=48;rimGeo.pipeSegmentCount=8
        _=node(rimGeo,lowerMaterial,.zero,parent:bottom)
        let cap=node(hemisphere(radius:radius,upper:true),glass(0xddefff,opacity:0.19),.zero,parent:root)
        cap.renderingOrder=22;cap.castsShadow=false
        let source=GooseHat.make(hat) ?? SCNNode()
        // Compute the authored group bounds before flattening; SceneKit's
        // lazy flattened geometry can report zero before first rendering.
        let (lo,hi)=source.boundingBox
        let hatNode=source.flattenedClone()
        let center=SIMD3<Float>(Float(lo.x+hi.x)/2,Float(lo.y+hi.y)/2,Float(lo.z+hi.z)/2)
        let maxExtent=max(Float(hi.x-lo.x),Float(hi.y-lo.y),Float(hi.z-lo.z),0.18)
        let scale=min(1.8,Float(radius)*1.39/maxExtent)
        hatNode.pivot=SCNMatrix4MakeTranslation(CGFloat(center.x),CGFloat(center.y),CGFloat(center.z))
        hatNode.simdScale=SIMD3(repeating:scale);hatNode.simdPosition=SIMD3(0,Float(radius)*0.20,0)
        hatNode.simdEulerAngles.y = -0.62
        root.addChildNode(hatNode)
        return(root,cap,bottom,hatNode)
    }
    /// Roll the camera about the machine's floor contact point, not the
    /// middle of the window. All 3D geometry leans together while gravity
    /// and the physical capsule pile stay stable in world space.
    private func rockMachine() {
        camera.removeAction(forKey:"machine-rock")
        let position=cameraRestPosition,orientation=cameraRestOrientation
        let duration=1.45
        let rock=SCNAction.customAction(duration:duration){node,elapsed in
            let angle=Float(0.038*sin(Double(elapsed)/duration*2*Double.pi))
            let (p,q)=GooseGachaRock.pose(position:position,orientation:orientation,angle:angle)
            node.simdPosition=p;node.simdOrientation=q
        }
        camera.runAction(.repeatForever(rock),forKey:"machine-rock")
    }
    private func settleMachine(animated:Bool) {
        let position=cameraRestPosition,orientation=cameraRestOrientation
        let relative=camera.presentation.simdOrientation*orientation.inverse
        let axis=orientation.act(SIMD3<Float>(0,0,1))
        let initial=max(-0.05,min(0.05,2*atan2(simd_dot(relative.imag,axis),relative.real)))
        camera.removeAction(forKey:"machine-rock")
        if animated && abs(initial)>0.0001 {
            let duration=0.26
            let settle=SCNAction.customAction(duration:duration){node,elapsed in
                let t=Float(min(1,max(0,Double(elapsed)/duration)))
                let angle=initial*(1-t)*(1-t)
                let (p,q)=GooseGachaRock.pose(position:position,orientation:orientation,angle:angle)
                node.simdPosition=p;node.simdOrientation=q
            }
            camera.runAction(.sequence([settle,.run{node in node.simdPosition=position;node.simdOrientation=orientation}]),forKey:"machine-rock")
        } else {camera.simdPosition=position;camera.simdOrientation=orientation}
    }

    private func insertCoins(){
        coinEffects.childNodes.forEach{$0.removeFromParentNode()}
        let gold=material(0xdb9b28,metal:0.52,rough:0.27)
        let face=SCNMaterial();face.diffuse.contents=QuackCoinArt.image;face.lightingModel = .constant;face.isDoubleSided=true
        for i in 0..<5 {
            let coin=SCNNode();coinEffects.addChildNode(coin)
            coin.simdPosition=SIMD3(1.65+Float(i%2)*0.14,2.25+Float(i)*0.09,2.20)
            coin.simdEulerAngles=SIMD3(0.26,Float(i)*0.54,Float(i)*0.3)
            coin.opacity=0
            disc(0.125,0.035,.zero,gold,parent:coin)
            _=node(SCNPlane(width:0.24,height:0.24),face,SIMD3(0,0,0.020),parent:coin)
            let fly=SCNAction.move(to:SCNVector3(0.76,1.225,0.97),duration:0.31);fly.timingMode = .easeInEaseOut
            let turn=SCNAction.rotateTo(x:CGFloat.pi/2,y:0,z:0,duration:0.31,usesShortestUnitArc:true)
            let tuck=SCNAction.group([.move(to:SCNVector3(0.76,1.225,0.82),duration:0.07),.fadeOut(duration:0.07),.scale(to:0.55,duration:0.07)])
            coin.runAction(.sequence([.wait(duration:Double(i)*0.085),.fadeIn(duration:0.04),.group([fly,turn]),tuck,.removeFromParentNode()]))
        }
    }

    private func makePile(){
        let candidates=GooseGacha.candidates(owned:owned)
        let pool=candidates.isEmpty ? GooseHat.allCases.filter{$0.price>0}:candidates
        var index=0
        for row in 0..<3 {
            let n=5-row
            for depth in 0..<2 {for col in 0..<n {
                let hat=pool[(index*7+depth*3)%pool.count]
                let (ball,_,_,_)=capsule(hat,radius:ballRadius,actualRarity:false)
                let x=(Float(col)-Float(n-1)/2)*0.492+Float(depth)*0.015
                let z:Float=depth==0 ? 0.46:-0.10
                let y=floorY+Float(ballRadius)+Float(row)*0.455+Float((index*13)%5)*0.012
                ball.simdPosition=SIMD3(x,y,z)
                ball.simdEulerAngles=SIMD3(Float((index*27)%65-32)*0.015,Float(index)*0.61,Float((index*47)%98-49)*0.016)
                let shape=SCNPhysicsShape(geometry:SCNSphere(radius:ballRadius),options:nil)
                let body=SCNPhysicsBody(type:.dynamic,shape:shape);body.mass=0.17;body.friction=0.64;body.rollingFriction=0.24;body.restitution=0.23;body.damping=0.52;body.angularDamping=0.44;body.allowsResting=true
                ball.physicsBody=body;scene.rootNode.addChildNode(ball);balls.append(ball);index+=1
            }}
        }
    }

    func setOwned(_ ids:[Int]) {owned=ids}
    func transition(_ next:GooseGachaPhase,prize:GooseHat?,animated:Bool=true) {
        guard phase != next || selectedPrize != prize else{return}
        let previous=phase
        phase=next;selectedPrize=prize
        switch next {
        case .idle:
            settleMachine(animated:false)
            prizeRoot?.removeFromParentNode();prizeRoot=nil
        case .paying:
            settleMachine(animated:false)
            prizeRoot?.removeFromParentNode();prizeRoot=nil
            cabinet.removeAction(forKey:"jostle");knob.removeAllActions()
            if balls.count<16 && !GooseGacha.candidates(owned:owned).isEmpty {
                balls.forEach{$0.removeFromParentNode()};balls.removeAll();makePile()
            }
            if animated {insertCoins()}
        case .spinning:
            prizeRoot?.removeFromParentNode();prizeRoot=nil
            // Remove previously awarded decorative balls before the next spin.
            balls.removeAll { ball in
                guard let name=ball.name,let id=Int(name.dropFirst("capsule-".count)),owned.contains(id),id != selectedPrize?.rawValue else{return false}
                ball.removeFromParentNode();return true
            }
            if !animated {return}
            rockMachine()
            knob.removeAllActions()
            knob.runAction(.rotateBy(x:0,y:0,z:-CGFloat.pi*2,duration:1.7))
            let nodes=balls
            let pulse=SCNAction.run{_ in
                for (i,ball) in nodes.enumerated() {
                    let a=Float.random(in:0..<(2*Float.pi))
                    let center=ball.presentation.simdPosition
                    let upward:Float=center.y<3.7 ? Float.random(in:0.12...0.28):0.05
                    ball.physicsBody?.applyForce(SCNVector3(cos(a)*0.12,upward,sin(a)*0.10),asImpulse:true)
                    ball.physicsBody?.applyTorque(SCNVector4(sin(a),0.35,cos(a),Float(i%3+1)*0.009),asImpulse:true)
                }
            }
            cabinet.runAction(.repeat(.sequence([pulse,.wait(duration:0.30)]),count:21),forKey:"jostle")
        case .dropping:
            settleMachine(animated:animated)
            cabinet.removeAction(forKey:"jostle")
            guard let prize else{return}
            // Remove the exact winning capsule if it is visible in the pile;
            // otherwise use the nearest central ball's physical position.
            let winner=balls.first(where:{$0.name=="capsule-\(prize.rawValue)"})
            let source=winner ?? balls.min(by:{ abs($0.presentation.simdPosition.x)+abs($0.presentation.simdPosition.z-0.4) < abs($1.presentation.simdPosition.x)+abs($1.presentation.simdPosition.z-0.4) })
            let start=source?.presentation.simdPosition ?? SIMD3(0,2.95,0.45)
            if let source {source.removeFromParentNode();balls.removeAll{$0 === source}}
            preparePrize(prize)
            if animated {
                prizeRoot?.simdPosition=start
                let move1=SCNAction.move(to:SCNVector3(0,2.49,0.35),duration:0.20);move1.timingMode = .easeIn
                let move2=SCNAction.move(to:SCNVector3(-0.62,0.65,1.05),duration:0.48);move2.timingMode = .easeInEaseOut
                prizeRoot?.runAction(.sequence([move1,move2]))
            }else{prizeRoot?.simdPosition=SIMD3(-0.62,0.65,1.05)}
        case .lifting:
            if prizeRoot==nil,let prize{preparePrize(prize)}
            if animated {
                let move=SCNAction.move(to:SCNVector3(0.12,3.15,1.89),duration:0.63);move.timingMode = .easeInEaseOut
                let size=SCNAction.scale(to:2.05,duration:0.63);size.timingMode = .easeInEaseOut
                prizeRoot?.runAction(.group([move,size]))
            }else{prizeRoot?.simdPosition=SIMD3(0.12,3.15,1.89);prizeRoot?.simdScale=SIMD3(repeating:2.05)}
        case .opening,.revealed:
            settleMachine(animated:false)
            cabinet.removeAction(forKey:"jostle")
            coinEffects.childNodes.forEach{$0.removeFromParentNode()}
            if prizeRoot==nil,let prize {preparePrize(prize);prizeRoot?.simdPosition=SIMD3(0.12,3.15,1.89);prizeRoot?.simdScale=SIMD3(repeating:2.05)}
            if next == .revealed && (previous != .opening || !animated) {
                prizeRoot?.removeAllActions();prizeRoot?.simdPosition=SIMD3(0.12,3.15,1.89)
                prizeRoot?.simdScale=SIMD3(repeating:2.05)
            }
            if !openedPrize {
                openedPrize=true
                SCNTransaction.begin();SCNTransaction.animationDuration=animated ? 0.60:0
                SCNTransaction.animationTimingFunction=CAMediaTimingFunction(name:.easeInEaseOut)
                prizeTop?.simdPosition=SIMD3(-0.38,0.46,0);prizeTop?.simdEulerAngles.z=0.42
                prizeBottom?.simdPosition=SIMD3(0.39,-0.36,0);prizeBottom?.simdEulerAngles.z = -0.42
                if let hat=prizeHat {hat.simdScale *= 1.45;hat.simdPosition.y=0.06}
                SCNTransaction.commit()
                if let hat=prize,let root=prizeRoot {
                    let fx=SCNNode();root.addChildNode(fx);prizeFX=fx
                    let glint=material(hat.rarity.colorHex,rough:0.24,emission:hat.rarity.colorHex)
                    for i in 0..<12 {
                        let a=Float(i)*2*Float.pi/12
                        let star=node(SCNSphere(radius:0.010+CGFloat(i%3)*0.004),glint,SIMD3(0,0,0.20),parent:fx)
                        let dest=SCNVector3(cos(a)*0.68,sin(a)*0.68,0.18+Float(i%3)*0.09)
                        if animated {
                            let burst=SCNAction.move(to:dest,duration:0.62);burst.timingMode = .easeOut
                            star.runAction(.sequence([burst,.wait(duration:0.15),.fadeOut(duration:0.8),.removeFromParentNode()]))
                        }else{star.position=dest}
                    }
                }
            }
            if !animated {
                SCNTransaction.begin();SCNTransaction.disableActions=true
                prizeTop?.simdPosition=SIMD3(-0.38,0.46,0);prizeTop?.simdEulerAngles.z=0.42
                prizeBottom?.simdPosition=SIMD3(0.39,-0.36,0);prizeBottom?.simdEulerAngles.z = -0.42
                SCNTransaction.commit()
            }
            if next == .revealed && animated {prizeHat?.runAction(.repeatForever(.rotateBy(x:0,y:2*CGFloat.pi,z:0,duration:7)),forKey:"reveal-spin")}
        }
    }
    private func preparePrize(_ hat:GooseHat){
        prizeRoot?.removeFromParentNode();openedPrize=false;prizeFX=nil
        let (root,top,bottom,mesh)=capsule(hat,radius:ballRadius,actualRarity:true)
        root.name="gacha-reward";root.simdEulerAngles=SIMD3(0,0,0.08)
        scene.rootNode.addChildNode(root);prizeRoot=root;prizeTop=top;prizeBottom=bottom;prizeHat=mesh
    }
    var dynamicCapsuleCount:Int {balls.filter{$0.physicsBody?.type == .dynamic}.count}
    var capsulePositions:[SIMD3<Float>] {balls.map{$0.presentation.simdPosition}}
}

@MainActor final class GooseMachineSCNView:SCNView {
    var onSpin:(()->Void)?
    weak var sceneModel:GooseGachaScene?
    override var isOpaque:Bool{false}
    override func mouseDown(with event:NSEvent){
        let p=convert(event.locationInWindow,from:nil)
        for hit in hitTest(p,options:[.searchMode:SCNHitTestSearchMode.all.rawValue,.ignoreHiddenNodes:true]) {
            var n:SCNNode?=hit.node
            while let node=n {if node.name=="gacha-knob"{onSpin?();return};n=node.parent}
        }
        super.mouseDown(with:event)
    }
}
@MainActor struct GooseMachine3DView:NSViewRepresentable {
    let phase:GooseGachaPhase
    let prize:GooseHat?
    let owned:[Int]
    let animate:Bool
    let spin:()->Void
    func makeCoordinator()->GooseGachaScene{GooseGachaScene(owned:owned)}
    func makeNSView(context:Context)->GooseMachineSCNView {
        let view=GooseMachineSCNView(frame:.zero,options:[SCNView.Option.preferredRenderingAPI.rawValue:SCNRenderingAPI.metal.rawValue])
        view.scene=context.coordinator.scene;view.pointOfView=context.coordinator.camera;view.sceneModel=context.coordinator
        view.backgroundColor = .clear;view.wantsLayer=true;view.layer?.isOpaque=false;view.layer?.backgroundColor=NSColor.clear.cgColor
        view.autoenablesDefaultLighting=false;view.antialiasingMode = .multisampling4X;view.preferredFramesPerSecond=60
        view.rendersContinuously=true;view.isPlaying=true;view.onSpin=spin
        context.coordinator.transition(phase,prize:prize,animated:animate)
        return view
    }
    func updateNSView(_ view:GooseMachineSCNView,context:Context) {
        view.onSpin=spin;context.coordinator.setOwned(owned);context.coordinator.transition(phase,prize:prize,animated:animate)
    }
    static func dismantleNSView(_ view:GooseMachineSCNView,coordinator:GooseGachaScene){view.isPlaying=false;view.scene=nil}
}
