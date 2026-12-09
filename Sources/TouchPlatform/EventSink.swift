import CoreGraphics
import Foundation
import TouchCore

struct EventSink {
    private static let marker: Int64 = 0x4D31_3454

    private let source = CGEventSource(stateID: .hidSystemState)
    private var scrollPoint = CGPoint.zero
    private var scrollRemainder = Vec2.zero
    private var isButtonDown = false
    private var isScrolling = false

    mutating func perform(_ action: GestureAction, on display: CGDirectDisplayID) {
        switch action {
        case .click(let position, let button, let count):
            let point = CGPoint(position)
            guard Self.isPoint(point, on: display) else { return }
            let events = Self.clickEvents(for: button)
            postMouse(.mouseMoved, at: point)
            postMouse(events.down, at: point, button: events.button, clickCount: count)
            postMouse(events.up, at: point, button: events.button, clickCount: count)

        case .buttonDown(let position):
            let point = CGPoint(position)
            guard Self.isPoint(point, on: display) else { return }
            postMouse(.mouseMoved, at: point)
            postMouse(.leftMouseDown, at: point, clickCount: 1)
            isButtonDown = true

        case .drag(let position):
            let point = CGPoint(position)
            guard isButtonDown, Self.isPoint(point, on: display) else { return }
            postMouse(.leftMouseDragged, at: point, clickCount: 1)

        case .buttonUp(let position):
            guard isButtonDown else { return }
            postMouse(.leftMouseUp, at: CGPoint(position), clickCount: 1)
            isButtonDown = false

        case .scroll(let position, let translation, let phase):
            if phase == .began {
                let point = CGPoint(position)
                isScrolling = Self.isPoint(point, on: display)
                guard isScrolling else { return }
                scrollPoint = point
                scrollRemainder = .zero
                postMouse(.mouseMoved, at: point)
            }
            guard isScrolling else { return }
            postScroll(translation, field: .scrollWheelEventScrollPhase, phase: Self.scrollPhase(phase))

        case .momentum(let translation, let phase):
            guard isScrolling else { return }
            postScroll(translation, field: .scrollWheelEventMomentumPhase, phase: Self.momentumPhase(phase))

        case .magnify:
            break
        }
    }

    private func postMouse(
        _ type: CGEventType,
        at point: CGPoint,
        button: CGMouseButton = .left,
        clickCount: Int = 0
    ) {
        guard let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: button)
        else { return }
        event.setIntegerValueField(.mouseEventClickState, value: Int64(clickCount))
        event.setIntegerValueField(.eventSourceUserData, value: Self.marker)
        event.post(tap: .cghidEventTap)
    }

    private mutating func postScroll(_ translation: Vec2, field: CGEventField, phase: Int64) {
        let total = translation + scrollRemainder
        let whole = Vec2(total.x.rounded(.towardZero), total.y.rounded(.towardZero))
        scrollRemainder = total - whole
        guard let event = CGEvent(
            scrollWheelEvent2Source: source,
            units: .pixel,
            wheelCount: 2,
            wheel1: Int32(clamping: Int(whole.y)),
            wheel2: Int32(clamping: Int(whole.x)),
            wheel3: 0
        ) else { return }
        event.location = scrollPoint
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(field, value: phase)
        event.setIntegerValueField(.eventSourceUserData, value: Self.marker)
        event.post(tap: .cghidEventTap)
    }

    static func isPoint(_ point: CGPoint, on display: CGDirectDisplayID) -> Bool {
        CGDisplayBounds(display).contains(point)
    }

    static func clickEvents(for button: PointerButton) -> (down: CGEventType, up: CGEventType, button: CGMouseButton) {
        switch button {
        case .left: (.leftMouseDown, .leftMouseUp, .left)
        case .right: (.rightMouseDown, .rightMouseUp, .right)
        }
    }

    static func scrollPhase(_ phase: GesturePhase) -> Int64 {
        switch phase {
        case .began: 1
        case .changed: 2
        case .ended: 4
        case .cancelled: 8
        }
    }

    static func momentumPhase(_ phase: GesturePhase) -> Int64 {
        switch phase {
        case .began: 1
        case .changed: 2
        case .ended, .cancelled: 3
        }
    }
}

private extension CGPoint {
    init(_ vector: Vec2) {
        self.init(x: vector.x, y: vector.y)
    }
}
