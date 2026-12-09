import CoreGraphics
import Foundation
import TouchCore

public struct TargetDisplay: Equatable, Sendable {
    public let id: CGDirectDisplayID
    public let geometry: DisplayGeometry
}

public enum DisplayLookup: Equatable, Sendable {
    case found(TargetDisplay)
    case missing
    case ambiguous(count: Int)

    public var target: TargetDisplay? {
        if case .found(let target) = self { target } else { nil }
    }
}

public enum DisplayLocator {
    public static func locate(fit: ContentFit) -> DisplayLookup {
        let matches = onlineDisplays().filter {
            CGDisplayVendorNumber($0) == M14tGen2.displayVendor && CGDisplayModelNumber($0) == M14tGen2.displayModel
        }
        guard let panel = matches.first else { return .missing }
        guard matches.count == 1 else { return .ambiguous(count: matches.count) }

        let master = CGDisplayMirrorsDisplay(panel)
        let source = master == kCGNullDirectDisplay ? panel : master
        let bounds = CGDisplayBounds(source)
        guard CGDisplayIsAsleep(panel) == 0, bounds.width > 0, bounds.height > 0 else { return .missing }

        let rotation = quarterTurns(forDegrees: CGDisplayRotation(panel))
        let glassAspect = M14tGen2.glassSizeMM.x / M14tGen2.glassSizeMM.y
        let mode = CGDisplayCopyDisplayMode(source)
        let scale = mode.map { Double($0.pixelWidth) / Double(max($0.width, 1)) } ?? 1

        return .found(TargetDisplay(
            id: source,
            geometry: DisplayGeometry(
                bounds: Rect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: bounds.height),
                rotation: rotation,
                contentRect: fit.contentRect(
                    glassAspect: rotation.swapsAxes ? 1 / glassAspect : glassAspect,
                    contentAspect: bounds.width / bounds.height
                ),
                pixelsPerPoint: max(scale, 1)
            )
        ))
    }

    static func quarterTurns(forDegrees degrees: Double) -> ClockwiseQuarterTurns {
        switch Int(degrees.rounded()) {
        case 90: .three
        case 180: .two
        case 270: .one
        default: .none
        }
    }

    private static func onlineDisplays() -> [CGDirectDisplayID] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 32)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }
}

public enum M14tGen2 {
    public static let usbVendor = 0x2D1F
    public static let usbProduct = 0x53D1
    public static let displayVendor: UInt32 = 0x30AE
    public static let displayModel: UInt32 = 0x63FD
    public static let glassSizeMM = Vec2(301.54, 188.46)
}
