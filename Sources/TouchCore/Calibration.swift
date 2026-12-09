import Foundation

public struct CalibrationSample: Equatable, Sendable, Codable {
    public var measuredX: Double
    public var measuredY: Double
    public var targetX: Double
    public var targetY: Double

    public init(measured: Vec2, target: Vec2) {
        measuredX = measured.x
        measuredY = measured.y
        targetX = target.x
        targetY = target.y
    }

    public var measured: Vec2 { Vec2(measuredX, measuredY) }
    public var target: Vec2 { Vec2(targetX, targetY) }
}

public struct CalibrationFit: Equatable, Sendable {
    public static let maximumAcceptedResidualMM = 1.5
    public static let meanAcceptedResidualMM = 0.7

    public let transform: AffineTransform2D
    public let residualsMM: [Double]

    public var maxResidualMM: Double { residualsMM.max() ?? 0 }
    public var meanResidualMM: Double { residualsMM.reduce(0, +) / Double(residualsMM.count) }
    public var isAcceptable: Bool {
        maxResidualMM <= Self.maximumAcceptedResidualMM && meanResidualMM <= Self.meanAcceptedResidualMM
    }

    public init?(samples: [CalibrationSample], glassSizeMM: Vec2) {
        guard samples.count >= 3 else { return nil }
        let count = Double(samples.count)
        let measuredMean = samples.map(\.measured).reduce(.zero, +) / count
        let targetMean = samples.map(\.target).reduce(.zero, +) / count

        var xx = 0.0, xy = 0.0, yy = 0.0
        var xu = 0.0, yu = 0.0, xv = 0.0, yv = 0.0
        for sample in samples {
            let m = sample.measured - measuredMean
            let t = sample.target - targetMean
            xx += m.x * m.x
            xy += m.x * m.y
            yy += m.y * m.y
            xu += m.x * t.x
            yu += m.y * t.x
            xv += m.x * t.y
            yv += m.y * t.y
        }

        let trace = xx + yy
        let determinant = xx * yy - xy * xy
        guard trace / count > 1e-3, determinant > 1e-4 * trace * trace else { return nil }

        let a = (xu * yy - yu * xy) / determinant
        let b = (yu * xx - xu * xy) / determinant
        let d = (xv * yy - yv * xy) / determinant
        let e = (yv * xx - xv * xy) / determinant
        let fitted = AffineTransform2D(
            a: a,
            b: b,
            c: targetMean.x - a * measuredMean.x - b * measuredMean.y,
            d: d,
            e: e,
            f: targetMean.y - d * measuredMean.x - e * measuredMean.y
        )
        guard fitted.inverted != nil else { return nil }

        transform = fitted
        residualsMM = samples.map { (fitted.apply($0.measured) - $0.target).scaled(by: glassSizeMM).length }
    }
}
