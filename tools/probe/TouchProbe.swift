import Foundation
import IOKit.hid

let seconds = Double(CommandLine.arguments.dropFirst().first ?? "60") ?? 60
print("input monitoring access:", IOHIDCheckAccess(kIOHIDRequestTypeListenEvent).rawValue, "request:", IOHIDRequestAccess(kIOHIDRequestTypeListenEvent))
let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
IOHIDManagerSetDeviceMatching(manager, [kIOHIDVendorIDKey: 0x2d1f, kIOHIDProductIDKey: 0x53d1] as CFDictionary)

var reportCount = 0
var buffers: [UnsafeMutablePointer<UInt8>] = []

let reportCallback: IOHIDReportCallback = { _, _, sender, _, reportID, report, length in
    reportCount += 1
    if reportCount <= 400 {
        let bytes = (0..<length).map { String(format: "%02x", report[$0]) }.joined(separator: " ")
        let dev = Unmanaged<IOHIDDevice>.fromOpaque(sender!).takeUnretainedValue()
        let usage = IOHIDDeviceGetProperty(dev, kIOHIDPrimaryUsageKey as CFString) as? Int ?? -1
        let loc = IOHIDDeviceGetProperty(dev, kIOHIDLocationIDKey as CFString) as? Int ?? -1
        print(String(format: "%.3f", Date().timeIntervalSince1970), "dev=\(loc)/\(usage)", "id=\(reportID)", "len=\(length)", bytes)
        fflush(stdout)
    }
}

let matchCallback: IOHIDDeviceCallback = { _, _, _, device in
    let maxSize = IOHIDDeviceGetProperty(device, kIOHIDMaxInputReportSizeKey as CFString) as? Int ?? 256
    let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: maxSize)
    buffers.append(buffer)
    let openResult = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
    IOHIDDeviceRegisterInputReportCallback(device, buffer, maxSize, reportCallback, nil)
    let desc = IOHIDDeviceGetProperty(device, kIOHIDReportDescriptorKey as CFString) as? Data
    let page = IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsagePageKey as CFString) as? Int ?? -1
    let usage = IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsageKey as CFString) as? Int ?? -1
    print("matched device usage=\(page)/\(usage) maxInput=\(maxSize) open=\(String(format: "0x%08x", openResult)) descLen=\(desc?.count ?? 0)")
    if let desc { print("descriptor:", desc.map { String(format: "%02x", $0) }.joined()) }
    fflush(stdout)
}

IOHIDManagerRegisterDeviceMatchingCallback(manager, matchCallback, nil)
IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
print("manager open:", String(format: "0x%08x", IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))))
fflush(stdout)
CFRunLoopRunInMode(CFRunLoopMode.defaultMode, seconds, false)
print("total reports:", reportCount)
