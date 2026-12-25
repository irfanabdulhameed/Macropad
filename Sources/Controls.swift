import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct Card<V: View>: View {
    var padding: CGFloat = 14
    @ViewBuilder var content: V
    var body: some View { VStack(alignment: .leading, spacing: 10) { content }.padding(padding).frame(maxWidth: .infinity, alignment: .leading).background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10, style: .continuous)) }
}
struct PageHead: View {
    var title: String, text: String
    var body: some View { VStack(alignment: .leading, spacing: 4) { Text(title).font(.system(size: 20, weight: .semibold)).accessibilityAddTraits(.isHeader); Text(text).font(.system(size: 12.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) } }
}
struct Note: View {
    var symbol: String, text: String, warning: Bool
    init(symbol: String = "info.circle", text: String, warning: Bool = false) { self.symbol = symbol; self.text = text; self.warning = warning }
    var body: some View { HStack(alignment: .firstTextBaseline, spacing: 6) { Image(systemName: symbol).accessibilityHidden(true); Text(text).fixedSize(horizontal: false, vertical: true) }.font(.system(size: 11.5)).foregroundStyle(warning ? Color.warning : Color.secondary) }
}

/// A setting that is on or off, with its switch at the end of the row.
struct SwitchRow: View {
    var title: String
    @Binding var on: Bool
    init(_ title: String, _ on: Binding<Bool>) { self.title = title; _on = on }
    var body: some View { HStack { Text(title); Spacer(); Toggle(title, isOn: $on).toggleStyle(.switch).controlSize(.small).labelsHidden() }.contentShape(Rectangle()) }
}

/// Click, then press the keys. Escape stops.
struct KeyRecorder: View {
    @Binding var combo: KeyCombo?
    @State var recording = false
    @State private var monitor: Any?
    var body: some View {
        HStack(spacing: 6) {
            Button { recording ? stop() : start() } label: { Text(recording ? "Press the keys…" : combo?.title ?? "Record shortcut").frame(minWidth: 96) }.buttonStyle(SmallButtonStyle(prominent: recording))
                .accessibilityLabel(recording ? "Recording. Press the keys, or Escape to stop" : "Shortcut: \(combo?.title ?? "none"). Click to record")
            if combo != nil && !recording { Button { combo = nil } label: { Image(systemName: "xmark") }.buttonStyle(SmallButtonStyle()).help("Clear").accessibilityLabel("Clear shortcut") }
            if recording { Text("Esc stops").font(.system(size: 11)).foregroundStyle(.secondary) }
        }.onDisappear { stop() }
    }
    private func start() {
        withAnimation(Motion.state) { recording = true }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { e in
            if e.type == .leftMouseDown { DispatchQueue.main.async { stop() }; return e }
            let f = UInt64(e.modifierFlags.rawValue) & Keys.all
            if e.keyCode == 53 && f == 0 { stop(); return nil }
            combo = KeyCombo(code: e.keyCode, flags: f); stop(); return nil
        }
    }
    private func stop() { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil; if recording { withAnimation(Motion.state) { recording = false } } }
}

/// Picks one of the person's own Shortcuts.
struct ShortcutPicker: View {
    @Binding var value: String
    @State var names: [String]?
    var body: some View {
        Group {
            if let names {
                if names.isEmpty { HStack { Text("You have no Shortcuts yet.").foregroundStyle(.secondary); Button("Open Shortcuts") { Kit.openURL("shortcuts://") }.buttonStyle(SmallButtonStyle()) } }
                else { Picker("Shortcut", selection: $value) { if value.isEmpty { Text("Choose…").tag("") } else if !names.contains(value) { Text("\(value) (missing)").tag(value) }; ForEach(names, id: \.self) { Text($0).tag($0) } }.labelsHidden().frame(maxWidth: 260, alignment: .leading) }
            } else { HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Looking for your Shortcuts…").foregroundStyle(.secondary) } }
        }.font(.system(size: 12)).onAppear { if names == nil { load() } }
    }
    private func load() {
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts"); p.arguments = ["list"]; p.standardOutput = o; p.standardError = FileHandle.nullDevice
            var out = ""; if (try? p.run()) != nil { out = String(data: o.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "" }
            let l = out.split(separator: "\n").map(String.init).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            DispatchQueue.main.async { names = l }
        }
    }
}

/// Chooses what a button or shape does.
struct ActionEditor: View {
    @Binding var action: PadAction
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Menu {
                    ForEach(ActionKind.groups, id: \.0) { g in Section(g.0) { ForEach(g.1) { k in Button { pick(PadAction(k)) } label: { Label(k.title, systemImage: k.symbol) } } } }
                    Section("Shortcuts") {
                        ForEach(Preset.keys) { a in Button { pick(a) } label: { Label("\(a.name)  \(a.combo?.title ?? "")", systemImage: a.icon) } }
                        Button { pick(PadAction(.keys)) } label: { Label("Record your own…", systemImage: "keyboard") }
                        Button { pick(PadAction(.typeText)) } label: { Label(ActionKind.typeText.title, systemImage: ActionKind.typeText.symbol) }
                    }
                    Section { Button { pick(PadAction(.none)) } label: { Label("Nothing", systemImage: "circle.dashed") } }
                } label: { Label(action.kind == .keys && !action.name.isEmpty ? action.name : action.kind.title.replacingOccurrences(of: "…", with: ""), systemImage: action.icon) }.frame(maxWidth: 230).fixedSize().accessibilityLabel("Action: \(action.label)")
                detail
                Spacer(minLength: 0)
            }
            if action.kind != .none { HStack { Text("Shown as").font(.system(size: 12)).foregroundStyle(.secondary); TextField("Shown as", text: $action.name, prompt: Text(PadAction.unnamed(action).label)).textFieldStyle(.roundedBorder).frame(width: 180) } }
            if action.kind.needsPermission { PermissionLine(model: model) }
        }
    }
    @ViewBuilder private var detail: some View {
        switch action.kind {
        case .openApp: Button(action.value.isEmpty ? "Choose…" : "Change…") { choose() }.buttonStyle(SmallButtonStyle()); if !action.value.isEmpty { Text((action.value as NSString).lastPathComponent).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
        case .openLink: TextField("Link", text: $action.value, prompt: Text("example.com")).textFieldStyle(.roundedBorder).frame(maxWidth: 240)
        case .runShortcut: ShortcutPicker(value: $action.value)
        case .keys: KeyRecorder(combo: Binding(get: { action.combo }, set: { action.combo = $0; if !Preset.keys.contains(where: { $0.name == action.name && $0.combo == action.combo }), Preset.keys.contains(where: { $0.name == action.name }) { action.name = ""; action.symbol = "" } }))
        case .typeText: TextField("Text", text: $action.value, prompt: Text("The text to type")).textFieldStyle(.roundedBorder).frame(maxWidth: 240)
        default: EmptyView()
        }
    }
    func pick(_ a: PadAction) {
        var n = a; n.id = action.id
        // Asked first, so that changing one's mind leaves everything as it was.
        if a.kind == .openApp { guard let u = Chooser.file() else { return }; n.value = u.path }
        withAnimation(Motion.state) { action = n }
    }
    private func choose() { if let u = Chooser.file() { action.value = u.path } }
}
/// Asks for a file. The tests answer for the person.
enum Chooser { static var file: () -> URL? = { let p = NSOpenPanel(); p.canChooseDirectories = true; p.directoryURL = URL(fileURLWithPath: "/Applications"); p.message = "Choose an app, a file or a folder"; return p.runModal() == .OK ? p.url : nil } }
extension PadAction { static func unnamed(_ a: PadAction) -> PadAction { var b = a; b.name = ""; return b } }

