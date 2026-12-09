import CoreGraphics
import Foundation
import IOKit.hid

public struct Permissions: Equatable, Sendable {
    public let inputMonitoring: Bool
    public let eventPosting: Bool

    public static var current: Permissions {
        Permissions(
            inputMonitoring: IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted,
            eventPosting: CGPreflightPostEventAccess()
        )
    }

    public static func requestMissing() {
        let current = current
        if !current.inputMonitoring { _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent) }
        if !current.eventPosting { _ = CGRequestPostEventAccess() }
    }

    public var allGranted: Bool { inputMonitoring && eventPosting }
}
