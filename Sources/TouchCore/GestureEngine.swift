import Foundation

public struct GestureSettings: Equatable, Sendable {
    public enum SingleFingerMove: String, Sendable, Codable {
        case scroll
        case drag
    }

    public var singleFingerMove = SingleFingerMove.scroll
    public var tapSlopMM = 3.0
    public var holdSlopMM = 1.5
    public var multiTapRadiusMM = 6.0
    public var multiTapInterval = 0.5
    public var holdToDrag = 0.45
    public var holdToSecondary = 0.7
    public var twoFingerTapMaxGap = 0.08
    public var isPinchEnabled = false
    public var pinchSlopMM = 6.0
    public var isMomentumEnabled = true
    public var momentumDecayPerSecond = 4.0
    public var momentumStartSpeed = 150.0
    public var momentumStopSpeed = 15.0

    public init() {}
}

public enum PointerButton: Equatable, Sendable {
    case left
    case right
}

public enum GesturePhase: Equatable, Sendable {
    case began
    case changed
    case ended
    case cancelled
}

public enum GestureAction: Equatable, Sendable {
    case click(at: Vec2, button: PointerButton, count: Int)
    case buttonDown(at: Vec2)
    case drag(to: Vec2)
    case buttonUp(at: Vec2)
    case scroll(at: Vec2, translation: Vec2, phase: GesturePhase)
    case momentum(translation: Vec2, phase: GesturePhase)
    case magnify(at: Vec2, delta: Double, phase: GesturePhase)
}

public struct TouchSample: Equatable, Sendable {
    public var id: Int
    public var phase: ContactPhase
    public var mm: Vec2
    public var screen: Vec2

    public init(id: Int, phase: ContactPhase, mm: Vec2, screen: Vec2) {
        self.id = id
        self.phase = phase
        self.mm = mm
        self.screen = screen
    }
}

public struct GestureEngine: Sendable {
    private struct Finger {
        let id: Int
        let startTime: Double
        let startMM: Vec2
        let startScreen: Vec2
        var mm: Vec2
        var screen: Vec2
        var screenDelta = Vec2.zero
        var maxDistanceMM = 0.0
    }

    private struct Press {
        var canTap: Bool
        var isHeld: Bool?
    }

    private struct TwoFingerPress {
        var canTap: Bool
        let startTime: Double
        let tapPoint: Vec2
        let startCentroidMM: Vec2
        let startSpreadMM: Double
    }

    private enum State {
        case idle
        case pressing(Press)
        case twoFingerPressing(TwoFingerPress)
        case scrolling
        case dragging(id: Int, last: Vec2)
        case pinching(spreadMM: Double, at: Vec2)
        case blocked
    }

    private struct Tap {
        let time: Double
        let mm: Vec2
        let count: Int
    }

    private struct Momentum {
        var velocity: Vec2
        var time: Double
        var hasBegun = false
    }

    private static let velocityWindow = 0.1

    public var settings: GestureSettings
    private var state = State.idle
    private var fingers: [Finger] = []
    private var lastTap: Tap?
    private var lastScrollPoint = Vec2.zero
    private var scrollHistory: [(time: Double, translation: Vec2)] = []
    private var momentum: Momentum?

    public init(settings: GestureSettings = GestureSettings()) {
        self.settings = settings
    }

    public var needsTicks: Bool { momentum != nil }

    public mutating func process(_ samples: [TouchSample], at time: Double) -> [GestureAction] {
        guard !samples.isEmpty else { return [] }
        var actions: [GestureAction] = []

        let known = Set(fingers.map(\.id))
        if samples.contains(where: { $0.phase == .cancelled && known.contains($0.id) }) {
            actions += interrupt()
            fingers.removeAll { finger in
                samples.contains { $0.id == finger.id && ($0.phase == .cancelled || $0.phase == .ended) }
            }
            state = fingers.isEmpty ? .idle : .blocked
            return actions
        }

        for index in fingers.indices {
            fingers[index].screenDelta = .zero
        }
        for sample in samples where sample.phase == .moved {
            guard let index = fingers.firstIndex(where: { $0.id == sample.id }) else { continue }
            fingers[index].screenDelta = sample.screen - fingers[index].screen
            fingers[index].mm = sample.mm
            fingers[index].screen = sample.screen
        }
        if samples.contains(where: { $0.phase == .moved }) {
            actions += handleMovement(at: time)
        }

        for sample in samples where sample.phase == .began {
            actions += begin(sample, at: time)
        }
        for sample in samples where sample.phase == .ended {
            actions += end(sample.id, at: time)
        }
        return actions
    }

