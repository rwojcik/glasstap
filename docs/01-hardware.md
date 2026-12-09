# 01. Hardware: the ThinkVision M14t Gen 2 as seen from macOS

Data collected on 2026-11-30 on a 14" MacBook Pro (Mac14,5, M2 Max, macOS 27.2.1) with the tools in `tools/probe/`. Raw data is in `fixtures/m14t-gen2/`.

## Picture (DisplayPort Alt Mode over USB-C)

| Property | Value | Source |
|---|---|---|
| Name | `M14t Gen2` | EDID / `NSScreen.localizedName` |
| EDID manufacturer | `LEN`, `CGDisplayVendorNumber` = `0x30AE` | `Displays.swift` |
| EDID model | `CGDisplayModelNumber` = `0x63FD` (also `ProductID` 25597 in the IORegistry) | `Displays.swift`, `ioreg` |
| Serial number | **`CGDisplaySerialNumber` = 0** (!), alphanumeric in the EDID (8 characters, masked here: `XXXXXXXX`) | `ioreg` → `DisplayAttributes.ProductAttributes` |
| Manufacture date | week 4/2025 | EDID |
| Panel | 2240 × 1400 px, 16:10, 60 Hz (the EDID allows up to 75 Hz) | EDID, `CGDisplayCopyAllDisplayModes` |
| Size according to CoreGraphics | 299.5 × 190.2 mm (`CGDisplayScreenSize`) | rounded EDID field, 30 × 19 cm |
| Active area of a 14" 16:10 panel (calculated) | 301.6 × 188.5 mm | 355.6 mm diagonal |

**Conclusion:** the monitor has to be identified by `vendor = 0x30AE` + `model = 0x63FD`. The CoreGraphics serial number is 0, so telling two of these monitors apart needs the alphanumeric serial number from the IORegistry or `CGDisplayCreateUUIDFromDisplayID`.

### Display modes

The monitor offers modes with **different aspect ratios**, not only the native 16:10 (full list: `fixtures/m14t-gen2/displays-2026-11-30.txt`):

| Aspect ratio | Example modes (points / pixels) |
|---|---|
| 16:10 (native) | 1120×700 pt @ 2240×1400 px (default HiDPI), 840×525 @ 1680×1050, 1440×900, 1680×1050, 1920×1200, 2240×1400 |
| 16:9 | 960×540 @ 1920×1080, 1280×720, 1366×768, 1920×1080 |
| 4:3 | 800×600, 1024×768, 1280×960, 1600×1200 |
| 5:4, 5:3 | 1280×1024, 1280×768 |

In modes other than 16:10 the picture is either letterboxed or stretched. That depends on the monitor's scaler and has **not been measured yet**. Details in [03-mapping-and-calibration.md](03-mapping-and-calibration.md).

### Display arrangement during the measurement

Quartz global coordinates (points, origin at the top-left corner of the main display, Y pointing down):

| Display | `CGDirectDisplayID` | `CGDisplayBounds` |
|---|---|---|
| Built-in Liquid Retina XDR (main) | 1 | (0, 0, 1724 × 1119) |
| **M14t Gen2** (on the left) | 5 | **(−1120, 0, 1120 × 700)** |
| Sidecar (iPad, above the built-in display) | 12 | (42, −1068, 1600 × 1068) |

Negative X and negative Y therefore happen in practice, not just in theory. The mapping code has to handle them from day one.

## Touch (USB 2.0 over the same USB-C cable)

USB tree:

```
Lenovo hub  VID 0x17EF  PID 0x10D2
└── "Pen and multitouch sensor"  Wacom Co.,Ltd.  VID 0x2D1F  PID 0x53D1  (LocationID 0x00140000)
    ├── interface 0 "Pen and multitouch"  descriptor 1159 B, max input 60 B
    └── interface 1 "Pen"                 descriptor 167 B,  max input 11 B
```

macOS attaches the generic `AppleUserHIDEventDriver` (DriverKit) to both interfaces. Both report `PrimaryUsagePage 0x0D / PrimaryUsage 0x04` (Digitizer / Touch Screen), and the system **does not turn their reports into pointer movement**.

### Interface 0: collections

| Application collection | Reports | Purpose |
|---|---|---|
| Digitizer / Touch Screen | Input `0x0C` (60 B), Feature `0x0C` (Contact Count Maximum), `0x20`, `0x0A` (256 B certificate) | **finger multitouch, this is our source** |
| Vendor `0xFF11/0x11` | Input `0x03`, Feature `0x02`–`0x0D` | Wacom service channel |
| Digitizer / Device Configuration | Feature `0x0E`: Input Mode + Device Index | mode switch (Windows does not send it for touch screens) |
| Vendor `0xFF14/0x0E` | Feature `0x12` | service |
| Digitizer / Pen | Input `0x14` (22 B) | pen: tip, barrel, eraser, invert, in range, 16-bit X/Y, pressure 0–4095, tilt, serial |
| Vendor `0xFF11/0x02` | Input `0x0B`, `0x0F`, `0x10` | pen in Wacom format |
| Generic Desktop / Mouse | Input `0x01` (6 B): 2 buttons + absolute X/Y 0–32767 | mouse emulation; did not appear in the 400 recorded reports |

