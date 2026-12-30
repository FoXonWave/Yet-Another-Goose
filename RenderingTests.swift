import AppKit
import Metal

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
        if ProcessInfo.processInfo.environment["GOOSE_HAT_ASSET_DIR"] != nil {
            check(GooseHatMeshLibrary.directionalFixtureChecks(),"Blender directional features face bill; independent bunny ears")
        }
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
        let sizes=GooseBodyStyle.allCases.filter{!$0.isRubber}
        check(sizes.count==5 && zip(sizes.dropFirst(),sizes).allSatisfy{$0.0.factor>$0.1.factor},"Five unique ascending sizes")
        check(sizes.first!.head>sizes.last!.head && sizes.first!.neck<sizes.last!.neck && sizes.last!.torso.z>sizes.first!.torso.z,"Real proportion changes by age and build")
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
        goose.setBodyStyle(.adult);check(goose.hasFeet && goose.footAnchors.count==2,"Restoring goose returns articulated feet")
        check(GooseIdleMotion.fixtureChecks(),"Backspin timeline must finish two rotations and push while inverted")
        goose.walking=false;goose.phase=0;goose.lookHeading=nil;goose.idleRoutine=0;goose.idleRoutineProgress=0.5
        goose.syncPose()
        check(goose.uprightVectorY < -0.99 && goose.plantedFeet.allSatisfy{!$0},"Backspin rotates the complete rig onto the back")
        goose.idleRoutineProgress=1;goose.syncPose();goose.idleRoutine=nil
        check(goose.uprightVectorY > 0.99,"Backspin recovers upright")
        check(GooseHat.allCases.count==54 && GooseHat.make(.none)==nil,"Fifty-three accessories and no-hat default")
        for hat in GooseHat.allCases {
            goose.setHat(hat)
            check(goose.hatMountValid && goose.hasHat == (hat != .none),"Hat mount/removal: \(hat.title)")
            check(goose.renderingFixture(outline:3,antialias:2,resolution:70) != nil,"Hat render: \(hat.title)")
        }
        goose.setHat(.teemo)
        for style in GooseBodyStyle.allCases {
            goose.setBodyStyle(style)
            check(goose.hatMountValid && goose.hasHat,"Accessory follows each size and the rigid duck")
            check(goose.renderingFixture(outline:12,antialias:2,resolution:70) != nil,"Accessory render on body style: \(style.title)")
        }
        goose.setHat(.none);check(!goose.hasHat && goose.hatMountValid,"Removing hat leaves no model node")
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
        goose.setBodyStyle(.adult);check(goose.rubberColorIndex==12 && goose.rubberPattern == .camo,"Rubber appearance survives switching to goose")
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
