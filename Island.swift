// Island.swift — the black "island" that grows out of the Mac's camera notch to show what
// LayoutSwap is doing: the thinking orb while it works, a tick when it is done, the translation
// when it cannot be typed in place, and problems (with a button to fix them).
//
// On a screen without a notch the same island floats just under the menu bar.
// It never takes the keyboard: the app you are typing in stays the active one.

import SwiftUI
import AppKit

enum IslandStage: Equatable { case reading, translating, updating, transcribing }

enum IslandContent: Equatable {
    case hidden
    case working(IslandStage)
    case listening                                   // the microphone is on: a figure that moves with the voice
    case done(String)
    case result(text: String, header: String, canReplace: Bool)
    case message(text: String, symbol: String, warning: Bool, action: String?)

    /// States with buttons: these take mouse clicks and close on Esc or a click elsewhere.
    var interactive: Bool {
        switch self {
        case .result, .message: return true
        default: return false
        }
    }

    var kind: Int {
        switch self {
        case .hidden: return 0
        case .working: return 1
        case .done: return 2
        case .result: return 3
        case .message: return 4
        case .listening: return 5
        }
    }
}

final class IslandModel: ObservableObject {
    @Published var content: IslandContent = .hidden
    @Published var notch: CGSize = .zero             // zero: this screen has no notch
    @Published var topInset: CGFloat = 0             // without a notch: how far below the screen's top edge
    @Published var copied = false
    @Published var heardWords = ""                   // while listening: the words recognized so far
    @Published var replaceTitle = "Replace"
    var still = false                                // previews: draw one fixed frame
    var onReplace: () -> Void = {}
    var onCopy: () -> Void = {}
    var onAction: () -> Void = {}
    var onClose: () -> Void = {}
}

// MARK: - Sizes

enum IslandMetrics {
    static let ear: CGFloat = 7                      // the small outward curves where the island meets the screen edge
    static let canvas = CGSize(width: 700, height: 440)
    static let statusFont = NSFont.systemFont(ofSize: 13, weight: .medium)
    static let resultFont = NSFont.systemFont(ofSize: 14, weight: .regular)
    static let messageFont = NSFont.systemFont(ofSize: 13, weight: .regular)
    static let resultWidth: CGFloat = 460, messageWidth: CGFloat = 400
    static let maxResultText: CGFloat = 230
    static let heardWidth: CGFloat = 210             // room for the words heard so far; fixed, so the island doesn't jump

    static func textHeight(_ text: String, _ font: NSFont, width: CGFloat) -> CGFloat {
        let box = (text as NSString).boundingRect(with: CGSize(width: width, height: 10_000),
                                                  options: [.usesLineFragmentOrigin, .usesFontLeading],
                                                  attributes: [.font: font])
        return ceil(box.height)
    }

    static func textWidth(_ text: String, _ font: NSFont) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    /// The part of the island below the notch (the whole island when there is no notch).
    static func body(for content: IslandContent, notch: CGSize) -> CGSize {
        switch content {
        case .hidden:
            return CGSize(width: notch == .zero ? 120 : notch.width - 6, height: 0)
        case .working(let stage):
            let w = 18 + 24 + 10 + textWidth(statusText(stage), statusFont) + 22
            return CGSize(width: max(w, notch.width + 36), height: 42)
        case .listening:
            return CGSize(width: max(18 + 28 + 10 + heardWidth + 22, notch.width + 36), height: 42)
        case .done(let text):
            let w = 18 + 20 + 9 + textWidth(text, statusFont) + 22
            return CGSize(width: max(w, notch.width + 36), height: 42)
        case .result(let text, _, _):
            let h = min(maxResultText, textHeight(text, resultFont, width: resultWidth - 44))
            return CGSize(width: resultWidth, height: 12 + 16 + 8 + h + 14 + 28 + 16)
        case .message(let text, _, _, let action):
            let h = max(20, textHeight(text, messageFont, width: messageWidth - 40 - 32))
            return CGSize(width: messageWidth, height: 16 + h + (action == nil ? 0 : 14 + 28) + 16)
        }
    }

