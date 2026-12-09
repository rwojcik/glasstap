import Foundation

public struct FrameAssembler: Sendable {
    private struct Pending {
        var expected: Int
        var scanTime: Int?
        var contacts: [RawContact]
    }

    private var pending: Pending?

    public init() {}

    public mutating func reset() {
        pending = nil
    }

    public mutating func add(_ report: DecodedReport) -> [RawContact]? {
        guard let count = report.contactCount else {
            return report.slots.filter(\.isTouching)
        }

        if count > 0 {
            pending = Pending(expected: count, scanTime: report.scanTime, contacts: [])
        } else if pending == nil || pending?.scanTime != report.scanTime {
            pending = nil
            return report.slots.contains(where: \.isTouching) ? nil : []
        }

        guard var current = pending else { return nil }
        current.contacts += report.slots.prefix(current.expected - current.contacts.count)
        if current.contacts.count >= current.expected {
            pending = nil
            return current.contacts
        }
        pending = current
        return nil
    }
}
