import Testing
@testable import TouchCore

@Suite struct ContactTests {
    private func contact(_ id: Int, _ x: Double = 0.5, touching: Bool = true, confident: Bool = true) -> RawContact {
        RawContact(id: id, isTouching: touching, isConfident: confident, glass: Vec2(x, 0.5))
    }

    private func report(_ count: Int, scan: Int, _ ids: [Int]) -> DecodedReport {
        var slots = ids.map { contact($0) }
        while slots.count < 5 { slots.append(contact(0, 0, touching: false, confident: false)) }
        return DecodedReport(contactCount: count, scanTime: scan, slots: slots)
    }

    @Test func assemblesHybridFrames() {
        var assembler = FrameAssembler()
        #expect(assembler.add(report(7, scan: 1, [1, 2, 3, 4, 5])) == nil)
        #expect(assembler.add(report(0, scan: 1, [6, 7]))?.map(\.id) == [1, 2, 3, 4, 5, 6, 7])
    }

    @Test func dropsFrameWithLostContinuation() {
        var assembler = FrameAssembler()
        #expect(assembler.add(report(7, scan: 1, [1, 2, 3, 4, 5])) == nil)
        #expect(assembler.add(report(1, scan: 2, [1]))?.map(\.id) == [1])
        #expect(assembler.add(report(0, scan: 1, [6, 7])) == nil)
    }

    @Test func ignoresStaleSlotsBeyondContactCount() {
        var assembler = FrameAssembler()
        #expect(assembler.add(report(1, scan: 1, [1, 2, 3]))?.map(\.id) == [1])
    }

    @Test func reportsEachPhaseOnce() {
        var tracker = ContactTracker()
        #expect(tracker.process([contact(1)], at: 0).map(\.phase) == [.began])
        #expect(tracker.process([contact(1)], at: 0.01).map(\.phase) == [.moved])
        #expect(tracker.process([contact(1, 0, touching: false)], at: 0.02) == [
            ContactEvent(id: 1, phase: .ended, glass: Vec2(0.5, 0.5))
        ])
        #expect(tracker.process([contact(1, touching: false)], at: 0.03).isEmpty)
        #expect(tracker.process([contact(1)], at: 0.04).map(\.phase) == [.began])
    }

    @Test func endsContactMissingFromFrame() {
        var tracker = ContactTracker()
        _ = tracker.process([contact(1), contact(2)], at: 0)
        #expect(tracker.process([contact(2)], at: 0.01).map(\.phase) == [.moved, .ended])
    }

    @Test func rejectsPalmUntilLifted() {
        var tracker = ContactTracker()
        #expect(tracker.process([contact(1, confident: false)], at: 0).isEmpty)
        #expect(tracker.process([contact(1)], at: 0.01).isEmpty)
        #expect(tracker.process([contact(1, touching: false)], at: 0.02).isEmpty)
        #expect(tracker.process([contact(1)], at: 0.03).map(\.phase) == [.began])
        #expect(tracker.process([contact(1, confident: false)], at: 0.04).map(\.phase) == [.cancelled])
    }

    @Test func cancelsSilentContactsAfterTimeout() {
        var tracker = ContactTracker(timeout: 0.15)
        _ = tracker.process([contact(1)], at: 0)
        #expect(tracker.expire(at: 0.1).isEmpty)
        #expect(tracker.expire(at: 0.2).map(\.phase) == [.cancelled])
        #expect(tracker.expire(at: 0.3).isEmpty)
        #expect(tracker.process([contact(1)], at: 0.4).map(\.phase) == [.began])
    }
}
