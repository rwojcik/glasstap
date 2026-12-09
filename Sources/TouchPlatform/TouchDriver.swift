import CoreGraphics
import Foundation
import IOKit.hid
import TouchCore
import os

public enum DeviceState: Equatable, Sendable {
    case stopped
    case needsInputMonitoring
    case waitingForDevice
    case openFailed(code: UInt32)
    case unsupportedDevice
    case active
}

public actor TouchDriver {
    private struct MatchedDevice: Sendable {
        let key: UInt
        let descriptor: [UInt8]
    }

    private struct Session {
        let key: UInt
        let slotCount: Int
        var pipeline: TouchPipeline
    }

    private static let tickInterval = 1.0 / 120
    private static let retryDelays = [0.5, 1, 2, 5]
    private static let secondsPerTick: Double = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return Double(info.numer) / Double(info.denom) / 1_000_000_000
    }()

    public nonisolated let states: AsyncStream<DeviceState>
    private let stateContinuation: AsyncStream<DeviceState>.Continuation
    private let queue = DispatchSerialQueue(label: "io.github.rwojcik.glasstap.hid", qos: .userInteractive)
    private let logger = Logger(subsystem: "io.github.rwojcik.glasstap", category: "driver")
    private let usbVendor: Int
    private let usbProduct: Int

    private var manager: IOHIDManager?
    private var session: Session?
    private var target: TargetDisplay?
    private var settings = GestureSettings()
    private var sink = EventSink()
    private var ticker: (any DispatchSourceTimer)?
    private var retryCount = 0
    private var wantsToRun = false
    private var state = DeviceState.stopped

    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    public init(usbVendor: Int = M14tGen2.usbVendor, usbProduct: Int = M14tGen2.usbProduct) {
        self.usbVendor = usbVendor
        self.usbProduct = usbProduct
        (states, stateContinuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    public func start() {
        wantsToRun = true
        guard manager == nil else { return }
        guard Permissions.current.inputMonitoring else {
            update(.needsInputMonitoring)
            return
        }
        openManager()
    }

    public func stop() {
        wantsToRun = false
        closeManager()
        update(.stopped)
    }

    public nonisolated func stopAndWait() {
        queue.sync { assumeIsolated { $0.stop() } }
    }

    public func endGestures() {
        guard let actions = session?.pipeline.endSession() else { return }
        perform(actions)
        updateTicker()
    }

    public func recoverIfIdle() {
        guard wantsToRun, session == nil else { return }
        closeManager()
        start()
    }

    public func setTarget(_ newTarget: TargetDisplay?) {
        guard newTarget != target else { return }
        let actions = session?.pipeline.setGeometry(newTarget?.geometry) ?? []
        perform(actions)
        target = newTarget
        updateTicker()
    }

    public func setSettings(_ newSettings: GestureSettings) {
        settings = newSettings
        perform(session?.pipeline.setSettings(newSettings) ?? [])
        updateTicker()
    }

    private func openManager() {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(manager, [
            kIOHIDVendorIDKey: usbVendor,
            kIOHIDProductIDKey: usbProduct
        ] as CFDictionary)

        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, _, _, device in
            guard let context else { return }
            let driver = Unmanaged<TouchDriver>.fromOpaque(context).takeUnretainedValue()
            let descriptor = IOHIDDeviceGetProperty(device, kIOHIDReportDescriptorKey as CFString) as? Data
            let matched = MatchedDevice(key: TouchDriver.key(for: device), descriptor: Array(descriptor ?? Data()))
            driver.assumeIsolated { $0.connect(matched) }
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, device in
            guard let context else { return }
            let driver = Unmanaged<TouchDriver>.fromOpaque(context).takeUnretainedValue()
            let key = TouchDriver.key(for: device)
            driver.assumeIsolated { $0.disconnect(key) }
        }, context)
        IOHIDManagerRegisterInputReportWithTimeStampCallback(manager, { context, result, sender, _, _, report, length, timestamp in
            guard let context, let sender, result == kIOReturnSuccess else { return }
            let driver = Unmanaged<TouchDriver>.fromOpaque(context).takeUnretainedValue()
            let bytes = Array(UnsafeBufferPointer(start: report, count: length))
            let key = UInt(bitPattern: sender)
            driver.assumeIsolated { $0.receive(bytes, from: key, timestamp: timestamp) }
        }, context)

        IOHIDManagerSetDispatchQueue(manager, queue)
        IOHIDManagerSetCancelHandler(manager) { withExtendedLifetime(manager) {} }
        self.manager = manager
        update(.waitingForDevice)
        let result = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerActivate(manager)

        guard result == kIOReturnSuccess else {
            let code = UInt32(bitPattern: result)
            logger.error("IOHIDManagerOpen failed: \(String(code, radix: 16), privacy: .public)")
            closeManager()
            update(.openFailed(code: code))
            scheduleRetry()
            return
        }
        retryCount = 0
    }

    private func closeManager() {
        endGestures()
        session = nil
        updateTicker()
        guard let manager else { return }
        self.manager = nil
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerCancel(manager)
    }

    private func scheduleRetry() {
        let delay = Self.retryDelays[min(retryCount, Self.retryDelays.count - 1)]
        retryCount += 1
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            await self?.retry()
        }
    }

    private func retry() {
        guard wantsToRun, manager == nil else { return }
        start()
    }

    private func connect(_ device: MatchedDevice) {
        do {
            let layout = try TouchReportLayout(descriptor: HIDDescriptor(bytes: device.descriptor))
            logger.info("Touch interface with \(layout.slots.count) slots, report \(layout.reportID)")
            guard layout.slots.count > (session?.slotCount ?? 0) else { return }

            endGestures()
            var pipeline = TouchPipeline(
                layout: layout,
                fallbackGlassSizeMM: M14tGen2.glassSizeMM,
                settings: settings
            )
            _ = pipeline.setGeometry(target?.geometry)
            session = Session(key: device.key, slotCount: layout.slots.count, pipeline: pipeline)
            update(.active)
        } catch {
            logger.error("Unsupported interface: \(String(describing: error), privacy: .public)")
            if session == nil { update(.unsupportedDevice) }
        }
    }

    private func disconnect(_ key: UInt) {
        guard session == nil || session?.key == key else { return }
        endGestures()
        session = nil
        updateTicker()
        update(.waitingForDevice)
    }

    private func receive(_ bytes: [UInt8], from key: UInt, timestamp: UInt64) {
        guard session?.key == key,
              let actions = session?.pipeline.process(report: bytes, at: Double(timestamp) * Self.secondsPerTick)
        else { return }
        perform(actions)
        updateTicker()
    }

    private func tick() {
        let now = Double(mach_absolute_time()) * Self.secondsPerTick
        perform(session?.pipeline.tick(at: now) ?? [])
        updateTicker()
    }

    private func perform(_ actions: [GestureAction]) {
        guard let target else { return }
        for action in actions {
            sink.perform(action, on: target.id)
        }
    }

    private func updateTicker() {
        let isNeeded = session?.pipeline.needsTicks ?? false
        if isNeeded, ticker == nil {
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + Self.tickInterval, repeating: Self.tickInterval, leeway: .milliseconds(1))
            timer.setEventHandler { [weak self] in
                self?.assumeIsolated { $0.tick() }
            }
            timer.activate()
            ticker = timer
        } else if !isNeeded, let timer = ticker {
            timer.cancel()
            ticker = nil
        }
    }

    private func update(_ newState: DeviceState) {
        guard newState != state else { return }
        state = newState
        logger.info("State: \(String(describing: newState), privacy: .public)")
        stateContinuation.yield(newState)
    }

    private static func key(for device: IOHIDDevice) -> UInt {
        UInt(bitPattern: Unmanaged.passUnretained(device).toOpaque())
    }
}
