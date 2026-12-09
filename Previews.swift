// Previews.swift — still pictures rendered from the command line, for checking the design
// without opening the app:  LayoutSwap --orb-sheet out.png [--at seconds]

import SwiftUI

@MainActor
func writePNG<V: View>(_ view: V, to path: String, scale: CGFloat = 2) -> Bool {
    let renderer = ImageRenderer(content: view)
    renderer.scale = scale
    guard let image = renderer.cgImage else { return false }
    let rep = NSBitmapImageRep(cgImage: image)
    guard let data = rep.representation(using: .png, properties: [:]) else { return false }
    return (try? data.write(to: URL(fileURLWithPath: path))) != nil
}

@MainActor
func renderOrbSheet(to path: String, at seconds: Double, light: Bool = false) -> Bool {
    let ink: OrbInk = light ? .onLight : .onDark
    let sheet = VStack(alignment: .leading, spacing: 20) {
        ForEach([150.0, 64, 32, 20], id: \.self) { size in
            HStack(spacing: 20) {
                ForEach(OrbMode.allCases, id: \.self) { mode in
                    VStack(spacing: 6) {
                        OrbStill(mode: mode, size: size, seconds: seconds, ink: ink)
                        if size == 150 {
                            Text(mode.rawValue).font(.system(size: 11)).foregroundColor(light ? .black : .white).opacity(0.6)
                        }
                    }
                    .frame(width: 150)
                }
            }
        }
    }
    .padding(28)
    .background(light ? Color.white : Color.black)
    return writePNG(sheet, to: path)
}

/// The three listening figures, each at a quiet, a normal and a loud voice, large and at the island's size.
@MainActor
func renderListenSheet(to path: String) -> Bool {
    let levels: [(String, Double)] = [("quiet", 0.08), ("speaking", 0.5), ("loud", 0.95)]
    let sheet = VStack(alignment: .leading, spacing: 26) {
        ForEach(Array(ListenStyle.allCases.enumerated()), id: \.offset) { n, style in
            HStack(spacing: 22) {
                Text("\(n + 1)").font(.system(size: 34, weight: .bold, design: .rounded)).foregroundColor(.white).frame(width: 40)
                ForEach(levels, id: \.0) { name, level in
                    VStack(spacing: 8) {
                        ListeningStill(style: style, size: 130, level: level)
                        Text(name).font(.system(size: 11)).foregroundColor(.white.opacity(0.55))
                    }
                }
                VStack(alignment: .leading, spacing: 10) {              // as it sits in the island
                    ForEach(levels, id: \.0) { _, level in
                        HStack(spacing: 10) {
                            ListeningStill(style: style, size: 24, level: level)
                            Text("Listening").font(.system(size: 13, weight: .medium)).foregroundColor(.white.opacity(0.6))
                        }
                        .padding(.horizontal, 16).frame(height: 38)
                        .background(Capsule().fill(Color(white: 0.0)).overlay(Capsule().stroke(Color.white.opacity(0.14))))
                    }
                }
                .padding(.leading, 10)
            }
        }
    }
    .padding(30)
    .background(Color(white: 0.07))
    return writePNG(sheet, to: path)
}

