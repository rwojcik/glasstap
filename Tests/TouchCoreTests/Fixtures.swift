import Foundation
import TouchCore

struct RecordedReport {
    let time: Double
    let bytes: [UInt8]
}

enum Fixtures {
    static let directory = URL(filePath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appending(path: "fixtures/m14t-gen2")

    static func descriptorBytes(interface: Int) throws -> [UInt8] {
        let text = try String(contentsOf: directory.appending(path: "interface\(interface)-report-descriptor.hex"), encoding: .utf8)
        let digits = Array(text.trimmingCharacters(in: .whitespacesAndNewlines))
        return stride(from: 0, to: digits.count, by: 2).compactMap { UInt8(String(digits[$0...$0 + 1]), radix: 16) }
    }

    static func layout(interface: Int = 0) throws -> TouchReportLayout {
        try TouchReportLayout(descriptor: HIDDescriptor(bytes: descriptorBytes(interface: interface)))
    }

    static func recordedReports() throws -> [RecordedReport] {
        let text = try String(contentsOf: directory.appending(path: "touch-reports-2026-11-30.log"), encoding: .utf8)
        return text.split(separator: "\n").compactMap { line in
            let columns = line.split(separator: " ")
            guard columns.count > 4, let time = Double(columns[0]) else { return nil }
            return RecordedReport(time: time, bytes: columns.dropFirst(4).compactMap { UInt8($0, radix: 16) })
        }
    }

    struct Finger {
        var id: Int
        var x: Int
        var y: Int
        var flags: UInt8 = 0x05
    }

    static func report(count: Int, scanTime: Int = 0, fingers: [Finger]) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 60)
        bytes[0] = 0x0C
        bytes[2] = UInt8(count)
        for (slot, finger) in fingers.enumerated() {
            let base = 3 + slot * 11
            bytes[base] = finger.flags
            bytes[base + 1] = UInt8(finger.id & 0xFF)
            bytes[base + 2] = UInt8(finger.id >> 8)
            for i in 0..<4 {
                bytes[base + 3 + i] = UInt8(finger.x >> (8 * i) & 0xFF)
                bytes[base + 7 + i] = UInt8(finger.y >> (8 * i) & 0xFF)
            }
        }
        bytes[58] = UInt8(scanTime & 0xFF)
        bytes[59] = UInt8(scanTime >> 8)
        return bytes
    }
}

extension GestureAction {
    var isButtonDown: Bool {
        if case .buttonDown = self { true } else { false }
    }

    var isButtonUp: Bool {
        if case .buttonUp = self { true } else { false }
    }
}
