import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusController: StatusItemController?
    private var serviceProvider: FocusServiceProvider?
    private var stateObserver: NSObjectProtocol?

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleURLAppleEvent(_:withReplyEvent:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let model = AppModel.shared
        statusController = StatusItemController(model: model)
        serviceProvider = FocusServiceProvider(model: model)
        NSApp.servicesProvider = serviceProvider
        NSUpdateDynamicServices()

        stateObserver = DistributedNotificationCenter.default().addObserver(
            forName: AppModel.stateChangedNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in model.reloadFromDisk() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let stateObserver {
            DistributedNotificationCenter.default().removeObserver(stateObserver)
        }
        NSAppleEventManager.shared().removeEventHandler(
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )
    }

    func applicationDidResignActive(_ notification: Notification) {
        if AppModel.shared.state.preferences.hideEditorWhenInactive {
            statusController?.closeEditor()
        }
    }

    @objc private func handleURLAppleEvent(_ event: NSAppleEventDescriptor, withReplyEvent replyEvent: NSAppleEventDescriptor) {
        guard let value = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue,
              let url = URL(string: value) else { return }
        AppModel.shared.handle(url: url)
    }
}
