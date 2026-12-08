// Draws the app icon (a keycap with ⇄) into an .iconset folder.
import Cocoa
let out = CommandLine.arguments[1]
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
for (px, name) in [(16,"16x16"),(32,"16x16@2x"),(32,"32x32"),(64,"32x32@2x"),(128,"128x128"),(256,"128x128@2x"),
                   (256,"256x256"),(512,"256x256@2x"),(512,"512x512"),(1024,"512x512@2x")] {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let bg = NSBezierPath(roundedRect: NSRect(x: s*0.08, y: s*0.08, width: s*0.84, height: s*0.84), xRadius: s*0.19, yRadius: s*0.19)
    NSGradient(starting: NSColor(red: 0.22, green: 0.47, blue: 0.98, alpha: 1), ending: NSColor(red: 0.42, green: 0.25, blue: 0.86, alpha: 1))!.draw(in: bg, angle: -60)
    let key = NSBezierPath(roundedRect: NSRect(x: s*0.22, y: s*0.24, width: s*0.56, height: s*0.52), xRadius: s*0.09, yRadius: s*0.09)
    NSColor(white: 1, alpha: 0.95).setFill(); key.fill()
    let para = NSMutableParagraphStyle(); para.alignment = .center
    let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: s*0.30, weight: .bold),
        .foregroundColor: NSColor(red: 0.25, green: 0.32, blue: 0.85, alpha: 1), .paragraphStyle: para]
    ("⇄" as NSString).draw(in: NSRect(x: s*0.22, y: s*0.30, width: s*0.56, height: s*0.40), withAttributes: attrs)
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/icon_\(name).png"))
}
