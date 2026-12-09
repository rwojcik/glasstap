# GlassTap

GlassTap is a user-space touch driver for the **Lenovo ThinkVision M14t Gen 2** on macOS (Apple Silicon).

> **Status: early version.** The driver works with the monitor: the menu bar app turns touch into clicks, drags and scrolling. The core (report decoding, finger tracking, coordinate mapping, calibration, gestures) is covered by tests that replay recordings from the real monitor. The calibration wizard and the full hardware test plan are still to come.

macOS shows a picture on this monitor but ignores touch. The sensor (Wacom, USB `2D1F:53D1`) still sends full multitouch data to the Mac. This driver reads it, maps it onto the M14t's area of the desktop and turns it into clicks, drags and scrolling.

## Why another driver

The existing open-source option, [Touch-Up](https://github.com/shueber/Touch-Up), crashes or misreads this monitor (see its issue #14 and PR #17), and most fixes have stayed unmerged. [docs/05](docs/05-touch-up-analysis.md) lists its bug classes and how this project avoids each one. In short:

- one raw HID input report is one frame, decoded by bit offsets taken from the report descriptor, so fields are never merged or lost;
- the pen collection is kept out of finger decoding;
- the monitor is found by its EDID (vendor `0x30AE`, model `0x63FD`), not by USB port, and the driver pauses when that display is missing;
- mapping uses the display's own geometry, so it is independent of the resolution and of where the M14t sits among your displays (rotation and mirroring are implemented but not yet verified on hardware, see [docs/07](docs/07-test-plan.md));
- unplugging, sleep and reconnecting end the gesture cleanly and release a pressed mouse button (covered by tests that simulate it; the hardware tests are still to come).

## Requirements

- macOS 15 or later, Apple Silicon
- Xcode with Swift 6 (the Command Line Tools are enough for `scripts/build-app.sh`, but `swift test` needs Xcode for the Swift Testing framework)
- a code-signing identity (see [Building](#building))

## Building

```sh
swift test               # core tests, no monitor needed
scripts/build-app.sh     # builds and signs build/GlassTap.app
open -n build/GlassTap.app
```

The app needs two permissions in System Settings → Privacy & Security: **Input Monitoring** and **Accessibility**. Its menu shows which one is missing.

macOS ties these permissions to the code signature. An ad-hoc signature changes on every build, so the permissions would have to be granted again after each one. The build script therefore signs with the `Apple Development` identity, which you can get with a free Apple ID (Xcode → Settings → Accounts → Manage Certificates → “+” → Apple Development). To use a different identity, set `GLASSTAP_SIGN_IDENTITY`. If the certificate shows up as invalid, import Apple's [WWDR G3 intermediate certificate](https://www.apple.com/certificateauthority/AppleWWDRCAG3.cer) into the login keychain.

## Using it

| Gesture | What it does |
|---|---|
| Tap | Left click. Tap again in the same place for a double or triple click. |
| Move one finger | Scrolls, with momentum. Switch it to dragging in the menu: **One-Finger Move**. |
| Hold still for about half a second, then move | Drags: selects text, moves windows, drag and drop. |
| Hold still for about 0.7 s and lift | Right click. |
| Tap with two fingers | Right click. |
| Move two fingers | Scrolls. |

The menu bar icon shows the state: a filled hand when touch is working, an outline when it is idle (turned off, or the monitor is unplugged or asleep), and a warning triangle when something needs your attention. Open the menu to see the details.

If the picture on the M14t is not 16:10 (for example 1920×1080), tell the driver how the monitor shows it: **Non-16:10 Resolutions** › **Black Bars (Letterbox)** or **Stretched to Fill**.

## Project layout

```
Sources/TouchCore/     driver logic with no dependency on IOKit, CoreGraphics or AppKit
Sources/TouchPlatform/ HID, displays, synthetic events, permissions
Sources/GlassTap/      menu bar app
Tests/TouchCoreTests/  tests, including replay of a recording from the monitor
scripts/build-app.sh   builds and signs the app
scripts/make-icon.swift draws Resources/GlassTap.icns: swift scripts/make-icon.swift Resources/GlassTap.icns
docs/                  design documents
fixtures/m14t-gen2/    HID report descriptors, report recordings, display layout (test data)
tools/probe/           measurement tools: TouchProbe (reports), TouchFeatures (feature reports),
                       displays (display geometry), hiddesc.py (descriptor dump)
```

## Documentation

1. [Hardware](docs/01-hardware.md): what the M14t Gen 2 exposes over USB and DisplayPort, the `0x0C` report format, permissions, behaviour during sleep.
2. [Architecture](docs/02-architecture.md): data pipeline, modules, threads, device lifecycle (unplugging, sleep, reconnecting).
3. [Mapping and calibration](docs/03-mapping-and-calibration.md): independence from resolution, display arrangement, rotation and mirroring; the calibration wizard.
4. [Gestures](docs/04-gestures.md): gesture specification and thresholds.
5. [Touch-Up analysis](docs/05-touch-up-analysis.md): bugs in the existing driver and how this project avoids them.
6. [Language choice (ADR-001)](docs/06-language-choice.md)
7. [Test plan](docs/07-test-plan.md)

## Measurement tools

```sh
tools/probe/build.sh                    # builds tools/probe/build/TouchProbe.app and displays
open -n --stdout /tmp/touch.log tools/probe/build/TouchProbe.app --args 60   # record for 60 s while touching the screen
tools/probe/build/displays              # display layout and M14t modes
python3 -I tools/probe/hiddesc.py fixtures/m14t-gen2/interface0-report-descriptor.hex
```

`TouchProbe.app` needs Input Monitoring. Recordings from other touch monitors are welcome: they make it possible to support more hardware.

## Help wanted

If you own an M14t Gen 2, these measurements would help. Please share the results in an issue.

- Feature reports `0x0C` (maximum number of fingers) and `0x0E` (Input Mode): run `tools/probe/build/TouchProbe.app/Contents/MacOS/TouchFeatures` from an app that has Input Monitoring.
- How long the sensor takes to come back after the displays wake.
- Whether the monitor letterboxes or stretches 16:9 and 4:3 modes.
- Which way the touch is rotated when the display is set to 90° in System Settings.

Owners of the first-generation M14t (USB `2D1F:524C`) can help too: a recording made with `TouchProbe.app` would make it possible to support it.

## Roadmap

- [x] Hardware analysis and report format
- [x] `TouchCore` with tests
- [x] Menu bar app working with the monitor
- [ ] Calibration wizard and verification overlay
- [ ] Full hardware test plan ([docs/07](docs/07-test-plan.md))
- [ ] Pen support (report `0x14` is documented but not used yet)

## Disclaimer

This is an independent project. It is not affiliated with, endorsed by or supported by Lenovo or Wacom. ThinkVision is a trademark of Lenovo.

## License

[MIT](LICENSE)
