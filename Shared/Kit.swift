import AppKit
import SwiftUI

/// Timing for every movement in both apps: quick to start, long soft landing, never past the end.
/// SwiftUI's own default is a spring, so animations always name one of these.
enum Motion {
    static var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// Slows every movement down, so a test can photograph one half way through.
    static let pace = Double(ProcessInfo.processInfo.environment["MOTION_PACE"] ?? "1") ?? 1
    static let enter = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.16 * pace)
    static let exit = Animation.timingCurve(0.3, 0, 0.8, 0.5, duration: 0.12 * pace)
    static let state = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.12 * pace)
    static let page = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.2 * pace)
}

enum Kit {
    /// Set while drawing pictures of the interface off screen, where glass can't be drawn.
    static var flat = false
    static func symbol<T>(_ path: String?, _ name: String, _ type: T.Type) -> T? {
        let handle = path.map { dlopen($0, RTLD_NOW) } ?? UnsafeMutableRawPointer(bitPattern: -2)
        guard let handle, let s = dlsym(handle, name) else { return nil }
        return unsafeBitCast(s, to: type)
    }
    static func openURL(_ s: String) {
        #if !STRESS
        if let u = URL(string: s) { NSWorkspace.shared.open(u) }
        #endif
    }
    static func copy(_ s: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(s, forType: .string) }
}

extension Color {
    /// Orange that stays readable as text: plain orange is too pale on white.
    static let warning = Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .systemOrange : NSColor(srgbRed: 0.68, green: 0.32, blue: 0, alpha: 1) })
}

struct Surface: ViewModifier {
    var radius: CGFloat
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if Kit.flat {
            content.background(Color(nsColor: .windowBackgroundColor), in: shape).overlay(shape.strokeBorder(Color.primary.opacity(0.12)))
        } else if #available(macOS 26.0, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content.background(.regularMaterial, in: shape).overlay(shape.strokeBorder(Color.primary.opacity(0.12)))
        }
    }
}
extension View {
    func surface(_ radius: CGFloat) -> some View { modifier(Surface(radius: radius)) }
    /// A crossfade that becomes a plain fade when Reduce Motion is on.
    func appear(from edge: UnitPoint = .top) -> some View {
        transition(Motion.reduced ? .opacity : .asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.97, anchor: edge)), removal: .opacity))
    }
}

/// A row that can be clicked: rest, hover, pressed, focused and disabled all look different.
struct RowButtonStyle: ButtonStyle {
    var radius: CGFloat = 8
    func makeBody(configuration: Configuration) -> some View { Face(c: configuration, radius: radius) }
    private struct Face: View {
        let c: ButtonStyleConfiguration; let radius: CGFloat
        @State private var hover = false
        @Environment(\.isEnabled) private var enabled
        @Environment(\.isFocused) private var focused
        var body: some View {
            c.label
                .contentShape(Rectangle())
                .background(Color.primary.opacity(!enabled ? 0 : c.isPressed ? 0.14 : hover ? 0.07 : 0), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.accentColor, lineWidth: focused ? 2 : 0))
                .opacity(enabled ? 1 : 0.45)
                .animation(Motion.state, value: hover).animation(Motion.state, value: c.isPressed)
                .onHover { hover = $0 }
        }
    }
}

/// Small button with a visible edge, for actions inside a row.
struct SmallButtonStyle: ButtonStyle {
    var prominent = false, danger = false
    func makeBody(configuration: Configuration) -> some View { Face(c: configuration, prominent: prominent, danger: danger) }
    private struct Face: View {
        let c: ButtonStyleConfiguration; let prominent: Bool, danger: Bool
        @State private var hover = false
        @Environment(\.isEnabled) private var enabled
        @Environment(\.isFocused) private var focused
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
            let base: Color = danger ? .red : prominent ? .accentColor : .primary
            let solid = prominent || danger
            c.label
                .font(.system(size: 11, weight: .medium)).lineLimit(1).fixedSize()
                .padding(.horizontal, 9).frame(minWidth: 26, minHeight: 24)
                .foregroundStyle(solid ? Color.white : Color.primary)
                .background(base.opacity(solid ? (c.isPressed ? 0.75 : hover ? 0.88 : 1) : (c.isPressed ? 0.2 : hover ? 0.14 : 0.08)), in: shape)
                .overlay(shape.inset(by: -2).strokeBorder(Color.accentColor.opacity(focused ? 0.7 : 0), lineWidth: 2))
                .contentShape(Rectangle()).opacity(enabled ? 1 : 0.4)
                .animation(Motion.state, value: hover).animation(Motion.state, value: c.isPressed)
                .onHover { hover = $0 }
        }
    }
}

