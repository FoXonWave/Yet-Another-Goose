import AppKit
import SceneKit
import Metal

@main struct RenderHatPreviews {
    @MainActor static func main() throws {
        _=NSApplication.shared
        let out=URL(fileURLWithPath:CommandLine.arguments.dropFirst().first ?? "/tmp/goose-new-hat-previews")
        try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
        let g=Goose3DView(frame:CGRect(x:0,y:0,width:194,height:156))
        g.setBodyStyle(.adult);g.setPlumage(index:0)
        g.configureSafeCanvas(logicalFrame:CGRect(x:0,y:0,width:194,height:156));g.screenHeading=0
        let renderer=SCNRenderer(device:MTLCreateSystemDefaultDevice(),options:nil)
        func save(_ image:NSImage,_ name:String)throws {
            guard let t=image.tiffRepresentation,let b=NSBitmapImageRep(data:t),let png=b.representation(using:.png,properties:[:]) else{fatalError(name)}
            try png.write(to:out.appendingPathComponent(name+".png"))
        }
        let selected=Set(CommandLine.arguments.dropFirst(2).compactMap(Int.init))
        for h in GooseHat.allCases where selected.isEmpty || selected.contains(h.rawValue) {
            g.setHat(h)
            for _ in 0..<85 {g.syncPose()}
            guard let (image,_,_,_)=g.renderingFixture(outline:0,antialias:2,resolution:150,backing:2),
                  let rep=NSBitmapImageRep(data:image.tiffRepresentation!) else{fatalError(h.title)}
            var minX=rep.pixelsWide,minY=rep.pixelsHigh,maxX=0,maxY=0
            for y in 0..<rep.pixelsHigh{for x in 0..<rep.pixelsWide{
                if (rep.colorAt(x:x,y:y)?.alphaComponent ?? 0)>0.006{minX=min(minX,x);minY=min(minY,y);maxX=max(maxX,x);maxY=max(maxY,y)}
            }}
            // Use the faintest visible shadow in the bounds, then preserve a
            // transparent skirt so neither soft shadow nor tall hat is cut.
            let pad=12
            minX=max(0,minX-pad);minY=max(0,minY-pad)
            maxX=min(rep.pixelsWide-1,maxX+pad);maxY=min(rep.pixelsHigh-1,maxY+pad)
            guard let cut=rep.cgImage?.cropping(to:CGRect(x:minX,y:minY,width:maxX-minX+1,height:maxY-minY+1)) else{fatalError(h.title)}
            let canvas=NSImage(size:CGSize(width:280,height:220),flipped:false){_ in
                let f=min(252/CGFloat(cut.width),194/CGFloat(cut.height));let w=CGFloat(cut.width)*f,h=CGFloat(cut.height)*f
                NSImage(cgImage:cut,size:CGSize(width:cut.width,height:cut.height)).draw(in:CGRect(x:(280-w)/2,y:(220-h)/2,width:w,height:h));return true
            }
            try save(canvas,"Hat-\(h.rawValue)")
            if h != .none {
                let scene=SCNScene();scene.background.contents=NSColor.clear
                guard let node=GooseHat.make(h),node.name?.hasPrefix("Blender hat:")==true else{fatalError(h.title)}
                scene.rootNode.addChildNode(node)
                let (lo,hi)=node.boundingBox
                let center=SCNVector3((lo.x+hi.x)/2,(lo.y+hi.y)/2,(lo.z+hi.z)/2)
                let size=max(hi.x-lo.x,hi.y-lo.y,hi.z-lo.z)
                let camera=SCNNode();camera.camera=SCNCamera();camera.camera!.usesOrthographicProjection=true
                camera.camera!.orthographicScale=Double(max(0.19,size*0.73));camera.camera!.zNear=0.01;camera.camera!.zFar=8
                camera.position=SCNVector3(center.x+1.0,center.y+0.65,center.z+1.4);scene.rootNode.addChildNode(camera);camera.look(at:center)
                let ambient=SCNNode();ambient.light=SCNLight();ambient.light!.type = .ambient;ambient.light!.intensity=850;ambient.light!.color=NSColor.white;scene.rootNode.addChildNode(ambient)
                let key=SCNNode();key.light=SCNLight();key.light!.type = .directional;key.light!.intensity=450;key.light!.color=NSColor(srgbRed:1,green:0.96,blue:0.87,alpha:1)
                key.position=SCNVector3(1,2,2);scene.rootNode.addChildNode(key);key.look(at:SCNVector3(0,0,0))
                renderer.scene=scene;renderer.pointOfView=camera
                try save(renderer.snapshot(atTime:0,with:CGSize(width:256,height:256),antialiasingMode:.multisampling4X),"GachaHat-\(h.rawValue)")
            }
            print("RENDER_HAT",h.rawValue,h.title);fflush(stdout)
        }
    }
}
