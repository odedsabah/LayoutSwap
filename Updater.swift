// Updater.swift — asks GitHub whether a newer LayoutSwap exists, and installs it.
//
// Installing is strict: the download must be signed with the same certificate as the copy that
// is running, be the same app, and be a newer version. If anything is off, nothing is replaced
// and the download page opens instead.

import Foundation
import AppKit
import Security

struct Release: Equatable {
    let version: String
    let page: URL
    let zip: URL?
}

enum UpdateState: Equatable {
    case idle, checking, upToDate
    case available(String)
    case downloading(String)
    case failed(String)
}

struct UpdateError: Error { let message: String }

/// "1.10" is newer than "1.9"; "1.3" is not newer than "1.3.0".
func versionIsNewer(_ a: String, than b: String) -> Bool {
    func parts(_ s: String) -> [Int] { s.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 } }
    let x = parts(a), y = parts(b)
    for i in 0..<max(x.count, y.count) {
        let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
        if p != q { return p > q }
    }
    return false
}

enum UpdateFeed {
    static let repo = "odedsabah/LayoutSwap"
    static let latest = URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!
    static let page = URL(string: "https://github.com/\(repo)/releases/latest")!

    private static func load(_ request: URLRequest) -> Result<Data, UpdateError> {
        var out: Result<Data, UpdateError> = .failure(UpdateError(message: "no answer"))
        let done = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error { out = .failure(UpdateError(message: error.localizedDescription)) }
            else if let http = response as? HTTPURLResponse, http.statusCode != 200 { out = .failure(UpdateError(message: "HTTP \(http.statusCode)")) }
            else if let data { out = .success(data) }
            done.signal()
        }.resume()
        done.wait()
        return out
    }

    /// The newest release. `anyHost` is for the command-line test only; the app accepts GitHub links alone.
    /// Waits for the network: call off the main thread.
    static func fetch(_ url: URL = latest, anyHost: Bool = false) -> Result<Release, UpdateError> {
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("\(appName)/\(appVersion)", forHTTPHeaderField: "User-Agent")
        switch load(req) {
        case .failure(let e): return .failure(e)
        case .success(let data):
            guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let tag = json["tag_name"] as? String else { return .failure(UpdateError(message: "unexpected answer")) }
            func trusted(_ s: String?) -> URL? {
                guard let s, let u = URL(string: s) else { return nil }
                if anyHost { return u }
                return u.scheme == "https" && u.host == "github.com" && u.path.hasPrefix("/\(repo)/") ? u : nil
            }
            let assets = (json["assets"] as? [[String: Any]]) ?? []
            let zip = assets.first { ($0["name"] as? String)?.lowercased().hasSuffix(".zip") == true }
            let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
            return .success(Release(version: version, page: trusted(json["html_url"] as? String) ?? page,
                                    zip: trusted(zip?["browser_download_url"] as? String)))
        }
    }

    /// Downloads a file (at most 60 MB) to `destination`. Call off the main thread.
    static func download(_ url: URL, to destination: URL) -> UpdateError? {
        var req = URLRequest(url: url, timeoutInterval: 120)
        req.setValue("\(appName)/\(appVersion)", forHTTPHeaderField: "User-Agent")
        var problem: UpdateError? = UpdateError(message: "no answer")
        let done = DispatchSemaphore(value: 0)
        URLSession.shared.downloadTask(with: req) { file, response, error in
            defer { done.signal() }
            if let error { problem = UpdateError(message: error.localizedDescription); return }
            if let http = response as? HTTPURLResponse, http.statusCode != 200 { problem = UpdateError(message: "HTTP \(http.statusCode)"); return }
            guard let file else { return }
            let size = ((try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? Int) ?? 0
            guard size > 0, size < 60_000_000 else { problem = UpdateError(message: "download has an unexpected size (\(size))"); return }
            do { try FileManager.default.moveItem(at: file, to: destination); problem = nil }
            catch { problem = UpdateError(message: error.localizedDescription) }
        }.resume()
        done.wait()
        return problem
    }
}

