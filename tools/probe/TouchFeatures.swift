import Foundation
import IOKit.hid
let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
IOHIDManagerSetDeviceMatching(manager, [kIOHIDVendorIDKey: 0x2d1f, kIOHIDProductIDKey: 0x53d1] as CFDictionary)
print("open", String(format: "0x%08x", IOHIDManagerOpen(manager, 0)))
let devices = (IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>) ?? []; print("devices", devices.count)
for dev in devices {
    let maxIn = IOHIDDeviceGetProperty(dev, kIOHIDMaxInputReportSizeKey as CFString) as? Int ?? 0
    let props = ["SerialNumber", "VersionNumber", "Manufacturer", "Product", "LocationID", "ReportInterval", "PrimaryUsage"].map { "\($0)=\(IOHIDDeviceGetProperty(dev, $0 as CFString) ?? "nil" as CFTypeRef)" }
    print("interface maxInput=\(maxIn)", props.joined(separator: " "))
    let ids: [Int] = maxIn == 60 ? [0x0c, 0x0e, 0x20] : [0x21, 0x23]
    for id in ids {
        var buf = [UInt8](repeating: 0, count: 64)
        var len = buf.count
        let r = IOHIDDeviceGetReport(dev, kIOHIDReportTypeFeature, id, &buf, &len)
        print(String(format: "  feature 0x%02x result=0x%08x len=%d data=", id, r, len), buf.prefix(len).map { String(format: "%02x", $0) }.joined(separator: " "))
    }
}