    static func size(for content: IslandContent, notch: CGSize) -> CGSize {
        let b = body(for: content, notch: notch)
        if content == .hidden { return CGSize(width: b.width, height: notch == .zero ? 30 : max(0, notch.height - 2)) }
        return CGSize(width: b.width, height: b.height + notch.height)
    }

    static func statusText(_ stage: IslandStage) -> String {
        switch stage {
        case .reading: return "Reading"
        case .translating: return "Translating"
        case .updating: return "Updating"
        case .transcribing: return "Transcribing"
        }
    }
}

// MARK: - Shape

/// Hangs from the top of the screen: small outward curves at the top, round corners below.
/// With `ear` 0 it is an ordinary rounded rectangle (the floating island).
struct IslandShape: Shape {
    var ear: CGFloat
    var radius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(ear, radius) }
        set { ear = newValue.first; radius = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        if ear <= 0.01 {
            return Path(roundedRect: r, cornerRadius: min(radius, r.height / 2, r.width / 2), style: .continuous)
        }
        let rad = max(0, min(radius, r.height - ear, (r.width - 2 * ear) / 2))
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + ear, y: r.minY + ear), control: CGPoint(x: r.minX + ear, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + ear, y: r.maxY - rad))
        p.addQuadCurve(to: CGPoint(x: r.minX + ear + rad, y: r.maxY), control: CGPoint(x: r.minX + ear, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - ear - rad, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - ear, y: r.maxY - rad), control: CGPoint(x: r.maxX - ear, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - ear, y: r.minY + ear))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - ear, y: r.minY))
        p.closeSubpath()
        return p
    }
}

// MARK: - Pieces

private struct BlurFade: ViewModifier {
    var active: Bool
    func body(content: Content) -> some View {
        content.blur(radius: active ? 9 : 0).opacity(active ? 0 : 1).scaleEffect(active ? 0.9 : 1)
    }
}

private extension AnyTransition {
    static var blurFade: AnyTransition { .modifier(active: BlurFade(active: true), identity: BlurFade(active: false)) }
}

/// Status words with a slow highlight passing over them.
private struct ShimmerText: View {
    let text: String
    var still = false
    private let font = Font.system(size: 13, weight: .medium)

    var body: some View {
        Text(text).font(font).foregroundColor(.white.opacity(0.58)).overlay {
            if !still {
                GeometryReader { geo in
                    TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
                        let t = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.9) / 1.9
                        let band = max(40, geo.size.width * 0.6)
                        Text(text).font(font).foregroundColor(.white).fixedSize()
                            .mask(alignment: .leading) {
                                LinearGradient(colors: [.clear, .white, .clear], startPoint: .leading, endPoint: .trailing)
                                    .frame(width: band)
                                    .offset(x: -band + (geo.size.width + band) * t)
                            }
                    }
                }
            }
        }
        .fixedSize()
    }
}

private struct IslandButton: ButtonStyle {
    var primary = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(primary ? .black : .white)
            .padding(.horizontal, 14)
            .frame(height: 28)
            .background(Capsule().fill(primary ? Color.white.opacity(configuration.isPressed ? 0.75 : 0.95)
                                               : Color.white.opacity(configuration.isPressed ? 0.26 : 0.14)))
            .contentShape(Capsule())
    }
}

private struct CloseButton: View {
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 9, weight: .bold))
                .foregroundColor(.white.opacity(0.7))
                .frame(width: 20, height: 20)
                .background(Circle().fill(Color.white.opacity(0.14)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help("Close (Esc)")
    }
}

/// Right-to-left for Hebrew and Arabic text, left-to-right otherwise.
private func isRightToLeft(_ text: String) -> Bool {
    for u in text.unicodeScalars {
        switch u.value {
        case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF: return true
        case 0x41...0x5A, 0x61...0x7A, 0xC0...0x24F, 0x370...0x52F: return false
        default: continue
        }
    }
    return false
}

// MARK: - The island

struct IslandView: View {
    @ObservedObject var model: IslandModel

    private var hasNotch: Bool { model.notch != .zero }

