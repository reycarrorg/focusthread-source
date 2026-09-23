import AppKit

/// A menu-bar utility should not create a default SwiftUI window. The status
/// controller owns the editor, Settings, and History surfaces explicitly.
@main
enum FocusThreadApplication {
    @MainActor
    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        application.run()
        withExtendedLifetime(delegate) {}
    }
}
