# 03. Coordinate mapping and calibration

Goal: touch lands **exactly under the finger** regardless of:
- the chosen resolution (“looks like…”, HiDPI or not),
- where the M14t sits relative to other displays (left, right, above, below, negative coordinates),
- display rotation in Settings (0°, 90°, 180°, 270°),
- which display is the main one, and whether Sidecar, AirPlay or other monitors are connected,
- mirroring,
- which USB-C port the cable is plugged into.

Calibration should be done **once per monitor unit** and must not break after any of the changes above.

## Principle: calibration lives in glass space, not screen space

The most common mistake in touch drivers is calibrating in screen pixels or points. After a resolution change or rearranging the monitors, such a calibration has to be thrown away. Here calibration covers **only** the relation “touch matrix ↔ physical glass”. That relation is fixed for a given unit, so macOS settings have no effect on it.

## Coordinate spaces

```
 [1] raw HID            X ∈ 0…30154, Y ∈ 0…18846 (unit 10 µm)
       │ normalisation using the logical ranges from the descriptor
 [2] raw glass G        (u, v) ∈ [0,1]², native panel orientation (landscape), origin top-left
       │ calibration C (affine 2×3, per unit)
 [3] calibrated glass G'  (u', v'), 0…1 = edges of the panel's visible picture
       │ rotation R(θ) from CGDisplayRotation + content rectangle F (letterbox/stretch)
 [4] content T          (s, t) ∈ [0,1]², 0…1 = edges of the macOS picture in its own orientation
       │ CGDisplayBounds(displayID): origin + size, in points
 [5] global desktop Q   (x, y) in Quartz points; X and Y can be negative
       │ clamp to the inside of the display + CGGetDisplaysWithPoint assertion
 [6] CGEvent            mouse event position
```

Every step is a pure function (no global state, no AppKit) with its own unit tests.

### [1] → [2] Normalisation

`u = (X − Xmin) / (Xmax − Xmin)`, `v = (Y − Ymin) / (Ymax − Ymin)`, where the ranges come **from the HID descriptor read at runtime** (`IOHIDElementGetLogicalMin/Max`), not from constants in the code. The constants in [01-hardware.md](01-hardware.md) are used only in tests as expected values.

Physical measurement: the range 301.54 × 188.46 mm matches the panel's active area. The default calibration C = identity should therefore work out of the box with an error of about a millimetre.

### [2] → [3] Calibration C

An affine transform: `u' = a·u + b·v + c`, `v' = d·u + e·v + f`. Six parameters correct the offset, scale, slight rotation and skew of the matrix relative to the glass. Non-linearities (for example distortion near the edges) are not modelled for now. If measurements show residuals > 1.5 mm near the edges, we move to a correction grid; details in the “Calibration wizard” section.

### [3] → [4] Rotation and content rectangle

**Rotation.** `θ = CGDisplayRotation(displayID)` ∈ {0, 90, 180, 270}. Formulas (to be confirmed by test T-ROT in [07-test-plan.md](07-test-plan.md)):

| θ | (s, t) from (u', v') |
|---|---|
| 0 | (u', v') |
| 90 | (v', 1 − u') **or** (1 − v', u'), direction to be settled by measurement |
| 180 | (1 − u', 1 − v') |
| 270 | the opposite of 90 |

In `TouchCore` rotation is `ClockwiseQuarterTurns`: how many quarter turns **clockwise** the content is rotated on the glass. The formulas for that definition are tested. What remains to be measured is only whether `CGDisplayRotation = 90` means a clockwise rotation, and that translation lives in one place, in the platform layer.

We do not guess the rotation direction. Touch-Up hard-coded one variant and later had to add a manual “additional digitizer rotation” setting. The direction for 90° will be settled with one test on the hardware and recorded as a regression test.

**Content rectangle F.** When the mode's aspect ratio (`mode.width / mode.height`) differs from the panel's (1.6), the picture covers only part of the glass or is stretched. That is decided by the **monitor's scaler** (macOS sends the signal at the mode's resolution), and when mirroring, by the Mac's GPU. We model it explicitly:

- `F` = the rectangle (in normalised glass after rotation) that the macOS picture occupies;
- 16:10 mode → `F = [0,1]²` (certain);
- other aspect ratios → a `fit` policy: `stretch` (F = the whole panel) or `letterbox` (F fitted into the panel, centred). **The default policy is not known yet.** It will be settled by test T-ASPECT, and the calibration wizard can measure it.

Touch-Up always assumes `letterbox`. If the M14t stretches the picture, that assumption would give a systematic error near the edges, of several centimetres in 4:3 mode.

`(s, t) = ((u'' − F.x) / F.w, (v'' − F.y) / F.h)`, where (u'', v'') is the point after rotation. A touch on a black bar is clamped to the nearest content edge.

### [4] → [5] Global desktop

`B = CGDisplayBounds(displayID)`, in points, in the global Quartz space (origin at the top-left corner of the main display, Y pointing down).

`x = B.minX + s·B.width`, `y = B.minY + t·B.height`

Why `CGDisplayBounds` and not `NSScreen.frame`:
- `CGDisplayBounds` is in **exactly** the space that `CGEvent` uses. There is no conversion from the AppKit layout (origin bottom-left) to Quartz (top-left), which in Touch-Up requires flipping the axis by hand relative to the “first screen”.
- the size in points already accounts for the chosen scaled mode (for example 1120 × 700 at 2240 × 1400 px);
- it also works for displays without their own `NSScreen` (members of a mirror set).