    var body: some View {
        let size = IslandMetrics.size(for: model.content, notch: model.notch)
        let ear = hasNotch ? IslandMetrics.ear : 0
        let radius: CGFloat = model.content.interactive ? 24 : (model.content == .hidden ? 9 : 19)
        let shape = IslandShape(ear: ear, radius: radius)
        let hiddenFloating = !hasNotch && model.content == .hidden

        ZStack(alignment: .top) {
            shape.fill(Color.black)
                .overlay { if !hasNotch { shape.stroke(Color.white.opacity(0.13), lineWidth: 1) } }
                .shadow(color: .black.opacity(model.content == .hidden ? 0 : 0.34), radius: 14, y: 7)
            VStack(spacing: 0) {
                Color.clear.frame(height: model.notch.height)
                inner
                    .frame(width: IslandMetrics.body(for: model.content, notch: model.notch).width)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
            .clipShape(shape)
        }
        .frame(width: size.width + 2 * ear, height: size.height)
        .opacity(hiddenFloating ? 0 : 1)
        .scaleEffect(hiddenFloating ? 0.7 : 1, anchor: .top)
        .padding(.top, model.topInset)
        .frame(width: IslandMetrics.canvas.width, height: IslandMetrics.canvas.height, alignment: .top)
    }

    @ViewBuilder private var inner: some View {
        switch model.content {
        case .hidden:
            EmptyView()
        case .working(let stage):
            HStack(spacing: 10) {
                orb(stage)
                ShimmerText(text: IslandMetrics.statusText(stage), still: model.still)
            }
            .frame(height: 42)
            .id("working")
            .transition(.blurFade)
        case .listening:
            HStack(spacing: 10) {
                if model.still { ListeningStill(style: .current, size: 28, level: 0.6) }
                else { ListeningOrb(size: 28, probed: true) }
                heard
            }
            .frame(height: 42)
            .id("listening")
            .transition(.blurFade)
        case .done(let text):
            HStack(spacing: 9) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(Color.black, Color(red: 0.30, green: 0.85, blue: 0.47))
                Text(text).font(.system(size: 13, weight: .medium)).foregroundColor(.white.opacity(0.95)).fixedSize()
            }
            .frame(height: 42)
            .id("done")
            .transition(.blurFade)
        case .result(let text, let header, let canReplace):
            result(text, header, canReplace).id("result").transition(.blurFade)
        case .message(let text, let symbol, let warning, let action):
            message(text, symbol, warning, action).id("message").transition(.blurFade)
        }
    }

    /// While listening: "Listening" until the first words arrive, then the end of what was heard.
    @ViewBuilder private var heard: some View {
        let words = model.heardWords
        if words.isEmpty {
            ShimmerText(text: "Listening", still: model.still)
                .frame(width: IslandMetrics.heardWidth, alignment: .leading)
        } else {
            let rtl = isRightToLeft(words)
            Text(words)
                .font(.system(size: 13, weight: .medium)).foregroundColor(.white.opacity(0.9))
                .lineLimit(1).truncationMode(.head)
                .environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
                .frame(width: IslandMetrics.heardWidth, alignment: rtl ? .trailing : .leading)
        }
    }

    @ViewBuilder private func orb(_ stage: IslandStage) -> some View {
        if model.still {
            OrbStill(mode: stage == .reading ? .wave : .ribbon, size: 24, seconds: 1.4)
        } else {
            OrbView(size: 24, probed: true)   // starts on a random figure each time, then keeps changing
        }
    }

