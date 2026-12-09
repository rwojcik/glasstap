# 04. Gestures

Specification of `GestureEngine`: a pure state machine in `TouchCore`. The input is contact frames with HID timestamps (mach absolute time, **not** wall-clock time) and positions in mm on the glass and in desktop points. The output is abstract actions, which `EventSink` turns into `CGEvent`s.

## Thresholds (defaults, in `GestureSettings`)

Movement thresholds are given in **millimetres on the glass**, so they do not depend on resolution or scaling.

| Name | Value | Meaning |
|---|---|---|
| `tapSlop` | 3 mm | max movement for a touch to still count as a tap |
| `holdSlop` | 1.5 mm | max movement during `holdToDrag` for the finger to count as stationary (tells slow scrolling apart from dragging) |
| `multiTapRadius` | 6 mm | distance from the previous tap for double and triple clicks |
| `multiTapInterval` | `NSEvent.doubleClickInterval` | follows the system setting |
| `holdToDrag` | 450 ms | hold in place after which movement means dragging |
| `holdToSecondary` | 700 ms | holding without movement and releasing means a right click |
| `twoFingerTapMaxGap` | 80 ms | max gap between two fingers touching down for a two-finger tap |
| `contactTimeout` | 150 ms | no frames while a finger is on the screen cancels the touch (no click) |

## One finger

| Gesture | Condition | Action |
|---|---|---|
| Tap | movement ≤ `tapSlop`, duration < `holdToSecondary` | move the cursor, left click (`clickState` 1/2/3 for consecutive taps within `multiTapRadius` and `multiTapInterval`) |
| Hold and move | movement ≤ `holdSlop` for `holdToDrag`, then movement > `tapSlop` | `mouseDown` at the starting point, `dragged` following the finger, `mouseUp` on lift-off (selecting text, moving windows, drag & drop) |
| Hold and release | no movement for ≥ `holdToSecondary`, release | right click (context menu) |
| Immediate move | movement > `tapSlop` without a prior hold (slow movement too) | **scrolling** with phases and momentum (decision of 2026-11-30); can be switched to dragging in the menu: **One-Finger Move** |

## Two fingers

| Gesture | Action |
|---|---|
| Two-finger tap | right click at the first finger's position |
| Two-finger move | scrolling (always, regardless of the one-finger setting) |
| Pinch / spread | zoom: **experimental** (undocumented gesture events), ⌘ + scroll as the fallback |

## Rejection and cancellation

- Contacts with `Confidence = 0` (palm, edge of the hand) are ignored from start to finish.
- A third finger cancels the current gesture. The next gesture starts only after all fingers are lifted.
- A touch during momentum stops the scrolling and does not click.
- The device disappearing, sleep, or a display configuration change during a gesture mean `cancelled`. A pressed button is released and scrolling is ended (see [02-architecture.md](02-architecture.md#device-lifecycle)).

## Pen

Out of scope for the first version (decision of 2026-11-30). The decoder ignores report `0x14` ([01-hardware.md](01-hardware.md)). The design of `TouchCore` must not make it harder: the pen will be added as a separate source of contacts.

## Cursor

macOS has a single cursor, so touch moves it. Settings to consider (requests that keep coming up for Touch-Up):
- “Return the cursor after a tap”: after a touch click the cursor goes back to where it was, for example on the built-in display. Off by default.
- Hiding the cursor while touch is used: to be investigated, because the public API can hide the cursor only in the app's own windows.

## Pitfalls

- **Hot corners**: a tap in the very corner of the M14t moves the cursor there and can trigger the corner action. Possible solutions: a 1 pt margin from the corner (clamping in [03](03-mapping-and-calibration.md)) or a warning in the settings.
- **The menu bar and the Dock** on the M14t work normally; a touch is simply a click.
- **Finger tremor** while holding: `tapSlop` is computed as the **total distance from the touch-down point**. Touch-Up measures a 0.1–0.2 mm threshold **between consecutive frames**. Such a threshold is both too sensitive to tremor (one jittery frame ruins a tap) and blind to slow drift (slow movement never exceeds it). On top of that, it converts mm using the display size from the EDID (299.5 × 190.2 mm here) instead of the digitizer's physical range from the descriptor (301.54 × 188.46 mm).
