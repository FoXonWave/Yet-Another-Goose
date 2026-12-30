import AppKit
import Metal

/// Native scene-only fixture: no window or desktop capture, no saved user settings.
/// Compile with GooseHats.swift and Goose3D.swift and run on a Mac with a Metal GPU.
@main struct RenderingTests {
    @MainActor static func main() {
        _ = NSApplication.shared
        let goose = Goose3DView(frame: CGRect(x: 0, y: 0, width: 194, height: 156))
        guard let gpu = MTLCreateSystemDefaultDevice() else { fatalError("A Metal device is required") }
        var checked = 0
        func check(_ condition: @autoclosure () -> Bool, _ message: String) {
            guard condition() else { fatalError(message) }
            checked += 1
        }
        goose.setPlumage(index: 5)
        for aa in 0...2 {
            for percent in [50, 70, 100] {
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
        check(GooseHat.allCases.count==21 && GooseHat.make(.none)==nil,"Twenty accessories and no-hat default")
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
        print("RENDERING_TESTS_OK: \(checked) checks")
    }
}
