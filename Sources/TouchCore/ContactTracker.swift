import Foundation

public enum ContactPhase: Equatable, Sendable {
    case began
    case moved
    case ended
    case cancelled
}

public struct ContactEvent: Equatable, Sendable {
    public var id: Int
    public var phase: ContactPhase
    public var glass: Vec2

    public init(id: Int, phase: ContactPhase, glass: Vec2) {
        self.id = id
        self.phase = phase
        self.glass = glass
    }
}

public struct ContactTracker: Sendable {
    public let timeout: Double
    private var active: [(id: Int, glass: Vec2)] = []
    private var rejected: Set<Int> = []
    private var lastFrameTime: Double?

    public init(timeout: Double = 0.15) {
        self.timeout = timeout
    }

    public var hasActiveContacts: Bool { !active.isEmpty }

    public mutating func process(_ frame: [RawContact], at time: Double) -> [ContactEvent] {
        var events = expire(at: time)
        lastFrameTime = time

        var seen: Set<Int> = []
        for contact in frame where contact.isTouching && seen.insert(contact.id).inserted {
            if rejected.contains(contact.id) { continue }
            let index = active.firstIndex { $0.id == contact.id }

            if !contact.isConfident {
                rejected.insert(contact.id)
                if let index {
                    events.append(ContactEvent(id: contact.id, phase: .cancelled, glass: active[index].glass))
                    active.remove(at: index)
                }
            } else if let index {
                active[index].glass = contact.glass
                events.append(ContactEvent(id: contact.id, phase: .moved, glass: contact.glass))
            } else {
                active.append((contact.id, contact.glass))
                events.append(ContactEvent(id: contact.id, phase: .began, glass: contact.glass))
            }
        }

        for contact in active where !seen.contains(contact.id) {
            events.append(ContactEvent(id: contact.id, phase: .ended, glass: contact.glass))
        }
        active.removeAll { !seen.contains($0.id) }
        rejected.formIntersection(seen)
        return events
    }

    public mutating func expire(at time: Double) -> [ContactEvent] {
        guard let lastFrameTime, time - lastFrameTime > timeout else { return [] }
        return cancelAll()
    }

    public mutating func cancelAll() -> [ContactEvent] {
        let events = active.map { ContactEvent(id: $0.id, phase: .cancelled, glass: $0.glass) }
        active = []
        rejected = []
        lastFrameTime = nil
        return events
    }
}