### [5] → [6] Clamping and assertion

- The right and bottom edges of `B` already belong to the **neighbouring** display. With the M14t to the left of the built-in display, a point at `x = B.maxX` would land on the built-in display. We clamp to `[B.minX, B.maxX − ε] × [B.minY, B.maxY − ε]`, where ε = 1 pixel in points (`1 / backingScale`).
- **Assertion:** before an event is posted, `CGGetDisplaysWithPoint` must return the M14t's `displayID`. If it does not (for example the display arrangement changed during a gesture), the event is dropped and logged. This way touch never clicks on another display.

## Which display is the touch display

The HID device is linked to a display **automatically, by identity**, not by order and not by which display was connected last.

1. Display: `CGDisplayVendorNumber == 0x30AE && CGDisplayModelNumber == 0x63FD`. Exactly one such display means success.
2. Several such displays (two M14t monitors): resolved by the alphanumeric serial number from the EDID (IORegistry). If that is not enough, the wizard asks the user to touch the indicated display, and the choice is remembered by the display UUID (`CGDisplayCreateUUIDFromDisplayID`).
3. No M14t display while the sensor is present: **touch is ignored**. We never fall back to the main display or the “first in the list” (Touch-Up has such a fallback: `[[TUCScreen allScreens] firstObject]`, which means clicking on the built-in display).
4. **Mirroring:** when `CGDisplayMirrorsDisplay(m14t) = master ≠ 0`, the M14t shows the master's content. Then `B = CGDisplayBounds(master)`, and the content aspect ratio comes from the master's mode (for example 1724 × 1119 = 1.54 on a 1.6 panel). F follows from the scaling policy used for mirroring, which test T-MIRROR will check.

`CGDirectDisplayID` **is not persistent**: it changes after disconnecting, sleeping and connecting to a different port. We never store it and resolve it again on every configuration change.

## Refreshing the geometry

- `CGDisplayRegisterReconfigurationCallback` rebuilds the immutable geometry snapshot (`DisplayGeometry`: displayID, B, θ, mode, F, mirror master) on every change: resolution, arrangement, rotation, mirroring, connecting or disconnecting, sleep.
- The touch pipeline always reads the **current snapshot** (atomic swap); it does not query CoreGraphics on every frame and does not keep a copy from before the change.
- A configuration change during a gesture: the gesture is cancelled (button released at the last valid point), and a new gesture starts with the next touch.

## Calibration wizard

> Planned, not implemented yet. Until then the calibration is the identity, which the measurements in [01](01-hardware.md) show is accurate to about a millimetre.

Launched from the app menu. It is best done in the native 16:10 mode, but it works in any mode, because it maps the targets through the current R and F.

1. A full-screen window **on the M14t only** (above the menu bar and the Dock). Posting mouse events is disabled during calibration, so touches do not click anything underneath.
2. 9 targets in turn: a 3 × 3 grid at 8 %, 50 % and 92 % of the width and height. The corners are close to the edges, because that is where errors are largest.
3. For each target: wait until the finger settles (movement < 0.3 mm for 150 ms), take the **median** of the samples from the next 300 ms, and require the finger to be lifted before the next target. Contacts with `Confidence = 0` are rejected.
4. The targets are in content space T and are mapped to glass G' through the inverse of R and F. C is fitted by least squares (9 points, 6 unknowns).
5. Report: the residual for each point in **millimetres** (glass × 301.54 / 188.46 mm). Accepted when the maximum is ≤ 1.5 mm and the mean is ≤ 0.7 mm. Otherwise the wizard points out the worst point and offers to repeat.
6. Optional “scaling measurement” step: in 16:9 or 4:3 mode, four targets in the corners of the content. Based on that we choose `fit = stretch` or `letterbox` (whichever model has smaller residuals) and save the result for that aspect ratio.
7. Saved to `~/Library/Application Support/GlassTap/calibration.json`:

```json
{
  "schema": 1,
  "device": { "usbVendor": "0x2D1F", "usbProduct": "0x53D1", "displayVendor": "0x30AE", "displayModel": "0x63FD", "displaySerial": "XXXXXXXX" },
  "createdAt": "2026-12-01T10:00:00Z",
  "affine": [1.0, 0.0, 0.0, 0.0, 1.0, 0.0],
  "residualsMM": { "max": 0.9, "mean": 0.4 },
  "samples": [ { "target": [0.08, 0.08], "glass": [0.0791, 0.0812] } ],
  "fitPolicy": { "1.778": "letterbox", "1.333": "letterbox" }
}
```

The **raw samples** are saved too. After a model change (for example moving to a non-linear grid), the calibration can be recomputed without touching the screen again.

## Verification mode

> Planned, not implemented yet.

An overlay on the M14t draws crosshairs exactly where the driver would put the cursor, plus the “raw” point (without calibration). It also shows the current error in mm against fixed test targets. It is used for a quick sanity check after changing settings, and in the manual tests from [07-test-plan.md](07-test-plan.md).

## Gesture thresholds in millimetres, not pixels

All movement thresholds (tap, drag, double click) are computed in mm on the glass (space G' × physical dimensions). Gestures therefore behave the same at every resolution. Details in [04-gestures.md](04-gestures.md).
