import Foundation
import Testing
@testable import TouchCore

@Suite struct MappingTests {
    static let allBounds = [
        Rect(x: -1120, y: 0, width: 1120, height: 700),
        Rect(x: 1724, y: 419, width: 1120, height: 700),
        Rect(x: 300, y: -700, width: 1120, height: 700),
        Rect(x: 0, y: 1119, width: 2240, height: 1400),
        Rect(x: 0, y: 0, width: 840, height: 525),
        Rect(x: -700, y: -350, width: 700, height: 1120)
    ]
    static let turns: [ClockwiseQuarterTurns] = [.none, .one, .two, .three]
    static let points = [Vec2(0, 0), Vec2(1, 0), Vec2(0, 1), Vec2(1, 1), Vec2(0.5, 0.5), Vec2(0.13, 0.77)]

    private func expectClose(_ a: Vec2, _ b: Vec2, tolerance: Double = 1e-9) {
        #expect(a.distance(to: b) <= tolerance, "\(a) != \(b)")
    }

    @Test func mapsUserArrangement() {
        let mapper = CoordinateMapper(geometry: DisplayGeometry(bounds: Self.allBounds[0], pixelsPerPoint: 2))
        expectClose(mapper.screen(fromRawGlass: Vec2(0, 0)), Vec2(-1120, 0))
        expectClose(mapper.screen(fromRawGlass: Vec2(0.5, 0.5)), Vec2(-560, 350))
        expectClose(mapper.screen(fromRawGlass: Vec2(1, 1)), Vec2(-0.5, 699.5))
    }

    @Test(arguments: allBounds, turns)
    func neverLeavesDisplay(bounds: Rect, rotation: ClockwiseQuarterTurns) {
        for fit in [Rect.unit, Rect(x: 0.1, y: 0, width: 0.8, height: 1), Rect(x: 0, y: 0.05, width: 1, height: 0.9)] {
            let mapper = CoordinateMapper(geometry: DisplayGeometry(
                bounds: bounds, rotation: rotation, contentRect: fit, pixelsPerPoint: 2
            ))
            for raw in Self.points + [Vec2(-0.2, 1.3), Vec2(1.2, -0.4)] {
                let p = mapper.screen(fromRawGlass: raw)
                #expect(p.x >= bounds.minX && p.x < bounds.maxX)
                #expect(p.y >= bounds.minY && p.y < bounds.maxY)
            }
        }
    }

    @Test(arguments: turns)
    func roundTripsThroughGlass(rotation: ClockwiseQuarterTurns) {
        let mapper = CoordinateMapper(geometry: DisplayGeometry(
            bounds: Self.allBounds[0], rotation: rotation, contentRect: Rect(x: 0.1, y: 0, width: 0.8, height: 1)
        ))
        for content in Self.points {
            expectClose(mapper.content(fromRawGlass: mapper.calibratedGlass(fromContent: content)), content)
        }
    }

    @Test func clockwiseTurnPutsContentTopLeftAtGlassTopRight() {
        expectClose(ClockwiseQuarterTurns.one.glass(fromContentAxes: Vec2(0, 0)), Vec2(1, 0))
        expectClose(ClockwiseQuarterTurns.one.glass(fromContentAxes: Vec2(1, 0)), Vec2(1, 1))
        expectClose(ClockwiseQuarterTurns.three.glass(fromContentAxes: Vec2(0, 0)), Vec2(0, 1))
    }

    @Test func calibrationSurvivesResolutionAndArrangementChanges() {
        let calibration = AffineTransform2D(a: 1.01, b: 0.002, c: -0.004, d: -0.001, e: 0.99, f: 0.006)
        let target = Vec2(0.3, 0.6)
        let raw = calibration.inverted!.apply(target)
        for bounds in Self.allBounds {
            let mapper = CoordinateMapper(calibration: calibration, geometry: DisplayGeometry(bounds: bounds))
            expectClose(mapper.screen(fromRawGlass: raw), bounds.point(atNormalized: target), tolerance: 1e-6)
        }
    }

    @Test func computesContentRectangles() {
        #expect(ContentFit.stretch.contentRect(glassAspect: 1.6, contentAspect: 4.0 / 3) == .unit)
        #expect(ContentFit.letterbox.contentRect(glassAspect: 1.6, contentAspect: 1.6) == .unit)
        let wide = ContentFit.letterbox.contentRect(glassAspect: 1.6, contentAspect: 16.0 / 9)
        #expect(wide.width == 1 && abs(wide.height - 0.9) < 1e-9 && abs(wide.minY - 0.05) < 1e-9)
        let narrow = ContentFit.letterbox.contentRect(glassAspect: 1.6, contentAspect: 4.0 / 3)
        #expect(narrow.height == 1 && abs(narrow.width - 5.0 / 6) < 1e-9)
    }
}

@Suite struct CalibrationTests {
    static let glass = Vec2(301.54, 188.46)
    static let targets = [0.08, 0.5, 0.92].flatMap { y in [0.08, 0.5, 0.92].map { Vec2($0, y) } }
    static let truth = AffineTransform2D(a: 1.012, b: 0.004, c: -0.007, d: -0.003, e: 0.985, f: 0.009)

    private func samples(noiseMM: Double) -> [CalibrationSample] {
        Self.targets.enumerated().map { index, target in
            let angle = Double(index) * 2.4
            let noise = Vec2(cos(angle) * noiseMM / Self.glass.x, sin(angle) * noiseMM / Self.glass.y)
            return CalibrationSample(measured: Self.truth.inverted!.apply(target) + noise, target: target)
        }
    }

    @Test func recoversExactTransform() throws {
        let fit = try #require(CalibrationFit(samples: samples(noiseMM: 0), glassSizeMM: Self.glass))
        #expect(fit.maxResidualMM < 1e-6)
        for p in Self.targets {
            #expect(fit.transform.apply(p).distance(to: Self.truth.apply(p)) < 1e-9)
        }
    }

    @Test func toleratesMeasurementNoise() throws {
        let fit = try #require(CalibrationFit(samples: samples(noiseMM: 0.3), glassSizeMM: Self.glass))
        #expect(fit.maxResidualMM < 0.5)
        #expect(fit.isAcceptable)
    }

    @Test func flagsOutlier() throws {
        var data = samples(noiseMM: 0)
        data[4].measured.x += 8 / Self.glass.x
        let fit = try #require(CalibrationFit(samples: data, glassSizeMM: Self.glass))
        #expect(!fit.isAcceptable)
        #expect(fit.residualsMM.firstIndex(of: fit.maxResidualMM) == 4)
    }

    @Test func rejectsDegenerateSamples() {
        let line = [0.1, 0.4, 0.6, 0.9].map { CalibrationSample(measured: Vec2($0, $0), target: Vec2($0, $0)) }
        let same = Array(repeating: CalibrationSample(measured: Vec2(0.5, 0.5), target: Vec2(0.5, 0.5)), count: 9)
        #expect(CalibrationFit(samples: line, glassSizeMM: Self.glass) == nil)
        #expect(CalibrationFit(samples: same, glassSizeMM: Self.glass) == nil)
        #expect(CalibrationFit(samples: Array(line.prefix(2)), glassSizeMM: Self.glass) == nil)
    }
}
