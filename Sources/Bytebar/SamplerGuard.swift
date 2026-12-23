import Darwin

/// Runs in a separate copy of the executable, before AppKit starts. Only the
/// app owns the control pipe writer. EOF survives even SIGKILL of the app.
enum SamplerGuard {
    static let mode = "--sampler-guard"
    static let overBudget: Int32 = 42
    static let unmonitored: Int32 = 43

    static func run() -> Int32 {
        // Keep the supervisor alive through group shutdown. Reset dispositions
        // explicitly for nettop, including the app's ignored SIGTERM.
        signal(SIGTERM, SIG_IGN)
        signal(SIGHUP, SIG_IGN)
        signal(SIGINT, SIG_IGN)
        signal(SIGCHLD, SIG_DFL)
        var input = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
        guard poll(&input, 1, 0) == 0 else { return 1 }
        var child: pid_t = 0
        guard spawn(&child) else { return 1 }
        // We alone reap this PID. Never signal it after waitpid has reaped it.
        var start = mach_absolute_time()
        var cpu: UInt64 = 0
        var hot = 0
        while true {
            let event = poll(&input, 1, 5000)
            if event < 0 && errno == EINTR { continue }
            if exited(child) { return 1 }
            if event != 0 || getppid() == 1 {
                stop(child)
                return 0
            }
            guard let total = cpuTicks(child) else {
                stop(child)
                return unmonitored
            }
            // Both rusage_info and mach_absolute_time use Mach ticks.
            let now = mach_absolute_time()
            let fraction = Double(total &- cpu) / Double(now - start)
            hot = fraction >= 0.20 ? hot + 1 : 0
            if hot >= 2 {
                stop(child)
                return overBudget
            }
            cpu = total
            start = now
        }
    }

    static func cpuTicks(_ pid: pid_t) -> UInt64? {
        var info = rusage_info_v2()
        let status = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V2, $0)
            }
        }
        return status == 0 ? info.ri_user_time + info.ri_system_time : nil
    }

    private static func exited(_ pid: pid_t) -> Bool {
        var status: Int32 = 0
        let result = waitpid(pid, &status, WNOHANG)
        return result == pid || (result < 0 && errno == ECHILD)
    }

    private static func stop(_ pid: pid_t) {
        kill(pid, SIGTERM)
        for _ in 0..<20 {
            if exited(pid) { return }
            usleep(25_000)
        }
        kill(pid, SIGKILL)
        var status: Int32 = 0
        while waitpid(pid, &status, 0) < 0 && errno == EINTR {}
    }

    private static func spawn(_ pid: inout pid_t) -> Bool {
        var attr: posix_spawnattr_t?
        var actions: posix_spawn_file_actions_t?
        guard posix_spawnattr_init(&attr) == 0 else { return false }
        defer { posix_spawnattr_destroy(&attr) }
        guard posix_spawn_file_actions_init(&actions) == 0 else { return false }
        defer { posix_spawn_file_actions_destroy(&actions) }
        var defaults = sigset_t()
        var mask = sigset_t()
        sigemptyset(&defaults)
        for sig in [SIGTERM, SIGINT, SIGHUP, SIGPIPE] { sigaddset(&defaults, sig) }
        sigemptyset(&mask)
        guard posix_spawnattr_setsigdefault(&attr, &defaults) == 0,
              posix_spawnattr_setsigmask(&attr, &mask) == 0,
              posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK)) == 0,
              posix_spawn_file_actions_adddup2(&actions, STDOUT_FILENO, STDIN_FILENO) == 0 else { return false }
        var args = ["/usr/bin/nettop", "-P", "-L", "0", "-d", "-x", "-n", "-t", "external",
                    "-s", "2", "-J", "bytes_in,bytes_out"]
        #if SAMPLER_TEST
        if let fixture = getenv("BYTEBAR_FIXTURE") { args = [String(cString: fixture)] }
        #endif
        var argv = args.map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }
        return posix_spawn(&pid, args[0], &actions, &attr, &argv, environ) == 0
    }
}
