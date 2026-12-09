import Foundation

public struct Vec2: Equatable, Hashable, Sendable, Codable, CustomStringConvertible {
    public var x: Double
    public var y: Double

    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }

    public static let zero = Vec2(0, 0)

    public static func + (a: Vec2, b: Vec2) -> Vec2 { Vec2(a.x + b.x, a.y + b.y) }
    public static func - (a: Vec2, b: Vec2) -> Vec2 { Vec2(a.x - b.x, a.y - b.y) }
    public static func * (a: Vec2, s: Double) -> Vec2 { Vec2(a.x * s, a.y * s) }
    public static func / (a: Vec2, s: Double) -> Vec2 { Vec2(a.x / s, a.y / s) }

    public func scaled(by size: Vec2) -> Vec2 { Vec2(x * size.x, y * size.y) }
    public var length: Double { (x * x + y * y).squareRoot() }
    public func distance(to other: Vec2) -> Double { (self - other).length }

    public var description: String { "(\(x), \(y))" }
}

public struct Rect: Equatable, Hashable, Sendable {
    public var origin: Vec2
    public var size: Vec2

    public init(x: Double, y: Double, width: Double, height: Double) {
        origin = Vec2(x, y)
        size = Vec2(width, height)
    }

    public static let unit = Rect(x: 0, y: 0, width: 1, height: 1)

    public var minX: Double { origin.x }
    public var minY: Double { origin.y }
    public var maxX: Double { origin.x + size.x }
    public var maxY: Double { origin.y + size.y }
    public var width: Double { size.x }
    public var height: Double { size.y }

    public func point(atNormalized p: Vec2) -> Vec2 { origin + p.scaled(by: size) }
    public func normalized(_ p: Vec2) -> Vec2 { Vec2((p.x - minX) / width, (p.y - minY) / height) }
}

public struct AffineTransform2D: Equatable, Sendable, Codable {
    public var a: Double
    public var b: Double
    public var c: Double
    public var d: Double
    public var e: Double
    public var f: Double

    public init(a: Double, b: Double, c: Double, d: Double, e: Double, f: Double) {
        self.a = a
        self.b = b
        self.c = c
        self.d = d
        self.e = e
        self.f = f
    }

    public static let identity = AffineTransform2D(a: 1, b: 0, c: 0, d: 0, e: 1, f: 0)

    public func apply(_ p: Vec2) -> Vec2 {
        Vec2(a * p.x + b * p.y + c, d * p.x + e * p.y + f)
    }

    public var determinant: Double { a * e - b * d }

    public var inverted: AffineTransform2D? {
        let det = determinant
        guard abs(det) > 1e-12 else { return nil }
        let ia = e / det
        let ib = -b / det
        let id = -d / det
        let ie = a / det
        return AffineTransform2D(a: ia, b: ib, c: -(ia * c + ib * f), d: id, e: ie, f: -(id * c + ie * f))
    }
}

public func clamp(_ value: Double, _ lower: Double, _ upper: Double) -> Double {
    min(max(value, lower), upper)
}

public func clamp(_ p: Vec2, to rect: Rect) -> Vec2 {
    Vec2(clamp(p.x, rect.minX, rect.maxX), clamp(p.y, rect.minY, rect.maxY))
}

extension Collection {
    func mean(_ value: (Element) -> Vec2) -> Vec2 {
        reduce(.zero) { $0 + value($1) } / Double(count)
    }
}
