// Dictation.swift — speak instead of typing: LayoutSwap listens, works out which of the user's two
// languages was spoken, and hands the words on to be translated into the other one.
//
// The listening is done by macOS's own speech recognizer. Where the Mac has the language on the
// device (see `SpeechEar.onDevice`) the sound never leaves it; otherwise macOS sends it to Apple.
//
// macOS serves one recognizer at a time (two running together: one of them hears nothing), so
// the likelier language listens live and the other is played the recording afterwards. Each
// says how sure it was of its words; the surer one is the language that was spoken.

import Speech
import AVFoundation

/// The speech-recognizer locale for a keyboard layout's language ("he" → he-IL), if macOS has one.
func speechLocale(for lang: String) -> Locale? {
    guard !lang.isEmpty else { return nil }
    func dashed(_ l: Locale) -> String { l.identifier.replacingOccurrences(of: "_", with: "-") }
    let all = SFSpeechRecognizer.supportedLocales().filter { dashed($0).split(separator: "-").first.map(String.init) == lang }
    guard !all.isEmpty else { return nil }
    // The user's own region first ("en-GB" for someone in Britain), then the most common one.
    let region = Locale.current.region?.identifier ?? ""
    let common = ["en": "US", "he": "IL", "ar": "SA", "ru": "RU", "fr": "FR", "es": "ES", "de": "DE", "pt": "BR",
                  "it": "IT", "zh": "CN", "ja": "JP", "ko": "KR", "nl": "NL", "tr": "TR", "pl": "PL", "uk": "UA"]
    for wanted in [region, common[lang] ?? ""] where !wanted.isEmpty {
        if let l = all.first(where: { dashed($0) == "\(lang)-\(wanted)" }) { return l }
    }
    return all.sorted { dashed($0) < dashed($1) }.first
}

/// What one recognizer made of the sound.
struct Heard {
    let locale: Locale
    let text: String
    /// How sure the recognizer was, 0…1, averaged over the words (0 when it gives no figure).
    let confidence: Double
    let words: Int
    let onDevice: Bool
    let problem: String?
    /// The recognizer could not work at all (no connection, Dictation switched off) — as opposed to hearing no speech.
    let failed: Bool
}

/// One recognizer listening in one language. Feed it sound with `append`, then call `end`.
final class SpeechEar {
    let locale: Locale
    let onDevice: Bool
    private let recognizer: SFSpeechRecognizer
    private let request = SFSpeechAudioBufferRecognitionRequest()
    private var task: SFSpeechRecognitionTask?
    private let lock = NSLock()
    /// What was said so far. After a pause the recognizer closes the sentence — that is the only
    /// time it says how sure it was — and starts again from nothing, so the closed ones are kept here.
    private var closed: [(text: String, confidence: Double, words: Int)] = []
    private var open = ""
    private var finished = false
    private var completion: ((Heard) -> Void)?
    #if DEBUG
    var trace: ((String) -> Void)?
    #endif
    /// Called (on any thread) each time more words are recognized.
    var onWords: ((String) -> Void)?

    init?(locale: Locale) {
        guard let r = SFSpeechRecognizer(locale: locale), r.isAvailable else { return nil }
        self.locale = locale
        recognizer = r
        onDevice = r.supportsOnDeviceRecognition
    }

