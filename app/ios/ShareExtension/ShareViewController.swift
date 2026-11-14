import BookmarkShareCore
import UIKit

/// Principal class of the iOS Share Extension: saves the shared link and
/// dismisses. No login UI; see SHARE_EXTENSION.md.
final class ShareViewController: UIViewController {
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let label = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.black.withAlphaComponent(0.25)

        let card = UIView()
        card.backgroundColor = .secondarySystemBackground
        card.layer.cornerRadius = 14
        card.translatesAutoresizingMaskIntoConstraints = false

        label.text = "Saving…"
        label.font = .preferredFont(forTextStyle: .headline)
        label.textAlignment = .center
        label.numberOfLines = 0
        spinner.startAnimating()

        let stack = UIStackView(arrangedSubviews: [spinner, label])
        stack.axis = .vertical
        stack.spacing = 10
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(card)
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            card.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            card.widthAnchor.constraint(equalToConstant: 260),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -20),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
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
        spinner.stopAnimating()
        spinner.isHidden = true
        label.text = ShareEnvironment.message(for: result)
        try? await Task.sleep(nanoseconds: result.isSilentSuccess ? 700_000_000 : 1_600_000_000)
        extensionContext?.completeRequest(returningItems: nil)
    }
}
