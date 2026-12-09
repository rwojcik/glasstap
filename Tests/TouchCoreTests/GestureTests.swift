import Testing
@testable import TouchCore

private struct Hand {
    var engine: GestureEngine
    var time = 0.0
    var fingers: [Int: Vec2] = [:]

    static let pointsPerMM = 4.0

    init(_ configure: (inout GestureSettings) -> Void = { _ in }) {
        var settings = GestureSettings()
        configure(&settings)
        engine = GestureEngine(settings: settings)
    }

    static func screen(_ mm: Vec2) -> Vec2 { mm * pointsPerMM }

    private func sample(_ id: Int, _ phase: ContactPhase) -> TouchSample {
        TouchSample(id: id, phase: phase, mm: fingers[id]!, screen: Self.screen(fingers[id]!))
    }

    mutating func down(_ id: Int = 1, _ x: Double, _ y: Double) -> [GestureAction] {
        fingers[id] = Vec2(x, y)
        return engine.process([sample(id, .began)], at: time)
    }

    mutating func up(_ ids: Int...) -> [GestureAction] {
        let samples = ids.map { sample($0, .ended) }
        ids.forEach { fingers[$0] = nil }
        return engine.process(samples, at: time)
    }

    mutating func cancel(_ id: Int = 1) -> [GestureAction] {
        let samples = [sample(id, .cancelled)]
        fingers[id] = nil
        return engine.process(samples, at: time)
    }

    mutating func hold(_ duration: Double) -> [GestureAction] {
        move(by: [:], duration: duration)
    }

    mutating func move(by offsets: [Int: Vec2], duration: Double) -> [GestureAction] {
        let steps = max(1, Int((duration / 0.008).rounded()))
        var actions: [GestureAction] = []
        for _ in 0..<steps {
            time += duration / Double(steps)
            for (id, offset) in offsets { fingers[id] = fingers[id]! + offset / Double(steps) }
            actions += engine.process(fingers.keys.sorted().map { sample($0, .moved) }, at: time)
        }
        return actions
    }

    mutating func tap(_ x: Double, _ y: Double) -> [GestureAction] {
        var actions = down(1, x, y)
        actions += hold(0.06)
        actions += up(1)
        return actions
    }
}

private func scrolls(_ actions: [GestureAction]) -> [(translation: Vec2, phase: GesturePhase)] {
    actions.compactMap { if case .scroll(_, let translation, let phase) = $0 { (translation, phase) } else { nil } }
}

private func momentumSteps(_ actions: [GestureAction]) -> [(translation: Vec2, phase: GesturePhase)] {
    actions.compactMap { if case .momentum(let translation, let phase) = $0 { (translation, phase) } else { nil } }
}

@Suite struct GestureTests {
    @Test func tapClicksAtTouchDownPoint() {
        var hand = Hand()
        #expect(hand.tap(10, 20) == [.click(at: Vec2(40, 80), button: .left, count: 1)])
    }

    @Test func jitterDoesNotBreakTap() {
        var hand = Hand()
        var actions = hand.down(1, 10, 10)
        for i in 0..<10 { actions += hand.move(by: [1: Vec2(i.isMultiple(of: 2) ? 2 : -2, 0)], duration: 0.008) }
        actions += hand.up(1)
        #expect(actions == [.click(at: Vec2(40, 40), button: .left, count: 1)])
    }

    @Test func countsConsecutiveTaps() {
        var hand = Hand()
        var actions: [GestureAction] = []
        for offset in [0.0, 2, -2] {
            actions += hand.tap(10 + offset, 10)
            hand.time += 0.1
        }
        #expect(actions.map { if case .click(_, _, let count) = $0 { count } else { 0 } } == [1, 2, 3])
    }

