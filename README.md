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
- When no earbuds are connected the icon dims and the percentage goes away. The menu still shows the last known levels.
- For some earbuds there is also a noise control switch. See below.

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

The protocol details and the per-model values come from the [BudsLink](https://github.com/maniacx/BudsLink) project, which did the work of figuring them out. The code here is written separately in Swift.

## Install

You need a Mac on macOS 13 or later and the Xcode command line tools (`xcode-select --install`). There is no prebuilt download yet, so you build it yourself.

```bash
git clone https://github.com/shaheemMPM/open-earbuds.git
cd open-earbuds
./build.sh --install
```

That builds the app, copies it to `/Applications` and launches it. macOS asks for Bluetooth access the first time. Allow it, otherwise the app has nothing to read.

Pair and connect the earbuds to the Mac from System Settings as usual. The app picks them up by itself.

To start it with the Mac, open the menu and tick Launch at Login.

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

Noise control is the one thing that does open a connection. While the menu is open, the app opens the earbuds' own control channel over Bluetooth classic, asks for the model and the current mode, and sends a change when you pick one. It closes the channel a couple of seconds after the menu closes.

## How often it checks

It is built to stay out of the way.

- It only scans while earbuds are connected to this Mac.
- In the background it reads once every 5 minutes. Each read is a short scan that stops about a second after the first advert, or after 8 seconds if nothing shows up.
- It also reads when earbuds connect and when the Mac wakes.
- While the menu is open it keeps reading, so docking a bud or opening the case shows up within a few seconds.

## Things to know

- On the earbuds tested so far, the case only reports its level while the lid is open with at least one bud inside. Until then the menu shows the last known value.
- Levels can come in coarse steps, so do not expect them to move 1% at a time.
- With more than one Bluetooth audio device connected, the app shows the one that last gave a reading.
- Headphones and speakers that report a single battery value are not handled yet.
- Only tested on an Apple silicon Mac.
- The app is signed locally when you build it, not notarized.

## Development

Everything is plain Swift with no dependencies.

| Path | What it is |
|---|---|
| `Sources/BudsMonitor.swift` | Connection tracking, scanning, matching and decoding the advert |
| `Sources/NoiseControl.swift` | The noise control channel and the list of supported models |
| `Sources/StatusController.swift` | The menubar item and its menu |
| `Sources/MenuView.swift` | The SwiftUI breakdown inside the menu |
| `Sources/Glyphs.swift` | The earbud and case shapes |
| `Tools/icon/main.swift` | Draws the app icon |
| `build.sh` | Builds the app bundle, pass `--install` to install and launch it |

The app logs each reading to the system log. To watch it:

```bash
/usr/bin/log stream --predicate 'subsystem == "com.shaheemmpm.OpenEarbuds"'
```

To render the menu as an image without running the app, which is how the images above were made:

```bash
"build/Open Earbuds.app/Contents/MacOS/OpenEarbuds" --snapshot menu.png case-stale --dark
```

## Contributing

I only have one pair of earbuds to test with, so reports from other models help a lot. [CONTRIBUTING.md](CONTRIBUTING.md) lists what needs testing and how to send what you find.

## Not affiliated

This is a personal project. It is not made by or connected to Google or any earbuds maker.

## License

MIT. See [LICENSE](LICENSE).
