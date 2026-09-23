import Foundation
import FocusCore

enum SharedStateAccess {
    static let appGroupIdentifier = "group.com.bigsby.FocusThread"
    static let notificationName = Notification.Name("com.bigsby.FocusThread.stateChanged")

    static func fileURL() throws -> URL {
        try LocalFocusStore.appGroupFileURL(containerIdentifier: appGroupIdentifier)
    }

    static func load() async throws -> FocusState {
        try await LocalFocusStore(fileURL: fileURL()).loadOrDefault()
    }

    /// WidgetKit's legacy timeline callbacks are synchronous. Atomic writes in
    /// `LocalFocusStore` make this bounded snapshot read safe for that API.
    static func loadSnapshot() -> FocusState {
        loadSnapshotWithAvailability().state
    }

    /// Separates an unavailable App Group from an available, fresh container
    /// that does not have a saved document yet.
    static func loadSnapshotWithAvailability() -> (state: FocusState, isSharedStorageAvailable: Bool) {
        guard let url = try? fileURL() else {
            return (FocusState(), false)
        }
        guard let data = try? Data(contentsOf: url),
              let state = try? LocalFocusStore.decode(data) else {
            return (FocusState(), true)
        }
        return (state, true)
    }

    @discardableResult
    static func apply(_ actions: [FocusAction], at date: Date = Date()) async throws -> FocusState {
        let store = LocalFocusStore(fileURL: try fileURL())
        var state = try await store.loadOrDefault(now: date)
        for action in actions {
            state = try await store.update(action: action, at: date).state
        }
        postChange()
        return state
    }

    @discardableResult
    static func addTime(_ seconds: TimeInterval, at date: Date = Date()) async throws -> FocusState {
        let store = LocalFocusStore(fileURL: try fileURL())
        let state = try await store.update(action: .addTimerTime(seconds), at: date).state
        postChange()
        return state
    }

    private static func postChange() {
        DistributedNotificationCenter.default().postNotificationName(
            notificationName,
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
    }
}
