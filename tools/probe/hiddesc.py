import sys

PAGES = {0x01: "GD", 0x0D: "Dig", 0xFF00: "Vendor00", 0xFF11: "VendorFF11", 0xFF14: "VendorFF14", 0x09: "Button"}
GD = {0x01: "Pointer", 0x02: "Mouse", 0x30: "X", 0x31: "Y", 0x38: "Wheel"}
DIG = {0x02: "Pen", 0x04: "TouchScreen", 0x0E: "DeviceConfiguration", 0x20: "Stylus", 0x22: "Finger", 0x23: "DeviceSettings",
       0x30: "TipPressure", 0x32: "InRange", 0x3C: "Invert", 0x3D: "XTilt", 0x3E: "YTilt", 0x41: "Twist", 0x42: "TipSwitch",
       0x44: "BarrelSwitch", 0x45: "Eraser", 0x47: "Confidence", 0x48: "Width", 0x49: "Height", 0x51: "ContactID",
       0x52: "InputMode", 0x53: "DeviceIndex", 0x54: "ContactCount", 0x55: "ContactCountMax", 0x56: "ScanTime",
       0x5A: "SecondaryBarrelSwitch", 0x5B: "TransducerSerial", 0xC5: "CertBlob"}
COLL = {0: "Physical", 1: "Application", 2: "Logical"}


def uname(page, usage):
    if page == 0x01:
        return "GD." + GD.get(usage, hex(usage))
    if page == 0x0D:
        return "Dig." + DIG.get(usage, hex(usage))
    if page == 0x09:
        return f"Button{usage}"
    return f"{PAGES.get(page, hex(page))}.{hex(usage)}"


def signed(v, n):
    bits = n * 8
    return v - (1 << bits) if n and v >= 1 << (bits - 1) else v


def parse(data):
    g = {"page": 0, "lmin": 0, "lmax": 0, "pmin": 0, "pmax": 0, "size": 0, "count": 0, "rid": 0, "unit": 0, "uexp": 0}
    stack, usages, depth = [], [], 0
    offsets = {}
    i = 0
    while i < len(data):
        b = data[i]
        size = [0, 1, 2, 4][b & 3]
        typ = (b >> 2) & 3
        tag = b >> 4
        raw = int.from_bytes(data[i + 1:i + 1 + size], "little")
        i += 1 + size
        ind = "  " * depth
        if typ == 1:
            key = {0: "page", 1: "lmin", 2: "lmax", 3: "pmin", 4: "pmax", 5: "uexp", 6: "unit", 7: "size", 8: "rid", 9: "count"}.get(tag)
            if tag == 10:
                stack.append(dict(g))
            elif tag == 11:
                g = stack.pop()
            elif key:
                g[key] = signed(raw, size) if key in ("lmin", "pmin", "pmax", "lmax") and size < 4 else raw
                if key == "lmax" and size < 4 and g["lmin"] >= 0:
                    g[key] = raw
                if key == "uexp":
                    g[key] = raw - 16 if raw > 7 else raw
        elif typ == 2:
            if tag == 0:
                usages.append((g["page"], raw) if size < 4 else (raw >> 16, raw & 0xFFFF))
        elif typ == 0:
            if tag == 10:
                u = usages[0] if usages else (g["page"], 0)
                print(f"{ind}Collection {COLL.get(raw, raw)} {uname(*u)}")
                depth += 1
                usages = []
                continue
            if tag == 12:
                depth -= 1
                print("  " * depth + "End")
                usages = []
                continue
            kind = {8: "Input", 9: "Output", 11: "Feature"}.get(tag)
            if kind:
                key = (kind, g["rid"])
                off = offsets.get(key, 8 if g["rid"] else 0)
                const = raw & 1
                var = "Var" if raw & 2 else "Arr"
                names = ",".join(uname(*u) for u in usages) if usages else "-"
                tot = g["size"] * g["count"]
                print(f"{ind}{kind} rid=0x{g['rid']:02x} bits[{off}:{off + tot}] size={g['size']}x{g['count']} {'Const' if const else var} "
                      f"{names} log=[{g['lmin']},{g['lmax']}] phys=[{g['pmin']},{g['pmax']}] unit=0x{g['unit']:x} exp={g['uexp']}")
                offsets[key] = off + tot
            usages = []
    print("Report sizes (bytes incl. id):", {f"{k[0]} 0x{k[1]:02x}": v // 8 for k, v in sorted(offsets.items())})


parse(bytes.fromhex(open(sys.argv[1]).read().strip()))
