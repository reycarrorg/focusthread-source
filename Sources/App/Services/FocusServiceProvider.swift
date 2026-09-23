import AppKit

@MainActor
final class FocusServiceProvider: NSObject {
    private let model: AppModel

    init(model: AppModel) {
        self.model = model
    }

    @objc(setFocusFromService:userData:error:)
    func setFocusFromService(
        _ pasteboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString?>
    ) {
        guard let text = pasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else {
            error.pointee = "FocusThread did not receive any text." as NSString
            return
        }
        model.dispatch(.setFocus(text: String(text.prefix(2_000))))
    }
}
