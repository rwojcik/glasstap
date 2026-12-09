import CoreGraphics
import Testing
import TouchCore
@testable import TouchPlatform

@Suite struct EventSinkTests {
    @Test func mapsScrollPhasesToGesturePhaseField() {
        #expect([GesturePhase.began, .changed, .ended, .cancelled].map(EventSink.scrollPhase) == [1, 2, 4, 8])
    }

    @Test func mapsMomentumPhasesToMomentumPhaseField() {
        #expect([GesturePhase.began, .changed, .ended, .cancelled].map(EventSink.momentumPhase) == [1, 2, 3, 3])
    }

    @Test func clickUsesMatchingButtonEvents() {
        let left = EventSink.clickEvents(for: .left)
        #expect(left.down == .leftMouseDown && left.up == .leftMouseUp && left.button == .left)
        let right = EventSink.clickEvents(for: .right)
        #expect(right.down == .rightMouseDown && right.up == .rightMouseUp && right.button == .right)
    }

    @Test func pointOnDisplayAgreesWithWindowServer() {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success else { return }
        for display in ids.prefix(Int(count)) {
            let b = CGDisplayBounds(display)
            let xs = [b.minX - 1, b.minX, b.midX, b.maxX - 0.5, b.maxX, b.maxX + 1]
            let ys = [b.minY - 1, b.minY, b.midY, b.maxY - 0.5, b.maxY, b.maxY + 1]
            for x in xs {
                for y in ys {
                    let point = CGPoint(x: x, y: y)
                    var hits = [CGDirectDisplayID](repeating: 0, count: 16)
                    var hitCount: UInt32 = 0
                    guard CGGetDisplaysWithPoint(point, UInt32(hits.count), &hits, &hitCount) == .success else { continue }
                    let expected = hits.prefix(Int(hitCount)).contains(display)
                    #expect(EventSink.isPoint(point, on: display) == expected, "\(point) on \(display)")
                }
            }
        }
    }
}
