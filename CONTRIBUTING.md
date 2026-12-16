# Contributing

Thanks for looking at this. The most useful thing you can do right now is test the app with your own earbuds and tell me what happened.

I only own one pair, the realme Buds Air8. Everything else in the README that says "should work" is unconfirmed until someone tries it.

## What needs testing

### Battery on other earbuds

Any earbuds that support Google Fast Pair might work. Pixel Buds, Sony, JBL, OnePlus, OPPO, Nothing, Soundcore and other realme models are all worth trying.

Things I would like to know:

- Do the left, right and case levels show up at all?
- Do they match what your phone or the maker's app shows?
- Are left and right the right way round? Put one bud in the closed case and check which tile goes grey.
- When does the case level appear? On the Buds Air8 it needs the lid open with a bud inside.
- Does the charging bolt ever show? I have never seen it on mine.

### Noise control

These models are in the app but nobody has tried them:

- realme Buds Air 7
- realme Buds Air 7 Pro
- realme Buds Wireless 3
- realme Buds Wireless 5 ANC
- OnePlus Buds 4
- OPPO Enco Air3 Pro

For each one: does the switch appear, does each option actually change the mode, and does the switch move when you change the mode on the earbuds themselves?

If you have a realme, OPPO or OnePlus model that is not on the list, the switch will not appear, but the app still logs the product ID and shows it in the settings window. Send me that and it can probably be added.

### Sound presets

The Sound picker in the settings window has only run on the realme Buds Air8. For the other models on the list:

- Does the picker appear, and does each preset change the sound?
- Do the names match what the phone app calls them?
- If the picker shows "Other preset", what is that preset called in the phone app? The log has its number in a `preset` line.

### The shortcut and the cards

- Does the noise control shortcut switch the mode on your model with the menu closed?
- Does the card show up under the menubar item when the earbuds connect, with levels that look right?

### Other setups

- Earbuds whose advert carries no name. The app then picks the strongest advert nearby, and that path has never run on real hardware.
- Two Bluetooth audio devices connected at once. The menu should get a "Show Levels For" list, and picking from it should stick. I have never had two connected.
- Low battery notifications. I have not had a bud run low enough since adding them.
- Open at login. The settings window should not open by itself when the app starts at login with no earbuds connected.
- The Connect button, on earbuds that are paired but connected to a phone at that moment.
- The downloaded zip on an Intel Mac.
- Intel Macs. I have only built and run it on Apple silicon.
- Older macOS versions. The app says it supports macOS 13 and later, but it has only run on the current release.
- Headphones or speakers that report one battery value. These are not handled yet, so the log from one would help.

## How to test and report

1. Build and install the app as the README describes.
2. Connect your earbuds to the Mac.
3. Start the log in a terminal:

   ```bash
   /usr/bin/log stream --predicate 'subsystem == "com.shaheemmpm.OpenEarbuds"'
   ```

4. Open the menu and leave it open for 10 seconds or so. Try the noise control switch if it is there.
5. Open an issue with:
   - the earbuds brand and exact model
   - your macOS version and whether the Mac is Apple silicon or Intel
   - what worked and what did not
   - the log lines from step 3

A report that says "works fine" is as useful as a bug report. It lets me move the model to "Works" in the README.

### Reading the log

| Line | Meaning |
|---|---|
| `reading 64 64 ff` | A battery advert was accepted. The bytes are left, right and case in hex. `ff` means nothing to report |
| `scan start` with no `reading` after it | No matching battery advert was found |
| `product 066812 known true` | The earbuds answered on the control channel with this product ID, and the app has a model for it |
| `product ... known false` | The earbuds speak the protocol but the model is not in the app yet |
| `mode 20` | The noise control mode the earbuds reported, in hex |
| `preset 1` | The sound preset the earbuds reported |

If there are no `noise` lines at all, your earbuds do not have the control channel this app knows about.

The log has no personal data in it. It does not include the Bluetooth address.

## Adding a model

Models that use the realme, OPPO and OnePlus protocol live in the `known` list in `Sources/NoiseControl.swift`. A new one needs:

- the product ID from the log
- the bytes that select each mode
- the bytes the earbuds report back for each mode
- the sound presets it has, as a name and a number each, if you want the Sound picker for it

The realme models so far all share the same values, so a new realme model is often a one-line addition. The [BudsLink](https://github.com/maniacx/BudsLink) project has values for more models and is the best place to look first.

Please only mark a model as "Works" in the README if you have tried it on the real earbuds.

## Other brands

Noise control for Sony, JBL, Nothing, Samsung and others needs a separate protocol for each. If you want to add one, open an issue first so we can agree on how it fits in. A link to an existing open implementation or a write-up of the protocol makes this much easier.

## Code changes

- Plain Swift, no dependencies. Please keep it that way unless there is a strong reason.
- Run `./build.sh` and make sure it builds without errors.
- If you change the menu or the settings window, render it and check both appearances:

  ```bash
  "build/Open Earbuds.app/Contents/MacOS/OpenEarbuds" --snapshot menu.png case-stale --dark
  "build/Open Earbuds.app/Contents/MacOS/OpenEarbuds" --snapshot-settings settings.png all --dark
  ```

- Keep the app quiet. It should not scan or hold a connection open in the background more than it does now.
- One change per pull request, with a short description of what it does and how you tested it. Say which earbuds you tested with.

## Reporting a bug

Open an issue with what you did, what you expected and what happened. Add the log lines if the problem is about battery or noise control.