    func start() {
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = onDevice       // never send sound away when the Mac can do it itself
        if #available(macOS 13, *) { request.addsPunctuation = true }
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }
            if let result {
                let t = result.bestTranscription
                #if DEBUG
                self.trace?("final \(result.isFinal) closed \(result.speechRecognitionMetadata != nil) words \(t.segments.count) | \(t.formattedString)")
                #endif
                let text = t.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                self.lock.lock()
                if result.isFinal || result.speechRecognitionMetadata != nil {
                    if !text.isEmpty { self.closed.append((text, t.segments.map { Double($0.confidence) }.reduce(0, +), t.segments.count)) }
                    self.open = ""
                } else { self.open = text }
                let all = self.wholeText
                self.lock.unlock()
                self.onWords?(all)
                if result.isFinal { self.finish(nil) }
            }
            if let error {
                // 1110 and 203 are how macOS says "no speech in this sound"; anything else is a real failure.
                let e = error as NSError
                self.finish("\(e.localizedDescription) (\(e.code))", failed: e.code != 1110 && e.code != 203)
            }
        }
    }

    /// How many characters were heard but never closed with a confidence (for the log).
    var unfinished: Int { lock.lock(); defer { lock.unlock() }; return open.count }

    /// Everything heard so far, without the invisible direction marks that right-to-left
    /// languages come back with. Call with the lock held.
    private var wholeText: String {
        let marks = CharacterSet(charactersIn: "\u{200E}\u{200F}\u{202A}\u{202B}\u{202C}")
        let joined = (closed.map(\.text) + [open]).filter { !$0.isEmpty }.joined(separator: " ")
        return String(joined.unicodeScalars.filter { !marks.contains($0) }).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func append(_ buffer: AVAudioPCMBuffer) { request.append(buffer) }

    /// No more sound is coming: `done` gets what was heard (once, on any thread).
    func end(timeout: TimeInterval = 4, _ done: @escaping (Heard) -> Void) {
        lock.lock(); completion = done; let already = finished; lock.unlock()
        if already { deliver(nil); return }
        request.endAudio()
        // A recognizer that never answers must not leave the user waiting.
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { self.finish("no final answer in time", failed: true) }
    }

    func cancel() { task?.cancel(); lock.lock(); finished = true; completion = nil; lock.unlock() }

    private var problemSeen: String?
    private var failedSeen = false
    private func finish(_ problem: String?, failed: Bool = false) {
        lock.lock()
        if finished { lock.unlock(); return }
        finished = true; problemSeen = problem; failedSeen = failed
        lock.unlock()
        deliver(problem)
    }

    private func deliver(_ problem: String?) {
        lock.lock()
        guard let done = completion else { lock.unlock(); return }
        completion = nil
        let words = closed.map(\.words).reduce(0, +)
        let heard = Heard(locale: locale, text: wholeText,
                          confidence: words == 0 ? 0 : closed.map(\.confidence).reduce(0, +) / Double(words), words: words,
                          onDevice: onDevice, problem: problem ?? problemSeen, failed: failedSeen && closed.isEmpty)
        lock.unlock()
        done(heard)
    }
}

/// Which language was spoken: the one whose recognizer was surest of its words. `heard[0]`
/// listened live, in the likelier language.
///
/// When two are about equally sure — a Hebrew sentence full of English terms does that — a
/// language with its own alphabet wins if its recognizer wrote mostly in that alphabet (played
/// English, the Hebrew recognizer writes Latin words); otherwise the likelier language keeps it.
func pickSpoken(_ heard: [Heard]) -> Heard? {
    let said = heard.filter { !$0.text.isEmpty }
    guard let top = said.max(by: { $0.confidence < $1.confidence }) else { return nil }
    let close = said.filter { top.confidence - $0.confidence <= 0.1 }
    if close.count == 1 { return top }
    func ownAlphabet(_ h: Heard) -> Bool {
        let letters = h.text.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        return !letters.isEmpty && Double(letters.filter { $0.value > 0x24F }.count) / Double(letters.count) >= 0.7
    }
    let own = close.filter(ownAlphabet)
    return own.count == 1 ? own[0] : close[0]
}

/// Turns loudness on a fixed scale into "how loud for this microphone and this voice": the room's
/// own noise counts as 0 and the loudest recent speech as 1, so a quiet microphone moves the
/// listening figure as much as a loud one. Used from the audio thread only.
struct Meter {
    private var floor: Float = 1, peak: Float = 0
    private(set) var loudest: Float = 0
    mutating func level(_ raw: Float) -> Float {
        loudest = max(loudest, raw)
        floor = raw < floor ? raw : floor + 0.0005                   // the quietest so far, creeping up slowly
        peak = raw > peak ? raw : max(raw, peak - 0.004)             // the loudest lately, fading over a few seconds
        let range = max(0.18, peak - floor)
        return min(1, max(0, (raw - floor - 0.03) / (range - 0.03)))
    }
}

/// The microphone, and the recognizers that listen to it.
final class Dictation {
    static let shared = Dictation()
    private let queue = DispatchQueue(label: "layoutswap.audio")       // everything below runs here
    private var engine: AVAudioEngine?
    private let lock = NSLock()
    private var recorded: [AVAudioPCMBuffer] = []
    private var seconds = 0.0
    private var live: SpeechEar?
    private var others: [Locale] = []
    private var meter = Meter()
    /// The loudest the voice got, 0…1 on the fixed scale, for the log.
    var loudest: Float { meter.loudest }
    /// How much of the recording the second language hears to decide who was spoken to.
    private let sample = 6.0

    enum Access { case granted, ask, microphoneDenied, speechDenied }
    static let unavailable = "macOS speech recognition is not available right now. Turn on Dictation in System Settings › Keyboard, and check the internet connection."

    /// Where each language is recognized: 0 on this Mac, 1 by Apple (needs the internet), 2 not at all.
    static func place(for lang: String) -> Int {
        guard let locale = speechLocale(for: lang), let r = SFSpeechRecognizer(locale: locale) else { return 2 }
        return r.supportsOnDeviceRecognition ? 0 : 1
    }

