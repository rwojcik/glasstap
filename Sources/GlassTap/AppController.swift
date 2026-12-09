import AppKit
import ServiceManagement
import TouchCore
import TouchPlatform

@MainActor
final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let wakeRecoveryDelay = Duration.seconds(3)
    private static let permissionPollInterval = Duration.seconds(2)
    private static let repository = URL(string: "https://github.com/rwojcik/glasstap")!

    private let driver = TouchDriver()
    private let preferences = Preferences()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var deviceState = DeviceState.stopped
    private var display = DisplayLookup.missing

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu

        observeDriver()
        observeSystem()
        refreshDisplay()
        Permissions.requestMissing()
        Task {
            await PreviousInstances.terminate()
            await driver.setSettings(preferences.gestureSettings)
            await driver.start()
            await waitForPermissions()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        driver.stopAndWait()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let permissions = Permissions.current

        let status = label(statusText(permissions))
        status.subtitle = statusHint
        menu.addItem(status)
        if !permissions.inputMonitoring {
            menu.addItem(action("Allow Input Monitoring…", #selector(openInputMonitoring)))
        }
        if !permissions.eventPosting {
            menu.addItem(action("Allow Accessibility Access…", #selector(openAccessibility)))
        }
        if !permissions.allGranted {
            menu.addItem(action("Relaunch After Granting Permissions", #selector(relaunch)))
        }

        menu.addItem(.separator())
        menu.addItem(action("Touch Enabled", #selector(toggleEnabled), isOn: preferences.isEnabled))
        menu.addItem(choice("One-Finger Move", [
            ("Scroll", #selector(useScroll), preferences.singleFingerMove == .scroll),
            ("Drag", #selector(useDrag), preferences.singleFingerMove == .drag)
        ]))
        menu.addItem(choice("Non-16:10 Resolutions", [
            ("Black Bars (Letterbox)", #selector(useLetterbox), preferences.contentFit == .letterbox),
            ("Stretched to Fill", #selector(useStretch), preferences.contentFit == .stretch)
        ]))
        let login = SMAppService.mainApp.status
        menu.addItem(action(
            login == .requiresApproval ? "Launch at Login (Needs Approval)…" : "Launch at Login",
            #selector(toggleLoginItem),
            isOn: login == .enabled
        ))

        menu.addItem(.separator())
        menu.addItem(action("About GlassTap", #selector(showAbout)))
        menu.addItem(action("Report a Problem on GitHub…", #selector(reportProblem)))
        menu.addItem(.separator())
        menu.addItem(action("Quit GlassTap", #selector(quit), key: "q"))
    }

    private func observeDriver() {
        Task {
            for await state in driver.states {
                deviceState = state
                updateIcon()
            }
        }
        updateIcon()
    }

    private func observeSystem() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        CGDisplayRegisterReconfigurationCallback({ _, flags, context in
            guard let context, !flags.contains(.beginConfigurationFlag) else { return }
            let controller = Unmanaged<AppController>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { controller.refreshDisplay() }
        }, context)

        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            center.addObserver(self, selector: #selector(systemWillSleep), name: name, object: nil)
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            center.addObserver(self, selector: #selector(systemDidWake), name: name, object: nil)
        }
    }

    private func waitForPermissions() async {
        while !Permissions.current.allGranted {
            try? await Task.sleep(for: Self.permissionPollInterval)
            if deviceState == .needsInputMonitoring { await driver.start() }
            updateIcon()
        }
        updateIcon()
    }

    private func refreshDisplay() {
        display = DisplayLocator.locate(fit: preferences.contentFit)
        let target = preferences.isEnabled ? display.target : nil
        Task { await driver.setTarget(target) }
        updateIcon()
    }

    @objc private func systemWillSleep() {
        Task { await driver.endGestures() }
    }

    @objc private func systemDidWake() {
        refreshDisplay()
        Task {
            try? await Task.sleep(for: Self.wakeRecoveryDelay)
            refreshDisplay()
            await driver.recoverIfIdle()
        }
    }

    private var isWorking: Bool {
        preferences.isEnabled && deviceState == .active && display.target != nil && Permissions.current.allGranted
    }

    private var needsAttention: Bool {
        if !Permissions.current.allGranted { return true }
        if !preferences.isEnabled { return false }
        switch deviceState {
        case .openFailed, .unsupportedDevice, .needsInputMonitoring: return true
        case .stopped, .waitingForDevice: return false
        case .active:
            if case .ambiguous = display { return true }
            return false
        }
    }

    private func updateIcon() {
        let name = isWorking ? "hand.tap.fill" : needsAttention ? "exclamationmark.triangle" : "hand.tap"
        let description = "GlassTap: \(statusText(Permissions.current))"
        statusItem.button?.image = NSImage(systemSymbolName: name, accessibilityDescription: description)
        statusItem.button?.appearsDisabled = !isWorking && !needsAttention
    }

    private func statusText(_ permissions: Permissions) -> String {
        if !permissions.allGranted { return "Missing permissions" }
        if !preferences.isEnabled { return "Touch is off" }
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

    private var statusHint: String? {
        guard Permissions.current.allGranted, preferences.isEnabled else { return nil }
        switch deviceState {
        case .waitingForDevice: return "Connect it, or wake its display"
        case .openFailed: return "Retrying. Reconnecting the cable may help."
        case .unsupportedDevice: return "Please report it with Report a Problem below"
        case .stopped, .needsInputMonitoring, .active: break
        }
        if case .ambiguous = display { return "Disconnect all but one to use touch" }
        return nil
    }

    @objc private func toggleEnabled() {
        preferences.isEnabled.toggle()
        refreshDisplay()
    }

    @objc private func useScroll() { apply(.scroll) }
    @objc private func useDrag() { apply(.drag) }

    private func apply(_ move: GestureSettings.SingleFingerMove) {
        preferences.singleFingerMove = move
        let settings = preferences.gestureSettings
        Task { await driver.setSettings(settings) }
    }

    @objc private func useLetterbox() { apply(.letterbox) }
    @objc private func useStretch() { apply(.stretch) }

    private func apply(_ fit: ContentFit) {
        preferences.contentFit = fit
        refreshDisplay()
    }

    @objc private func toggleLoginItem() {
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled:
                try service.unregister()
            case .requiresApproval:
                SMAppService.openSystemSettingsLoginItems()
            default:
                try service.register()
                if service.status == .requiresApproval {
                    SMAppService.openSystemSettingsLoginItems()
                }
            }
        } catch {
            NSApp.activate()
            NSAlert(error: error).runModal()
        }
    }

    @objc private func openInputMonitoring() { openPrivacyPane("Privacy_ListenEvent") }
    @objc private func openAccessibility() { openPrivacyPane("Privacy_Accessibility") }

    private func openPrivacyPane(_ anchor: String) {
        Permissions.requestMissing()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func relaunch() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration)
    }

    @objc private func showAbout() {
        let credits = NSAttributedString(
            string: Self.repository.absoluteString,
            attributes: [.link: Self.repository, .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)]
        )
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }

    @objc private func reportProblem() {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "unknown"
        let build = info?["CFBundleVersion"] as? String ?? "unknown"
        let body = """
        App version: \(version) (\(build))
        macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)
        Menu status: \(statusText(Permissions.current))

        What happened:
        """
        var components = URLComponents(url: Self.repository.appending(path: "issues/new"), resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "body", value: body)]
        if let url = components?.url {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }

    private func label(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func action(_ title: String, _ selector: Selector, isOn: Bool = false, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: key)
        item.target = self
        item.state = isOn ? .on : .off
        return item
    }

    private func choice(_ title: String, _ options: [(String, Selector, Bool)]) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        submenu.autoenablesItems = false
        options.forEach { submenu.addItem(action($0.0, $0.1, isOn: $0.2)) }
        item.submenu = submenu
        return item
    }
}
