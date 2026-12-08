// LayoutSwap — fix text typed with the wrong keyboard layout, for any pair of languages.
//
// Type without switching languages, press the shortcut (⌥⌘R by default), and the text is
// re-typed as if the other keyboard had been active; the keyboard then switches too.
//
//  • Just typed it?  The app deletes what you typed (Backspace) and types the fix.
//                    Works everywhere, including Terminal, SSH sessions and TUIs.
//  • Older text?     Select it (or put the cursor at the end of the line) and press
//                    the shortcut: it is copied, converted and pasted back.

import Cocoa
import Carbon
import ServiceManagement

let appName = "LayoutSwap"

// MARK: - Log (~/Library/Logs/LayoutSwap.log) — records what happened, never text content

let logURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/\(appName).log")
func log(_ msg: String) {
    let line = "\(Date()) \(msg)\n"
    if let h = try? FileHandle(forWritingTo: logURL) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
    else { try? line.data(using: .utf8)!.write(to: logURL) }
}

// MARK: - Keyboard layouts

func prop<T>(_ src: TISInputSource, _ key: CFString) -> T? {
    guard let p = TISGetInputSourceProperty(src, key) else { return nil }
    return Unmanaged<AnyObject>.fromOpaque(p).takeUnretainedValue() as? T
}

func isControl(_ c: Character) -> Bool {
    c.isWhitespace || c.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7F || (0xF700...0xF8FF).contains($0.value) }
}

/// The character a key produces in a layout (no modifiers, or Shift).
func translate(_ data: CFData, keyCode: UInt16, shift: Bool) -> Character? {
    let layout = unsafeBitCast(CFDataGetBytePtr(data), to: UnsafePointer<UCKeyboardLayout>.self)
    var deadKeys: UInt32 = 0
    var chars = [UniChar](repeating: 0, count: 4)
    var len = 0
    let mods: UInt32 = shift ? UInt32(shiftKey >> 8) & 0xFF : 0
    let err = UCKeyTranslate(layout, keyCode, UInt16(kUCKeyActionDown), mods, UInt32(LMGetKbdType()),
                             OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeys, 4, &len, &chars)
    guard err == noErr, len >= 1 else { return nil }
    let s = String(utf16CodeUnits: chars, count: len)
    guard s.count == 1, let c = s.first, !isControl(c) else { return nil }
    return c
}

final class Layout {
    let source: TISInputSource
    let id: String, name: String, lang: String, ascii: Bool
    /// (key, char) — key = keyCode*2 + shift. Unshifted keys first, so they win on conflicts.
    private(set) var keymap: [(key: Int, char: Character)] = []
    private(set) var byKey: [Int: Character] = [:]
    private(set) var chars: Set<Character> = []

    init?(_ src: TISInputSource) {
        guard let type: String = prop(src, kTISPropertyInputSourceType), type == (kTISTypeKeyboardLayout as String),
              let selectable: Bool = prop(src, kTISPropertyInputSourceIsSelectCapable), selectable,
              let data: CFData = prop(src, kTISPropertyUnicodeKeyLayoutData),
              let id: String = prop(src, kTISPropertyInputSourceID) else { return nil }
        source = src
        self.id = id
        name = prop(src, kTISPropertyLocalizedName) ?? id
        lang = (prop(src, kTISPropertyInputSourceLanguages) as [String]?)?.first ?? ""
        ascii = prop(src, kTISPropertyInputSourceIsASCIICapable) ?? false
        for shift in [false, true] {
            for code in UInt16(0)...UInt16(50) {
                guard let c = translate(data, keyCode: code, shift: shift) else { continue }
                let k = Int(code) * 2 + (shift ? 1 : 0)
                keymap.append((k, c)); byKey[k] = c; chars.insert(c)
            }
        }
        if keymap.count < 20 { return nil }
    }

    /// Short label for the menu bar, e.g. "EN", "HE", "RU".
    var short: String { lang.isEmpty ? String(name.prefix(3)).uppercased() : String(lang.prefix(2)).uppercased() }
}

