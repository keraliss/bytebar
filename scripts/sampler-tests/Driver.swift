import Foundation

@main
enum Driver {
    static func main() {
        if CommandLine.arguments.last == SamplerGuard.mode { exit(SamplerGuard.run()) }
        signal(SIGTERM, SIG_IGN)
        let sampler = Sampler(onPause: { reason in
            print(reason)
            fflush(stdout)
        }) { _ in
            print("sample")
            fflush(stdout)
        }
        sampler.start()
        sampler.start()
        _ = readLine()
        sampler.stop()
        sampler.stop()
    }
}
