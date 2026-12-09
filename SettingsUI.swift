// SettingsUI.swift — the Settings window (General, Shortcuts, Translation, About) and the
// Welcome window. Both are ordinary windows: nothing here is modal, so the shortcuts keep
// working while they are open.

import SwiftUI
import AppKit
import ServiceManagement

var appVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.3" }

enum SettingsPane: String, CaseIterable, Identifiable {
    case general, shortcuts, translation, about
    var id: String { rawValue }
    var title: String {
        switch self {
        case .general: return "General"
        case .shortcuts: return "Shortcuts"
        case .translation: return "Translation"
        case .about: return "About"
        }
    }
    var symbol: String {
        switch self {
        case .general: return "gearshape.fill"
        case .shortcuts: return "command"
        case .translation: return "character.bubble.fill"
        case .about: return "info.circle.fill"
        }
    }
    var tint: Color {
        switch self {
        case .general: return Color(nsColor: .systemGray)
        case .shortcuts: return Color(nsColor: .systemIndigo)
        case .translation: return Color(nsColor: .systemBlue)
        case .about: return Color(nsColor: .systemTeal)
        }
    }
}

struct LayoutChoice: Identifiable, Equatable { let id: String; let name: String }
/// Where a language's speech is recognized: 0 on this Mac, 1 by Apple, 2 macOS has no recognition for it.
struct SpeechPlace: Identifiable, Equatable { let id: String; let name: String; let place: Int }

enum TestState: Equatable { case idle, running, ok(String), failed(String) }

// MARK: - What the windows show (filled in from the app)

final class SettingsModel: ObservableObject {
    @Published var pane: SettingsPane = .general
    /// False while the window can't be seen (minimized, covered, on another desktop): its orbs stand still.
    @Published var settingsSeen = true
    @Published var welcomeSeen = true
    @Published var layouts: [LayoutChoice] = []
    @Published var firstID = ""
    @Published var secondID = ""
    @Published var shortcutTitles = ["", "", ""]          // 0 = Convert, 1 = Translate, 2 = Dictate
    @Published var shortcutIsDefault = [true, true, true]
    @Published var speech: [SpeechPlace] = []            // where the voice is recognized, for the two chosen languages
    @Published var recording: Int?
    @Published var shortcutProblem: String?
    @Published var loginOn = false
    @Published var trusted = false
    @Published var provider = Provider.current
    @Published var hasKey = false
    @Published var keyDraft = ""
    @Published var replacingKey = false
    @Published var keyProblem: String?
    @Published var model = ""
    @Published var typingModel = false
    @Published var baseURL = ""
    @Published var notice: String?
    @Published var test: TestState = .idle
    @Published var firstRun = false
    @Published var loginChoice = true                     // the Welcome window's "Open at login", first run only

    var pairTitle: String? {
        guard let a = layouts.first(where: { $0.id == firstID }), let b = layouts.first(where: { $0.id == secondID }) else { return nil }
        return "\(a.name) ⇄ \(b.name)"
    }
}

// MARK: - Small pieces

private struct VisualEffect: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .followsWindowActiveState
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.material = material }
}

/// A System Settings style icon: a white symbol on a small coloured tile.
private struct IconTile: View {
    var symbol: String
    var tint: Color
    var size: CGFloat = 22
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
            .fill(tint.gradient)
            .frame(width: size, height: size)
            .overlay(Image(systemName: symbol).font(.system(size: size * 0.54, weight: .semibold)).foregroundColor(.white))
    }
}

/// Text under a group of settings.
private func footnote(_ text: String) -> some View {
    Text(text).font(.system(size: 11.5)).foregroundColor(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading).multilineTextAlignment(.leading)
}

/// A shortcut drawn as a key: "⌃R".
private struct Keycap: View {
    var text: String
    var dark = false
    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .medium, design: .rounded))
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(dark ? Color.white.opacity(0.12) : Color.primary.opacity(0.07)))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(dark ? Color.white.opacity(0.18) : Color.primary.opacity(0.12), lineWidth: 0.5))
    }
}

