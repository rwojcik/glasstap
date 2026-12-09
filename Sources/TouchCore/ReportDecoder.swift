import Foundation

public struct RawContact: Equatable, Sendable {
    public var id: Int
    public var isTouching: Bool
    public var isConfident: Bool
    public var glass: Vec2

    public init(id: Int, isTouching: Bool, isConfident: Bool = true, glass: Vec2) {
        self.id = id
        self.isTouching = isTouching
        self.isConfident = isConfident
        self.glass = glass
    }
}

public struct DecodedReport: Equatable, Sendable {
    public var contactCount: Int?
    public var scanTime: Int?
    public var slots: [RawContact]

    public init(contactCount: Int?, scanTime: Int?, slots: [RawContact]) {
        self.contactCount = contactCount
        self.scanTime = scanTime
        self.slots = slots
    }
}

public struct ReportDecoder: Sendable {
    public let layout: TouchReportLayout

    public init(layout: TouchReportLayout) {
        self.layout = layout
    }

    public func decode(_ report: [UInt8]) -> DecodedReport? {
        guard report.count >= layout.requiredByteCount else { return nil }
        if layout.reportID != 0, report.first != layout.reportID { return nil }

        return DecodedReport(
            contactCount: layout.contactCount.map { Self.value(of: $0, in: report) },
            scanTime: layout.scanTime.map { Self.value(of: $0, in: report) },
            slots: layout.slots.map { slot in
                RawContact(
                    id: Self.value(of: slot.contactID, in: report),
                    isTouching: Self.value(of: slot.tipSwitch, in: report) != 0,
                    isConfident: slot.confidence.map { Self.value(of: $0, in: report) != 0 } ?? true,
                    glass: Vec2(
                        Self.normalizedValue(of: slot.x, in: report),
                        Self.normalizedValue(of: slot.y, in: report)
                    )
                )
            }
        )
    }

    static func normalizedValue(of field: HIDField, in report: [UInt8]) -> Double {
        Double(value(of: field, in: report) - field.logicalMin) / Double(field.logicalMax - field.logicalMin)
    }

    static func value(of field: HIDField, in report: [UInt8]) -> Int {
        var raw: UInt64 = 0
        for bit in 0..<field.bitSize {
            let position = field.bitOffset + bit
            if report[position / 8] >> UInt8(position % 8) & 1 != 0 {
                raw |= 1 << UInt64(bit)
            }
        }
        if field.logicalMin < 0, raw >> UInt64(field.bitSize - 1) & 1 != 0 {
            return Int(Int64(bitPattern: raw | (~0 << UInt64(field.bitSize))))
        }
        return Int(raw)
    }
}
