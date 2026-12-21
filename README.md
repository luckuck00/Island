# Island

**English** · [繁體中文](README.zh-TW.md)

Island puts CPU and memory gauges on either side of your Mac’s camera notch. Hover over the notch or press **⌃ ⇧ Space** to switch audio output, control music, check your calendar, or start a timer.

**v1.3.9** · Apple silicon (arm64) · macOS 12+ deployment target · Rust + Swift/AppKit · [MIT](LICENSE)

<p align="center"><img src="docs/images/compact.png" width="309" alt="A rabbit and a kitten flank the CPU and memory gauges"></p>

| Main panel | Timer | Calendar |
| --- | --- | --- |
| ![System gauges and audio controls](docs/images/panel.png) | ![One-hour countdown](docs/images/timer.png) | ![Month view](docs/images/calendar.png) |

The app interface is currently in Traditional Chinese. Both guides cover the same features.

## Get started

**Prebuilt app** — [Download the Apple silicon ZIP](https://github.com/luckuck00/Island/releases/download/v1.3.9/Island-1.3.9-AppleSilicon-Test.zip), unzip it, and move `Island.app` to Applications. The app is ad hoc signed and has no Apple notarization. If macOS blocks it, verify the source before following [Apple’s instructions](https://support.apple.com/102445).

**Build from source** — On an Apple silicon Mac, install Xcode and [rustup](https://rustup.rs/). Select Xcode as the active developer directory, then run these commands from the repository root.

```sh
rustup toolchain install stable
bash build.sh
open build/Island.app
```

The first build may download dependencies. The script runs Rust tests, links the Rust library with the Swift interface, then signs and verifies the app.

## Using Island

Click the top center of the screen to open the panel. If you opened it by hovering, click the top strip to keep it open. Press **Esc** to go back or collapse the panel. The gear opens Settings (設定).

- **System monitor** — View 60 recent CPU and memory samples, network activity, disk space, and the top three processes by CPU or resident memory. For individual processes, 100% CPU represents one core.
- **Audio** — Click the output icon on the AirPods row to choose an output. Switch directly to available AirPods with **⌃ ⇧ A**. Battery readings depend on what macOS reports.
- **Music** — Select Apple Music or Spotify for Mac, or use YouTube, YouTube Music, KKBOX or Spotify Web in Chrome or Safari. System playback controls provide a fallback.
- **Clipboard and Calculator** — Recall the last five distinct text entries with **↑**, **↓**, and **Return**, or launch Calculator from the toolbar.
- **Timer** — Customize four presets (1, 5, 10 and 60 minutes by default), or set hours, minutes, and seconds. Sound and pop-up alerts are independent. A timer cannot wake your Mac and ends when Island quits.
- **Calendar** — Browse months without granting access. Select a date to see events. Choose Sunday or Monday as the first day of the week.
- **Desktop pets** — Pick from three built-in characters or import PNG, JPEG, or static WebP files up to 32 MB. Place one pet on each side, hover to wave, and organize favorites in folders. Optional background removal runs on-device on macOS 14 or later.

## Local time and countdown

Open Timer to see your Mac’s local time in the upper right. The 24-hour clock updates every second. The large digits in the center show the countdown.

![Local time with hours, minutes and seconds on the collapsed island](docs/images/local-clock.png)

To keep the clock visible when collapsed, open the gear → **計時器 (Timer) → 收合時顯示本機時間 (Show local time when collapsed)**. This option is off by default. During a countdown, the left button pauses or resumes the timer, the right side shows time remaining, and a thin bar tracks progress. The clock returns when the timer ends or is reset.

## Global shortcuts

| Shortcut | Action |
| --- | --- |
| ⌃ ⇧ Space | Toggle Island |
| ⌃ ⇧ V | Clipboard history |
| ⌃ ⇧ C | Calculator |
| ⌃ ⇧ M | Select music source |
| ⌃ ⇧ A | Switch to AirPods |

Open **設定 → 快捷鍵** (Settings → Shortcuts) to edit all 13 actions. System monitor, timer, calendar, settings, Bluetooth settings, previous track, play/pause, and next track start unassigned. Include Control, Option, or Command in a combination. Shift is optional. Press **Delete** to clear or **Esc** to cancel.

## Permissions and privacy

- Browser playback may require macOS Automation permission and **Allow JavaScript from Apple Events** in the browser’s developer menu. Enable this only for browsers you want Island to control.
- Island reads calendar events without modifying them. On macOS 14 and later, EventKit requires Full Access to read events.
- Clipboard history stays in memory until cleared or the app quits. Images and items marked confidential are skipped. Unmarked passwords can still appear in history.
- Pasting a [Petdex](https://petdex.dev/) pet URL fetches a preview. Imported pets are stored in `~/Library/Application Support/Island/Pets/`. Third-party Petdex artwork is not bundled. Check the creator’s terms before sharing imported assets.

## Development

[src/](src/) contains Rust monitoring, shortcuts, and media logic. [ui/](ui/) contains the AppKit interface and macOS integrations. [ui/bridge.h](ui/bridge.h) declares the C ABI between Swift and Rust. [scripts/player.js](scripts/player.js) controls browser players.

```sh
cargo +stable test --locked
build/Island.app/Contents/MacOS/Island --time-test
build/Island.app/Contents/MacOS/Island --pets-test
```

Build the app before running the last two checks. They write PNG previews to the working directory. Review screenshots for private information before sharing them. When reporting bugs, include the macOS version, Island version, and steps to reproduce.

## License

Island is distributed under the [MIT License](LICENSE). See [third-party notices](THIRD_PARTY_NOTICES.txt) and [Rust standard library licenses](RUST-LIBRARY.html) for dependency terms.
