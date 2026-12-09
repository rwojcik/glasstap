import Foundation

public enum ClockwiseQuarterTurns: Int, Sendable, Codable {
    case none = 0
    case one = 1
    case two = 2
    case three = 3

    public func contentAxes(fromGlass p: Vec2) -> Vec2 {
        switch self {
        case .none: p
        case .one: Vec2(p.y, 1 - p.x)
        case .two: Vec2(1 - p.x, 1 - p.y)
        case .three: Vec2(1 - p.y, p.x)
        }
    }

    public func glass(fromContentAxes p: Vec2) -> Vec2 {
        switch self {
        case .none: p
        case .one: Vec2(1 - p.y, p.x)
        case .two: Vec2(1 - p.x, 1 - p.y)
        case .three: Vec2(p.y, 1 - p.x)
        }
    }

    public var swapsAxes: Bool { self == .one || self == .three }
}

public enum ContentFit: String, Sendable, Codable {
    case stretch
    case letterbox

    public func contentRect(glassAspect: Double, contentAspect: Double) -> Rect {
        guard self == .letterbox, glassAspect > 0, contentAspect > 0 else { return .unit }
        let ratio = contentAspect / glassAspect
        if abs(ratio - 1) < 0.01 { return .unit }
        let width = min(1, ratio)
        let height = min(1, 1 / ratio)
        return Rect(x: (1 - width) / 2, y: (1 - height) / 2, width: width, height: height)
    }
}

public struct DisplayGeometry: Equatable, Sendable {
    public var bounds: Rect
    public var rotation: ClockwiseQuarterTurns
    public var contentRect: Rect
    public var pixelsPerPoint: Double

    public init(
        bounds: Rect,
        rotation: ClockwiseQuarterTurns = .none,
        contentRect: Rect = .unit,
        pixelsPerPoint: Double = 1
    ) {
        self.bounds = bounds
        self.rotation = rotation
        self.contentRect = contentRect
        self.pixelsPerPoint = pixelsPerPoint
    }
}

public struct CoordinateMapper: Equatable, Sendable {
    public var calibration: AffineTransform2D
    public var geometry: DisplayGeometry

    public init(calibration: AffineTransform2D = .identity, geometry: DisplayGeometry) {
        self.calibration = calibration
        self.geometry = geometry
    }

    public func content(fromRawGlass raw: Vec2) -> Vec2 {
        let rotated = geometry.rotation.contentAxes(fromGlass: calibration.apply(raw))
        return clamp(geometry.contentRect.normalized(rotated), to: .unit)
    }

    public func screen(fromRawGlass raw: Vec2) -> Vec2 {
        let bounds = geometry.bounds
        let point = bounds.point(atNormalized: content(fromRawGlass: raw))
        let pixel = 1 / geometry.pixelsPerPoint
        return Vec2(
            clamp(point.x, bounds.minX, bounds.maxX - pixel),
            clamp(point.y, bounds.minY, bounds.maxY - pixel)
        )
    }

    public func calibratedGlass(fromContent content: Vec2) -> Vec2 {
        geometry.rotation.glass(fromContentAxes: geometry.contentRect.point(atNormalized: content))
    }
}