/// Appears only next to something that presses keys.
struct PermissionLine: View {
    @ObservedObject var model: AppModel
    var body: some View {
        if model.allowed { Note(symbol: "checkmark.circle", text: "Ready. macOS lets \(appName) press keys.") }
        else { HStack(spacing: 8) { Note(symbol: "lock", text: "Pressing keys for you needs one more step in System Settings.", warning: true); Button("Show me") { model.asking = true }.buttonStyle(SmallButtonStyle()) } }
    }
}

struct PermissionSteps: View {
    @ObservedObject var model: AppModel
    private let poll = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) { Image(systemName: model.allowed ? "checkmark.circle.fill" : "lock.open").font(.system(size: 24)).foregroundStyle(model.allowed ? Color.green : Color.accentColor); Text(model.allowed ? "All set" : "Let \(appName) press keys").font(.system(size: 17, weight: .semibold)) }
            if model.allowed { Text("Shortcuts, scrolling and typing now work from the pad.").fixedSize(horizontal: false, vertical: true) }
            else {
                Text("To press a shortcut for you, \(appName) needs a macOS permission called \(Permission.name). macOS words it strongly, because an app with it could control your Mac. \(appName) uses it only for what you put on the pad: shortcuts, scrolling and typing. It never goes online.").fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 8) { step(1, "Open System Settings with the button below."); step(2, "Find \(appName) in the list. If it's missing, press + and choose it."); step(3, "Turn it on. This page changes by itself when it works.") }
                Text("Volume, brightness, music, Mission Control and opening apps work without this. Nothing stops if you say no.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack { Spacer(); if model.allowed { Button("Done") { model.asking = false }.keyboardShortcut(.defaultAction) } else { Button("Not now") { model.asking = false }.keyboardShortcut(.cancelAction); Button("Open System Settings") { Permission.ask(); Permission.openSettings() }.keyboardShortcut(.defaultAction) } }
        }.font(.system(size: 13)).padding(22).frame(width: 440).onReceive(poll) { _ in model.refresh() }
    }
    private func step(_ n: Int, _ t: String) -> some View { HStack(alignment: .firstTextBaseline, spacing: 8) { Text("\(n)").font(.system(size: 11, weight: .bold)).frame(width: 20, height: 20).background(Color.primary.opacity(0.1), in: Circle()); Text(t).fixedSize(horizontal: false, vertical: true) } }
}

