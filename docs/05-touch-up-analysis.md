# 05. Touch-Up analysis: what not to repeat

Source: [shueber/Touch-Up](https://github.com/shueber/Touch-Up) (MIT, RWTH Aachen), code at HEAD `59a4fd2` (2026-10-06, v1.1 + edge deadzone), all 32 issues and 13 PRs with their comments (as of 2026-11-30).

**Project status:** of the PRs with fixes, only #20 (multiple displays, v1.1) was merged. All other fixes (#17, #23, #24, #28, #29, #31, #36, #37, #38, #41, #42) are still open, so **every bug described below is in the released v1.1**.

## The M14t in Touch-Up

| Where | What |
|---|---|
| #14 | M14t Gen2, macOS 26.2: **crash at launch** (`IOHIDQueueCreate` returns NULL, not checked). Likely cause: missing Input Monitoring permission (Touch-Up never calls `IOHIDRequestAccess`). The author suspected something else: several devices in one descriptor. |
| PR #17 | **Exactly our monitor** (2D1F:53D1): pen collections in the same HID tree counted as fingers give wrong coordinates. After filtering them out, single touch, multitouch and pinch worked. Unplugging triggers **several** removal callbacks; the second one crashed on NULL. Not merged. |
| #27 | Older M14t + MacBook Air M5: “not recognised”. No reply. |
| PR #38 | Recordings from a first-generation M14t (2D1F:524C): the same `0x0C` report layout (5 fingers), only with 16-bit X/Y. For comparison, our Gen2 uses 32-bit. |

## Bug classes and how we handle them

### Reading HID

| Bug in Touch-Up | Issues | Here |
|---|---|---|
| Report boundary guessed from “queue empty”: frames merge or split, hybrid mode breaks | PR #38 | Raw reports through the `InputReport` callback: 1 report = 1 frame ([02](02-architecture.md)) |
| `IOHIDQueue` delivers only **changed** values: an unchanged Contact ID stays 0 and fingers merge into one | PR #38, #41, #31 | Not applicable: we decode the whole report, every field is in every frame |
| Finger collections searched upwards from the **first received value**: sometimes they hit the mouse or pen collection, sometimes the finger list is empty | #45, #40, PR #37, PR #38 | The descriptor is parsed **on match**: the Digitizer/TouchScreen application collection, and within it only logical collections with a Contact ID |
| Pen collections counted as fingers | PR #17 (M14t!) | The pen is a separate Pen application collection (`0x14`) and never enters the finger decoder |
| A field with `ReportCount > 1` merged by IOHID into one number: touch stuck to a corner | #30, #34, PR #37 | Decoding by bit offsets from the descriptor, without `IOHIDValueGetIntegerValue` |
| Normalisation `(v−min)/(max−min) + min`: wrong when min ≠ 0 | code `HIDInterpreter.c:449` | `(v−min)/(max−min)`, unit test with min ≠ 0 |
| Sentinel `x = y = −1` leaks as (0,0): the cursor jumps to the top-left corner on lift-off | #34, PR #41 | No sentinels. A contact with no data in a frame does not exist |
| The panel reports ContactCount = 10 on lift-off and old slots are sent again (ghost fingers) | PR #41, #35 | We take only the first `ContactCount` slots; hybrid mode handled explicitly |
| State in `static gDevices[4]`, a `CFDictionary` with NULL callbacks for `CFNumber` keys | code, PR #38 | State per `IOHIDDevice` in Swift types |

### Permissions and stability

| Bug | Issues | Here |
|---|---|---|
| No `IOHIDRequestAccess`: the app does not appear in Input Monitoring, the sensor is “connected” but silent | #40, PR #37/#38/#42 | Explicit request + status of both permissions in the menu ([02](02-architecture.md#device-lifecycle), point 8) |
| `IOHIDManagerOpen` / `IOHIDDeviceOpen` / `IOHIDQueueCreate` results not checked: **crash on NULL** | #14, #10, #34, #40, #42 | Every result checked and turned into a readable message; retries with backoff |
| Several removal callbacks for one unplug: crash on the second | PR #17 | Idempotent removal, state per `IOHIDDevice` |
| A pressed button stays “pressed” after unplugging | PR #29 | Session cleanup on removal, sleep and cancellation |
| “Works in the test, not in the GUI”: events have no effect (missing or stale Accessibility permission) | #9, #43 | Accessibility status checked periodically; clear warning |
| TCC permissions lost after a rebuild (ad-hoc signature) | #6 | A stable signing certificate ([06](06-language-choice.md)) |

### Mapping to the display

| Bug | Issues | Here |
|---|---|---|
| An unassigned digitizer goes to the “newest display”, then to the “last in the list” (which can be Sidecar); assignment by USB `LocationID`, which changes with the port | #21, code `TouchUp.swift` | The display is recognised by its EDID (0x30AE/0x63FD). No display means pausing, never another display ([03](03-mapping-and-calibration.md)) |
| After sleep, touch lands on the main display | #21 | Geometry refreshed on every reconfiguration, Paused state |
| Letterbox correction computed from the monitor's **largest** mode, even without mirroring: one axis stretched | PR #24 | Content rectangle F from the **current** mode and the measured scaler policy |
| The `origin + width` edge already belongs to the **neighbouring display** | code (hidden by the “edge deadzone”) | Clamping to `maxX − 1 px` + `CGGetDisplaysWithPoint` assertion |
| `frame.origin.y` stored as negated Y | code `TUCScreen.m` | `CGDisplayBounds` directly, no AppKit conversions |
| Only 0/90/180/270 rotations, no calibration: the centre hits, the edges are inverted | #18, #15 | 9-point affine calibration in glass space |
| mm computed from the EDID size (can be 0, then division by zero) | PR #28 | Physical range from the HID descriptor (301.54 × 188.46 mm), EDID only as a fallback |
| Wrong coordinates in the test with two displays | #43 | T-ARR tests in [07](07-test-plan.md) for every position |

### Gestures

| Bug | Issues | Here |
|---|---|---|
| A tap does not click: the “no movement” threshold is 0.1 mm **between frames**, below the panel's noise | #13, PR #28 | `tapSlop` 3 mm from the touch-down point ([04](04-gestures.md)) |
| Double click checked as `dx > tol && dy > tol` (only to the right and down) | PR #28, #23 | Euclidean distance |
| The click counter wraps 4 → 1; tap, drag, tap = triple click | PR #29 | `clickState` restarts after every non-tap |
| Clicking a background window gives a double click (raising the window by clicking + the actual click) | PR #29 | No artificial “raise”: a click is a click, as with a mouse |
| `mouseDown` and `mouseUp` only on lift-off, with one timestamp; no real “hold” | #13, PR #29 | `mouseDown` the moment a hold is recognised; separate events with separate timestamps |
| An ended touch lingers for 0.5 s and the “ended” branch runs on every frame: the cursor jumps back to the old place | #32 | Every contact end handled **exactly once** (unit test) |
| Pinch: phase written to the wrong field; private `CGEvent` fields | code | Pinch experimental, with a test on macOS 27.2 |
| One global `cursorTouch` for all digitizers | code | Gesture state per device |

## Things that work differently on the M14t Gen2 than on other panels

- **Switching the mode is not needed.** Many panels (ELAN, SiS, WingCool) send multitouch only after `SET_FEATURE Input Mode = 2` or after reading the THQA certificate (#34, #36, #37). **Our M14t Gen2 sends report `0x0C` without any initialisation**: verified on 2026-11-30, 400 recorded frames. We keep this as a fallback compatibility mode (Feature `0x0E` = `{2, 0}`, then checking that `0x0C` is flowing), off by default.
- **Exclusive capture (seize) is not needed by default.** The problem of “the OS moves the cursor its own way and fights the driver” (#12, #19, #33, #43) affects panels that send mouse reports. The M14t recording has none, and on the test machine touch has no effect at all in macOS without the driver. Seize stays as an option. Note: capturing interface 0 also takes the pen away.
- **A stationary finger keeps reporting** (identical frames every 8 ms in the recording), so a hold can be detected without the tricks from PR #41.

## Ideas worth adopting

- 9-point affine calibration computed by least squares (PR #23, not merged).
- An “observe” mode that posts no events (the touchscreen-display-mapper tool from #30) and dumping raw reports for regression tests (PR #38).
- “Return the cursor after a touch” (#16, #44, PR #38): restore the position only after `mouseUp` **and** after scroll momentum has ended. The saved position has to survive a series of quick gestures, and reading the cursor position right after `CGEventPost` gives a stale value.
- Detecting an installed UPDD (TouchBase), which conflicts with other drivers (#6, comment in #37).

## Other projects users moved to

xperiments/NativeTouch (#16), Gatecaster (#19), chendrizzy/touchscreen-display-mapper (#30), LoopyDev/TouchDown (#44). Not analysed in detail. They may be useful for a specific problem.
