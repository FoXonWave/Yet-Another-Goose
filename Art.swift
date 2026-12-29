import AppKit

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1.0) -> NSColor {
    NSColor(calibratedRed: CGFloat((hex >> 16) & 255)/255, green: CGFloat((hex >> 8) & 255)/255, blue: CGFloat(hex & 255)/255, alpha: alpha)
}
func ellipse(_ r: CGRect, _ color: NSColor, stroke: NSColor? = nil, width: CGFloat = 2) {
    let p = NSBezierPath(ovalIn: r)
    color.setFill(); p.fill()
    if let stroke { stroke.setStroke(); p.lineWidth = width; p.stroke() }
}
func shape(_ color: NSColor, outline: NSColor? = nil, width: CGFloat = 2, _ build: (NSBezierPath)->Void) {
    let p = NSBezierPath(); build(p); p.close()
    color.setFill(); p.fill()
    if let outline { outline.setStroke(); p.lineWidth = width; p.lineJoinStyle = .round; p.stroke() }
}
func line(_ points: [CGPoint], color: NSColor, width: CGFloat) {
    let p = NSBezierPath(); guard let first = points.first else { return }
    p.move(to:first); for pt in points.dropFirst() { p.line(to:pt) }
    color.setStroke(); p.lineWidth=width; p.lineCapStyle = .round; p.lineJoinStyle = .round; p.stroke()
}
func P(_ x: CGFloat,_ y: CGFloat)->CGPoint{CGPoint(x:x,y:y)}

enum GooseArt {
    static let ink = rgb(0x28303c), cream = rgb(0xfffdf7), shaded = rgb(0xe5e7e4), orange = rgb(0xf0a846), darkOrange = rgb(0xdd7d39)
    // 180x145 design space, rendered in top-left coordinates.
    static func draw(in rect: CGRect, facing: CGFloat, phase: CGFloat, walking: Bool, blinking: Bool, carrying: Bool = false) {
        NSGraphicsContext.saveGraphicsState()
        let scale = min(rect.width/180,rect.height/145)
        let tr = NSAffineTransform(); tr.translateX(by: rect.midX - 90*scale, yBy: rect.midY - 72.5*scale); tr.scale(by:scale)
        if facing < 0 { tr.translateX(by:180,yBy:0);tr.scaleX(by:-1,yBy:1) }
        tr.concat()
        let bob: CGFloat = walking ? abs(sin(phase))*2.9 : sin(phase*0.25)*0.7
        ellipse(CGRect(x:24,y:125,width:130,height:13),rgb(0x111827,0.16))
        // Back foot, then body and front foot; actual step trajectory alternates.
        for i in 0..<2 {
            let p = phase + CGFloat(i) * CGFloat.pi
            let swing = walking ? sin(p)*13 : 0
            let lift = walking ? max(0,cos(p))*8 : 0
            let hip = CGFloat(i == 0 ? 84 : 103)
            let foot=P(hip+swing,128-lift)
            line([P(hip,105-bob),P(hip+swing*0.45,117-lift*0.5),foot],color:i == 0 ? darkOrange : orange,width:5)
            shape(i == 0 ? darkOrange : orange,outline: ink,width:1.8) { b in
                b.move(to:P(foot.x-3,foot.y-4)); b.line(to:P(foot.x+13,foot.y-2)); b.curve(to:P(foot.x+16,foot.y+3),controlPoint1:P(foot.x+19,foot.y-1),controlPoint2:P(foot.x+20,foot.y+3)); b.line(to:P(foot.x+6,foot.y+5)); b.line(to:P(foot.x-5,foot.y+4))
            }
        }
        // Body, tail, and elongated smooth curved neck.
        shape(cream,outline:ink,width:2.8) { b in
            b.move(to:P(25,81-bob)); b.curve(to:P(11,57-bob),controlPoint1:P(17,78-bob),controlPoint2:P(12,66-bob))
            b.curve(to:P(48,72-bob),controlPoint1:P(24,65-bob),controlPoint2:P(37,71-bob))
            b.curve(to:P(104,75-bob),controlPoint1:P(70,58-bob),controlPoint2:P(97,71-bob))
            b.curve(to:P(116,54-bob),controlPoint1:P(114,69-bob),controlPoint2:P(116,64-bob))
            b.curve(to:P(119,23-bob),controlPoint1:P(115,40-bob),controlPoint2:P(113,32-bob))
            b.curve(to:P(146,14-bob),controlPoint1:P(124,12-bob),controlPoint2:P(136,10-bob))
            b.curve(to:P(157,34-bob),controlPoint1:P(160,17-bob),controlPoint2:P(164,27-bob))
            b.curve(to:P(139,44-bob),controlPoint1:P(154,42-bob),controlPoint2:P(145,46-bob))
            b.curve(to:P(138,77-bob),controlPoint1:P(134,54-bob),controlPoint2:P(140,64-bob))
            b.curve(to:P(121,111-bob),controlPoint1:P(153,95-bob),controlPoint2:P(138,108-bob))
            b.curve(to:P(43,109-bob),controlPoint1:P(102,120-bob),controlPoint2:P(69,123-bob))
            b.curve(to:P(25,81-bob),controlPoint1:P(31,105-bob),controlPoint2:P(25,94-bob))
        }
        // Wing with subtle feather outlines.
        shape(rgb(0xedeee9),outline:rgb(0xb9c3bb),width:1.6) { b in
            b.move(to:P(47,84-bob));b.curve(to:P(110,82-bob),controlPoint1:P(66,70-bob),controlPoint2:P(94,71-bob))
            b.curve(to:P(72,106-bob),controlPoint1:P(115,95-bob),controlPoint2:P(87,110-bob))
            b.curve(to:P(47,84-bob),controlPoint1:P(60,106-bob),controlPoint2:P(47,95-bob))
        }
        line([P(57,95-bob),P(69,101-bob),P(83,99-bob)],color:rgb(0xc7ceca),width:1.5)
        // Beak, tiny nostril, cheek and expressive eye.
        shape(orange,outline:ink,width:2.2) { b in
            b.move(to:P(155,27-bob));b.curve(to:P(177,32-bob),controlPoint1:P(167,25-bob),controlPoint2:P(177,27-bob))
            b.curve(to:P(155,40-bob),controlPoint1:P(180,38-bob),controlPoint2:P(164,41-bob))
        }
        line([P(159,35-bob),P(173,35-bob)],color:darkOrange,width:1.6)
        ellipse(CGRect(x:164,y:29-bob,width:3,height:2),darkOrange)
        if blinking {
            line([P(143,25-bob),P(150,26-bob)],color:ink,width:2.7)
        } else {
            ellipse(CGRect(x:141,y:21-bob,width:8,height:9),ink)
            ellipse(CGRect(x:143,y:22-bob,width:2.3,height:2.3),.white)
        }
        ellipse(CGRect(x:140,y:33-bob,width:7,height:3),rgb(0xf4c1a6,0.5))
        if carrying {
            // Original tiny note held under the bill.
            let note=NSBezierPath(roundedRect:CGRect(x:151,y:39-bob,width:26,height:28),xRadius:3,yRadius:3)
            rgb(0xffe394).setFill();note.fill();ink.setStroke();note.lineWidth=1.6;note.stroke()
            line([P(156,48-bob),P(171,48-bob)],color:rgb(0x9c7935),width:1.6)
            line([P(156,53-bob),P(169,53-bob)],color:rgb(0x9c7935),width:1.6)
        }
        NSGraphicsContext.restoreGraphicsState()
    }
}

