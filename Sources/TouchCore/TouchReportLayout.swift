import Foundation

public enum TouchLayoutError: Error, Equatable {
    case noTouchScreenCollection
    case noContactSlots
    case invalidCoordinateRange
}

public struct TouchReportLayout: Equatable, Sendable {
    public struct Slot: Equatable, Sendable {
        public let tipSwitch: HIDField
        public let confidence: HIDField?
        public let contactID: HIDField
        public let x: HIDField
        public let y: HIDField
    }

    public let reportID: UInt8
    public let slots: [Slot]
    public let contactCount: HIDField?
    public let scanTime: HIDField?
    public let contactCountMaximum: HIDField?
    public let requiredByteCount: Int
    public let physicalSizeMM: Vec2?

    public init(descriptor: HIDDescriptor) throws {
        let applications = descriptor.collections.indices.filter {
            descriptor.collections[$0].kind == .application && descriptor.collections[$0].usage == .touchScreen
        }
        guard !applications.isEmpty else { throw TouchLayoutError.noTouchScreenCollection }

        var best: (application: Int, reportID: UInt8, slots: [Slot])?
        for application in applications {
            for (reportID, slots) in Self.slotsByReport(in: application, of: descriptor)
            where slots.count > (best?.slots.count ?? 0) {
                best = (application, reportID, slots)
            }
        }
        guard let best else { throw TouchLayoutError.noContactSlots }
        guard best.slots.allSatisfy({ $0.x.logicalMax > $0.x.logicalMin && $0.y.logicalMax > $0.y.logicalMin }) else {
            throw TouchLayoutError.invalidCoordinateRange
        }

        let applicationFields = descriptor.fields.filter { $0.collections.contains(best.application) }
        let inputs = applicationFields.filter { $0.kind == .input && $0.reportID == best.reportID }

        reportID = best.reportID
        slots = best.slots
        contactCount = inputs.first { $0.usage == .contactCount && (1...32).contains($0.bitSize) }
        scanTime = inputs.first { $0.usage == .scanTime && (1...32).contains($0.bitSize) }
        contactCountMaximum = applicationFields.first { $0.kind == .feature && $0.usage == .contactCountMaximum }

        var used = best.slots.flatMap { [$0.tipSwitch, $0.contactID, $0.x, $0.y] + ($0.confidence.map { [$0] } ?? []) }
        used += [contactCount, scanTime].compactMap { $0 }
        requiredByteCount = used.map { ($0.bitOffset + $0.bitSize + 7) / 8 }.max() ?? 0

        if let width = best.slots[0].x.physicalLengthMM, let height = best.slots[0].y.physicalLengthMM {
            physicalSizeMM = Vec2(width, height)
        } else {
            physicalSizeMM = nil
        }
    }

    private static func slotsByReport(in application: Int, of descriptor: HIDDescriptor) -> [(UInt8, [Slot])] {
        var result: [(UInt8, [Slot])] = []
        for index in descriptor.collections.indices where descriptor.collections[index].kind == .logical {
            let fields = descriptor.fields.filter {
                $0.kind == .input && $0.collections.last == index && $0.collections.contains(application)
            }
            guard let tip = fields.first(where: { $0.usage == .tipSwitch }),
                  let id = fields.first(where: { $0.usage == .contactID }),
                  let x = fields.first(where: { $0.usage == .x }),
                  let y = fields.first(where: { $0.usage == .y }),
                  [tip, id, x, y].allSatisfy({ $0.reportID == tip.reportID && (1...32).contains($0.bitSize) })
            else { continue }

            let slot = Slot(
                tipSwitch: tip,
                confidence: fields.first { $0.usage == .confidence && (1...32).contains($0.bitSize) },
                contactID: id,
                x: x,
                y: y
            )
            if let existing = result.firstIndex(where: { $0.0 == tip.reportID }) {
                result[existing].1.append(slot)
            } else {
                result.append((tip.reportID, [slot]))
            }
        }
        return result
    }
}
