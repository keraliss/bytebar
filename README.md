# Bytebar

A macOS menu-bar app that shows how much internet data each app has sent and received, for the
current session, today and this month. Every app is ranked with a usage bar, with the download
and upload split and a live speed graph. Hover an app to see its own download and upload.

Bytebar never blocks or slows anything. It only reads the kernel's per-process byte counters
through `/usr/bin/nettop`, so nothing sits in the network path: no proxy, no VPN, no firewall,
no kernel extension.

## Install

Download the latest build from [Releases](https://github.com/keraliss/bytebar/releases), unzip it,
and move `Bytebar.app` to `/Applications`. Needs macOS 14 or later.

Bytebar is not signed with an Apple Developer ID and is not notarized, so macOS Gatekeeper will
refuse to open it the first time. To allow it:

1. Right-click (or Control-click) `Bytebar.app` and choose **Open**, then confirm **Open** in the
   dialog. Or:
2. Try to open it once, then go to **System Settings -> Privacy & Security**, scroll to the
   message that Bytebar was blocked, and click **Open Anyway**.

You only need to do this once. After that it launches normally. To start it at login, add it
under **System Settings -> General -> Login Items**.

If you would rather not run an unsigned binary, build it from source instead; see below.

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
starts it. `./build.sh` alone only builds `Bytebar.app` in this folder. A locally built copy is
not quarantined, so Gatekeeper does not block it.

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
