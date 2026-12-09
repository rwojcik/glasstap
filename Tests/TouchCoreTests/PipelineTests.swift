import Testing
@testable import TouchCore

@Suite struct PipelineTests {
    static let bounds = Rect(x: -1120, y: 0, width: 1120, height: 700)
    static let geometry = DisplayGeometry(bounds: bounds, pixelsPerPoint: 2)

    private func makePipeline() throws -> TouchPipeline {
        var pipeline = TouchPipeline(layout: try Fixtures.layout(), fallbackGlassSizeMM: Vec2(301.54, 188.46))
        _ = pipeline.setGeometry(Self.geometry)
        return pipeline
    }

    private func startDrag(_ pipeline: inout TouchPipeline) -> [GestureAction] {
        var actions: [GestureAction] = []
        for frame in 0...80 {
            let x = 15077 + max(0, frame - 65) * 100
            let report = Fixtures.report(count: 1, scanTime: frame * 80, fingers: [.init(id: 1, x: x, y: 9423)])
            actions += pipeline.process(report: report, at: Double(frame) * 0.008)
        }
        return actions
    }

    private func isButtonUp(_ action: GestureAction) -> Bool {
        if case .buttonUp = action { true } else { false }
    }

    @Test func tapInGlassCentreClicksDisplayCentre() throws {
        var pipeline = try makePipeline()
        var actions = pipeline.process(report: Fixtures.report(count: 1, fingers: [.init(id: 1, x: 15077, y: 9423)]), at: 0)
        actions += pipeline.process(
            report: Fixtures.report(count: 1, fingers: [.init(id: 1, x: 15077, y: 9423, flags: 0x04)]), at: 0.05
        )
        #expect(actions == [.click(at: Vec2(-560, 350), button: .left, count: 1)])
    }

    @Test func replaysRecordingWithBalancedGesturesInsideDisplay() throws {
        var pipeline = try makePipeline()
        var actions: [GestureAction] = []
        var now = 0.0
        for report in try Fixtures.recordedReports() {
            actions += pipeline.tick(at: report.time)
            actions += pipeline.process(report: report.bytes, at: report.time)
            now = report.time
        }
        actions += pipeline.tick(at: now + 1)
        actions += pipeline.endSession()
        let leftClicks = actions.filter { if case .click(_, .left, _) = $0 { true } else { false } }
        let scrollStarts = actions.filter { if case .scroll(_, _, .began) = $0 { true } else { false } }
        #expect(leftClicks.count == 6)
        #expect(scrollStarts.count == 2)
        #expect(!actions.contains { if case .click(_, .right, _) = $0 { true } else { false } })

        var openScrolls = 0
        var openButtons = 0
        for action in actions {
            switch action {
            case .click(let p, _, _), .drag(let p):
                #expect(p.x >= Self.bounds.minX && p.x < Self.bounds.maxX && p.y >= Self.bounds.minY && p.y < Self.bounds.maxY)
            case .buttonDown: openButtons += 1
            case .buttonUp: openButtons -= 1
            case .scroll(_, _, .began): openScrolls += 1
            case .scroll(_, _, .ended), .scroll(_, _, .cancelled): openScrolls -= 1
            default: break
            }
            #expect((0...1).contains(openScrolls) && (0...1).contains(openButtons))
        }
        #expect(openScrolls == 0)
        #expect(openButtons == 0)
    }

    @Test func unpluggingDuringDragReleasesButtonAndSessionRecovers() throws {
        var pipeline = try makePipeline()
        #expect(startDrag(&pipeline).contains { if case .buttonDown = $0 { true } else { false } })
        #expect(pipeline.endSession().filter(isButtonUp).count == 1)
        #expect(pipeline.endSession().isEmpty)
        #expect(startDrag(&pipeline).contains { if case .buttonDown = $0 { true } else { false } })
    }

    @Test func silenceDuringDragReleasesButton() throws {
        var pipeline = try makePipeline()
        _ = startDrag(&pipeline)
        #expect(pipeline.needsTicks)
        #expect(pipeline.tick(at: 80 * 0.008 + 0.2).filter(isButtonUp).count == 1)
        #expect(!pipeline.needsTicks)
    }

    @Test func geometryChangeCancelsGestureAndMissingDisplaySuspends() throws {
        var pipeline = try makePipeline()
        _ = startDrag(&pipeline)
        #expect(pipeline.setGeometry(Self.geometry).isEmpty)
        #expect(pipeline.setGeometry(nil).filter(isButtonUp).count == 1)
        #expect(pipeline.isSuspended)
        #expect(startDrag(&pipeline).isEmpty)
    }
}
