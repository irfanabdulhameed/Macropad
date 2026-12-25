import AppKit
import Combine
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let store = Store()
    lazy var engine = Engine(store: store)
    lazy var model = AppModel(store: store, engine: engine)
    lazy var hud = HUDController(engine) { [weak self] in self?.act($0) }
    let watcher = KeyWatcher(), touch = TouchSource.shared, settings = WindowHost(), welcome = WindowHost()
    private var item: NSStatusItem?, bag = Set<AnyCancellable>(), signals: [DispatchSourceSignal] = [], quitting = false
    /// Asked when the Mac wakes: it may have been woken by someone else who is signed in.
    var mine: () -> Bool = { Desk.mine }
    private var rests = 0
    private let env = ProcessInfo.processInfo.environment

    func applicationDidFinishLaunching(_ n: Notification) {
        // Two copies would fight over the pointer.
        if let id = Bundle.main.bundleIdentifier, let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { $0 != .current }), env["MACROPAD_HOME"] == nil { other.activate(); NSApp.terminate(nil); return }
        NSApp.mainMenu = mainMenu(); _ = hud
        engine.tick = { [weak self] firm in guard let self else { return }; self.touch.tick(self.store.config.tick, firm: firm) }
        engine.useful = { [weak self] in guard let self else { return false }; return self.touch.connected || self.model.windows > 0 }
        engine.present = { Desk.open }
        engine.announce = { s in NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: s, .priority: NSAccessibilityPriorityLevel.high.rawValue]) }
        engine.teachable = { [weak self] in self?.settings.window?.isKeyWindow ?? false }; model.windowsChanged = { [weak self] in self?.syncWatcher() }
        let gate = engine.gate; touch.awake = { gate.open() }; watcher.busy = { gate.busy }; engine.syncGate()
        touch.handler = { [weak self] e in guard let self else { return }; if case .began = e { self.engine.look(KeyWatcher.look(), Steady.now) }; self.engine.handle(e) }
        touch.watcher = { [weak self] f, _ in guard let self, self.touch.watching else { return }; let m = self.model, p = f.map(\.at); if m.fingers != p { m.fingers = p } }
        touch.changed = { [weak self] in guard let self else { return }; self.model.connected = self.touch.connected; if !self.model.fingers.isEmpty { self.model.fingers = [] }; self.model.padSize = self.touch.size; if let s = self.touch.size { self.engine.hud.pad = s } else { self.engine.hud.pad = Pad.practice }; self.engine.cancel(); self.syncWatcher() }
        watcher.tick = { [weak self] l, t in guard let self else { return }; self.engine.look(l, t); if self.model.windows > 0 { let h = self.store.config.key.isAlone(l.flags); if self.model.held != h { self.model.held = h } } }
        model.openSettings = { [weak self] in self?.showSettings(.practice) }; model.firstRunInFront = { [weak self] in self?.welcome.window?.isKeyWindow ?? false }; model.firstSteps = { [weak self] in self?.settings.close(); self?.showWelcome() }
        touch.start(); touch.watchConnections(); syncWatcher()
        store.changed = { [weak self] in self?.engine.syncGate(); self?.syncItem(); self?.syncWatcher() }; syncItem(); watchSystem()
        if !store.config.welcomed { showWelcome() } else if !touch.connected, !openedAtLogin, env["MACROPAD_LIVE"] == nil { showSettings(.practice) }
        if CommandLine.arguments.contains("--livecheck") { LiveCheck.run(self) }
    }
    /// With no trackpad, opening the app shows practice. Not at every login, though.
    private var openedAtLogin: Bool { let e = NSAppleEventManager.shared().currentAppleEvent; return e?.eventID == kAEOpenApplication && e?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem) }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { if !hasVisibleWindows { showSettings() }; return true }
    func applicationDidBecomeActive(_ n: Notification) { model.refresh(); store.retry() }
    func applicationShouldTerminate(_ s: NSApplication) -> NSApplication.TerminateReply { quitting = true; return .terminateNow }
    func applicationWillTerminate(_ n: Notification) { store.flush(); engine.cancel(); CGAssociateMouseAndMouseCursorPosition(1) }

    /// The keyboard is only looked at while that could lead to something: the Mac is awake, and there is a trackpad to use or a window that shows the key.
    /// The rest of the time nothing runs at all.
    private func syncWatcher() {
        let wanted = !touch.asleep && env["MACROPAD_NOKEY"] == nil && (model.windows > 0 || (store.config.on && touch.connected))
        guard wanted != watcher.running else { return }
        if wanted { watcher.start() } else { watcher.stop(); engine.rest() }
    }

    /// The pointer must come back whatever happens: sleep, another user, a quit or a crash.
    private func watchSystem() {
        let c = NSWorkspace.shared.notificationCenter
        func on(_ n: Notification.Name, _ f: @escaping () -> Void) { c.addObserver(forName: n, object: nil, queue: .main) { _ in f() } }
        let rest = { [weak self] in guard let self else { return }; self.rests += 1; self.touch.asleep = true; self.engine.unlock(); self.engine.cancel(); self.syncWatcher() }
        let wake = { [weak self] in guard let self else { return }; self.touch.asleep = false; self.syncWatcher() }
        let woken = { [weak self] in if self?.mine() == true { wake() } }
        on(NSWorkspace.willSleepNotification, rest); on(NSWorkspace.screensDidSleepNotification, rest); on(NSWorkspace.sessionDidResignActiveNotification, rest)
        on(NSWorkspace.screensDidWakeNotification, woken); on(NSWorkspace.sessionDidBecomeActiveNotification, wake)
        // Trackpads get new handles after sleep, so the list is rebuilt. Never during sleep: stopping one then has crashed other apps.
        // Asked twice, because the first answer comes while the screen is still being handed over. Not if it has gone back to sleep since.
        on(NSWorkspace.didWakeNotification) { [weak self] in woken(); let n = self?.rests; DispatchQueue.main.asyncAfter(deadline: .now() + 1) { if n == self?.rests { woken() }; self?.touch.start() } }
        for s in [SIGTERM, SIGINT, SIGHUP] { signal(s, SIG_IGN); let d = DispatchSource.makeSignalSource(signal: s, queue: .main); d.setEventHandler { NSApp.terminate(nil) }; d.resume(); signals.append(d) }
        for s in [SIGSEGV, SIGBUS, SIGILL, SIGABRT, SIGTRAP, SIGFPE] { signal(s) { n in CGAssociateMouseAndMouseCursorPosition(1); signal(n, SIG_DFL); raise(n) } }
    }

    // MARK: Menu bar
    private func syncItem() {
        if store.config.menuIcon, item == nil { let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength); i.button?.image = Self.icon(true); i.button?.setAccessibilityLabel(appName); let m = NSMenu(); m.delegate = self; i.menu = m; item = i }
        if !store.config.menuIcon, let i = item { NSStatusBar.system.removeStatusItem(i); item = nil }
        item?.button?.image = Self.icon(store.config.on)
    }
    /// A trackpad with its right edge lit. Outlined only while paused.
    static func icon(_ on: Bool) -> NSImage {
        let i = NSImage(size: NSSize(width: 18, height: 14), flipped: false) { r in
            NSColor.black.setStroke(); NSColor.black.setFill(); let p = NSBezierPath(roundedRect: r.insetBy(dx: 1, dy: 1), xRadius: 3, yRadius: 3); p.lineWidth = 1.4; p.stroke()
            if on { NSBezierPath(roundedRect: NSRect(x: 12.6, y: 3.2, width: 2.2, height: 7.6), xRadius: 1.1, yRadius: 1.1).fill() } else { let l = NSBezierPath(); l.move(to: NSPoint(x: 3, y: 1.5)); l.line(to: NSPoint(x: 15, y: 12.5)); l.lineWidth = 1.4; l.stroke() }
            return true
        }; i.isTemplate = true; return i
    }
    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems(); let c = store.config
        let s = NSMenuItem(title: !c.on ? "Paused" : touch.connected ? "Hold \(c.key.title) to use the pad" : "No trackpad connected", action: nil, keyEquivalent: ""); s.isEnabled = false; m.addItem(s); m.addItem(.separator())
        func add(_ t: String, _ a: Selector, _ k: String = "") { let i = NSMenuItem(title: t, action: a, keyEquivalent: k); i.target = self; m.addItem(i) }
        add(c.on ? "Pause \(appName)" : "Turn \(appName) on", #selector(toggle)); add("Practice…", #selector(openPractice)); add("Settings…", #selector(openSettings), ","); m.addItem(.separator()); add("Quit \(appName)", #selector(quit), "q")
    }
    @objc private func toggle() { store.config.on.toggle(); if !store.config.on { engine.unlock(); engine.cancel() } }
    @objc private func openPractice() { showSettings(.practice) }
    @objc private func openSettings() { showSettings(touch.connected && model.page == .practice ? .pad : nil) }
    @objc private func quit() { NSApp.terminate(nil) }

    // MARK: Windows
    func showSettings(_ p: Page? = nil) {
        if let p { model.page = p }; model.refresh()
        if settings.window == nil { model.windows += 1; settings.onClose = { [weak self] in self?.model.windows -= 1; self?.model.asking = false } }
        settings.show(title: appName, size: SettingsView.size) { SettingsView(model: model, store: store) }
    }
    func showWelcome() {
        if welcome.window == nil { model.outcome = nil; model.windows += 1; welcome.onClose = { [weak self] in guard let self else { return }; self.model.windows -= 1
            // Closing the window means "I know enough". Quitting half way doesn't, so the steps come back next time.
            if !self.quitting { self.store.config.welcomed = true } } }
        welcome.show(title: "Welcome to \(appName)", size: WelcomeView.size) { WelcomeView(model: model, store: store) { [weak self] in self?.welcome.close() } }
    }
    private func act(_ t: HUDView.Tap) {
        switch t {
        case .teach(let s): engine.teachLast(s)
        case .newShape: engine.dismiss(); model.newStroke = engine.lastStroke; showSettings(.shapes)
        case .permission: engine.dismiss(); showSettings(.general); model.asking = true
        }
    }
    /// Without a menu, ⌘C, ⌘W and ⌘Q do nothing in the windows.
    private func mainMenu() -> NSMenu {
        let bar = NSMenu(); func add(_ t: String, _ items: [NSMenuItem]) { let i = NSMenuItem(); let m = NSMenu(title: t); items.forEach(m.addItem); i.submenu = m; bar.addItem(i) }
        let set = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ","); set.target = self
        add(appName, [set, .separator(), NSMenuItem(title: "Quit \(appName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")])
        add("Edit", [NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z"), .separator(), NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"), NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"), NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"), NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")])
        add("Window", [NSMenuItem(title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"), NSMenuItem(title: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")])
        return bar
    }
}

let args = CommandLine.arguments
#if STRESS
if let i = args.firstIndex(of: "--stress"), args.count > i + 1 { Stress.run(args[i + 1], Array(args.dropFirst(i + 2))) }
#endif
if args.contains("--selftest") { exit(SelfTest.run()) }
if args.contains("--screencheck") { ScreenCheck.run(); exit(0) }
if let i = args.firstIndex(of: "--snapshot"), args.count > i + 1 { NSApplication.shared.setActivationPolicy(.prohibited); MainActor.assumeIsolated { Snapshots.run(args[i + 1]) }; exit(0) }
let app = NSApplication.shared, delegate = AppDelegate()
app.setActivationPolicy(.accessory); app.delegate = delegate; app.run()
