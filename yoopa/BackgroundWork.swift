import UIKit

/// Gives an in-flight location write or friend refresh time to finish when iOS backgrounds Yoopa.
@MainActor
final class BackgroundWork {
    private var identifier = UIBackgroundTaskIdentifier.invalid
    private var task: Task<Void, Never>?

    init(name: String, operation: @escaping @MainActor () async -> Void) {
        identifier = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            MainActor.assumeIsolated { self?.cancel() }
        }
        task = Task {
            defer { finish() }
            guard !Task.isCancelled else { return }
            await operation()
        }
    }

    func cancel() {
        task?.cancel()
        finish()
    }

    private func finish() {
        task = nil
        guard identifier != .invalid else { return }
        let previous = identifier
        identifier = .invalid
        UIApplication.shared.endBackgroundTask(previous)
    }
}