    private func result(_ text: String, _ header: String, _ canReplace: Bool) -> some View {
        let rtl = isRightToLeft(text)
        let textHeight = min(IslandMetrics.maxResultText,
                             IslandMetrics.textHeight(text, IslandMetrics.resultFont, width: IslandMetrics.resultWidth - 44))
        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "character.bubble.fill").font(.system(size: 10)).foregroundColor(.white.opacity(0.45))
                Text(header).font(.system(size: 11, weight: .semibold)).foregroundColor(.white.opacity(0.5))
                Spacer()
                CloseButton { model.onClose() }
            }
            .frame(height: 16)
            .padding(.top, 12)
            Group {
                if model.still {                              // a scroll view does not draw in a still picture
                    resultText(text, rtl).frame(maxHeight: .infinity, alignment: .top).clipped()
                } else {
                    ScrollView(.vertical, showsIndicators: false) { resultText(text, rtl) }
                }
            }
            .frame(height: textHeight)
            .padding(.top, 8)
            HStack(spacing: 8) {
                Spacer()
                if canReplace {
                    Button(model.replaceTitle) { model.onReplace() }.buttonStyle(IslandButton())
                }
                Button {
                    model.onCopy()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: model.copied ? "checkmark" : "doc.on.doc").font(.system(size: 10, weight: .bold))
                        Text(model.copied ? "Copied" : "Copy")
                    }
                }
                .buttonStyle(IslandButton(primary: true))
            }
            .padding(.top, 14)
        }
        .padding(.horizontal, 22)
    }

    private func resultText(_ text: String, _ rtl: Bool) -> some View {
        Text(text)
            .font(.system(size: 14))
            .foregroundColor(.white.opacity(0.96))
            .multilineTextAlignment(.leading)
            .environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
            .frame(maxWidth: .infinity, alignment: rtl ? .trailing : .leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func message(_ text: String, _ symbol: String, _ warning: Bool, _ action: String?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(warning ? Color(red: 1.0, green: 0.80, blue: 0.26) : Color(red: 0.45, green: 0.72, blue: 1.0))
                    .frame(width: 22, height: 20)
                Text(text)
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.94))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                CloseButton { model.onClose() }
            }
            if let action {
                HStack {
                    Spacer()
                    Button(action) { model.onAction() }.buttonStyle(IslandButton(primary: true))
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
    }
}

// MARK: - Window

private final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    /// Stay where we are put — over the menu bar, up against the notch.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Buttons answer the first click even though the island's window is never the active one.
private final class IslandHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Shows and hides the island. Call from any thread.
final class Island {
    static let shared = Island()
    let model = IslandModel()

    private var panel: IslandPanel?
    private var hideTimer: DispatchWorkItem?
    private var closeTimer: DispatchWorkItem?
    private var mouseTimer: Timer?
    private let spring = Animation.spring(response: 0.42, dampingFraction: 0.78)

    /// Main thread only. True while the island has buttons on screen.
    var isInteractive: Bool { model.content.interactive }

    private init() {
        model.onClose = { [weak self] in self?.dismiss() }
    }

    // MARK: Showing

    func working(_ stage: IslandStage) {
        onMain {
            self.set(.working(stage), hideAfter: nil)
        }
    }

    func done(_ text: String) { onMain { self.set(.done(text), hideAfter: 1.25) } }

    /// The microphone is on. `heard` then shows the words as they are recognized.
    func listening() {
        onMain {
            self.model.heardWords = ""
            self.set(.listening, hideAfter: nil)
        }
    }

    func heard(_ words: String) {
        onMain { if self.model.content == .listening, self.model.heardWords != words { self.model.heardWords = words } }
    }

    func result(_ text: String, header: String, canReplace: Bool, replaceTitle: String = "Replace",
                onReplace: @escaping () -> Void = {}) {
        onMain {
            self.model.copied = false
            self.model.replaceTitle = replaceTitle
            self.model.onReplace = { [weak self] in self?.dismiss(); onReplace() }
            self.model.onCopy = { [weak self] in
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(text, forType: .string)
                self?.model.copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { self?.dismiss() }
            }
            self.set(.result(text: text, header: header, canReplace: canReplace), hideAfter: 90)
        }
    }

    func message(_ text: String, symbol: String = "exclamationmark.triangle.fill", warning: Bool = true,
                 action: String? = nil, hideAfter: TimeInterval = 9, onAction: @escaping () -> Void = {}) {
        onMain {
            self.model.onAction = { [weak self] in self?.dismiss(); onAction() }
            self.set(.message(text: text, symbol: symbol, warning: warning, action: action), hideAfter: hideAfter)
        }
    }

    func dismiss() { onMain { self.set(.hidden, hideAfter: nil) } }

    /// Where the island is on screen right now (for "was the click outside it?").
    func screenFrame() -> CGRect {
        guard let panel, panel.isVisible else { return .zero }
        let size = IslandMetrics.size(for: model.content, notch: model.notch)
        let w = size.width + 2 * (model.notch == .zero ? 0 : IslandMetrics.ear)
        return CGRect(x: panel.frame.midX - w / 2, y: panel.frame.maxY - model.topInset - size.height, width: w, height: size.height)
    }

    // MARK: Internals

