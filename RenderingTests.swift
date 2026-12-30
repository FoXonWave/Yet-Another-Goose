import AppKit
import Metal
import AVFoundation

/// Native scene-only fixture: no window or desktop capture, no saved user settings.
/// Compile with GooseHats.swift and Goose3D.swift and run on a Mac with a Metal GPU.
@main struct RenderingTests {
    @MainActor static func main() {
        _ = NSApplication.shared
        if CommandLine.arguments.contains("--live-window") { liveWindow();return }
        let goose = Goose3DView(frame: CGRect(x: 0, y: 0, width: 194, height: 156))
        guard let gpu = MTLCreateSystemDefaultDevice() else { fatalError("A Metal device is required") }
        var checked = 0
        func check(_ condition: @autoclosure () -> Bool, _ message: String) {
            guard condition() else { fatalError(message) }
            checked += 1
        }
        if CommandLine.arguments.contains("--tail-only") {
            func render(_ profile:String,save:Bool=false) {
                // View the exposed tail from behind and slightly to one
                // side, so an unsealed end would be visible on a dark duck.
                goose.screenHeading=CGFloat.pi/2
                for _ in 0..<55{goose.syncPose()}
                check(goose.tailShellFixture(),"Closed tail/face mesh: \(profile)")
                guard let (image,_,_,_)=goose.renderingFixture(outline:0,antialias:2,resolution:100,backing:save ? 2:1) else{
                    fatalError("Rear tail native render: \(profile)")
                }
                check(image.tiffRepresentation != nil,"Tail image: \(profile)")
                if save,let tiff=image.tiffRepresentation,let b=NSBitmapImageRep(data:tiff),
                   let png=b.representation(using:.png,properties:[:]){
                    try? png.write(to:URL(fileURLWithPath:"/tmp/goose-tail-qa-\(profile).png"))
                }
            }
            func canvas() {
                goose.configureSafeCanvas(logicalFrame:CGRect(x:0,y:0,width:194*goose.effectiveFactor,height:156*goose.effectiveFactor))
            }
            goose.setPlumage(index:5);goose.setHat(.none)
            for style in GooseBodyStyle.livingPresets where style != .custom {
                goose.setBodyStyle(style);canvas();render("style-\(style.rawValue)",save:style == .giant)
            }
            goose.setBodyStyle(.custom)
            for size in 0...9 {
                goose.setCustomBody(GooseCustomBody(size:size,age:size,plumpness:size,neck:9-size))
                canvas();render("custom-\(size)")
                check(goose.neckRigFixture(),"Capped skinned mesh retains neck rig")
            }
            goose.setPlumage(index:6);canvas();render("mandarin",save:true)
            goose.setBodyStyle(.rubber);goose.setRubberColor(2)
            for size in 0...9 {
                goose.setRubberSize(size);canvas();render("rubber-\(size)",save:size==9)
            }
            print("TAIL_SHELL_OK \(checked) checks")
            return
        }
        check(goose.tailShellFixture(),"Feathered and rubber shells watertight, UV seam welded and cap weights present")
        if CommandLine.arguments.contains("--neck-only") {
            goose.setBodyStyle(.custom);goose.screenHeading=CGFloat.pi/5;goose.setPlumage(index:0)
            goose.setHat(.none)
            for length in 0...9 {
                for (age,weight) in [(0,0),(4,4),(9,9)] {
                    goose.setCustomBody(GooseCustomBody(size:4,age:age,plumpness:weight,neck:length))
                    let identity="age=\(age),plumpness=\(weight),neck=\(length)"
                    goose.sleeping=false;goose.walking=false;goose.honk=0;goose.lookHeading=nil
                    goose.lifted=false;goose.carrying=false;goose.burrow=0;goose.idleRoutine=nil
                    for _ in 0..<50{goose.syncPose()}
                    check(goose.neckRigFixture(),"Standing head \(identity)")
                    goose.sleeping=true
                    for _ in 0..<55 {
                        goose.syncPose()
                        check(goose.neckRigFixture(),"Sleep transition \(identity)")
                    }
                    if length==0 || length==9 {
                        check(goose.renderingFixture(outline:0,antialias:1,resolution:100,backing:1) != nil,"Sleep native render \(identity)")
                    }
                    goose.sleeping=false
                    for _ in 0..<55 {
                        goose.syncPose();check(goose.neckRigFixture(),"Wake transition \(identity)")
                    }
                    goose.honk=1;goose.lookHeading=CGFloat.pi*0.68
                    for _ in 0..<32{
                        goose.syncPose();check(goose.neckRigFixture(),"Honk and gaze \(identity)")
                    }
                    goose.honk=0;goose.lookHeading=nil;goose.lifted=true;goose.liftLookHeading = -.pi/2
                    for _ in 0..<24{goose.syncPose()}
                    check(goose.neckRigFixture(),"Lift \(identity)")
                    goose.lifted=false;goose.liftLookHeading=nil;goose.carrying=true;goose.walking=true
                    for k in 0..<30{goose.phase=CGFloat(k)*0.12;goose.syncPose()}
                    check(goose.neckRigFixture(),"Walk carrying \(identity)")
                    goose.carrying=false;goose.walking=false
                }
            }
            print("NECK_RIG_OK \(checked) checks")
            return
        }
        if ProcessInfo.processInfo.environment["GOOSE_HAT_ASSET_DIR"] != nil && !CommandLine.arguments.contains("--hatfx-only") && !CommandLine.arguments.contains("--boombox-only") {
            check(GooseHatMeshLibrary.directionalFixtureChecks(),"Blender directional features face bill; independent bunny ears")
        }
        func checkHatEffects() {
            goose.setHat(.halo)
            let haloBase=goose.hatEffectFixture(at:0),haloPeak=goose.hatEffectFixture(at:1.25),haloTrough=goose.hatEffectFixture(at:3.75)
            check(haloBase.positions.count==1 && !haloBase.castsShadow && haloPeak.offset>0.01 && haloTrough.offset < -0.01 && abs(haloPeak.offset)<0.025 && abs(haloTrough.offset)<0.025,"Gentle halo bob and non-shadow-casting glow")
            check(haloPeak.opacities.first! > haloBase.opacities.first! && haloPeak.opacities.first!<0.75 && goose.hatMountValid,"Subtle halo pulse anchored to head")
            goose.setHat(.crown)
            let crownBase=goose.hatEffectFixture(at:0),crownNext=goose.hatEffectFixture(at:1.25)
            check(crownBase.positions.count==2 && !crownBase.castsShadow && crownBase.positions != crownNext.positions && crownBase.opacities != crownNext.opacities && crownNext.opacities.allSatisfy{$0<=0.18} && crownNext.offset==0,"Subtle moving glints on mounted crown")
            goose.setHat(.none);check(!goose.hasHat && goose.hatMountValid && goose.hatEffectFixture(at:1).positions.isEmpty,"Removing hat leaves no model node or effects")
        }
        if CommandLine.arguments.contains("--hatfx-only") {
            goose.setBodyStyle(.adult)
            goose.configureSafeCanvas(logicalFrame:CGRect(x:0,y:0,width:194,height:156))
            checkHatEffects()
            for hat in [GooseHat.halo,.crown] {
                goose.setHat(hat)
                check(goose.renderingFixture(outline:12,antialias:2,resolution:150,backing:2) != nil,"Native render with effect \(hat.title)")
            }
            print("HAT_EFFECTS_OK: \(checked) checks")
            return
        }
        func checkBoombox() {
            check(GooseIdleMotion.fixtureChecks(),"Six idle routines include bounded placement and dance")
            guard let player=try? AVAudioPlayer(data:GooseIdleMusic.track) else{fatalError("Original WAV cannot be decoded")}
            check(abs(player.duration-GooseIdleMusic.duration)<0.02,"Original generated WAV has expected duration")
            goose.configureSafeCanvas(logicalFrame:CGRect(x:0,y:0,width:194,height:156))
            goose.screenHeading=0;goose.walking=false;goose.sleeping=false;goose.idleRoutine=5
            for style in [GooseBodyStyle.tiny,.adult,.giant,.rubber] {
                goose.setBodyStyle(style)
                goose.idleRoutineProgress=0.10;goose.syncPose()
                let placing=goose.boomboxFixture
                goose.idleRoutineProgress=0.36;goose.syncPose()
                let dancing=goose.boomboxFixture
                check(placing.visible && dancing.visible && dancing.noteCount==4 && dancing.notesVisible>0 && placing.position != dancing.position,"Placement, notes and dance on \(style.title)")
                guard let (image,_,_,_)=goose.renderingFixture(outline:8,antialias:2,resolution:100,backing:1),
                      let tiff=image.tiffRepresentation,let rep=NSBitmapImageRep(data:tiff) else{fatalError("Boombox native render")}
                let w=rep.pixelsWide,h=rep.pixelsHigh
                var clipped=false
                for x in 0..<w {for y in [0,h-1] {if (rep.colorAt(x:x,y:y)?.alphaComponent ?? 0)>0.025 {clipped=true}}}
                for y in 0..<h {for x in [0,w-1] {if (rep.colorAt(x:x,y:y)?.alphaComponent ?? 0)>0.025 {clipped=true}}}
                check(!clipped,"Boombox render fits safe canvas on \(style.title)")
            }
            goose.sleeping=true;goose.syncPose()
            check(!goose.boomboxFixture.visible && goose.boomboxFixture.notesVisible==0,"Sleeping cancels prop and notes")
            goose.sleeping=false;goose.idleRoutine=nil;goose.syncPose()
            check(!goose.boomboxFixture.visible,"Transition to ordinary animation leaves no prop")
        }
        if CommandLine.arguments.contains("--boombox-only") {
            checkBoombox();print("BOOMBOX_TESTS_OK: \(checked) checks");return
        }
        // Test each quality and the actual alpha of rendered shadows.
        let shadowGoose=Goose3DView(frame:CGRect(x:0,y:0,width:194,height:156))
        shadowGoose.configureSafeCanvas(logicalFrame:CGRect(x:0,y:0,width:194,height:156))
        func shadowPixels(_ outline:Int)->(Int,Int,Double) {
            guard let (image,_,_,_)=shadowGoose.renderingFixture(outline:outline,antialias:2,resolution:100,backing:2,outlineColor:0x17dfff),
                  let tiff=image.tiffRepresentation,let rep=NSBitmapImageRep(data:tiff) else{fatalError("Shadow render failed")}
            var faint=0,cyan=0;var alphaSum=0.0
            for y in 0..<rep.pixelsHigh {for x in 0..<rep.pixelsWide {
                if let p=rep.colorAt(x:x,y:y) {
                    if p.alphaComponent>0.012 && p.alphaComponent<0.22 && max(p.redComponent,p.greenComponent,p.blueComponent)<0.2 {faint+=1;alphaSum+=Double(p.alphaComponent)}
                    if p.alphaComponent>0.8 && p.redComponent<0.38 && p.greenComponent>0.6 && p.blueComponent>0.7 {cyan+=1}
                }
            }}
            return (faint,cyan,alphaSum)
        }
        shadowGoose.configureShadow(quality:0,strength:1)
        let off=shadowPixels(0),bareStroke=shadowPixels(8).1
        for quality in 1...4 {
            shadowGoose.configureShadow(quality:quality,strength:1)
            let state=shadowGoose.shadowFixture
            check(state.quality==quality && state.visible && state.castsMesh==(quality>=2),"Shadow quality mode \(quality)")
            let on=shadowPixels(0),stroke=shadowPixels(8)
            print("Shadow \(quality): faint \(on.0), outline \(stroke.1), no shadow outline \(bareStroke)")
            check(on.0>off.0+10,"Rendered shadow is visible in quality \(quality)")
            check(abs(stroke.1-bareStroke)<max(60,bareStroke/15),"Shadow does not enter outline in mode \(quality)")
            shadowGoose.configureShadow(quality:quality,strength:0.5)
            let half=shadowPixels(0)
            check(half.2<on.2 && half.2>off.2,"Intermediate shadow strength affects rendered alpha in mode \(quality)")
            shadowGoose.configureShadow(quality:quality,strength:0)
            check(!shadowGoose.shadowFixture.visible && !shadowGoose.shadowFixture.castsMesh,"Zero strength disables shadow")
        }
        shadowGoose.configureShadow(quality:4,strength:1)
        if CommandLine.arguments.contains("--shadow-only") {print("SHADOW_TESTS_OK: \(checked) checks");return}
        goose.setPlumage(index: 5)
        for aa in 0...2 {
            for percent in [50, 70, 100, 120, 150] {
                guard let (image, width, height, samples) = goose.renderingFixture(outline: 6, antialias: aa, resolution: percent) else {
                    fatalError("Metal render failed at \(percent)% / MSAA \(aa)")
                }
                let scale = CGFloat(percent) / 100
                let requested = [1, 2, 4][aa]
                check(width == Int((388 * scale).rounded()) && height == Int((312 * scale).rounded()), "Render target did not scale")
                check(samples == (gpu.supportsTextureSampleCount(requested) ? requested : 1), "MSAA sample count mismatch")
                check(image.size == goose.bounds.size, "Changing resolution changed the logical size")
            }
        }
        func opaquePixels(_ outline: Int) -> Int {
            guard let (image, _, _, _) = goose.renderingFixture(outline: outline, antialias: 2, resolution: 100),
                  let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { fatalError("No silhouette test image") }
            var count = 0
            for y in 0..<rep.pixelsHigh { for x in 0..<rep.pixelsWide {
                if let pixel = rep.colorAt(x: x, y: y), pixel.alphaComponent > 0.8 { count += 1 }
            }}
            return count
        }
        // Explicitly cover non-Retina and Retina backing sizes and arbitrary
        // color at the final compositing step. These are real Metal buffers.
        for backing:CGFloat in [1,2] {for percent in [50,100,150] {
            for aa in 0...2 {
                guard let (image,w,h,_)=goose.renderingFixture(outline:5,antialias:aa,resolution:percent,backing:backing,outlineColor:0x23e0ff),
                      let tiff=image.tiffRepresentation,let rep=NSBitmapImageRep(data:tiff) else{fatalError("Colored outline fixture")}
                check(w==Int((194*backing*CGFloat(percent)/100).rounded()) && h==Int((156*backing*CGFloat(percent)/100).rounded()),"Real scene resolution at \(backing)×")
                check(rep.pixelsWide==Int(194*backing) && rep.pixelsHigh==Int(156*backing),"Final output matches 1× or 2× screen pixels")
                var cyan=0
                for y in 0..<rep.pixelsHigh {for x in 0..<rep.pixelsWide {
                    if let p=rep.colorAt(x:x,y:y),p.alphaComponent>0.8,p.blueComponent>0.70,p.greenComponent>0.60,p.redComponent<0.38 {cyan+=1}
                }}
                check(cyan>50,"Custom cyan color missing at \(backing)× / \(percent)% / AA \(aa)")
            }
        }}
        let bare = opaquePixels(0), thin = opaquePixels(3), thick = opaquePixels(12)
        check(bare > 0 && thin > bare && thick > thin, "White outline must expand the silhouette monotonically")
        check(Goose3DView.plumageNames.count == 7, "Expected seven stable plumage variants")
        goose.setPlumage(index: 6)
        check(goose.renderingFixture(outline: 6, antialias: 2, resolution: 70) != nil, "Mandarin duck render failed")
        let sizes=GooseBodyStyle.livingPresets.filter{$0 != .custom}
        check(sizes.count==7 && zip(sizes.dropFirst(),sizes).allSatisfy{$0.0.factor>$0.1.factor},"Seven unique ascending sizes")
        check(sizes.first!.head>sizes.last!.head && sizes.first!.neck<sizes.last!.neck && sizes.last!.torso.z>sizes.first!.torso.z,"Real proportion changes by age and build")
        let smallest=GooseCustomBody(size:0,age:0,plumpness:0,neck:0)
        let biggest=GooseCustomBody(size:9,age:9,plumpness:9,neck:9)
        check(smallest.factor<biggest.factor && smallest.torso.z<biggest.torso.z && smallest.neckScale<biggest.neckScale && biggest.isSage && !smallest.isSage,"Independent custom morphology bounds")
        goose.setCustomBody(biggest);goose.setBodyStyle(.custom)
        check(goose.renderingFixture(outline:3,antialias:2,resolution:100) != nil,"Custom sage native rendering")
        goose.setCustomBody(.standard)
        for style in GooseBodyStyle.allCases {
            goose.setBodyStyle(style)
            check(goose.renderingFixture(outline:3,antialias:2,resolution:70) != nil,"Shape render failed: \(style.title)")
            check(goose.hasFeet == !style.isRubber && goose.footAnchors.count==(style.isRubber ? 0:2),"Foot visibility must match shape")
        }
        goose.setBodyStyle(.rubber);goose.screenHeading=0;goose.phase=0
        goose.walking=false;goose.honk=0;goose.lookHeading=nil
        for _ in 0..<150 {goose.syncPose()}
        let fixed=goose.beakAnchor
        goose.lookHeading=CGFloat.pi/2;goose.lookElevation=0.35
        for _ in 0..<60 {goose.syncPose()}
        check(hypot(goose.beakAnchor.x-fixed.x,goose.beakAnchor.y-fixed.y)<0.2,"Rigid duck bill must not follow cursor independently")
        goose.walking=true;goose.phase=2;goose.syncPose()
        check(goose.plantedFeet.allSatisfy{!$0} && goose.footHeadings.isEmpty,"Rubber duck must never stamp footprints")
        // A separate canvas makes this exercise actual size-dependent
        // projection, not merely the stored scale value.
        let toy=Goose3DView(frame:CGRect(x:0,y:0,width:194,height:156))
        toy.setBodyStyle(.rubber);toy.setHat(.santa);toy.screenHeading=0
        var spans:[CGFloat]=[]
        for level in [0,4,9] {
            toy.setRubberSize(level)
            let scale=GooseRubberSize.factor(level)
            toy.configureSafeCanvas(logicalFrame:CGRect(x:0,y:0,width:194*scale,height:156*scale))
            for _ in 0..<85{toy.syncPose()}
            let a=toy.beakAnchor,b=toy.headAnchor
            spans.append(hypot(a.x-b.x,a.y-b.y))
            check(toy.effectiveFactor==scale && !toy.hasFeet && toy.hatMountValid,"Rubber size preserves rigid model and hat mounting")
            check(toy.renderingFixture(outline:3,antialias:2,resolution:100,backing:1) != nil,"Rubber size renders at native scale")
        }
        check(spans[0]>0 && abs(spans[1]/spans[0]-2.5)<0.05 && abs(spans[2]/spans[0]-4.375)<0.08,"Rubber scale changes real screen projection without deforming the body")
        toy.setBodyStyle(.adult);check(toy.effectiveFactor==1 && toy.hasFeet,"Rubber size does not change the living goose")
        toy.setBodyStyle(.rubber);check(toy.rubberSize==9 && !toy.hasFeet,"Returning to rubber restores the independent size")
        goose.setBodyStyle(.adult);check(goose.hasFeet && goose.footAnchors.count==2,"Restoring goose returns articulated feet")
        check(GooseIdleMotion.fixtureChecks(),"Backspin timeline must finish two rotations and push while inverted")
        goose.walking=false;goose.phase=0;goose.lookHeading=nil;goose.idleRoutine=0;goose.idleRoutineProgress=0.5
        goose.syncPose()
        check(goose.uprightVectorY < -0.99 && goose.plantedFeet.allSatisfy{!$0},"Backspin rotates the complete rig onto the back")
        goose.idleRoutineProgress=1;goose.syncPose();goose.idleRoutine=nil
        check(goose.uprightVectorY > 0.99,"Backspin recovers upright")
        check(GooseHat.allCases.count==55 && GooseHat.make(.none)==nil,"Fifty-four accessories and no-hat default")
        for hat in GooseHat.allCases {
            goose.setHat(hat)
            check(goose.hatMountValid && goose.hasHat == (hat != .none),"Hat mount/removal: \(hat.title)")
            check(goose.renderingFixture(outline:3,antialias:2,resolution:70) != nil,"Hat render: \(hat.title)")
        }
        goose.setHat(.mallardHelmet);goose.honk=1;goose.syncPose()
        check(goose.mallardBillMaskActive && goose.hatMountValid,"Full mallard helmet masks the original bill even during honks")
        goose.honk=0;goose.setHat(.none)
        check(!goose.mallardBillMaskActive,"Removing helmet restores the original bill")
        goose.setHat(.teemo)
        for style in GooseBodyStyle.allCases {
            goose.setBodyStyle(style)
            check(goose.hatMountValid && goose.hasHat,"Accessory follows each size and the rigid duck")
            check(goose.renderingFixture(outline:12,antialias:2,resolution:70) != nil,"Accessory render on body style: \(style.title)")
        }
        checkHatEffects()
        // Exact logical anchors are invariant across the padded canvas.
        goose.setBodyStyle(.adult);goose.setPlumage(index:0);goose.setHat(.none)
        goose.idleRoutine=nil;goose.lookHeading=nil;goose.walking=false;goose.lifted=false;goose.screenHeading=0
        for _ in 0..<100 {goose.syncPose()}
        let originalHead=goose.headAnchor,originalBill=goose.beakAnchor
        goose.configureSafeCanvas(logicalFrame:CGRect(x:0,y:0,width:194,height:156))
        check(hypot(goose.headAnchor.x-originalHead.x,goose.headAnchor.y-originalHead.y)<0.01 && hypot(goose.beakAnchor.x-originalBill.x,goose.beakAnchor.y-originalBill.y)<0.01,"Overscan must preserve projected model scale and logical anchors")
        check(goose.logicalHitBounds.minX == -goose.renderMargin && goose.logicalHitBounds.width==194+2*goose.renderMargin,"Safe canvas exposes transparent margins in logical coordinates")
        // The real offscreen Metal pass, max outline, all hats and styles.
        // Inspect the full border, including low-alpha shadow pixels.
        func fits(_ image:NSImage)->Bool {
            guard let tiff=image.tiffRepresentation,let rep=NSBitmapImageRep(data:tiff) else{return false}
            let w=rep.pixelsWide,h=rep.pixelsHigh
            for x in 0..<w {for y in [0,1,h-2,h-1] {
                if (rep.colorAt(x:x,y:y)?.alphaComponent ?? 0)>0.025{return false}
            }}
            for y in 0..<h {for x in [0,1,w-2,w-1] {
                if (rep.colorAt(x:x,y:y)?.alphaComponent ?? 0)>0.025{return false}
            }}
            return true
        }
        for style in GooseBodyStyle.allCases {
            goose.setBodyStyle(style)
            goose.configureSafeCanvas(logicalFrame:CGRect(x:0,y:0,width:194*style.factor,height:156*style.factor))
            goose.setPlumage(index:6)
            for hat in GooseHat.allCases {
                goose.setHat(hat)
                for heading in [CGFloat(0),.pi/2,.pi,-.pi/2] {
                    goose.screenHeading=heading;goose.walking=true;goose.phase=1.3
                    for _ in 0..<65 {goose.syncPose()}
                    guard let (image,_,_,_)=goose.renderingFixture(outline:12,antialias:1,resolution:100,backing:1) else {fatalError("Safe canvas missing")}
                    check(fits(image),"Safe canvas clipped: \(style.title) / \(hat.title) / heading \(heading)")
                }
            }
            // Tallest hats with lift and gaze animation, not just neutral pose.
            for hat in [GooseHat.wizard,.trafficCone,.chef,.tfSoldier,.santa] {
                goose.setHat(hat);goose.screenHeading = .pi/2;goose.walking=false;goose.lifted=true;goose.dragTilt=0.3;goose.liftLookHeading = .pi/2
                for _ in 0..<65{goose.syncPose()}
                guard let (image,_,_,_)=goose.renderingFixture(outline:12,antialias:1,resolution:100,backing:1) else{fatalError("Lifted render missing")}
                check(fits(image),"Lifted safe canvas clipped: \(style.title) / \(hat.title)")
                goose.lifted=false;goose.dragTilt=0;goose.liftLookHeading=nil
                for _ in 0..<65{goose.syncPose()}
            }
        }
        goose.setBodyStyle(.rubber);goose.setHat(.none)
        check(Goose3DView.rubberColors.count==12 && Set(Goose3DView.rubberColors).count==12,"Twelve unique rubber colors")
        for pattern in RubberPattern.allCases {
            goose.setRubberAppearance(index:12,custom:0x68c0df,pattern:pattern,patternColors:[0x263d58,0xf1f0f1,0x819db9])
            check(goose.rubberColorIndex==12 && goose.rubberPattern==pattern && goose.rubberCustomColor==0x68c0df,"Custom color and independent retained pattern")
            if pattern != .none {check(Goose3DView.rubberPatternTexture(base:0x68c0df,pattern:pattern,colors:[0x263d58,0xf1f0f1,0x819db9]) != nil,"Pattern texture \(pattern.title)")}
            check(goose.renderingFixture(outline:6,antialias:2,resolution:150,backing:1) != nil,"Rubber custom pattern native render \(pattern.title)")
        }
        goose.setBodyStyle(.adult);check(goose.rubberColorIndex==12 && goose.rubberPattern == .speckles,"Rubber appearance survives switching to goose")
        goose.setBodyStyle(.rubber)
        for base in Goose3DView.rubberColors.indices {
            goose.setRubberAppearance(index:base,custom:0x68c0df,pattern:.camo,patternColors:[0x123456,0x987654,0xaabbcc],customPatternColors:true)
            check(goose.rubberColorIndex==base && goose.rubberEffectivePatternColors==[0x123456,0x987654,0xaabbcc],"Custom pattern palette independent of preset base \(base)")
        }
        checkBoombox()
        print("RENDERING_TESTS_OK: \(checked) checks")
    }
    /// Live CAMetalLayer regression: unlike texture readback, this exercises
    /// the actual AppKit compositor. Run with --live-window and inspect only
    /// the fixture window (or screencapture -l with the printed window ID).
    @MainActor static func liveWindow() {
        let app=NSApplication.shared
        app.setActivationPolicy(.accessory)
        let window=NSWindow(contentRect:CGRect(x:80,y:80,width:800,height:260),styleMask:[.titled,.closable],backing:.buffered,defer:false)
        window.title="Goose live render orientation fixture"
        window.backgroundColor=NSColor(srgbRed:0.24,green:0.27,blue:0.31,alpha:1)
        let root=NSView(frame:CGRect(x:0,y:0,width:800,height:260));root.wantsLayer=true;window.contentView=root
        var birds=[Goose3DView]()
        for (i,pair) in [(0,100),(6,100),(0,70),(6,150)].enumerated() {
            let bird=Goose3DView(frame:CGRect(x:CGFloat(i)*200+3,y:30,width:194,height:156))
            bird.setPlumage(index:6);root.addSubview(bird);bird.configureRendering(outline:pair.0,antialias:1,resolution:pair.1)
            let label=NSTextField(labelWithString:"\(pair.0)px / \(pair.1)%")
            label.frame=CGRect(x:CGFloat(i)*200+25,y:202,width:160,height:20);label.alignment = .center;label.textColor = .white;root.addSubview(label)
            birds.append(bird)
        }
        window.orderFrontRegardless()
        print("GOOSE_LIVE_WINDOW_ID: \(window.windowNumber)");fflush(stdout)
        var ticks=0
        let timer=Timer.scheduledTimer(withTimeInterval:0.05,repeats:true){_ in
            MainActor.assumeIsolated {
                birds.forEach{$0.syncPose()}
                ticks+=1
                if ticks>300 || !window.isVisible {app.stop(nil)}
            }
        }
        app.run();timer.invalidate();window.orderOut(nil)
    }
}
