import Foundation

public struct HIDUsage: Hashable, Sendable {
    public let page: UInt16
    public let id: UInt16

    public init(page: UInt16, id: UInt16) {
        self.page = page
        self.id = id
    }

    public static let x = HIDUsage(page: 0x01, id: 0x30)
    public static let y = HIDUsage(page: 0x01, id: 0x31)
    public static let touchScreen = HIDUsage(page: 0x0D, id: 0x04)
    public static let tipSwitch = HIDUsage(page: 0x0D, id: 0x42)
    public static let confidence = HIDUsage(page: 0x0D, id: 0x47)
    public static let contactID = HIDUsage(page: 0x0D, id: 0x51)
    public static let contactCount = HIDUsage(page: 0x0D, id: 0x54)
    public static let contactCountMaximum = HIDUsage(page: 0x0D, id: 0x55)
    public static let scanTime = HIDUsage(page: 0x0D, id: 0x56)
}

public enum HIDReportKind: Hashable, Sendable {
    case input
    case output
    case feature
}

public enum HIDCollectionKind: Equatable, Sendable {
    case physical
    case application
    case logical
    case other(UInt8)

    init(rawByte: UInt8) {
        switch rawByte {
        case 0: self = .physical
        case 1: self = .application
        case 2: self = .logical
        default: self = .other(rawByte)
        }
    }
}

public struct HIDField: Equatable, Sendable {
    public let kind: HIDReportKind
    public let reportID: UInt8
    public let usage: HIDUsage
    public let bitOffset: Int
    public let bitSize: Int
    public let logicalMin: Int
    public let logicalMax: Int
    public let physicalMin: Int
    public let physicalMax: Int
    public let unit: UInt32
    public let unitExponent: Int
    public let collections: [Int]

    public var isDecodable: Bool { (1...32).contains(bitSize) }

    public var millimetersPerPhysicalUnit: Double? {
        let centimetersPerUnit: Double
        switch unit {
        case 0x11: centimetersPerUnit = 1
        case 0x13: centimetersPerUnit = 2.54
        default: return nil
        }
        return centimetersPerUnit * 10 * pow(10, Double(unitExponent))
    }

    public var physicalLengthMM: Double? {
        guard let scale = millimetersPerPhysicalUnit, physicalMax > physicalMin else { return nil }
        return Double(physicalMax - physicalMin) * scale
    }
}

public struct HIDCollection: Equatable, Sendable {
    public let kind: HIDCollectionKind
    public let usage: HIDUsage
    public let parent: Int?
}

public enum HIDDescriptorError: Error, Equatable {
    case truncated(offset: Int)
    case unbalancedCollection(offset: Int)
    case unbalancedGlobalStack(offset: Int)
    case invalidFieldSize(offset: Int)
}

public struct HIDDescriptor: Equatable, Sendable {
    public private(set) var collections: [HIDCollection] = []
    public private(set) var fields: [HIDField] = []

    private static let maxReportBits = 65_536

    private struct Globals {
        var page: UInt16 = 0
        var logicalMin = 0
        var logicalMaxSigned = 0
        var logicalMaxUnsigned = 0
        var physicalMin = 0
        var physicalMax = 0
        var unit: UInt32 = 0
        var unitExponent = 0
        var reportSize = 0
        var reportCount = 0
        var reportID: UInt8 = 0

        var logicalMax: Int { logicalMin < 0 ? logicalMaxSigned : logicalMaxUnsigned }
    }

    private struct ReportKey: Hashable {
        let kind: HIDReportKind
        let id: UInt8
    }

