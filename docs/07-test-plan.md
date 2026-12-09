# 07. Test plan

Two layers:
1. **Automated** (`swift test`, no monitor): all of `TouchCore` on synthetic data and the recordings in `fixtures/`.
2. **Manual on hardware**: the matrix below. Every bug found manually gets a recording (`tools/probe/TouchProbe.app` today, the planned Recorder later → `fixtures/`) and an automated test.

## Automated

| Area | Cases |
|---|---|
| `HIDDescriptor`, `TouchReportLayout` | both M14t Gen2 descriptors (`fixtures/m14t-gen2/*.hex`) give the layout from [01-hardware.md](01-hardware.md); planned: the M14t Gen1 descriptor (16-bit X/Y, from Touch-Up PR #38); pen and mouse collections do not end up as fingers; a field with `ReportCount > 1`; `LogicalMin ≠ 0` |
| `ReportDecoder` | the 2026-11-30 recording: 1 and 2 fingers, lift-off (`0x04`), Scan Time with counter wrap-around |
| `FrameAssembler` | hybrid mode: 7 fingers in two reports (`ContactCount` 7, then 0); a lost continuation report |
| `ContactTracker` | `Confidence = 0` ignored; the 150 ms timeout gives a cancellation, never a click; every end reported exactly once; Contact ID reuse |
| `Calibration` | exact fit for noise-free data; with 0.3 mm noise, residuals < 0.5 mm; degenerate (collinear) points rejected; offset, scale, rotation, skew |
| `CoordinateMapper` | a table of cases: every rotation × F policy (stretch, letterbox) × bounds with negative X and Y × mirror mode; the (1,1) corner **never** falls outside the display (`< maxX`, `< maxY`); round trip T ↔ G' |
| `GestureEngine` | tap, double and triple click, hold and drag, hold and release (right click), scrolling with phases, two fingers, cancellation mid-gesture (unplugging, display change), 2 mm tremor does not break a tap, 10 mm slow drift does |

## Manual on hardware

Every test ends with an **accuracy check**: verification mode ([03](03-mapping-and-calibration.md#verification-mode)), taps on 5 targets (corners + centre), error ≤ 1.5 mm.

### Geometry

| ID | Scenario | Expected |
|---|---|---|
| T-ARR-L/R/T/B | M14t to the left, right, above, below the built-in display | accuracy OK; a touch at the edge adjacent to another display does **not** click on that display |
| T-ARR-OFF | M14t shifted vertically by half its height (partial adjacency) | accuracy OK |
| T-MAIN | M14t as the main display (menu bar on it) | accuracy OK; negative coordinates of other displays do not affect the M14t |
| T-RES | every 16:10 mode in the list: 800×500, 840×525, 1024×640, 1120×700 (HiDPI), 1280×800, 1440×900, 1680×1050, 1920×1200, 2240×1400 | accuracy OK **without recalibrating** |
| T-ASPECT | 16:9 (1920×1080), 4:3 (1024×768), 5:4 (1280×1024) modes | first establish whether the monitor letterboxes or stretches; then accuracy OK with the F policy |
| T-ROT | 90°, 180°, 270° rotation in Settings | **settles the rotation direction for 90°** (entry in [03](03-mapping-and-calibration.md)); accuracy OK |
| T-MIRROR | mirroring M14t ↔ built-in, both ways (which one is the master) | touch controls the content visible on the M14t; accuracy consistent with the mirror scaling policy |
| T-SIDECAR | Sidecar turned on and off while in use | no effect on M14t touch |
| T-LIVE | changing the resolution or arrangement **during** a finger drag | gesture cancelled, button released, the next touch lands correctly |

### Lifecycle

| ID | Scenario | Expected |
|---|---|---|
| T-SLEEP-DISP | displays going to sleep after the idle timeout and waking (**the event of 2026-11-30**) | the sensor disappears and comes back; touch works after wake without restarting the app; the recovery time is recorded |
| T-SLEEP-SYS | the whole Mac sleeping (lid, menu) and waking | as above |
| T-REPLUG | unplugging and plugging the USB-C cable | as above; no crash with multiple removal callbacks |
| T-REPLUG-DRAG | unplugging the cable **during a drag** | mouse button released; nothing stays “pressed” |
| T-PORT | connecting to each of the 3 Thunderbolt ports | works without changing settings (no dependency on `LocationID`) |
| T-HUB | connecting through a USB-C hub or dock (if available) | works, or a readable message explaining why not |
| T-SPLIT | picture present but the sensor gone, and the other way round | “waiting for the device” / “paused” states in the menu; no clicking on another display |
| T-BATT | running on battery in Low Power Mode | works; any USB dropouts are recorded |
| T-LONG | 8 h of use with several sleep cycles | no leaks (memory stays flat), no loss of touch |

### Permissions and installation

| ID | Scenario | Expected |
|---|---|---|
| T-PERM-IM | no Input Monitoring | message in the menu + button to Settings; after granting, works without a restart or with a clear request to restart |
| T-PERM-AX | no Accessibility | as above; the sensor is read, no events are posted, a message is shown |
| T-PERM-REBUILD | a new build with the same certificate | permissions kept |
| T-LOGIN | launch at login | the app starts and works after logging in |
| T-UPDD | UPDD installed | a warning |

### Gestures (on hardware)

| ID | Scenario | Expected |
|---|---|---|
| T-G-TAP | 20 taps on a button in Finder, Safari, Settings | 20 clicks, 0 missed, 0 doubled |
| T-G-DBL | double tap on an icon in Finder | opens |
| T-G-DRAG | hold and drag a window; select text | works |
| T-G-RIGHT | hold and release; two-finger tap | context menu |
| T-G-SCROLL | scrolling in Safari, Mail, Xcode | smooth, with momentum and rubber-banding at the end of the page |
| T-G-PALM | palm resting on the screen while writing with the pen or a finger | no accidental clicks |
| T-G-CORNER | a tap in a corner with a hot corner configured | as decided in [04](04-gestures.md#pitfalls) |
