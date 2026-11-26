import AppKit
import Darwin

/// One nettop row: bytes an app moved during the last interval.
struct Delta {
    let app: String
    let appPath: String?
    let rx: UInt64
    let tx: UInt64
}

/// Streams `nettop` in delta mode. nettop only reads kernel socket counters, so nothing sits in the
/// network path. It block-buffers when stdout is a pipe, so it runs on a pty to get each sample live.
final class Sampler {
    private let interval: Int
    private let onDeltas: ([Delta]) -> Void
    private var process: Process?
    // Kept alive here: a deallocated FileHandle closes the pty and nettop exits.
    private var reader: FileHandle?
    private var pending = ""
    // The first sample nettop prints is cumulative since each process started, not a delta.
    private var headersSeen = 0
    private var batch: [Delta] = []
    private var names: [String: (String, String?)] = [:]
    private let queue = DispatchQueue(label: "sampler")

    init(interval: Int = 2, onDeltas: @escaping ([Delta]) -> Void) {
        self.interval = interval
        self.onDeltas = onDeltas
    }

    func start() { queue.async { self.launch() } }

    func stop() {
        queue.sync {
            process?.terminationHandler = nil
            process?.terminate()
            process = nil
            reader?.readabilityHandler = nil
            reader = nil
        }
    }

    private func launch() {
        var m: Int32 = 0, s: Int32 = 0
        guard openpty(&m, &s, nil, nil, nil) == 0 else { return }
        pending = ""
        headersSeen = 0
        batch = []

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
        p.arguments = ["-P", "-L", "0", "-d", "-x", "-n", "-t", "external",
                       "-s", String(interval), "-J", "bytes_in,bytes_out"]
        let slave = FileHandle(fileDescriptor: s, closeOnDealloc: true)
        p.standardOutput = slave
        p.standardInput = slave
        p.standardError = FileHandle.nullDevice
        p.terminationHandler = { [weak self] _ in
            guard let self else { return }
            self.queue.asyncAfter(deadline: .now() + 5) {
                if self.process != nil { self.launch() }
            }
        }
        do { try p.run() } catch { close(m); return }
        try? slave.close()
        process = p

        let reader = FileHandle(fileDescriptor: m, closeOnDealloc: true)
        self.reader = reader
        reader.readabilityHandler = { [weak self] h in
            let data = h.availableData
            guard let self else { return }
            if data.isEmpty { h.readabilityHandler = nil; return }
            self.queue.async { self.consume(data) }
        }
    }

    private func consume(_ data: Data) {
        // A pty ends lines with \r\n, which Swift treats as one Character that never equals "\n".
        pending += String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\r", with: "")
        while let nl = pending.firstIndex(of: "\n") {
            let line = pending[..<nl].trimmingCharacters(in: .whitespacesAndNewlines)
            pending.removeSubrange(...nl)
            if line.hasPrefix(",") {
                // A header ends the previous sample. Report it even when empty so an idle
                // network reads as zero rather than keeping the last rate.
                if headersSeen >= 2 { onDeltas(batch) }
                batch = []
                headersSeen += 1
                continue
            }
            guard headersSeen >= 2, let d = parse(line) else { continue }
            batch.append(d)
        }
    }

    private func parse(_ line: String) -> Delta? {
        // "<name>.<pid>,<bytes_in>,<bytes_out>," — parse from the right in case a name has commas.
        var f = line.split(separator: ",", omittingEmptySubsequences: false)
        if f.last == "" { f.removeLast() }
        guard f.count >= 3, let tx = UInt64(f[f.count - 1]), let rx = UInt64(f[f.count - 2]),
              rx > 0 || tx > 0 else { return nil }
        let key = f[..<(f.count - 2)].joined(separator: ",")
        let (app, path) = resolve(key)
        return Delta(app: app, appPath: path, rx: rx, tx: tx)
    }

    private func resolve(_ key: String) -> (String, String?) {
        if let hit = names[key] { return hit }
        var name = key
        var pid: pid_t = 0
        if let dot = key.lastIndex(of: "."), let n = Int32(key[key.index(after: dot)...]) {
            name = String(key[..<dot])
            pid = n
        }
        var result: (String, String?) = (name, nil)
        if pid > 0, let path = executablePath(pid) {
            if let app = appFromPath(path) {
                result = app
            } else if path.contains(".xpc/"), let owner = runningApp(responsiblePid(pid)) {
                result = owner
            } else {
                // Command-line tools keep their own name: their responsible process is the
                // terminal that started them, which would hide what actually used the data.
                result = ((path as NSString).lastPathComponent, nil)
            }
        }
        names[key] = result
        return result
    }

    private func runningApp(_ pid: pid_t) -> (String, String?)? {
        guard let app = NSRunningApplication(processIdentifier: pid), let n = app.localizedName,
              app.bundleURL != nil else { return nil }
        return (n, app.bundleURL?.path)
    }

    /// XPC services (WebKit networking for Safari, for example) are attributed to the app that
    /// launched them. The call is private SPI, so it is looked up at runtime and skipped if missing.
    private func responsiblePid(_ pid: pid_t) -> pid_t {
        typealias Fn = @convention(c) (pid_t) -> pid_t
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2),
                              "responsibility_get_pid_responsible_for_pid") else { return pid }
        let r = unsafeBitCast(sym, to: Fn.self)(pid)
        return r > 0 ? r : pid
    }

    private func executablePath(_ pid: pid_t) -> String? {
        var buf = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 else { return nil }
        return String(cString: buf)
    }

    /// The outermost `.app` in the path, so nested helper apps count toward their parent app.
    private func appFromPath(_ path: String) -> (String, String?)? {
        guard let r = path.range(of: ".app/") else { return nil }
        let bundle = String(path[..<r.lowerBound]) + ".app"
        let name = (bundle as NSString).lastPathComponent.replacingOccurrences(of: ".app", with: "")
        return (name, bundle)
    }
}