    public init(bytes: [UInt8]) throws {
        var globals = Globals()
        var globalStack: [Globals] = []
        var usages: [HIDUsage] = []
        var usageMinimum: HIDUsage?
        var openCollections: [Int] = []
        var offsets: [ReportKey: Int] = [:]
        var index = 0

        while index < bytes.count {
            let start = index
            let prefix = bytes[index]
            index += 1

            if prefix == 0xFE {
                guard index < bytes.count else { throw HIDDescriptorError.truncated(offset: start) }
                index += 2 + Int(bytes[index])
                guard index <= bytes.count else { throw HIDDescriptorError.truncated(offset: start) }
                continue
            }

            let size = [0, 1, 2, 4][Int(prefix & 0x03)]
            guard index + size <= bytes.count else { throw HIDDescriptorError.truncated(offset: start) }
            var unsigned: UInt32 = 0
            for i in 0..<size {
                unsigned |= UInt32(bytes[index + i]) << UInt32(8 * i)
            }
            index += size
            let signed = Self.signExtend(unsigned, byteCount: size)

            func usage(from value: UInt32) -> HIDUsage {
                size == 4
                    ? HIDUsage(page: UInt16(value >> 16), id: UInt16(truncatingIfNeeded: value))
                    : HIDUsage(page: globals.page, id: UInt16(truncatingIfNeeded: value))
            }

            switch prefix & 0xFC {
            case 0x04: globals.page = UInt16(truncatingIfNeeded: unsigned)
            case 0x14: globals.logicalMin = signed
            case 0x24:
                globals.logicalMaxSigned = signed
                globals.logicalMaxUnsigned = Int(unsigned)
            case 0x34: globals.physicalMin = signed
            case 0x44: globals.physicalMax = signed
            case 0x54:
                let nibble = Int(unsigned & 0x0F)
                globals.unitExponent = nibble > 7 ? nibble - 16 : nibble
            case 0x64: globals.unit = unsigned
            case 0x74: globals.reportSize = Int(unsigned)
            case 0x84: globals.reportID = UInt8(truncatingIfNeeded: unsigned)
            case 0x94: globals.reportCount = Int(unsigned)
            case 0xA4: globalStack.append(globals)
            case 0xB4:
                guard let restored = globalStack.popLast() else {
                    throw HIDDescriptorError.unbalancedGlobalStack(offset: start)
                }
                globals = restored

            case 0x08: usages.append(usage(from: unsigned))
            case 0x18: usageMinimum = usage(from: unsigned)
            case 0x28:
                let maximum = usage(from: unsigned)
                if let minimum = usageMinimum, minimum.page == maximum.page, minimum.id <= maximum.id {
                    usages.append(contentsOf: (minimum.id...maximum.id).map { HIDUsage(page: minimum.page, id: $0) })
                }
                usageMinimum = nil

            case 0xA0:
                collections.append(HIDCollection(
                    kind: HIDCollectionKind(rawByte: UInt8(truncatingIfNeeded: unsigned)),
                    usage: usages.first ?? HIDUsage(page: globals.page, id: 0),
                    parent: openCollections.last
                ))
                openCollections.append(collections.count - 1)
                usages = []
                usageMinimum = nil

            case 0xC0:
                guard openCollections.popLast() != nil else {
                    throw HIDDescriptorError.unbalancedCollection(offset: start)
                }
                usages = []
                usageMinimum = nil

            case 0x80, 0x90, 0xB0:
                let kind: HIDReportKind = switch prefix & 0xFC {
                case 0x80: .input
                case 0x90: .output
                default: .feature
                }
                let key = ReportKey(kind: kind, id: globals.reportID)
                let offset = offsets[key] ?? (globals.reportID == 0 ? 0 : 8)
                guard globals.reportSize <= Self.maxReportBits,
                      globals.reportCount <= Self.maxReportBits,
                      offset + globals.reportSize * globals.reportCount <= Self.maxReportBits
                else { throw HIDDescriptorError.invalidFieldSize(offset: start) }

                let isConstant = unsigned & 0x01 != 0
                let isVariable = unsigned & 0x02 != 0
                if !isConstant, isVariable, let lastUsage = usages.last {
                    for element in 0..<globals.reportCount {
                        fields.append(HIDField(
                            kind: kind,
                            reportID: globals.reportID,
                            usage: element < usages.count ? usages[element] : lastUsage,
                            bitOffset: offset + element * globals.reportSize,
                            bitSize: globals.reportSize,
                            logicalMin: globals.logicalMin,
                            logicalMax: globals.logicalMax,
                            physicalMin: globals.physicalMin,
                            physicalMax: globals.physicalMax,
                            unit: globals.unit,
                            unitExponent: globals.unitExponent,
                            collections: openCollections
                        ))
                    }
                }
                offsets[key] = offset + globals.reportSize * globals.reportCount
                usages = []
                usageMinimum = nil

            default:
                break
            }
        }

        guard openCollections.isEmpty else {
            throw HIDDescriptorError.unbalancedCollection(offset: bytes.count)
        }
    }

    private static func signExtend(_ value: UInt32, byteCount: Int) -> Int {
        switch byteCount {
        case 1: Int(Int8(truncatingIfNeeded: value))
        case 2: Int(Int16(truncatingIfNeeded: value))
        case 4: Int(Int32(bitPattern: value))
        default: 0
        }
    }
}
