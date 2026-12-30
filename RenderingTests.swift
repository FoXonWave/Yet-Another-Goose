import AppKit
import Metal

/// Native scene-only fixture: no window or desktop capture, no saved user settings.
/// Compile with Goose3D.swift and run on a Mac with a Metal GPU.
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
        print("RENDERING_TESTS_OK: \(checked) checks")
    }
}
