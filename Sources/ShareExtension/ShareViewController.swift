import AppKit
import FocusCore
import UniformTypeIdentifiers
import WidgetKit

@MainActor
final class ShareViewController: NSViewController {
    private let progress = NSProgressIndicator()
    private let label = NSTextField(labelWithString: "Sending to FocusThread…")

    override func loadView() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 340, height: 120))
        progress.style = .spinning
        progress.startAnimation(nil)
        progress.translatesAutoresizingMaskIntoConstraints = false
        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = .systemFont(ofSize: 14, weight: .medium)
        container.addSubview(progress)
        container.addSubview(label)
        NSLayoutConstraint.activate([
            progress.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            progress.topAnchor.constraint(equalTo: container.topAnchor, constant: 26),
            label.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            label.topAnchor.constraint(equalTo: progress.bottomAnchor, constant: 12)
        ])
        view = container
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        Task { await acceptSharedText() }
    }

    private func acceptSharedText() async {
        do {
            guard let text = try await firstSharedText(), !text.isEmpty else {
                throw ShareError.noText
            }
            _ = try await SharedStateAccess.apply([.setFocus(text: String(text.prefix(2_000)))])
            WidgetCenter.shared.reloadAllTimelines()
            extensionContext?.completeRequest(returningItems: nil)
        } catch {
            label.stringValue = error.localizedDescription
            progress.stopAnimation(nil)
            try? await Task.sleep(for: .seconds(1.2))
            extensionContext?.cancelRequest(withError: error)
        }
    }

    private func firstSharedText() async throws -> String? {
        let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        for item in items {
            for provider in item.attachments ?? [] {
                if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                    let value = try await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier)
                    if let text = value as? String {
                        return text.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                    if let attributed = value as? NSAttributedString {
                        return attributed.string.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                }
                if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                    let value = try await provider.loadItem(forTypeIdentifier: UTType.url.identifier)
                    if let url = value as? URL { return url.absoluteString }
                    if let text = value as? String { return text }
                }
            }
        }
        return nil
    }
}

private enum ShareError: LocalizedError {
    case noText

    var errorDescription: String? {
        "No text was available to send."
    }
}
