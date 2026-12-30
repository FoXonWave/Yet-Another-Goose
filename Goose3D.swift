import AppKit
import SceneKit
import Metal
import CoreImage
import QuartzCore
import simd

final class RenderFrameMeter:NSObject,SCNSceneRendererDelegate {
    private let lock=NSLock()
    private var times:[Double]=[]
    func renderer(_ renderer:any SCNSceneRenderer,didRenderScene scene:SCNScene,atTime time:TimeInterval){
        lock.lock();times.append(ProcessInfo.processInfo.systemUptime);lock.unlock()
    }
    func reset(){lock.lock();times=[];lock.unlock()}
    func values()->[Double]{lock.lock();defer{lock.unlock()};return times}
}

/// The dialog owns phase, the pet owns the bounded physical choreography.
enum GooseChatPose: Equatable {
    case none, waitingForInput, generating, speaking
}

/// Unitless sampled animation values; no scene or user input required.
struct GooseChatDance {
    let sway: Float
    let bob: Float
    let leftStep: Float
    let rightStep: Float
    let nod: Float
    let jaw: Float
    static let zero=Self(sway:0,bob:0,leftStep:0,rightStep:0,nod:0,jaw:0)
    static func sample(phase: Float) -> Self {
        // Alternate little steps with an occasional pause between flourishes.
        let envelope = 0.45 + 0.55 * pow(max(0, sin(phase * 0.24)), 2)
        let beat = sin(phase * 1.65)
        return Self(sway:envelope*beat,
                    bob:envelope*pow(sin(phase * 1.65),2),
                    leftStep:envelope*pow(max(0,beat),2),
                    rightStep:envelope*pow(max(0,-beat),2),
                    nod:0.6*sin(phase*2.3)+0.4*sin(phase*3.7),
                    jaw:pow(max(0,sin(phase*4.4)),2))
    }
    static func fixtureChecks()->Bool {
        let a=(0..<240).map {sample(phase:Float($0)*0.08)}
        return a.allSatisfy {v in
            abs(v.sway)<=1.001 && v.bob>=0 && v.bob<=1.001 &&
            v.leftStep>=0 && v.rightStep>=0 && v.leftStep*v.rightStep==0 &&
            abs(v.nod)<=1.001 && v.jaw>=0 && v.jaw<=1.001
        } && a.contains {$0.leftStep>0.5} && a.contains {$0.rightStep>0.5}
    }
}

/// Six rare idle routines sampled on a bounded timeline. Every motion is
/// zero at its endpoints (spin completes a full turn) so regular locomotion
/// can take over without resetting the skeleton.
struct GooseIdleMotion {
    var turn:Float=0
    var height:Float=0
    var bodyHeight:Float=0
    var roll:Float=0
    var backRoll:Float=0
    var backTuck:Float=0
    var lean:Float=0
    var neck:Float=0
    var neckReach:Float=0
    var nod:Float=0
    var headYaw:Float=0
    var leftLift:Float=0
    var rightLift:Float=0
    var leftKick:Float=0
    var rightKick:Float=0
    static let zero=Self()
    static func sample(routine:Int,progress:CGFloat)->Self {
        let t=Float(max(0,min(1,progress)))
        let envelope=pow(sin(Float.pi*t),2)
        let step=sin(t*Float.pi*8)
        switch routine {
        case 0: // backspin: roll onto the back, push with one foot, two full turns, recover
            func smooth(_ x:Float)->Float {let v=max(0,min(1,x));return v*v*(3-2*v)}
            let entry=smooth(t/0.19), recover=smooth((t-0.80)/0.20)
            let tuck=entry*(1-recover)
            let pushT=max(0,min(1,(t-0.17)/0.16))
            let push=pow(sin(Float.pi*pushT),2)
            let spinT=max(0,min(1,(t-0.26)/0.54))
            // Wind-up and deceleration are eased; precisely two rotations.
            let spin=smooth(spinT)
            let coast=tuck*(1-push)*sin(spinT*Float.pi*4)
            return Self(turn:4*Float.pi*spin,bodyHeight:-0.15*tuck,
                        roll:0,backRoll:Float.pi*tuck,backTuck:tuck,
                        leftLift:-0.14*push+0.020*tuck,rightLift:0.035*tuck,
                        leftKick:0.38*push+0.12*coast,rightKick:-0.16*push-0.085*coast)
        case 1: // stretch tall, shake neck side to side, loosen up
            return Self(bodyHeight:0.045*envelope,roll:0.06*envelope*step,
                        neck:-0.09*envelope,neckReach:0.13*envelope,
                        nod:0.06*envelope*step,headYaw:0.44*envelope*sin(t*Float.pi*12))
        case 2: // tiny waltz with alternating toe taps and head flourishes
            return Self(turn:0.32*envelope*sin(t*Float.pi*4),bodyHeight:0.035*envelope*abs(step),
                        roll:0.12*envelope*step,neck:0.075*envelope*step,
                        nod:0.11*envelope*sin(t*Float.pi*4),
                        leftLift:0.13*envelope*max(0,step),rightLift:0.13*envelope*max(0,-step),
                        leftKick:0.12*envelope*max(0,step),rightKick:0.12*envelope*max(0,-step))
        case 3: // three two-foot hops, knees bend before each takeoff
            let jump=pow(max(0,sin(t*Float.pi*6)),2)*envelope
            return Self(height:0.24*jump,bodyHeight:-0.10*envelope*pow(max(0,-sin(t*Float.pi*6)),2),
                        lean:0.09*envelope*step,neck:-0.07*envelope*step,nod:0.16*envelope*step,
                        leftLift:0.035*jump,rightLift:0.035*jump)
        case 4: // bend toward each shoulder to preen, then stand upright
            return Self(bodyHeight:-0.065*envelope,roll:0.06*envelope*step,
                        neck:0.65*envelope,neckReach:-0.13*envelope,nod:-0.30*envelope,
                        headYaw:1.20*envelope*sin(t*Float.pi*2))
        case 5: // set down a boombox, dance to sixteen beats, collect it
            let groove=max(0,min(1,(t-0.17)/0.66))
            let beat=sin(groove*Float.pi*16)
            let ease=pow(max(0,sin(groove*Float.pi)),0.65)
            let place=t<0.17 ? sin(t/0.17*Float.pi) : (t>0.83 ? sin((t-0.83)/0.17*Float.pi):0)
            return Self(turn:0.30*ease*sin(groove*Float.pi*4),height:0.035*ease*abs(beat),
                        bodyHeight:-0.08*place+0.025*ease*abs(beat),
                        roll:0.13*ease*beat,lean:0.07*ease*sin(groove*Float.pi*16+0.7),
                        neck:0.38*place+0.065*ease*beat,neckReach:0.10*place,
                        nod:0.20*place+0.12*ease*sin(groove*Float.pi*32),
                        headYaw:0.21*ease*sin(groove*Float.pi*8),
                        leftLift:0.12*ease*max(0,beat),rightLift:0.12*ease*max(0,-beat),
                        leftKick:0.09*ease*max(0,beat),rightKick:0.09*ease*max(0,-beat))
        default:return .zero
        }
    }
    static func fixtureChecks()->Bool {
        let profiles=(0..<6).map{kind in (0...100).map{sample(routine:kind,progress:CGFloat($0)/100)}}
        return profiles.allSatisfy{frames in
            guard let first=frames.first,let last=frames.last else{return false}
            return abs(first.height)+abs(first.roll)+abs(first.neck)+abs(last.height)+abs(last.roll)+abs(last.neck)<0.0001 &&
                frames.allSatisfy{$0.height.isFinite && $0.height>=0 && $0.height<=0.25 && abs($0.roll)<=0.45 && abs($0.bodyHeight)<=0.31}
        } && abs(profiles[0].last!.turn-4*Float.pi)<0.001 && profiles[0].contains{abs($0.backRoll-Float.pi)<0.001 && $0.leftKick>0.25} && profiles[0].dropFirst(30).dropLast(20).allSatisfy{abs($0.backRoll-Float.pi)<0.001} && profiles[1].contains{$0.neckReach>0.1} &&
            profiles[2].contains{$0.leftLift>0.08} && profiles[2].contains{$0.rightLift>0.08} &&
            profiles[3].contains{$0.height>0.13} && profiles[4].contains{$0.neck>0.5} &&
            profiles[5].contains{$0.leftLift>0.09} && profiles[5].contains{$0.rightLift>0.09} &&
            profiles[5].contains{$0.neck>0.30}
    }
}

/// An original eight-second mellow toy-synth loop for the boombox.
/// Rendered to a small PCM WAV in memory, with no network or samples.
enum GooseIdleMusic {
    static let duration=8.0
    static let track:Data={
        let rate=22050,count=Int(Double(rate)*duration)
        var samples=[Float](repeating:0,count:count)
        let tau=2*Double.pi
        func add(note:Int,start:Double,length:Double,gain:Double,tone:Bool) {
            let first=Int(start*Double(rate)),n=Int(length*Double(rate))
            let hz=440*pow(2,Double(note-69)/12)
            guard n>0 else{return}
            for i in 0..<n where first+i<count {
                let t=Double(i)/Double(rate)
                let env=min(1,t/0.012)*min(1,(length-t)/0.055)*exp(-t*(tone ? 2.9:2.0))
                let wave=sin(tau*hz*t)+0.24*sin(tau*hz*2*t)+0.09*sin(tau*hz*3*t)
                samples[first+i]+=Float(wave*env*gain)
            }
        }
        // Original syncopated phrase across four bars (sixteen beats).
        let phrase:[(Double,Int,Double)]=[(0,74,0.75),(0.75,77,0.5),(1.25,76,0.5),(2,69,0.75),(3,72,0.5),
            (4,71,0.75),(5,74,0.5),(5.75,67,0.75),(7,69,0.5),
            (8,76,0.5),(8.5,74,0.5),(9.25,72,0.75),(10.5,77,0.75),(11.5,76,0.5),
            (12,74,0.75),(13,71,0.75),(14.25,69,0.5),(15,72,0.7)]
        for (beat,note,len) in phrase {add(note:note,start:beat*0.5,length:len*0.5,gain:0.085,tone:true)}
        for (bar,notes) in [[50,57,53,57],[48,55,52,55],[53,60,57,60],[55,62,59,62]].enumerated() {
            for (beat,note) in notes.enumerated() {add(note:note,start:Double(bar*4+beat)*0.5,length:0.38,gain:0.065,tone:false)}
        }
        // Quiet electronic kick and shaker, generated from mathematical noise.
        var random:UInt32=0x1574a29
        for beat in 0..<16 {
            let start=beat*rate/2
            for i in 0..<Int(0.14*Double(rate)) {
                let t=Double(i)/Double(rate)
                let kick=sin(tau*(55*t+40*(1-exp(-t*28))/28))*exp(-t*30)
                if start+i<count {samples[start+i]+=Float(kick*(beat%2==0 ? 0.09:0.04))}
            }
            let off=start+rate/4
            for i in 0..<Int(0.065*Double(rate)) {
                random=1664525 &* random &+ 1013904223
                let t=Double(i)/Double(rate),noise=Double(random)/Double(UInt32.max)*2-1
                if off+i<count {samples[off+i]+=Float(noise*exp(-t*80)*0.022)}
            }
        }
        var data=Data()
        func append<T:FixedWidthInteger>(_ value:T){var v=value.littleEndian;withUnsafeBytes(of:&v){data.append(contentsOf:$0)}}
        data.append(contentsOf:"RIFF".utf8);append(UInt32(36+count*2));data.append(contentsOf:"WAVEfmt ".utf8)
        append(UInt32(16));append(UInt16(1));append(UInt16(1));append(UInt32(rate));append(UInt32(rate*2));append(UInt16(2));append(UInt16(16))
        data.append(contentsOf:"data".utf8);append(UInt32(count*2))
        for i in samples.indices {
            let fade=min(1,min(Double(i)/Double(rate)*9,Double(count-1-i)/Double(rate)*4))
            append(Int16(max(-1,min(1,Double(samples[i])*fade))*32767))
        }
        return data
    }()
}

/// A silhouette derived from opaque model pixels, not the faint contact shadow.
private enum GooseSticker {
    static let mask = CIColorKernel(source: """
        kernel vec4 stickerMask(__sample p) {
            // Only the model layer reaches this kernel; soft antialiased
            // silhouette edges can therefore be preserved.
            float a = smoothstep(0.20, 0.80, p.a);
            return vec4(a,a,a,a);
        }
        """)
    // Round the expanded silhouette itself, then restore an antialiased
    // white edge. The rounding grows with stroke width, not screen density;
    // this also removes narrow spikes between the bill, legs and feathers.
    static let roundEdge = CIColorKernel(source: """
        kernel vec4 roundedSticker(__sample p, float red, float green, float blue) {
            float a = smoothstep(0.32, 0.68, p.a);
            return vec4(red*a,green*a,blue*a,a);
        }
        """)
    // Recover only what was under the model using Porter-Duff over.
    // Fully opaque model pixels don't need a reconstructed shadow.
    static let shadowOnly = CIColorKernel(source: """
        kernel vec4 isolateShadow(__sample scene, __sample body) {
            float transmission = 1.0 - body.a;
            if (transmission < 0.012) return vec4(0.0);
            float alpha = clamp((scene.a - body.a) / transmission, 0.0, 1.0);
            return vec4(0.0, 0.0, 0.0, alpha);
        }
        """)
    static func composite(_ image:CIImage, model:CIImage?=nil, radius:CGFloat,color:UInt32=0xffffff)->CIImage {
        let body=model ?? image
        guard radius > 0, let mask=mask?.apply(extent:image.extent, arguments:[body]) else {return image}
        let expanded=mask.applyingFilter("CIMorphologyMaximum",parameters:[kCIInputRadiusKey:radius])
        let rounding=max(0.9,min(8,radius*0.34))
        let soft=expanded.applyingFilter("CIGaussianBlur",parameters:[kCIInputRadiusKey:rounding]).cropped(to:image.extent)
        // Core Image processes premultiplied linear RGB. Convert the user's
        // sRGB picker value and tint the smooth stroke without changing alpha.
        func linear(_ byte:UInt32)->Double {
            let s=Double(byte)/255
            return s<=0.04045 ? s/12.92:pow((s+0.055)/1.055,2.4)
        }
        guard let stroke=roundEdge?.apply(extent:image.extent,arguments:[soft,linear((color>>16)&255),linear((color>>8)&255),linear(color&255)]) else{return image}
        if let model,let shadow=shadowOnly?.apply(extent:image.extent,arguments:[image,model]) {
            return body.composited(over:stroke.composited(over:shadow)).cropped(to:image.extent)
        }
        return body.composited(over:stroke).cropped(to:image.extent)
    }
}

