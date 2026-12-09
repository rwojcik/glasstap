import AppKit
import TouchCore

@MainActor
final class Preferences {
    private enum Key {
        static let isEnabled = "isEnabled"
        static let singleFingerMove = "singleFingerMove"
        static let contentFit = "contentFit"
    }

    private let defaults = UserDefaults.standard

    init() {
        defaults.register(defaults: [Key.isEnabled: true])
    }

    var isEnabled: Bool {
        get { defaults.bool(forKey: Key.isEnabled) }
        set { defaults.set(newValue, forKey: Key.isEnabled) }
    }

    var singleFingerMove: GestureSettings.SingleFingerMove {
        get { defaults.string(forKey: Key.singleFingerMove).flatMap(GestureSettings.SingleFingerMove.init) ?? .scroll }
        set { defaults.set(newValue.rawValue, forKey: Key.singleFingerMove) }
    }

    var contentFit: ContentFit {
        get { defaults.string(forKey: Key.contentFit).flatMap(ContentFit.init) ?? .letterbox }
        set { defaults.set(newValue.rawValue, forKey: Key.contentFit) }
    }

    var gestureSettings: GestureSettings {
        var settings = GestureSettings()
        settings.singleFingerMove = singleFingerMove
        settings.multiTapInterval = NSEvent.doubleClickInterval
        return settings
    }
}
