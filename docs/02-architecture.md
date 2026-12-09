# 02. Architecture

The driver runs **in user space**: a menu bar app, with no kernel extension and no DriverKit. The reasoning is in [06-language-choice.md](06-language-choice.md).

## Data flow

```
 USB HID (Wacom 2D1F:53D1, interface 0, report 0x0C, ~125 Hz)
   │  IOHIDDeviceRegisterInputReportWithTimeStampCallback   ← raw reports, 1 report = 1 frame
   ▼
 ReportDecoder          descriptor → field layout; bytes → [Contact(id, tip, confidence, X, Y)]
   ▼
 FrameAssembler         hybrid mode (>5 fingers across several reports), scan time, complete frame
   ▼
 ContactTracker         finger state: began / moved / ended / cancelled, rejects Confidence = 0,
                        synthetic “ended” when frames stop arriving (timeout)
   ▼
 CoordinateMapper       HID → glass → calibration → rotation/F → desktop (03-mapping-and-calibration.md)
   ▼
 GestureEngine          pure state machine: touches → actions (click, drag, scroll, …)
   ▼
 EventSink              actions → CGEvent (kCGHIDEventTap), assertion “the point lies on the M14t”
```

Key decision: we read **whole reports** (the `InputReport` callback), not individual element values through `IOHIDQueue`. Touch-Up uses the value queue and assumes a report has ended when the queue is empty. Under load, values from two reports can then merge into one frame, or one frame can split into two. Here the frame boundary is the report boundary, which is deterministic and easy to test with recordings.

## Modules (SwiftPM)

| Target | Contents | Dependencies | Tests |
|---|---|---|---|
| `TouchCore` | `HIDDescriptor`, `TouchReportLayout`, `ReportDecoder`, `FrameAssembler`, `ContactTracker`, `Calibration` (affine fit), `CoordinateMapper`, `GestureEngine`, `TouchPipeline` | Foundation only; **no** IOKit, CoreGraphics, AppKit | unit tests + replay of recordings from `fixtures/` |
| `TouchPlatform` | `TouchDriver` (IOKit, the actor that owns the device), `DisplayLocator` (CoreGraphics), `EventSink` (CGEvent), `Permissions` (TCC); planned: `Recorder` | `TouchCore` | manual, on hardware |
| `GlassTap` (app) | menu bar, settings, permission onboarding, launch at login (`SMAppService`); planned: calibration wizard, verification overlay | both of the above | manual, per [07-test-plan.md](07-test-plan.md) |
| `tools/probe` | measurement tools (already exist) | — | — |

`TouchCore` knows nothing about macOS. It takes numbers and returns numbers, so all of the logic (mapping, calibration, gestures) can be tested without the monitor.

## Threads

- **HID queue**: `TouchDriver` is an actor whose executor is a serial `userInteractive` queue. `IOHIDManager` delivers reports on the same queue (`IOHIDManagerSetDispatchQueue`), so the pipeline and event posting run without locks, and the compiler rules out data races. The main (UI) thread cannot delay touch.
- **Display geometry**: an immutable `DisplayGeometry` snapshot built in the reconfiguration callback and swapped atomically. The HID queue only reads it.
- **UI**: the main thread; overlays receive copies of the state through the queue.

## Device lifecycle

