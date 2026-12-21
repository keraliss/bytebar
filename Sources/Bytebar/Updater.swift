import AppKit
import CryptoKit
import Foundation

/// Checks GitHub Releases for a newer build and installs it in place.
///
/// Every push to `main` makes CI publish a release with two assets: `Bytebar-<version>.zip` and
/// `latest.json`. GitHub serves the newest release's assets at a fixed `releases/latest/download/`
/// URL, which (unlike the REST API) has no per-IP rate limit, so the app only ever fetches that.
@MainActor
final class Updater: ObservableObject {
    enum Phase: Equatable {
        case idle, checking, upToDate
        case available(Release)
        case installing(String)
        case failed(String)
    }

    struct Release: Codable, Equatable {
        let version: String
        let build: Int
        let url: URL
        let sha256: String
        let notes: String?
    }

    /// BYTEBAR_UPDATE_FEED points at another latest.json, for testing an update end to end.
    static let feed = URL(string: ProcessInfo.processInfo.environment["BYTEBAR_UPDATE_FEED"]
        ?? "https://github.com/keraliss/bytebar/releases/latest/download/latest.json")!
    static let releasesPage = URL(string: "https://github.com/keraliss/bytebar/releases")!
    private static let autoKey = "autoInstallUpdates"
    private static let checkEvery: TimeInterval = 6 * 3600

    @Published private(set) var phase: Phase = .idle
    @Published var autoInstall: Bool {
        didSet { UserDefaults.standard.set(autoInstall, forKey: Self.autoKey) }
    }

    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    let build = Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0
    private var timer: Timer?

    init() {
        autoInstall = UserDefaults.standard.object(forKey: Self.autoKey) as? Bool ?? true
    }

    func start() {
        Task { await check() }
        timer = Timer.scheduledTimer(withTimeInterval: Self.checkEvery, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.check() }
        }
    }

    func check(userInitiated: Bool = false) async {
        switch phase {
        case .checking, .installing: return
        default: break
        }
        phase = .checking
        do {
            var req = URLRequest(url: Self.feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
            req.setValue("Bytebar/\(version)", forHTTPHeaderField: "User-Agent")
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw Failure("No release found") }
            let rel = try JSONDecoder().decode(Release.self, from: data)
            if rel.build > build {
                phase = .available(rel)
                if autoInstall && !userInitiated { await install(rel) }
            } else {
                phase = .upToDate
            }
        } catch {
            // A background check that fails (offline, say) stays quiet; a manual one says why.
            phase = userInitiated ? .failed(error.localizedDescription) : .idle
        }
    }

    func install(_ rel: Release) async {
        let target = Bundle.main.bundleURL
        guard target.pathExtension == "app",
              FileManager.default.isWritableFile(atPath: target.deletingLastPathComponent().path) else {
            phase = .failed("Can't replace the app where it is. Move Bytebar to Applications, or download it again.")
            return
        }
        phase = .installing("Downloading \(rel.version)…")
        do {
            let fm = FileManager.default
            let work = fm.temporaryDirectory.appendingPathComponent("bytebar-update-\(UUID().uuidString)")
            try fm.createDirectory(at: work, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: work) }

            let (zip, resp) = try await URLSession.shared.download(from: rel.url)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw Failure("Download failed") }
            let digest = SHA256.hash(data: try Data(contentsOf: zip)).map { String(format: "%02x", $0) }.joined()
            guard digest == rel.sha256.lowercased() else { throw Failure("Download is corrupt (checksum mismatch)") }

            phase = .installing("Installing \(rel.version)…")
            try await run("/usr/bin/ditto", "-x", "-k", zip.path, work.path)
            let fresh = work.appendingPathComponent("Bytebar.app")
            guard let info = Bundle(url: fresh), info.bundleIdentifier == Bundle.main.bundleIdentifier else {
                throw Failure("Downloaded app is not Bytebar")
            }
            try await run("/usr/bin/codesign", "--verify", "--deep", "--strict", fresh.path)

            // A running app's bundle can be swapped out; the new one starts after this one quits.
            _ = try fm.replaceItemAt(target, withItemAt: fresh, backupItemName: nil, options: [])
            relaunch(target)
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    /// Waits for this process to exit (so usage is saved and nettop is stopped), then opens the app.
    private func relaunch(_ app: URL) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \"$0\" 2>/dev/null; do sleep 0.2; done; open \"$1\"",
                       String(ProcessInfo.processInfo.processIdentifier), app.path]
        try? p.run()
        NSApp.terminate(nil)
    }

    private func run(_ tool: String, _ args: String...) async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: tool)
            p.arguments = args
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            p.terminationHandler = { p in
                p.terminationStatus == 0
                    ? c.resume()
                    : c.resume(throwing: Failure("\((tool as NSString).lastPathComponent) failed"))
            }
            do { try p.run() } catch { c.resume(throwing: error) }
        }
    }
}

private struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ s: String) { errorDescription = s }
}
