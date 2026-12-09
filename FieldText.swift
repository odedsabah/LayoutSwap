// FieldText.swift — finding the text in the focused field, so Translate can replace it
// when nothing is selected and LayoutSwap did not record the keystrokes.
//
// Text LayoutSwap did not record may hold mentions, emoji or attachments, so it is never
// deleted by counting Backspaces. The exact text is selected, the selection is checked,
// and the translation is pasted over it.

import Cocoa
import Carbon

let kUp: CGKeyCode = 126
/// Fields up to this many characters are taken whole (up to the cursor); longer ones only
/// from the start of the current paragraph.
let fieldWholeLimit = 1200
/// Never more than this goes to the provider from a field.
let fieldHardLimit = 4000

// MARK: Accessibility helpers

func axAttr(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success ? v : nil
}

func axString(_ el: AXUIElement, _ name: String) -> String? { axAttr(el, name) as? String }

func axRange(_ el: AXUIElement, _ name: String) -> CFRange? {
    guard let v = axAttr(el, name), CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
    var r = CFRange()
    return AXValueGetValue(v as! AXValue, .cfRange, &r) ? r : nil
}

func axSelect(_ el: AXUIElement, _ r: NSRange) -> Bool {
    var cf = CFRange(location: r.location, length: r.length)
    guard let v = AXValueCreate(.cfRange, &cf) else { return false }
    return AXUIElementSetAttributeValue(el, kAXSelectedTextRangeAttribute as CFString, v) == .success
}

// Test hooks exist only in a test build (`./build.sh test`, which defines DEBUG). They let a test
// act on a chosen background app without a key press, so they must never be in a build that is
// shared: any program could then borrow LayoutSwap's Accessibility permission through them.
#if DEBUG
/// True only while a run started by the test signal is in progress (never for the real shortcuts).
var signalRun = false

/// Tests only: the app named by the `debugTargetBundle` preference, looked at in the background.
var debugTargetPID: pid_t? {
    guard signalRun, UserDefaults.standard.bool(forKey: "debugSignals"),
          let id = UserDefaults.standard.string(forKey: "debugTargetBundle") else { return nil }
    return NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.processIdentifier
}
#else
/// A released app has no background target: it only ever looks at the app the user is working in.
let debugTargetPID: pid_t? = nil
#endif

/// The element with keyboard focus (asked system-wide, then from the app in front).
func focusedElement() -> AXUIElement? {
    func element(_ v: CFTypeRef?) -> AXUIElement? {
        guard let v, CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }
    // Tests only: look at one named app in the background, so a test never needs the user's screen.
    if let pid = debugTargetPID { return element(axAttr(AXUIElementCreateApplication(pid), kAXFocusedUIElementAttribute as String)) }
    if let el = element(axAttr(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute as String)) { return el }
    guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
    return element(axAttr(AXUIElementCreateApplication(pid), kAXFocusedUIElementAttribute as String))
}

enum Focus {
    case text(AXUIElement, singleLine: Bool)
    case secure                 // a password field: never read
    case other(String)          // something that isn't a text field (a web page, a list…)
    case none                   // the app shares nothing
}

/// For the log: what kind of element this is (its role and, in web content, its CSS classes). Never its text.
func describeElement(_ el: AXUIElement) -> String {
    let role = axString(el, kAXRoleAttribute as String) ?? "?"
    let classes = (axAttr(el, "AXDOMClassList") as? [String])?.joined(separator: ".") ?? ""
    return classes.isEmpty ? role : "\(role) .\(classes)"
}

func focusedField() -> Focus {
    if IsSecureEventInputEnabled() { return .secure }
    guard let el = focusedElement() else { return .none }
    let role = axString(el, kAXRoleAttribute as String) ?? ""
    if axString(el, kAXSubroleAttribute as String) == (kAXSecureTextFieldSubrole as String) { return .secure }
    switch role {
    case kAXTextAreaRole as String: return .text(el, singleLine: false)
    case kAXTextFieldRole as String, kAXComboBoxRole as String: return .text(el, singleLine: true)
    default: return .other(role.isEmpty ? "unknown" : role)
    }
}

// MARK: What to take

func sameLines(_ s: String) -> String {
    s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        .replacingOccurrences(of: "\u{2028}", with: "\n").replacingOccurrences(of: "\u{2029}", with: "\n")
}

