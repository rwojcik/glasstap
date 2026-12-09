import Testing
@testable import TouchCore

@Suite struct HIDTests {
    @Test func parsesMultitouchInterface() throws {
        let layout = try Fixtures.layout(interface: 0)
        #expect(layout.reportID == 0x0C)
        #expect(layout.slots.count == 5)
        #expect(layout.requiredByteCount == 60)
        #expect(layout.contactCount?.bitOffset == 16)
        #expect(layout.scanTime?.bitOffset == 464)
        #expect(layout.contactCountMaximum?.reportID == 0x0C)
        for (index, slot) in layout.slots.enumerated() {
            let base = 24 + index * 88
            #expect(slot.tipSwitch.bitOffset == base)
            #expect(slot.confidence?.bitOffset == base + 2)
            #expect(slot.contactID.bitOffset == base + 8)
            #expect(slot.x.bitOffset == base + 24)
            #expect(slot.y.bitOffset == base + 56)
            #expect(slot.x.logicalMax == 30154)
            #expect(slot.y.logicalMax == 18846)
        }
        let size = try #require(layout.physicalSizeMM)
        #expect(abs(size.x - 301.54) < 1e-6)
        #expect(abs(size.y - 188.46) < 1e-6)
    }

    @Test func parsesSingleTouchInterface() throws {
        let layout = try Fixtures.layout(interface: 1)
        #expect(layout.reportID == 0x24)
        #expect(layout.slots.count == 1)
        #expect(layout.requiredByteCount == 11)
    }

    @Test func truncatedDescriptorEitherFailsOrKeepsTouchLayout() throws {
        let bytes = try Fixtures.descriptorBytes(interface: 0)
        let complete = try Fixtures.layout()
        var failures = 0
        for length in 0..<bytes.count {
            do {
                let layout = try TouchReportLayout(descriptor: HIDDescriptor(bytes: Array(bytes.prefix(length))))
                #expect(layout == complete)
            } catch {
                failures += 1
            }
        }
        #expect(failures > bytes.count * 9 / 10)
    }

    @Test func survivesCorruptedDescriptors() throws {
        let bytes = try Fixtures.descriptorBytes(interface: 0)
        let report = try #require(try Fixtures.recordedReports().first).bytes
        var seed: UInt64 = 0x2D1F_53D1
        func next(_ bound: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((seed >> 33) % UInt64(bound))
        }
        for _ in 0..<1500 {
            var corrupted = bytes
            for _ in 0...next(4) { corrupted[next(420)] = UInt8(next(256)) }
            guard let descriptor = try? HIDDescriptor(bytes: corrupted),
                  let layout = try? TouchReportLayout(descriptor: descriptor),
                  let decoded = ReportDecoder(layout: layout).decode(report)
            else { continue }
            #expect(decoded.slots.allSatisfy { $0.glass.x.isFinite && $0.glass.y.isFinite })
        }
    }

    @Test func usesFirstSampleOfRepeatedFieldAndHonoursLogicalMinimum() throws {
        let bytes: [UInt8] = [
            0x05, 0x0D, 0x09, 0x04, 0xA1, 0x01, 0x85, 0x01, 0x09, 0x22, 0xA1, 0x02,
            0x15, 0x00, 0x25, 0x01, 0x75, 0x08, 0x95, 0x01, 0x09, 0x42, 0x81, 0x02,
            0x25, 0x7F, 0x09, 0x51, 0x81, 0x02,
            0x05, 0x01, 0x15, 0x64, 0x26, 0x4C, 0x04, 0x75, 0x10, 0x95, 0x02,
            0x09, 0x30, 0x81, 0x02, 0x09, 0x31, 0x81, 0x02,
            0xC0, 0xC0
        ]
        let layout = try TouchReportLayout(descriptor: HIDDescriptor(bytes: bytes))
        let report: [UInt8] = [0x01, 1, 7, 0x58, 0x02, 0x58, 0x02, 0x64, 0x00, 0x64, 0x00]
        let decoded = try #require(ReportDecoder(layout: layout).decode(report))
        #expect(decoded.slots == [RawContact(id: 7, isTouching: true, glass: Vec2(0.5, 0))])
    }

    @Test func decodesSignedValues() {
        let field = HIDField(
            kind: .input, reportID: 0, usage: .x, bitOffset: 4, bitSize: 12,
            logicalMin: -2048, logicalMax: 2047, physicalMin: 0, physicalMax: 0,
            unit: 0, unitExponent: 0, collections: []
        )
        #expect(ReportDecoder.value(of: field, in: [0xF0, 0xFF]) == -1)
        #expect(ReportDecoder.value(of: field, in: [0x00, 0x80]) == -2048)
        #expect(ReportDecoder.value(of: field, in: [0xF0, 0x7F]) == 2047)
    }

    @Test func decodesRecordedReports() throws {
        let decoder = ReportDecoder(layout: try Fixtures.layout())
        let reports = try Fixtures.recordedReports()
        #expect(reports.count == 400)

        let decoded = reports.compactMap { decoder.decode($0.bytes) }
        #expect(decoded.count == 400)
        #expect(decoded.filter { $0.contactCount == 2 }.count == 137)
        #expect(decoded.filter { !$0.slots[0].isTouching }.count == 7)

        let first = try #require(decoded.first)
        #expect(first.contactCount == 1)
        #expect(first.scanTime == 0xA23C)
        #expect(first.slots[0].id == 1)
        #expect(abs(first.slots[0].glass.x - 16011.0 / 30154) < 1e-12)
        #expect(abs(first.slots[0].glass.y - 10892.0 / 18846) < 1e-12)
    }

    @Test func ignoresForeignAndShortReports() throws {
        let decoder = ReportDecoder(layout: try Fixtures.layout())
        var foreign = Fixtures.report(count: 1, fingers: [.init(id: 1, x: 1, y: 1)])
        foreign[0] = 0x14
        #expect(decoder.decode(foreign) == nil)
        #expect(decoder.decode([0x0C, 0, 1]) == nil)
        #expect(decoder.decode([]) == nil)
    }
}