Full breakdown: `fixtures/m14t-gen2/interface0-report-descriptor.txt`.

### Interface 1

A single Touch Screen collection with report `0x24` (11 B, one contact, 16-bit X/Y) and Device Configuration (Feature `0x23`). It **did not appear once** in the recorded reports. We do not use it.

**Scope of the evidence:** the tool saves only the first 400 reports. The recording covers 8.2 s (6 taps, one 303 mm drag, one two-finger gesture), and the next 102 reports from that session were counted but not saved. Statements like “does not send” apply to that sample.

### Report `0x0C`: multitouch frame format

60 bytes, little-endian, 5 finger slots of 11 bytes each:

| Bytes | Field | Notes |
|---|---|---|
| 0 | Report ID = `0x0C` | |
| 1 | constant / padding | always `0x00` |
| 2 | Contact Count | number of valid slots in **this** frame (for hybrid mode see below) |
| 3 + 11·i | flags: bit 0 Tip Switch, bit 2 Confidence | `0x05` = finger touching; `0x04` = finger lifted (last frame of the contact) |
| 4 + 11·i … 5 + 11·i | Contact ID (16 bit) | stays the same for a finger from touch-down to lift-off |
| 6 + 11·i … 9 + 11·i | X (32 bit) | logical 0…30154 |
| 10 + 11·i … 13 + 11·i | Y (32 bit) | logical 0…18846 |
| 58…59 | Scan Time (16 bit) | unit 100 µs, wraps every 6.5 s |

- **Units:** the descriptor gives cm with exponent −3, so 1 unit = 10 µm. The range 30154 × 18846 is **301.54 × 188.46 mm**, exactly the active area of a 14" 16:10 panel. The touch matrix matches the picture 1:1. Calibration only has to correct small deviations of an individual unit.
- **Rate:** frames arrive every 8 ms (Scan Time grows by 80 × 100 µs), about 125 Hz.
- **Number of fingers:** 5 slots per frame. If the controller supports more (Feature `0x0C`, not read yet), Microsoft's **hybrid mode** applies: the first frame carries the total contact count, and the following ones have `Contact Count = 0` and deliver the remaining slots.
- **Palm rejection:** the Confidence bit. A contact with `Confidence = 0` (for example a palm) should be ignored.

Example from the recording (`fixtures/m14t-gen2/touch-reports-2026-11-30.log`):

```
0c 00 01 | 05 01 00 8b 3e 00 00 8c 2a 00 00 | 00 … | 3c a2
           │  └ID=1 └X=16011     └Y=10892             └scan time
           └ tip + confidence
0c 00 02 | 05 01 00 d4 36 00 00 19 32 00 00 | 05 02 00 5d 25 00 00 b8 2d 00 00 | … | 09 e1
           finger 1: X=14036 Y=12825           finger 2: X=9565 Y=11704
```

In the recording: 393 frames with a finger on the screen, 7 lift-off frames (`0x04`), 137 frames with two fingers.

## Permissions

| Resource | Without permission | With permission |
|---|---|---|
| Interface 0 (multitouch) | `IOHIDDeviceOpen` → `0xE00002E2` (`kIOReturnNotPermitted`) | opens once **Input Monitoring** is enabled for the app |
| Interface 1 | opens | no change |

Reason: interface 0 contains a Generic Desktop / Mouse collection, and macOS protects such devices with the Input Monitoring permission (TCC `ListenEvent`).

- An app not signed with a developer key **does not appear on its own** in the Input Monitoring list. It has to be added with the “+” button, which we verified in practice.
- A permission granted to an ad-hoc signed binary is tied to its hash (cdhash). **Every rebuild** can invalidate it. A stable signature (Apple Development / Developer ID) is needed.
- When run from a terminal, the permission is checked for the **terminal app** (iTerm2 here), not for the binary.

## To measure (TODO)

- [ ] Feature `0x0C` (Contact Count Maximum): how many fingers at once, and whether hybrid mode happens at all.
- [ ] Feature `0x0E` (Input Mode): the current value, and whether changing it does anything (for example enables mouse report `0x01`).
- [ ] Pen (Lenovo Pen / Wacom AES): whether report `0x14` arrives.
- [ ] The monitor scaler's behaviour in 16:9 and 4:3 modes: letterboxing or stretching.
- [ ] Whether the hub and the sensor come back on their own after the displays wake, how long it takes, and whether the `LocationID` stays the same.

## Behaviour when displays sleep (confirmed)

About 40 minutes after the measurements, the sensor **and the Lenovo hub disappeared from USB**. macOS still listed the monitor among the displays (`system_profiler` showed 2240×1400). The cause, confirmed by reproducing it: **the displays went to sleep after the idle timeout** (Display Sleep), and in that state the monitor cuts power to its USB hub.

Consequences for the driver (hard requirements, see [02-architecture.md](02-architecture.md#device-lifecycle)):
- the HID device disappearing is a **normal state**, not an error;
- the driver has to close the session cleanly: release a pressed mouse button, end the gesture, release the device;
- when the device comes back (display wake, cable plugged in again, a different port) the session has to recover **on its own**, without restarting the app;
- the picture being present and the sensor being present are two independent states. Either one can disappear without the other.
