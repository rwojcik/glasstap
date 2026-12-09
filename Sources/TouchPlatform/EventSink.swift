import CoreGraphics
import Foundation
import TouchCore

struct EventSink {
    private static let marker: Int64 = 0x4D31_3454
    private static let scrollPhases: [GesturePhase: Int64] = [.began: 1, .changed: 2, .ended: 4, .cancelled: 8]
    private static let momentumPhases: [GesturePhase: Int64] = [.began: 1, .changed: 2, .ended: 3, .cancelled: 3]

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
            postMouse(.mouseMoved, at: point)
            if button == .left {
                postMouse(.leftMouseDown, at: point, clickCount: count)
                postMouse(.leftMouseUp, at: point, clickCount: count)
            } else {
                postMouse(.rightMouseDown, at: point, button: .right, clickCount: count)
                postMouse(.rightMouseUp, at: point, button: .right, clickCount: count)
            }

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
            postScroll(translation, field: .scrollWheelEventScrollPhase, phase: Self.scrollPhases[phase])

        case .momentum(let translation, let phase):
            guard isScrolling else { return }
            postScroll(translation, field: .scrollWheelEventMomentumPhase, phase: Self.momentumPhases[phase])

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

    private mutating func postScroll(_ translation: Vec2, field: CGEventField, phase: Int64?) {
        let total = translation + scrollRemainder
        let whole = Vec2(total.x.rounded(.towardZero), total.y.rounded(.towardZero))
        scrollRemainder = total - whole
        guard let phase, let event = CGEvent(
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

    private static func isPoint(_ point: CGPoint, on display: CGDirectDisplayID) -> Bool {
        var ids = [CGDirectDisplayID](repeating: 0, count: 8)
        var count: UInt32 = 0
        guard CGGetDisplaysWithPoint(point, UInt32(ids.count), &ids, &count) == .success else { return false }
        return ids.prefix(Int(count)).contains(display)
    }
}

private extension CGPoint {
    init(_ vector: Vec2) {
        self.init(x: vector.x, y: vector.y)
    }
}