/// Every island state, drawn over a stand-in desktop: with a notch (left) and without (right).
@MainActor
func renderIslandSheet(to path: String) -> Bool {
    let states: [IslandContent] = [
        .working(.reading),
        .working(.translating),
        .listening,
        .working(.transcribing),
        .done("Translated"),
        .result(text: "Hi Dana, thanks for the quick reply. I can meet tomorrow at ten, and I'll bring the updated plan with me.",
                header: "Hebrew → English", canReplace: true),
        .result(text: "היי דנה, תודה על התשובה המהירה. אני יכול להיפגש מחר בעשר, ואביא איתי את התוכנית המעודכנת.",
                header: "English → Hebrew", canReplace: false),
        .message(text: "The API key was not accepted. Check it in Settings, or create a new one.",
                 symbol: "exclamationmark.triangle.fill", warning: true, action: "Open Settings"),
        .message(text: "Nothing to translate. Type something, or select text first.",
                 symbol: "text.cursor", warning: false, action: nil),
    ]
    func tile(_ content: IslandContent, notch: CGSize) -> some View {
        let model = IslandModel()
        model.still = true
        model.notch = notch
        model.topInset = notch == .zero ? 32 : 0
        model.content = content
        return ZStack(alignment: .top) {
            LinearGradient(colors: [Color(red: 0.36, green: 0.52, blue: 0.86), Color(red: 0.80, green: 0.62, blue: 0.82)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Rectangle().fill(Color.white.opacity(0.32)).frame(height: notch == .zero ? 24 : notch.height)
            if notch != .zero {
                IslandShape(ear: 0, radius: 9).fill(Color.black).frame(width: notch.width, height: notch.height)
            }
            IslandView(model: model)
        }
        .frame(width: 560, height: 250, alignment: .top)
        .clipped()
    }
    let sheet = VStack(spacing: 10) {
        ForEach(0..<states.count, id: \.self) { i in
            HStack(spacing: 10) {
                tile(states[i], notch: CGSize(width: 185, height: 32))
                tile(states[i], notch: .zero)
            }
        }
    }
    .padding(10)
    .background(Color(white: 0.1))
    return writePNG(sheet, to: path, scale: 2)
}


/// Pictures of the Settings panes and the Welcome window, drawn from the real windows without
/// showing them: for checking the design. `dark` draws the Settings window in Dark Mode.
@MainActor
func renderWindowShots(to dir: String, dark: Bool) -> Bool {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let windows = Windows(), m = windows.model
    let all = enabledLayouts()
    m.layouts = all.map { LayoutChoice(id: $0.id, name: $0.name) }
    m.firstID = all.first { $0.ascii }?.id ?? ""
    m.secondID = all.first { !$0.ascii }?.id ?? ""
    m.shortcutTitles = ["⌃R", "⌃T", "⌃⌥D"]
    m.shortcutIsDefault = [false, false, true]
    m.speech = [SpeechPlace(id: "a", name: "Hebrew", place: 0), SpeechPlace(id: "b", name: "Russian", place: 1)]
    m.trusted = true
    m.loginOn = true
    m.provider = .claude
    m.model = Provider.claude.defaultModel
    m.hasKey = true

    func shot(_ window: NSWindow, _ name: String) -> Bool {
        window.alphaValue = 0                                  // laid out and drawn, but never seen or active
        window.ignoresMouseEvents = true
        window.orderBack(nil)
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        defer { window.orderOut(nil) }
        guard let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return false }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { return false }
        return (try? data.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))) != nil
    }

    var ok = true
    let settings = windows.settingsWindow()
    settings.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    let suffix = dark ? "-dark" : ""
    Updater.shared.state = .upToDate
    for pane in SettingsPane.allCases {
        m.pane = pane
        ok = shot(settings, "settings-\(pane.rawValue)\(suffix)") && ok
    }
    m.pane = .shortcuts; m.recording = 1; m.shortcutProblem = "⌘C is a basic macOS shortcut. Please choose another one."
    ok = shot(settings, "settings-shortcuts-recording\(suffix)") && ok
    m.recording = nil; m.shortcutProblem = nil
    m.pane = .translation; m.hasKey = false; m.notice = "Add an API key to start translating."
    m.test = .failed("Invalid API key.")
    ok = shot(settings, "settings-translation-nokey\(suffix)") && ok
    m.pane = .about; Updater.shared.state = .available("1.4")
    ok = shot(settings, "settings-about-update\(suffix)") && ok

    m.hasKey = false; m.firstRun = true; m.trusted = false
    ok = shot(windows.welcomeWindow(), "welcome-first") && ok
    m.hasKey = true; m.firstRun = false; m.trusted = true
    ok = shot(windows.welcomeWindow(), "welcome-done") && ok
    return ok
}

// MARK: - App icon (drawn by the app itself, so it can use the orb)

