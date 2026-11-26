import Foundation

struct Usage: Codable {
    var rx: UInt64 = 0
    var tx: UInt64 = 0
    var total: UInt64 { rx + tx }
}

typealias AppUsage = [String: Usage]

struct StoreFile: Codable {
    /// "yyyy-MM-dd" in local time → per-app usage for that day.
    var days: [String: AppUsage] = [:]
    var appPaths: [String: String] = [:]
    var sessionStart: Date = Date()
    var session: AppUsage = [:]
}

enum Period: String, CaseIterable, Identifiable {
    case session = "Session", today = "Today", month = "Month"
    var id: String { rawValue }
}

@MainActor
final class Store: ObservableObject {
    @Published private(set) var file: StoreFile
    /// Bytes per second over the last sample, for the live rate in the menu.
    @Published private(set) var rate = Usage()
    @Published var period: Period = .today
    /// Combined bytes per second for the last 60 samples, oldest first, for the live graph.
    @Published private(set) var history = [Double](repeating: 0, count: 60)
    private var dirty = false

    nonisolated static let url: URL = {
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = support.appendingPathComponent("Bytebar", isDirectory: true)
        // The app used to be called DataTracker; carry its history over once.
        let legacy = support.appendingPathComponent("DataTracker", isDirectory: true)
        if !fm.fileExists(atPath: dir.path), fm.fileExists(atPath: legacy.path) {
            try? fm.moveItem(at: legacy, to: dir)
        }
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("usage.json")
    }()

    nonisolated static func load() -> StoreFile {
        guard let data = try? Data(contentsOf: url),
              let f = try? JSONDecoder.iso.decode(StoreFile.self, from: data) else { return StoreFile() }
        return f
    }

    init() {
        file = Store.load()
        file.session = [:]
        file.sessionStart = Date()
        dirty = true
    }

    nonisolated static func dayKey(_ d: Date = Date()) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    func add(_ deltas: [Delta], interval: Double) {
        let day = Store.dayKey()
        var sum = Usage()
        for d in deltas {
            file.days[day, default: [:]][d.app, default: Usage()].rx += d.rx
            file.days[day, default: [:]][d.app, default: Usage()].tx += d.tx
            file.session[d.app, default: Usage()].rx += d.rx
            file.session[d.app, default: Usage()].tx += d.tx
            if let p = d.appPath { file.appPaths[d.app] = p }
            sum.rx += d.rx
            sum.tx += d.tx
        }
        rate = Usage(rx: UInt64(Double(sum.rx) / interval), tx: UInt64(Double(sum.tx) / interval))
        history.removeFirst()
        history.append(Double(rate.total))
        dirty = true
    }

    func usage(_ period: Period) -> AppUsage {
        switch period {
        case .session: return file.session
        case .today: return file.days[Store.dayKey()] ?? [:]
        case .month: return Store.month(file)
        }
    }

    nonisolated static func month(_ f: StoreFile, now: Date = Date()) -> AppUsage {
        let prefix = String(dayKey(now).prefix(8))
        var out: AppUsage = [:]
        for (day, apps) in f.days where day.hasPrefix(prefix) {
            for (app, u) in apps {
                out[app, default: Usage()].rx += u.rx
                out[app, default: Usage()].tx += u.tx
            }
        }
        return out
    }

    func save() {
        guard dirty, let data = try? JSONEncoder.iso.encode(file) else { return }
        try? data.write(to: Store.url, options: .atomic)
        dirty = false
    }
}

extension JSONEncoder {
    static let iso: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }()
}

extension JSONDecoder {
    static let iso: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}

private let byteFormatter: ByteCountFormatter = {
    let f = ByteCountFormatter()
    f.countStyle = .file
    f.allowsNonnumericFormatting = false
    return f
}()

func formatBytes(_ b: UInt64) -> String {
    byteFormatter.string(fromByteCount: Int64(b))
}
