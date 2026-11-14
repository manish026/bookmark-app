import AppKit
import BookmarkShareCore

/// Principal class of the macOS Share Extension: saves the shared link and
/// dismisses. Shared logic lives in app/ios/ShareExtension/ShareEnvironment.swift.
final class ShareViewController: NSViewController {
    private let spinner = NSProgressIndicator()
    private let label = NSTextField(labelWithString: "Saving…")

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 110))
        spinner.style = .spinning
        spinner.controlSize = .regular
        spinner.startAnimation(nil)
        label.font = .preferredFont(forTextStyle: .headline)
        label.alignment = .center
        label.maximumNumberOfLines = 2
        label.lineBreakMode = .byWordWrapping

        let stack = NSStackView(views: [spinner, label])
        stack.orientation = .vertical
        stack.spacing = 10
        stack.alignment = .centerX
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: root.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: root.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -16),
        ])
        view = root
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        Task { await run() }
    }

    @MainActor
    private func run() async {
        let items = await ShareEnvironment.loadItems(from: extensionContext)
        let result: ShareSaveResult
        if let url = ShareURLExtractor.firstURL(from: items) {
            result = await ShareEnvironment.makeCoordinator().save(rawURL: url)
        } else {
            result = .invalid
        }
        spinner.stopAnimation(nil)
        spinner.isHidden = true
        label.stringValue = ShareEnvironment.message(for: result)
        try? await Task.sleep(nanoseconds: result.isSilentSuccess ? 700_000_000 : 1_600_000_000)
        extensionContext?.completeRequest(returningItems: nil)
    }
}
