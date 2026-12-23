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
    private let onPause: (String) -> Void
    private let onDeltas: ([Delta]) -> Void
    private var process: Process?
    private var control: FileHandle?
    private var reader: DispatchSourceRead?
    private var deadline: DispatchSourceTimer?
    private var running = false
    private var generation = 0
    private var failedAt: ContinuousClock.Instant?
    private var pending: [UInt8] = []
    // The first sample nettop prints is cumulative since each process started, not a delta.
    private var headersSeen = 0
    private var batch: [Delta] = []
    private var names: [String: (String, String?)] = [:]
    private let queue = DispatchQueue(label: "sampler", qos: .utility)

    init(onPause: @escaping (String) -> Void = { _ in }, onDeltas: @escaping ([Delta]) -> Void) {
        self.onPause = onPause
        self.onDeltas = onDeltas
    }

    func start() {
        queue.async {
            guard !self.running else { return }
            self.running = true
            self.launch()
        }
    }

    func stop() {
        queue.sync {
            running = false
            generation += 1
            shutdown()
        }
    }

    private func shutdown() {
        deadline?.cancel()
        deadline = nil
        // Keep the PTY open until the guard has terminated and reaped nettop.
        try? control?.close()
        control = nil
        process?.waitUntilExit()
        process = nil
        reader?.cancel()
        reader = nil
    }

    private func failed(_ reason: String, retry: Bool) {
        shutdown()
        generation += 1
        let recentFailure = failedAt.map { $0.duration(to: .now) <= .seconds(300) } ?? false
        if retry && !recentFailure {
            failedAt = .now
            let token = generation
            queue.asyncAfter(deadline: .now() + 10) {
                if self.running && self.generation == token { self.launch() }
            }
        } else {
            running = false
            onPause(reason)
        }
    }

    private func launch() {
        var m: Int32 = 0, s: Int32 = 0
        guard openpty(&m, &s, nil, nil, nil) == 0 else {
            failed("Cannot open sampler terminal", retry: true)
            return
        }
        let slave = FileHandle(fileDescriptor: s, closeOnDealloc: true)
        defer { try? slave.close() }
        guard fcntl(m, F_SETFD, FD_CLOEXEC) == 0, fcntl(m, F_SETFL, O_NONBLOCK) == 0 else {
            close(m)
            failed("Cannot configure sampler", retry: true)
            return
        }
        pending.removeAll()
        headersSeen = 0
        batch = []
        names.removeAll()
        generation += 1
        let token = generation
        let pipe = Pipe()
        let p = Process()
        p.executableURL = Bundle.main.executableURL
        p.arguments = [SamplerGuard.mode]
        p.standardInput = pipe
        p.standardOutput = slave
        p.standardError = FileHandle.nullDevice
        p.terminationHandler = { [weak self] finished in
            guard let self else { return }
            self.queue.async {
                guard self.process === finished else { return }
                if finished.terminationReason != .exit {
                    self.failed("Sampler supervisor stopped", retry: false)
                } else if finished.terminationStatus == SamplerGuard.overBudget {
                    self.failed("High sampler CPU", retry: false)
                } else if finished.terminationStatus == SamplerGuard.unmonitored {
                    self.failed("Cannot monitor sampler CPU", retry: false)
                } else {
                    self.failed("Sampler exited", retry: true)
                }
            }
        }
        do { try p.run() } catch {
            close(m)
            failed("Cannot launch sampler", retry: true)
            return
        }
        process = p
        control = pipe.fileHandleForWriting
        let fd = m
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setCancelHandler { close(fd) }
        source.setEventHandler { [weak self, weak p] in
            guard let self, let p, self.process === p else { return }
            var bytes = [UInt8](repeating: 0, count: 32768)
            let n = read(fd, &bytes, bytes.count)
            if n > 0 {
                self.consume(Data(bytes.prefix(n)))
            } else if n == 0 || (errno != EAGAIN && errno != EINTR) {
                self.reader?.cancel()
            }
        }
        reader = source
        source.resume()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.setEventHandler { [weak self] in
            guard let self, self.generation == token else { return }
            self.failed("No sampler output", retry: true)
        }
        deadline = timer
        timer.schedule(deadline: .now() + 20)
        timer.resume()
    }

    func consume(_ data: Data) {
        // Split once on LF before decoding so fragmented UTF-8 and CRLF survive pipe reads.
        pending.append(contentsOf: data)
        var start = 0
        defer { pending.removeFirst(start) }
        for end in pending.indices where pending[end] == 10 {
            var line = pending[start..<end]
            start = end + 1
            while line.last == 13 || line.last == 32 || line.last == 9 { line.removeLast() }
            while line.first == 32 || line.first == 9 { line.removeFirst() }
            if line.first == 44 {
                if headersSeen >= 2 { onDeltas(batch) }
                batch = []
                headersSeen += 1
                deadline?.schedule(deadline: .now() + 20)
                continue
            }
            guard headersSeen >= 2, let d = parse(line) else { continue }
            batch.append(d)
        }
    }

    private func parse(_ row: ArraySlice<UInt8>) -> Delta? {
        // Skip idle processes before allocating strings. Names can contain commas.
        let line = row.last == 44 ? row.dropLast() : row
        guard !line.suffix(4).elementsEqual(",0,0".utf8),
              let outComma = line.lastIndex(of: 44),
              let inComma = line[..<outComma].lastIndex(of: 44),
              let tx = UInt64(String(decoding: line[(outComma + 1)...], as: UTF8.self)),
              let rx = UInt64(String(decoding: line[(inComma + 1)..<outComma], as: UTF8.self)),
              rx > 0 || tx > 0 else { return nil }
        let key = String(decoding: line[..<inComma], as: UTF8.self)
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
        if names.count >= 2048 { names.removeAll(keepingCapacity: true) }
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