/// A surface to draw on with the mouse. A connected trackpad works too, with the pad key held.
struct DrawPad: View {
    @ObservedObject var model: AppModel
    var ghost: [CGPoint] = [], hint = "Draw here with the mouse", scale = 2.5
    /// Goes up when the finished line should be cleared away. A line that is being drawn stays.
    var round = 0
    var done: ([CGPoint]) -> Void
    @State var points: [CGPoint] = []; @State private var live = false; @GestureState private var touching = false; @State private var me = UUID()
    var body: some View {
        let size = model.padSize ?? Pad.practice, w = size.width * scale, h = size.height * scale
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(live ? 0.09 : 0.06)); RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(live ? Color.accentColor : Color.primary.opacity(0.14))
            if !ghost.isEmpty, !live {
                if points.isEmpty { ShapeThumb(points: ghost, width: 9, start: false).foregroundStyle(Color.primary.opacity(0.1)).padding(30) }
                else { Path { $0.addLines(Recognizer.fit(ghost, over: points).map { CGPoint(x: $0.x * scale, y: h - $0.y * scale) }) }.stroke(Color.primary.opacity(0.14), style: StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round)) }
            }
            if points.isEmpty { Text(model.connected ? "Hold \(model.store.config.key.title) and draw on your trackpad, or draw here with the mouse" : hint).font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(width: w * 0.7).frame(maxHeight: .infinity, alignment: ghost.isEmpty ? .center : .bottom).padding(.bottom, ghost.isEmpty ? 0 : 10) }
            Path { $0.addLines(points.map { CGPoint(x: $0.x * scale, y: h - $0.y * scale) }) }.stroke(Color.accentColor, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
        }
        .frame(width: w, height: h).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)).contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).updating($touching) { _, t, _ in t = true }.onChanged { v in
            if !live { live = true; points = [] }
            points.append(CGPoint(x: min(w, max(0, v.location.x)) / scale, y: (h - min(h, max(0, v.location.y))) / scale))
        }.onEnded { _ in live = false; let p = points; if Recognizer.length(p) > 18 { done(p) } else { points = [] } })
        .onChange(of: round) { _, _ in if !live { points = [] } }
        .onChange(of: touching) { _, t in if !t, live { live = false; points = [] } }      // cut off without a lift
        .onAppear { model.engine.startTeaching(me) { p, _ in points = p; done(p) } }.onDisappear { model.engine.stopTeaching(me) }
        .accessibilityLabel("Drawing area")
    }
}