/// The orb in the colour that suits the window: light dots on dark, dark dots on light.
private struct ThemedOrb: View {
    var size: CGFloat
    var paused = false
    @Environment(\.colorScheme) private var scheme
    var body: some View { OrbView(size: size, ink: scheme == .dark ? .onDark : .onLight, paused: paused) }
}

// MARK: - Settings window

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject var updater: Updater
    let actions: WindowActions
    static let size = NSSize(width: 720, height: 540)

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider().ignoresSafeArea()
            detail
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .onChange(of: model.pane) { _ in actions.stopRecording() }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 9) {
                ThemedOrb(size: 30, paused: !model.settingsSeen)
                VStack(alignment: .leading, spacing: 0) {
                    Text(appName).font(.system(size: 13, weight: .semibold))
                    Text("Version" + " " + appVersion).font(.system(size: 11)).foregroundColor(.secondary)
                }
            }
            .padding(.horizontal, 8).padding(.bottom, 12)

            ForEach(SettingsPane.allCases) { pane in
                Button { model.pane = pane } label: {
                    HStack(spacing: 8) {
                        IconTile(symbol: pane.symbol, tint: pane.tint)
                        Text(pane.title).font(.system(size: 13))
                        Spacer(minLength: 0)
                        if pane == .about, case .available = updater.state {
                            Circle().fill(Color.red).frame(width: 7, height: 7)
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .foregroundColor(model.pane == pane ? .white : .primary)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(model.pane == pane ? Color.accentColor : Color.clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.top, 50)
        .frame(width: 200)
        .frame(maxHeight: .infinity)
        .background(VisualEffect(material: .sidebar))
    }

    private var detail: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(model.pane.title)
                .font(.system(size: 20, weight: .semibold))
                .padding(.horizontal, 26).padding(.top, 18).padding(.bottom, 2)
            Group {
                switch model.pane {
                case .general: general
                case .shortcuts: shortcuts
                case .translation: translation
                case .about: about
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: General

    private var general: some View {
        Form {
            Section {
                if model.layouts.count < 2 {
                    Label("Add a second keyboard language in System Settings to get started.", systemImage: "keyboard")
                        .foregroundColor(.secondary)
                } else {
                    Picker("First language", selection: Binding(get: { model.firstID }, set: { actions.pickLayout(0, $0) })) {
                        ForEach(model.layouts) { Text($0.name).tag($0.id) }
                    }
                    Picker("Second language", selection: Binding(get: { model.secondID }, set: { actions.pickLayout(1, $0) })) {
                        ForEach(model.layouts) { Text($0.name).tag($0.id) }
                    }
                }
                LabeledContent("Keyboard languages") {
                    Button("Add in System Settings…") { actions.openKeyboardSettings() }
                }
            } header: {
                Text("Languages")
            } footer: {
                footnote("Convert and Translate work between these two. Any keyboard language you have added on this Mac can be used.")
            }

            if !model.speech.isEmpty {
                Section {
                    ForEach(model.speech) { s in
                        LabeledContent(s.name) {
                            switch s.place {
                            case 0: Label("On this Mac", systemImage: "checkmark.circle.fill").foregroundColor(.green)
                            case 1:
                                HStack(spacing: 8) {
                                    Text("Through Apple").foregroundColor(.secondary)
                                    Button("Get It on This Mac…") { actions.openDictationSettings() }
                                }
                            default: Text("No speech recognition in macOS").foregroundColor(.secondary)
                            }
                        }
                    }
                } header: {
                    Text("Dictation")
                } footer: {
                    footnote(model.speech.contains { $0.place == 1 }
                             ? "A language that is on this Mac is recognized here, and the sound never leaves it. For the others macOS sends the sound to Apple, which needs the internet and Dictation switched on. To get one onto this Mac, turn on Dictation in System Settings › Keyboard and add the language there; macOS downloads the languages it can recognize on the Mac."
                             : "Speech is recognized by macOS on this Mac; the sound never leaves it.")
                }
            }

            Section {
                Toggle("Open at login", isOn: Binding(get: { model.loginOn }, set: { actions.setLogin($0) }))
            }

            Section {
                LabeledContent {
                    if model.trusted {
                        Label("Allowed", systemImage: "checkmark.circle.fill").foregroundColor(.green)
                    } else {
                        Button("Open System Settings…") { actions.openAccessibility() }
                    }
                } label: {
                    Text("Accessibility")
                    if !model.trusted {
                        Text("Needed to read and re-type text.").foregroundColor(.orange)
                    }
                }
            } header: {
                Text("Permission")
            }
        }
    }

    // MARK: Shortcuts

    private var shortcuts: some View {
        Form {
            Section {
                recorderRow(0, title: "Convert",
                            detail: "Re-types text written with the wrong keyboard.")
                recorderRow(1, title: "Translate",
                            detail: "Replaces the text with its translation.")
                recorderRow(2, title: "Dictate",
                            detail: "Hold and speak: writes what you said in your other language.")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if let problem = model.shortcutProblem {
                        Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundColor(.red)
                    }
                    Text("Click a shortcut, then press the keys you want: any key with ⌘, ⌃ or ⌥, or F1–F20 alone. Esc cancels.")
                    Text("Pressing Convert again right after a conversion puts the text back.")
                    Text("Dictate: hold the shortcut while you speak and let go — or tap it, speak, and tap again. Esc cancels. "
                         + "General shows where each language's speech is recognized.")
                }
                .font(.system(size: 11.5)).foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .multilineTextAlignment(.leading)
            }
        }
    }

    private func recorderRow(_ which: Int, title: String, detail: String) -> some View {
        let recording = model.recording == which
        return LabeledContent {
            HStack(spacing: 6) {
                if !model.shortcutIsDefault[which] && !recording {
                    Button { actions.resetShortcut(which) } label: { Image(systemName: "arrow.counterclockwise") }
                        .buttonStyle(.borderless)
                        .help("Back to the default shortcut")
                }
                Button { recording ? actions.stopRecording() : actions.startRecording(which) } label: {
                    Text(recording ? "Press shortcut…" : model.shortcutTitles[which])
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .frame(minWidth: 96)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .foregroundColor(recording ? .accentColor : .primary)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(recording ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.06)))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(recording ? Color.accentColor : Color.primary.opacity(0.12), lineWidth: recording ? 1.5 : 0.5))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        } label: {
            Text(title)
            Text(detail)
        }
    }

    // MARK: Translation

    private var translation: some View {
        Form {
            if let notice = model.notice {
                Section {
                    Label(notice, systemImage: "exclamationmark.triangle.fill").foregroundColor(.orange)
                }
            }
            Section {
                Picker("Provider", selection: Binding(get: { model.provider }, set: { actions.setProvider($0) })) {
                    ForEach(Provider.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                if model.provider == .custom {
                    TextField("Server address", text: Binding(get: { model.baseURL }, set: { actions.setBaseURL($0) }),
                              prompt: Text(verbatim: "https://openrouter.ai/api/v1"))
                }
            } footer: {
                footnote("Translation uses your own account with the provider you choose.")
            }

            Section {
                if model.hasKey && !model.replacingKey {
                    LabeledContent {
                        Button("Replace…") { model.replacingKey = true; model.keyDraft = "" }
                        Button("Remove", role: .destructive) { actions.removeKey() }
                    } label: {
                        Label("Key saved in this Mac's Keychain", systemImage: "checkmark.seal.fill")
                            .foregroundColor(.green)
                    }
                } else {
                    HStack {
                        SecureField("API key", text: $model.keyDraft,
                                    prompt: Text(model.provider == .custom ? "Optional — leave empty for a local server"
                                                                             : "Paste your key"))
                            .onSubmit { actions.saveKey() }
                        Button("Save") { actions.saveKey() }
                            .disabled(model.keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if model.replacingKey { Button("Cancel") { model.replacingKey = false; model.keyDraft = "" } }
                    }
                    if let url = model.provider.keyURL {
                        Link("Get a key from \(model.provider.title)" + " ↗", destination: url)
                    }
                }
                if let problem = model.keyProblem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundColor(.red)
                }
            } footer: {
                footnote("The key stays in the macOS Keychain. Your text goes straight from this Mac to the provider — nowhere else.")
            }

            Section {
                if model.provider.models.isEmpty || model.typingModel {
                    TextField("Model", text: Binding(get: { model.model }, set: { actions.setModel($0) }),
                              prompt: Text(verbatim: model.provider.defaultModel.isEmpty ? "model-name" : model.provider.defaultModel))
                    if !model.provider.models.isEmpty {
                        Button("Choose from the list") { actions.setModel(model.provider.defaultModel); model.typingModel = false }
                            .buttonStyle(.link)
                    }
                } else {
                    Picker("Model", selection: Binding(get: { model.model }, set: { $0 == "…" ? (model.typingModel = true) : actions.setModel($0) })) {
                        ForEach(Array(model.provider.models.enumerated()), id: \.element) { i, name in
                            Text(i == 0 ? name + "  — fastest" : name).tag(name)
                        }
                        Divider()
                        Text("Other…").tag("…")
                    }
                }
                LabeledContent {
                    switch model.test {
                    case .idle: EmptyView()
                    case .running: ProgressView().controlSize(.small)
                    case .ok(let text): Label(text, systemImage: "checkmark.circle.fill").foregroundColor(.green).lineLimit(2)
                    case .failed(let text): Label(text, systemImage: "xmark.octagon.fill").foregroundColor(.red).lineLimit(3)
                    }
                    Button("Test") { actions.runTest() }.disabled(model.test == .running)
                } label: {
                    Text("Try it")
                    Text("Translates two words with your key.")
                }
            } footer: {
                footnote("The first model in the list is the fastest and cheapest; the others are smarter but slower.")
            }
        }
    }

    // MARK: About

    private var about: some View {
        Form {
            Section {
                HStack(spacing: 18) {
                    ThemedOrb(size: 84, paused: !model.settingsSeen)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(appName).font(.system(size: 22, weight: .semibold))
                        Text("Version" + " " + appVersion).foregroundColor(.secondary)
                        Text("Fixes text typed in the wrong keyboard language, and translates it.")
                            .font(.system(size: 12)).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 6)
            }

            Section {
                LabeledContent {
                    switch updater.state {
                    case .checking, .downloading: ProgressView().controlSize(.small)
                    case .available(let v):
                        Button("Update to \(v)") { updater.install() }.buttonStyle(.borderedProminent)
                    default: Button("Check Now") { updater.check(manual: true) }
                    }
                } label: {
                    Text("Updates")
                    Text(updateStatus).foregroundColor(updateIsProblem ? .orange : .secondary)
                }
                Toggle("Check for updates automatically",
                       isOn: Binding(get: { updater.automatic }, set: { updater.automatic = $0 }))
            } footer: {
                footnote("Once a day LayoutSwap asks GitHub for the newest version number. Nothing about you or your text is sent.")
            }

            Section {
                LabeledContent("Help") {
                    Button("How to Use…") { actions.showWelcome() }
                    Button("Website") { actions.open("https://github.com/odedsabah/LayoutSwap") }
                    Button("Show Log") { actions.showLog() }
                }
            }
        }
    }

    private var updateStatus: String {
        switch updater.state {
        case .idle: return "Not checked yet."
        case .checking: return "Checking…"
        case .upToDate: return "LayoutSwap is up to date."
        case .available(let v): return "Version \(v) is available."
        case .downloading(let v): return "Installing version \(v)…"
        case .failed(let why): return why
        }
    }
    private var updateIsProblem: Bool { if case .failed = updater.state { return true } else { return false } }
}

// MARK: - Welcome window (always dark)

struct WelcomeView: View {
    @ObservedObject var model: SettingsModel
    let actions: WindowActions
    static let size = NSSize(width: 500, height: 624)

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                RadialGradient(colors: [Color(red: 0.35, green: 0.42, blue: 1).opacity(0.28), .clear],
                               center: .center, startRadius: 4, endRadius: 150)
                    .frame(width: 320, height: 230)
                OrbView(size: 150, paused: !model.welcomeSeen)
            }
            .frame(height: 196)
            .padding(.top, 26)

            Text(appName).font(.system(size: 28, weight: .semibold))
            Text("Typed in the wrong language? One shortcut fixes it.")
                .font(.system(size: 14)).foregroundColor(.white.opacity(0.62))
                .padding(.top, 3).padding(.bottom, 20)

            VStack(spacing: 8) {
                step(1, "hand.raised.fill", .systemBlue,
                     title: "Allow Accessibility",
                     detail: "LayoutSwap needs it to read and re-type your text.",
                     done: model.trusted, button: "Allow…") { actions.askAccessibility() }
                step(2, "keyboard.fill", .systemIndigo,
                     title: "Your two languages",
                     detail: model.pairTitle ?? "Add a second keyboard language in System Settings.",
                     done: model.pairTitle != nil, button: model.pairTitle == nil ? "Add…" : "Change…", always: true) {
                    model.pairTitle == nil ? actions.openKeyboardSettings() : actions.showSettings(.general)
                }
                step(3, "key.fill", .systemOrange,
                     title: "Translation — optional",
                     detail: "Add your own Gemini, Claude or OpenAI key.",
                     done: model.hasKey, button: "Add Key…") { actions.showSettings(.translation) }
            }
            .padding(.horizontal, 28)

            HStack(spacing: 8) {
                Keycap(text: model.shortcutTitles[0], dark: true)
                Text("Convert").foregroundColor(.white.opacity(0.7))
                Text("·").foregroundColor(.white.opacity(0.3)).padding(.horizontal, 4)
                Keycap(text: model.shortcutTitles[1], dark: true)
                Text("Translate").foregroundColor(.white.opacity(0.7))
                Text("·").foregroundColor(.white.opacity(0.3)).padding(.horizontal, 4)
                Keycap(text: model.shortcutTitles[2], dark: true)
                Text("Dictate").foregroundColor(.white.opacity(0.7))
            }
            .font(.system(size: 13))
            .padding(.top, 20)
            Text("Press right after typing, or select text first. Works in every app.")
                .font(.system(size: 12)).foregroundColor(.white.opacity(0.45))
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8).padding(.horizontal, 40)

            Spacer(minLength: 14)

            HStack {
                if model.firstRun {
                    Toggle("Open at login", isOn: $model.loginChoice)
                        .toggleStyle(.checkbox).foregroundColor(.white.opacity(0.7))
                }
                Spacer()
                Button { actions.closeWelcome() } label: {
                    Text(model.firstRun ? "Get Started" : "Done").frame(minWidth: 92)
                }
                .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 28).padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundColor(.white)
        .background(
            LinearGradient(colors: [Color(red: 0.07, green: 0.07, blue: 0.10), .black], startPoint: .top, endPoint: .bottom)
        )
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
    }

    private func step(_ number: Int, _ symbol: String, _ tint: NSColor, title: String, detail: String, done: Bool,
                      button: String, always: Bool = false, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            IconTile(symbol: symbol, tint: Color(nsColor: tint), size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail).font(.system(size: 12)).foregroundColor(.white.opacity(0.55)).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if done {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 17)).foregroundColor(.green)
            }
            if !done || always {
                Button(button, action: action).controlSize(.small)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))
    }
}

