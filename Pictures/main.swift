import AppKit
import SwiftUI

// Pictures <what> <folder> [icon]     what: hero, apps, fine or stills.   PICK="1.5,3" draws only those moments.
@MainActor func save<V: View>(_ v: V, _ path: String, round: CGFloat = 20) {
    let r = ImageRenderer(content: v.clipShape(RoundedRectangle(cornerRadius: round, style: .continuous))); r.scale = 2
    // Some views come back in the wider Display P3 colours, and img2webp drops that label, which turns those frames grey. So everything is saved in sRGB.
    guard let drawn = r.cgImage, let x = CGContext(data: nil, width: drawn.width, height: drawn.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { print("couldn't draw \(path)"); exit(1) }
    x.draw(drawn, in: CGRect(x: 0, y: 0, width: drawn.width, height: drawn.height))
    guard let c = x.makeImage(), let d = NSBitmapImageRep(cgImage: c).representation(using: .png, properties: [:]) else { print("couldn't save \(path)"); exit(1) }
    try! d.write(to: URL(fileURLWithPath: path))
}
let a = CommandLine.arguments, out = a[2]; NSApplication.shared.setActivationPolicy(.prohibited); Kit.flat = true
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
MainActor.assumeIsolated {
    let fps = 25.0, pick = ProcessInfo.processInfo.environment["PICK"]?.split(separator: ",").compactMap { Double($0) }
    @MainActor func film<V: View>(_ length: Double, _ make: (Double) -> V) {
        for (i, t) in (pick ?? (0..<Int(length * fps)).map { Double($0) / fps }).enumerated() { autoreleasepool { save(make(t), String(format: "%@/%04d.png", out, i)) } }
    }
    switch a[1] {
    case "hero": film(Hero.length) { Hero(t: $0) }
    case "fine": film(Fine.length) { Fine(t: $0) }
    case "apps": film(Apps.length) { Apps(t: $0) }
    default:
        save(Shapes(), out + "/mac-trackpad-shapes-you-draw.png"); save(Unsure(), out + "/teach-a-trackpad-gesture.png")
        save(Social(icon: NSImage(contentsOfFile: a[3])!), out + "/social-preview.png", round: 0)
        for d in [false, true] {
            let p = "\(out)/macropad-settings-\(d ? "dark" : "light").png"
            Picture.save(SettingsPicture(page: .pad), size: SettingsView.size, dark: d, to: p); save(Framed(image: NSImage(contentsOfFile: p)!), p)
        }
    }
    try? FileManager.default.removeItem(atPath: NSTemporaryDirectory() + "macropad-pictures-\(getpid())")
}