A requirement learned in practice: when the displays sleep, the monitor cuts power to its USB hub and the sensor disappears from the system (see [01-hardware.md](01-hardware.md#behaviour-when-displays-sleep-confirmed)). Disconnecting and reconnecting is therefore an **ordinary, frequent event**.

```
            ┌────────────── permission missing ─────────────┐
            ▼                                                │
  [NeedsPermission] ──permissions OK──▶ [WaitingForDevice] ◀─┼── device removed
                                          │   ▲              │   (session cleanup)
                              HID match   │   │ open failed  │
                                          ▼   │ (retry with backoff)
                                      [Opening]
                                          │ descriptor matches
                                          ▼
                      ┌─────────────── [Active] ──────────────┐
                      │ no M14t display    ▲  display is back  │
                      ▼                    │                   │
                  [Paused] ────────────────┘                   │
                  (reports are read, no events are posted)     │
```

Rules:

1. **Hot-plug through `IOHIDManager`.** The manager stays open for the whole lifetime of the app, matching `VendorID 0x2D1F + ProductID 0x53D1`. The match and removal callbacks handle every appearance and disappearance, including after display sleep, a re-plugged cable or a port change. Nothing is tied to `LocationID`, because it changes with the port.
2. **Choosing the interface.** We take the interface whose descriptor has a Touch Screen collection with the most Finger collections (here interface 0, with 5). Interface 1 is ignored. The order in which interfaces are matched is not deterministic, so the decision is made after looking at both, not “first one wins”.
3. **Cleanup when the device disappears** (removal, read error, system sleep):
   - if a button is held (dragging), post `mouseUp` at the last valid point;
   - end any scroll or gesture in progress (phase `ended`/`cancelled`), so apps are not left “mid-scroll”;
   - clear `ContactTracker` and `FrameAssembler`;
   - release the `IOHIDDevice` (unregister callbacks, `IOHIDDeviceClose`) and the buffers.
4. **Reopening.** A new `IOHIDDevice` means a full initialisation from scratch: the descriptor is parsed again and compared with the expected layout. On a mismatch (for example different firmware) the menu reports the problem (“The touch sensor uses an unknown data format”). A compatibility mode is planned, see [05](05-touch-up-analysis.md#things-that-work-differently-on-the-m14t-gen2-than-on-other-panels). A failing `IOHIDDeviceOpen` is retried with a growing delay (0.5 s → 1 → 2 → 5 s).
5. **Contact timeout.** If a finger is “on the screen” and no frame arrives for 150 ms (normally one every 8 ms), the contact is **cancelled** (button released, no click). This protects against a lost lift-off frame, for example when the cable is pulled during a drag.
6. **Sleep and wake.** We observe `NSWorkspace.screensDidSleep/screensDidWake` and `willSleep/didWake`. On sleep we clean up as in point 3, without waiting for the device to be removed. On wake we force nothing: the device comes back through the match callback. In addition, after 3 s we check `IOHIDManagerCopyDevices` in case a callback was lost.
7. **Picture and touch are independent.** A sensor without the display means the Paused state. A display without the sensor means waiting for the device. Neither state is an error and neither requires restarting the app.
8. **Permissions.** At launch, every 2 s until both are granted, and every time the menu opens, we check `IOHIDCheckAccess(kIOHIDRequestTypeListenEvent)` (Input Monitoring) and `AXIsProcessTrusted()` (Accessibility, needed to post events). If either is missing, the menu shows a specific message and a button that opens the right Settings pane. Failing silently is not allowed: that is what Touch-Up issue #27 with the M14t looks like.

## Posting events

- `CGEvent` on `kCGHIDEventTap` with our own `CGEventSource`. Every event carries a marker in `eventSourceUserData`, so diagnostics can tell our events apart from a real mouse.
- `mouseDown`/`mouseUp`/`dragged` with a correct `clickState` (single, double, triple click according to `NSEvent.doubleClickInterval` and a threshold in mm).
- Scrolling: `CGEvent(scrollWheelEvent2Source:units: .pixel …)` **with phases** (`scrollPhase` began/changed/ended) and optional momentum (`momentumPhase`). Without phases, apps treat scrolling like a mouse wheel: in steps and without rubber-banding.
- Pinch to zoom: Touch-Up uses undocumented `CGEvent` fields (type 29, fields 113–132). This is fragile across macOS versions (compare issue #43 on macOS 27.2). Here it is an experimental feature behind a switch, with ⌘ + scroll as the alternative.

## Implementation status

| Item | Status |
|---|---|
| `TouchCore`, `TouchDriver`, `DisplayLocator`, `EventSink`, `Permissions`, menu | written |
| HID path through the queue (open, reports, close, reopen) | verified with the M14t |
| Posting clicks and scrolling | verified with the M14t |
| `CGDisplayRotation = 90` interpreted as content rotated **counter-clockwise** | assumption (same as Touch-Up), to be checked by test T-ROT |
| Calibration wizard, verification overlay, recorder, UPDD detection | not there yet; calibration is the identity for now |
| Pinch to zoom | recognised in `TouchCore`, disabled; `EventSink` posts nothing |

Two bugs found on the first launch (2026-12-03):
- `terminateLater` + a task on the main actor deadlocks when `terminate` was called from the main queue. Shutdown is now synchronous (`stopAndWait`), and a new copy of the app ends the previous one **before** starting the driver, because two copies would click twice.
- `IOHIDManager` reports already connected devices **synchronously** while opening. The “waiting” state has to be set before opening.

The assertion “the point lies on the M14t” does not apply to `buttonUp`. The button release must always get through, even when the display has just disappeared.

## Diagnostics

- `os.Logger`, subsystem `io.github.rwojcik.glasstap`, category `driver`. Read it with `log stream --predicate 'subsystem == "io.github.rwojcik.glasstap"'`.
- **Recorder** (planned): a ring buffer of the last 60 s of raw reports and geometry snapshots. “Save diagnostics” in the menu dumps it to a file that can be replayed in tests (`TouchCore` + `ReplaySource`). That is how real bugs turn into repeatable tests.
