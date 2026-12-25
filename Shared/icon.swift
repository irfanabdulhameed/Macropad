import AppKit
// Draws both apps' icons: the same dark tile, with one part lit.
let kind = CommandLine.arguments[1], out = CommandLine.arguments[2]
func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px) / 1024, c = NSGraphicsContext.current!.cgContext; c.scaleBy(x: s, y: s)
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -10 * s), blur: 24 * s, color: NSColor.black.withAlphaComponent(0.3).cgColor); NSColor(srgbRed: 0.13, green: 0.14, blue: 0.16, alpha: 1).setFill(); tile.fill(); c.restoreGState()
    NSGradient(colors: [NSColor(srgbRed: 0.23, green: 0.25, blue: 0.28, alpha: 1), NSColor(srgbRed: 0.10, green: 0.11, blue: 0.13, alpha: 1)])!.draw(in: tile, angle: -90)
    let lit = NSColor(srgbRed: 0.31, green: 0.83, blue: 0.72, alpha: 1), quiet = NSColor.white.withAlphaComponent(0.16)
    func bar(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ col: NSColor) { col.setFill(); NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r).fill() }
    if kind == "macropad" {
        // A trackpad seen from above, with its right edge lit two thirds of the way up.
        bar(232, 292, 92, 356, 38, quiet); bar(232, 672, 560, 76, 38, quiet); bar(700, 292, 92, 356, 38, quiet); bar(700, 292, 92, 236, 38, lit)
        NSColor.white.withAlphaComponent(0.92).setStroke(); let p = NSBezierPath(ovalIn: NSRect(x: 422, y: 388, width: 180, height: 180)); p.lineWidth = 40; p.lineCapStyle = .round; p.stroke()
    } else {
        for (i, h) in [0.42, 0.78, 0.58].enumerated() { let x = 292 + CGFloat(i) * 164; bar(x, 292, 112, 440, 44, quiet); bar(x, 292, 112, 440 * h, 44, i == 1 ? lit : NSColor.white.withAlphaComponent(0.92)) }
    }
    NSGraphicsContext.restoreGraphicsState(); return rep.representation(using: .png, properties: [:])!
}
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
for p in [16, 32, 128, 256, 512] { try! draw(p).write(to: URL(fileURLWithPath: "\(out)/icon_\(p)x\(p).png")); try! draw(p * 2).write(to: URL(fileURLWithPath: "\(out)/icon_\(p)x\(p)@2x.png")) }
