import Testing
import TouchCore
@testable import GlassTap
@testable import TouchPlatform

@Suite struct MenuStatusTests {
    static let granted = Permissions(inputMonitoring: true, eventPosting: true)
    static let found = DisplayLookup.found(TargetDisplay(id: 1, geometry: DisplayGeometry(bounds: .unit)))

    private func status(
        _ deviceState: DeviceState = .active,
        _ display: DisplayLookup = found,
        permissions: Permissions = granted,
        enabled: Bool = true
    ) -> MenuStatus {
        MenuStatus(permissions: permissions, isEnabled: enabled, deviceState: deviceState, display: display)
    }

    @Test func workingWhenEverythingIsReady() {
        let s = status()
        #expect(s.isWorking && !s.needsAttention)
        #expect(s.symbolName == "hand.tap.fill")
        #expect(s.text == "Touch is working")
        #expect(s.hint == nil)
    }

    @Test(arguments: [
        Permissions(inputMonitoring: false, eventPosting: true),
        Permissions(inputMonitoring: true, eventPosting: false),
        Permissions(inputMonitoring: false, eventPosting: false)
    ])
    func missingPermissionNeedsAttentionWhateverElse(permissions: Permissions) {
        for enabled in [true, false] {
            for state in [DeviceState.active, .stopped, .waitingForDevice, .openFailed(code: 1)] {
                let s = status(state, permissions: permissions, enabled: enabled)
                #expect(!s.isWorking && s.needsAttention)
                #expect(s.symbolName == "exclamationmark.triangle")
                #expect(s.text == "Missing permissions")
                #expect(s.hint == nil)
            }
        }
    }

    @Test func disabledIsQuiet() {
        for state in [DeviceState.active, .stopped, .waitingForDevice, .openFailed(code: 1), .unsupportedDevice] {
            let s = status(state, enabled: false)
            #expect(!s.isWorking && !s.needsAttention)
            #expect(s.symbolName == "hand.tap")
            #expect(s.text == "Touch is off")
            #expect(s.hint == nil)
        }
    }

    @Test func describesEachDeviceState() {
        let cases: [(DeviceState, String, String?, Bool)] = [
            (.stopped, "Stopped", nil, false),
            (.needsInputMonitoring, "Missing permissions", nil, true),
            (.waitingForDevice, "Waiting for the M14t", "Connect it, or wake its display", false),
            (.openFailed(code: 0xE00002C5), "Can’t open the touch sensor (0xe00002c5)", "Retrying. Reconnecting the cable may help.", true),
            (.unsupportedDevice, "The touch sensor uses an unknown data format", "Please report it with Report a Problem below", true)
        ]
        for (state, text, hint, attention) in cases {
            let s = status(state)
            #expect(s.text == text)
            #expect(s.hint == hint)
            #expect(s.needsAttention == attention)
            #expect(!s.isWorking)
            #expect(s.symbolName == (attention ? "exclamationmark.triangle" : "hand.tap"))
        }
    }

    @Test func describesDisplayProblemsWhileSensorIsActive() {
        let missing = status(.active, .missing)
        #expect(missing.text == "Sensor connected, no picture on the M14t")
        #expect(missing.hint == nil)
        #expect(!missing.isWorking && !missing.needsAttention)

        let ambiguous = status(.active, .ambiguous(count: 2))
        #expect(ambiguous.text == "2 M14t displays connected, only one is supported")
        #expect(ambiguous.hint == "Disconnect all but one to use touch")
        #expect(!ambiguous.isWorking && ambiguous.needsAttention)
    }

    @Test func ambiguousDisplayHintAppearsOnlyWhenNoDeviceHint() {
        #expect(status(.stopped, .ambiguous(count: 2)).hint == "Disconnect all but one to use touch")
        #expect(status(.waitingForDevice, .ambiguous(count: 2)).hint == "Connect it, or wake its display")
        #expect(!status(.stopped, .ambiguous(count: 2)).needsAttention)
    }
}