    public mutating func tick(at time: Double) -> [GestureAction] {
        guard var current = momentum else { return [] }
        let elapsed = time - current.time
        guard elapsed > 0 else { return [] }

        let decay = settings.momentumDecayPerSecond
        let remaining = exp(-decay * elapsed)
        let translation = current.velocity * ((1 - remaining) / decay)
        current.velocity = current.velocity * remaining
        current.time = time

        let phase: GesturePhase = current.hasBegun ? .changed : .began
        current.hasBegun = true
        momentum = current
        var actions: [GestureAction] = [.momentum(translation: translation, phase: phase)]
        if current.velocity.length < settings.momentumStopSpeed {
            actions += stopMomentum()
        }
        return actions
    }

    public mutating func reset() -> [GestureAction] {
        let actions = interrupt() + stopMomentum()
        fingers = []
        state = .idle
        lastTap = nil
        return actions
    }

    private mutating func begin(_ sample: TouchSample, at time: Double) -> [GestureAction] {
        guard !fingers.contains(where: { $0.id == sample.id }) else { return [] }
        let stoppedMomentum = momentum != nil
        var actions = stopMomentum()
        fingers.append(Finger(
            id: sample.id,
            startTime: time,
            startMM: sample.mm,
            startScreen: sample.screen,
            mm: sample.mm,
            screen: sample.screen
        ))

        if fingers.count > 2 {
            actions += interrupt()
            state = .blocked
            return actions
        }

        switch state {
        case .idle:
            state = .pressing(Press(canTap: !stoppedMomentum, isHeld: nil))
        case .pressing(let press):
            lastTap = nil
            let first = fingers[0]
            state = .twoFingerPressing(TwoFingerPress(
                canTap: press.canTap && time - first.startTime <= settings.twoFingerTapMaxGap,
                startTime: first.startTime,
                tapPoint: first.startScreen,
                startCentroidMM: centroidMM,
                startSpreadMM: spreadMM
            ))
        case .twoFingerPressing, .pinching:
            actions += interrupt()
            state = .blocked
        case .scrolling, .dragging, .blocked:
            break
        }
        return actions
    }

    private mutating func handleMovement(at time: Double) -> [GestureAction] {
        guard !fingers.isEmpty else { return [] }
        let previousDistance = fingers[0].maxDistanceMM
        for index in fingers.indices {
            let distance = fingers[index].mm.distance(to: fingers[index].startMM)
            fingers[index].maxDistanceMM = max(fingers[index].maxDistanceMM, distance)
        }

        switch state {
        case .idle, .blocked:
            return []

        case .pressing(var press):
            let finger = fingers[0]
            if press.isHeld == nil, time - finger.startTime >= settings.holdToDrag {
                press.isHeld = previousDistance <= settings.holdSlopMM
                state = .pressing(press)
            }
            guard finger.maxDistanceMM > settings.tapSlopMM else { return [] }
            lastTap = nil
            if press.isHeld == true || settings.singleFingerMove == .drag {
                state = .dragging(id: finger.id, last: finger.screen)
                return [.buttonDown(at: finger.startScreen), .drag(to: finger.screen)]
            }
            return beginScroll(from: finger.startScreen, at: time)

        case .twoFingerPressing(var press):
            if fingers.contains(where: { $0.maxDistanceMM > settings.tapSlopMM }) {
                press.canTap = false
                state = .twoFingerPressing(press)
            }
            guard fingers.count == 2 else { return [] }
            let spread = spreadMM
            let travel = centroidMM.distance(to: press.startCentroidMM)
            let spreadChange = abs(spread - press.startSpreadMM)
            if settings.isPinchEnabled, spreadChange > settings.pinchSlopMM, spreadChange > travel {
                let point = centroidScreen
                state = .pinching(spreadMM: spread, at: point)
                return [.magnify(at: point, delta: 0, phase: .began)]
            }
            guard travel > settings.tapSlopMM else { return [] }
            return beginScroll(from: centroidScreen, at: time)

        case .scrolling:
            let translation = meanScreenDelta
            record(translation, at: time)
            guard translation != .zero else { return [] }
            return [.scroll(at: lastScrollPoint, translation: translation, phase: .changed)]

        case .dragging(let id, let last):
            guard let finger = fingers.first(where: { $0.id == id }), finger.screen != last else { return [] }
            state = .dragging(id: id, last: finger.screen)
            return [.drag(to: finger.screen)]

        case .pinching(let previous, let point):
            guard fingers.count == 2, previous > 0 else { return [] }
            let spread = spreadMM
            guard spread != previous else { return [] }
            state = .pinching(spreadMM: spread, at: point)
            return [.magnify(at: point, delta: spread / previous - 1, phase: .changed)]
        }
    }

