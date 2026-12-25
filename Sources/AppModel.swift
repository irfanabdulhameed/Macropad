import AppKit
import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    case practice, pad, shapes, apps, feel, general, check
    var id: String { rawValue }
    var title: String { switch self { case .check: return "Trackpad check"; default: return rawValue.capitalized } }
    var symbol: String { switch self { case .practice: return "hand.draw"; case .pad: return "rectangle.split.3x1"; case .shapes: return "scribble.variable"; case .apps: return "square.grid.2x2"; case .feel: return "slider.horizontal.3"; case .general: return "gearshape"; case .check: return "checklist" } }
}

/// Something that changes with every movement of a finger. Kept apart from the rest, so that only the part of a window that shows it is drawn again.
final class Moment<T>: ObservableObject { @Published var now: T; init(_ v: T) { now = v } }

/// What the windows share.
final class AppModel: ObservableObject {
    let store: Store, engine: Engine
    @Published var page = Page.practice { didSet { watch() } }
    @Published var connected = false
    @Published var padSize: CGSize?
    @Published var allowed = Permission.granted
    let dots = Moment<[CGPoint]>([]), latest = Moment<(n: Int, what: Outcome)?>(nil)
    var fingers: [CGPoint] { get { dots.now } set { dots.now = newValue } }
    @Published var asking = false                 // the permission steps are open
    @Published var newStroke: [CGPoint]?          // a line from the indicator, waiting to become a shape
    var outcome: (n: Int, what: Outcome)? { get { latest.now } set { latest.now = newValue } }
    @Published var held = false                   // the pad key is down now, for pictures of it
    @Published var windows = 0 { didSet { watch(); windowsChanged() } }
    var windowsChanged: () -> Void = {}
    /// Whether the first-run window is the one being used.
    var firstRunInFront: () -> Bool = { true }
    var openSettings: () -> Void = {}, firstSteps: () -> Void = {}
    init(store: Store, engine: Engine) {
        self.store = store; self.engine = engine
        engine.happened = { [weak self] o in guard let self else { return }; self.outcome = ((self.outcome?.n ?? 0) + 1, o) }
    }
    func refresh() { let a = Permission.granted; if a != allowed { allowed = a } }
    /// Live finger dots cost a little, so they only run while a page that shows them is open.
    private func watch() { let show = windows > 0 && [.pad, .apps, .check].contains(page); TouchSource.shared.watching = show; if !show, !fingers.isEmpty { fingers = [] } }
}