    static var access: Access {
        let mic = AVCaptureDevice.authorizationStatus(for: .audio), speech = SFSpeechRecognizer.authorizationStatus()
        if mic == .denied || mic == .restricted { return .microphoneDenied }
        if speech == .denied || speech == .restricted { return .speechDenied }
        return mic == .notDetermined || speech == .notDetermined ? .ask : .granted
    }

    /// macOS asks the user for the microphone and for speech recognition (each once, ever).
    static func ask(_ done: @escaping (Access) -> Void) {
        AVCaptureDevice.requestAccess(for: .audio) { _ in
            SFSpeechRecognizer.requestAuthorization { _ in DispatchQueue.main.async { done(access) } }
        }
    }

    /// Turns the microphone on. `locales[0]` listens live and reports its words through `onWords`.
    /// `done` gets nil, or what went wrong.
    func start(locales: [Locale], onWords: @escaping (String) -> Void, done: @escaping (String?) -> Void) {
        queue.async { [self] in
            guard AVCaptureDevice.default(for: .audio) != nil else { done("No microphone was found."); return }
            let ears = locales.compactMap { SpeechEar(locale: $0) }
            guard let ear = ears.first else { done(Dictation.unavailable); return }
            // A fresh engine every time: one that saw the microphone change can refuse to start.
            let engine = AVAudioEngine()
            self.engine = engine
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { done("No microphone was found."); return }
            lock.lock(); recorded = []; seconds = 0; lock.unlock()
            meter = Meter()
            others = ears.dropFirst().map(\.locale)
            ear.onWords = onWords
            ear.start()
            live = ear
            input.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buffer, _ in
                guard let self, let copy = Dictation.copy(buffer) else { return }
                ear.append(copy)
                self.lock.lock()
                self.recorded.append(copy)
                self.seconds += Double(copy.frameLength) / copy.format.sampleRate
                self.lock.unlock()
                micLevel = self.meter.level(Dictation.level(copy))
            }
            engine.prepare()
            do { try engine.start() } catch {
                log("dictate: the microphone did not start (\((error as NSError).code))")
                input.removeTap(onBus: 0); ear.cancel(); live = nil; self.engine = nil
                done("The microphone could not be started.")
                return
            }
            done(nil)
        }
    }

    /// Turns the microphone off and gives what each language made of the sound: the live one first.
    /// `seconds` is how long the recording was.
    func stop(_ done: @escaping (_ heard: [Heard], _ seconds: Double) -> Void) {
        queue.async { [self] in
            usleep(250_000)                              // people let go on the last syllable
            silence()
            guard let ear = live else { done([], 0); return }
            live = nil
            lock.lock(); let sound = recorded, length = seconds; recorded = []; lock.unlock()
            done(withOthers(wait(ear, timeout: 4), sound, others), length)
        }
    }

    /// Plays the recording to the other languages, one at a time, and returns everyone's answer.
    func withOthers(_ live: Heard, _ sound: [AVAudioPCMBuffer], _ others: [Locale]) -> [Heard] {
        // The live recognizer now and then comes back with nothing although there was speech;
        // its language then hears the recording like the others do.
        var first = live
        if live.words == 0, let again = replay(sound, live.locale, timeout: 8) {
            log("dictate: \(live.locale.identifier) heard nothing live\(live.problem.map { " [\($0)]" } ?? ""); "
                + "from the recording: \(again.words) words\(again.problem.map { " [\($0)]" } ?? "")")
            if again.words > 0 { first = again }
        }
        var heard = [first]
        for locale in others {
            // A few seconds are enough to tell the language — taken from where the talking starts,
            // not from a silence before it. The whole recording only if this one wins.
            let begin = max(0, (sound.firstIndex { Dictation.level($0) > 0.3 } ?? 0) - 12)
            var part: [AVAudioPCMBuffer] = [], partLength = 0.0, length = 0.0
            for (i, b) in sound.enumerated() {
                let t = Double(b.frameLength) / b.format.sampleRate
                if i >= begin, partLength < sample { part.append(b); partLength += t }
                length += t
            }
            guard var second = replay(part, locale, timeout: 6) else { continue }
            if part.count < sound.count, pickSpoken([first, second])?.locale == locale,
               let whole = replay(sound, locale, timeout: max(6, length * 0.6 + 3)) { second = whole }
            heard.append(second)
        }
        return heard
    }

    /// Turns the microphone off and forgets what was said.
    func cancel() {
        queue.async { [self] in
            silence()
            live?.cancel(); live = nil
            lock.lock(); recorded = []; lock.unlock()
        }
    }

    private func silence() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        micLevel = 0
    }

    private func replay(_ sound: [AVAudioPCMBuffer], _ locale: Locale, timeout: TimeInterval) -> Heard? {
        guard let ear = SpeechEar(locale: locale) else { return nil }
        ear.start()
        sound.forEach { ear.append($0) }
        return wait(ear, timeout: timeout)
    }

    private func wait(_ ear: SpeechEar, timeout: TimeInterval) -> Heard {
        let answered = DispatchSemaphore(value: 0)
        var heard = Heard(locale: ear.locale, text: "", confidence: 0, words: 0, onDevice: ear.onDevice, problem: "no answer", failed: true)
        ear.end(timeout: timeout) { heard = $0; answered.signal() }
        withExtendedLifetime(ear) { _ = answered.wait(timeout: .now() + timeout + 1) }
        return heard
    }

    /// The tap's buffer belongs to the audio engine; what is kept must be a copy.
    private static func copy(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength) else { return nil }
        copy.frameLength = buffer.frameLength
        let from = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: buffer.audioBufferList))
        let to = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
        for (a, b) in zip(from, to) { if let src = a.mData, let dst = b.mData { memcpy(dst, src, Int(min(a.mDataByteSize, b.mDataByteSize))) } }
        return copy
    }

    /// Loudness 0…1: silence and room noise near 0, a normal speaking voice around the middle.
    static func level(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let data = buffer.floatChannelData, buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        let n = Int(buffer.frameLength)
        for i in 0..<n { let v = data[0][i]; sum += v * v }
        let db = 20 * log10(max(sqrt(sum / Float(n)), 0.000_01))
        return min(1, max(0, (db + 52) / 40))
    }
}

