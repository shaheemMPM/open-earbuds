<p align="center">
  <img src="docs/icon.png" width="128" alt="Realme Buds icon">
</p>

<h1 align="center">Realme Buds</h1>

<p align="center">
  A small macOS menubar app that shows the battery of your realme earbuds.<br>
  Left bud, right bud and the case, the same numbers your phone shows.
</p>

<p align="center">
  <img src="docs/menu.png" width="332" alt="The menu with both buds connected">
  <img src="docs/menu-one-bud.png" width="332" alt="The menu with one bud in the case">
</p>

macOS only shows one battery number for realme earbuds, and only in a few places. This app reads the separate left, right and case levels and keeps the lowest bud in the menubar.

## What it shows

- The menubar has an earbuds icon and one percentage. That is the lower of the two buds, since that is the one that runs out first.
- Clicking it opens a breakdown of left, right and case, each with a level bar.
- A bud that is shut in the case stops reporting. It stays in the menu greyed out, with its last known level and how old that is. The same bud is faded in the menubar icon.
- When the earbuds are not connected the icon dims and the percentage goes away. The menu still shows the last known levels.

## Install

You need a Mac on macOS 13 or later and the Xcode command line tools (`xcode-select --install`). There is no prebuilt download yet, so you build it yourself.

```bash
git clone https://github.com/shaheemMPM/realme-buds.git
cd realme-buds
./build.sh --install
```

That builds the app, copies it to `/Applications` and launches it. macOS asks for Bluetooth access the first time. Allow it, otherwise the app has nothing to read.

Pair and connect the earbuds to the Mac from System Settings as usual. The app picks them up by itself.

To start it with the Mac, open the menu and tick Launch at Login.

## How it works

realme earbuds support Google Fast Pair. As part of that they broadcast a small Bluetooth LE advert a few times a second, and the last three bytes of it are the left, right and case battery. Android phones read the same advert for their Bluetooth details page.

The app listens for that advert and decodes it. It does not open a connection to the earbuds and does not need the realme Link app.

Each byte holds the percentage in its low 7 bits. The top bit means charging, and `0x7F` means that slot has nothing to report.

## How often it checks

It is built to stay out of the way.

- It only scans while the earbuds are connected to this Mac.
- In the background it reads once every 5 minutes. Each read is a short scan that stops about a second after the first advert, or after 8 seconds if nothing shows up.
- It also reads when the earbuds connect and when the Mac wakes.
- While the menu is open it keeps reading, so docking a bud or opening the case shows up within a few seconds.

## Things to know

- The case only reports its level while the lid is open with at least one bud inside. The realme Link app has the same limit. Until then the menu shows the last known value.
- Levels come in coarse steps, so do not expect them to move 1% at a time.
- The app looks for a connected Bluetooth device with "realme" in its name. If your earbuds are named something else, change `nameMatch` in `Sources/BudsMonitor.swift`.
- If another pair of realme earbuds is broadcasting nearby, the app can pick up their advert instead of yours.
- Tested with the realme Buds Air8 on an Apple silicon Mac. Other realme models that support Fast Pair should work but have not been tried. If you try one, open an issue and say how it went.
- The app is signed locally when you build it, not notarized.

## Development

Everything is plain Swift with no dependencies.

| Path | What it is |
|---|---|
| `Sources/BudsMonitor.swift` | Connection tracking, scanning and decoding the advert |
| `Sources/StatusController.swift` | The menubar item and its menu |
| `Sources/MenuView.swift` | The SwiftUI breakdown inside the menu |
| `Sources/Glyphs.swift` | The earbud and case shapes |
| `Tools/icon/main.swift` | Draws the app icon |
| `build.sh` | Builds the app bundle, pass `--install` to install and launch it |

The app logs each reading to the system log. To watch it:

```bash
/usr/bin/log stream --predicate 'subsystem == "com.shaheemmpm.RealmeBuds"'
```

To render the menu as an image without running the app, which is how the images above were made:

```bash
"build/Realme Buds.app/Contents/MacOS/RealmeBuds" --snapshot menu.png case-stale --dark
```

## Not affiliated

This is a personal project. It is not made by or connected to realme.

## License

MIT. See [LICENSE](LICENSE).
