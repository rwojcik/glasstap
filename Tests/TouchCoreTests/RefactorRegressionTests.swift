import Foundation
import Testing
@testable import TouchCore

@Suite struct RefactorRegressionTests {
    private func sample(_ id: Int, _ phase: ContactPhase, _ x: Double, _ y: Double = 10) -> TouchSample {
        TouchSample(id: id, phase: phase, mm: Vec2(x, y), screen: Vec2(x, y) * 4)
    }

    private func scrollingWithTwoFingers() -> GestureEngine {
        var engine = GestureEngine()
        _ = engine.process([sample(1, .began, 10), sample(2, .began, 30)], at: 0)
        var actions: [GestureAction] = []
        for step in 1...20 {
            let dy = Double(step)
            actions += engine.process([sample(1, .moved, 10, 10 + dy), sample(2, .moved, 30, 10 + dy)], at: Double(step) * 0.008)
        }
        #expect(actions.contains { if case .scroll(_, _, .began) = $0 { true } else { false } })
        return engine
    }

    @Test func cancelledAndMovedInOneBatchCancelsScrollOnce() {
        var engine = scrollingWithTwoFingers()
        let actions = engine.process([sample(1, .cancelled, 10, 30), sample(2, .moved, 30, 40)], at: 0.2)
        #expect(actions.count == 1)
        guard case .scroll(_, .zero, .cancelled) = actions.first else { Issue.record("expected scroll cancel, got \(actions)"); return }
        #expect(engine.process([sample(2, .moved, 30, 60)], at: 0.21).isEmpty)
        #expect(engine.process([sample(2, .ended, 30, 60)], at: 0.22).isEmpty)
        #expect(engine.process([sample(3, .began, 50)], at: 1).isEmpty)
        #expect(engine.process([sample(3, .ended, 50)], at: 1.05) == [.click(at: Vec2(200, 40), button: .left, count: 1)])
    }

    @Test func cancelledAndEndedInOneBatchReturnsToIdle() {
        var engine = scrollingWithTwoFingers()
        let actions = engine.process([sample(1, .cancelled, 10, 30), sample(2, .ended, 30, 30)], at: 0.2)
        #expect(actions.count == 1)
        guard case .scroll(_, .zero, .cancelled) = actions.first else { Issue.record("expected scroll cancel, got \(actions)"); return }
        #expect(engine.process([sample(3, .began, 50)], at: 1).isEmpty)
        #expect(engine.process([sample(3, .ended, 50)], at: 1.05) == [.click(at: Vec2(200, 40), button: .left, count: 1)])
    }

    @Test func unknownCancelledSampleDoesNotInterrupt() {
        var engine = GestureEngine()
        _ = engine.process([sample(1, .began, 10)], at: 0)
        #expect(engine.process([sample(9, .cancelled, 50)], at: 0.02).isEmpty)
        #expect(engine.process([sample(1, .ended, 10)], at: 0.05) == [.click(at: Vec2(40, 40), button: .left, count: 1)])
    }

    @Test func expiredDragAndNewTouchInOneReportReleaseThenTap() throws {
        var pipeline = TouchPipeline(layout: try Fixtures.layout(), fallbackGlassSizeMM: Vec2(301.54, 188.46))
        _ = pipeline.setGeometry(PipelineTests.geometry)
        var actions: [GestureAction] = []
        for frame in 0...80 {
            let x = 15077 + max(0, frame - 65) * 100
            let report = Fixtures.report(count: 1, scanTime: frame * 80, fingers: [.init(id: 1, x: x, y: 9423)])
            actions += pipeline.process(report: report, at: Double(frame) * 0.008)
        }
        #expect(actions.filter { $0.isButtonDown }.count == 1)

        let later = 80 * 0.008 + 0.3
        let mixed = pipeline.process(
            report: Fixtures.report(count: 1, scanTime: 9000, fingers: [.init(id: 2, x: 15077, y: 9423)]), at: later
        )
        #expect(mixed.filter { $0.isButtonUp }.count == 1)
        #expect(mixed.count == 1)
        let lift = pipeline.process(
            report: Fixtures.report(count: 1, scanTime: 9080, fingers: [.init(id: 2, x: 15077, y: 9423, flags: 0x04)]),
            at: later + 0.05
        )
        #expect(lift.count == 1)
        guard case .click(_, .left, 1) = lift.first else { Issue.record("expected a left click, got \(lift)"); return }
    }

