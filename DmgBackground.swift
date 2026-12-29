import AppKit
import Foundation

guard CommandLine.arguments.count == 2 else {
    fputs("usage: DmgBackground output.png\n", stderr)
    exit(1)
}
let logical = CGSize(width: 720, height: 440)
let pixels = NSSize(width: logical.width * 2, height: logical.height * 2)
func color(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255,
            green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}
func fill(_ rect: NSRect, _ radius: CGFloat, _ hex: UInt32, alpha: CGFloat = 1) {
    color(hex, alpha: alpha).setFill()
    NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
}
func text(_ value: String, y: CGFloat, size: CGFloat, weight: NSFont.Weight, tone: UInt32, x: CGFloat = 36, width: CGFloat = 648) {
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .center
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: size, weight: weight),
        .foregroundColor: color(tone),
        .paragraphStyle: paragraph
    ]
    (value as NSString).draw(in: NSRect(x: x, y: y, width: width, height: size * 1.7), withAttributes: attrs)
}
let image = NSImage(size: pixels, flipped: true) { _ in
    let transform = NSAffineTransform()
    transform.scale(by: 2)
    transform.concat()

    let gradient = NSGradient(starting: color(0xfff8e9), ending: color(0xf0f3df))!
    gradient.draw(in: NSRect(origin: .zero, size: logical), angle: 45)

    // Subtle illustrated hill shapes at the edges, kept away from the real Finder icons.
    color(0xdce6c9, alpha: 0.42).setFill()
    NSBezierPath(ovalIn: NSRect(x: -105, y: 322, width: 260, height: 155)).fill()
    NSBezierPath(ovalIn: NSRect(x: 562, y: 343, width: 270, height: 130)).fill()
    color(0xffe5bb, alpha: 0.28).setFill()
    NSBezierPath(ovalIn: NSRect(x: -76, y: -87, width: 224, height: 172)).fill()
    NSBezierPath(ovalIn: NSRect(x: 637, y: -64, width: 190, height: 160)).fill()

    fill(NSRect(x: 280, y: 22, width: 160, height: 24), 12, 0xdce9c8)
    text("✦  A LITTLE TROUBLE  ✦", y: 25, size: 10.5, weight: .semibold, tone: 0x53704b, x: 280, width: 160)
    text("Yet Another Goose", y: 56, size: 34, weight: .heavy, tone: 0x394137)
    text("Твой новый пернатый сосед", y: 103, size: 14, weight: .medium, tone: 0x66735c)

    // These are soft landing spots for the actual 128 pt application and Applications icons.
    fill(NSRect(x: 88, y: 146, width: 208, height: 202), 32, 0xffffff, alpha: 0.45)
    fill(NSRect(x: 424, y: 146, width: 208, height: 202), 32, 0xffffff, alpha: 0.45)

    let shaft = NSBezierPath()
    shaft.lineWidth = 5
    shaft.lineCapStyle = .round
    shaft.lineJoinStyle = .round
    shaft.move(to: NSPoint(x: 327, y: 229))
    shaft.line(to: NSPoint(x: 392, y: 229))
    shaft.move(to: NSPoint(x: 373, y: 210))
    shaft.line(to: NSPoint(x: 393, y: 229))
    shaft.line(to: NSPoint(x: 373, y: 248))
    color(0x72865f).setStroke()
    shaft.stroke()

    // The instructions sit below the drag area; actual item labels stay Finder-owned.
    text("Перетащи гуся в папку Applications", y: 364, size: 17, weight: .semibold, tone: 0x394137)
    text("Затем открой приложение — пусть начнётся гусиная суета.", y: 395, size: 12, weight: .regular, tone: 0x707c65)
    return true
}
guard let tiff = image.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff),
      let png = bitmap.representation(using: .png, properties: [:]) else {
    fputs("Cannot render installation background\n", stderr)
    exit(1)
}
try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]), options: .atomic)
