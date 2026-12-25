import AppKit

enum Permission {
    static var granted: Bool { CGPreflightPostEventAccess() }
    /// macOS has renamed this three times. Say the name the person will actually see.
    static var name: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return v.majorVersion > 27 || (v.majorVersion == 27 && v.minorVersion >= 3) ? "System & App Protection Override" : v.majorVersion == 27 ? "Device Control and Data Access" : "Accessibility"
    }
    static func openSettings() {
        #if !STRESS
        Kit.openURL("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        #endif
    }
    /// Puts the app on the list. macOS shows its own question.
    static func ask() {
        #if !STRESS
        CGRequestPostEventAccess()
        #endif
    }
}

/// Whether the person who set this up is at the Mac. macOS reports touches on the lock screen too, and anyone walking past could run what is set up here.
enum Desk {
    static var open: Bool { open(CGSessionCopyCurrentDictionary() as? [String: Any]) }
    static func open(_ d: [String: Any]?) -> Bool { d?["CGSSessionScreenIsLocked"] as? Bool != true && mine(d) }
    /// Locked or not, this person's session is the one on the screen.
    static var mine: Bool { mine(CGSessionCopyCurrentDictionary() as? [String: Any]) }
    static func mine(_ d: [String: Any]?) -> Bool { d?["kCGSSessionOnConsoleKey"] as? Bool != false }
}

/// Carries out actions. Returns nil when it worked, or a short plain reason.
final class Runner {
    enum Problem: Equatable { case permission, reason(String) }
    var intercept: ((String) -> Void)?
    /// Tests set this to look at both sides of the permission.
    var allowed: () -> Bool = { Permission.granted }
    /// Our own key presses must not count as the person typing.
    var pressed: () -> Void = {}
    private var recent: [NSRunningApplication] = []
    private static let frameworks = "/System/Library/PrivateFrameworks/"

    init() {
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, a.activationPolicy == .regular, a != .current else { return }
            self?.recent.removeAll { $0 == a || $0.isTerminated }; self?.recent.insert(a, at: 0)
        }
    }
    /// In practice, shortcuts are shown but not pressed: they would land in Macropad's own window.
    func run(_ a: PadAction, practice: Bool = false) -> Problem? {
        if a.kind.needsPermission && !practice && !allowed() { return .permission }
        if a.kind == .keys, a.combo == nil { return .reason("No shortcut set yet") }
        if [.openApp, .openLink, .runShortcut, .typeText].contains(a.kind), a.value.isEmpty { return .reason("Nothing chosen yet") }
        if a.kind == .openApp, !FileManager.default.fileExists(atPath: a.value) { return .reason("It isn't there any more") }
        if practice && a.kind.needsPermission { return nil }
        if let intercept { intercept(a.kind == .keys ? "keys \(a.combo!.title)" : a.kind.rawValue); return nil }
        switch a.kind {
        case .none: break
        case .playPause: return media(2, key: 16); case .nextTrack: return media(4, key: 17); case .previousTrack: return media(5, key: 18); case .mute: Volume.muted.toggle()
        case .missionControl: return dock("com.apple.expose.awake"); case .appWindows: return dock("com.apple.expose.front.awake"); case .showDesktop: return dock("com.apple.showdesktop.awake")
        case .lockScreen: guard let f = Kit.symbol(Self.frameworks + "login.framework/login", "SACLockScreenImmediate", (@convention(c) () -> Int32).self) else { return .reason("Not available on this macOS") }; _ = f()
        case .lastApp: let front = NSWorkspace.shared.frontmostApplication; guard let app = recent.first(where: { !$0.isTerminated && $0 != front }), let u = app.bundleURL else { return .reason("No other app used yet") }; NSWorkspace.shared.openApplication(at: u, configuration: .init())
        case .openApp: NSWorkspace.shared.open(URL(fileURLWithPath: a.value))
        case .openLink: guard let u = URL(string: a.value.contains("://") ? a.value : "https://" + a.value), u.host != nil || u.scheme != "https" else { return .reason("That isn't a link") }; NSWorkspace.shared.open(u)
        case .runShortcut: let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts"); p.arguments = ["run", a.value]; do { try p.run() } catch { return .reason("The Shortcut didn't start") }
        case .keys: press(a.combo!); case .typeText: type(a.value)
        }
        return nil
    }
    func step(_ s: PadSlider, up: Bool, practice: Bool = false) -> Problem? {
        if practice { return s.kind == .custom && s.combo(up: up) == nil ? .reason("No shortcut set yet") : nil }
        guard allowed() else { return .permission }
        if s.kind == .scroll { if let intercept { intercept("scroll \(up ? "up" : "down")") } else { pressed(); let e = CGEvent(scrollWheelEvent2Source: CGEventSource(stateID: .privateState), units: .line, wheelCount: 1, wheel1: up ? 2 : -2, wheel2: 0, wheel3: 0); e?.flags = []; e?.post(tap: .cghidEventTap) }; return nil }
        guard let c = s.combo(up: up) else { return .reason("No shortcut set yet") }
        if let intercept { intercept("keys \(c.title)") } else { press(c) }; return nil
    }
    func press(_ c: KeyCombo) {
        pressed()
        // A private source, so the key being held down isn't mixed into the shortcut.
        let src = CGEventSource(stateID: .privateState), code = c.virtualKey; var f = CGEventFlags(rawValue: c.flags); if (123...126).contains(code) { f.insert([.maskSecondaryFn, .maskNumericPad]) }
        for down in [true, false] { let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down); e?.flags = f; e?.post(tap: .cghidEventTap) }
    }
    private func type(_ s: String) {
        pressed(); defer { pressed() }; let src = CGEventSource(stateID: .privateState)      // a long text outlasts one reset
        for ch in s { let u = Array(String(ch).utf16); for down in [true, false] { let e = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: down); e?.keyboardSetUnicodeString(stringLength: u.count, unicodeString: u); e?.flags = []; e?.post(tap: .cghidEventTap) } }
    }
    private func dock(_ name: String) -> Problem? { guard let f = Kit.symbol(nil, "CoreDockSendNotification", (@convention(c) (CFString, Int32) -> Void).self) else { return .reason("Not available on this macOS") }; f(name as CFString, 0); return nil }
    private func media(_ command: Int32, key: Int) -> Problem? {
        if allowed() {      // the real media key works with every player
            for down in [true, false] { NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: down ? 0xA00 : 0xB00), timestamp: 0, windowNumber: 0, context: nil, subtype: 8, data1: (key << 16) | ((down ? 0xA : 0xB) << 8), data2: -1)?.cgEvent?.post(tap: .cghidEventTap) }
            return nil
        }
        guard let f = Kit.symbol(Self.frameworks + "MediaRemote.framework/MediaRemote", "MRMediaRemoteSendCommand", (@convention(c) (Int32, CFDictionary?) -> Bool).self) else { return .reason("Not available on this macOS") }
        return f(command, nil) ? nil : .reason("No music app answered")
    }
}
