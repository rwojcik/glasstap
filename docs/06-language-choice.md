# 06. Choice of language and technology (ADR-001)

**Status:** accepted on 2026-11-30.
**Decision:** Swift 6 + Swift Package Manager, a user-space app. The logic core (`TouchCore`) has no dependency on Apple frameworks.

## What the driver needs

| Need | macOS API | API kind |
|---|---|---|
| Reading HID reports, hot-plug | IOKit `IOHIDManager`, `IOHIDDevice` | C |
| Display geometry, configuration changes | CoreGraphics `CGDisplay*`, `CGDisplayRegisterReconfigurationCallback` | C |
| Posting clicks and scrolling | CoreGraphics `CGEvent` | C |
| Permissions | `IOHIDCheckAccess`, `AXIsProcessTrusted` | C |
| Menu bar, calibration wizard, overlays on a specific display | AppKit / SwiftUI | Objective-C / Swift |
| Launch at login | `SMAppService` | Objective-C / Swift |
| Logging | `os.Logger` | Swift |

Everything except the UI is a C API that any language with an FFI can call. The choice comes down to the UI, ergonomics, testability and whether it can be built on this Mac.

## Comparison

| Criterion | **Swift** | Rust | C / Objective-C | C++ DriverKit (dext) |
|---|---|---|---|---|
| Access to IOKit / CG | direct | through `io-kit-sys`, `core-graphics`, `objc2-*` (more glue code) | direct | a different model (IOUserHIDEventService), only a subset of the API |
| UI (menu, wizard, overlays) | native SwiftUI/AppKit | `objc2-app-kit`: works, but verbose | AppKit, by hand | none, a separate app is needed anyway |
| Memory safety | yes (except `Unsafe*` around report bytes) | yes | no (Touch-Up: manual `CFRelease`, static state arrays) | no |
| Concurrency | Swift 6 strict concurrency catches data races at compile time | `Send`/`Sync` | by hand | by hand |
| Tests | Swift Testing (verified: ships with Xcode; the Command Line Tools alone need manual `-F` flags) | `cargo test` | XCTest / by hand | hard |
| Building here | `swift build` / `swift test` (Swift 6.4.2, **verified**) | requires installing the Rust toolchain | clang from the CLT | Xcode + **entitlements from Apple** |
| Signing and distribution | `codesign`, `.app` assembled by a script | `cargo-bundle` + `codesign` | as for Swift | paid account, Apple's approval for DriverKit entitlements, System Extension installation |
| Project risk | low | medium (more FFI) | medium (memory bugs) | high |

### Why not DriverKit, and when it would make sense

A DriverKit driver could expose a **virtual HID device** (for example an absolute mouse) that the system treats as real. That would work on the login screen and without the Accessibility permission. The costs:
- a paid Apple Developer account and entitlements granted manually by Apple (`com.apple.developer.driverkit.*`, `hid.virtual.device`);
- installation as a System Extension, harder debugging and updates;
- macOS still has no touch interface, so our code would still have to translate gestures. The only gain is a different channel for posting events.

Possibly as **phase 2**, if `CGEvent` turns out to be insufficient (login screen, fields with Secure Input). A pattern to look at: Karabiner-DriverKit-VirtualHIDDevice. The project can be structured so that the swap stays local: `EventSink` is a protocol.

### Why not Rust

Rust is a good language for a core like this, but it wins nothing here: Swift is memory-safe too, and Rust adds an FFI layer to every AppKit and IOKit call. Rust would make sense if the core had to run on other systems as well. It does not, because Windows, Linux, ChromeOS and Android support this display natively.

### Why not C / Objective-C

That is what Touch-Up is written in, and the costs show: manual `CFRelease` management, global state in static arrays (`gDevices[4]`), frame heuristics on a value queue. It offers no advantage over Swift, because Swift calls the same C APIs directly.

### Others (Python, Go, Node/Electron)

Ruled out: TCC permissions are granted to the interpreter (for example to the whole `python3`), GC pauses and packaging are troublesome, and the UI feels foreign to the system.

## Detailed decisions

- **Minimum macOS:** 15 (tested on 27.2). All the needed APIs are available on 15+.
- **Building:** SwiftPM (`swift build`, `swift test`) + a script that assembles the `.app` (as in `tools/probe/build.sh`). An Xcode project is not needed, but the Xcode toolchain is: the Command Line Tools alone do not see the Swift Testing framework without manual `-F` flags.
- **Signing:** TCC permissions (Input Monitoring, Accessibility) are tied to the signing identity. An ad-hoc signature changes with every build, so **the permissions would have to be granted again after every build**. Decision: an **“Apple Development” certificate from a free Apple ID** (Personal Team in Xcode). With it, the permissions survive rebuilds. Setup: `sudo xcodebuild -license accept` in Terminal → Xcode → Settings → Accounts → add an Apple ID → Manage Certificates → “+” → Apple Development. The build script signs with the `Apple Development` identity from the keychain (the `GLASSTAP_SIGN_IDENTITY` variable lets you choose another one).
- **Pitfall from 2026-12-01:** a fresh certificate was “invalid” (`0 valid identities found`), because the keychain contained only the expired Apple WWDR G1 intermediate certificate, while the certificate had been issued by **G3**. Fix: import `https://www.apple.com/certificateauthority/AppleWWDRCAG3.cer` into the `login` keychain.
- **Tests:** Swift Testing. `TouchCore` is tested against the recordings in `fixtures/`.
- **Style:** no comments in the code (the repository owner's convention). Documentation lives in `docs/`.
