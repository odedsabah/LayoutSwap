// DictateFlow.swift — the Dictate shortcut: hold it and speak (or tap it, speak, and tap again),
// and what was said is written in the other language.
//
// The words go where typing would go: into the text field that has the cursor. With no text
// field in focus the translation is shown in the island instead, to copy or paste.

import Cocoa
import Speech
import Carbon

enum DictateState { case idle, starting, listening, finishing }

extension App {
    /// Called for every key event before the other shortcuts. True: the event is ours, swallow it.
    func dictateKey(_ type: CGEventType, _ event: CGEvent) -> Bool {
        guard type == .keyDown || type == .keyUp,
              event.getIntegerValueField(.eventSourceUserData) != syntheticMarker else { return false }
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        if type == .keyDown, code == 53, dictateState == .starting || dictateState == .listening {
            DispatchQueue.main.async { self.cancelDictation() }                // Esc: forget what was said
            return true
        }
        guard code == dictateShortcut.keyCode else { return false }
        if type == .keyDown {
            let fresh = event.getIntegerValueField(.keyboardEventAutorepeat) == 0
            // Still held from our press: the key repeats, also after ⌃ or ⌥ was let go first.
            if dictateKeyHeld && !fresh { return true }
            dictateKeyHeld = false                                             // a key-up that never reached us
            guard fresh, event.flags.intersection(modifierMask) == dictateShortcut.flags else { return false }
            dictateKeyHeld = true
            dictateDownAt = Date()
            dictateSecondPress = dictateState != .idle
            DispatchQueue.main.async { if self.dictateSecondPress { self.finishDictation() } else { self.startDictation(source: "shortcut") } }
            return true
        }
        guard dictateKeyHeld else { return false }
        dictateKeyHeld = false
        // Held while speaking: letting go ends it. A short tap leaves it listening until the next press.
        if !dictateSecondPress, Date().timeIntervalSince(dictateDownAt) >= 0.4 {
            DispatchQueue.main.async { self.finishDictation() }
        }
        return true
    }

    @objc func dictateNow() {
        if dictateState == .idle { startDictation(source: "menu") } else { finishDictation() }
    }

    func startDictation(source: String) {
        log("dictate(\(source)): state=\(dictateState) busy=\(busy)")
        guard dictateState == .idle, !busy else { return }
        guard AXIsProcessTrusted() else { NSSound.beep(); openAccessibility(); return }
        guard let conv = converter else { NSSound.beep(); return }
        let p = Provider.current
        if p != .custom && !Keychain.has(p.rawValue) {
            Island.shared.message("Add an API key to start translating what you say.",
                                  symbol: "key.fill", warning: false, action: "Open Settings") { [weak self] in
                self?.showSettings(.translation)
            }
            return
        }
        switch Dictation.access {
        case .granted: break
        case .ask:
            // macOS asks now. The key has been let go by the time the user answers, so don't start listening behind their back.
            Dictation.ask { [weak self] access in
                guard let self else { return }
                log("dictate: access asked -> \(access)")
                if access == .granted {
                    Island.shared.message("Ready. Hold \(self.dictateShortcut.title) and speak.", symbol: "mic.fill", warning: false, hideAfter: 6)
                } else { self.showDictationDenied(access) }
            }
            return
        case let denied: showDictationDenied(denied); return
        }
        // The likelier language listens live: the one spoken last time, else the keyboard's.
        let keyboard = KeyboardContext().currentID == conv.b.id ? conv.b : conv.a
        let likely = [conv.a, conv.b].first { $0.lang == lastSpoken } ?? keyboard
        let layouts = [likely, likely === conv.a ? conv.b : conv.a]
        let locales = layouts.compactMap { speechLocale(for: $0.lang) }
        guard !locales.isEmpty else {
            Island.shared.message("macOS has no speech recognition for \(languageName(conv.a)) or \(languageName(conv.b)).",
                                  symbol: "mic.slash.fill", warning: false, hideAfter: 6)
            return
        }
        dictateState = .starting
        dictateStopOnStart = false
        Island.shared.listening()
        Dictation.shared.start(locales: locales, onWords: { Island.shared.heard($0) }) { [weak self] problem in
            DispatchQueue.main.async {
                guard let self else { return }
                if let problem {
                    log("dictate: not started — \(problem)")
                    self.dictateState = .idle
                    if problem == Dictation.unavailable {
                        Island.shared.message(problem, symbol: "mic.slash.fill", warning: true, action: "Open System Settings") { [weak self] in
                            self?.openDictationSettings()
                        }
                    } else { Island.shared.message(problem, symbol: "mic.slash.fill", warning: true, hideAfter: 6) }
                    return
                }
                guard self.dictateState == .starting else { Dictation.shared.cancel(); return }   // Esc came first
                self.dictateState = .listening
                log("dictate: listening, live in \(locales[0].identifier), then \(locales.dropFirst().map(\.identifier))")
                // A key-up that never arrives must not leave the microphone on.
                self.dictateCap?.invalidate()
                self.dictateCap = Timer.scheduledTimer(withTimeInterval: 120, repeats: false) { [weak self] _ in
                    log("dictate: two minutes — finishing"); self?.finishDictation()
                }
                if self.dictateStopOnStart { self.finishDictation() }
            }
        }
    }

