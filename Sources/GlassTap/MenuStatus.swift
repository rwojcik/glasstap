import TouchPlatform

struct MenuStatus: Equatable {
    let permissions: Permissions
    let isEnabled: Bool
    let deviceState: DeviceState
    let display: DisplayLookup

    var isWorking: Bool {
        isEnabled && deviceState == .active && display.target != nil && permissions.allGranted
    }

    var needsAttention: Bool {
        if !permissions.allGranted { return true }
        if !isEnabled { return false }
        switch deviceState {
        case .openFailed, .unsupportedDevice, .needsInputMonitoring: return true
        case .stopped, .waitingForDevice: return false
        case .active:
            if case .ambiguous = display { return true }
            return false
        }
    }

    var symbolName: String {
        isWorking ? "hand.tap.fill" : needsAttention ? "exclamationmark.triangle" : "hand.tap"
    }

    var text: String {
        if !permissions.allGranted { return "Missing permissions" }
        if !isEnabled { return "Touch is off" }
        switch deviceState {
        case .stopped: return "Stopped"
        case .needsInputMonitoring: return "Missing permissions"
        case .waitingForDevice: return "Waiting for the M14t"
        case .openFailed(let code): return "Can’t open the touch sensor (0x\(String(code, radix: 16)))"
        case .unsupportedDevice: return "The touch sensor uses an unknown data format"
        case .active: break
        }
        switch display {
        case .found: return "Touch is working"
        case .missing: return "Sensor connected, no picture on the M14t"
        case .ambiguous(let count): return "\(count) M14t displays connected, only one is supported"
        }
    }

    var hint: String? {
        guard permissions.allGranted, isEnabled else { return nil }
        switch deviceState {
        case .waitingForDevice: return "Connect it, or wake its display"
        case .openFailed: return "Retrying. Reconnecting the cable may help."
        case .unsupportedDevice: return "Please report it with Report a Problem below"
        case .stopped, .needsInputMonitoring, .active: break
        }
        if case .ambiguous = display { return "Disconnect all but one to use touch" }
        return nil
    }
}