// MARK: - What the buttons do

/// The windows call these; the app fills them in. Keeps the views free of app logic.
final class WindowActions {
    var pickLayout: (Int, String) -> Void = { _, _ in }
    var openKeyboardSettings: () -> Void = {}
    var openDictationSettings: () -> Void = {}
    var openAccessibility: () -> Void = {}
    var askAccessibility: () -> Void = {}
    var setLogin: (Bool) -> Void = { _ in }
    var startRecording: (Int) -> Void = { _ in }
    var stopRecording: () -> Void = {}
    var resetShortcut: (Int) -> Void = { _ in }
    var setProvider: (Provider) -> Void = { _ in }
    var setModel: (String) -> Void = { _ in }
    var setBaseURL: (String) -> Void = { _ in }
    var saveKey: () -> Void = {}
    var removeKey: () -> Void = {}
    var runTest: () -> Void = {}
    var showWelcome: () -> Void = {}
    var closeWelcome: () -> Void = {}
    var showSettings: (SettingsPane) -> Void = { _ in }
    var showLog: () -> Void = {}
    var open: (String) -> Void = { if let u = URL(string: $0) { NSWorkspace.shared.open(u) } }
}

// MARK: - The two windows

final class Windows: NSObject, NSWindowDelegate {
    let model = SettingsModel()
    let actions = WindowActions()
    private(set) var settings: NSWindow?
    private(set) var welcome: NSWindow?
    private var poll: Timer?
    private var cameFrom: NSRunningApplication?
    private var lastOrigin: [String: NSPoint] = [:]      // where each window was when it was closed
    /// Called about once a second while a window is open, and whenever one opens.
    var refresh: () -> Void = {}
    var onWelcomeClosed: () -> Void = {}
    var onSettingsClosed: () -> Void = {}

