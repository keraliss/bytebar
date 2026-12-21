# Bytebar

**My Mac used 619 GB this month. Bytebar shows exactly which app did it.**

A macOS menu-bar app that shows how much internet data each app has sent and received, for the
current session, today and this month. Every app ranked, download and upload split, a live speed
graph. It never blocks or slows anything: it only reads the kernel's per-process byte counters
through `/usr/bin/nettop`, so nothing sits in your network path. No proxy, no VPN, no firewall.
Just the truth about your data.

## Download

Grab the latest build from [Releases](https://github.com/keraliss/bytebar/releases), unzip, and
move Bytebar to Applications. Needs macOS 14 or later. Prefer building it yourself? See below.

<p align="center">
  <img src="screenshots/today.png" alt="Bytebar showing today's usage" width="360">
  &nbsp;
  <img src="screenshots/month.png" alt="Bytebar showing this month's usage" width="360">
</p>

## Build and run

Needs macOS 14 or later and the Xcode Command Line Tools (`xcode-select --install`). Full Xcode
is not required.

```sh
./build.sh install
```

This builds the app, copies it to `/Applications` (so it shows up in Launchpad and Spotlight) and
starts it. `./build.sh` alone only builds `Bytebar.app` in this folder. To start it at login,
add it under System Settings → General → Login Items.

The menu bar shows a small ⇅ icon. Click it for Session / Today / Month totals: a ring of the top
apps, the download and upload split, a live speed graph, and every app with a usage bar. Hover an
app to see its own download and upload.

The UI is in `Sources/Bytebar/Views.swift`. The Command Line Tools ship without SwiftUI's
macro plugin, so `@State` does not compile; view state uses small `ObservableObject`s instead.

The app icon is drawn by `scripts/make-icon.swift`; rerun `swift scripts/make-icon.swift` after
editing it to regenerate `Resources/AppIcon.icns`.

Print the stored totals in a terminal:

```sh
Bytebar.app/Contents/MacOS/Bytebar --report
```

## How it works

- Runs `nettop -P -L 0 -d -x -n -t external -s 2 -J bytes_in,bytes_out` on a pseudo-terminal
  (nettop buffers its output when writing to a pipe) and adds up the per-process deltas it prints
  every 2 seconds. Loopback traffic is excluded, so only traffic on real network interfaces counts.
- Processes inside an `.app` bundle count toward that app (Chrome's helpers count as Google
  Chrome). XPC services such as WebKit's networking process count toward the app that launched
  them (Safari). Command-line tools (`curl`, `node`, `git`) keep their own name.
- Totals are saved every 10 seconds and on quit to
  `~/Library/Application Support/Bytebar/usage.json`, one entry per day per app. "Session"
  starts when the app launches.

## Accuracy

Counts include TCP/TLS overhead, so they run slightly above the file size. A 100 MiB download
(104,857,600 bytes) with `curl` was recorded as 105,150,927 bytes, the same figure nettop reports
for that process, even though curl had exited before the next sample. Nothing is recorded while
the app is not running.

## License

MIT. See [LICENSE](LICENSE).