/// Render at the selected pixel density, then composite and resample on the GPU. The window, hit testing and animation keep their
/// original point dimensions. No CPU readback, screenshot or per-frame allocation.
@MainActor private final class GooseMetalSurface:NSView {
    let gpu:MTLDevice
    let queue:MTLCommandQueue
    let renderer:SCNRenderer
    let ci:CIContext
    let metal:CAMetalLayer
    private var color:MTLTexture?, modelColor:MTLTexture?, depth:MTLTexture?, multisample:MTLTexture?
    private weak var shadowCatcher:SCNNode?
    private var samples=1
    private let flight=DispatchSemaphore(value:1)
    override var isOpaque:Bool {false}
    init?(scene:SCNScene,camera:SCNNode,shadow:SCNNode,frame:NSRect) {
        guard let gpu=MTLCreateSystemDefaultDevice(),let queue=gpu.makeCommandQueue() else{return nil}
        self.gpu=gpu;self.queue=queue;self.shadowCatcher=shadow;renderer=SCNRenderer(device:gpu,options:nil)
        ci=CIContext(mtlDevice:gpu,options:[.cacheIntermediates:false,.workingColorSpace:CGColorSpace(name:CGColorSpace.extendedLinearSRGB)!])
        metal=CAMetalLayer();metal.device=gpu;metal.pixelFormat = .bgra8Unorm
        metal.framebufferOnly=false;metal.isOpaque=false;metal.allowsNextDrawableTimeout=true
        super.init(frame:frame)
        wantsLayer=true;layer=metal
        renderer.scene=scene;renderer.pointOfView=camera
    }
    required init?(coder:NSCoder){fatalError()}
    func drawFrame(outline:Int,antialias:Int,resolution:Int,outlineColor:UInt32) {
        guard window != nil,!isHidden,bounds.width>0,bounds.height>0,flight.wait(timeout:.now()) == .success else{return}
        // Ask AppKit for this view's current backing coordinates. A window
        // can transition between 1× and HiDPI monitors without a resize.
        let backingRect=convertToBacking(bounds)
        let backing=backingRect.height/bounds.height
        guard backing.isFinite,backing>0 else{flight.signal();return}
        let outW=max(1,Int(backingRect.width.rounded())),outH=max(1,Int(backingRect.height.rounded()))
        let desired=CGSize(width:outW,height:outH)
        if metal.contentsScale != backing {metal.contentsScale=backing}
        if metal.drawableSize != desired {metal.drawableSize=desired}
        guard let drawable=metal.nextDrawable(),let command=queue.makeCommandBuffer(),
              let result=renderSource(outline:outline,antialias:antialias,resolution:resolution,outlineColor:outlineColor,backing:backing,outW:outW,outH:outH,command:command) else{flight.signal();return}
        // The on-screen AppKit CAMetalLayer presents rows in the opposite
        // vertical direction from the offscreen texture/CGImage fixture.
        // Convert only at presentation; never invert the world or anchors.
        let presented=result.transformed(by:CGAffineTransform(a:1,b:0,c:0,d:-1,tx:0,ty:CGFloat(outH)))
        ci.render(presented,to:drawable.texture,commandBuffer:command,bounds:CGRect(x:0,y:0,width:outW,height:outH),colorSpace:CGColorSpace(name:CGColorSpace.sRGB)!)
        let signal=flight
        command.addCompletedHandler{_ in signal.signal()}
        command.present(drawable);command.commit()
    }
    private func renderSource(outline:Int,antialias:Int,resolution:Int,outlineColor:UInt32,backing:CGFloat,outW:Int,outH:Int,command:MTLCommandBuffer)->CIImage? {
        let factor=CGFloat(resolution)/100
        let w=max(1,Int((CGFloat(outW)*factor).rounded())),h=max(1,Int((CGFloat(outH)*factor).rounded()))
        let requested=[1,2,4][max(0,min(2,antialias))]
        let count=gpu.supportsTextureSampleCount(requested) ? requested : 1
        if color?.width != w || color?.height != h || samples != count {
            samples=count
            func texture(_ format:MTLPixelFormat,_ sampleCount:Int,_ usage:MTLTextureUsage)->MTLTexture? {
                let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:format,width:w,height:h,mipmapped:false)
                d.storageMode = .private;d.usage=usage;d.sampleCount=sampleCount
                if sampleCount>1{d.textureType = .type2DMultisample}
                return gpu.makeTexture(descriptor:d)
            }
            color=texture(.bgra8Unorm,1,[.renderTarget,.shaderRead])
            modelColor=nil
            depth=texture(.depth32Float,count,.renderTarget)
            multisample=count>1 ? texture(.bgra8Unorm,count,.renderTarget):nil
        }
        guard let color,let depth else{return nil}
        let time=ProcessInfo.processInfo.systemUptime
        func render(to texture:MTLTexture) {
            let pass=MTLRenderPassDescriptor()
            let c=pass.colorAttachments[0]!
            c.texture=multisample ?? texture;c.resolveTexture=multisample == nil ? nil:texture
            c.loadAction = .clear;c.clearColor=MTLClearColorMake(0,0,0,0)
            c.storeAction=multisample == nil ? .store:.multisampleResolve
            pass.depthAttachment.texture=depth;pass.depthAttachment.loadAction = .clear
            pass.depthAttachment.storeAction = .dontCare;pass.depthAttachment.clearDepth=1
            renderer.render(atTime:time,viewport:CGRect(x:0,y:0,width:w,height:h),commandBuffer:command,passDescriptor:pass)
        }
        render(to:color)
        let space=CGColorSpace(name:CGColorSpace.linearSRGB)!
        guard let input=CIImage(mtlTexture:color,options:[.colorSpace:space]) else{return nil}
        let target=CGRect(x:0,y:0,width:outW,height:outH)
        func scale(_ image:CIImage)->CIImage {
            if w==outW && h==outH {return image}
            let sx=CGFloat(outW)/CGFloat(w),sy=CGFloat(outH)/CGFloat(h)
            let filter=resolution>100 ? "CILanczosScaleTransform":"CIBicubicScaleTransform"
            return image.applyingFilter(filter,parameters:["inputScale":sy,"inputAspectRatio":sx/sy]).cropped(to:target)
        }
        // For a sticker, capture the exact model silhouette without the
        // contact shadow. Neither shadow strength nor quality can grow the
        // stroke. The second pass happens only with a visible outline.
        var model:CIImage?
        if outline>0,let shadow=shadowCatcher,!shadow.isHidden {
            if modelColor == nil {
                let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:w,height:h,mipmapped:false)
                d.storageMode = .private;d.usage=[.renderTarget,.shaderRead]
                modelColor=gpu.makeTexture(descriptor:d)
            }
            if let modelColor {
                SCNTransaction.begin();SCNTransaction.animationDuration=0
                shadow.isHidden=true;SCNTransaction.commit()
                render(to:modelColor)
                SCNTransaction.begin();SCNTransaction.animationDuration=0
                shadow.isHidden=false;SCNTransaction.commit()
                if let clean=CIImage(mtlTexture:modelColor,options:[.colorSpace:space]) {model=scale(clean)}
            }
        }
        // Composite at actual display pixel density after resampling.
        return GooseSticker.composite(scale(input),model:model,radius:CGFloat(outline)*backing,color:outlineColor).cropped(to:target)
    }
    /// The same Metal pass used by the overlay, with a private output texture
    /// instead of a drawable, so QA never opens a window or captures a screen.
    func fixture(outline:Int,antialias:Int,resolution:Int,backing:CGFloat,outlineColor:UInt32)->(NSImage,Int,Int,Int)? {
        let w=Int(bounds.width*backing),h=Int(bounds.height*backing)
        guard let command=queue.makeCommandBuffer(),
              let result=renderSource(outline:outline,antialias:antialias,resolution:resolution,outlineColor:outlineColor,backing:backing,outW:w,outH:h,command:command) else{return nil}
        let desc=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:w,height:h,mipmapped:false)
        desc.storageMode = .shared;desc.usage=[.shaderRead,.shaderWrite,.renderTarget]
        guard let output=gpu.makeTexture(descriptor:desc) else{return nil}
        let space=CGColorSpace(name:CGColorSpace.sRGB)!
        ci.render(result,to:output,commandBuffer:command,bounds:CGRect(x:0,y:0,width:w,height:h),colorSpace:space)
        command.commit();command.waitUntilCompleted()
        guard command.status == .completed,let color else{return nil}
        var data=Data(count:w*h*4)
        data.withUnsafeMutableBytes{p in
            output.getBytes(p.baseAddress!,bytesPerRow:w*4,from:MTLRegionMake2D(0,0,w,h),mipmapLevel:0)
        }
        guard let provider=CGDataProvider(data:data as CFData),
              let cg=CGImage(width:w,height:h,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:w*4,space:space,bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.premultipliedFirst.rawValue).union(.byteOrder32Little),provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent) else{return nil}
        return (NSImage(cgImage:cg,size:bounds.size),color.width,color.height,samples)
    }

}

/// Named size presets carry real morphology, not just panel magnification.
/// Raw values are stable persisted IDs. The rubber duck is a distinct model.
enum GooseBodyStyle:Int,CaseIterable {
    // Never reorder persisted IDs. Display order is independent.
    case tiny=0, young=1, adult=2, big=3, giant=4, rubber=5, teen=6, large=7, custom=8
    static let livingPresets:[Self]=[.tiny,.young,.teen,.adult,.big,.large,.giant,.custom]
    var title:String {
        switch self {
        case .tiny:return "Кроха"
        case .young:return "Птенчик"
        case .teen:return "Юный кряк"
        case .adult:return "Взрослый кряк"
        case .big:return "Важный гусак"
        case .large:return "Кряк-богатырь"
        case .giant:return "Крякендель"
        case .rubber:return "Уточка для ванны"
        case .custom:return "Свой"
        }
    }
    var factor:CGFloat { [0.55,0.75,1,1.30,1.60,0.86,0.88,1.45,1][rawValue] }
    var tempo:CGFloat { [1.14,1.07,1,0.94,0.86,1,1.035,0.90,1][rawValue] }
    var torso:SIMD3<Float> {
        switch self {
        case .tiny:return SIMD3(0.86,0.90,1.00)
        case .young:return SIMD3(0.94,0.96,1.03)
        case .teen:return SIMD3(0.97,0.98,1.01)
        case .adult,.rubber,.custom:return SIMD3(1,1,1)
        case .big:return SIMD3(1.08,1.07,1.15)
        case .large:return SIMD3(1.18,1.12,1.31)
        case .giant:return SIMD3(1.30,1.17,1.48)
        }
    }
    var neck:Float { [0.57,0.72,1.11,1.14,1.03,1,0.91,1.13,1][rawValue] }
    var head:Float { [1.28,1.13,1,0.99,0.94,1,1.055,0.96,1][rawValue] }
    var drop:Float { [-0.045,-0.024,0,0.010,-0.020,0,-0.012,-0.012,0][rawValue] }
    var isRubber:Bool {self == .rubber}
    static func migrated(_ saved:Int?,legacy:Double)->Self {
        if let saved,let style=Self(rawValue:saved){return style}
        guard legacy.isFinite,legacy>0 else{return .adult}
        // Historical percent-based values must map as they did before.
        return [.tiny,.young,.adult,.big,.giant].min{ abs(Double($0.factor)-legacy)<abs(Double($1.factor)-legacy) } ?? .adult
    }
}

/// Each dimension stores an independent ten-step integer (0...9).
/// Values are clamped when evaluated, so old/malformed persisted data remains safe.
struct GooseCustomBody:Codable, Equatable {
    var size:Int=4
    var age:Int=4
    var plumpness:Int=4
    var neck:Int=4
    static let standard=Self()
    private func fraction(_ value:Int)->Float {Float(min(9,max(0,value)))/9}
    var clamped:Self {Self(size:min(9,max(0,size)),age:min(9,max(0,age)),plumpness:min(9,max(0,plumpness)),neck:min(9,max(0,neck)))}
    var factor:CGFloat {CGFloat(0.40+fraction(size)*1.35)}
    var tempo:CGFloat {CGFloat(1.22-fraction(size)*0.36)}
    var torso:SIMD3<Float> {
        let weight=fraction(plumpness),maturity=fraction(age)
        return SIMD3(0.76+weight*0.52+maturity*0.07,0.86+weight*0.25,0.73+weight*0.75)
    }
    var neckScale:Float {0.45+fraction(neck)*0.88+fraction(age)*0.22}
    var head:Float {1.30-fraction(age)*0.36}
    var drop:Float {0.025-fraction(plumpness)*0.055}
    var isSage:Bool {age>=9}
}

/// The skin uses five independently posed neck bones and a rigid head.
/// All coordinates are in the unscaled body-motion space. Morphological
/// body scale is applied to the body skin bone, never inherited by the
/// rotated neck/head. This prevents nonuniform scale × rotation shear.
private enum GooseNeckGeometry {
    static let shoulder = SIMD3<Float>(0.51,1.04,0)
    static let headBind = SIMD3<Float>(0.81,1.84,0)
    static let spine:[SIMD3<Float>] = [
        SIMD3(0.52,1.03,0),SIMD3(0.53,1.25,0),SIMD3(0.50,1.47,0),
        SIMD3(0.53,1.66,0),SIMD3(0.65,1.80,0)
    ]
    static let restParameters:[Float]=[0,0.23,0.44,0.65,0.83]
    struct Pose {
        let neck:[SIMD3<Float>]
        let head:SIMD3<Float>
        let rotations:[simd_quatf]
    }
    static func pose(torso:SIMD3<Float>,headScale:Float,morphology:Float,length:Float,
                     rotation:simd_quatf,headOffset:SIMD3<Float>,rest:Float)->Pose {
        let root=shoulder*torso
        let actualLength=max(0.28,length)*torso.y
        func awake(_ local:SIMD3<Float>)->SIMD3<Float> {
            root+rotation.act(SIMD3(local.x,local.y*actualLength,local.z))
        }
        let awakeHead=awake(headOffset)
        // Fold towards the shoulders/back, scaling the reach to the real
        // neck and head morphology instead of shortening a rotated neck
        // by a fixed amount. A gosling doesn't need to reach the far wing.
        let reach=max(0,min(1,(morphology-0.45)/1.10))
        let foldLength=max(0.45,morphology)
        let restingHead=SIMD3<Float>(root.x-(0.27+0.48*reach)*torso.x,
                                     max(root.y+0.14*headScale,torso.y*1.17+0.12*headScale),
                                     (0.10+0.15*reach)*torso.z)
        let c1=root+SIMD3(0.035,0.30*foldLength*torso.y,0.10*reach)
        let c2=restingHead+SIMD3(0.09*torso.x,0.16*foldLength,0.02)
        func folded(_ t:Float)->SIMD3<Float> {
            let u=1-t
            return root*(u*u*u)+c1*(3*u*u*t)+c2*(3*u*t*t)+restingHead*(t*t*t)
        }
        let blend=max(0,min(1,rest))
        let upright=spine.map{awake($0-shoulder)}+[awakeHead]
        let foldedCenters=restParameters.map{folded($0)}+[restingHead]
        // Interpolate segment arcs, not their endpoints. At mid-transition
        // opposite-facing upright/folded segments otherwise cancel and
        // become nearly zero-length, creating a sharp kink in the skin.
        var centers=[simd_mix(upright[0],foldedCenters[0],SIMD3<Float>(repeating:blend))]
        let identity=simd_quatf(angle:0,axis:SIMD3<Float>(0,1,0))
        for i in 1..<upright.count {
            let a=upright[i]-upright[i-1],b=foldedCenters[i]-foldedCenters[i-1]
            let la=max(0.001,simd_length(a)),lb=max(0.001,simd_length(b))
            let dirA=simd_length_squared(a)>0.000001 ? a/la:SIMD3<Float>(0,1,0)
            let dirB=simd_length_squared(b)>0.000001 ? b/lb:dirA
            let turn=simd_quatf(from:dirA,to:dirB)
            let direction=simd_slerp(identity,turn,blend).act(dirA)
            centers.append(centers[i-1]+direction*(la+(lb-la)*blend))
        }
        let posed=Array(centers.dropLast()),posedHead=centers.last!
        let bodyPrev=SIMD3<Float>(0.38,0.83,0)*torso
        let bindPrev=SIMD3<Float>(0.38,0.83,0)
        var rotations=[simd_quatf]()
        for i in spine.indices {
            let a=i==0 ? bodyPrev:posed[i-1]
            let b=i==spine.count-1 ? posedHead:posed[i+1]
            let bindA=i==0 ? bindPrev:spine[i-1]
            let bindB=i==spine.count-1 ? headBind:spine[i+1]
            let bindT=simd_normalize(bindB-bindA)
            let delta=b-a
            let tangent=simd_length_squared(delta)>0.000001 ? simd_normalize(delta):rotation.act(bindT)
            // Keep the authored roll of the neck but match the tangent of
            // its revised centreline. No nonuniform scale on a rotated bone.
            let base=rotation.act(bindT)
            rotations.append(simd_quatf(from:base,to:tangent)*rotation)
        }
        return Pose(neck:posed,head:posedHead,rotations:rotations)
    }
}

/// Rubber duck proportions remain rigid; this is only its independent scale.
enum GooseRubberSize {
    static let standard = 4
    static let names = ["Крошечная","Миниатюрная","Малышка","Небольшая","Обычная","Крупная","Большая","Огромная","Исполинская","Гигантская"]
    static func clamp(_ level:Int)->Int {min(9,max(0,level))}
    static func factor(_ level:Int)->CGFloat {0.40+CGFloat(clamp(level))*0.15}
    static func tempo(_ level:Int)->CGFloat {1.22-CGFloat(clamp(level))*0.04}
}