    @Test func contactTimeoutDefaultsTo150ms() throws {
        var pipeline = TouchPipeline(layout: try Fixtures.layout(), fallbackGlassSizeMM: Vec2(301.54, 188.46))
        _ = pipeline.setGeometry(PipelineTests.geometry)
        _ = pipeline.process(report: Fixtures.report(count: 1, fingers: [.init(id: 1, x: 15077, y: 9423)]), at: 0)
        _ = pipeline.tick(at: 0.14)
        #expect(pipeline.needsTicks)
        _ = pipeline.tick(at: 0.16)
        #expect(!pipeline.needsTicks)
    }

    @Test func assemblesFrameSpreadOverThreeReports() {
        func slots(_ ids: [Int]) -> [RawContact] {
            ids.map { RawContact(id: $0, isTouching: true, glass: Vec2(0.5, 0.5)) }
        }
        var assembler = FrameAssembler()
        #expect(assembler.add(DecodedReport(contactCount: 12, scanTime: 3, slots: slots([1, 2, 3, 4, 5]))) == nil)
        #expect(assembler.add(DecodedReport(contactCount: 0, scanTime: 3, slots: slots([6, 7, 8, 9, 10]))) == nil)
        let frame = assembler.add(DecodedReport(contactCount: 0, scanTime: 3, slots: slots([11, 12, 13, 14, 15])))
        #expect(frame?.map(\.id) == Array(1...12))
        #expect(assembler.add(DecodedReport(contactCount: 0, scanTime: 3, slots: slots([1]))) == nil)
    }

    @Test func clampsOutsideGlassToLastPixel() {
        let bounds = Rect(x: -1120, y: 0, width: 1120, height: 700)
        for pixelsPerPoint in [1.0, 2.0] {
            let mapper = CoordinateMapper(geometry: DisplayGeometry(bounds: bounds, pixelsPerPoint: pixelsPerPoint))
            let pixel = 1 / pixelsPerPoint
            #expect(mapper.screen(fromRawGlass: Vec2(-0.3, -0.3)) == Vec2(-1120, 0))
            #expect(mapper.screen(fromRawGlass: Vec2(1.3, 1.3)) == Vec2(-pixel, 700 - pixel))
            #expect(mapper.screen(fromRawGlass: Vec2(1.3, -0.3)) == Vec2(-pixel, 0))
        }
    }

    @Test func calibrationSampleRoundTripsThroughCodable() throws {
        let sample = CalibrationSample(measured: Vec2(0.125, 0.75), target: Vec2(0.1, 0.8))
        let decoded = try JSONDecoder().decode(CalibrationSample.self, from: JSONEncoder().encode(sample))
        #expect(decoded == sample)
        #expect(decoded.measured == Vec2(0.125, 0.75))
        #expect(decoded.target == Vec2(0.1, 0.8))
    }

    @Test func meanOfVectors() {
        #expect([Vec2(0, 0), Vec2(2, 4), Vec2(4, 2)].mean { $0 } == Vec2(2, 2))
        #expect([(1, Vec2(1, 3))].mean(\.1) == Vec2(1, 3))
    }

    @Test func onlyOneToThirtyTwoBitFieldsAreDecodable() {
        func field(bits: Int) -> HIDField {
            HIDField(
                kind: .input, reportID: 0, usage: .x, bitOffset: 0, bitSize: bits,
                logicalMin: 0, logicalMax: 1, physicalMin: 0, physicalMax: 0,
                unit: 0, unitExponent: 0, collections: []
            )
        }
        #expect([0, 1, 16, 32, 33, 64].map { field(bits: $0).isDecodable } == [false, true, true, true, false, false])
    }
}