/// The stretch right before the cursor that Translate takes: everything up to the cursor in
/// a short field (a chat message), only the current paragraph in a long one (a document).
func scopeBeforeCursor(_ value: NSString, cursor: Int) -> NSRange {
    func isSpace(_ i: Int) -> Bool {
        UnicodeScalar(value.character(at: i)).map { CharacterSet.whitespacesAndNewlines.contains($0) } ?? false
    }
    var start = 0
    if value.length > fieldWholeLimit {
        var end = cursor                                   // skip blank space right before the cursor
        while end > 0, isSpace(end - 1) { end -= 1 }
        let breaks = CharacterSet(charactersIn: "\n\r\u{2028}\u{2029}")
        let r = value.rangeOfCharacter(from: breaks, options: .backwards, range: NSRange(location: 0, length: end))
        start = r.location == NSNotFound ? 0 : r.location + r.length
    }
    while start < cursor, isSpace(start) { start += 1 }    // leading blank space stays where it is
    return NSRange(location: start, length: cursor - start)
}

enum FieldProblem: Error {
    case unreadable(String)     // Accessibility can't read this field
    case empty                  // nothing before the cursor
    case tooLong(Int)
    case attachment             // the text holds a mention, image or file

    var logText: String {
        switch self {
        case .unreadable(let why): return "unreadable (\(why))"
        case .empty: return "nothing before the cursor"
        case .tooLong(let n): return "\(n) characters — too long"
        case .attachment: return "holds an attachment or mention"
        }
    }

    /// What to tell the user (nil: just "nothing to translate").
    var userText: String? {
        switch self {
        case .unreadable, .empty: return nil
        case .tooLong: return "That's too much text to translate in place. Select the part you want first."
        case .attachment: return "This text has an image, file or mention in it. Select just the words to translate."
        }
    }
}

/// Text read from a field through Accessibility. Reading changes nothing in the field.
struct FieldRead {
    let element: AXUIElement
    let range: NSRange
    let text: String
    let cursor: Int
    /// True when `range` is what the user had selected, not text found before a bare cursor.
    var selection = false
}

func checked(_ text: String, length: Int) -> FieldProblem? {
    if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .empty }
    if length > fieldHardLimit { return .tooLong(length) }
    if text.unicodeScalars.contains(where: { $0.value == 0xFFFC }) { return .attachment }
    return nil
}

func readField(_ el: AXUIElement) -> Result<FieldRead, FieldProblem> {
    guard let value = axString(el, kAXValueAttribute as String) else { return .failure(.unreadable("no text value")) }
    guard let sel = axRange(el, kAXSelectedTextRangeAttribute as String) else { return .failure(.unreadable("no cursor position")) }
    let ns = value as NSString
    guard sel.length == 0, sel.location >= 0, sel.location <= ns.length else { return .failure(.unreadable("bad cursor position")) }
    let r = scopeBeforeCursor(ns, cursor: sel.location)
    let text = ns.substring(with: r)
    if let problem = checked(text, length: r.length) { return .failure(problem) }
    return .success(FieldRead(element: el, range: r, text: text, cursor: sel.location))
}

/// Text the user selected inside a field they can type in, read through Accessibility.
/// nil when nothing is selected, the app does not report it, or it is too long to replace safely.
func readSelection(_ el: AXUIElement) -> FieldRead? {
    guard let value = axString(el, kAXValueAttribute as String),
          let sel = axRange(el, kAXSelectedTextRangeAttribute as String) else { return nil }
    let ns = value as NSString
    let r = NSRange(location: sel.location, length: sel.length)
    guard r.length > 0, r.location >= 0, NSMaxRange(r) <= ns.length else { return nil }
    let text = ns.substring(with: r)
    guard checked(text, length: r.length) == nil else { return nil }
    return FieldRead(element: el, range: r, text: text, cursor: NSMaxRange(r), selection: true)
}

/// For a selection read with `readSelection`: is exactly that text still selected?
/// Returns why not, or nil when it is safe to write over it.
func stillSelected(_ f: FieldRead) -> String? {
    guard let value = axString(f.element, kAXValueAttribute as String),
          let sel = axRange(f.element, kAXSelectedTextRangeAttribute as String) else { return "the field can no longer be read" }
    let ns = value as NSString
    guard sel.location == f.range.location, sel.length == f.range.length else { return "the selection moved" }
    guard NSMaxRange(f.range) <= ns.length, ns.substring(with: f.range) == f.text else { return "the text changed" }
    return nil
}

