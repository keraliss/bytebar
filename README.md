# Bytebar

**Where did all your data go? Bytebar shows exactly which app used it.**

Bytebar lives in your Mac's menu bar and shows how much internet data each app has used, for the
current session, today and this month. Every app is ranked, with its download and upload split
and a live speed graph.

It only watches. It never blocks, slows or reroutes anything. It is not a VPN, proxy or firewall.

<p align="center">
  <img src="screenshots/today.png" alt="Bytebar showing today's usage" width="360">
  &nbsp;
  <img src="screenshots/month.png" alt="Bytebar showing this month's usage" width="360">
</p>

## Install

Works on macOS 14 (Sonoma) or later, on Apple silicon and Intel Macs. Free and open source.

1. Download `Bytebar-<version>.zip` from the
   [latest release](https://github.com/keraliss/bytebar/releases/latest).
2. Unzip it and drag `Bytebar.app` into your **Applications** folder.
3. Open it. macOS will block it the first time, because Bytebar is not signed with an Apple
   Developer ID or notarized by Apple (that needs a paid developer account). To allow it:
   - Open **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to
     the Bytebar message, then confirm.
   - On macOS 14 you can instead right-click (or Control-click) `Bytebar.app`, choose **Open**,
     and confirm. macOS 15 and later no longer allow this, so use **Open Anyway** there.
   - Or run this once in Terminal:
     ```sh
     xattr -dr com.apple.quarantine /Applications/Bytebar.app
     ```

You only have to do this once. Updates open without asking.

Rather not run an unsigned app? [Build it from source](#build-from-source) instead.

## Using it

Click the **⇅** icon in the menu bar. **Quit Bytebar** is in the top row (⌘Q with the panel open).

If the sampler uses too much CPU or cannot be monitored, tracking pauses. Quit and reopen
Bytebar to try again. Time spent paused is missing from the totals.

- Switch between **Session** (since Bytebar started), **Today** and **Month** at the top.
- The ring shows your top apps. Below it are your total download and upload and the live speed.
- Every app that used the internet is listed with its share. Hover over an app to see its own
  download and upload.

Bytebar only counts while it is running. To keep it running, add it under
**System Settings → General → Login Items** so it starts when you log in.

## Updates

Bytebar checks for a new version when it starts and every 6 hours. If there is one, it downloads
it, checks the download is complete and intact, replaces itself and restarts. Your history is
kept.

At the bottom of the Bytebar window:
- **Auto-update**: on by default. Turn it off and you get an **Update** button instead.
- **Check for updates**: checks right away.

Updates need Bytebar to be in your Applications folder.

## Privacy

- Your usage history stays on your Mac, in `~/Library/Application Support/Bytebar/usage.json`.
- No account, no analytics, no tracking.
- The only thing Bytebar fetches from the internet is the update check, a small file on this
  project's GitHub releases page, plus the new version when there is one.
- It sees how many bytes each app sent and received, never what was in them: no websites, no
  content.

## Questions

**Will it slow down my internet or my Mac?** No. Bytebar is not in the path of your traffic. Every
2 seconds it reads the byte counts macOS already keeps for each app, using Apple's built-in
`nettop` tool.

**How accurate is it?** It matches what macOS itself reports for each app. Numbers run a little
above the size of the files you download, because they include the extra data every connection
needs. A 100 MiB download (104,857,600 bytes) was counted as 105,150,927 bytes.

**Why are helper apps grouped together?** Background processes that belong to an app count toward
that app. Chrome's helpers count as Google Chrome, and Safari's web-loading process counts as
Safari. Command-line tools such as `curl`, `git` or `node` show up under their own name.

**Does it count traffic inside my Mac?** No. Apps talking to each other on your own Mac (for
example a local development server) are left out. Traffic to other devices, including ones on
your home network, is counted.

**Does it record while it's closed?** No. Anything used while Bytebar was not running is not
counted.

## Uninstall

Quit Bytebar from its window, then delete `Bytebar.app` from Applications. To remove your history
too, delete the folder `~/Library/Application Support/Bytebar`.

## Build from source

Needs macOS 14 or later and the Xcode Command Line Tools (`xcode-select --install`). Full Xcode is
not required.

```sh
git clone https://github.com/keraliss/bytebar.git
cd bytebar
./build.sh install
```

This builds the app, copies it to `/Applications` and starts it. `./build.sh` alone only builds
`Bytebar.app` in the project folder. A copy you build yourself is not blocked by macOS, because it was
not downloaded.

Print the stored totals in a terminal:

```sh
/Applications/Bytebar.app/Contents/MacOS/Bytebar --report
```

Notes for contributors:

- Bytebar runs `nettop -P -L 0 -d -x -n -t external -s 2 -J bytes_in,bytes_out` on a
  pseudo-terminal (nettop buffers its output when writing to a pipe) and adds up the per-process
  deltas. A separate supervisor checks CPU every five seconds. Two consecutive readings at
  or above 20% of one core stop tracking. Closing the app's control pipe (including on a crash)
  makes the supervisor send SIGTERM, escalate to SIGKILL after 500 ms if needed, and reap its
  child. A silent stream times out after 20 seconds. Unexpected exits and timeouts get one
  retry after ten seconds within a five-minute window. Code is in `Sources/Bytebar/`; the UI is in `Views.swift`.
- The Command Line Tools ship without SwiftUI's macro plugin, so `@State` does not compile; view
  state uses small `ObservableObject`s instead.
- The app icon is drawn by `scripts/make-icon.swift`. Rerun `swift scripts/make-icon.swift` after
  editing it.
- Every push to `main` builds the app on GitHub Actions and publishes a release. The version is
  the major.minor in `VERSION` plus the commit count (`0.2.14` is the 14th commit).
  `./build.sh dist` builds the release files locally.

## Checking the sampler

Run `python3 scripts/sampler-tests/run.py` for controlled lifecycle tests with a substitute
child. Run `python3 scripts/verify-live.py` with the guarded build running in Applications
for a two-minute CPU check. Keep the menu closed and the Mac idle. The live check requires
the same three PIDs throughout, requests a normal quit, checks all three PIDs disappear,
and reopens Bytebar. This restarts the Session counter. The idle target is under 1% of
one core combined. The check leaves unrelated nettop processes alone.

## License

MIT. See [LICENSE](LICENSE).
