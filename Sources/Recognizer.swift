import CoreGraphics
import Foundation

/// Compares a drawn line with taught samples. Size and position don't matter. Tilt does.
/// Closed shapes may start anywhere and go either way round. Based on HoldPad (MIT), with rankings, strictness and per-shape direction added.
enum Recognizer {
    static let count = 48, gap: CGFloat = 0.02
    static func limit(_ strictness: Double) -> CGFloat { 0.17 - 0.08 * min(1, max(0, strictness)) }     // 0.13 in the middle
    static func length(_ p: [CGPoint]) -> CGFloat { zip(p, p.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) } }

    static func resample(_ pts: [CGPoint]) -> [CGPoint] {
        let total = length(pts); guard pts.count > 1, total > 0 else { return [] }
        let step = total / CGFloat(count - 1); var out = [pts[0]], prev = pts[0], acc: CGFloat = 0, i = 1
        while i < pts.count && out.count < count {
            let d = hypot(pts[i].x - prev.x, pts[i].y - prev.y)
            if d > 0, acc + d >= step { let t = (step - acc) / d, q = CGPoint(x: prev.x + t * (pts[i].x - prev.x), y: prev.y + t * (pts[i].y - prev.y)); out.append(q); prev = q; acc = 0 } else { acc += d; prev = pts[i]; i += 1 }
        }
        while out.count < count { out.append(pts.last!) }
        return out
    }
    /// The shape at the size and place of a drawn line, laid the way the two are compared.
    static func fit(_ shape: [CGPoint], over stroke: [CGPoint]) -> [CGPoint] {
        let r = resample(stroke), n = normalize(shape); guard !r.isEmpty, !n.isEmpty else { return [] }
        let xs = r.map(\.x), ys = r.map(\.y), s = max(xs.max()! - xs.min()!, ys.max()! - ys.min()!), cx = xs.reduce(0, +) / CGFloat(r.count), cy = ys.reduce(0, +) / CGFloat(r.count)
        return n.map { CGPoint(x: cx + $0.x * s, y: cy + $0.y * s) }
    }
    static func normalize(_ pts: [CGPoint]) -> [CGPoint] {
        let r = resample(pts); guard !r.isEmpty else { return [] }
        let xs = r.map(\.x), ys = r.map(\.y), s = max(xs.max()! - xs.min()!, ys.max()! - ys.min()!); guard s > 0 else { return [] }
        let cx = xs.reduce(0, +) / CGFloat(r.count), cy = ys.reduce(0, +) / CGFloat(r.count)
        return r.map { CGPoint(x: ($0.x - cx) / s, y: ($0.y - cy) / s) }
    }
    private static func closed(_ n: [CGPoint]) -> Bool { guard let a = n.first, let b = n.last else { return false }; return hypot(a.x - b.x, a.y - b.y) < 0.3 }
    private static func mean(_ a: [CGPoint], _ b: [CGPoint], shift: Int = 0) -> CGFloat { var s: CGFloat = 0; for i in 0..<count { let q = b[(i + shift) % count]; s += hypot(a[i].x - q.x, a[i].y - q.y) }; return s / CGFloat(count) }
    static func distance(_ x: [CGPoint], _ y: [CGPoint], anyDirection: Bool = false) -> CGFloat {
        let a = normalize(x), b = normalize(y); guard a.count == count, b.count == count else { return .infinity }
        let r = Array(b.reversed())
        guard closed(a), closed(b) else { return anyDirection ? min(mean(a, b), mean(a, r)) : mean(a, b) }
        return (0..<count).reduce(CGFloat.infinity) { min($0, mean(a, b, shift: $1), mean(a, r, shift: $1)) }
    }
    /// 1 for a straight line, less the more it bends. Measured in long steps, so a trembling hand doesn't count as bending.
    static func straightness(_ pts: [CGPoint]) -> CGFloat {
        let r = resample(pts); guard let a = r.first, let b = r.last else { return 1 }
        let coarse = stride(from: 0, to: count, by: 6).map { r[$0] } + [b], l = length(coarse); return l > 0 ? hypot(b.x - a.x, b.y - a.y) / l : 1
    }
    static func distance(_ stroke: [CGPoint], to s: PadShape) -> CGFloat { s.samples.map { distance(stroke, $0, anyDirection: s.anyDirection) }.min() ?? .infinity }

    struct Verdict { var match: PadShape?; var nearest: PadShape?; var second: PadShape?; var distance: CGFloat }
    static func judge(_ stroke: [CGPoint], _ shapes: [PadShape], strictness: Double) -> Verdict {
        let r = shapes.filter(\.enabled).map { ($0, distance(stroke, to: $0)) }.sorted { $0.1 < $1.1 }
        guard let best = r.first, best.1 < .infinity else { return Verdict(match: nil, nearest: nil, second: nil, distance: .infinity) }
        let torn = r.count > 1 && r[1].1 - best.1 < gap && r[1].1 < limit(strictness)
        // A plain swipe can come close to a wide tick or corner. It was never meant as one, so it is only offered, not run.
        let swipe = straightness(stroke) > 0.95 && !best.0.samples.contains { straightness($0) > 0.9 }
        return Verdict(match: best.1 < limit(strictness) && !torn && !swipe ? best.0 : nil, nearest: best.0, second: torn ? r[1].0 : nil, distance: best.1)
    }
    /// 0 to 1, for showing how close a practice drawing was.
    static func closeness(_ d: CGFloat) -> Double { Double(max(0, min(1, 1 - d / 0.3))) }
    /// Another shape so alike that the two would be mixed up.
    static func lookalike(_ samples: [[CGPoint]], in shapes: [PadShape]) -> PadShape? { shapes.first { s in samples.contains { distance($0, to: s) < 0.15 } } }
}