/// Asks once more, in place, before doing something that can't be undone.
struct ConfirmButton: View {
    var title: String, question: String, action: () -> Void
    @State private var asking: Bool
    @State private var token = 0
    init(_ title: String, confirm question: String, asking: Bool = false, action: @escaping () -> Void) {
        self.title = title; self.question = question; self.action = action; _asking = State(initialValue: asking)
    }
    var body: some View {
        HStack(spacing: 4) {
            if asking {
                Button("Keep") { withAnimation(Motion.state) { asking = false } }.buttonStyle(SmallButtonStyle())
                Button(question) { asking = false; action() }.buttonStyle(SmallButtonStyle(danger: true))
            } else {
                Button(title) {
                    withAnimation(Motion.state) { asking = true }
                    token += 1; let t = token
                    DispatchQueue.main.asyncAfter(deadline: .now() + 5) { if t == token { withAnimation(Motion.state) { asking = false } } }
                }.buttonStyle(SmallButtonStyle())
            }
        }
    }
}

/// Message for a part that has nothing to show yet: what it is, why, and what to do.
struct EmptyNote<Actions: View>: View {
    var symbol: String, title: String, text: String
    @ViewBuilder var actions: Actions
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 22, weight: .light)).foregroundStyle(.secondary).padding(.bottom, 2).accessibilityHidden(true)
            Text(title).font(.system(size: 13, weight: .semibold))
            Text(text).font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) { actions }.padding(.top, 6)
        }
        .frame(maxWidth: .infinity).padding(.horizontal, 20).padding(.vertical, 18)
    }
}
extension EmptyNote where Actions == EmptyView {
    init(symbol: String, title: String, text: String) { self.init(symbol: symbol, title: title, text: text) { EmptyView() } }
}

/// Opens an ordinary window from an app that has no Dock icon, and hides the Dock icon again when it closes.
final class WindowHost: NSObject, NSWindowDelegate {
    private(set) var window: NSWindow?
    var onClose: () -> Void = {}
    func show<V: View>(title: String, size: NSSize, resizable: Bool = false, @ViewBuilder _ content: () -> V) {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: resizable ? [.titled, .closable, .miniaturizable, .resizable] : [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            w.title = title; w.isReleasedWhenClosed = false; w.delegate = self
            w.contentView = NSHostingView(rootView: AnyView(content()))
            w.setContentSize(size); w.center()
            window = w
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
    func close() { window?.close() }
    /// Takes the content out of a window. SwiftUI never forgets a drag that wasn't finished, and then ignores the mouse in every later window.
    /// So the views go first, which cancels what they were doing, and only then the button is reported as lifted.
    /// Only for a window that is closing under the mouse: the lift ends any drag going on, in whichever window it is.
    static func empty(_ w: NSWindow, pressed: Bool = NSEvent.pressedMouseButtons & 1 == 1) {
        if pressed, let h = w.contentView as? NSHostingView<AnyView> {
            h.rootView = AnyView(EmptyView()); h.layoutSubtreeIfNeeded()
            if let e = NSEvent.mouseEvent(with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0) { w.sendEvent(e) }
        }
        w.contentView = nil
    }
    func windowWillClose(_ notification: Notification) {
        if let window { Self.empty(window) }; window = nil
        onClose()
        if !NSApp.windows.contains(where: { $0.isVisible && $0.styleMask.contains(.titled) && $0 !== notification.object as? NSWindow }) { NSApp.setActivationPolicy(.accessory) }
    }
}

/// Draws a view to a PNG without showing it. Used to look at every state.
enum Picture {
    @MainActor static func save<V: View>(_ view: V, size: NSSize?, dark: Bool, to path: String) {
        let root = view.environment(\.colorScheme, dark ? .dark : .light)
        let host = NSHostingView(rootView: root)
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let s = size ?? host.fittingSize
        let w = NSWindow(contentRect: NSRect(origin: NSPoint(x: -9000, y: -9000), size: s), styleMask: [.borderless], backing: .buffered, defer: false)
        w.appearance = host.appearance; w.isReleasedWhenClosed = false; w.backgroundColor = dark ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.82, alpha: 1)
        w.contentView = host; host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.12))
        let px = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(s.width * 2), pixelsHigh: Int(s.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        px.size = s
        host.cacheDisplay(in: host.bounds, to: px)
        try? px.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        w.contentView = nil; w.close()
    }
}
