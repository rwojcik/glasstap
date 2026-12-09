import CoreGraphics
import Foundation
var n: UInt32 = 0
CGGetOnlineDisplayList(0, nil, &n)
var ids = [CGDirectDisplayID](repeating: 0, count: Int(n))
CGGetOnlineDisplayList(n, &ids, &n)
for id in ids {
    let b = CGDisplayBounds(id)
    let mode = CGDisplayCopyDisplayMode(id)
    print("id=\(id) vendor=0x\(String(CGDisplayVendorNumber(id), radix: 16)) model=0x\(String(CGDisplayModelNumber(id), radix: 16)) serial=\(CGDisplaySerialNumber(id)) builtin=\(CGDisplayIsBuiltin(id) != 0) main=\(CGDisplayIsMain(id) != 0) bounds=\(b) rot=\(CGDisplayRotation(id)) mm=\(CGDisplayScreenSize(id)) mirrorOf=\(CGDisplayMirrorsDisplay(id)) mode=\(mode.map { "\($0.width)x\($0.height)pt \($0.pixelWidth)x\($0.pixelHeight)px" } ?? "-")")
    if CGDisplayVendorNumber(id) == 0x30ae {
        let opts = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        let modes = (CGDisplayCopyAllDisplayModes(id, opts) as? [CGDisplayMode]) ?? []
        for m in modes where m.isUsableForDesktopGUI() { print("   mode \(m.width)x\(m.height)pt \(m.pixelWidth)x\(m.pixelHeight)px \(m.refreshRate)Hz aspect=\(String(format: "%.3f", Double(m.width)/Double(m.height)))") }
    }
}