    func showDictationDenied(_ access: Dictation.Access) {
        let microphone = access == .microphoneDenied
        Island.shared.message(microphone ? "LayoutSwap is not allowed to use the microphone. Allow it in System Settings."
                                         : "LayoutSwap is not allowed to use speech recognition. Allow it in System Settings.",
                              symbol: "mic.slash.fill", warning: true, action: "Open System Settings") {
            let pane = microphone ? "Privacy_Microphone" : "Privacy_SpeechRecognition"
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") { NSWorkspace.shared.open(url) }
        }
    }

    /// Writes dictated text at the cursor of the app in front and says how. Runs off the main thread.
    /// Typed, like Convert types — that arrives in every app; only long text is pasted.
    func insert(_ text: String) -> String {
        waitForModifiersReleased()
        if text.count <= 400 { typeText(text); return "typed" }
        return pasteText(text, DispatchQueue.main.sync { KeyboardContext() })
    }

    /// System Settings › Keyboard, where Dictation is switched on and macOS downloads its languages.
    func openDictationSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension?Dictation")!)
    }

    func cancelDictation() {
        guard dictateState == .starting || dictateState == .listening else { return }
        log("dictate: cancelled")
        dictateCap?.invalidate(); dictateCap = nil
        dictateState = .idle
        Dictation.shared.cancel()
        Island.shared.dismiss()
    }

    func finishDictation() {
        if dictateState == .starting { dictateStopOnStart = true; return }     // let go before the microphone was on
        guard dictateState == .listening, let conv = converter else { return }
        dictateCap?.invalidate(); dictateCap = nil
        dictateState = .finishing
        busy = true
        let started = Date()
        let shortcutTitle = dictateShortcut.title
        let front = NSWorkspace.shared.frontmostApplication
        let p = Provider.current, model = p.model, baseURL = Provider.customBaseURL
        let island = Island.shared
        island.working(.transcribing)
        Dictation.shared.stop { heard, seconds in self.queue.async { [self] in
            defer { DispatchQueue.main.async { self.busy = false; self.dictateState = .idle } }
            // Never the words themselves: only how much each language heard and how sure it was.
            let summary = heard.map { "\($0.locale.identifier) \($0.words) words, confidence \(String(format: "%.2f", $0.confidence))"
                + ($0.onDevice ? "" : " (not on this Mac)") + ($0.problem.map { " [\($0)]" } ?? "") }.joined(separator: "; ")
            guard let spoken = pickSpoken(heard) else {
                log("dictate: nothing heard in \(String(format: "%.1f", seconds)) s, loudest \(String(format: "%.2f", Dictation.shared.loudest)) — \(summary)")
                // Not silence: the recognizer itself could not work (a language Apple recognizes needs the internet and Dictation on).
                if let broken = heard.first(where: { $0.failed }) {
                    let lang = String(broken.locale.identifier.prefix { $0 != "-" && $0 != "_" })
                    let name = [conv.a, conv.b].first { $0.lang == lang }.map(languageName) ?? broken.locale.identifier
                    island.message(broken.onDevice
                                   ? "macOS could not recognize speech just now. Try again."
                                   : "macOS could not recognize \(name) speech. It is recognized by Apple, not on this Mac: "
                                     + "check the internet connection, and that Dictation is on in System Settings › Keyboard.",
                                   symbol: "mic.slash.fill", warning: true, action: broken.onDevice ? nil : "Open System Settings") { [weak self] in
                        self?.openDictationSettings()
                    }
                    return
                }
                island.message("I didn't catch that. Hold \(shortcutTitle) and speak.",
                               symbol: "mic.slash.fill", warning: false, hideAfter: 4)
                return
            }
            let lang = String(spoken.locale.identifier.prefix { $0 != "-" && $0 != "_" })
            let from = conv.a.lang == lang ? conv.a : conv.b, to = from === conv.a ? conv.b : conv.a
            log("dictate: \(String(format: "%.1f", seconds)) s of sound, loudest \(String(format: "%.2f", Dictation.shared.loudest)) — \(summary) — spoken: \(lang), "
                + "\(String(format: "%.1f", Date().timeIntervalSince(started)))s after the key")
            // One language heard nothing and the other was not sure of its words: this may be the wrong
            // language, or no words at all. Such a result is shown, not typed into what the user is writing.
            let unsure = spoken.confidence < 0.4 && heard.allSatisfy { $0.locale == spoken.locale || $0.words == 0 }
            if unsure { log("dictate: not sure of that — the result is shown, not typed") }
            else { DispatchQueue.main.async { self.lastSpoken = lang; defaults.set(lang, forKey: Key.lastSpoken) } }
            island.working(.translating)
            // Read here, not on the main thread: after an update macOS may ask for the Keychain password.
            let key = Keychain.get(p.rawValue) ?? ""
            let began = Date()
            switch translate(spoken.text, into: languageName(to), orElse: languageName(from),
                             provider: p, model: model, key: key, baseURL: baseURL) {
            case .failure(let e):
                log("dictate: \(p.rawValue)/\(model) failed after \(String(format: "%.1f", Date().timeIntervalSince(began)))s")
                showTranslationError(e.message)
            case .success(let out):
                log("dictate: \(p.rawValue)/\(model) \(spoken.text.count) -> \(out.count) chars in "
                    + "\(String(format: "%.1f", Date().timeIntervalSince(began)))s")
                write(out, header: "\(languageName(from)) → \(languageName(to))", keyboard: to, front: unsure ? nil : front, showOnly: unsure)
            }
        } }
    }

    /// Puts the translation where typing would go. Runs off the main thread.
    private func write(_ text: String, header: String, keyboard: Layout, front: NSRunningApplication?, showOnly: Bool = false) {
        let island = Island.shared
        waitForModifiersReleased()                           // ⌃ or ⌥ still down would turn the paste into something else
        let bundle = front?.bundleIdentifier ?? "?"
        var canWrite = false
        var offerPaste = true
        var field: AXUIElement?
        if showOnly {
            // decided by the caller
        } else if NSWorkspace.shared.frontmostApplication != front {
            log("dictate: another app came to the front — showing the translation instead")
        } else if terminalApps.contains(bundle) {
            canWrite = true
        } else {
            enableAppAccessibility()
            switch focusedField() {
            case .secure:
                log("dictate: a password field has focus — not touched")
                offerPaste = false
            case .text(let el, _): canWrite = true; field = el
            case .other(let what): log("dictate: focus is on \(what) in \(bundle), not a text field")
            case .none: log("dictate: nothing has focus in \(bundle)")
            }
        }
        // One line, always: speech has no line breaks, and in a terminal a line break would run the command.
        let safe = sanitizeOutput(text, singleLine: true)
        func show() {
            island.result(text, header: header, canReplace: offerPaste, replaceTitle: "Paste") { [weak self] in
                guard let self else { return }
                self.queue.async { usleep(150_000); _ = self.insert(safe) }
            }
            log("dictate: shown in the island (paste \(offerPaste ? "offered" : "not offered"))")
        }
        guard canWrite else { show(); return }
        let before = field.flatMap { axString($0, kAXValueAttribute as String) }
        let how = insert(safe)
        // Where the field can be read, make sure the words really arrived; if not, they are not lost.
        if let field, let before {
            var landed = false
            for _ in 0..<14 where !landed {
                if let now = axString(field, kAXValueAttribute as String), now != before { landed = true } else { usleep(50_000) }
            }
            if !landed {
                log("dictate: the words (\(how)) did not reach the field in \(bundle) (\(describeElement(field)))")
                show()
                return
            }
        }
        DispatchQueue.main.async { self.typed.removeAll(); self.undo = nil }
        switchTo(keyboard)                                   // carry on typing in the language just written
        island.done("Written")
        log("dictate: written into \(bundle) (\(how); \(field.map(describeElement) ?? "terminal"), \(before == nil ? "not checked" : "checked"))")
    }
}
