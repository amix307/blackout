# Blackout

A small native macOS menu bar app that turns off your only external monitor — manually, when the Mac is idle, or on a strict schedule — and turns it back on with a command or on keyboard/mouse input after an automatic turn-off.

**Language:** English · [Русский](README.ru.md)

## Features

- Manual turn-off and turn-on with global hotkeys and menu commands.
- Ordinary idle turn-off (one-shot per idle cycle).
- Night idle mode with its own interval and timeout.
- Strict schedule: one turn-off at a chosen time on chosen weekdays, independent of idle exceptions and never replayed after a missed occurrence.
- Idle exceptions: video in Chrome/Firefox, an app actively capturing the microphone, Zoom screen sharing (`CptHost`), and selected applications.
- Pause automation for 30 minutes … 8 hours or until resumed manually.
- Optional auto-wake from keyboard or keyboard + mouse after an automatic turn-off (off by default).
- Russian and English interface; language can be switched in Settings without restarting.
- Launch at login (off by default).
- No Dock icon; no Accessibility, microphone, or screen-recording permissions requested.

## Requirements

- macOS 13 or later.
- At most one external monitor connected; a built-in display may also be present.
- The monitor must be connected directly or through a normal USB-C/Thunderbolt/HDMI/DisplayPort connection that macOS can reconfigure in software.

## Installation (DMG)