#if DEBUG
/// Test builds only: runs every sound file in a folder through a recognizer for each of the given
/// languages, one after the other (two at once do not work: macOS serves only one of them), and
/// writes what each one made of it. The first language hears the file at speaking speed, as live
/// listening does; the others get the whole recording at once, as the second pass does.
func runSpeechTest(folder: String, languages: [String], out: String) {
    var lines: [String] = []
    func say(_ s: String) { lines.append(s); print(s) }
    func save() { try? lines.joined(separator: "\n").write(toFile: out, atomically: true, encoding: .utf8) }
    say("speech-test results")
    SFSpeechRecognizer.requestAuthorization { status in
        say("authorization: \(status.rawValue) (3 = allowed)")
        guard status == .authorized else { save(); exit(1) }
        let locales = languages.compactMap { speechLocale(for: $0) }
        say("locales: \(locales.map(\.identifier))")
        save()
        let files = ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { $0.hasSuffix(".aiff") }.sorted()
        DispatchQueue.global().async {
            for name in files {
                guard let file = try? AVAudioFile(forReading: URL(fileURLWithPath: folder).appendingPathComponent(name)) else { continue }
                var buffers: [AVAudioPCMBuffer] = []
                while let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 2048),
                      (try? file.read(into: buffer, frameCount: 2048)) != nil, buffer.frameLength > 0 { buffers.append(buffer) }
                let seconds = Double(file.length) / file.processingFormat.sampleRate
                say("\(name)  (\(String(format: "%.1f", seconds)) s of sound)")
                guard let ear = locales.first.flatMap({ SpeechEar(locale: $0) }) else { say("   no recognizer"); continue }
                let traceBegan = Date()
                if CommandLine.arguments.contains("--trace") {
                    ear.trace = { say("      \(String(format: "%5.2f", Date().timeIntervalSince(traceBegan))) \($0)") }
                }
                ear.start()
                for b in buffers {
                    ear.append(b)
                    usleep(UInt32(Double(b.frameLength) / file.processingFormat.sampleRate * 1_000_000))
                }
                let began = Date()
                let done = DispatchSemaphore(value: 0)
                var first: Heard?
                ear.end { first = $0; done.signal() }
                withExtendedLifetime(ear) { _ = done.wait(timeout: .now() + 10) }
                guard let first else { say("   no answer"); continue }
                let all = Dictation.shared.withOthers(first, buffers, Array(locales.dropFirst()))
                for (n, h) in all.enumerated() {
                    say("   \(h.locale.identifier) \(n == 0 ? "live" : "replay") confidence \(String(format: "%.2f", h.confidence)) words \(h.words)"
                        + " chars \(h.text.count)\(h.problem.map { " problem: \($0)" } ?? "") | \(h.text)")
                }
                say("   everything answered \(String(format: "%.2f", Date().timeIntervalSince(began))) s after the end")
                say("   picked: \(pickSpoken(all)?.locale.identifier ?? "nothing")")
                save()
            }
            say("finished"); save(); exit(0)
        }
    }
    dispatchMain()
}
#endif
