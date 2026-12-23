import AppKit
import SwiftUI

@main
enum EntryPoint {
    @MainActor static func main() {
        if CommandLine.arguments.dropFirst().first == SamplerGuard.mode {
            exit(SamplerGuard.run())
        }
        BytebarApp.main()
    }
}

struct BytebarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    init() {
        if CommandLine.arguments.contains("--report") {
            printReport()
            exit(0)
        }
    }

    var body: some Scene {
        MenuBarExtra {
            UsageView(store: delegate.store, updater: delegate.updater)
        } label: {
            Image(systemName: "arrow.up.arrow.down.circle")
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = Store()
    let updater = Updater()
    private var sampler: Sampler?
    private var termSource: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        sampler = Sampler(onPause: { [store] reason in
            Task { @MainActor in store.pause(reason) }
        }) { [store] deltas in
            Task { @MainActor in
                store.add(deltas, interval: 2)
            }
        }
        sampler?.start()
        // `kill` and logout send SIGTERM, which skips applicationWillTerminate unless caught.
        signal(SIGTERM, SIG_IGN)
        let term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        term.setEventHandler { NSApp.terminate(nil) }
        term.resume()
        termSource = term
        updater.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        sampler?.stop()
        store.save()
    }
}

private func printReport() {
    let f = Store.load()
    let sections: [(String, AppUsage)] = [
        ("Session (since \(f.sessionStart.formatted()))", f.session),
        ("Today", f.days[Store.dayKey()] ?? [:]),
        ("This month", Store.month(f)),
    ]
    for (title, apps) in sections {
        print("== \(title)")
        for (app, u) in apps.sorted(by: { $0.value.total > $1.value.total }) {
            let name = app.padding(toLength: 32, withPad: " ", startingAt: 0)
            print("\(name) in \(String(u.rx).leftPad(14))  out \(String(u.tx).leftPad(14))  (\(formatBytes(u.total)))")
        }
        print()
    }
}

private extension String {
    func leftPad(_ n: Int) -> String { String(repeating: " ", count: max(0, n - count)) + self }
}