enum Installer {
    /// The rule a new copy must meet: signed with the certificate this running copy was signed with.
    /// A copy signed without a certificate (a plain local build) can only vouch for itself, so it
    /// cannot check an update at all.
    static func ownRequirement() -> Result<SecRequirement, UpdateError> {
        var me: SecCode?, fixed: SecStaticCode?, req: SecRequirement?, text: CFString?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me,
              SecCodeCopyStaticCode(me, [], &fixed) == errSecSuccess, let fixed,
              SecCodeCopyDesignatedRequirement(fixed, [], &req) == errSecSuccess, let req,
              SecRequirementCopyString(req, [], &text) == errSecSuccess, let text else {
            return .failure(UpdateError(message: "this copy has no readable signature"))
        }
        let rule = text as String
        guard rule.contains("certificate") || rule.contains("anchor"), !rule.contains("cdhash") else {
            return .failure(UpdateError(message: "this copy was not signed with a certificate"))
        }
        return .success(req)
    }

    /// nil when `app` is a genuine, newer LayoutSwap; otherwise the reason it was refused.
    static func refusal(of app: URL, newerThan current: String) -> UpdateError? {
        let rule: SecRequirement
        switch ownRequirement() {
        case .failure(let e): return e
        case .success(let r): rule = r
        }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else {
            return UpdateError(message: "the download is not an app")
        }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        let status = SecStaticCodeCheckValidityWithErrors(code, flags, rule, nil)
        guard status == errSecSuccess else {
            let why = SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)"
            return UpdateError(message: "the download's signature was refused: \(why)")
        }
        guard let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")) as? [String: Any],
              let id = info["CFBundleIdentifier"] as? String, let version = info["CFBundleShortVersionString"] as? String else {
            return UpdateError(message: "the download has no readable Info.plist")
        }
        guard id == Bundle.main.bundleIdentifier ?? "app.layoutswap.LayoutSwap" else { return UpdateError(message: "the download is another app (\(id))") }
        guard versionIsNewer(version, than: current) else { return UpdateError(message: "the download (\(version)) is not newer than \(current)") }
        return nil
    }

    /// nil when the app at `target` can be replaced by this user.
    static func targetProblem(_ target: URL) -> UpdateError? {
        let fm = FileManager.default, path = target.path
        if target.pathExtension != "app" { return UpdateError(message: "not running from an app bundle") }
        if path.contains("/AppTranslocation/") || path.hasPrefix("/Volumes/") {
            return UpdateError(message: "the app is not in an Applications folder")
        }
        if !fm.isWritableFile(atPath: target.deletingLastPathComponent().path) || !fm.isDeletableFile(atPath: path) {
            return UpdateError(message: "no permission to replace \(path)")
        }
        return nil
    }

    /// Downloads `zip`, checks it, and puts it where `target` is. On any failure `target` is left as it was.
    /// Call off the main thread.
    static func install(zip: URL, over target: URL, newerThan current: String) -> UpdateError? {
        let fm = FileManager.default
        if let p = targetProblem(target) { return p }
        if case .failure(let e) = ownRequirement() { return e }
        let work: URL
        do { work = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true) }
        catch { return UpdateError(message: "no place to unpack: \(error.localizedDescription)") }
        defer { try? fm.removeItem(at: work) }

        let archive = work.appendingPathComponent("update.zip"), unpacked = work.appendingPathComponent("new")
        if zip.isFileURL {
            do { try fm.copyItem(at: zip, to: archive) } catch { return UpdateError(message: error.localizedDescription) }
        } else if let p = UpdateFeed.download(zip, to: archive) {
            return UpdateError(message: "download failed: \(p.message)")
        }
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-x", "-k", archive.path, unpacked.path]
        do { try ditto.run() } catch { return UpdateError(message: "could not unpack: \(error.localizedDescription)") }
        ditto.waitUntilExit()
        guard ditto.terminationStatus == 0,
              let fresh = (try? fm.contentsOfDirectory(at: unpacked, includingPropertiesForKeys: nil))?.first(where: { $0.pathExtension == "app" })
        else { return UpdateError(message: "the download did not unpack to an app") }

        if let refused = refusal(of: fresh, newerThan: current) { return refused }

        let old = work.appendingPathComponent("old.app")
        do { try fm.moveItem(at: target, to: old) } catch { return UpdateError(message: "could not move the old copy: \(error.localizedDescription)") }
        do { try fm.moveItem(at: fresh, to: target) }
        catch {
            try? fm.moveItem(at: old, to: target)                         // put the old copy back
            return UpdateError(message: "could not put the new copy in place: \(error.localizedDescription)")
        }
        return nil
    }
}

