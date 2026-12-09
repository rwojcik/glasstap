import Foundation
import IOKit.hid
import Testing
import TouchCore
@testable import TouchPlatform

enum Sensor {
    static var devices: [IOHIDDevice] {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(manager, [
            kIOHIDVendorIDKey: M14tGen2.usbVendor,
            kIOHIDProductIDKey: M14tGen2.usbProduct
        ] as CFDictionary)
        return Array(IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> ?? [])
    }

    static var isConnected: Bool { !devices.isEmpty && Permissions.current.inputMonitoring }

    static let touchDown: [UInt8] = [0x0C, 0x00, 0x01, 0x05, 0x01, 0x00, 0x8B, 0x3E, 0x00, 0x00, 0x8C, 0x2A]
        + [UInt8](repeating: 0, count: 48)
}

@Suite(.serialized, .enabled(if: Sensor.isConnected, "needs a connected M14t sensor and Input Monitoring"))
struct TouchDriverDeviceTests {
    private func wait(for driver: TouchDriver, until condition: @Sendable (TouchDriver) async -> Bool) async -> Bool {
        for _ in 0..<100 {
            if await condition(driver) { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }

    private func active(_ driver: TouchDriver) async -> Bool {
        let state = await driver.state
        let session = await driver.session
        return state == .active && session != nil
    }

    private func send(_ bytes: [UInt8], to driver: TouchDriver, from key: UInt) async {
        await driver.receive(bytes, from: key, timestamp: mach_absolute_time())
    }

    @Test func deviceKeyMatchesInputReportSenderKey() throws {
        let device = try #require(Sensor.devices.first)
        let sender = Unmanaged.passUnretained(device).toOpaque()
        #expect(TouchDriver.key(for: device) == TouchDriver.key(for: sender))
        #expect(TouchDriver.key(for: sender) == UInt(bitPattern: sender))
    }

    @Test func opensSensorWithDefaultIdentifiersAndRestarts() async throws {
        let driver = TouchDriver()
        await driver.start()
        #expect(await wait(for: driver) { await self.active($0) })
        let first = try #require(await driver.session)
        #expect(first.slotCount > 1)

        await driver.recoverIfIdle()
        #expect(await driver.session?.key == first.key)

        await driver.stop()
        #expect(await driver.state == .stopped)
        #expect(await driver.session == nil)

        await driver.start()
        #expect(await wait(for: driver) { await self.active($0) })
        await driver.stop()
    }

    @Test func receiveIgnoresOtherInterfacesAndEndGesturesClearsTouch() async throws {
        let driver = TouchDriver()
        await driver.start()
        #expect(await wait(for: driver) { await self.active($0) })
        let key = try #require(await driver.session?.key)

        await send(Sensor.touchDown, to: driver, from: key &+ 1)
        #expect(await driver.session?.pipeline.needsTicks == false)

        await send(Sensor.touchDown, to: driver, from: key)
        #expect(await driver.session?.pipeline.needsTicks == true)

        await driver.endGestures()
        #expect(await driver.session?.pipeline.needsTicks == false)

        await send(Sensor.touchDown, to: driver, from: key)
        await driver.stop()
        #expect(await driver.session == nil)
        #expect(await driver.state == .stopped)
    }
}