final class GooseView: NSView {
    var facing: CGFloat=1, phase: CGFloat=0, walking=false, blinking=false, carrying=false
    override var isFlipped: Bool {true}
    override var isOpaque: Bool {false}
    override func draw(_ dirtyRect:CGRect) {
        GooseArt.draw(in:bounds,facing:facing,phase:phase,walking:walking,blinking:blinking,carrying:carrying)
    }
}

final class RemarkView: NSView {
    var remark = GooseRemark(text:"Га-га! Я здесь, чтобы проверять твою продуктивность.",meme:false,source:"Демо")
    override var isFlipped: Bool {true}
    override var isOpaque: Bool {false}
    override func draw(_ dirtyRect:CGRect) {
        let r = bounds.insetBy(dx:5,dy:5); let paper=remark.meme ? rgb(0xfff1ce) : rgb(0xfffdf5)
        let p=NSBezierPath(roundedRect:r,xRadius:17,yRadius:17)
        let shadow=NSShadow(); shadow.shadowColor=rgb(0x111827,0.22);shadow.shadowBlurRadius=7;shadow.shadowOffset=CGSize(width:0,height:-3)
        NSGraphicsContext.saveGraphicsState();shadow.set();paper.setFill();p.fill();NSGraphicsContext.restoreGraphicsState()
        rgb(0x29303f).setStroke();p.lineWidth=1.4;p.stroke()
        let label=remark.meme ? "  ГУСИНЫЙ МЕМ  " : "  ГУСЬ  "
        let labelAttrs:[NSAttributedString.Key:Any]=[.font:NSFont.systemFont(ofSize:10,weight:.heavy),.foregroundColor:rgb(0x654d30)]
        let labelSize=(label as NSString).size(withAttributes:labelAttrs)
        let badge=NSBezierPath(roundedRect:CGRect(x:17,y:15,width:labelSize.width+10,height:20),xRadius:7,yRadius:7)
        rgb(0xffdfa0).setFill();badge.fill(); (label as NSString).draw(at:P(22,19),withAttributes:labelAttrs)
        let y:CGFloat=remark.meme ? 101 : 44
        if remark.meme {
            // vector illustration and a small cinematic background stripe
            let mini=NSBezierPath(roundedRect:CGRect(x:18,y:40,width:bounds.width-36,height:56),xRadius:10,yRadius:10)
            rgb(0xeaf0d8).setFill();mini.fill()
            GooseArt.draw(in:CGRect(x:bounds.width/2-40,y:25,width:80,height:78),facing:1,phase:0,walking:false,blinking:false,carrying:true)
        }
        let style=NSMutableParagraphStyle();style.lineSpacing=3;style.lineBreakMode = .byWordWrapping
        let a:[NSAttributedString.Key:Any]=[.font:NSFont.systemFont(ofSize:remark.meme ? 15 : 14,weight:remark.meme ? .bold : .medium),.foregroundColor:rgb(0x242b36),.paragraphStyle:style]
        (remark.text as NSString).draw(with:CGRect(x:18,y:y,width:bounds.width-36,height:bounds.height-y-24),options:[.usesLineFragmentOrigin,.usesFontLeading,.truncatesLastVisibleLine],attributes:a)
        (remark.source as NSString).draw(at:P(18,bounds.height-22),withAttributes:[.font:NSFont.systemFont(ofSize:9,weight:.medium),.foregroundColor:rgb(0x82796d)])
    }
}