    var welcomeVisible: Bool { welcome?.isVisible == true }
    var settingsIsKey: Bool { settings?.isKeyWindow == true }

    private func makeWindow<V: View>(_ view: V, title: String, size: NSSize, dark: Bool) -> NSWindow {
        let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.title = title
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isMovableByWindowBackground = true
        w.isReleasedWhenClosed = false
        if dark { w.appearance = NSAppearance(named: .darkAqua); w.backgroundColor = .black }
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []                      // the window's size is set here, not by the view
        w.contentView = host
        w.setContentSize(size)                       // the view fills the whole window, title bar included
        w.center()
        if let origin = lastOrigin[title] { w.setFrameOrigin(origin) }
        w.delegate = self
        return w
    }

    private func present(_ w: NSWindow) {
        refresh()
        if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            cameFrom = front
        }
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        if w === settings { model.settingsSeen = true }
        if w === welcome { model.welcomeSeen = true }
        if poll == nil {
            poll = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
        }
    }

    func settingsWindow() -> NSWindow {
        if settings == nil {
            settings = makeWindow(SettingsView(model: model, updater: Updater.shared, actions: actions),
                                  title: "\(appName) Settings", size: SettingsView.size, dark: false)
        }
        return settings!
    }

    func welcomeWindow() -> NSWindow {
        if welcome == nil {
            welcome = makeWindow(WelcomeView(model: model, actions: actions), title: appName, size: WelcomeView.size, dark: true)
        }
        return welcome!
    }

    func showSettings(_ pane: SettingsPane? = nil, notice: String? = nil) {
        if let pane { model.pane = pane }
        model.notice = notice
        present(settingsWindow())
    }

    func showWelcome() { present(welcomeWindow()) }

    func closeWelcome() { welcome?.close() }

    func windowWillClose(_ note: Notification) {
        guard let w = note.object as? NSWindow else { return }
        if w === welcome { onWelcomeClosed() }
        if w === settings { actions.stopRecording(); model.notice = nil; model.replacingKey = false; model.keyDraft = ""; onSettingsClosed() }
        lastOrigin[w.title] = w.frame.origin
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            // A closed window keeps its views, and SwiftUI goes on drawing the orb in them: on the
            // main thread, many times a second, which made the island stutter for as long as the
            // app ran. Let go of the window; opening it again builds a new one.
            if !w.isVisible {
                if w === self.settings { self.settings = nil }
                if w === self.welcome { self.welcome = nil }
                w.delegate = nil
                w.contentView = nil
            }
            guard self.settings?.isVisible != true, self.welcome?.isVisible != true else { return }
            self.poll?.invalidate(); self.poll = nil
            // No window left: give the keyboard back to the app the user came from.
            if NSApp.isActive, let back = self.cameFrom, !back.isTerminated { back.activate() }
            self.cameFrom = nil
        }
    }

    /// An orb in a window nobody can see must not go on drawing: SwiftUI then waits, on the main
    /// thread, for a surface the window server never gives, and everything else stutters.
    func windowDidChangeOcclusionState(_ note: Notification) {
        guard let w = note.object as? NSWindow else { return }
        let seen = w.occlusionState.contains(.visible)
        if w === settings, model.settingsSeen != seen { model.settingsSeen = seen }
        if w === welcome, model.welcomeSeen != seen { model.welcomeSeen = seen }
    }

    func windowDidResignKey(_ note: Notification) {
        if (note.object as? NSWindow) === settings { actions.stopRecording() }
    }
}
