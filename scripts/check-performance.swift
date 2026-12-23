// swiftc -O Sources/Bytebar/{Sampler,SamplerGuard,Store}.swift scripts/check-performance.swift -o /tmp/check-bytebar && /tmp/check-bytebar
import Foundation

@main
struct PerformanceChecks {
    @MainActor static func main() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = Store(url: url)
        var changes = 0
        let subscription = store.objectWillChange.sink { changes += 1 }
        defer { subscription.cancel() }

        let header = ",bytes_in,bytes_out,\r\n"
        var samples: [[Delta]] = []
        let sampler = Sampler { samples.append($0) }
        let stream = header + "old.0,999,999,\r\n" + header
            + "Café, Test.0,12,6,\r\nidle.0,0,0,\r\nbad.0,4,x,\r\n" + header + header
        for byte in stream.utf8 { sampler.consume(Data([byte])) }
        precondition(samples.count == 2 && samples[0].count == 1 && samples[1].isEmpty)
        store.add(samples[0], interval: 2)
        precondition(store.rate.rx == 6 && store.rate.tx == 3 && changes == 0)
        store.menuVisible = true
        store.add(samples[1], interval: 2)
        precondition(changes == 2 && store.history.suffix(2).elementsEqual([9, 0]))
        store.menuVisible = false
        store.save()
        precondition(Store.load(from: url).session["Café, Test"]?.total == 18)
        try FileManager.default.removeItem(at: url)
        store.add([], interval: 2)
        store.save()
        precondition(!FileManager.default.fileExists(atPath: url.path))

        let rows = (0..<30).map { Delta(app: "test\($0)", appPath: "/test", rx: 100, tx: 20) }
        let elapsed = ContinuousClock().measure {
            for _ in 0..<1000 { store.add(rows, interval: 2) }
        }
        precondition(changes == 2)
        for period in Period.allCases { precondition(store.usage(period)["test0"]?.total == 120000) }
        print("1,000 hidden samples of 30 rows in \(elapsed), no UI notifications")
    }
}