/// Keyboard layouts the user has added in System Settings › Keyboard › Input Sources.
func enabledLayouts(includeAllInstalled: Bool = false) -> [Layout] {
    let filter = [kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as String] as CFDictionary
    guard let list = TISCreateInputSourceList(filter, includeAllInstalled)?.takeRetainedValue() as? [TISInputSource] else { return [] }
    var seen = Set<String>()
    return list.compactMap { Layout($0) }.filter { seen.insert($0.id).inserted }
}

// MARK: - Conversion between two layouts

struct Converter {
    let a: Layout, b: Layout
    private var aToB: [Character: Character] = [:]
    private var bToA: [Character: Character] = [:]

    init(_ a: Layout, _ b: Layout) {
        self.a = a; self.b = b
        for (k, ca) in a.keymap { if let cb = b.byKey[k], ca != cb, aToB[ca] == nil { aToB[ca] = cb } }
        for (k, cb) in b.keymap { if let ca = a.byKey[k], ca != cb, bToA[cb] == nil { bToA[cb] = ca } }
    }

    enum Direction { case aToB, bToA }

    /// Which layout was the text typed with? Decided once for the whole text, from characters
    /// only one of the two layouts can produce; ties go to the last such character, then to the
    /// keyboard that is active now (needed for two Latin layouts, e.g. QWERTY vs AZERTY).
    func direction(of text: String, current: String?) -> Direction? {
        var sa = 0, sb = 0
        var last: Direction?
        for ch in text {
            var c = ch
            // Caps Lock: "AKUO" may be producible by both layouts; judge by its lowercase form.
            if a.chars.contains(c) == b.chars.contains(c), ch.lowercased().count == 1, let l = ch.lowercased().first { c = l }
            let inA = a.chars.contains(c), inB = b.chars.contains(c)
            if inA && !inB { sa += 1; last = .aToB } else if inB && !inA { sb += 1; last = .bToA }
        }
        if sa != sb { return sa > sb ? .aToB : .bToA }
        if let last { return last }
        if current == a.id { return .aToB }
        if current == b.id { return .bToA }
        return nil
    }

    /// Returns the converted text and the layout it now belongs to.
    func convert(_ text: String, current: String?) -> (String, Layout)? {
        guard let dir = direction(of: text, current: current) else { return nil }
        let map = dir == .aToB ? aToB : bToA
        let out = String(text.map { c -> Character in
            if let m = map[c] { return m }
            // Caps Lock: "HELLO" typed by mistake converts like "hello".
            let lower = c.lowercased()
            if lower.count == 1, let l = lower.first, l != c, let m = map[l] { return m }
            return c
        })
        guard out != text else { return nil }
        return (out, dir == .aToB ? b : a)
    }
}

// MARK: - Shortcuts

struct Shortcut { let title: String; let keyCode: Int64; let flags: CGEventFlags }
let shortcuts: [Shortcut] = [
    Shortcut(title: "⌥⌘R", keyCode: 15, flags: [.maskCommand, .maskAlternate]),   // default
    Shortcut(title: "⌘R", keyCode: 15, flags: [.maskCommand]),                     // note: replaces browser Reload
    Shortcut(title: "⇧⌘R", keyCode: 15, flags: [.maskCommand, .maskShift]),
    Shortcut(title: "⌃⌘R", keyCode: 15, flags: [.maskCommand, .maskControl]),
]
let modifierMask: CGEventFlags = [.maskCommand, .maskShift, .maskAlternate, .maskControl]

// MARK: - Posting keys / clipboard

let kC: CGKeyCode = 8, kV: CGKeyCode = 9, kLeft: CGKeyCode = 123, kRight: CGKeyCode = 124, kBackspace: CGKeyCode = 51
/// Marks events we post ourselves, so the key recorder ignores them.
let syntheticMarker: Int64 = 0x4C53_5750

