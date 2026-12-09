import AppKit

@MainActor
enum PreviousInstances {
    private static let pollInterval = Duration.milliseconds(50)
    private static let politeAttempts = 40

    static func terminate() async {
        let previous = running()
        previous.forEach { $0.terminate() }
        for _ in 0..<politeAttempts where previous.contains(where: { !$0.isTerminated }) {
            try? await Task.sleep(for: pollInterval)
        }
        previous.filter { !$0.isTerminated }.forEach { $0.forceTerminate() }
        while previous.contains(where: { !$0.isTerminated }) {
            try? await Task.sleep(for: pollInterval)
        }
    }

    private static func running() -> [NSRunningApplication] {
        guard let identifier = Bundle.main.bundleIdentifier else { return [] }
        let current = NSRunningApplication.current
        let launchDate = current.launchDate ?? .now
        return NSRunningApplication.runningApplications(withBundleIdentifier: identifier).filter {
            $0.processIdentifier != current.processIdentifier && ($0.launchDate ?? .distantPast) <= launchDate
        }
    }
}