/// The icon at `px` pixels: a dark rounded square with the orb glowing on it.
/// Styles: "globe", "arrows" (a ring around ⇄), "ribbon" (on indigo), "letters" (a ring around A and א).
struct IconArt: View {
    var style: String
    var px: CGFloat

    var body: some View {
        let side = px * 824 / 1024, radius = side * 0.2237
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            shape.fill(LinearGradient(colors: ground, startPoint: .top, endPoint: .bottom))
                .overlay(RadialGradient(colors: [glow.opacity(style == "ribbon" ? 0.55 : 0.5), glow.opacity(0)], center: .center,
                                        startRadius: 0, endRadius: side * 0.46).clipShape(shape))
                .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.03)],
                                                           startPoint: .top, endPoint: .bottom), lineWidth: max(1, px / 256)))
                .frame(width: side, height: side)
                .shadow(color: .black.opacity(0.35), radius: px * 0.018, y: px * 0.012)
            if style == "arrows" {
                OrbStill(mode: .ring, size: side * 0.8, seconds: 1.3)
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: side * (px <= 32 ? 0.3 : 0.24), weight: .bold, design: .rounded))
                    .foregroundColor(.white.opacity(0.95))
            } else if style == "letters" {
                OrbStill(mode: .ring, size: side * 0.8, seconds: 1.3)
                HStack(spacing: side * 0.035) {
                    Text(verbatim: "A")
                    Text(verbatim: "א")
                }
                .font(.system(size: side * 0.2, weight: .semibold, design: .rounded))
                .foregroundColor(.white.opacity(0.94))
            } else {
                OrbStill(mode: style == "ribbon" ? .ribbon : .globe, size: side * (px <= 64 ? 0.74 : 0.68), seconds: style == "ribbon" ? 1.4 : 0.9)
            }
        }
        .frame(width: px, height: px)
    }

    private var ground: [Color] {
        switch style {
        case "ribbon": return [Color(red: 0.24, green: 0.22, blue: 0.62), Color(red: 0.07, green: 0.06, blue: 0.22)]
        default: return [Color(red: 0.10, green: 0.10, blue: 0.14), Color(red: 0.01, green: 0.01, blue: 0.02)]
        }
    }
    private var glow: Color {
        style == "ribbon" ? Color(red: 0.55, green: 0.5, blue: 1) : Color(red: 0.30, green: 0.38, blue: 1)
    }
}

/// Writes an .iconset folder (16 to 1024 pixels) for `iconutil`.
@MainActor
func renderIconSet(to dir: String, style: String) -> Bool {
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    var ok = true
    for (px, name) in [(16, "16x16"), (32, "16x16@2x"), (32, "32x32"), (64, "32x32@2x"), (128, "128x128"), (256, "128x128@2x"),
                       (256, "256x256"), (512, "256x256@2x"), (512, "512x512"), (1024, "512x512@2x")] {
        ok = writePNG(IconArt(style: style, px: CGFloat(px)), to: "\(dir)/icon_\(name).png", scale: 1) && ok
    }
    return ok
}

/// The icon candidates side by side, large and at Dock and Finder sizes.
@MainActor
func renderIconChoices(to path: String) -> Bool {
    let styles = [("globe", "1"), ("arrows", "3 + arrows")]
    let sheet = HStack(spacing: 44) {
        ForEach(styles, id: \.0) { style, number in
            VStack(spacing: 14) {
                IconArt(style: style, px: 300)
                HStack(alignment: .bottom, spacing: 14) {
                    IconArt(style: style, px: 128)
                    IconArt(style: style, px: 64)
                    IconArt(style: style, px: 32)
                    IconArt(style: style, px: 16)
                }
                Text(verbatim: number).font(.system(size: 22, weight: .semibold)).foregroundColor(.black.opacity(0.7))
            }
        }
    }
    .padding(40)
    .background(LinearGradient(colors: [Color(white: 0.93), Color(white: 0.80)], startPoint: .top, endPoint: .bottom))
    return writePNG(sheet, to: path, scale: 2)
}