func post(_ code: CGKeyCode, _ flags: CGEventFlags, chars: String?) {
    let src = CGEventSource(stateID: .privateState)
    for down in [true, false] {
        guard let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down) else { continue }
        e.flags = flags
        if let chars { let u = Array(chars.utf16); e.keyboardSetUnicodeString(stringLength: u.count, unicodeString: u) }
        e.setIntegerValueField(.eventSourceUserData, value: syntheticMarker)
        e.post(tap: .cghidEventTap)
        usleep(6_000)
    }
}

func press(_ code: CGKeyCode, _ flags: CGEventFlags = []) {
    post(code, flags, chars: code == kC ? "c" : code == kV ? "v" : nil)
}

func typeText(_ text: String) { for ch in text { post(0, [], chars: String(ch)) } }

/// Wait (up to ~1 s) until the user lets go of the shortcut's modifier keys.
func waitForModifiersReleased() {
    for _ in 0..<100 {
        if CGEventSource.flagsState(.combinedSessionState).intersection(modifierMask).isEmpty { return }
        usleep(10_000)
    }
}

func snapshot(_ pb: NSPasteboard) -> [NSPasteboardItem] {
    (pb.pasteboardItems ?? []).map { item in
        let copy = NSPasteboardItem()
        for t in item.types { if let d = item.data(forType: t) { copy.setData(d, forType: t) } }
        return copy
    }
}

/// Sends ⌘C and waits for the clipboard to change. Editors that copy the whole line when
/// nothing is selected (VS Code) are treated as "no selection".
func copySelection(_ pb: NSPasteboard) -> String? {
    let before = pb.changeCount
    press(kC, .maskCommand)
    for _ in 0..<40 {
        usleep(10_000)
        if pb.changeCount != before {
            if let meta = pb.string(forType: NSPasteboard.PasteboardType("vscode-editor-data")),
               meta.contains("\"isFromEmptySelection\":true") { return nil }
            return pb.string(forType: .string)
        }
    }
    return nil
}

