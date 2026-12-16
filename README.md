<p align="center">
  <img src="docs/icon.png" width="128" alt="Open Earbuds icon">
</p>

<h1 align="center">Open Earbuds</h1>

<p align="center">
  A small macOS menubar app that shows the battery of your wireless earbuds.<br>
  Left bud, right bud and the case, the same numbers an Android phone shows.
</p>

<p align="center">
  <img src="docs/menu.png" width="332" alt="The menu with both buds connected">
  <img src="docs/menu-one-bud.png" width="332" alt="The menu with one bud in the case">
</p>

macOS shows separate left, right and case levels for AirPods and Beats only. For other earbuds you get one number at best. This app reads the separate levels from earbuds that support Google Fast Pair and keeps the lowest bud in the menubar.

## What it shows

- The menubar has an earbuds icon and one percentage. That is the lower of the two buds, since that is the one that runs out first.
- Clicking it opens a breakdown of left, right and case, each with a level bar.
- A bud that is shut in the case stops reporting. It stays in the menu greyed out, with its last known level and how old that is. The same bud is faded in the menubar icon.
- When the earbuds disconnect, the item leaves the menubar a few seconds later and comes back when they reconnect. You can keep it there all the time from the settings.
- When the earbuds connect, a small card drops from the menubar item with the levels just read.
- It can send a notification when a bud or the case gets low.
- For some earbuds there is also a noise control switch, a sound preset picker and a keyboard shortcut. See below.

## The settings window

<p align="center">
  <img src="docs/settings.png" width="460" alt="The settings window">
</p>

Open it from Settings in the menu, or by opening the app again from Spotlight or Launchpad. The second way is the one to remember, because it also works while the menubar item is hidden.

The top of the window is the same breakdown as the menu. When the earbuds are not connected it has a Connect button for the pair that was shown last.

| Setting | What it does |
|---|---|
| Show in the menu bar | While earbuds are connected, or always |
| Open at login | Starts the app with the Mac. It starts quietly, with no window |
| Notify when a battery is low | One notification each time a bud or the case drops to the low level. It is off until you turn it on, and macOS asks for permission then |
| Low level | 10%, 20% or 30% |
| Show a card when earbuds connect | The card described above |
| Sound | The sound preset, on earbuds that have noise control support |
| Shortcut to switch noise mode | A global shortcut, see Noise control |

The menu also has Disconnect, and a "Show Levels For" list when more than one Bluetooth audio device is connected.

## Which earbuds work

Earbuds that support Google Fast Pair and broadcast their battery through it. Many Android-oriented earbuds do, but the battery part of Fast Pair is optional, so the only way to know is to try.

| Earbuds | Status |
|---|---|
| realme Buds Air8 | Works |
| Other Fast Pair earbuds | Should work, not tried yet |
| AirPods and Beats | Not needed, macOS already shows these |
| Earbuds with their own protocol and no Fast Pair | Will not work |

If you try a pair, open an issue and say how it went, working or not. That is how this table grows. [CONTRIBUTING.md](CONTRIBUTING.md) says what to include.

## Noise control

For earbuds the app knows how to talk to, the menu gets a switch for noise cancellation, transparency and off. It follows the earbuds, so changing the mode with a long press on a bud moves the switch too.

This is not part of Fast Pair. Every maker has its own way of doing it, so it only works for the models below, which use the control protocol shared by realme, OPPO and OnePlus earbuds.

| Earbuds | Status |
|---|---|
| realme Buds Air8 | Works |
| realme Buds Air 7, Air 7 Pro, Wireless 3, Wireless 5 ANC | Should work, not tried yet |
| OnePlus Buds 4 | Should work, not tried yet |
| OPPO Enco Air3 Pro | Should work, not tried yet |

Other earbuds just don't get the switch. Battery works the same as before.

Noise cancellation is switched on at its automatic strength. Picking a fixed strength is not there yet.

### Shortcut

You can record a keyboard shortcut in the settings window. It works from any app. Each press moves to the next mode and shows a small card with the new one. Nothing is set by default, so it can't clash with a shortcut you already use.

### Sound presets

On the realme models and the OnePlus Buds 4 the settings window also has a Sound picker with the presets built into the earbuds, such as Original and Deep Bass. If the earbuds are on a preset the app has no name for, for example one made in the phone app, it shows as "Other preset" and stays in the list so you can go back to it.

Only the realme Buds Air8 has been tried. A full equalizer with sliders is not there.