/// Original native 3D goose. The scene is deliberately small: a hand-shaped
/// silhouette, a soft shadow, and independently articulated legs and neck.
/// No image textures, third-party models, or desktop access are needed.
enum RubberPattern:Int,CaseIterable {
    case none,dots,stripes,hearts,waves,camo,siamese,gradient,stars,speckles
    var title:String {["Без узора","Горошек","Полоски","Сердечки","Волны","Камуфляж","Сиамский","Градиент","Звёздочки","Крапинки"][rawValue]}
    var colorCount:Int {[0,1,1,1,2,3,1,2,1,2][rawValue]}
}
struct RubberAppearance {
    static let defaultCustom:UInt32=0xffd328
    static let defaultPattern:[UInt32]=[0xffffff,0x55b7dc,0x426342]
    static func clampedHex(_ value:UInt32)->UInt32 {value & 0xffffff}
    static func presetPattern(base:UInt32,pattern:RubberPattern)->[UInt32] {
        func mix(_ target:UInt32,_ t:Double)->UInt32 {
            var result:UInt32=0
            for shift in [16,8,0] {
                let a=Double((base>>shift)&255),b=Double((target>>shift)&255)
                result |= UInt32((a+(b-a)*t).rounded())<<shift
            }
            return result
        }
        let brightness=Double((base>>16)&255)*0.299+Double((base>>8)&255)*0.587+Double(base&255)*0.114
        let contrast=brightness>165 ? mix(0x17243a,0.62):mix(0xffffff,0.78)
        if pattern == .hearts {return [brightness>145 ? mix(0xb91b4c,0.85):mix(0xffc1dd,0.89)]}
        return Array([contrast,mix(0xffffff,0.52),mix(0x17243a,0.36)].prefix(pattern.colorCount))
    }
}
@MainActor
final class Goose3DView: NSView {
    var facing: CGFloat = 1
    var phase: CGFloat = 0
    var walking = false
    var blinking = false
    var carrying = false
    /// 0: standing on the surface; 1: fully tucked below the ground.
    var burrow: CGFloat = 0
    /// Full dive/emergence transition timeline, 0...1.
    var burrowPhase: CGFloat = 0
    var idleRoutine:Int?
    var idleRoutineProgress:CGFloat=0
    private var idleYawOffset:CGFloat=0
    private var idleBackRoll:CGFloat=0
    private var idleBackTuck:CGFloat=0
    private var plumageMaterial:SCNMaterial?
    private var billMaterial:SCNMaterial?
    private var lowerBillMaterial:SCNMaterial?
    private var feetMaterial:SCNMaterial?
    private var eyeMaterial:SCNMaterial?
    private var nostrilMaterial:SCNMaterial?
    private static var patternedPlumage:[Int:CGImage]=[:]
    static let plumageColors:[UInt32] = [0xffffff,0xd4d7da,0xffd33a,0x938981,0x9d8a70,0x252629,0x8c5d41]
    static let plumageNames=["Белый","Светло-серый","Жёлтый","Селезень","Канадский гусь","Чёрный","Мандаринка"]
    // The texture follows the neutral loft's local spine and is skinned
    // with that single mesh. Its bands remain fixed to the bird while
    // the head, neck and body bend, never projected in world coordinates.
    private static func smoothMask(_ edge:Float,_ width:Float,_ t:Float)->Float {
        let v=max(0,min(1,(t-edge+width)/(2*width)));return v*v*(3-2*v)
    }
    private static func rgb(_ hex:UInt32)->SIMD3<Float> {
        SIMD3(Float((hex>>16)&255),Float((hex>>8)&255),Float(hex&255))/255
    }
    static func plumageRGB(index:Int,spine:Float,side:Float)->SIMD3<Float> {
        func blend(_ a:SIMD3<Float>,_ b:SIMD3<Float>,_ amount:Float)->SIMD3<Float>{a*(1-amount)+b*amount}
        if index==3 {
            let body=rgb(0x9b958d),breast=rgb(0x80604a),green=rgb(0x195744),white=rgb(0xf8f5ea)
            let chest=smoothMask(5.2,0.7,spine)
            let head=smoothMask(9.08,0.13,spine)
            let band=smoothMask(8.65,0.10,spine)*(1-smoothMask(9.06,0.10,spine))
            return blend(blend(blend(body,breast,chest),green,head),white,band)
        }
        if index==4 {
            let tan=rgb(0x98866f),cream=rgb(0xcbbaa2),black=rgb(0x242628),cheek=rgb(0xf4eee0)
            let underside=1-smoothMask(0.39,0.16,side)
            let neck=smoothMask(6.70,0.22,spine)
            let ellipse=pow((spine-11.23)/1.40,2)+pow((side-0.45)/0.35,2)
            let patch=1-smoothMask(1,0.12,ellipse)
            return blend(blend(blend(tan,cream,underside*0.85),black,neck),cheek,patch)
        }
        if index==6 {
            let gold=rgb(0xd8ae72),cream=rgb(0xf0dfbf),back=rgb(0x827e62)
            let purple=rgb(0x583149),dark=rgb(0x273445),white=rgb(0xfff3d6)
            let turquoise=rgb(0x167f8b),indigo=rgb(0x2d426a),green=rgb(0x275c55),copper=rgb(0xbe4a32)
            let belly=1-smoothMask(0.33,0.18,side)
            let upper=smoothMask(0.78,0.13,side)
            var c=blend(blend(gold,cream,belly),back,upper)
            // Soft dorsal covert relief beneath the sculpted wing feathers.
            let dorsal=(1-smoothMask(0.18,0.12,abs(side-0.79)))*(1-smoothMask(4.3,0.55,spine))
            let row=floor(side*19)
            let stagger=row.truncatingRemainder(dividingBy:2)*0.5
            let phase=(spine*2.15+stagger).truncatingRemainder(dividingBy:1)
            let arch=(1-smoothMask(0.12,0.085,abs(phase-0.13)))
            c=blend(c,rgb(0x666b5b),dorsal*arch*0.36)
            let wingBand=(1-smoothMask(0.14,0.065,abs(side-0.73)))*(1-smoothMask(2.65,0.35,spine))*smoothMask(0.4,0.35,spine)
            c=blend(c,rgb(0x2d557e),wingBand*0.9)
            let wingEdge=(1-smoothMask(0.036,0.025,abs(side-0.66)))*(1-smoothMask(2.55,0.28,spine))*smoothMask(0.6,0.28,spine)
            c=blend(c,white,wingEdge*0.85)
            let breast=smoothMask(4.6,0.55,spine)
            c=blend(c,purple,breast*(1-belly*0.8*(1-smoothMask(5.5,0.35,spine))))
            let ruffColor=smoothMask(7.85,0.45,spine)*(1-smoothMask(10.4,0.23,spine))
            let orangeSide=(1-smoothMask(0.37,0.12,abs(side-0.43)))
            c=blend(c,rgb(0xc77233),ruffColor*orangeSide)
            let shoulderMask=1-smoothMask(0.86,0.16,side)
            let band1=1-smoothMask(0.30,0.06,abs(spine-4.75))
            let band2=1-smoothMask(0.28,0.06,abs(spine-5.38))
            let darkBand=1-smoothMask(0.67,0.14,abs(spine-5.05))
            c=blend(c,dark,darkBand*shoulderMask)
            c=blend(c,white,max(band1,band2)*shoulderMask*(1-belly*0.72))
            // Bright crown, blue nape, white facial patch, golden bill base.
            let head=smoothMask(9.0,0.20,spine)
            var h=blend(turquoise,indigo,smoothMask(0.70,0.15,side))
            h=blend(h,green,smoothMask(11.7,0.38,spine))
            let crestBand=(1-smoothMask(0.90,0.22,abs(spine-10.6)))*smoothMask(0.76,0.10,side)
            h=blend(h,copper,crestBand)
            let face=pow((spine-11.54)/1.49,2)+pow((side-0.51)/0.37,2)
            h=blend(h,white,1-smoothMask(1,0.14,face))
            let eyeGold=pow((spine-12.04)/0.8,2)+pow((side-0.32)/0.20,2)
            h=blend(h,rgb(0xe5a94b),1-smoothMask(1,0.24,eyeGold))
            let orangeCheek=pow((spine-10.42)/0.93,2)+pow((side-0.32)/0.29,2)
            h=blend(h,rgb(0xcb6a32),1-smoothMask(1,0.17,orangeCheek))
            return blend(c,h,head)
        }
        return rgb(plumageColors[max(0,min(plumageColors.count-1,index))])
    }
    private static func plumageTexture(index:Int)->CGImage? {
        if let existing=patternedPlumage[index]{return existing}
        let w=192,h=512;var pixels=[UInt8]();pixels.reserveCapacity(w*h*4)
        for y in 0..<h {
            let spine=Float(y)/Float(h-1)*13
            for x in 0..<w {
                let c=plumageRGB(index:index,spine:spine,side:Float(x)/Float(w-1))
                pixels.append(UInt8(clamping:Int((c.x*255).rounded())))
                pixels.append(UInt8(clamping:Int((c.y*255).rounded())))
                pixels.append(UInt8(clamping:Int((c.z*255).rounded())))
                pixels.append(255)
            }
        }
        guard let provider=CGDataProvider(data:Data(pixels) as CFData),
              let space=CGColorSpace(name:CGColorSpace.sRGB),
              let image=CGImage(width:w,height:h,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:w*4,space:space,bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.noneSkipLast.rawValue),provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent) else{return nil}
        patternedPlumage[index]=image;return image
    }
    private var mandarinFeatures:[SCNNode]=[]
    private var currentPlumage=0
    private(set) var bodyStyle:GooseBodyStyle = .adult
    private(set) var selectedHat:GooseHat = .none
    private var hatNode:SCNNode?
    private var hatRestPosition=SIMD3<Float>(repeating:0)
    private var hatEffectOrigin=ProcessInfo.processInfo.systemUptime
    private var hatEffects=[SCNNode]()
    func setHat(_ hat:GooseHat){
        // Effects are children of the current hat, never part of its cached
        // shared asset. Dropping the hat drops every glow and glint with it.
        selectedHat=hat;hatNode?.removeFromParentNode();hatNode=GooseHat.make(hat)
        hatEffects.removeAll();hatEffectOrigin=ProcessInfo.processInfo.systemUptime
        installHatEffects()
        // The mallard costume has a complete sculpted bill of its own. Hide
        // the original bill and nostrils even during honks so its moving jaw
        // cannot poke through the helmet; the actual head/bill anchors remain.
        let helmet=hat == .mallardHelmet
        for node in headRig.childNodes where node.name == "Upper orange bill" || node.name == "Nostril" {node.isHidden=helmet}
        mandible.isHidden=helmet
        rubberRoot.childNode(withName:"Fixed rubber bill",recursively:false)?.isHidden=helmet
        attachHat();renderFrame()
    }
    var mallardBillMaskActive:Bool {
        mandible.isHidden && headRig.childNode(withName:"Upper orange bill",recursively:false)?.isHidden==true && rubberRoot.childNode(withName:"Fixed rubber bill",recursively:false)?.isHidden==true
    }
    /// A soft translucent annulus follows the existing raised gold ring.
    /// No lights, bloom post-processing, particle system or shadow map cost.
    private static let haloGlowTexture:NSImage={
        NSImage(size:CGSize(width:128,height:128),flipped:false){rect in
            guard let ctx=NSGraphicsContext.current?.cgContext else{return false}
            let amber=NSColor(srgbRed:1,green:0.81,blue:0.30,alpha:0.24)
            let clear=amber.withAlphaComponent(0)
            guard let gradient=CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),
                    colors:[clear.cgColor,clear.cgColor,amber.withAlphaComponent(0.09).cgColor,amber.cgColor,amber.withAlphaComponent(0.12).cgColor,clear.cgColor,clear.cgColor] as CFArray,
                    locations:[0,0.54,0.62,0.70,0.77,0.92,1]) else{return false}
            let c=CGPoint(x:rect.midX,y:rect.midY)
            ctx.drawRadialGradient(gradient,startCenter:c,startRadius:0,endCenter:c,endRadius:rect.width/2,options:[])
            return true
        }
    }()
    private static let crownGlintTexture:NSImage={
        NSImage(size:CGSize(width:64,height:64),flipped:false){rect in
            guard let ctx=NSGraphicsContext.current?.cgContext else{return false}
            let center=CGPoint(x:rect.midX,y:rect.midY)
            let light=NSColor(srgbRed:1,green:0.94,blue:0.64,alpha:0.8)
            if let gradient=CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:[light.withAlphaComponent(0.5).cgColor,light.withAlphaComponent(0).cgColor] as CFArray,locations:[0,1]){
                ctx.drawRadialGradient(gradient,startCenter:center,startRadius:0,endCenter:center,endRadius:rect.width/2,options:[])
            }
            // Use tapered, rounded points rather than a large flat flare.
            let path=CGMutablePath()
            path.move(to:CGPoint(x:32,y:62))
            path.addQuadCurve(to:CGPoint(x:62,y:32),control:CGPoint(x:34,y:34))
            path.addQuadCurve(to:CGPoint(x:32,y:2),control:CGPoint(x:34,y:30))
            path.addQuadCurve(to:CGPoint(x:2,y:32),control:CGPoint(x:30,y:30))
            path.addQuadCurve(to:CGPoint(x:32,y:62),control:CGPoint(x:30,y:34))
            path.closeSubpath()
            ctx.addPath(path);ctx.setFillColor(light.cgColor);ctx.fillPath()
            return true
        }
    }()
    private func installHatEffects() {
        guard let root=hatNode else{return}
        func effect(_ image:NSImage,size:CGFloat)->SCNNode {
            let g=SCNPlane(width:size,height:size),m=SCNMaterial()
            m.lightingModel = .constant;m.diffuse.contents=image
            m.blendMode = .alpha;m.isDoubleSided=true;m.writesToDepthBuffer=false
            g.firstMaterial=m
            let n=SCNNode(geometry:g);n.castsShadow=false;n.renderingOrder=10
            root.addChildNode(n);hatEffects.append(n);return n
        }
        if selectedHat == .halo {
            let glow=effect(Self.haloGlowTexture,size:0.50)
            glow.name="Soft halo aura";glow.opacity=0.65
            glow.simdPosition=SIMD3(0,0.21,0)
            glow.simdOrientation=simd_quatf(angle:0.13,axis:SIMD3<Float>(0,0,1))*simd_quatf(angle:-.pi/2,axis:SIMD3<Float>(1,0,0))
        } else if selectedHat == .crown {
            for index in 0..<2 {
                let glint=effect(Self.crownGlintTexture,size:0.065)
                glint.name="Crown rim glint \(index+1)"
                glint.constraints=[SCNBillboardConstraint()]
                glint.opacity=0
            }
        }
    }
    private func applyHatEffects(at elapsed:Double) {
        guard let hatNode,!hatEffects.isEmpty else{return}
        let t=Float(max(0,elapsed).truncatingRemainder(dividingBy:120))
        if selectedHat == .halo {
            // Gentle hovering relative to the mounted head, independent of
            // locomotion speed. At rest the movement is only a few pixels.
            let delta=0.014*sin(t*Float.pi*2/5)
            hatNode.simdPosition=hatRestPosition+SIMD3(0,delta*(bodyStyle.isRubber ? 1.45:1),0)
            hatEffects.first?.opacity=CGFloat(0.62+0.09*sin(t*Float.pi*2/6))
        } else if selectedHat == .crown {
            hatNode.simdPosition=hatRestPosition
            for (i,glint) in hatEffects.enumerated() {
                let a=t*0.48+Float(i)*Float.pi
                // Travel just along the scalloped gold crest; the deeper
                // glints naturally occlude behind the opaque crown.
                let peak=pow((1+cos(a*8))/2,3)
                glint.simdPosition=SIMD3(0.194*cos(a),0.088+0.112*peak,0.194*sin(a))
                let pulse=pow(max(0,sin(t*1.15+Float(i)*2.4)),5)
                glint.opacity=CGFloat(0.18*pulse)
                glint.simdScale=SIMD3(repeating:0.62+0.38*pulse)
            }
        }
    }
    /// Pure, deterministic inspection of the accessory animation for native
    /// fixtures; no wall-clock waits or shared material mutations.
    func hatEffectFixture(at time:Double)->(offset:Float,positions:[SIMD3<Float>],opacities:[CGFloat],castsShadow:Bool) {
        applyHatEffects(at:time)
        return ((hatNode?.simdPosition.y ?? hatRestPosition.y)-hatRestPosition.y,
            hatEffects.map(\.simdPosition),hatEffects.map(\.opacity),hatEffects.contains{$0.castsShadow})
    }
    private func attachHat(){
        guard let hatNode else{return}
        let parent=bodyStyle.isRubber ? rubberRoot:headRig
        if hatNode.parent !== parent {hatNode.removeFromParentNode();parent.addChildNode(hatNode)}
        if bodyStyle.isRubber {
            hatNode.simdPosition=SIMD3(0.80,1.60+(selectedHat.mountHeight-0.118)*1.45,0);hatNode.simdScale=selectedHat.mountScale*1.45
        }else{
            // The actual articulated head bone already compensates for the
            // different juvenile/adult head proportions and the Mandarin crest.
            hatNode.simdPosition=SIMD3(0.015,selectedHat.mountHeight+(currentPlumage==6 ? 0.025:0),0);hatNode.simdScale=selectedHat.mountScale
        }
        hatRestPosition=hatNode.simdPosition
        applyHatEffects(at:ProcessInfo.processInfo.systemUptime-hatEffectOrigin)
    }
    var hasHat:Bool {hatNode != nil}
    var hatMountValid:Bool {
        if selectedHat == .none {return hatNode==nil}
        return hatNode?.parent === (bodyStyle.isRubber ? rubberRoot:headRig)
    }
    var uprightVectorY:Float {yawRoot.simdOrientation.act(SIMD3<Float>(0,1,0)).y}
    static let rubberColors:[UInt32]=[0xffd328,0xf6f5f0,0x292b32,0xff842b,0xe8474f,0xf788b3,0xa58aeb,0x69b9f6,0x3563bd,0x6ce2cc,0x70bc69,0xc99870]
    static let rubberNames=["Жёлтый","Белый","Чёрный","Оранжевый","Красный","Розовый","Лавандовый","Голубой","Синий","Мятный","Зелёный","Карамельный"]
    private(set) var customBody=GooseCustomBody.standard
    var effectiveFactor:CGFloat {bodyStyle.isRubber ? GooseRubberSize.factor(rubberSize):bodyStyle == .custom ? customBody.factor:bodyStyle.factor}
    var effectiveTempo:CGFloat {bodyStyle.isRubber ? GooseRubberSize.tempo(rubberSize):bodyStyle == .custom ? customBody.tempo:bodyStyle.tempo}
    private var effectiveTorso:SIMD3<Float> {bodyStyle == .custom ? customBody.torso:bodyStyle.torso}
    private var effectiveNeck:Float {bodyStyle == .custom ? customBody.neckScale:bodyStyle.neck}
    private var effectiveHead:Float {bodyStyle == .custom ? customBody.head:bodyStyle.head}
    private var effectiveDrop:Float {bodyStyle == .custom ? customBody.drop:bodyStyle.drop}
    private let sageBeard=SCNNode()
    func setCustomBody(_ profile:GooseCustomBody){
        customBody=profile.clamped
        sageBeard.isHidden=bodyStyle != .custom || !customBody.isSage
        if bodyStyle == .custom {syncPose()}
    }
    private(set) var rubberSize=GooseRubberSize.standard
    func setRubberSize(_ level:Int){
        rubberSize=GooseRubberSize.clamp(level)
        if bodyStyle.isRubber {syncPose()}
    }
    private(set) var rubberColorIndex=0
    private(set) var rubberCustomColor=RubberAppearance.defaultCustom
    private(set) var rubberPattern:RubberPattern = .none
    private(set) var rubberPatternColors=RubberAppearance.defaultPattern
    private(set) var rubberEffectivePatternColors:[UInt32]=[]
    private var rubberUsesCustomPatternColors=false
    private var rubberBodyMaterial:SCNMaterial?,rubberWingMaterial:SCNMaterial?,rubberBillMaterial:SCNMaterial?
    func setRubberColor(_ index:Int){
        setRubberAppearance(index:index,custom:rubberCustomColor,pattern:rubberPattern,patternColors:rubberPatternColors,customPatternColors:rubberUsesCustomPatternColors)
    }
    func setRubberAppearance(index:Int,custom:UInt32,pattern:RubberPattern,patternColors:[UInt32],customPatternColors:Bool?=nil){
        rubberColorIndex=max(0,min(Self.rubberColors.count,index))
        rubberCustomColor=RubberAppearance.clampedHex(custom)
        rubberPattern=pattern
        rubberPatternColors=(0..<3).map{idx in RubberAppearance.clampedHex(idx<patternColors.count ? patternColors[idx]:RubberAppearance.defaultPattern[idx])}
        let customSelected=rubberColorIndex==Self.rubberColors.count
        let base=customSelected ? rubberCustomColor:Self.rubberColors[rubberColorIndex]
        func shade(_ color:UInt32,_ factor:Double)->UInt32 {
            let r=UInt32(Double((color>>16)&255)*factor),g=UInt32(Double((color>>8)&255)*factor),b=UInt32(Double(color&255)*factor)
            return r<<16 | g<<8 | b
        }
        let wing:UInt32=rubberColorIndex==0 ? 0xf5c32a:shade(base,0.91)
        let bill:UInt32=rubberColorIndex==3 || rubberColorIndex==4 ? 0xffc335:0xf58b21
        rubberUsesCustomPatternColors=(customPatternColors ?? false) || customSelected
        let patternPalette=rubberUsesCustomPatternColors ? Array(rubberPatternColors.prefix(pattern.colorCount)):RubberAppearance.presetPattern(base:base,pattern:pattern)
        rubberEffectivePatternColors=patternPalette
        if pattern != .none,let texture=Self.rubberPatternTexture(base:base,pattern:pattern,colors:patternPalette) {
            rubberBodyMaterial?.diffuse.contents=texture
            rubberBodyMaterial?.diffuse.wrapS = .clamp;rubberBodyMaterial?.diffuse.wrapT = .repeat
            rubberWingMaterial?.diffuse.contents=Self.color(wing)
        }else{
            rubberBodyMaterial?.diffuse.contents=Self.color(base)
            rubberWingMaterial?.diffuse.contents=Self.color(wing)
        }
        rubberBodyMaterial?.specular.contents=Self.color(rubberColorIndex==0 ? 0xffef9a:0xf9f6ed)
        rubberBillMaterial?.diffuse.contents=Self.color(bill)
        renderFrame()
    }
    /// Preview-only rainbow custom-colour swatch. Seven colours run around
    /// the shell; no changes are made to persisted custom/pattern values.
    func setRubberRainbowPreview(){
        let palette:[UInt32]=[0xe75555,0xffa43b,0xffdf4d,0x68c96a,0x66c6e6,0x557ccd,0xb087d6]
        guard let ctx=CGContext(data:nil,width:384,height:384,bitsPerComponent:8,bytesPerRow:1536,
             space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else{return}
        let stops=(palette+[palette[0]]).map{Self.color($0).cgColor}
        if let gradient=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB),colors:stops as CFArray,locations:nil){
            ctx.drawLinearGradient(gradient,start:CGPoint(x:0,y:0),end:CGPoint(x:384,y:384),options:[])
            rubberBodyMaterial?.diffuse.contents=ctx.makeImage()
            rubberWingMaterial?.diffuse.contents=Self.color(0x7acbcf)
            renderFrame()
        }
    }
    /// Generated locally from flat, clean vector motifs; no downloads or
    /// per-frame regeneration. Colors are the base plus exactly N accents.
    static func rubberPatternTexture(base:UInt32,pattern:RubberPattern,colors:[UInt32])->CGImage? {
        guard pattern != .none,colors.count>=pattern.colorCount,
              let ctx=CGContext(data:nil,width:384,height:384,bitsPerComponent:8,bytesPerRow:384*4,
                    space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else{return nil}
        func color(_ i:Int)->CGColor {Self.color(colors[i]).cgColor}
        ctx.scaleBy(x:384,y:384)
        ctx.setFillColor(Self.color(base).cgColor);ctx.fill(CGRect(x:0,y:0,width:1,height:1))
        ctx.setFillColor(color(0))
        switch pattern {
        case .none:break
        case .dots:
            for row in -1...8 {for col in -1...5 {
                let x=Double(col)*0.23+Double(row&1)*0.115,y=Double(row)*0.143
                ctx.fillEllipse(in:CGRect(x:x-0.047,y:y-0.033,width:0.094,height:0.066))
            }}
        case .stripes:
            for i in -4...10 {
                let y=Double(i)*0.17
                let path=CGMutablePath();path.move(to:CGPoint(x:0,y:y));path.addLine(to:CGPoint(x:1,y:y+0.24))
                path.addLine(to:CGPoint(x:1,y:y+0.31));path.addLine(to:CGPoint(x:0,y:y+0.07));path.closeSubpath()
                ctx.addPath(path);ctx.fillPath()
            }
        case .hearts:
            for row in -1...4 {for col in -1...3 {
                let x=Double(col)*0.32+Double(row&1)*0.16,y=Double(row)*0.25
                let heart=CGMutablePath()
                heart.move(to:CGPoint(x:x,y:y-0.047))
                heart.addCurve(to:CGPoint(x:x-0.065,y:y+0.024),control1:CGPoint(x:x-0.09,y:y+0.002),control2:CGPoint(x:x-0.094,y:y+0.043))
                heart.addCurve(to:CGPoint(x:x,y:y+0.017),control1:CGPoint(x:x-0.047,y:y+0.055),control2:CGPoint(x:x-0.015,y:y+0.052))
                heart.addCurve(to:CGPoint(x:x+0.065,y:y+0.024),control1:CGPoint(x:x+0.015,y:y+0.052),control2:CGPoint(x:x+0.047,y:y+0.055))
                heart.addCurve(to:CGPoint(x:x,y:y-0.047),control1:CGPoint(x:x+0.094,y:y+0.043),control2:CGPoint(x:x+0.09,y:y+0.002))
                heart.closeSubpath();ctx.addPath(heart);ctx.fillPath()
            }}
        case .waves:
            for row in -1...10 {
                let y=Double(row)*0.125
                ctx.setStrokeColor(color(abs(row)%2));ctx.setLineWidth(0.038)
                let path=CGMutablePath();path.move(to:CGPoint(x:-0.1,y:y))
                for k in 0...120 {
                    let x=Double(k)/100-0.1
                    path.addLine(to:CGPoint(x:x,y:y+sin(x*Double.pi*4)*0.029))
                }
                ctx.addPath(path);ctx.strokePath()
            }
        case .camo:
            // Deterministic irregular, overlapping rounded islands.
            for i in 0..<23 {
                let x=Double((i*73+11)%101)/100,y=Double((i*47+27)%107)/106
                let rx=0.11+Double(i%4)*0.027,ry=0.055+Double((i*3)%4)*0.017
                ctx.setFillColor(color(i%3))
                let path=CGMutablePath()
                for k in 0...48 {
                    let a=Double(k)*2*Double.pi/48
                    let bump=1+0.23*sin(3*a+Double(i))+0.12*cos(5*a-Double(i)*0.7)
                    let pt=CGPoint(x:x+cos(a)*rx*bump,y:y+sin(a)*ry*bump)
                    if k==0{path.move(to:pt)}else{path.addLine(to:pt)}
                }
                path.closeSubpath();ctx.addPath(path);ctx.fillPath()
            }
        case .siamese:
            // Longitudinal UV: tip of tail and face are darker, middle
            // remains the base. Soft edges span the entire longitude.
            let stops=[color(0),Self.color(base).cgColor,Self.color(base).cgColor,color(0)]
            if let gradient=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB),colors:stops as CFArray,locations:[0,0.29,0.71,1]){
                ctx.drawLinearGradient(gradient,start:CGPoint(x:0,y:0),end:CGPoint(x:1,y:0),options:[])
            }
        case .gradient:
            let stops=[color(0),Self.color(base).cgColor,color(1)]
            if let gradient=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB),colors:stops as CFArray,locations:[0,0.5,1]){
                ctx.drawLinearGradient(gradient,start:CGPoint(x:0,y:0),end:CGPoint(x:1,y:0),options:[])
            }
        case .stars:
            for row in -1...5 {for col in -1...5 {
                let x=Double(col)*0.23+Double(row&1)*0.115,y=Double(row)*0.20
                let star=CGMutablePath()
                for i in 0..<10 {
                    let a=Double(i)*Double.pi/5+0.4,r=i%2==0 ? 0.055:0.022
                    let pt=CGPoint(x:x+cos(a)*r,y:y+sin(a)*r)
                    if i==0 {star.move(to:pt)} else {star.addLine(to:pt)}
                }
                star.closeSubpath();ctx.addPath(star);ctx.fillPath()
            }}
        case .speckles:
            for i in 0..<100 {
                let x=Double((i*79+11)%103)/103,y=Double((i*47+27)%107)/107
                let r=0.008+Double(i%5)*0.003
                ctx.setFillColor(color(i%2))
                ctx.fillEllipse(in:CGRect(x:x-r,y:y-r,width:r*2,height:r*2))
            }

        }
        return ctx.makeImage()
    }
    private let rubberRoot=SCNNode()
    var hasFeet:Bool {!bodyStyle.isRubber}
    func setBodyStyle(_ style:GooseBodyStyle){
        bodyStyle=style;bodyRig.isHidden=style.isRubber;rubberRoot.isHidden = !style.isRubber
        sageBeard.isHidden=style != .custom || !customBody.isSage
        for leg in legs {leg.thigh.isHidden=style.isRubber}
        // Reset the rigid duck's gait immediately and preserve normal skin.
        if style.isRubber {planted=[false,false];trackingHead=false}
        attachHat();syncPose()
    }
    func setPlumage(index:Int) {
        let i=max(0,min(Self.plumageColors.count-1,index))
        currentPlumage=i
        if (i==3 || i==4 || i==6),let texture=Self.plumageTexture(index:i){
            plumageMaterial?.diffuse.contents=texture
            plumageMaterial?.diffuse.wrapS = .clamp
            plumageMaterial?.diffuse.wrapT = .clamp
        }else{plumageMaterial?.diffuse.contents=Self.color(Self.plumageColors[i])}
        let bill:UInt32=i==6 ? 0xe94f35 : i==3 ? 0xf6d34b : i==4 ? 0x2b2c2d : 0xff8b20
        let under:UInt32=i==6 ? 0xc13c27 : i==3 ? 0xd5ae32 : i==4 ? 0x202122 : 0xf17d12
        billMaterial?.diffuse.contents=Self.color(bill);lowerBillMaterial?.diffuse.contents=Self.color(under)
        feetMaterial?.diffuse.contents=Self.color(i==4 ? 0x333437 : 0xff8b20)
        eyeMaterial?.diffuse.contents=Self.color(i==5 ? 0xffffff : 0x171b1c)
        nostrilMaterial?.diffuse.contents=Self.color(i==3 ? 0xa78423 : i==4 ? 0x161719 : 0xd36b16)
        for node in mandarinFeatures {node.isHidden=i != 6}
        attachHat();syncPose()
    }
    /// Open bill and stretch the neck, driven by the caller in 0...1.
    var honk: CGFloat = 0
    /// Optional movement heading in AppKit screen coordinates (atan2(dy, dx)).
    var screenHeading: CGFloat?
    var lookHeading: CGFloat?
    var lookElevation:CGFloat=0
    var liftLookHeading:CGFloat?
    private var neckTurn:CGFloat=0
    private var gazePitch:CGFloat=0
    var thinking=false
    var chatPose:GooseChatPose = .none
    private var danceBlend:CGFloat=0
    private var talkBlend:CGFloat=0
    var lifted=false
    var sleeping=false
    private var sleepBlend:CGFloat=0
    private var trackingHead=false
    private var shadowLight:SCNLight?
    private var shadowLift:CGFloat = -1
    private let meter=RenderFrameMeter()
    func startFrameMeter(){meter.reset();rendererView.delegate=meter;metalSurface?.renderer.delegate=meter}
    func stopFrameMeter()->[Double]{rendererView.delegate=nil;metalSurface?.renderer.delegate=nil;return meter.values()}
    var currentYaw:CGFloat {yaw}
    var sleepAmount:CGFloat {sleepBlend}
    var isTrackingHead:Bool {trackingHead}
    var dragTilt:CGFloat=0
    private var liftBlend:CGFloat=0
    private var liftTilt:CGFloat=0
    private var headTurn:CGFloat=0
    private var thinkBlend:CGFloat=0
    private var strideHalf:Float=0.30
    private var desiredStrideHalf:Float=0.30

    private final class ClearSceneView: SCNView {
        override var isOpaque: Bool { false }
    }

    private let rendererView: SCNView
    // Logical coordinates (position, anchors and interactions) remain exactly
    // as before. Only the transparent render viewport grows, independently of
    // the WindowServer movement slack. This accommodates tall hats, tilts,
    // extended shadows and the sticker filter without shrinking the animal.
    private(set) var renderMargin:CGFloat=0
    static func safeRenderMargin(for size:CGSize)->CGFloat {ceil(size.height*0.30+14)}
    var logicalHitBounds:CGRect {bounds.offsetBy(dx:-renderMargin,dy:-renderMargin)}
    func configureSafeCanvas(logicalFrame:CGRect) {
        renderMargin=Self.safeRenderMargin(for:logicalFrame.size)
        let expanded=logicalFrame.insetBy(dx:-renderMargin,dy:-renderMargin)
        cameraNode.camera?.orthographicScale=1.74*Double(expanded.height/max(1,logicalFrame.height))
        frame=expanded
        rendererView.frame=bounds;metalSurface?.frame=bounds
        renderFrame()
    }
    func placeLogicalOrigin(_ point:CGPoint) {
        let origin=CGPoint(x:point.x-renderMargin,y:point.y-renderMargin)
        if hypot(frame.minX-origin.x,frame.minY-origin.y)>0.12 {setFrameOrigin(origin)}
    }
    private var metalSurface:GooseMetalSurface?
    private(set) var stickerOutline=0
    private(set) var stickerColor:UInt32=0xffffff
    private(set) var renderAntialias=1
    private(set) var renderResolution=100
    func configureRendering(outline:Int,antialias:Int,resolution:Int,outlineColor:UInt32=0xffffff) {
        stickerOutline=max(0,min(12,outline));stickerColor=outlineColor & 0xffffff;renderAntialias=max(0,min(2,antialias));renderResolution=max(50,min(150,resolution))
        rendererView.antialiasingMode=[SCNAntialiasingMode.none,.multisampling2X,.multisampling4X][renderAntialias]
        let custom=stickerOutline>0 || renderResolution != 100
        if custom && metalSurface==nil {
            if let surface=GooseMetalSurface(scene:world,camera:cameraNode,shadow:shadowNode,frame:bounds) {
                surface.autoresizingMask=[.width,.height];surface.renderer.delegate=rendererView.delegate;addSubview(surface);metalSurface=surface
            }
        }
        let enabled=custom && metalSurface != nil
        rendererView.isHidden=enabled;rendererView.isPlaying = !enabled
        metalSurface?.isHidden = !enabled
        renderFrame()
    }
    private func renderFrame() {
        if let surface=metalSurface,!surface.isHidden {surface.drawFrame(outline:stickerOutline,antialias:renderAntialias,resolution:renderResolution,outlineColor:stickerColor)}
        else {rendererView.needsDisplay=true}
    }
    private let world = SCNScene()
    private var boombox:SCNNode?
    private var boomboxNotes=[SCNNode]()
    private var boomboxSide:Float=1
    private let yawRoot = SCNNode()
    private let bodyRig = SCNNode()
    private let bodyBone = SCNNode()
    private let neckBones = (0..<5).map{_ in SCNNode()}
    private let neckPosePivot = SCNNode()
    private let headRig = SCNNode()
    private let mandible = SCNNode()
    private let note = SCNNode()
    private let cameraNode = SCNNode()
    private let shadowNode = SCNNode()
    private var meshShadow:SCNGeometry?
    private var circleShadow:SCNGeometry?
    private(set) var shadowQuality=4
    private(set) var shadowStrength:Double=1
    private var shadowTuck:Float=0

    /// 0: off, 1: inexpensive radial contact shadow, 2…4: live mesh
    /// at increasing shadow-map resolution and filter sample counts.
    func configureShadow(quality:Int,strength:Double) {
        shadowQuality=max(0,min(4,quality))
        shadowStrength=max(0,min(1,strength.isFinite ? strength:1))
        shadowNode.geometry=shadowQuality==1 ? circleShadow:meshShadow
        shadowNode.isHidden=shadowQuality==0 || shadowStrength<=0
        if let light=shadowLight {
            light.castsShadow=shadowQuality>=2 && shadowStrength>0
            let maps=[128,128,128,256,512]
            let side=maps[shadowQuality]
            light.shadowMapSize=CGSize(width:side,height:side)
            light.shadowSampleCount=[1,1,2,4,6][shadowQuality]
        }
        applyShadowPose(lift:max(0,shadowLift),tuck:shadowTuck)
        renderFrame()
    }
    private func applyShadowPose(lift:CGFloat,tuck:Float) {
        let envelope=CGFloat(1-0.85*tuck)*(1-lift*0.28)
        let strength=CGFloat(shadowStrength)
        shadowNode.opacity=envelope*(shadowQuality==1 ? strength:1)
        shadowNode.simdScale=SIMD3(repeating:Float(1+lift*0.18))
        shadowNode.simdPosition=SIMD3(0,-0.018-Float(lift)*0.06,0)
        shadowLight?.shadowRadius=([2,2,2.0,4.0,6.0][shadowQuality] as CGFloat)+lift*2.5
        shadowLight?.shadowColor=NSColor.black.withAlphaComponent((0.095-lift*0.025)*CGFloat(1-0.85*tuck)*strength)
    }
    var shadowFixture:(quality:Int,strength:Double,visible:Bool,castsMesh:Bool,mapSize:Int,samples:Int) {
        (shadowQuality,shadowStrength,!shadowNode.isHidden,shadowLight?.castsShadow ?? false,Int(shadowLight?.shadowMapSize.width ?? 0),shadowLight?.shadowSampleCount ?? 0)
    }
    private var planted: [Bool] = [true, true]

    private struct Leg {
        let thigh: SCNNode  // hip bone
        let shin: SCNNode   // knee bone, child of hip
        let thighMesh:SCNNode
        let shinMesh:SCNNode
        let foot: SCNNode   // ankle bone, child of knee
        let z: Float
        let hipX: Float
    }
    private var legs: [Leg] = []
    private var eyes: [SCNNode] = []
    private var yaw: CGFloat = -0.58
    private var gait: CGFloat = 0
    private var eyelid: CGFloat = 1
    private var carryBlend: CGFloat = 0

    override var isOpaque: Bool { false }

    override init(frame frameRect: NSRect = .zero) {
        let view = ClearSceneView(frame: CGRect(origin: .zero, size: frameRect.size),
                                  options: [SCNView.Option.preferredRenderingAPI.rawValue: SCNRenderingAPI.metal.rawValue])
        rendererView = view
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        layer?.isOpaque = false
        view.autoresizingMask = [.width, .height]
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling2X
        view.preferredFramesPerSecond = 60
        view.scene = world
        view.allowsCameraControl = false
        view.autoenablesDefaultLighting = false
        view.rendersContinuously = false
        view.isPlaying = true
        view.wantsLayer = true
        view.layer?.isOpaque = false
        view.layer?.backgroundColor = NSColor.clear.cgColor
        addSubview(view)
        makeScene()
        view.pointOfView = cameraNode
        syncPose()
    }

    required init?(coder: NSCoder) {
        fatalError("Goose3DView is constructed in code")
    }

    private static func color(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255,
                green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255,
                alpha: alpha)
    }

    private static func material(_ name: String, _ hex: UInt32,
                                 roughness: CGFloat = 0.78,
                                 specular: CGFloat = 0.10) -> SCNMaterial {
        let m = SCNMaterial()
        m.name = name
        m.lightingModel = .lambert
        m.diffuse.contents = color(hex)
        m.roughness.contents = roughness
        m.metalness.contents = 0.0
        m.specular.contents = NSColor(white: specular, alpha: 1)
        m.isDoubleSided = false
        return m
    }

    @discardableResult
    private func ellipsoid(_ name: String, parent: SCNNode, center: SIMD3<Float>,
                           size: SIMD3<Float>, material: SCNMaterial,
                           segments: Int = 32) -> SCNNode {
        let shape = SCNSphere(radius: 1)
        shape.segmentCount = segments
        shape.firstMaterial = material
        let node = SCNNode(geometry: shape)
        node.name = name
        node.simdPosition = center
        node.simdScale = size
        parent.addChildNode(node)
        return node
    }

    /// Continuous rounded tube whose local X/Y/Z samples express a true
    /// three-dimensional silhouette. Neighbouring rings share normals.
    private static func loft(_ points: [SIMD3<Float>], radii: [SIMD2<Float>],
                             sides: Int = 28, material: SCNMaterial, skinUV:Bool=false,rubberUV:Bool=false,sealEnds:Bool=false) -> SCNGeometry {
        precondition(points.count == radii.count && points.count > 1)
        var vertices = [SCNVector3]()
        var normals = [SCNVector3]()
        var indices = [Int32]()
        var uv=[CGPoint]()
        let ringSize=sides+(rubberUV ? 1:0)
        var arcLengths=[Float](repeating:0,count:points.count)
        if rubberUV {for j in 1..<points.count {arcLengths[j]=arcLengths[j-1]+simd_length(points[j]-points[j-1])}}
        for j in points.indices {
            let a = points[max(0, j - 1)]
            let b = points[min(points.count - 1, j + 1)]
            let tangent = simd_normalize(b - a)
            // The goose's contour lies in the X/Y plane, so a constant Z
            // reference yields a smooth and well-conditioned frame.
            var normal = simd_cross(SIMD3<Float>(0, 0, 1), tangent)
            if simd_length_squared(normal) < 0.00001 {
                normal = simd_cross(SIMD3<Float>(1, 0, 0), tangent)
            }
            normal = simd_normalize(normal)
            let binormal = simd_normalize(simd_cross(tangent, normal))
            for k in 0..<ringSize {
                let theta = Float(k) * 2 * .pi / Float(sides)
                let co = cos(theta), si = sin(theta)
                let r0 = max(0.0001, radii[j].x)
                let r1 = max(0.0001, radii[j].y)
                let v = points[j] + normal * (r0 * co) + binormal * (r1 * si)
                let n = simd_normalize(normal * (co / r0) + binormal * (si / r1))
                vertices.append(SCNVector3(CGFloat(v.x), CGFloat(v.y), CGFloat(v.z)))
                normals.append(SCNVector3(CGFloat(n.x), CGFloat(n.y), CGFloat(n.z)))
                if rubberUV {
                    // Actual cylindrical longitude and spine arc length.
                    // Duplicate seam vertices so UVs do not interpolate
                    // across the entire texture at the wrapping edge.
                    uv.append(CGPoint(x:CGFloat(arcLengths[j]/max(0.001,arcLengths.last!)),y:CGFloat(k)/CGFloat(sides)))
                }else if skinUV {uv.append(CGPoint(x:CGFloat((co+1)/2),y:CGFloat(j)/CGFloat(points.count-1)))}
            }
        }
        for j in 0..<(points.count - 1) {
            for k in 0..<sides {
                let a = Int32(j * ringSize + k)
                let b = Int32(j * ringSize + (rubberUV ? k+1:(k+1)%sides))
                let c = a + Int32(ringSize)
                let d = b + Int32(ringSize)
                indices.append(contentsOf: [a, b, c, b, d, c])
            }
        }
        if sealEnds {
            // Fine tip radii are deliberately nonzero for stable normals,
            // so the ends still need geometry. Cap both rings with correctly
            // wound radial triangles (tail points opposite the spine).
            // Reuse the boundary vertices and their normals/UVs, then append
            // one axial-normal vertex per cap for the softly rounded tip.
            for j in [0,points.count-1] {
                let leading=j==0
                let tangent=simd_normalize(leading ? points[1]-points[0]:points[j]-points[j-1])
                let outward=leading ? -tangent:tangent
                let p=points[j],center=Int32(vertices.count)
                vertices.append(SCNVector3(CGFloat(p.x),CGFloat(p.y),CGFloat(p.z)))
                normals.append(SCNVector3(CGFloat(outward.x),CGFloat(outward.y),CGFloat(outward.z)))
                if rubberUV {uv.append(CGPoint(x:leading ? 0:1,y:0.5))}
                else if skinUV {uv.append(CGPoint(x:0.5,y:leading ? 0:1))}
                // For the rubber UV seam the duplicated endpoint has
                // distinct U/V coordinates but the same spatial position.
                for k in 0..<sides {
                    let a=Int32(j*ringSize+k)
                    let b=Int32(j*ringSize+(rubberUV ? k+1:(k+1)%sides))
                    indices.append(contentsOf:leading ? [center,b,a]:[center,a,b])
                }
            }
        }
        let n = SCNGeometrySource(normals: normals)
        var sources=[SCNGeometrySource(vertices:vertices),n]
        if skinUV || rubberUV{sources.append(SCNGeometrySource(textureCoordinates:uv))}
        let geometry = SCNGeometry(sources: sources,
                                   elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        geometry.firstMaterial = material
        return geometry
    }

    /// A feather is a closed, thin curved lens rather than a scaled sphere.
    /// Width tapers to a rounded point; the arch and edge profile follow the
    /// animated bone's local surface. Shared normals keep a soft stylized look.
    private func feather(_ name:String,parent:SCNNode,root:SIMD3<Float>,bend:SIMD3<Float>,tip:SIMD3<Float>,
                         outward:SIMD3<Float>,width:Float,depth:Float,material:SCNMaterial) {
        let rings=14,sides=12
        var verts=[SCNVector3](),normals=[SCNVector3](),indices=[Int32]()
        for r in 0...rings {
            let t=Float(r)/Float(rings),u=1-t
            let center=root*(u*u)+bend*(2*u*t)+tip*(t*t)
            let tangent=simd_normalize((bend-root)*(2*u)+(tip-bend)*(2*t))
            let across=simd_normalize(simd_cross(outward,tangent))
            let front=simd_normalize(simd_cross(tangent,across))
            let taper=max(0.002,pow(sin(.pi*t),0.76)*(1.0-0.31*t))
            let a=max(0.0003,width*taper),b=max(0.0003,depth*taper)
            for k in 0..<sides {
                let angle=Float(k)*2*Float.pi/Float(sides)
                let c=cos(angle),d=sin(angle)
                let point=center+across*(a*c)+front*(b*d)
                let n=simd_normalize(across*(c/a)+front*(d/b))
                verts.append(SCNVector3(point.x,point.y,point.z));normals.append(SCNVector3(n.x,n.y,n.z))
            }
        }
        for r in 0..<rings {for k in 0..<sides {
            let a=Int32(r*sides+k),b=Int32(r*sides+(k+1)%sides),c=a+Int32(sides),d=b+Int32(sides)
            indices.append(contentsOf:[a,b,c,b,d,c])
        }}
        let geometry=SCNGeometry(sources:[SCNGeometrySource(vertices:verts),SCNGeometrySource(normals:normals)],
                                 elements:[SCNGeometryElement(indices:indices,primitiveType:.triangles)])
        geometry.firstMaterial=material
        let node=SCNNode(geometry:geometry);node.name=name;parent.addChildNode(node);mandarinFeatures.append(node)
    }

    /// Cubic Catmull-Rom interpolation of the sculpted neck and tapered radii.
    private static func smoothLoft(_ control: [SIMD3<Float>], radii: [SIMD2<Float>],
                                   material: SCNMaterial, subdivisions: Int = 7, rubberUV:Bool=false,sealEnds:Bool=false) -> SCNGeometry {
        var centerline = [SIMD3<Float>]()
        var smoothR = [SIMD2<Float>]()
        for i in 0..<(control.count - 1) {
            let a = control[max(0, i - 1)]
            let b = control[i]
            let c = control[i + 1]
            let d = control[min(control.count - 1, i + 2)]
            for k in 0..<subdivisions {
                let t = Float(k) / Float(subdivisions)
                let t2 = t * t, t3 = t2 * t
                // Written in several operations to avoid Swift's complex
                // SIMD expression type-checking cost.
                let q0 = b * 2
                let q1 = (c - a) * t
                let q2 = (a * 2 - b * 5 + c * 4 - d) * t2
                let q3 = (-a + b * 3 - c * 3 + d) * t3
                centerline.append((q0 + q1 + q2 + q3) * 0.5)
                smoothR.append(radii[i] * (1 - t) + radii[i + 1] * t)
            }
        }
        centerline.append(control.last!)
        smoothR.append(radii.last!)
        return loft(centerline, radii: smoothR, material: material,rubberUV:rubberUV,sealEnds:sealEnds)
    }

    /// Single continuous sculpted mesh. The body, tail, neck and head are
    /// one closed surface with actual SceneKit skinning bones. The
    /// broad pear-shaped rump narrows naturally through the S-neck.
    private func makeContinuousBody(material: SCNMaterial) {
        let control: [SIMD3<Float>] = [
            SIMD3(-1.14, 1.10, 0), SIMD3(-0.99, 1.04, 0),
            SIMD3(-0.73, 0.89, 0), SIMD3(-0.29, 0.72, 0),
            SIMD3( 0.07, 0.74, 0), SIMD3( 0.38, 0.83, 0),
            SIMD3( 0.52, 1.03, 0), SIMD3( 0.53, 1.25, 0),
            SIMD3( 0.50, 1.47, 0), SIMD3( 0.53, 1.66, 0),
            SIMD3( 0.65, 1.80, 0), SIMD3( 0.81, 1.84, 0),
            SIMD3( 0.97, 1.81, 0), SIMD3( 1.055, 1.77, 0)
        ]
        let sections: [SIMD2<Float>] = [
            SIMD2(0.008,0.032), SIMD2(0.100,0.171),
            SIMD2(0.278,0.370), SIMD2(0.409,0.490),
            SIMD2(0.428,0.500), SIMD2(0.340,0.420),
            SIMD2(0.223,0.265), SIMD2(0.147,0.174),
            SIMD2(0.117,0.137), SIMD2(0.121,0.139),
            SIMD2(0.151,0.149), SIMD2(0.170,0.164),
            SIMD2(0.105,0.109), SIMD2(0.013,0.037)
        ]
        let sides = 36, subdivisions = 6
        var points = [SIMD3<Float>]()
        var radii = [SIMD2<Float>]()
        var spineSample = [Float]()
        for i in 0..<(control.count - 1) {
            let a = control[max(0, i - 1)], b = control[i]
            let c = control[i + 1], d = control[min(control.count - 1, i + 2)]
            for k in 0..<subdivisions {
                let t = Float(k) / Float(subdivisions), t2 = t*t, t3 = t2*t
                let q0 = b * 2
                let q1 = (c-a)*t
                let q2 = (a*2-b*5+c*4-d)*t2
                let q3 = (-a+b*3-c*3+d)*t3
                points.append((q0+q1+q2+q3)*0.5)
                // Smooth cross-section radii as well as the spine. This
                // prevents visible shelves at the shoulder and neck.
                let ra = sections[max(0, i - 1)], rb = sections[i]
                let rc = sections[i + 1], rd = sections[min(sections.count - 1, i + 2)]
                let r0 = rb * 2
                let r1 = (rc-ra)*t
                let r2 = (ra*2-rb*5+rc*4-rd)*t2
                let r3 = (-ra+rb*3-rc*3+rd)*t3
                radii.append(simd_max((r0+r1+r2+r3)*0.5, SIMD2<Float>(repeating:0.004)))
                spineSample.append(Float(i)+t)
            }
        }
        points.append(control.last!)
        radii.append(sections.last!)
        spineSample.append(Float(control.count-1))
        let geometry = Self.loft(points, radii:radii, sides:sides, material:material,skinUV:true,sealEnds:true)

        // The body-motion root stays orthonormal. Body shape belongs to
        // BodySkinBone, each neck segment is an independent weighted bone,
        // and HeadPivot independently carries the bill/eyes/accessories.
        bodyBone.name="BodySkinBone";bodyRig.addChildNode(bodyBone)
        for i in neckBones.indices {
            neckBones[i].name="NeckSkinBone \(i+1)"
            neckBones[i].simdPosition=GooseNeckGeometry.spine[i]
            bodyRig.addChildNode(neckBones[i])
        }
        headRig.name="HeadPivot";headRig.simdPosition=GooseNeckGeometry.headBind
        bodyRig.addChildNode(headRig)

        var weights = [Float]()
        var indices = [UInt16]()
        let knots:[Float]=[5.1,6,7,8,9,10,11]
        for t in spineSample {
            let lo=max(0,min(knots.count-2,(knots.lastIndex(where:{$0<=t}) ?? 0)))
            let u=max(0,min(1,(t-knots[lo])/(knots[lo+1]-knots[lo])))
            // Linear centreline interpolation with a small smoothstep blend
            // keeps cross sections round and avoids hinge-like transitions.
            let blend=u*0.75+(u*u*(3-2*u))*0.25
            for _ in 0..<sides {
                weights.append(contentsOf:[1-blend,blend,0,0])
                indices.append(contentsOf:[UInt16(lo),UInt16(lo+1),0,0])
            }
        }
        // The two appended cap centres must deform with the same bones
        // as their rings: torso at the tail, rigid head at the bill end.
        weights.append(contentsOf:[1,0,0,0,1,0,0,0])
        indices.append(contentsOf:[0,0,0,0,UInt16(knots.count-1),0,0,0])
        let weightData=weights.withUnsafeBufferPointer { Data(buffer:$0) }
        let indexData=indices.withUnsafeBufferPointer { Data(buffer:$0) }
        let count=points.count*sides+2
        let weightSource=SCNGeometrySource(data:weightData,semantic:.boneWeights,
            vectorCount:count,usesFloatComponents:true,componentsPerVector:4,
            bytesPerComponent:MemoryLayout<Float>.size,dataOffset:0,dataStride:4*MemoryLayout<Float>.size)
        let indexSource=SCNGeometrySource(data:indexData,semantic:.boneIndices,
            vectorCount:count,usesFloatComponents:false,componentsPerVector:4,
            bytesPerComponent:MemoryLayout<UInt16>.size,dataOffset:0,dataStride:4*MemoryLayout<UInt16>.size)
        let inverse:[NSValue]=[NSValue(scnMatrix4:SCNMatrix4Identity)] +
            (GooseNeckGeometry.spine+[GooseNeckGeometry.headBind]).map{
                NSValue(scnMatrix4:SCNMatrix4MakeTranslation(CGFloat(-$0.x),CGFloat(-$0.y),CGFloat(-$0.z)))
            }
        let skin=SCNSkinner(baseGeometry:geometry,bones:[bodyBone]+neckBones+[headRig],
                            boneInverseBindTransforms:inverse,
                            boneWeights:weightSource,boneIndices:indexSource)
        skin.skeleton=bodyRig
        let goose=SCNNode(geometry:geometry)
        goose.name="Seamless body-neck-head mesh"
        goose.skinner=skin
        bodyRig.addChildNode(goose)
    }

    /// A separate moulded rubber duck: one solid, unrigged body/head shell,
    /// fixed black eyes and a static bill. No legs, jaw or flexible neck.
    private func makeRubberDuck(){
        let yellow=Self.material("Rubber duck yellow",0xffd328,roughness:0.24,specular:0.32)
        yellow.lightingModel = .blinn;yellow.specular.contents=Self.color(0xffef9a);yellow.shininess=0.65
        let orange=Self.material("Rubber duck bill",0xf58b21,roughness:0.24,specular:0.27)
        orange.lightingModel = .blinn;orange.specular.contents=Self.color(0xffce79);orange.shininess=0.55
        let wing=Self.material("Moulded rubber wing",0xf5c32a,roughness:0.28,specular:0.18)
        wing.lightingModel = .blinn;wing.shininess=0.55
        rubberBodyMaterial=yellow;rubberWingMaterial=wing;rubberBillMaterial=orange
        let black=Self.material("Painted black eye",0x232323);black.lightingModel = .constant
        let gleam=Self.material("Painted eye highlight",0xffffff);gleam.lightingModel = .constant
        let points:[SIMD3<Float>]=[SIMD3(-1.06,0.83,0),SIMD3(-0.84,0.65,0),SIMD3(-0.48,0.52,0),SIMD3(-0.05,0.52,0),SIMD3(0.35,0.62,0),SIMD3(0.55,0.88,0),SIMD3(0.56,1.18,0),SIMD3(0.68,1.43,0),SIMD3(0.88,1.44,0),SIMD3(1.08,1.39,0),SIMD3(1.18,1.32,0)]
        let radii:[SIMD2<Float>]=[SIMD2(0.01,0.025),SIMD2(0.21,0.27),SIMD2(0.40,0.48),SIMD2(0.43,0.56),SIMD2(0.39,0.49),SIMD2(0.28,0.30),SIMD2(0.25,0.26),SIMD2(0.26,0.28),SIMD2(0.26,0.27),SIMD2(0.15,0.16),SIMD2(0.006,0.018)]
        let shell=SCNNode(geometry:Self.smoothLoft(points,radii:radii,material:yellow,subdivisions:7,rubberUV:true,sealEnds:true))
        shell.name="Rigid rubber shell";rubberRoot.addChildNode(shell)
        let beak=SCNNode(geometry:Self.smoothLoft([SIMD3(1.04,1.29,0),SIMD3(1.18,1.23,0),SIMD3(1.36,1.24,0),SIMD3(1.47,1.27,0)],radii:[SIMD2(0.075,0.15),SIMD2(0.070,0.165),SIMD2(0.052,0.125),SIMD2(0.008,0.052)],material:orange,subdivisions:6))
        beak.name="Fixed rubber bill";rubberRoot.addChildNode(beak)
        for side:Float in [-1,1] {
            let eye=ellipsoid("Painted eye",parent:rubberRoot,center:SIMD3(0.98,1.49,side*0.205),size:SIMD3(0.067,0.075,0.025),material:black,segments:20)
            eye.simdEulerAngles.y=side*0.22
            ellipsoid("Eye glint",parent:rubberRoot,center:SIMD3(0.99,1.515,side*0.229),size:SIMD3(0.018,0.022,0.007),material:gleam,segments:12)
            let mould=ellipsoid("Moulded wing",parent:rubberRoot,center:SIMD3(-0.21,0.61,side*0.425),size:SIMD3(0.52,0.19,0.13),material:wing,segments:28)
            mould.simdEulerAngles.z = -0.11
        }
        rubberRoot.name="Rubber duck rigid model";rubberRoot.isHidden=true;yawRoot.addChildNode(rubberRoot)
    }

    private func makeScene() {
        // The panel itself remains transparent; only the bird and its soft
        // contact shadow are drawn.
        world.background.contents = NSColor.clear
        let ivory = Self.material("Soft matte plumage", Self.plumageColors[0])
        plumageMaterial=ivory
        let beakOrange = Self.material("Bright orange", 0xff8b20)
        let feetOrange = Self.material("Webbed feet", 0xff8b20)
        let lowerOrange = Self.material("Bill underside", 0xf17d12)
        let pupil = Self.material("Small black eye", 0x171b1c)
        pupil.lightingModel = .constant
        let nostril = Self.material("Nostril", 0xd36b16)
        billMaterial=beakOrange;lowerBillMaterial=lowerOrange;feetMaterial=feetOrange;eyeMaterial=pupil;nostrilMaterial=nostril

        world.rootNode.addChildNode(yawRoot)
        yawRoot.name = "FacingRoot"
        yawRoot.addChildNode(bodyRig)
        bodyRig.name = "BodyRig"
        addShadow()
        makeContinuousBody(material:ivory)
        makeRubberDuck()

        // Tiny dark eyes are placed on the continuous skin's two cheeks.
        for side: Float in [-1, 1] {
            let eye = ellipsoid("Eye", parent: headRig,
                                center: SIMD3(0.075, 0.052, side * 0.143),
                                size: SIMD3(0.052, 0.056, 0.012), material: pupil,
                                segments: 18)
            eye.simdEulerAngles.y = side * 0.19
            eyes.append(eye)
        }
        // The bill is a flattened, tapered three-dimensional loft, with a
        // separate lower jaw for the note-carrying animation.
        let bill = SCNNode(geometry: Self.smoothLoft(
            [SIMD3(0.153, -0.031, 0), SIMD3(0.244, -0.053, 0),
             SIMD3(0.362, -0.128, 0), SIMD3(0.440, -0.169, 0)],
            radii: [SIMD2(0.084, 0.115), SIMD2(0.067, 0.101),
                    SIMD2(0.045, 0.083), SIMD2(0.014, 0.054)],
            material: beakOrange, subdivisions: 5))
        bill.name = "Upper orange bill"
        headRig.addChildNode(bill)
        mandible.name = "LowerBillPivot"
        mandible.simdPosition = SIMD3(0.150, -0.080, 0)
        headRig.addChildNode(mandible)
        let jaw = SCNNode(geometry: Self.smoothLoft(
            [SIMD3(0.010, 0.000, 0), SIMD3(0.096, -0.017, 0),
             SIMD3(0.212, -0.083, 0), SIMD3(0.283, -0.109, 0)],
            radii: [SIMD2(0.026, 0.096), SIMD2(0.026, 0.093),
                    SIMD2(0.018, 0.072), SIMD2(0.009, 0.051)],
            material: lowerOrange, subdivisions: 5))
        mandible.addChildNode(jaw)
        // Old Master: tapered silver goatee and two swept moustache locks.
        // All seven locks are mounted on the animated head, not the neck or jaw.
        let beardIvory=Self.material("Sage beard silver ivory",0xe1ded6,roughness:0.86,specular:0.04)
        let beardLight=Self.material("Sage beard pale silver",0xf0ede5,roughness:0.86,specular:0.04)
        sageBeard.name="Sage beard";sageBeard.isHidden=true;headRig.addChildNode(sageBeard)
        func beardLock(_ points:[SIMD3<Float>],_ radii:[SIMD2<Float>],_ material:SCNMaterial){
            let node=SCNNode(geometry:Self.smoothLoft(points,radii:radii,material:material,subdivisions:7))
            sageBeard.addChildNode(node)
        }
        for i in -2...2 {
            let f=Float(i)/2,z=f*0.062,tipZ=f*0.012
            let length:Float=1.03-abs(f)*0.22,width:Float=0.037,curve:Float=0.085
            beardLock([SIMD3(0.105,-0.09,z),SIMD3(0.187,-0.21,z),
                       SIMD3(0.225+curve,-length*0.52,z*0.85+tipZ*0.15),
                       SIMD3(0.24+curve*0.65,-length*0.80,tipZ*0.75+z*0.25),
                       SIMD3(0.25+curve*0.2,-length,tipZ)],
                      [SIMD2(0.035,width*0.65),SIMD2(0.057,width),
                       SIMD2(0.045,width*0.85),SIMD2(0.025,width*0.48),SIMD2(0.001,0.002)],
                      i==0 ? beardLight:beardIvory)
        }
        for side:Float in [-1,1] {
            beardLock([SIMD3(0.166,-0.040,side*0.086),SIMD3(0.208,-0.095,side*0.182),
                       SIMD3(0.247,-0.240,side*0.267),SIMD3(0.28,-0.43,side*0.23)],
                      [SIMD2(0.027,0.035),SIMD2(0.041,0.045),SIMD2(0.025,0.029),SIMD2(0.002,0.004)],beardLight)
        }

        for side: Float in [-1, 1] {
            ellipsoid("Nostril", parent: headRig,
                      center: SIMD3(0.234, -0.024, side * 0.100),
                      size: SIMD3(0.010, 0.006, 0.004), material: nostril, segments: 12)
        }

        // Mandarin drake: layered, thin feather lenses. Every feather
        // follows the head or body bone; no loose parts or painted-on ellipsoids.
        let crown=[Self.material("Deep green crest",0x245b57),Self.material("Copper crown",0xc55336),Self.material("Blue nape",0x235c89)]
        let ruff=[Self.material("Russet neck feather",0xb95328),Self.material("Burnt orange neck feather",0xd98032),Self.material("Golden neck feather",0xeaab54)]
        let wing=[Self.material("Warm golden covert",0xc9a066),Self.material("Ochre covert",0xd9b37a),Self.material("Brown covert",0xb38f59)]
        let flight=[Self.material("Indigo flight feather",0x243b5a),Self.material("Cerulean flight feather",0x356d9f),Self.material("Ivory flight stripe",0xf2e9d1)]
        let sail=Self.material("Mandarin orange sail",0xe89a35)
        let sailLight=Self.material("Sail warm edge",0xf4ba62)
        let sailDark=Self.material("Sail shaded fold",0xb96226)
        for side:Float in [-1,1] {
            // Low overlapping crest comb: copper crown into teal/blue nape.
            for i in 0..<6 {
                let f=Float(i)/5
                feather("Swept crest \(i)",parent:headRig,root:SIMD3(0.045-f*0.105,0.12+f*0.040,side*(0.045+f*0.042)),
                        bend:SIMD3(-0.12-f*0.055,0.18-f*0.008,side*(0.065+f*0.04)),
                        tip:SIMD3(-0.27-f*0.066,0.125-f*0.045,side*(0.035+f*0.062)),
                        outward:SIMD3(0,0.9,side*0.45),width:0.045-f*0.013,depth:0.012,material:crown[i<2 ? 0:i<4 ? 1:2])
            }
            // Short fine orange beard, fanned toward the neck rather than
            // projecting sideways. Staggered bases and tip lengths read as plumage.
            for i in 0..<10 {
                let f=Float(i)/9
                feather("Orange ruff \(i)",parent:headRig,root:SIMD3(0.030-f*0.21,0.005-f*0.028,side*(0.154+0.012*sin(f*Float.pi))),
                        bend:SIMD3(-0.015-f*0.20,-0.105-f*0.047,side*(0.197+0.013*sin(f*Float.pi))),
                        tip:SIMD3(-0.065-f*0.25,-0.285+0.06*f,side*(0.177+0.015*f)),
                        outward:SIMD3(0,0.10,side),width:0.038,depth:0.009,material:ruff[i%3])
            }
            // Long overlapping slate-blue flight feathers toward the tail.
            for i in 0..<6 {
                let f=Float(i)/5
                feather("Layered flight feather \(i)",parent:bodyBone,root:SIMD3(-0.25+f*0.09,0.91+f*0.15,side*(0.48-f*0.065)),
                        bend:SIMD3(-0.64,0.93+f*0.12,side*(0.425-f*0.035)),
                        tip:SIMD3(-1.08+f*0.07,1.015+f*0.085,side*(0.185+f*0.068)),
                        outward:SIMD3(0,0.23,side),width:0.081-f*0.016,depth:0.013,material:flight[i==2 || i==5 ? 2:i%2])
            }
            // Golden side coverts are short, supple and laid in two rows.
            for row in 0..<2 { for i in 0..<7 {
                let f=Float(i)/6,q=Float(row)
                feather("Golden side covert \(row)-\(i)",parent:bodyBone,
                        root:SIMD3(0.23-f*0.48,0.79+q*0.155+f*0.033,side*(0.445+0.078*sin(f*Float.pi)-q*0.026)),
                        bend:SIMD3(0.04-f*0.55,0.82+q*0.17+f*0.04,side*(0.53-0.029*q-0.072*f)),
                        tip:SIMD3(-0.12-f*0.55,0.82+q*0.18+f*0.09,side*(0.49-0.037*q-0.087*f)),
                        outward:SIMD3(0,0.12,side),width:0.071,depth:0.010,material:wing[(i+row)%3])
            }}
            // Distinct Mandarin sail: a broad curved feather which is thin in
            // depth, begins inside the wing, and sweeps upward along the back.
            feather("Sculpted orange sail",parent:bodyBone,root:SIMD3(-0.32,0.90,side*0.42),
                    bend:SIMD3(-0.58,1.17,side*0.48),tip:SIMD3(-0.86,1.40,side*0.25),
                    outward:SIMD3(0,0.27,side),width:0.23,depth:0.020,material:sail)
            feather("Orange sail fold",parent:bodyBone,root:SIMD3(-0.33,0.94,side*0.436),
                    bend:SIMD3(-0.59,1.18,side*0.50),tip:SIMD3(-0.85,1.385,side*0.268),
                    outward:SIMD3(0,0.20,side),width:0.056,depth:0.011,material:sailLight)
            feather("Orange sail lower edge",parent:bodyBone,root:SIMD3(-0.35,0.92,side*0.441),
                    bend:SIMD3(-0.63,1.025,side*0.47),tip:SIMD3(-0.86,1.30,side*0.28),
                    outward:SIMD3(0,0.16,side),width:0.045,depth:0.012,material:sailDark)
        }
        // Each group is rigid in its own animated bone space. Flatten local
        // geometry together to avoid a separate scene node for every feather.
        let individualFeathers=mandarinFeatures
        mandarinFeatures.removeAll(keepingCapacity:true)
        for parent in [headRig,bodyBone] {
            let group=SCNNode()
            for node in individualFeathers where node.parent === parent {
                node.removeFromParentNode();group.addChildNode(node)
            }
            let merged=group.flattenedClone()
            merged.name=parent === headRig ? "Mandarin head plumage" : "Mandarin body plumage"
            merged.isHidden=true;parent.addChildNode(merged);mandarinFeatures.append(merged)
        }
        makeNote()
        for i in 0..<2 {
            let z: Float = i == 0 ? -0.20 : 0.20
            let shinColor = feetOrange
            let upper = SCNCylinder(radius: 0.028, height: 1)
            upper.radialSegmentCount = 12
            upper.firstMaterial = shinColor
            let thigh = SCNNode();let thighMesh=SCNNode(geometry:upper)
            let lower = SCNCylinder(radius: 0.025, height: 1)
            lower.radialSegmentCount = 12
            lower.firstMaterial = shinColor
            let shin = SCNNode();let shinMesh=SCNNode(geometry:lower)
            let foot = makeFoot(material: shinColor)
            thigh.name = "HipBone \(i)";thighMesh.name="Upper leg mesh \(i)"
            shin.name = "KneeBone \(i)";shinMesh.name="Lower leg mesh \(i)"
            foot.name = "AnkleBone \(i)"
            yawRoot.addChildNode(thigh)
            thigh.addChildNode(thighMesh);thigh.addChildNode(shin)
            shin.addChildNode(shinMesh);shin.addChildNode(foot)
            legs.append(Leg(thigh: thigh, shin: shin, thighMesh:thighMesh,shinMesh:shinMesh,foot: foot, z: z,
                            hipX: i == 0 ? -0.07 : 0.06))
        }

        cameraNode.name = "Orthographic stage camera"
        let camera = SCNCamera()
        camera.usesOrthographicProjection = true
        camera.orthographicScale = 1.74
        camera.zNear = 0.05
        camera.zFar = 30
        camera.wantsHDR = false
        cameraNode.camera = camera
        cameraNode.simdPosition = SIMD3(0, 4.70, 5.30)
        world.rootNode.addChildNode(cameraNode)
        cameraNode.look(at: SCNVector3(0.02, 0.79, 0))

        addLight(type: .ambient, intensity: 875, color: Self.color(0xf9fbff))
        let key = addLight(type: .directional, intensity: 365, color: Self.color(0xfffbf5))
        key.simdPosition = SIMD3(-1.8, 8, -3.2)
        key.look(at: SCNVector3(0, 0.8, 0))
        // Actual shadow cast by the animated, skinned mesh onto a transparent catcher.
        key.light?.castsShadow=true
        key.light?.shadowMode = .forward
        key.light?.shadowMapSize=CGSize(width:512,height:512)
        key.light?.shadowRadius=6.0
        key.light?.shadowSampleCount=6
        key.light?.shadowColor=NSColor.black.withAlphaComponent(0.095)
        key.light?.orthographicScale=3.6
        shadowLight=key.light
        let rim = addLight(type: .directional, intensity: 90, color: Self.color(0xf5f8ff))
        rim.simdPosition = SIMD3(-2, 3, -4)
        rim.look(at: SCNVector3(0, 0.9, 0))
    }

    @discardableResult
    private func addLight(type: SCNLight.LightType, intensity: CGFloat, color: NSColor) -> SCNNode {
        let light = SCNLight()
        light.type = type
        light.intensity = intensity
        light.color = color
        light.castsShadow = false
        let node = SCNNode()
        node.light = light
        world.rootNode.addChildNode(node)
        return node
    }

    private func makeFoot(material: SCNMaterial) -> SCNNode {
        // Closed, smooth 3-toed web silhouette, extruded into a rounded foot.
        let p = NSBezierPath()
        p.move(to: CGPoint(x: -0.080, y: -0.059))
        p.curve(to: CGPoint(x: 0.045, y: -0.077),
                controlPoint1: CGPoint(x: -0.043, y: -0.071),
                controlPoint2: CGPoint(x: 0.007, y: -0.065))
        p.curve(to: CGPoint(x: 0.213, y: -0.109),
                controlPoint1: CGPoint(x: 0.12, y: -0.100),
                controlPoint2: CGPoint(x: 0.198, y: -0.126))
        p.curve(to: CGPoint(x: 0.211, y: -0.040),
                controlPoint1: CGPoint(x: 0.255, y: -0.104),
                controlPoint2: CGPoint(x: 0.251, y: -0.061))
        p.curve(to: CGPoint(x: 0.250, y: 0.035),
                controlPoint1: CGPoint(x: 0.227, y: -0.031),
                controlPoint2: CGPoint(x: 0.269, y: 0.000))
        p.curve(to: CGPoint(x: 0.201, y: 0.061),
                controlPoint1: CGPoint(x: 0.248, y: 0.062),
                controlPoint2: CGPoint(x: 0.219, y: 0.055))
        p.curve(to: CGPoint(x: 0.205, y: 0.121),
                controlPoint1: CGPoint(x: 0.246, y: 0.086),
                controlPoint2: CGPoint(x: 0.239, y: 0.119))
        p.curve(to: CGPoint(x: 0.031, y: 0.081),
                controlPoint1: CGPoint(x: 0.157, y: 0.122),
                controlPoint2: CGPoint(x: 0.097, y: 0.078))
        p.curve(to: CGPoint(x: -0.080, y: 0.059),
                controlPoint1: CGPoint(x: -0.015, y: 0.071),
                controlPoint2: CGPoint(x: -0.054, y: 0.074))
        p.curve(to: CGPoint(x: -0.080, y: -0.059),
                controlPoint1: CGPoint(x: -0.105, y: 0.026),
                controlPoint2: CGPoint(x: -0.105, y: -0.031))
        p.close()
        let shape = SCNShape(path: p, extrusionDepth: 0.035)
        shape.chamferRadius = 0.012
        shape.firstMaterial = material
        let foot = SCNNode()
        let web = SCNNode(geometry: shape)
        // SCNShape's path is XY and its extrusion Z; rotate it onto the
        // ground plane so the bill direction is still local +X.
        web.simdEulerAngles.x = -.pi / 2
        foot.addChildNode(web)
        return foot
    }

    private func makeNote() {
        let paperM = Self.material("Note", 0xffe8a5, roughness: 0.88)
        let ink = Self.material("Note marks", 0xc8a360, roughness: 0.9)
        let g = SCNBox(width: 0.235, height: 0.255, length: 0.014, chamferRadius: 0.006)
        g.firstMaterial = paperM
        note.name = "Note carried in bill"
        note.simdPosition = SIMD3(0.405, -0.266, 0)
        let sheet = SCNNode(geometry: g)
        note.addChildNode(sheet)
        for side: Float in [-1, 1] {
            for i in 0..<3 {
                let line = SCNBox(width: i == 2 ? 0.092 : 0.149, height: 0.012,
                                  length: 0.002, chamferRadius: 0.001)
                line.firstMaterial = ink
                let mark = SCNNode(geometry: line)
                mark.simdPosition = SIMD3(-0.012, 0.035 - Float(i) * 0.046, side * 0.008)
                note.addChildNode(mark)
            }
        }
        note.isHidden = true
        headRig.addChildNode(note)
    }

    private func addShadow() {
        let g=SCNPlane(width:8,height:8)
        let m=SCNMaterial()
        m.name="Live mesh shadow catcher"
        m.lightingModel = .shadowOnly
        m.diffuse.contents=NSColor.white
        m.blendMode = .alpha
        m.isDoubleSided=true
        m.writesToDepthBuffer=false
        g.firstMaterial=m
        meshShadow=g
        // One constant material on a plane: no shadow maps, extra lights or
        // geometry projection needed for the lowest-cost visible mode.
        let circle=SCNPlane(width:1.25,height:0.92)
        let radial=NSImage(size:CGSize(width:128,height:128),flipped:false){rect in
            guard let ctx=NSGraphicsContext.current?.cgContext,
                  let gradient=CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:[NSColor.black.withAlphaComponent(0.115).cgColor,NSColor.black.withAlphaComponent(0.075).cgColor,NSColor.clear.cgColor] as CFArray,locations:[0,0.48,1]) else{return false}
            let center=CGPoint(x:rect.midX,y:rect.midY)
            ctx.drawRadialGradient(gradient,startCenter:center,startRadius:0,endCenter:center,endRadius:rect.width/2,options:[])
            return true
        }
        let material=SCNMaterial()
        material.lightingModel = .constant;material.diffuse.contents=radial
        material.blendMode = .alpha;material.isDoubleSided=true;material.writesToDepthBuffer=false
        circle.firstMaterial=material;circleShadow=circle
        shadowNode.geometry=g
        shadowNode.name="Live mesh shadow catcher"
        shadowNode.simdPosition=SIMD3(0,-0.018,0)
        shadowNode.simdEulerAngles.x = -.pi/2
        shadowNode.castsShadow=false
        shadowNode.renderingOrder = -100
        world.rootNode.addChildNode(shadowNode)
    }

    /// Small desktop boombox: actual volume, inset speakers, handle, controls
    /// and subtle animated note sprites in world space. Allocated only on use.
    private func makeBoombox()->SCNNode {
        let root=SCNNode();root.name="Idle boombox"
        let shell=Self.material("Boombox enamel",0x81b8ae)
        let face=Self.material("Ivory speaker surround",0xf1e4c8)
        let charcoal=Self.material("Speaker mesh",0x30363e)
        let ring=Self.material("Rubber trim",0x606c74)
        let chrome=Self.material("Handle",0x627e82)
        let screen=Self.material("Display",0x455d60)
        func part(_ g:SCNGeometry,_ m:SCNMaterial,_ at:SIMD3<Float>)->SCNNode {
            g.firstMaterial=m;let n=SCNNode(geometry:g);n.simdPosition=at;root.addChildNode(n);return n
        }
        _=part(SCNBox(width:0.48,height:0.28,length:0.19,chamferRadius:0.035),shell,SIMD3(0,0.145,0))
        _=part(SCNBox(width:0.44,height:0.235,length:0.023,chamferRadius:0.019),face,SIMD3(0,0.145,0.093))
        for x:Float in [-0.145,0.145] {
            let surround=part(SCNCylinder(radius:0.093,height:0.019),ring,SIMD3(x,0.14,0.108))
            surround.simdEulerAngles.x = .pi/2
            let speaker=part(SCNCylinder(radius:0.077,height:0.012),charcoal,SIMD3(x,0.14,0.12))
            speaker.simdEulerAngles.x = .pi/2
            _=part(SCNSphere(radius:0.025),ring,SIMD3(x,0.14,0.13))
        }
        _=part(SCNBox(width:0.116,height:0.055,length:0.014,chamferRadius:0.008),screen,SIMD3(0,0.205,0.112))
        _=part(SCNBox(width:0.108,height:0.065,length:0.014,chamferRadius:0.008),charcoal,SIMD3(0,0.108,0.112))
        for x:Float in [-0.039,0,0.039] {
            _=part(SCNBox(width:0.023,height:0.014,length:0.035,chamferRadius:0.006),ring,SIMD3(x,0.29,0.045))
        }
        for x:Float in [-0.12,0.12] {
            _=part(SCNBox(width:0.025,height:0.068,length:0.032,chamferRadius:0.010),chrome,SIMD3(x,0.311,-0.027))
        }
        _=part(SCNBox(width:0.265,height:0.028,length:0.038,chamferRadius:0.012),chrome,SIMD3(0,0.350,-0.027))
        let symbols=["♪","♫","♪","♫"]
        for (i,symbol) in symbols.enumerated() {
            let tint=[NSColor(srgbRed:0.34,green:0.80,blue:0.72,alpha:1),NSColor(srgbRed:0.95,green:0.69,blue:0.31,alpha:1)][i%2]
            let art=NSImage(size:CGSize(width:80,height:80),flipped:false){rect in
                let attrs:[NSAttributedString.Key:Any]=[.font:NSFont.systemFont(ofSize:58,weight:.semibold),.foregroundColor:tint]
                let size=(symbol as NSString).size(withAttributes:attrs)
                (symbol as NSString).draw(at:CGPoint(x:(rect.width-size.width)/2,y:(rect.height-size.height)/2),withAttributes:attrs)
                return true
            }
            let g=SCNPlane(width:0.17,height:0.17),m=SCNMaterial()
            m.diffuse.contents=art;m.lightingModel = .constant;m.isDoubleSided=true;m.writesToDepthBuffer=false
            g.firstMaterial=m;let n=SCNNode(geometry:g);n.name="Rising music note"
            n.castsShadow=false;n.constraints=[SCNBillboardConstraint()];n.opacity=0
            n.renderingOrder=12;root.addChildNode(n);boomboxNotes.append(n)
        }
        root.isHidden=true;world.rootNode.addChildNode(root);return root
    }
    func cancelBoombox() {
        boombox?.isHidden=true
        boomboxNotes.forEach{$0.opacity=0}
    }
    private func updateBoombox(active:Bool,progress:CGFloat) {
        guard active else{cancelBoombox();return}
        if boombox==nil {boombox=makeBoombox()}
        guard let box=boombox else{return}
        let t=Float(max(0,min(1,progress)))
        if box.isHidden {boomboxSide=cos(Float(yaw))>=0 ? 1:-1}
        box.isHidden=false
        // Land the prop from the bill, keep it anchored to the floor
        // during the dance, then lift it away through the reverse gesture.
        let ground=SIMD3<Float>(boomboxSide*0.89,0,0.38)
        let contact:SCNVector3=bodyStyle.isRubber ?
            rubberRoot.convertPosition(SCNVector3(0.87,1.15,0.08),to:world.rootNode):
            headRig.convertPosition(SCNVector3(0.24,-0.15,0),to:world.rootNode)
        let hand=SIMD3<Float>(Float(contact.x),max(0.20,Float(contact.y)-0.13),Float(contact.z))
        let blend:Float=t<0.17 ? Self.ease(t/0.17):t>0.83 ? Self.ease((1-t)/0.17):1
        box.simdPosition=hand*(1-blend)+ground*blend
        box.simdPosition.y += 0.10*sin(blend*Float.pi)
        box.simdEulerAngles=SIMD3(0,-0.10*boomboxSide,0.11*(1-blend)*boomboxSide)
        box.opacity=CGFloat(min(1,min(t*20,(1-t)*20)))
        box.simdScale=SIMD3(repeating:0.76+0.24*blend)
        let music=max(0,min(1,(t-0.17)/0.66))
        for (i,n) in boomboxNotes.enumerated() {
            let age=music*4.0-Float(i)*0.25
            let cycle=age-floor(age)
            let envelope=age>=0 && t>0.17 && t<0.83 ? pow(max(0,sin(cycle*Float.pi)),1.2)*min(1,(1-music)*12):0
            n.opacity=CGFloat(0.86*envelope)
            n.simdPosition=SIMD3(0.045*sin(age*2.9+Float(i))+0.10*cycle*Float(i%2==0 ? 1:-1),0.37+0.63*cycle,0.03+0.04*sin(cycle*5+Float(i)))
            n.simdScale=SIMD3(repeating:0.78+0.22*cycle)
        }
    }
    var boomboxFixture:(visible:Bool,noteCount:Int,notesVisible:Int,position:SIMD3<Float>) {
        (boombox?.isHidden == false,boomboxNotes.count,boomboxNotes.filter{$0.opacity>0.02}.count,boombox?.simdPosition ?? .zero)
    }

    private static func segment(_ node: SCNNode, from a: SIMD3<Float>, to b: SIMD3<Float>) {
        let delta = b - a
        let length = max(0.0001, simd_length(delta))
        node.simdPosition = (a + b) * 0.5
        node.simdOrientation = simd_quatf(from: SIMD3<Float>(0, 1, 0), to: delta / length)
        node.simdScale = SIMD3(1, length, 1)
    }

    private static func ease(_ t: Float) -> Float {
        t * t * (3 - 2 * t)
    }

    /// Call from the existing 30Hz pet timer after updating the public state.
    /// Feet alternate between linear backward stance and a raised, rounded
    /// swing, instead of sliding / only rotating at the hip.
    func updateStride(distance:CGFloat,phaseDelta:CGFloat) {
        guard phaseDelta>0.0001,distance>0 else{return}
        let a=screenAnchor(yawRoot,SCNVector3(0,0,0)),b=screenAnchor(yawRoot,SCNVector3(1,0,0))
        let pixelsPerUnit=max(28,hypot(b.x-a.x,b.y-a.y))
        let estimate=Float((distance/phaseDelta)*(2 * .pi)*0.58/(2*pixelsPerUnit))
        desiredStrideHalf=max(0.23,min(0.44,estimate))
    }
    static func canTrack(relative:CGFloat,wasTracking:Bool)->Bool {
        abs(relative) <= (wasTracking ? 2.65 : 2.25)
    }
    func syncPose() {
        let target: CGFloat
        if let heading = screenHeading {
            // Undo the elevated camera’s vertical foreshortening.
            target = atan2(sin(heading) / 0.575, cos(heading))
        } else {
            target = facing < 0 ? .pi + 0.58 : -0.58
        }
        // Idle gaze never steers the body; hysteresis prevents a flip when
        // the pointer crosses the rear arc. Lifting also keeps the body yaw.
        let difference = atan2(sin(target-yaw),cos(target-yaw))
        if !lifted && !sleeping {yaw += difference * 0.078}
        var wanted:CGFloat=0
        if let lookHeading,!walking,!carrying,!lifted,!sleeping,burrow<0.1,idleRoutine==nil {
            let angle=atan2(sin(lookHeading)/0.575,cos(lookHeading))
            let relative=atan2(sin(angle-yaw),cos(angle-yaw))
            trackingHead=Self.canTrack(relative:relative,wasTracking:trackingHead)
            if trackingHead {wanted=relative}
        } else {
            trackingHead=false
            if lifted {
                let direction=liftLookHeading.map{atan2(sin($0)/0.575,cos($0))} ?? -.pi/2
                let relative=atan2(sin(direction-yaw),cos(direction-yaw))
                wanted=max(-2.30,min(2.30,relative))
            }
        }
        // Distribute turns across flexible neck and head so the head doesn't
        // hit its joint limit. The torso stays locked to the last travel yaw.
        let desiredNeck=max(-1.03,min(1.03,wanted*0.43))
        neckTurn+=(desiredNeck-neckTurn)*0.09
        let desiredHead=max(-1.62,min(1.62,wanted-desiredNeck))
        headTurn+=(desiredHead-headTurn)*0.11
        let desiredPitch:CGFloat=trackingHead ? lookElevation : (lifted ? -0.12:0)
        gazePitch+=(desiredPitch-gazePitch)*0.11
        // Conversation poses never fight locomotion, lift, sleep or burrowing.
        let chatSafe = !walking && !carrying && !lifted && !sleeping && burrow<0.05
        danceBlend+=((chatSafe && chatPose == .waitingForInput ? 1:0)-danceBlend)*0.10
        talkBlend+=((chatSafe && chatPose == .speaking ? 1:0)-talkBlend)*0.14
        sleepBlend+=((sleeping ? 1:0)-sleepBlend)*0.065
        thinkBlend+=(((thinking || (chatSafe && chatPose == .generating)) ? 1:0)-thinkBlend)*0.12
        liftBlend+=((lifted ? 1:0)-liftBlend)*0.10
        liftTilt+=(dragTilt-liftTilt)*0.12
        gait += ((walking && !lifted && !sleeping ? 1 : 0) - gait) * 0.12
        strideHalf+=(desiredStrideHalf-strideHalf)*0.12
        eyelid += ((blinking || sleeping ? 0.07 : 1.0) - eyelid) * 0.48
        carryBlend += ((carrying ? 1 : 0) - carryBlend) * 0.24

        // Smooth turning, a slight side-to-side waddle and counter-nod.
        let p = Float(phase)
        let dance=chatSafe ? Float(danceBlend) : 0
        let talk=chatSafe ? Float(talkBlend) : 0
        let motion=(dance>0.001 || talk>0.001) ? GooseChatDance.sample(phase:p):GooseChatDance.zero
        let idleSafe=chatSafe && chatPose == .none && !thinking && honk<0.05
        let routine=idleSafe ? idleRoutine.map {GooseIdleMotion.sample(routine:$0,progress:idleRoutineProgress)} ?? .zero : .zero
        // When a routine is interrupted, ease the spin back by the shortest
        // angular distance, rather than unwinding a whole turn in a flash.
        if idleSafe && idleRoutine != nil {idleYawOffset=CGFloat(routine.turn)}
        else {idleYawOffset=atan2(sin(idleYawOffset),cos(idleYawOffset))*0.82}
        if idleSafe && idleRoutine==0 {
            idleBackRoll=CGFloat(routine.backRoll);idleBackTuck=CGFloat(routine.backTuck)
        }else{
            idleBackRoll*=0.80;idleBackTuck*=0.80
            if abs(idleBackRoll)<0.002 {idleBackRoll=0;idleBackTuck=0}
        }
        let walk = Float(gait)
        let rest=Float(sleepBlend)
        let bob = walk * (0.008 + 0.020 * (1-cos(2*p))*0.5) + (1 - walk) * 0.010 * sin(p * 0.5)
        let sway = walk * 0.016 * sin(p)
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        if !hatEffects.isEmpty {applyHatEffects(at:ProcessInfo.processInfo.systemUptime-hatEffectOrigin)}
        let digging = Float(max(0,min(1,burrow)))
        let calling = Float(max(0,min(1,honk)))
        let tuck = Self.ease(digging)
        // Digging is articulated: bill pecks and alternating feet push dirt,
        // then the normal-sized body sinks beneath the ground plane. On the
        // way back it leads with the head and pulls its feet out of the dirt.
        let burrowTime=Float(max(0,min(1,burrowPhase)))
        let diggingActive=digging>0.001 || burrowTime>0.001
        let localDig=burrowTime<=0.5 ? burrowTime*2:(burrowTime-0.5)*2
        let digEnvelope:Float=diggingActive ? pow(sin(Float.pi*localDig),2):0
        let scratch=digEnvelope*sin(localDig*Float.pi*8)
        let peck=digEnvelope*pow(max(0,sin(localDig*Float.pi*6)),2)
        let emerge=burrowTime>0.5 ? digEnvelope:0
        let dive=burrowTime<=0.5 ? digEnvelope:0
        yawRoot.isHidden=digging>=0.997
        yawRoot.opacity=CGFloat(1-Self.ease(max(0,(digging-0.62)/0.38)))
        let roll=Float(idleBackRoll),backTuck=Float(idleBackTuck)
        let yawRotation=simd_quatf(angle:Float(yaw+idleYawOffset),axis:SIMD3<Float>(0,1,0))
        let backRotation=simd_quatf(angle:roll,axis:SIMD3<Float>(1,0,0))
        let wholeRotation=yawRotation*backRotation
        // Rotate the complete rig (legs included) around its torso, not the ground origin.
        let pivot=SIMD3<Float>(0,bodyStyle.isRubber ? 0.52:0.72*effectiveTorso.y,0)
        let pivotCompensation=pivot-wholeRotation.act(pivot)
        yawRoot.simdPosition=SIMD3(0,-1.28*tuck+Float(liftBlend)*0.23+routine.height,0)+pivotCompensation
        yawRoot.simdScale=SIMD3(repeating:1)
        yawRoot.simdOrientation=wholeRotation
        if abs(shadowLift-liftBlend)>0.025 || digging>0.001 || abs(shadowTuck-tuck)>0.001 {
            shadowLift=liftBlend;shadowTuck=tuck;applyShadowPose(lift:liftBlend,tuck:tuck)
        } else {
            shadowNode.opacity=CGFloat(1-0.85*tuck)*(1-liftBlend*0.28)*(shadowQuality==1 ? CGFloat(shadowStrength):1)
            shadowNode.simdScale=SIMD3(repeating:Float(1+liftBlend*0.18))
            shadowNode.simdPosition=SIMD3(0,-0.018-Float(liftBlend)*0.06,0)
        }
        if bodyStyle.isRubber {
            // A floating toy gently pitches and rolls on water rather than
            // stepping or jumping. The head, eyes and bill remain rigid.
            let swim=p*0.85
            let buoyancy=(0.016+walk*0.015)*sin(swim)
            rubberRoot.simdPosition=SIMD3(0,buoyancy+dance*0.035*motion.bob-rest*0.025,0)
            rubberRoot.simdEulerAngles=SIMD3((0.025+walk*0.055)*sin(swim*0.83)+dance*0.12*motion.sway+routine.roll*0.75,
                                            0,(0.020+walk*0.025)*cos(swim)-0.022*walk+0.05*calling+Float(liftBlend)*0.12*Float(liftTilt)-0.21*dive+0.08*emerge+routine.nod*0.55)
            rubberRoot.simdScale=SIMD3(repeating:1)
            planted=[false,false]
            groundBackspin(roll)
            updateBoombox(active:idleSafe && idleRoutine==5,progress:idleRoutineProgress)
            SCNTransaction.commit();renderFrame();return
        }
        let bodyHeight:Float = bob*(1-tuck)-rest*0.31+rest*0.008*sin(p)+routine.bodyHeight-0.16*dive-0.08*tuck
        let dancingHeight:Float = dance*0.027*motion.bob
        let bodySway:Float = sway*(1-tuck)+dance*0.035*motion.sway
        bodyRig.simdPosition = SIMD3(0, bodyHeight+dancingHeight+effectiveDrop, bodySway)
        let torso=effectiveTorso
        let posedTorso=torso * SIMD3(1+0.035*calling,1-0.035*calling,1+0.025*calling)
        bodyRig.simdScale = SIMD3(repeating:1)
        bodyBone.simdScale = posedTorso
        bodyRig.simdEulerAngles.z = walk * 0.035 * sin(p)+rest*0.015*sin(p)+talk*0.018*motion.nod+routine.lean-0.19*dive+0.08*emerge
        bodyRig.simdEulerAngles.x = walk * 0.037 * sin(p)+dance*0.065*motion.sway+routine.roll+0.045*scratch
        bodyRig.simdEulerAngles.y = dance*0.075*motion.sway
        neckPosePivot.simdEulerAngles.y=Float(neckTurn)*(1-rest)-rest*0.18
        neckPosePivot.simdEulerAngles.x=Float(neckTurn)*0.16*(1-rest)-dance*0.045*motion.sway
        neckPosePivot.simdEulerAngles.z = walk * -0.055 * sin(p + 0.5) - Float(carryBlend) * 0.10 - 0.12*tuck - 0.47*dive - 0.24*peck + 0.18*emerge + routine.neck + 1.52*backTuck + 0.07*calling + Float(gazePitch)*0.35*(1-rest)
        let duckNeck:Float=(currentPlumage==6 ? 0.84:1)*effectiveNeck
        let length=duckNeck+0.105*calling-0.10*tuck+routine.neckReach-0.24*backTuck
        let head=effectiveHead
        let neckPose=GooseNeckGeometry.pose(torso:posedTorso,headScale:head,morphology:duckNeck,length:length,
            rotation:neckPosePivot.simdOrientation,headOffset:SIMD3(0.30-0.37*backTuck,0.80-0.08*backTuck,-0.42*backTuck),rest:rest)
        for i in neckBones.indices {
            neckBones[i].simdPosition=neckPose.neck[i]
            neckBones[i].simdOrientation=neckPose.rotations[i]
            neckBones[i].simdScale=SIMD3(repeating:1)
        }
        headRig.simdPosition=neckPose.head
        headRig.simdScale=SIMD3(repeating:head)
        headRig.simdEulerAngles.y=Float(headTurn)*(1-rest)+Float(thinkBlend)*0.10*sin(p*2.1)+routine.headYaw+0.40*backTuck
        headRig.simdEulerAngles.x=Float(thinkBlend)*0.10*cos(p*1.7)-Float(liftBlend)*0.04-dance*0.060*motion.sway
        let idlePitch:Float = -Float(liftBlend)*0.20 + Float(gazePitch)*0.5 + Float(thinkBlend)*0.15*sin(p*1.4)
        let actionPitch:Float = walk * 0.041 * sin(p + 0.9) + Float(carryBlend) * 0.035 - 0.08*tuck + 0.08*calling
        let chatPitch:Float = (dance*0.052+talk*0.085)*motion.nod
        // Keep the beard clear of the chest when the elder tucks its head.
        // This is a local pose correction; the authored upright silhouette is unchanged.
        if !sageBeard.isHidden {
            let clearance=min(1,max(0.64,(duckNeck-0.50)/0.48))
            let folded=max(rest,backTuck,peck,dive)
            sageBeard.simdScale=SIMD3(1,clearance*(1-0.32*folded),1)
        }
        headRig.simdEulerAngles.z = idlePitch+actionPitch+chatPitch+routine.nod-1.30*backTuck-0.24*peck+0.10*emerge
        // Independent uniform head transform. In sleep use the tucked head
        // orientation in body space; the flexible neck follows the curved
        // pose without compressing the bill, eyes, hats or facial geometry.
        let awakeOrientation=neckPosePivot.simdOrientation*headRig.simdOrientation
        let tucked=simd_quatf(angle:Float.pi-0.16,axis:SIMD3<Float>(0,1,0))
                 * simd_quatf(angle:-0.26,axis:SIMD3<Float>(0,0,1))
        headRig.simdOrientation=simd_slerp(awakeOrientation,tucked,rest)
        for eye in eyes {
            let first = eye.simdScale
            eye.simdScale = SIMD3(first.x, 0.056 * Float(eyelid), first.z)
        }
        mandible.simdEulerAngles.z = -0.15 * Float(carryBlend) - max(0.46 * calling, talk*0.19*motion.jaw)
        note.isHidden = carryBlend < 0.05
        note.simdEulerAngles.z = -0.13 + walk * 0.05 * sin(p)
        note.opacity = carryBlend

        for (index, leg) in legs.enumerated() {
            let qRaw = (p + Float(index) * .pi).truncatingRemainder(dividingBy: 2 * .pi)
            let q = (qRaw < 0 ? qRaw + 2 * .pi : qRaw) / (2 * .pi)
            let stance: Float = 0.58
            let halfStride: Float = strideHalf * walk
            var swingX: Float = 0
            var lift: Float = 0
            var pitch: Float = 0
            planted[index] = q < stance || walk < 0.12
            if q < stance {
                swingX = halfStride * (1 - 2 * q / stance)
            } else {
                let t = (q - stance) / (1 - stance)
                swingX = halfStride * (-1 + 2 * Self.ease(t))
                lift = 0.105 * walk * pow(sin(.pi * t),2)
                pitch = 0.22 * walk * sin(2 * .pi * t)
            }
            // In-place toe taps use the same IK legs, not panel movement.
            let tap=dance*(index==0 ? motion.leftStep : motion.rightStep)
            lift+=tap*0.090
            swingX+=tap*0.075
            pitch-=tap*0.16
            if tap>0.18 {planted[index]=false}
            let idleLift=index==0 ? routine.leftLift:routine.rightLift
            let idleKick=index==0 ? routine.leftKick:routine.rightKick
            let digFoot=max(0,index==0 ? scratch:-scratch)
            lift+=idleLift+0.13*digFoot+0.11*tuck
            swingX+=idleKick-0.14*digFoot-0.07*tuck
            pitch-=0.42*digFoot
            if idleLift>0.01 || diggingActive || routine.height>0.01 {planted[index]=false}
            let ankle = SIMD3<Float>(leg.hipX + swingX-rest*0.14 + Float(liftBlend)*0.10*sin(p+Float(index)*3.14), 0.043 + lift - Float(liftBlend)*0.035, leg.z)
            let hip = bodyBone.simdConvertPosition(SIMD3<Float>(leg.hipX, 0.50, leg.z), to: yawRoot)
            let knee = SIMD3<Float>((hip.x + ankle.x) * 0.5 - 0.065,
                                    (hip.y + ankle.y) * 0.5 + 0.016,
                                    (hip.z + ankle.z) * 0.5)
            // Procedural IK solves joint targets, then applies them to the
            // actual hierarchical hip/knee/ankle bones. Rigid leg meshes
            // follow each bone; the body/neck/head remain skinned.
            let d1=knee-hip,d2=ankle-knee
            let l1=max(0.0001,simd_length(d1)),l2=max(0.0001,simd_length(d2))
            let q1=simd_quatf(from:SIMD3<Float>(0,1,0),to:d1/l1)
            let q2=simd_quatf(from:SIMD3<Float>(0,1,0),to:d2/l2)
            leg.thigh.simdPosition=hip;leg.thigh.simdOrientation=q1
            leg.thighMesh.simdPosition=SIMD3(0,l1/2,0);leg.thighMesh.simdScale=SIMD3(1,l1,1)
            leg.shin.simdPosition=SIMD3(0,l1,0);leg.shin.simdOrientation=simd_inverse(q1)*q2
            leg.shinMesh.simdPosition=SIMD3(0,l2/2,0);leg.shinMesh.simdScale=SIMD3(1,l2,1)
            leg.foot.simdPosition=SIMD3(0,l2,0)
            let footRotation=simd_quatf(angle:pitch+Float(liftBlend)*0.30*sin(p+Float(index)*2.5),axis:SIMD3<Float>(0,0,1))
            leg.foot.simdOrientation=simd_inverse(q2)*footRotation
        }
        if abs(roll)>0.015 {planted=[false,false]}
        groundBackspin(roll)
        updateBoombox(active:idleSafe && idleRoutine==5,progress:idleRoutineProgress)
        SCNTransaction.commit()
        renderFrame()
    }

    /// Keep the back/side in contact with the shadow plane through the roll.
    /// Approximate the sculpted body, head, and feet with their oriented
    /// supports; all transforms come from the posed rig, no GPU readback.
    private func groundBackspin(_ roll:Float){
        guard abs(roll)>0.002 else{return}
        func low(_ node:SCNNode,_ center:SIMD3<Float>,_ radii:SIMD3<Float>)->Float {
            let world=self.world.rootNode
            let c=node.simdConvertPosition(center,to:world)
            let x=node.simdConvertPosition(center+SIMD3(radii.x,0,0),to:world).y-c.y
            let y=node.simdConvertPosition(center+SIMD3(0,radii.y,0),to:world).y-c.y
            let z=node.simdConvertPosition(center+SIMD3(0,0,radii.z),to:world).y-c.y
            return c.y-sqrt(x*x+y*y+z*z)
        }
        var lowest:Float
        if bodyStyle.isRubber {
            lowest=min(low(rubberRoot,SIMD3(-0.15,0.54,0),SIMD3(0.80,0.42,0.54)),low(rubberRoot,SIMD3(0.78,1.42,0),SIMD3(0.33,0.27,0.28)))
        }else{
            lowest=min(low(bodyBone,SIMD3(-0.26,0.76,0),SIMD3(0.77,0.43,0.50)),low(headRig,SIMD3(0.02,0.01,0),SIMD3(0.19,0.17,0.16)))
            lowest=min(lowest,low(headRig,SIMD3(0.32,-0.12,0),SIMD3(0.12,0.06,0.09)))
            for leg in legs {lowest=min(lowest,low(leg.foot,SIMD3(0.12,0,0),SIMD3(0.17,0.035,0.11)))}
        }
        let blend=min(1,abs(roll)/0.32)
        yawRoot.simdPosition.y+=(-lowest+0.013)*blend
    }

    /// SCNView uses AppKit viewport coordinates on macOS (origin bottom
    /// left). Convert through the child view to this wrapper's local
    /// coordinate system. The anchor follows the actual articulated bill,
    /// including turning, honking, and burrowing.
    private func screenAnchor(_ node:SCNNode, _ local:SCNVector3) -> CGPoint {
        // Analytic orthographic projection, no synchronous renderer call.
        // SceneKit projection reads otherwise wait for the GPU's render lock.
        let cameraPoint=node.simdConvertPosition(SIMD3<Float>(Float(local.x),Float(local.y),Float(local.z)),to:cameraNode)
        let pointsPerUnit=bounds.height/(2*CGFloat(cameraNode.camera?.orthographicScale ?? 1.74))
        return CGPoint(x:bounds.midX-renderMargin+CGFloat(cameraPoint.x)*pointsPerUnit,
                       y:bounds.midY-renderMargin+CGFloat(cameraPoint.y)*pointsPerUnit)
    }

    func containsAnimal(_ point:CGPoint)->Bool {
        guard logicalHitBounds.contains(point),burrow<0.1 else{return false}
        let actual=CGPoint(x:point.x+renderMargin,y:point.y+renderMargin)
        let local=rendererView.convert(actual,from:self)
        return rendererView.hitTest(local,options:[.searchMode:SCNHitTestSearchMode.closest.rawValue,.ignoreHiddenNodes:true]).contains { hit in
            var node:SCNNode?=hit.node
            while let n=node {if n===shadowNode{return false};if n===yawRoot{return true};node=n.parent}
            return false
        }
    }
    var waterAnchor:CGPoint {screenAnchor(rubberRoot,SCNVector3(0,0.10,0))}
    var headAnchor:CGPoint {bodyStyle.isRubber ? screenAnchor(rubberRoot,SCNVector3(0.83,1.63,0)):screenAnchor(headRig,SCNVector3(0.03,0.20,0))}

    var beakAnchor: CGPoint {
        bodyStyle.isRubber ? screenAnchor(rubberRoot,SCNVector3(1.47,1.27,0)):screenAnchor(headRig,SCNVector3(0.44,-0.169,0))
    }

    var footAnchors: [CGPoint] {
        guard hasFeet else{return []}
        return legs.map { screenAnchor($0.foot,SCNVector3(0.12,0,0)) }
    }

    // Toe direction in AppKit local screen coordinates, independent of travel.
    // Backward walk deliberately leaves toes facing the bill.
    var footHeadings: [CGFloat] {
        guard hasFeet else{return []}
        return legs.map {
            let heel=screenAnchor($0.foot,SCNVector3(0,0,0))
            let toe=screenAnchor($0.foot,SCNVector3(0.22,0,0))
            return atan2(toe.y-heel.y,toe.x-heel.x)
        }
    }

    var plantedFeet: [Bool] { planted }
    /// Scene-only regression fixture. Inspect the actual posed hierarchy:
    /// head axes must remain orthogonal, uniform and independent of the
    /// requested neck length even during sleep, yaw and honking.
    /// Both live shell meshes must be closed, including the physically
    /// welded rubber UV seam. Also validate normal/UV and skin-source counts
    /// so morphing the tail can never leave a cap behind at its bind pose.
    func tailShellFixture()->Bool {
        guard let bird=bodyRig.childNodes.first(where:{$0.name=="Seamless body-neck-head mesh"}),
              let skin=bird.skinner,let feathered=bird.geometry,
              let rubber=rubberRoot.childNodes.first(where:{$0.name=="Rigid rubber shell"})?.geometry else{return false}
        func closed(_ geometry:SCNGeometry)->Bool {
            guard let vertices=geometry.sources(for:.vertex).first,
                  let normals=geometry.sources(for:.normal).first,
                  let uv=geometry.sources(for:.texcoord).first,
                  vertices.vectorCount==normals.vectorCount,vertices.vectorCount==uv.vectorCount,
                  vertices.componentsPerVector==3,vertices.usesFloatComponents else{return false}
            let count=vertices.vectorCount
            // Quantise positions rather than vertex IDs: cylindrical UVs
            // intentionally duplicate one seam vertex on each rubber ring.
            let ids:[Int]=vertices.data.withUnsafeBytes{data in
                var canonical=[SIMD3<Int32>:Int](),result=[Int]()
                for i in 0..<count {
                    let offset=vertices.dataOffset+i*vertices.dataStride
                    let xyz=(0..<3).map {j -> Double in
                        let at=offset+j*vertices.bytesPerComponent
                        return vertices.bytesPerComponent==8 ? data.loadUnaligned(fromByteOffset:at,as:Double.self):
                            Double(data.loadUnaligned(fromByteOffset:at,as:Float.self))
                    }
                    guard xyz.allSatisfy({$0.isFinite && abs($0)<100}) else{return []}
                    let key=SIMD3<Int32>(Int32((xyz[0]*100000).rounded()),Int32((xyz[1]*100000).rounded()),Int32((xyz[2]*100000).rounded()))
                    if let known=canonical[key]{result.append(known)}
                    else{let added=canonical.count;canonical[key]=added;result.append(added)}
                }
                return result
            }
            guard ids.count==count else{return false}
            var edgeCounts=[SIMD2<Int>:Int](),windings=[SIMD2<Int>:Int]()
            for element in geometry.elements {
                guard element.primitiveType == .triangles else{return false}
                let rawIndices:[Int]=element.data.withUnsafeBytes{data in
                    (0..<element.primitiveCount*3).map{i in
                        let offset=i*element.bytesPerIndex
                        switch element.bytesPerIndex {
                        case 1:return Int(data.loadUnaligned(fromByteOffset:offset,as:UInt8.self))
                        case 2:return Int(data.loadUnaligned(fromByteOffset:offset,as:UInt16.self))
                        default:return Int(data.loadUnaligned(fromByteOffset:offset,as:UInt32.self))
                        }
                    }
                }
                guard rawIndices.allSatisfy({$0<count}) else{return false}
                for i in stride(from:0,to:rawIndices.count,by:3){
                    let a=ids[rawIndices[i]],b=ids[rawIndices[i+1]],c=ids[rawIndices[i+2]]
                    guard a != b,b != c,c != a else{return false}
                    for (start,end) in [(a,b),(b,c),(c,a)] {
                        let key=SIMD2<Int>(min(start,end),max(start,end))
                        edgeCounts[key,default:0]+=1
                        windings[key,default:0]+=start<end ? 1:-1
                    }
                }
            }
            return !edgeCounts.isEmpty && edgeCounts.values.allSatisfy{$0==2} && windings.values.allSatisfy{$0==0}
        }
        guard let count=feathered.sources(for:.vertex).first?.vectorCount,
              skin.boneWeights.vectorCount==count,skin.boneIndices.vectorCount==count else{return false}
        return closed(feathered) && closed(rubber)
    }
    func neckRigFixture()->Bool {
        guard !bodyStyle.isRubber,headRig.parent === bodyRig,neckBones.count==5,
              neckBones.allSatisfy({$0.parent === bodyRig}) else{return false}
        let p=headRig.simdConvertPosition(.zero,to:bodyRig)
        let axes=[SIMD3<Float>(1,0,0),SIMD3<Float>(0,1,0),SIMD3<Float>(0,0,1)].map{
            headRig.simdConvertPosition($0,to:bodyRig)-p
        }
        guard axes.allSatisfy({abs(simd_length($0)-effectiveHead)<0.002}),
              abs(simd_dot(axes[0],axes[1]))<0.002,
              abs(simd_dot(axes[0],axes[2]))<0.002,
              abs(simd_dot(axes[1],axes[2]))<0.002 else{return false}
        let centers=neckBones.map{$0.simdPosition}+[headRig.simdPosition]
        return zip(centers,centers.dropFirst()).allSatisfy{a,b in
            let d=simd_length(b-a)
            return d.isFinite && d>0.015 && d<0.80
        }
    }
    var legHierarchyOK:Bool {legs.count==2 && legs.allSatisfy{$0.shin.parent===$0.thigh && $0.foot.parent===$0.shin}}
    var shadowState:(CGFloat,Float,Float) {(shadowNode.opacity,shadowNode.simdScale.x,shadowNode.simdPosition.z - shadowNode.simdPosition.y)}

    func renderingFixture(outline:Int,antialias:Int,resolution:Int,backing:CGFloat=2,outlineColor:UInt32=0xffffff)->(NSImage,Int,Int,Int)? {
        GooseMetalSurface(scene:world,camera:cameraNode,shadow:shadowNode,frame:bounds)?.fixture(outline:outline,antialias:antialias,resolution:resolution,backing:backing,outlineColor:outlineColor)
    }
    /// Offscreen scene-only snapshot. Does not take a screen capture or read
    /// any desktop content, and therefore needs no permissions.
    func previewImage(size: CGSize = CGSize(width: 720, height: 580)) -> NSImage? {
        if (stickerOutline>0 || renderResolution != 100),bounds.height>0,abs(size.width/size.height-bounds.width/bounds.height)<0.01,
           let (image,_,_,_)=renderingFixture(outline:stickerOutline,antialias:renderAntialias,resolution:renderResolution,backing:size.height/bounds.height,outlineColor:stickerColor) {
            return image
        }
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = world
        renderer.pointOfView = cameraNode
        let image=renderer.snapshot(atTime:0,with:size,antialiasingMode:[SCNAntialiasingMode.none,.multisampling2X,.multisampling4X][renderAntialias])
        guard stickerOutline>0,let tiff=image.tiffRepresentation,let source=CIImage(data:tiff) else{return image}
        var model:CIImage?
        if !shadowNode.isHidden {
            shadowNode.isHidden=true
            let clean=renderer.snapshot(atTime:0,with:size,antialiasingMode:[SCNAntialiasingMode.none,.multisampling2X,.multisampling4X][renderAntialias])
            shadowNode.isHidden=false
            if let data=clean.tiffRepresentation {model=CIImage(data:data)}
        }
        guard let cg=CIContext(mtlDevice:device).createCGImage(GooseSticker.composite(source,model:model,radius:CGFloat(stickerOutline)*size.height/max(1,bounds.height),color:stickerColor),from:source.extent) else{return image}
        return NSImage(cgImage:cg,size:size)
    }
}