/// Length of the selection in the focused text field (nil if the app doesn't say).
func selectionLength() -> Int? {
    let sys = AXUIElementCreateSystemWide()
    var focused: CFTypeRef?
    guard AXUIElementCopyAttributeValue(sys, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
          let f = focused, CFGetTypeID(f) == AXUIElementGetTypeID() else { return nil }
    var rangeVal: CFTypeRef?
    guard AXUIElementCopyAttributeValue(f as! AXUIElement, kAXSelectedTextRangeAttribute as CFString, &rangeVal) == .success,
          let rv = rangeVal, CFGetTypeID(rv) == AXValueGetTypeID() else { return nil }
    var range = CFRange()
    guard AXValueGetValue(rv as! AXValue, .cfRange, &range) else { return nil }
    return range.length
}

/// Snapshot of the keyboard state, taken on the main thread.
struct KeyboardContext {
    let current: TISInputSource
    let currentID: String?
    let currentIsAscii: Bool
    let latin: TISInputSource
    init() {
        dispatchPrecondition(condition: .onQueue(.main))
        current = TISCopyCurrentKeyboardLayoutInputSource().takeRetainedValue()
        currentID = prop(current, kTISPropertyInputSourceID)
        currentIsAscii = prop(current, kTISPropertyInputSourceIsASCIICapable) ?? true
        latin = TISCopyCurrentASCIICapableKeyboardLayoutInputSource().takeRetainedValue()
    }
}

let terminalApps: Set<String> = ["com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "com.mitchellh.ghostty",
                                 "net.kovidgoyal.kitty", "org.alacritty", "com.github.wez.wezterm", "co.zeit.hyper"]

// MARK: - Settings

let defaults = UserDefaults.standard
enum Key { static let first = "firstLayout", second = "secondLayout", shortcut = "shortcut", welcomed = "welcomed" }

// MARK: - App

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var statusItem: NSStatusItem!
    var layouts: [Layout] = []
    var first: Layout?, second: Layout?
    var converter: Converter?
    var shortcut: Shortcut { shortcuts[min(max(defaults.integer(forKey: Key.shortcut), 0), shortcuts.count - 1)] }

    let queue = DispatchQueue(label: "layoutswap")
    var busy = false
    var tap: CFMachPort?
    /// What the user typed since the last click / Enter / arrow / shortcut / app switch.
    var typed: [Character] = []
    /// After a conversion `typed` holds the result (pressing the shortcut again undoes it);
    /// the next keystroke starts a fresh run.
    var justConverted = false

    func applicationDidFinishLaunching(_ n: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = "LayoutSwapMenu"        // keeps the position if you ⌘-drag the icon
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        reloadLayouts()

        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name(kTISNotifyEnabledKeyboardInputSourcesChanged as String),
            object: nil, queue: .main) { [weak self] _ in self?.reloadLayouts() }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            self?.typed.removeAll()
        }

        if !defaults.bool(forKey: Key.welcomed) { showWelcome() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.checkIconVisible() }
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
        startKeyRecorder()
    }

    /// Opening the app again while it runs (Finder, Spotlight, Launchpad) shows its menu at the
    /// mouse pointer, so it is reachable even when the menu bar icon is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMenuAtPointer()
        return false
    }

    func showMenuAtPointer() {
        guard let menu = statusItem.menu else { return }
        NSApp.activate(ignoringOtherApps: true)
        menuNeedsUpdate(menu)
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    /// On Macs with a camera notch, a crowded menu bar hides the leftmost icons behind it.
    func checkIconVisible() {
        guard let frame = statusItem.button?.window?.frame,
              let screen = statusItem.button?.window?.screen ?? NSScreen.main,
              let right = screen.auxiliaryTopRightArea else { return }        // no notch: always visible
        let hidden = frame.minX < right.minX
        log("menu bar icon: \(hidden ? "hidden (notch or menu bar manager)" : "visible")")
        guard hidden, !defaults.bool(forKey: "notchTipShown") else { return }
        defaults.set(true, forKey: "notchTipShown")
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "The \(appName) icon is hidden in the menu bar"
        alert.informativeText = """
        Either the menu bar is full and macOS hides icons behind the camera, or a menu bar \
        organizer (such as Bartender, Ice, Hidden Bar or Vorssaint) put new icons in its hidden \
        section. \(appName) still works.

        To open its menu, open \(appName) again from Applications or Spotlight — the menu appears \
        next to your pointer.

        To make the icon visible, show your organizer's hidden icons and hold ⌘ while dragging \
        \(appName) next to the icons you can see, or quit a menu bar app you don't need.
        """
        alert.addButton(withTitle: "Show Menu Now")
        alert.addButton(withTitle: "OK")
        if alert.runModal() == .alertFirstButtonReturn { showMenuAtPointer() }
    }

    // MARK: Layouts

    func reloadLayouts() {
        layouts = enabledLayouts()
        let savedA = defaults.string(forKey: Key.first), savedB = defaults.string(forKey: Key.second)
        var a = layouts.first { $0.id == savedA }
            ?? layouts.first { $0.ascii && $0.lang == "en" } ?? layouts.first { $0.ascii } ?? layouts.first
        var b = layouts.first { $0.id == savedB && $0.id != a?.id }
            ?? layouts.first { $0.id != a?.id && !$0.ascii } ?? layouts.first { $0.id != a?.id }
        if a == nil { b = nil }
        if let x = a, let y = b, x.id == y.id { a = x; b = nil }
        first = a; second = b
        converter = (a != nil && b != nil) ? Converter(a!, b!) : nil
        updateTitle()
        log("layouts: \(layouts.count) enabled, pair=\(a?.id ?? "-") / \(b?.id ?? "-")")
    }

    func updateTitle() {
        if let a = first, let b = second {
            let sa = a.short, sb = b.short
            statusItem.button?.title = sa == sb ? "\(a.name.prefix(3))⇄\(b.name.prefix(3))" : "\(sa)⇄\(sb)"
        } else {
            statusItem.button?.title = "⇄"
        }
    }

    // MARK: Menu (rebuilt each time it opens)

    func menuNeedsUpdate(_ menu: NSMenu) {
        reloadLayouts()
        menu.removeAllItems()

        let convert = NSMenuItem(title: "Convert Now (\(shortcut.title))", action: #selector(convertNow), keyEquivalent: "")
        convert.target = self
        convert.isEnabled = converter != nil
        menu.addItem(convert)
        menu.addItem(.separator())

        if layouts.count < 2 {
            let hint = NSMenuItem(title: "Add a second keyboard language to get started", action: nil, keyEquivalent: "")
            hint.isEnabled = false
            menu.addItem(hint)
        } else if let a = first, let b = second {
            let header = NSMenuItem(title: "Languages: \(a.name) ⇄ \(b.name)", action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
        }
        menu.addItem(layoutSubmenu(title: "First Language", selected: first?.id, tag: 0))
        menu.addItem(layoutSubmenu(title: "Second Language", selected: second?.id, tag: 1))
        let addLang = NSMenuItem(title: "Add Keyboard Languages…", action: #selector(openKeyboardSettings), keyEquivalent: "")
        addLang.target = self
        menu.addItem(addLang)
        menu.addItem(.separator())

        let sc = NSMenuItem(title: "Shortcut", action: nil, keyEquivalent: "")
        let scMenu = NSMenu()
        for (i, s) in shortcuts.enumerated() {
            let item = NSMenuItem(title: s.title, action: #selector(pickShortcut(_:)), keyEquivalent: "")
            item.target = self; item.tag = i
            item.state = s.title == shortcut.title ? .on : .off
            scMenu.addItem(item)
        }
        sc.submenu = scMenu
        menu.addItem(sc)

        let login = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)

        let trusted = AXIsProcessTrusted()
        let perm = NSMenuItem(title: trusted ? "Accessibility Access: Granted ✓" : "Grant Accessibility Access…",
                              action: #selector(openAccessibility), keyEquivalent: "")
        perm.target = self
        menu.addItem(perm)

        menu.addItem(.separator())
        let help = NSMenuItem(title: "How to Use…", action: #selector(showWelcome), keyEquivalent: "")
        help.target = self
        menu.addItem(help)
        menu.addItem(NSMenuItem(title: "Quit \(appName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    func layoutSubmenu(title: String, selected: String?, tag: Int) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for l in layouts {
            let li = NSMenuItem(title: l.name, action: #selector(pickLayout(_:)), keyEquivalent: "")
            li.target = self
            li.representedObject = [tag, l.id] as [Any]
            li.state = l.id == selected ? .on : .off
            sub.addItem(li)
        }
        item.submenu = sub
        return item
    }

    @objc func pickLayout(_ sender: NSMenuItem) {
        guard let info = sender.representedObject as? [Any], let which = info[0] as? Int, let id = info[1] as? String else { return }
        // Picking the language already used on the other side swaps the two.
        if which == 0 {
            if id == second?.id, let a = first { defaults.set(a.id, forKey: Key.second) }
            defaults.set(id, forKey: Key.first)
        } else {
            if id == first?.id, let b = second { defaults.set(b.id, forKey: Key.first) }
            defaults.set(id, forKey: Key.second)
        }
        reloadLayouts()
    }

    @objc func pickShortcut(_ sender: NSMenuItem) { defaults.set(sender.tag, forKey: Key.shortcut) }

    @objc func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch { log("login item error: \(error)"); NSSound.beep() }
    }

    @objc func openAccessibility() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    @objc func openKeyboardSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!)
    }

    @objc func convertNow() { trigger(source: "menu") }

    @objc func showWelcome() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Welcome to \(appName)"
        alert.informativeText = """
        Typed in the wrong keyboard language? Press \(shortcut.title) and \(appName) re-types it in the other language \
        and switches your keyboard.

        1.  Allow Accessibility access when macOS asks (System Settings › Privacy & Security › Accessibility). \
        \(appName) needs it to read and re-type text.
        2.  Pick your two languages from the \(statusItem.button?.title ?? "⇄") menu in the menu bar. \
        Any keyboard languages you have added in System Settings › Keyboard can be used.
        3.  Press \(shortcut.title) right after typing, or select text first. Press it again to undo.

        Works in any app, including Terminal and SSH sessions.
        Can't see the icon? Open \(appName) again from Applications and its menu appears next to the pointer.
        """
        alert.addButton(withTitle: "Got It")
        let firstRun = !defaults.bool(forKey: Key.welcomed)
        if firstRun {
            alert.showsSuppressionButton = true
            alert.suppressionButton?.title = "Open \(appName) at login"
            alert.suppressionButton?.state = .on
        }
        alert.runModal()
        if firstRun {
            defaults.set(true, forKey: Key.welcomed)
            if alert.suppressionButton?.state == .on, SMAppService.mainApp.status != .enabled {
                try? SMAppService.mainApp.register()
            }
        }
    }

    // MARK: Key recorder + shortcut

    func startKeyRecorder() {
        let types: [CGEventType] = [.keyDown, .keyUp, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let me = Unmanaged.passUnretained(self).toOpaque()
        tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                eventsOfInterest: mask, callback: { _, type, event, ctx in
            let app = Unmanaged<App>.fromOpaque(ctx!).takeUnretainedValue()
            if app.isShortcut(type, event) {
                if type == .keyDown && event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
                    DispatchQueue.main.async { app.trigger(source: "shortcut") }
                }
                return nil                                   // swallow it so the app doesn't also act on it
            }
            app.record(type, event)
            return Unmanaged.passUnretained(event)
        }, userInfo: me)
        log("key recorder: \(tap != nil ? "on" : "waiting for Accessibility access")")
        guard let tap else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.startKeyRecorder() }
            return
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    func isShortcut(_ type: CGEventType, _ event: CGEvent) -> Bool {
        guard type == .keyDown || type == .keyUp,
              event.getIntegerValueField(.eventSourceUserData) != syntheticMarker else { return false }
        let s = shortcut
        return event.getIntegerValueField(.keyboardEventKeycode) == s.keyCode
            && event.flags.intersection(modifierMask) == s.flags
    }

    func record(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        if event.getIntegerValueField(.eventSourceUserData) == syntheticMarker || type == .keyUp { return }
        guard type == .keyDown else { typed.removeAll(); return }          // mouse click
        if justConverted { justConverted = false; typed.removeAll() }
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        let flags = event.flags
        if flags.contains(.maskCommand) || flags.contains(.maskControl) { typed.removeAll(); return }
        switch code {
        case 51:                                                           // Backspace
            if flags.contains(.maskAlternate) || typed.isEmpty { typed.removeAll() } else { typed.removeLast() }
            return
        case 36, 76, 48, 53, 117, 115, 119, 116, 121, 123, 124, 125, 126: // Enter, Tab, Esc, Del, Home/End, PgUp/Dn, arrows
            typed.removeAll(); return
        default: break
        }
        var len = 0
        var buf = [UniChar](repeating: 0, count: 8)
        event.keyboardGetUnicodeString(maxStringLength: 8, actualStringLength: &len, unicodeString: &buf)
        let s = String(utf16CodeUnits: buf, count: len)
        guard !s.isEmpty, !s.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F || (0xF700...0xF8FF).contains($0.value) }) else {
            typed.removeAll(); return
        }
        typed.append(contentsOf: s)
        if typed.count > 500 { typed.removeFirst(typed.count - 500) }
    }

    // MARK: Conversion

    func trigger(source: String) {
        log("trigger(\(source)): busy=\(busy) trusted=\(AXIsProcessTrusted()) recorded=\(typed.count)")
        guard !busy else { return }
        guard AXIsProcessTrusted() else { NSSound.beep(); openAccessibility(); return }
        guard let conv = converter else { NSSound.beep(); return }
        busy = true
        let recent = String(typed)
        // Text Input Source APIs must be called on the main thread (macOS 15 kills the app otherwise).
        let ctx = KeyboardContext()
        let inTerminal = terminalApps.contains(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "")
        queue.async { [self] in
            defer { DispatchQueue.main.async { self.busy = false } }
            if !recent.isEmpty { retype(recent, conv, ctx) }
            else if inTerminal { log("terminal: nothing typed since last Enter/click"); NSSound.beep() }
            else { convertSelection(conv, ctx) }
        }
    }

    func switchTo(_ layout: Layout) {
        DispatchQueue.main.async { _ = TISSelectInputSource(layout.source) }
    }

    /// Delete what was just typed and type it again in the other language (works everywhere).
    func retype(_ recent: String, _ conv: Converter, _ ctx: KeyboardContext) {
        guard let (converted, target) = conv.convert(recent, current: ctx.currentID) else {
            log("retype: nothing to convert"); NSSound.beep(); return
        }
        waitForModifiersReleased()
        log("retype: \(recent.count) chars -> \(target.id)")
        for _ in 0..<recent.count { post(kBackspace, [], chars: nil) }
        typeText(converted)
        DispatchQueue.main.async { self.typed = Array(converted); self.justConverted = true }
        switchTo(target)
    }

    /// Nothing typed recently: convert the selection, or the line up to the cursor.
    func convertSelection(_ conv: Converter, _ ctx: KeyboardContext) {
        let pb = NSPasteboard.general
        let saved = snapshot(pb)
        func restoreClipboard() { pb.clearContents(); if !saved.isEmpty { pb.writeObjects(saved) } }

        // ⌘C / ⌘V are only recognised reliably under a Latin layout: switch to one for a moment.
        let wasAscii = ctx.currentIsAscii
        if !wasAscii {
            DispatchQueue.main.sync { _ = TISSelectInputSource(ctx.latin) }
            usleep(60_000)
        }
        func restoreLayout() { if !wasAscii { DispatchQueue.main.async { _ = TISSelectInputSource(ctx.current) } } }

        var selectedByUs = false
        var text: String? = selectionLength() == 0 ? nil : copySelection(pb)
        if text == nil || text!.isEmpty {
            press(kLeft, [.maskCommand, .maskShift])                      // select to start of line
            usleep(30_000)
            selectedByUs = true
            text = copySelection(pb)
        }
        log("selection: selectedByUs=\(selectedByUs) copied=\(text?.count ?? -1)")
        guard let copied = text, !copied.isEmpty,
              let (converted, target) = conv.convert(copied, current: ctx.currentID) else {
            if selectedByUs, let t = text, !t.isEmpty { press(kRight) }
            restoreClipboard(); restoreLayout(); NSSound.beep(); return
        }
        pb.clearContents()
        pb.setString(converted, forType: .string)
        let ours = pb.changeCount
        press(kV, .maskCommand)
        usleep(350_000)
        if pb.changeCount == ours { restoreClipboard() }
        switchTo(target)
    }
}

