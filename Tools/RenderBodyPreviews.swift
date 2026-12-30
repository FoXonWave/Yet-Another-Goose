import AppKit

/// Render the actual runtime models for the appearance picker.
/// Run with: swiftc GooseHats.swift Goose3D.swift Tools/RenderBodyPreviews.swift -o /tmp/render-body && /tmp/render-body Resources
@main struct RenderBodyPreviews {
    @MainActor static func main() throws {
        _=NSApplication.shared
        let out=URL(fileURLWithPath:CommandLine.arguments.dropFirst().first ?? "Resources")
        let goose=Goose3DView(frame:CGRect(x:0,y:0,width:194,height:156))
        goose.configureSafeCanvas(logicalFrame:CGRect(x:0,y:0,width:194,height:156))
        goose.screenHeading=0
        goose.setPlumage(index:0)
        goose.setHat(.none)
        func render(_ name:String,width:Int,height:Int,relativeScale:CGFloat=1)throws {
            goose.phase=0
            goose.syncPose()
            guard let image=goose.previewImage(size:CGSize(width:720,height:580)),
                  let tiff=image.tiffRepresentation,let rep=NSBitmapImageRep(data:tiff) else {fatalError(name)}
            var x0=rep.pixelsWide,y0=rep.pixelsHigh,x1=0,y1=0
            for y in 0..<rep.pixelsHigh{for x in 0..<rep.pixelsWide {
                if (rep.colorAt(x:x,y:y)?.alphaComponent ?? 0)>0.006 {
                    x0=min(x0,x);y0=min(y0,y);x1=max(x1,x);y1=max(y1,y)
                }
            }}
            let pad=12
            x0=max(0,x0-pad);y0=max(0,y0-pad);x1=min(rep.pixelsWide-1,x1+pad);y1=min(rep.pixelsHigh-1,y1+pad)
            guard let cropped=rep.cgImage?.cropping(to:CGRect(x:x0,y:y0,width:x1-x0+1,height:y1-y0+1)) else {fatalError(name)}
            let canvas=NSImage(size:CGSize(width:width,height:height),flipped:false){_ in
                let f=min(CGFloat(width-30)/CGFloat(cropped.width),CGFloat(height-26)/CGFloat(cropped.height))*relativeScale
                let w=CGFloat(cropped.width)*f,h=CGFloat(cropped.height)*f
                NSImage(cgImage:cropped,size:CGSize(width:cropped.width,height:cropped.height)).draw(in:CGRect(x:(CGFloat(width)-w)/2,y:(CGFloat(height)-h)/2,width:w,height:h))
                return true
            }
            guard let tiff=canvas.tiffRepresentation,let bitmap=NSBitmapImageRep(data:tiff),
                  let png=bitmap.representation(using:.png,properties:[:]) else {fatalError(name)}
            try png.write(to:out.appendingPathComponent(name+".png"))
            print("Preview",name)
        }
        for style in GooseBodyStyle.allCases {
            goose.setBodyStyle(style)
            try render("BodyStyle-\(style.rawValue)",width:388,height:312,relativeScale:0.55+min(1.6,goose.effectiveFactor)/1.6*0.45)
        }
        goose.setBodyStyle(.rubber)
        goose.setRubberRainbowPreview()
        try render("RubberColor-12",width:280,height:220)
        for pattern in RubberPattern.allCases {
            goose.setRubberAppearance(index:12,custom:0xf2d3a4,pattern:pattern,patternColors:[0x8d573d,0x79a8b8,0xede8d9])
            try render("RubberPattern-\(pattern.rawValue)",width:280,height:220)
        }
    }
}