final class Updater: ObservableObject {
    static let shared = Updater()
    private static let autoKey = "checkForUpdates", lastKey = "lastUpdateCheck", toldKey = "updateNotified"

    @Published var state: UpdateState = .idle
    private(set) var latest: Release?
    private var timer: Timer?

    var automatic: Bool {
        get { defaults.object(forKey: Updater.autoKey) == nil ? true : defaults.bool(forKey: Updater.autoKey) }
        set { objectWillChange.send(); defaults.set(newValue, forKey: Updater.autoKey) }
    }

    /// At launch: look once a day while the app runs (if the user has not turned it off).
    func start() {
        let look = { [weak self] in
            guard let self, self.automatic else { return }
            let last = defaults.object(forKey: Updater.lastKey) as? Date ?? .distantPast
            if Date().timeIntervalSince(last) > 22 * 3600 { self.check(manual: false) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: look)
        timer = Timer.scheduledTimer(withTimeInterval: 3 * 3600, repeats: true) { _ in look() }
    }

    func check(manual: Bool) {
        if state == .checking { return }
        if case .downloading = state { return }
        let before = state
        state = .checking
        DispatchQueue.global(qos: .utility).async {
            let result = UpdateFeed.fetch()
            DispatchQueue.main.async {
                defaults.set(Date(), forKey: Updater.lastKey)
                switch result {
                case .failure(let e):
                    log("update check failed: \(e.message)")
                    // A failed look in the background should not hide a version already found.
                    if manual { self.state = .failed("Couldn't reach GitHub. Try again later.") }
                    else if case .available = before { self.state = before } else { self.state = .idle }
                case .success(let release):
                    self.latest = release
                    let newer = versionIsNewer(release.version, than: appVersion)
                    log("update check: latest \(release.version), running \(appVersion)")
                    self.state = newer ? .available(release.version) : .upToDate
                    if newer, !manual, defaults.string(forKey: Updater.toldKey) != release.version {
                        defaults.set(release.version, forKey: Updater.toldKey)
                        Island.shared.message("\(appName) \(release.version) is available.",
                                              symbol: "arrow.down.circle.fill", warning: false,
                                              action: "Update", hideAfter: 14) { [weak self] in self?.install() }
                    }
                }
            }
        }
    }

    /// Downloads and installs the version found, then starts it. Opens the download page when that
    /// is not possible on this Mac.
    func install() {
        guard case .available(let version) = state, let release = latest else { check(manual: true); return }
        let target = Bundle.main.bundleURL
        var blocker = Installer.targetProblem(target)
        if blocker == nil, case .failure(let e) = Installer.ownRequirement() { blocker = e }
        guard blocker == nil, let zip = release.zip else {
            log("update: opening the download page (\(blocker?.message ?? "the release has no zip"))")
            NSWorkspace.shared.open(release.page)
            return
        }
        state = .downloading(version)
        Island.shared.working(.updating)
        DispatchQueue.global(qos: .userInitiated).async {
            let problem = Installer.install(zip: zip, over: target, newerThan: appVersion)
            DispatchQueue.main.async {
                if let problem {
                    log("update: not installed — \(problem.message)")
                    self.state = .available(version)
                    Island.shared.message("The update couldn't be installed automatically.",
                                          action: "Open Download Page") { NSWorkspace.shared.open(release.page) }
                    return
                }
                log("update: installed \(version), restarting")
                Island.shared.done("Updated — restarting")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) {
                    let again = Process()
                    again.executableURL = URL(fileURLWithPath: "/bin/sh")
                    again.arguments = ["-c", "sleep 0.7; /usr/bin/open \"$0\" --args --quiet", target.path]
                    try? again.run()
                    NSApp.terminate(nil)
                }
            }
        }
    }
}
