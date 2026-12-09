import Foundation

public struct TouchPipeline: Sendable {
    private let decoder: ReportDecoder
    private let glassSizeMM: Vec2
    private var assembler = FrameAssembler()
    private var tracker: ContactTracker
    private var engine: GestureEngine
    private var mapper: CoordinateMapper?
    private var calibration: AffineTransform2D

    public init(
        layout: TouchReportLayout,
        fallbackGlassSizeMM: Vec2,
        calibration: AffineTransform2D = .identity,
        settings: GestureSettings = GestureSettings(),
        contactTimeout: Double = 0.15
    ) {
        decoder = ReportDecoder(layout: layout)
        glassSizeMM = layout.physicalSizeMM ?? fallbackGlassSizeMM
        tracker = ContactTracker(timeout: contactTimeout)
        engine = GestureEngine(settings: settings)
        self.calibration = calibration
    }

    public var needsTicks: Bool { engine.needsTicks || tracker.hasActiveContacts }
    public var isSuspended: Bool { mapper == nil }

    public mutating func setGeometry(_ geometry: DisplayGeometry?) -> [GestureAction] {
        guard geometry != mapper?.geometry else { return [] }
        mapper = geometry.map { CoordinateMapper(calibration: calibration, geometry: $0) }
        return engine.reset()
    }

    public mutating func setCalibration(_ calibration: AffineTransform2D) -> [GestureAction] {
        guard calibration != self.calibration else { return [] }
        self.calibration = calibration
        mapper?.calibration = calibration
        return engine.reset()
    }

    public mutating func setSettings(_ settings: GestureSettings) -> [GestureAction] {
        guard settings != engine.settings else { return [] }
        let actions = engine.reset()
        engine.settings = settings
        return actions
    }

    public mutating func process(report: [UInt8], at time: Double) -> [GestureAction] {
        guard let decoded = decoder.decode(report), let frame = assembler.add(decoded) else { return [] }
        return dispatch(tracker.process(frame, at: time), at: time)
    }

    public mutating func tick(at time: Double) -> [GestureAction] {
        dispatch(tracker.expire(at: time), at: time) + engine.tick(at: time)
    }

    public mutating func endSession() -> [GestureAction] {
        assembler.reset()
        _ = tracker.cancelAll()
        return engine.reset()
    }

    private mutating func dispatch(_ events: [ContactEvent], at time: Double) -> [GestureAction] {
        guard let mapper else { return [] }
        let cancelled = events.filter { $0.phase == .cancelled }
        let remaining = events.filter { $0.phase != .cancelled }
        return [cancelled, remaining].flatMap { group in
            engine.process(group.map { event in
                TouchSample(
                    id: event.id,
                    phase: event.phase,
                    mm: mapper.calibration.apply(event.glass).scaled(by: glassSizeMM),
                    screen: mapper.screen(fromRawGlass: event.glass)
                )
            }, at: time)
        }
    }
}