1. Download `Blackout-1.0.0.dmg` from [Releases](https://github.com/amix307/blackout/releases/latest).
2. Open the disk image and drag **Blackout** onto the **Applications** shortcut.
3. Open **Applications → Blackout**.
4. If macOS blocks the first launch: the app is signed locally (ad-hoc) and not notarized by Apple. Open it with right-click → **Open** → **Open**, or go to **System Settings → Privacy & Security → Open Anyway**, or run:

   ```sh
   xattr -dr com.apple.quarantine /Applications/Blackout.app
   ```

5. The monitor icon appears in the menu bar. There is no Dock icon — Blackout runs as a menu bar agent.

The command-line tool is bundled inside the app: `/Applications/Blackout.app/Contents/Resources/blackoutctl`. Building from source also produces a standalone copy at `dist/blackoutctl`.

## Before enabling automation

All automatic rules are **off** on first launch. Only manual actions are available:

| Action | Default hotkey |
| --- | --- |
| Turn off the monitor | `⌃⌥⌘M` |
| Turn on the monitor | `⇧⌃⌥⌘M` |

Check real turn-off and turn-on with the explicit test before turning on automatic rules:

```sh
/Applications/Blackout.app/Contents/Resources/blackoutctl test-cycle --off-seconds 4
```

The only screen turns off for 4 seconds and should come back automatically. If the picture does not return, press the monitor's power button (or reconnect its cable) and do not enable automatic rules.

Blackout does not change brightness, inputs, resolution, or power settings, and does not put the Mac to sleep. It requests no Accessibility, microphone, or screen-recording permissions.

## Menu bar menu

The menu shows:

- monitor state: `Monitor: active — 34R83Q (confirmed)`, `Monitor: not detected (last confirmed state — turned off programmatically)`, or `Monitor: not detected; state unknown`;
- the last command and its result: `state confirmed` / `error: …` / `command sent, state not confirmed: …`;
- automation pause reason, active idle exceptions (e.g. `Timer paused: video — …`, `… active microphone — …`, `… screen sharing — …`, `… selected application — …`), and the next automation (strict schedule, idle countdown, or `Automation is off`);
- notices, for example when no external monitor is found or several external monitors are connected.

Actions:

- **Turn Off Monitor** — works while automation is paused and during any idle exception. Pressing it when the monitor is already off does not send another command.
- **Turn On Monitor** — shown only when the system turn-on function is available; enabled only when the monitor was turned off programmatically by Blackout.
- **Pause Automation** — 30 minutes, 1, 2, 4, 8 hours, or until resumed manually.
- **Resume Automation** — starts a fresh idle cycle.
- **Settings…**, **Diagnostics…**, **Quit**.

## Settings

1. **Interface Language** — Follow system (default), Русский, English. Applies immediately to menus, settings, diagnostics, notifications, and `blackoutctl`. "Follow system" uses the primary language of macOS: Russian for a Russian system, English otherwise.
2. **Manual Control** — global hotkeys for turning the monitor off and on. Click a field and press a shortcut to change it. The turn-on hotkey can be cleared with Delete.
3. **Ordinary Idle** — off by default; timeout 15 minutes by default. When there has been no user input for longer than the timeout, the monitor is turned off once. After that the cycle is considered handled; a new cycle starts after input or a confirmed turn-on of the monitor.
4. **Night Idle** — off by default; interval 00:00–08:00, timeout 2 minutes by default. Inside the night interval the night timeout replaces the ordinary one. The interval may cross midnight (e.g. 22:00–06:00). When the interval ends, the ordinary timeout simply returns; the monitor is not forced on. The night rule can be used without the ordinary one.
5. **Strict Schedule** — off by default; time 23:00, all weekdays by default. One turn-off at the chosen time on the chosen weekdays, even during video, a call, screen sharing, or while a selected application is active. Pausing automation also stops the schedule. Missed occurrences (during pause, at app launch, after Mac wake, clock change, or time-zone change) are not replayed. An occurrence that has already fired is not repeated after a manual turn-on, rule re-evaluation, app restart, clock change, or time-zone change. After a manual turn-on, ordinary/night idle rules and their exceptions continue to apply.
6. **Idle Exceptions** — all four exceptions pause only the ordinary and night timers. They do not stop manual turn-off or the strict schedule. After the last exception ends, a full new timeout starts. An exception never turns on a monitor that was already turned off.
   - **Video** — triggered by a system "keep display awake" request from video: Google Chrome — `Video Wake Lock`, Firefox — `video-playing`. Audio-only playback (music) does not pause the timer. IINA, Safari, Edge, Comet, and other players are not detected automatically — add them as a selected application or use a pause.
   - **Calls — active microphone** — triggered when an app from the list (Telegram, Zoom, Google Chrome, Firefox, Safari, Jitsi, Yandex Telemost, Kontur.Talk, FaceTime) is actually capturing the microphone. This is a microphone-in-use sign, not proof of a call: a voice message also pauses the timer. Screen sharing without a microphone is not detected this way.
   - **Screen sharing — Zoom (CptHost)** — triggered when Zoom's helper process `CptHost` is running. Screen sharing from browsers and other apps is not detected automatically — use a pause or an application exception.
   - **Selected Applications** — **Add Application…** lets you choose an `.app`; its bundle identifier is used. Mode **while the application is active** (default) pauses the timer only when the app is frontmost; **while the application is running** also counts in the background. Several applications with different modes can be added.
7. **Turn-On After Automatic Turn-Off** — off by default; keyboard; or keyboard and mouse. Applies only to a turn-off by idle or strict schedule. A manual turn-off is never cancelled by accidental input — use the explicit command or hotkey. Events from the turn-off itself do not count as wake input. If the monitor is turned on with its power button or comes back after reconnecting the cable, Blackout notices it in the active list and starts a new idle cycle without immediately turning it off again.
8. **Launch at Login** — off by default. Creates a per-user LaunchAgent at `~/Library/LaunchAgents/local.monitorblackout.loginitem.plist`. It can also be disabled in **System Settings → General → Login Items**. If the app is moved, the agent path is updated on the next launch.

## Command-line tool `blackoutctl`

`blackoutctl` is optional: the app works without it and never calls it. It is a diagnostic and explicit hardware-test tool. It does not control a running instance of Blackout, does not change the app's settings or state, and `on` only restores a monitor turned off by `blackoutctl off`. The tool and the app do not coordinate display operations with each other, so before running `test-cycle` or `off` pause automation and do not use manual commands in the app.

If a previous turn-off or test was interrupted or not confirmed, the saved target is kept even while the monitor is still listed as active, so it can still be restored after a delayed disconnect. A new turn-off for a different monitor is refused until that target is restored or `hardware-test.json` is removed; retrying the same monitor and failing restores the previous saved record. A `hardware-test.json` written by an older build without confirmation information is treated conservatively as unconfirmed; if the monitor stays on, remove the file to clear it.

```sh
blackoutctl help
blackoutctl status                     # displays, mechanism, settings, input, active exceptions
blackoutctl probe                      # detailed input, power assertions, microphone, Zoom CptHost
blackoutctl list                       # display list only
blackoutctl test-cycle --off-seconds 4 # EXPLICIT test: turn off, wait, turn back on and confirm
blackoutctl off --hold                 # turn off and leave off (e.g. to test the monitor's power button)
blackoutctl on                         # turn back on a monitor turned off by `blackoutctl off`
```

> `test-cycle` and `off` really turn off the screen. Use them intentionally.

The output language follows the Interface Language setting (system language by default).

## Data and uninstall

Data is stored in `~/Library/Application Support/MonitorBlackout/`:

| File | Purpose |
| --- | --- |
| `settings.json` | settings, including `language` (`system` / `ru` / `en`) |
| `state.json` | engine state: last command, stored turn-off target, last handled schedule occurrence, pause |
| `blackout.log` | technical log of launches, commands, pauses, and setting changes |

Set `BLACKOUT_DATA_DIR` to use another directory, for example for testing:

```sh
BLACKOUT_DATA_DIR=/tmp/blackout-test /Applications/Blackout.app/Contents/MacOS/Blackout
BLACKOUT_DATA_DIR=/tmp/blackout-test /Applications/Blackout.app/Contents/Resources/blackoutctl status
```

To uninstall:

1. Turn off **Launch at Login** in Settings (or delete `~/Library/LaunchAgents/local.monitorblackout.loginitem.plist`).
2. Choose **Quit** from the menu bar menu.
3. Delete `/Applications/Blackout.app` and, if desired, `~/Library/Application Support/MonitorBlackout/`.

## Build from source

Requires macOS 13+ and Swift 6.0+ (Command Line Tools are sufficient; Xcode is not required). No third-party dependencies. The package is built in Swift 6 language mode.

```sh
./scripts/build_app.sh   # release build of Blackout and blackoutctl; assembles and ad-hoc signs dist/Blackout.app
./scripts/build_dmg.sh   # additionally creates dist/Blackout-<version>.dmg with an Applications shortcut
./scripts/test.sh        # runs the self-contained checks (rules, storage, detectors, CLI parsing, localization)
```

Source layout:

- `Sources/BlackoutCore` — pure rules engine, schedule, settings, storage, localization, CLI argument parsing.
- `Sources/BlackoutSystem` — display reconfiguration, exception detectors, input activity, launch-at-login agent, display descriptions.
- `Sources/BlackoutPresentation` — localized UI/CLI strings and status/date formatters, shared by the app and CLI.
- `Sources/Blackout` — AppKit/SwiftUI menu bar app, settings windows and coordinator.
- `Sources/blackoutctl` — command-line diagnostics and hardware tests.
- `Tests/BlackoutChecks` — self-contained checks (run via `BlackoutChecks`).
- `Support/Info.plist`, `scripts/`.

## Limitations

- Blackout manages exactly **one** external monitor. If no external monitor is found or several external monitors are connected, automatic and manual commands are not sent.
- Programmatic turn-on uses a system display-configuration function (`SLSConfigureDisplayEnabled` / fallback `CGSConfigureDisplayEnabled`) that is not a public Apple API. If it is unavailable on your macOS version, the turn-on command and auto-wake are hidden and the monitor can only be turned on with its power button. macOS updates may change this behavior.
- Video is detected automatically only for Chrome (`Video Wake Lock`) and Firefox (`video-playing`). "Call" means active microphone capture by a known app and does not prove a call is in progress. Screen sharing is detected automatically only for Zoom `CptHost`.
- The app is ad-hoc signed, not notarized by Apple. See the installation note about the first launch.
- Run one instance of Blackout at a time; settings and pause state are not synchronized between multiple copies.
- Active-microphone (call) detection uses the CoreAudio process list, which is available on macOS 14.4 and later. On macOS 13 it is unavailable and reported as such in Diagnostics; use a pause or a selected application instead.
- Mirroring, virtual displays created by remote-access tools, and display adapters that hide monitor identity may prevent reliable targeting. In that case the app refuses to guess rather than sending a command to the wrong display.
- The app is not a root service and cannot manage the monitor before you log in.

## License

[MIT](LICENSE) © 2026 Mikhail Alekseev. You are free to use, copy, modify, merge, publish, distribute, sublicense, and sell copies of this software; see [`LICENSE`](LICENSE) for the full text.