    private func onMain(_ work: @escaping () -> Void) {
        if Thread.isMainThread { work() } else { DispatchQueue.main.async(execute: work) }
    }

    private func set(_ content: IslandContent, hideAfter: TimeInterval?) {
        hideTimer?.cancel(); hideTimer = nil
        closeTimer?.cancel(); closeTimer = nil
        if case .working = content { FrameProbe.shared.start() }
        else if content == .listening { FrameProbe.shared.start() }
        else if let report = FrameProbe.shared.stop() { log("island: orb \(report)") }

        if content == .hidden {
            guard let panel, panel.isVisible else { return }
            withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) { model.content = .hidden }
            stopMouseTracking()
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.model.content == .hidden else { return }
                self.panel?.orderOut(nil)
            }
            closeTimer = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55, execute: work)
            return
        }

        let panel = self.panel ?? makePanel()
        if !panel.isVisible {
            place(panel)
            model.content = .hidden                           // start from the notch, then spring open
            panel.orderFrontRegardless()
            DispatchQueue.main.async { withAnimation(self.spring) { self.model.content = content } }
        } else {
            withAnimation(spring) { model.content = content }
        }
        if content.interactive { startMouseTracking() } else { stopMouseTracking() }
        #if DEBUG
        debugSnapshot(content)
        #endif
        if let hideAfter {
            let work = DispatchWorkItem { [weak self] in self?.set(.hidden, hideAfter: nil) }
            hideTimer = work
            DispatchQueue.main.asyncAfter(deadline: .now() + hideAfter, execute: work)
        }
    }

    private func makePanel() -> IslandPanel {
        let p = IslandPanel(contentRect: NSRect(origin: .zero, size: IslandMetrics.canvas),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar                                  // above the menu bar, so it can sit on the notch
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.isMovable = false
        p.ignoresMouseEvents = true
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let host = IslandHost(rootView: IslandView(model: model))
        host.frame = NSRect(origin: .zero, size: IslandMetrics.canvas)
        p.contentView = host
        panel = p
        return p
    }

    #if DEBUG
    /// Tests only (`debugSignals` and `debugSnapshotDir`): save pictures of the island's own window,
    /// and nothing else on the screen, shortly after it changes.
    private func debugSnapshot(_ content: IslandContent) {
        let d = UserDefaults.standard
        guard d.bool(forKey: "debugSignals"), let dir = d.string(forKey: "debugSnapshotDir") else { return }
        for (i, delay) in [0.12, 0.7].enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let view = self?.panel?.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
                view.cacheDisplay(in: view.bounds, to: rep)
                let name = "\(Int(Date().timeIntervalSince1970 * 10) % 100000)-kind\(content.kind)-\(i).png"
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name))
            }
        }
    }
    #endif

    /// Top centre of the screen the user is working on.
    private func place(_ panel: NSPanel) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let notch = Island.notchSize(of: screen)
        model.notch = notch
        model.topInset = notch == .zero ? (screen.frame.maxY - screen.visibleFrame.maxY) + 8 : 0
        let c = IslandMetrics.canvas
        panel.setFrame(NSRect(x: screen.frame.midX - c.width / 2, y: screen.frame.maxY - c.height, width: c.width, height: c.height),
                       display: true)
        log("island: screen \(Int(screen.frame.width))x\(Int(screen.frame.height)), notch \(Int(notch.width))x\(Int(notch.height))")
    }

    static func notchSize(of screen: NSScreen) -> CGSize {
        guard screen.safeAreaInsets.top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else {
            return .zero
        }
        let width = screen.frame.width - left.width - right.width
        return width > 20 ? CGSize(width: width, height: screen.safeAreaInsets.top) : .zero
    }

    // The island's window is a wide transparent sheet; it lets every click through except
    // those on the island itself, and only while the island has buttons.
    private func startMouseTracking() {
        guard mouseTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            guard let self, let panel = self.panel else { return }
            let inside = self.screenFrame().insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation)
            if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }
        }
        RunLoop.main.add(timer, forMode: .common)
        mouseTimer = timer
    }

    private func stopMouseTracking() {
        mouseTimer?.invalidate()
        mouseTimer = nil
        panel?.ignoresMouseEvents = true
    }
}