    @Test(arguments: [(Vec2(20, 10), 0.1), (Vec2(0, 10), 0.1), (Vec2(10, 10), 0.8)])
    func distantOrLateTapStartsOver(position: Vec2, pause: Double) {
        var hand = Hand()
        _ = hand.tap(10, 10)
        hand.time += pause
        #expect(hand.tap(position.x, position.y) == [
            .click(at: Hand.screen(position), button: .left, count: 1)
        ])
    }

    @Test func holdAndReleaseIsSecondaryClick() {
        var hand = Hand()
        var actions = hand.down(1, 10, 10)
        actions += hand.hold(0.8)
        actions += hand.up(1)
        #expect(actions == [.click(at: Vec2(40, 40), button: .right, count: 1)])
    }

    @Test func holdThenMoveDrags() {
        var hand = Hand()
        var actions = hand.down(1, 10, 10)
        actions += hand.hold(0.5)
        actions += hand.move(by: [1: Vec2(20, 0)], duration: 0.2)
        actions += hand.up(1)
        #expect(actions.first == .buttonDown(at: Vec2(40, 40)))
        guard case .buttonUp(let end) = actions.last else { Issue.record("missing buttonUp"); return }
        #expect(end.distance(to: Vec2(120, 40)) < 1e-6)
        #expect(actions.filter { if case .buttonUp = $0 { true } else { false } }.count == 1)
        #expect(scrolls(actions).isEmpty)
    }

    @Test func slowMoveScrollsInsteadOfDragging() {
        var hand = Hand()
        var actions = hand.down(1, 10, 10)
        actions += hand.move(by: [1: Vec2(0, 10)], duration: 2)
        actions += hand.up(1)
        #expect(scrolls(actions).first?.phase == .began)
        #expect(scrolls(actions).last?.phase == .ended)
        #expect(!actions.contains { if case .buttonDown = $0 { true } else { false } })
    }

    @Test func flickScrollsWithMomentumThatStops() {
        var hand = Hand()
        var actions = hand.down(1, 10, 10)
        actions += hand.move(by: [1: Vec2(0, 40)], duration: 0.12)
        actions += hand.up(1)
        #expect(scrolls(actions).map(\.phase).filter { $0 == .began }.count == 1)
        #expect(scrolls(actions).allSatisfy { $0.translation.y >= 0 })
        #expect(hand.engine.needsTicks)

        var steps: [GestureAction] = []
        var ticks = 0
        while hand.engine.needsTicks, ticks < 2000 {
            hand.time += 0.008
            steps += hand.engine.tick(at: hand.time)
            ticks += 1
        }
        let momentum = momentumSteps(steps)
        #expect(momentum.first?.phase == .began)
        #expect(momentum.last?.phase == .ended)
        #expect(momentum.dropLast().allSatisfy { $0.translation.y > 0 })
        #expect(ticks < 400)
    }

    @Test func pausingBeforeLiftSuppressesMomentum() {
        var hand = Hand()
        _ = hand.down(1, 10, 10)
        _ = hand.move(by: [1: Vec2(0, 40)], duration: 0.12)
        _ = hand.hold(0.2)
        _ = hand.up(1)
        #expect(!hand.engine.needsTicks)
    }

    @Test func touchStopsMomentumWithoutClicking() {
        var hand = Hand()
        _ = hand.down(1, 10, 10)
        _ = hand.move(by: [1: Vec2(0, 40)], duration: 0.12)
        _ = hand.up(1)
        hand.time += 0.008
        _ = hand.engine.tick(at: hand.time)
        let actions = hand.tap(10, 10)
        #expect(actions == [.momentum(translation: .zero, phase: .ended)])
    }

    @Test func dragSettingReplacesScroll() {
        var hand = Hand { $0.singleFingerMove = .drag }
        _ = hand.down(1, 10, 10)
        #expect(hand.move(by: [1: Vec2(10, 0)], duration: 0.1).first == .buttonDown(at: Vec2(40, 40)))
    }

    @Test func twoFingerTapIsSecondaryClickAtFirstFinger() {
        var hand = Hand()
        var actions = hand.down(1, 10, 10)
        hand.time += 0.02
        actions += hand.down(2, 30, 10)
        actions += hand.hold(0.05)
        actions += hand.up(2)
        hand.time += 0.01
        actions += hand.up(1)
        #expect(actions == [.click(at: Vec2(40, 40), button: .right, count: 1)])
    }

    @Test func twoFingerMoveScrollsWithoutJumpWhenOneLifts() {
        var hand = Hand()
        _ = hand.down(1, 10, 10)
        _ = hand.down(2, 60, 10)
        var actions = hand.move(by: [1: Vec2(0, 20), 2: Vec2(0, 20)], duration: 0.2)
        actions += hand.up(2)
        actions += hand.move(by: [1: Vec2(0, 5)], duration: 0.05)
        actions += hand.up(1)
        #expect(scrolls(actions).map(\.phase).filter { $0 == .ended }.count == 1)
        #expect(scrolls(actions).allSatisfy { $0.translation.length < 10 })
    }

    @Test func pinchIsOptIn() {
        for enabled in [false, true] {
            var hand = Hand { $0.isPinchEnabled = enabled }
            _ = hand.down(1, 40, 10)
            _ = hand.down(2, 60, 10)
            var actions = hand.move(by: [1: Vec2(-20, 0), 2: Vec2(20, 0)], duration: 0.2)
            actions += hand.up(1, 2)
            let scale = actions.reduce(1.0) { if case .magnify(_, let delta, _) = $1 { $0 * (1 + delta) } else { $0 } }
            #expect(enabled ? scale > 1.5 : actions.isEmpty)
        }
    }

    @Test func thirdFingerReleasesDragAndBlocksUntilAllLift() {
        var hand = Hand()
        _ = hand.down(1, 10, 10)
        _ = hand.hold(0.5)
        _ = hand.move(by: [1: Vec2(10, 0)], duration: 0.1)
        _ = hand.down(2, 50, 50)
        let actions = hand.down(3, 70, 50)
        #expect(actions.count == 1)
        guard case .buttonUp = actions.first else { Issue.record("missing buttonUp"); return }
        #expect(hand.move(by: [1: Vec2(10, 0)], duration: 0.1).isEmpty)
        #expect(hand.up(1, 2, 3).isEmpty)
        #expect(hand.tap(10, 10).count == 1)
    }

    @Test func cancellationNeverClicks() {
        var hand = Hand()
        _ = hand.down(1, 10, 10)
        #expect(hand.cancel().isEmpty)
        #expect(hand.tap(10, 10).count == 1)
    }

    @Test func resetReleasesEverythingOnce() {
        var hand = Hand()
        _ = hand.down(1, 10, 10)
        _ = hand.hold(0.5)
        _ = hand.move(by: [1: Vec2(10, 0)], duration: 0.1)
        #expect(hand.engine.reset().count == 1)
        #expect(hand.engine.reset().isEmpty)
        #expect(hand.move(by: [1: Vec2(10, 0)], duration: 0.1).isEmpty)
        #expect(hand.up(1).isEmpty)
    }
}