The protocol details and the per-model values come from the [BudsLink](https://github.com/maniacx/BudsLink) project, which did the work of figuring them out. The code here is written separately in Swift.

## Install

You need a Mac on macOS 13 or later.

### Download

The [Releases](https://github.com/shaheemMPM/open-earbuds/releases) page has a zip for each tagged version. Unzip it and move Open Earbuds to Applications.

The app is not notarized, so macOS blocks it the first time. Try to open it once, then go to System Settings › Privacy & Security and click Open Anyway.

### Build it yourself

This needs the Xcode command line tools (`xcode-select --install`).

```bash
git clone https://github.com/shaheemMPM/open-earbuds.git
cd open-earbuds
./build.sh --install
```

That builds the app, copies it to `/Applications` and launches it. macOS asks for Bluetooth access the first time. Allow it, otherwise the app has nothing to read.

Pair and connect the earbuds to the Mac from System Settings as usual. The app picks them up by itself.

To start it with the Mac, turn on Open at login in the settings window.

## How it works

Fast Pair earbuds broadcast a small Bluetooth LE advert a few times a second, and it can carry the left, right and case battery. Android phones read the same advert for their Bluetooth details page.

The app listens for that advert and decodes it. For battery it does not open a connection to the earbuds, and it does not need the maker's phone app.

Each battery byte holds the percentage in its low 7 bits. The top bit means charging, and `0x7F` means that slot has nothing to report.

### Finding your earbuds among others

The advert comes from a random address, so it can't be tied to a paired device directly. The app does this instead:

1. It only scans while a Bluetooth audio device is connected to the Mac.
2. If the advert carries a name, it must match the name of a connected device. Adverts often carry a short form such as the brand alone, so "realme" matches "realme Buds Air8".
3. If the advert has no name, the app takes the strongest one nearby.

Step 3 is a guess. If your earbuds send nameless adverts and someone next to you has Fast Pair earbuds too, the app can show their levels for a while.

Noise control and sound presets are the one thing that does open a connection. While the menu or the settings window is open, the app opens the earbuds' own control channel over Bluetooth classic, asks for the model and the current settings, and sends a change when you pick one. It closes the channel a couple of seconds after you close the menu or leave the window. The shortcut opens the channel just long enough to switch the mode.

## How often it checks

It is built to stay out of the way.

- It only scans while earbuds are connected to this Mac.
- In the background it reads once every 5 minutes. Each read is a short scan that stops about a second after the first advert, or after 8 seconds if nothing shows up.
- It also reads when earbuds connect and when the Mac wakes.
- While the menu is open, or the settings window is in front, it keeps reading, so docking a bud or opening the case shows up within a few seconds.

## Things to know

- On the earbuds tested so far, the case only reports its level while the lid is open with at least one bud inside. Until then the menu shows the last known value.
- Levels can come in coarse steps, so do not expect them to move 1% at a time.
- With more than one Bluetooth audio device connected, the app shows the one that last gave a reading. Pick another from "Show Levels For" in the menu.
- The low battery notification for the case can only fire while the case is reporting, which on the earbuds tested means lid open with a bud inside.
- Headphones and speakers that report a single battery value are not handled yet.
- Only tested on an Apple silicon Mac.
- The app is signed locally when it is built, not notarized.

## Development

Everything is plain Swift with no dependencies.

| Path | What it is |
|---|---|
| `Sources/BudsMonitor.swift` | Connection tracking, scanning, matching and decoding the advert |
| `Sources/NoiseControl.swift` | The control channel for noise modes and sound presets, and the list of supported models |
| `Sources/StatusController.swift` | The menubar item and its menu |
| `Sources/MenuView.swift` | The SwiftUI breakdown inside the menu and the settings window |
| `Sources/SettingsWindow.swift` | The settings window |
| `Sources/Settings.swift` | The saved settings |
| `Sources/BatteryAlerts.swift` | Low battery notifications |
| `Sources/Hotkey.swift` | The global shortcut and the control that records it |
| `Sources/Toast.swift` | The card that drops from the menubar item |
| `Sources/Glyphs.swift` | The earbud and case shapes |
| `Tools/icon/main.swift` | Draws the app icon |
| `build.sh` | Builds the app bundle, pass `--install` to install and launch it |
| `.github/workflows/release.yml` | Builds a universal app and attaches it to a release when a `v*` tag is pushed |

The app logs each reading to the system log. To watch it:

```bash
/usr/bin/log stream --predicate 'subsystem == "com.shaheemmpm.OpenEarbuds"'
```

To render the menu as an image without running the app, which is how the images above were made:

```bash
"build/Open Earbuds.app/Contents/MacOS/OpenEarbuds" --snapshot menu.png case-stale --dark
```

The settings window has the same thing:

```bash
"build/Open Earbuds.app/Contents/MacOS/OpenEarbuds" --snapshot-settings settings.png all
```

## Contributing

I only have one pair of earbuds to test with, so reports from other models help a lot. [CONTRIBUTING.md](CONTRIBUTING.md) lists what needs testing and how to send what you find.

## Not affiliated

This is a personal project. It is not made by or connected to Google or any earbuds maker.

## License

MIT. See [LICENSE](LICENSE).