    private mutating func end(_ id: Int, at time: Double) -> [GestureAction] {
        guard let index = fingers.firstIndex(where: { $0.id == id }) else { return [] }
        let finger = fingers.remove(at: index)
        let isLast = fingers.isEmpty
        defer { if isLast { state = .idle } }

        switch state {
        case .idle, .blocked:
            return []

        case .pressing(let press):
            guard press.canTap else { return [] }
            if time - finger.startTime >= settings.holdToSecondary {
                lastTap = nil
                return [.click(at: finger.startScreen, button: .right, count: 1)]
            }
            let count = tapCount(for: finger)
            lastTap = Tap(time: time, mm: finger.startMM, count: count)
            return [.click(at: finger.startScreen, button: .left, count: count)]

        case .twoFingerPressing(let press):
            guard isLast, press.canTap, time - press.startTime < settings.holdToSecondary else { return [] }
            return [.click(at: press.tapPoint, button: .right, count: 1)]

        case .scrolling:
            guard isLast else { return [] }
            let velocity = releaseVelocity(at: time)
            if settings.isMomentumEnabled, velocity.length >= settings.momentumStartSpeed {
                momentum = Momentum(velocity: velocity, time: time)
            }
            return [.scroll(at: lastScrollPoint, translation: .zero, phase: .ended)]

        case .dragging(let draggingID, let last):
            guard draggingID == id else { return [] }
            state = .blocked
            return [.buttonUp(at: last)]

        case .pinching(_, let point):
            state = .blocked
            return [.magnify(at: point, delta: 0, phase: .ended)]
        }
    }

    private mutating func beginScroll(from point: Vec2, at time: Double) -> [GestureAction] {
        state = .scrolling
        lastScrollPoint = point
        scrollHistory = []
        let translation = meanScreenDelta
        record(translation, at: time)
        return [.scroll(at: point, translation: translation, phase: .began)]
    }

    private mutating func interrupt() -> [GestureAction] {
        lastTap = nil
        defer { state = .blocked }
        switch state {
        case .dragging(_, let last):
            return [.buttonUp(at: last)]
        case .scrolling:
            return [.scroll(at: lastScrollPoint, translation: .zero, phase: .cancelled)]
        case .pinching(_, let point):
            return [.magnify(at: point, delta: 0, phase: .cancelled)]
        case .idle, .pressing, .twoFingerPressing, .blocked:
            return []
        }
    }

    private mutating func stopMomentum() -> [GestureAction] {
        defer { momentum = nil }
        guard let momentum, momentum.hasBegun else { return [] }
        return [.momentum(translation: .zero, phase: .ended)]
    }

    private func tapCount(for finger: Finger) -> Int {
        guard let lastTap,
              finger.startTime - lastTap.time <= settings.multiTapInterval,
              finger.startMM.distance(to: lastTap.mm) <= settings.multiTapRadiusMM
        else { return 1 }
        return lastTap.count + 1
    }

    private mutating func record(_ translation: Vec2, at time: Double) {
        scrollHistory.append((time, translation))
        scrollHistory.removeAll { time - $0.time > Self.velocityWindow }
    }

    private func releaseVelocity(at time: Double) -> Vec2 {
        let recent = scrollHistory.filter { time - $0.time <= Self.velocityWindow }
        guard recent.count >= 2, let first = recent.first, let last = recent.last, last.time > first.time else {
            return .zero
        }
        return recent.dropFirst().map(\.translation).reduce(.zero, +) / (last.time - first.time)
    }

    private var meanScreenDelta: Vec2 {
        fingers.map(\.screenDelta).reduce(.zero, +) / Double(fingers.count)
    }

    private var centroidMM: Vec2 {
        fingers.map(\.mm).reduce(.zero, +) / Double(fingers.count)
    }

    private var centroidScreen: Vec2 {
        fingers.map(\.screen).reduce(.zero, +) / Double(fingers.count)
    }

    private var spreadMM: Double {
        fingers.count == 2 ? fingers[0].mm.distance(to: fingers[1].mm) : 0
    }
}