/// Selects exactly the text read earlier — only if the field still holds it and the cursor
/// has not moved — and checks the selection. Returns why it could not, or nil when the text
/// is selected and safe to paste over.
func selectForReplace(_ f: FieldRead) -> String? {
    guard let value = axString(f.element, kAXValueAttribute as String),
          let sel = axRange(f.element, kAXSelectedTextRangeAttribute as String) else { return "the field can no longer be read" }
    let ns = value as NSString
    guard sel.length == 0, sel.location == f.cursor else { return "the cursor moved" }
    guard NSMaxRange(f.range) <= ns.length, ns.substring(with: f.range) == f.text else { return "the text changed" }
    guard axSelect(f.element, f.range) else { return selectRefused }
    for _ in 0..<15 {                                       // web apps apply the selection a moment later
        usleep(20_000)
        if let back = axString(f.element, kAXSelectedTextAttribute as String), sameLines(back) == sameLines(f.text) { return nil }
    }
    _ = axSelect(f.element, NSRange(location: f.cursor, length: 0))
    usleep(40_000)
    return selectMismatch
}

private let selectRefused = "the app refused the selection"
private let selectMismatch = "the selection doesn't match the text"

/// The same words? What Accessibility reports and what a copy gives can differ in line endings
/// and in non-breaking spaces.
func sameText(_ a: String, _ b: String) -> Bool {
    func plain(_ s: String) -> String { sameLines(s).replacingOccurrences(of: "\u{00A0}", with: " ") }
    return plain(a) == plain(b)
}

/// True when `selectForReplace` failed because the app takes no selection through Accessibility
/// (the field itself was unchanged) — not because the user moved on or edited the text.
func selectionUnsupported(_ why: String) -> Bool { why == selectRefused || why == selectMismatch }

/// After `selectForReplace` succeeded: write the new text over the selection through Accessibility —
/// no clipboard and no key presses. Native text views take it; most web apps do not.
/// `.done` = written and read back; `.untouched` = nothing changed, paste instead; `.unsure` = stop.
enum DirectWrite { case done, untouched, unsure }

func writeOverSelection(_ f: FieldRead, _ text: String) -> DirectWrite {
    guard let before = axString(f.element, kAXValueAttribute as String) else { return .untouched }
    let err = AXUIElementSetAttributeValue(f.element, kAXSelectedTextAttribute as CFString, text as CFString)
    let want = NSString(string: before).replacingCharacters(in: f.range, with: text)
    for _ in 0..<10 {
        usleep(20_000)
        guard let now = axString(f.element, kAXValueAttribute as String) else { continue }
        if sameLines(now) == sameLines(want) { return .done }
        if now != before { return .unsure }                  // changed, but not into what we wrote
    }
    _ = err
    return .untouched
}

/// Web pages and Electron apps keep their own copy of the text, so writing through Accessibility
/// can look right here while the page never hears about it. There the text is pasted instead.
func insideWebContent(_ el: AXUIElement) -> Bool {
    var cur: AXUIElement? = el
    for _ in 0..<60 {
        guard let c = cur else { return false }
        if axString(c, kAXRoleAttribute as String) == "AXWebArea" { return true }
        cur = axAttr(c, kAXParentAttribute as String).flatMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil }
    }
    return false
}

/// After a paste over the selection: did the field's text change at all? (Apps may tidy what
/// was pasted, so the test is "changed", not "equal".) Waits up to ~0.7 s.
func pasteLanded(_ f: FieldRead, before: String) -> Bool {
    for _ in 0..<14 {
        if let now = axString(f.element, kAXValueAttribute as String), now != before { return true }
        usleep(50_000)
    }
    return false
}

/// For a text field Accessibility can't read: select back from the cursor with the keyboard
/// and copy. On success the text stays selected, ready to be pasted over.
func grabFieldWithKeyboard(_ ctx: KeyboardContext) -> Result<String, FieldProblem> {
    waitForModifiersReleased()
    press(kUp, [.maskCommand, .maskShift])                  // select to the start of the field
    usleep(80_000)
    guard var text = grabSelection(ctx) else { return .failure(.empty) }
    if text.count > fieldWholeLimit {                       // a document: only the current paragraph
        press(kRight)
        usleep(40_000)
        press(kUp, [.maskAlternate, .maskShift])
        usleep(80_000)
        guard let paragraph = grabSelection(ctx) else { return .failure(.empty) }
        text = paragraph
    }
    if let problem = checked(text, length: text.utf16.count) {
        press(kRight)                                       // put the cursor back
        return .failure(problem)
    }
    return .success(text)
}

/// Leading blank space, the text itself, trailing blank space.
func splitBlank(_ s: String) -> (lead: String, core: String, trail: String) {
    let core = s.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !core.isEmpty, let r = s.range(of: core) else { return ("", core, "") }
    return (String(s[..<r.lowerBound]), core, String(s[r.upperBound...]))
}
