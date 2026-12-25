import AppKit
import Carbon.HIToolbox
import SwiftUI

let appName = "Macropad", privacyPolicy = "https://irfanabdulhameed.vercel.app/macropad/privacy/"

// MARK: - Keys

/// A keyboard shortcut. Letters are kept as letters, so a shortcut still works on a French or German keyboard.
struct KeyCombo: Codable, Equatable, Hashable {
    var key: String, code: UInt16?, flags: UInt64
    init(_ key: String, _ mods: String = "⌘") { self.key = key; code = Keys.fixed[key]; flags = Keys.flags(mods) }
    init(code: UInt16, flags: UInt64) { self.code = code; self.flags = flags & Keys.all; key = Keys.name(code) }
    var virtualKey: UInt16 { code ?? Keys.code(for: key) }
    var title: String { (flags & CGEventFlags.maskControl.rawValue != 0 ? "⌃" : "") + (flags & CGEventFlags.maskAlternate.rawValue != 0 ? "⌥" : "") + (flags & CGEventFlags.maskShift.rawValue != 0 ? "⇧" : "") + (flags & CGEventFlags.maskCommand.rawValue != 0 ? "⌘" : "") + key.uppercased() }
}

enum Keys {
    static let all = CGEventFlags.maskCommand.rawValue | CGEventFlags.maskShift.rawValue | CGEventFlags.maskAlternate.rawValue | CGEventFlags.maskControl.rawValue
    static let fixed: [String: UInt16] = ["↩": 36, "⇥": 48, "Space": 49, "⌫": 51, "⎋": 53, "←": 123, "→": 124, "↓": 125, "↑": 126, "⇞": 116, "⇟": 121, "↖": 115, "↘": 119, "F1": 122, "F2": 120, "F3": 99, "F4": 118, "F5": 96, "F6": 97, "F7": 98, "F8": 100, "F9": 101, "F10": 109, "F11": 103, "F12": 111]
    private static let ansi: [Character: UInt16] = ["a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, "`": 50]
    static func flags(_ s: String) -> UInt64 { s.reduce(0) { $0 | ($1 == "⌘" ? CGEventFlags.maskCommand : $1 == "⇧" ? .maskShift : $1 == "⌥" ? .maskAlternate : $1 == "⌃" ? .maskControl : []).rawValue } }
    private static func typed(_ code: UInt16) -> String? {
        guard let src = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(), let p = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(p).takeUnretainedValue() as Data
        return data.withUnsafeBytes { b in
            var dead: UInt32 = 0, n = 0, out = [UniChar](repeating: 0, count: 4)
            guard let l = b.bindMemory(to: UCKeyboardLayout.self).baseAddress, UCKeyTranslate(l, code, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &n, &out) == noErr, n > 0 else { return nil }
            return String(utf16CodeUnits: out, count: n)
        }
    }
    /// Where a letter sits on the keyboard layout in use now.
    static func code(for key: String) -> UInt16 {
        if let f = fixed[key] { return f }
        let k = key.lowercased()
        if let c = (0..<51).map(UInt16.init).first(where: { typed($0)?.lowercased() == k }) { return c }
        return k.first.flatMap { ansi[$0] } ?? 0
    }
    static func name(_ code: UInt16) -> String { fixed.first { $0.value == code }?.key ?? typed(code).map { $0.trimmingCharacters(in: .controlCharacters) }.flatMap { $0.isEmpty ? nil : $0.lowercased() } ?? "key \(code)" }
}

/// The key that turns the trackpad into the pad.
enum HoldKey: String, Codable, CaseIterable, Identifiable {
    case rightCommand, leftCommand, rightOption, leftOption, rightShift, leftShift, leftControl, fn
    var id: String { rawValue }
    var title: String {
        switch self { case .rightCommand: return "right ⌘"; case .leftCommand: return "left ⌘"; case .rightOption: return "right ⌥"; case .leftOption: return "left ⌥"; case .rightShift: return "right ⇧"; case .leftShift: return "left ⇧"; case .leftControl: return "left ⌃"; case .fn: return "fn" }
    }
    var glyph: String { self == .fn ? "fn" : String(title.last!) }
    var word: String { switch self { case .rightCommand, .leftCommand: return "command"; case .rightOption, .leftOption: return "option"; case .rightShift, .leftShift: return "shift"; case .leftControl: return "control"; case .fn: return "" } }
    var note: String? {
        switch self {
        case .rightCommand: return "Use the left ⌘ to click several files while the pad has the right one."
        case .leftCommand: return "You use this key for most shortcuts, so the map may flash up now and then."
        case .fn: return "If tapping fn opens emoji, turn that off in System Settings, Keyboard."
        case .rightShift, .leftShift: return "You use this key while typing, so the pad may wake up by accident."
        default: return nil
        }
    }
    private var bit: UInt64 { switch self { case .rightCommand: return 0x10; case .leftCommand: return 0x08; case .rightOption: return 0x40; case .leftOption: return 0x20; case .rightShift: return 0x04; case .leftShift: return 0x02; case .leftControl: return 0x01; case .fn: return 0x800000 } }
    private static let every: UInt64 = 0x10 | 0x08 | 0x40 | 0x20 | 0x04 | 0x02 | 0x01 | 0x2000 | 0x800000
    /// Held on its own. With a second modifier the person is reaching for some other shortcut.
    func isAlone(_ flags: UInt64) -> Bool { flags & Self.every == bit }
    static func nothing(_ flags: UInt64) -> Bool { flags & every == 0 }
    static func from(_ flags: UInt64) -> HoldKey? { allCases.first { $0.isAlone(flags) } }
}

// MARK: - Actions

enum ActionKind: String, Codable, CaseIterable, Identifiable {
    case playPause, nextTrack, previousTrack, mute
    case missionControl, appWindows, showDesktop, lockScreen, lastApp
    case openApp, openLink, runShortcut
    case keys, typeText
    case none
    var id: String { rawValue }
    var title: String {
        switch self {
        case .playPause: return "Play or pause"; case .nextTrack: return "Next track"; case .previousTrack: return "Previous track"; case .mute: return "Mute"
        case .missionControl: return "Mission Control"; case .appWindows: return "This app's windows"; case .showDesktop: return "Show desktop"; case .lockScreen: return "Lock screen"; case .lastApp: return "Last app"
        case .openApp: return "Open an app or file…"; case .openLink: return "Open a link…"; case .runShortcut: return "Run a Shortcut…"
        case .keys: return "Press a keyboard shortcut…"; case .typeText: return "Type some text…"; case .none: return "Nothing"
        }
    }
    var symbol: String {
        switch self {
        case .playPause: return "playpause.fill"; case .nextTrack: return "forward.fill"; case .previousTrack: return "backward.fill"; case .mute: return "speaker.slash.fill"
        case .missionControl: return "rectangle.3.group"; case .appWindows: return "macwindow.on.rectangle"; case .showDesktop: return "menubar.dock.rectangle"; case .lockScreen: return "lock.fill"; case .lastApp: return "arrow.left.arrow.right"
        case .openApp: return "app"; case .openLink: return "link"; case .runShortcut: return "square.stack.3d.up"; case .keys: return "keyboard"; case .typeText: return "character.cursor.ibeam"; case .none: return "circle.dashed"
        }
    }
    /// Pressing keys for someone is what macOS guards. Everything else works from the first minute.
    var needsPermission: Bool { self == .keys || self == .typeText }
    static let groups: [(String, [ActionKind])] = [("Music", [.playPause, .previousTrack, .nextTrack, .mute]), ("Mac", [.missionControl, .appWindows, .showDesktop, .lastApp, .lockScreen]), ("Open", [.openApp, .openLink, .runShortcut])]
}

struct PadAction: Codable, Equatable, Identifiable {
    var id = UUID(), kind: ActionKind, name = "", symbol = "", value = "", combo: KeyCombo?
    init(_ k: ActionKind, value: String = "", name: String = "") { kind = k; self.value = value; self.name = name }
    init(_ name: String, _ symbol: String, _ key: String, _ mods: String = "⌘") { kind = .keys; self.name = name; self.symbol = symbol; combo = KeyCombo(key, mods) }
    var icon: String { symbol.isEmpty ? kind.symbol : symbol }
    var label: String {
        if !name.isEmpty { return name }
        switch kind {
        case .playPause: return "Play/Pause"; case .nextTrack: return "Next"; case .previousTrack: return "Previous"; case .appWindows: return "App windows"
        case .openApp: return value.isEmpty ? "Open an app" : (FileManager.default.displayName(atPath: value) as NSString).deletingPathExtension
        case .openLink: return URL(string: value.contains("://") ? value : "https://" + value)?.host ?? "Open a link"; case .runShortcut: return value.isEmpty ? "Run a Shortcut" : value
        case .keys: return combo?.title ?? "Shortcut"; case .typeText: return value.isEmpty ? "Type text" : "Type “\(value.prefix(12))”"; default: return kind.title
        }
    }
    static func == (a: PadAction, b: PadAction) -> Bool { a.kind == b.kind && a.name == b.name && a.symbol == b.symbol && a.value == b.value && a.combo == b.combo }
}

/// Ready-made shortcuts people look for by name.
enum Preset { static let keys: [PadAction] = [PadAction("Copy", "doc.on.doc", "c"), PadAction("Paste", "doc.on.clipboard", "v"), PadAction("Undo", "arrow.uturn.backward", "z"), PadAction("Redo", "arrow.uturn.forward", "z", "⌘⇧"), PadAction("New tab", "plus.square.on.square", "t"), PadAction("Close tab", "xmark.square", "w"), PadAction("Back", "chevron.left", "["), PadAction("Forward", "chevron.right", "]"), PadAction("Reload", "arrow.clockwise", "r"), PadAction("Find", "magnifyingglass", "f"), PadAction("Minimize", "minus.square", "m"), PadAction("Full screen", "arrow.up.left.and.arrow.down.right", "f", "⌘⌃"), PadAction("Spotlight", "magnifyingglass.circle", "Space"), PadAction("Screenshot", "camera.viewfinder", "4", "⌘⇧")] }

// MARK: - Sliders

enum SliderKind: String, Codable, CaseIterable, Identifiable {
    case none, volume, brightness, keyboardLight, scroll, zoom, tabs, undo, desktops, arrows, custom
    var id: String { rawValue }
    var title: String {
        switch self { case .none: return "Nothing"; case .volume: return "Volume"; case .brightness: return "Screen brightness"; case .keyboardLight: return "Keyboard light"; case .scroll: return "Scroll"; case .zoom: return "Zoom"; case .tabs: return "Switch tabs"; case .undo: return "Undo and redo"; case .desktops: return "Switch desktops"; case .arrows: return "Arrow keys"; case .custom: return "Two shortcuts of your own" }
    }
    var short: String { switch self { case .brightness: return "Brightness"; case .keyboardLight: return "Keys light"; case .tabs: return "Tabs"; case .undo: return "Undo"; case .desktops: return "Desktops"; case .arrows: return "Arrows"; case .custom: return "Shortcuts"; default: return title } }
    var symbol: String {
        switch self { case .none: return "circle.dashed"; case .volume: return "speaker.wave.2.fill"; case .brightness: return "sun.max.fill"; case .keyboardLight: return "light.max"; case .scroll: return "arrow.up.and.down"; case .zoom: return "plus.magnifyingglass"; case .tabs: return "square.on.square"; case .undo: return "arrow.uturn.backward"; case .desktops: return "rectangle.split.2x1"; case .arrows: return "arrow.left.and.right"; case .custom: return "keyboard" }
    }
    var isLevel: Bool { [.volume, .brightness, .keyboardLight].contains(self) }
    var needsPermission: Bool { self != .none && !isLevel }
    /// Finger travel for one step, in millimetres.
    var step: Double { switch self { case .scroll: return 2; case .desktops: return 18; default: return 8 } }
}
struct PadSlider: Codable, Equatable {
    var kind: SliderKind, name = "", up: KeyCombo?, down: KeyCombo?
    init(_ k: SliderKind) { kind = k }
    init(_ name: String, up: KeyCombo, down: KeyCombo) { kind = .custom; self.name = name; self.up = up; self.down = down }
    var label: String { name.isEmpty ? kind.short : name }
    /// The shortcut for one step. Up is up or right.
    func combo(up isUp: Bool) -> KeyCombo? {
        switch kind {
        case .zoom: return isUp ? KeyCombo("=") : KeyCombo("-"); case .tabs: return KeyCombo("⇥", isUp ? "⌃⇧" : "⌃"); case .undo: return isUp ? KeyCombo("z", "⌘⇧") : KeyCombo("z")
        case .desktops: return KeyCombo(isUp ? "→" : "←", "⌃"); case .arrows: return KeyCombo(isUp ? "→" : "←", ""); case .custom: return isUp ? up : down; default: return nil
        }
    }
}

// MARK: - Layouts

enum Side: String, CaseIterable, Identifiable { case left, right, bottom; var id: String { rawValue }; var title: String { switch self { case .left: return "Left edge"; case .right: return "Right edge"; case .bottom: return "Bottom edge" } } }
enum Zone: Hashable { case side(Side), button(Int), middle }

struct PadLayout: Codable, Equatable {
    var buttons = [PadAction(.previousTrack), PadAction(.playPause), PadAction(.nextTrack)]
    var left = PadSlider(.brightness), right = PadSlider(.volume), bottom = PadSlider(.none), draw = true
    subscript(_ s: Side) -> PadSlider { get { s == .left ? left : s == .right ? right : bottom } set { if s == .left { left = newValue } else if s == .right { right = newValue } else { bottom = newValue } } }
    var needsPermission: Bool { buttons.contains { $0.kind.needsPermission } || Side.allCases.contains { self[$0].kind.needsPermission } }
}
/// Sizes in millimetres, so every part feels the same on any trackpad.
struct PadSizes: Codable, Equatable {
    var side = 14.0, top = 16.0, bottom = 12.0
    static let sideRange = 8.0...25.0, topRange = 10.0...26.0, bottomRange = 8.0...20.0
}
/// Decides where each part is. Touch reading and drawing both use it, so they can never disagree.
struct PadGeometry {
    let size: CGSize, parts: [(zone: Zone, rect: CGRect)]        // millimetres, from the bottom left
    init(_ l: PadLayout, _ s: PadSizes, size: CGSize) {
        self.size = size; let w = size.width, h = size.height
        let top = l.buttons.isEmpty ? 0 : s.top, bottom = l.bottom.kind == .none ? 0 : s.bottom, left = l.left.kind == .none ? 0 : s.side, right = l.right.kind == .none ? 0 : s.side
        var p: [(zone: Zone, rect: CGRect)] = []
        for i in l.buttons.indices { let bw = w / Double(l.buttons.count); p.append((.button(i), CGRect(x: Double(i) * bw, y: h - top, width: bw, height: top))) }
        if left > 0 { p.append((.side(.left), CGRect(x: 0, y: 0, width: left, height: h - top))) }
        if right > 0 { p.append((.side(.right), CGRect(x: w - right, y: 0, width: right, height: h - top))) }
        if bottom > 0 { p.append((.side(.bottom), CGRect(x: left, y: 0, width: w - left - right, height: bottom))) }
        p.append((.middle, CGRect(x: left, y: bottom, width: w - left - right, height: h - top - bottom))); parts = p
    }
    func zone(at p: CGPoint) -> Zone { let q = CGPoint(x: min(size.width - 0.01, max(0, p.x)), y: min(size.height - 0.01, max(0, p.y))); return parts.first { $0.rect.contains(q) }?.zone ?? .middle }
    func rect(_ z: Zone) -> CGRect { parts.first { $0.zone == z }?.rect ?? .zero }
}

struct AppLayout: Codable, Equatable, Identifiable { var bundle: String, name: String, layout: PadLayout, off = false; var id: String { bundle } }

struct PadShape: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var action: PadAction
    var samples: [[CGPoint]]
    var enabled = true
    var anyDirection = true
    static let circle: [CGPoint] = (0...40).map { let a = Double($0) / 40 * 2 * .pi + .pi / 2; return CGPoint(x: cos(a), y: sin(a)) }
    static let starters: [PadShape] = [
        PadShape(name: "Circle", action: PadAction(.missionControl), samples: [circle]),
        PadShape(name: "Tick", action: PadAction(.openApp, value: "/System/Applications/Notes.app"), samples: [[CGPoint(x: 0, y: 0.45), CGPoint(x: 0.33, y: 0), CGPoint(x: 1, y: 1)]]),
        PadShape(name: "Roof", action: PadAction(.appWindows), samples: [[CGPoint(x: 0, y: 0), CGPoint(x: 0.5, y: 1), CGPoint(x: 1, y: 0)]]),
        PadShape(name: "Corner", action: PadAction(.showDesktop), samples: [[CGPoint(x: 0, y: 1), CGPoint(x: 0, y: 0), CGPoint(x: 0.7, y: 0)]])]
}

// MARK: - Settings

enum HUDPlace: String, Codable, CaseIterable, Identifiable { case bottom, pointer, off; var id: String { rawValue }; var title: String { switch self { case .bottom: return "Bottom of the screen"; case .pointer: return "Beside the pointer"; case .off: return "Only for problems" } } }
enum HUDSize: String, Codable, CaseIterable, Identifiable { case small, regular, large; var id: String { rawValue }; var title: String { rawValue.capitalized }; var scale: Double { self == .small ? 0.85 : self == .large ? 1.25 : 1 } }
enum TickStrength: String, Codable, CaseIterable, Identifiable { case off, light, medium, strong; var id: String { rawValue }; var title: String { rawValue.capitalized } }
enum MapDelay: Double, Codable, CaseIterable, Identifiable { case quick = 0.25, normal = 0.4, slow = 0.8, never = 0; var id: Double { rawValue }; var title: String { switch self { case .quick: return "Quickly"; case .normal: return "After a moment"; case .slow: return "After a longer wait"; case .never: return "Never" } } }

struct Config: Codable, Equatable {
    var on = true, key = HoldKey.rightCommand, layout = PadLayout(), sizes = PadSizes(), apps: [AppLayout] = [], shapes = PadShape.starters
    var oneHand = true, speed = 1.0, tick = TickStrength.light, place = HUDPlace.bottom, size = HUDSize.regular, map = MapDelay.normal, strictness = 0.5, menuIcon = true, welcomed = false
    init() {}
    init(from d: Decoder) throws {
        self.init(); let c = try d.container(keyedBy: CodingKeys.self)
        on = c.read(.on, on, d); key = c.read(.key, key, d); layout = c.read(.layout, layout, d); sizes = c.read(.sizes, sizes, d); apps = c.list(.apps, apps, d); shapes = c.list(.shapes, shapes, d); oneHand = c.read(.oneHand, oneHand, d); speed = c.read(.speed, speed, d)
        tick = c.read(.tick, tick, d); place = c.read(.place, place, d); size = c.read(.size, size, d); map = c.read(.map, map, d); strictness = c.read(.strictness, strictness, d); menuIcon = c.read(.menuIcon, menuIcon, d); welcomed = c.read(.welcomed, welcomed, d)
        tidy()
    }
    static let speeds = 0.5...2.0, mostButtons = 8
    /// A file edited by hand can hold anything. Out of range, a slider could press a key thousands of times.
    private mutating func tidy() {
        func fit(_ v: Double, _ r: ClosedRange<Double>, _ other: Double) -> Double { v.isFinite ? min(r.upperBound, max(r.lowerBound, v)) : other }
        speed = fit(speed, Self.speeds, 1); strictness = fit(strictness, 0...1, 0.5); let s = PadSizes()
        sizes = PadSizes(side: fit(sizes.side, PadSizes.sideRange, s.side), top: fit(sizes.top, PadSizes.topRange, s.top), bottom: fit(sizes.bottom, PadSizes.bottomRange, s.bottom))
        layout.buttons = Array(layout.buttons.prefix(Self.mostButtons)); for i in apps.indices { apps[i].layout.buttons = Array(apps[i].layout.buttons.prefix(Self.mostButtons)) }
        var seen = Set<String>(), ids = Set<UUID>(); apps = apps.filter { seen.insert($0.bundle).inserted }
        for i in shapes.indices { shapes[i].samples = Array(shapes[i].samples.filter { $0.count > 1 && $0.allSatisfy { abs($0.x) < 1e6 && abs($0.y) < 1e6 } }.suffix(8)); if !ids.insert(shapes[i].id).inserted { shapes[i].id = UUID() } }
    }
    func app(_ bundle: String?) -> AppLayout? { apps.first { $0.bundle == bundle } }
    var needsPermission: Bool { layout.needsPermission || apps.contains { !$0.off && $0.layout.needsPermission } || shapes.contains { $0.enabled && $0.action.kind.needsPermission } }
}

/// Counts what couldn't be read, so the old file can be kept and the person told.
final class Losses { var n = 0; static let key = CodingUserInfoKey(rawValue: "losses")!; static func add(_ d: Decoder, _ n: Int = 1) { (d.userInfo[key] as? Losses)?.n += n } }
private struct Maybe<T: Decodable>: Decodable { var value: T?; init(from d: Decoder) throws { value = try? T(from: d) } }
/// One thing that can't be read must never take everything around it along.
private extension KeyedDecodingContainer {
    /// Missing means the usual value. Unreadable does too, but is counted.
    func read<T: Decodable>(_ k: Key, _ usual: T, _ d: Decoder) -> T {
        guard contains(k), (try? decodeNil(forKey: k)) != true else { return usual }
        if let v = try? decode(T.self, forKey: k) { return v }; Losses.add(d); return usual
    }
    func list<T: Decodable>(_ k: Key, _ usual: [T], _ d: Decoder) -> [T] {
        let all = read(k, [Maybe<T>]?.none, d); guard let all else { return usual }
        let good = all.compactMap(\.value); if good.count < all.count { Losses.add(d, all.count - good.count) }; return good
    }
}
extension PadAction { init(from d: Decoder) throws { let c = try d.container(keyedBy: CodingKeys.self); self.init(c.read(.kind, .none, d), value: c.read(.value, "", d), name: c.read(.name, "", d)); id = c.read(.id, id, d); symbol = c.read(.symbol, "", d); combo = c.read(.combo, nil, d) } }
extension PadSlider { init(from d: Decoder) throws { let c = try d.container(keyedBy: CodingKeys.self); self.init(c.read(.kind, .none, d)); name = c.read(.name, "", d); up = c.read(.up, nil, d); down = c.read(.down, nil, d) } }
extension PadLayout { init(from d: Decoder) throws { self.init(); let c = try d.container(keyedBy: CodingKeys.self); buttons = c.list(.buttons, buttons, d); left = c.read(.left, left, d); right = c.read(.right, right, d); bottom = c.read(.bottom, bottom, d); draw = c.read(.draw, draw, d) } }
extension PadSizes { init(from d: Decoder) throws { self.init(); let c = try d.container(keyedBy: CodingKeys.self); side = c.read(.side, side, d); top = c.read(.top, top, d); bottom = c.read(.bottom, bottom, d) } }
extension AppLayout { init(from d: Decoder) throws { let c = try d.container(keyedBy: CodingKeys.self), b = try c.decode(String.self, forKey: .bundle); self.init(bundle: b, name: c.read(.name, b, d), layout: c.read(.layout, PadLayout(), d), off: c.read(.off, false, d)) } }
extension PadShape { init(from d: Decoder) throws { let c = try d.container(keyedBy: CodingKeys.self); self.init(name: c.read(.name, "Shape", d), action: c.read(.action, PadAction(.none), d), samples: try c.decode([[CGPoint]].self, forKey: .samples)); id = c.read(.id, id, d); enabled = c.read(.enabled, true, d); anyDirection = c.read(.anyDirection, true, d) } }

final class Store: ObservableObject {
    @Published var config: Config { didSet { if config != oldValue { save(); changed() } } }
    /// Set when the saved file could not be read, in part or whole, or can't be written. The old file is kept.
    @Published private(set) var problem: String?
    var changed: () -> Void = {}
    let url: URL
    private var loadNote: String?, waiting: DispatchWorkItem?
    /// Used on the writer's queue: the file on disk has no copy yet and must not be replaced, and the last try to save failed.
    private var precious = false, unsaved = false
    private let writer = DispatchQueue(label: "settings", qos: .utility)
    init(folder: String? = ProcessInfo.processInfo.environment["MACROPAD_HOME"]) {
        let base = folder.map { URL(fileURLWithPath: $0) } ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(appName)
        url = base.appendingPathComponent("settings.json"); config = Config()
        guard let d = try? Data(contentsOf: url) else {
            if FileManager.default.fileExists(atPath: url.path) { precious = true; loadNote = "Your saved settings couldn't be opened, so \(appName) started fresh. The old file is kept."; problem = loadNote }
            return
        }
        let j = JSONDecoder(), lost = Losses(); j.userInfo[Losses.key] = lost
        // With no room for a copy, the old file itself is kept: it steps aside when the first change is saved.
        func kept() -> String { if let n = Self.keep(d, in: base) { return "kept as \(n)" }; precious = true; return "kept" }
        do { config = try j.decode(Config.self, from: d); if lost.n > 0 { loadNote = "Some of your saved settings couldn't be read. Everything else is here, and the old file is \(kept())." } }
        catch { loadNote = "Your saved settings couldn't be read, so \(appName) started fresh. The old file is \(kept())." }
        problem = loadNote
    }
    private static func spare(_ base: URL, holding d: Data? = nil) -> URL {
        for n in 1...50 { let u = base.appendingPathComponent(n == 1 ? "settings-unreadable.json" : "settings-unreadable-\(n).json"); if !FileManager.default.fileExists(atPath: u.path) || (d != nil && (try? Data(contentsOf: u)) == d) { return u } }
        return base.appendingPathComponent("settings-unreadable-\(UUID().uuidString).json")
    }
    /// Never over an earlier copy. The same file twice needs only one. Nil when it couldn't be copied.
    private static func keep(_ d: Data, in base: URL) -> String? { let u = spare(base, holding: d); return (try? Data(contentsOf: u)) == d || (try? d.write(to: u, options: .atomic)) != nil ? u.lastPathComponent : nil }
    /// Written a moment after the last change and away from the interface, so dragging a control stays smooth.
    private func save() { waiting?.cancel(); let w = DispatchWorkItem { [weak self] in self?.write() }; waiting = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: w) }
    private func write(wait: Bool = false) {
        waiting?.cancel(); waiting = nil; let c = config, job = { [self] () -> Bool in unsaved = !put(c); return !unsaved }
        if wait { written(writer.sync(execute: job)) } else { writer.async { let ok = job(); DispatchQueue.main.async { [weak self] in self?.written(ok) } } }
    }
    private func put(_ c: Config) -> Bool {
        let e = JSONEncoder(), fm = FileManager.default, base = url.deletingLastPathComponent(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? fm.createDirectory(at: base, withIntermediateDirectories: true); guard let d = try? e.encode(c) else { return false }
        guard precious, fm.fileExists(atPath: url.path) else { precious = false; return (try? d.write(to: url, options: .atomic)) != nil }
        // The old file moves only once the new one is whole on the disk. Moving needs no room.
        let new = base.appendingPathComponent("settings-new.json")
        guard (try? d.write(to: new)) != nil, (try? fm.moveItem(at: url, to: Self.spare(base))) != nil else { try? fm.removeItem(at: new); return false }
        precious = false; return rename(new.path, url.path) == 0
    }
    private func written(_ ok: Bool) { let p = ok ? loadNote : "Your settings couldn't be saved. Check that your disk isn't full."; if problem != p { problem = p } }
    /// Before quitting: nothing may be left unwritten.
    func flush() { if waiting != nil || writer.sync(execute: { unsaved }) { write(wait: true) } }
    /// The disk may have room again.
    func retry() { if problem != loadNote { write() } }
}