// MARK: - Entry point

let args = CommandLine.arguments
func arg(_ name: String) -> String? { args.firstIndex(of: name).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }

if args.contains("--layouts") {                     // list keyboard layouts and their ids
    for l in enabledLayouts(includeAllInstalled: args.contains("--all")) { print("\(l.id)\t\(l.name)\t\(l.lang)") }
    exit(0)
}
if let text = arg("--convert") {                     // --convert TEXT [--from ID --to ID]
    let all = enabledLayouts(includeAllInstalled: args.contains("--all"))
    let from = arg("--from").flatMap { id in all.first { $0.id == id } }
    let to = arg("--to").flatMap { id in all.first { $0.id == id } }
    guard let a = from ?? all.first(where: { $0.ascii }), let b = to ?? all.first(where: { $0.id != a.id }) else {
        print("need two layouts"); exit(1)
    }
    print(Converter(a, b).convert(text, current: nil)?.0 ?? text)
    exit(0)
}
if let mode = arg("--login") {
    do {   // "on" / "off" change it; anything else only reports the status
        if mode == "on" { try SMAppService.mainApp.register() } else if mode == "off" { try SMAppService.mainApp.unregister() }
    }
    catch { print("error: \(error)") }
    print("login item: \(SMAppService.mainApp.status == .enabled ? "enabled" : "disabled")")
    exit(0)
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
