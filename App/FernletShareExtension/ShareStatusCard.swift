import UIKit

/// The share extension's whole interface: a small rounded card, centred on a dimmed background, with
/// the app's name, one status line, a spinner while the share is being saved, and a Done button once
/// it rests.
///
/// Built in code (the target has no storyboard). Not a `UIView` subclass: it owns plain views and
/// lays them out, so there is no `init(coder:)` to stub.
///
/// Accessibility: both labels use Dynamic Type text styles and wrap freely; the card scrolls when
/// large text makes it taller than the screen; colours are system semantic ones, so light, dark and
/// Increase Contrast are the system's own pairings; the Done button is at least 44 points tall and
/// draws the label colour under the background colour. The status label and the button carry the
/// identifiers `share.status` and `share.done`. Announcing a status change is the view controller's
/// job, not the card's.
@MainActor
final class ShareStatusCard {
    /// The app's name as the card shows it: a brand, the same in every language.
    static let appName = "Fernlet"

    /// The card's preferred width, in points; it narrows to fit a small screen.
    private static let preferredWidth: CGFloat = 340
    /// Space kept between the card and the safe area's edges.
    private static let margin: CGFloat = 24
    /// Space between the card's edge and its content.
    private static let padding: CGFloat = 20
    /// Smallest height of the Done button: the minimum comfortable touch target.
    private static let minimumButtonHeight: CGFloat = 44

    private let container = UIView()
    private let scrollView = UIScrollView()
    private let stack = UIStackView()
    private let titleLabel = UILabel()
    private let statusLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let doneButton: UIButton

    /// Builds the card. `onDone` runs when the Done button is activated.
    init(onDone: @escaping () -> Void) {
        doneButton = UIButton(configuration: Self.doneConfiguration())
        doneButton.addAction(UIAction { _ in onDone() }, for: .primaryActionTriggered)
        configureContent()
        layOutContent()
    }

    /// Adds the card to `host`, centred, inside the safe area.
    func install(in host: UIView) {
        container.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(container)
        let safeArea = host.safeAreaLayoutGuide
        let width = container.widthAnchor.constraint(equalToConstant: Self.preferredWidth)
        width.priority = .defaultHigh
        NSLayoutConstraint.activate([
            container.centerXAnchor.constraint(equalTo: safeArea.centerXAnchor),
            container.centerYAnchor.constraint(equalTo: safeArea.centerYAnchor),
            container.leadingAnchor.constraint(greaterThanOrEqualTo: safeArea.leadingAnchor, constant: Self.margin),
            container.trailingAnchor.constraint(lessThanOrEqualTo: safeArea.trailingAnchor, constant: -Self.margin),
            container.topAnchor.constraint(greaterThanOrEqualTo: safeArea.topAnchor, constant: Self.margin),
            container.bottomAnchor.constraint(lessThanOrEqualTo: safeArea.bottomAnchor, constant: -Self.margin),
            width
        ])
    }

    /// Shows `text` as the status. While working, the spinner turns and the Done button is hidden.
    func show(_ text: String, isWorking: Bool) {
        statusLabel.text = text
        doneButton.isHidden = isWorking
        if isWorking {
            spinner.startAnimating()
        } else {
            spinner.stopAnimating()
        }
    }

    // MARK: - Building

    /// The Done button's look: the label colour as its fill and the background colour as its text,
    /// the strongest pairing the system offers in both appearances.
    private static func doneConfiguration() -> UIButton.Configuration {
        var configuration = UIButton.Configuration.filled()
        configuration.title = String(
            localized: "share.action.done", defaultValue: "Done",
            comment: "Button on the share card that closes it once the share is saved or has failed.")
        configuration.baseBackgroundColor = .label
        configuration.baseForegroundColor = .systemBackground
        configuration.cornerStyle = .capsule
        return configuration
    }

    /// Sets each view's content, fonts, colours and accessibility.
    private func configureContent() {
        container.backgroundColor = .secondarySystemBackground
        container.layer.cornerRadius = Self.padding
        container.layer.cornerCurve = .continuous
        container.clipsToBounds = true
        container.accessibilityViewIsModal = true

        titleLabel.text = Self.appName
        titleLabel.font = UIFont.preferredFont(forTextStyle: .headline)
        titleLabel.accessibilityTraits.insert(.header)
        statusLabel.font = UIFont.preferredFont(forTextStyle: .body)
        statusLabel.accessibilityIdentifier = "share.status"
        for label in [titleLabel, statusLabel] {
            label.adjustsFontForContentSizeCategory = true
            label.numberOfLines = 0
            label.textAlignment = .center
            label.textColor = .label
        }

        spinner.hidesWhenStopped = true
        spinner.color = .label
        doneButton.accessibilityIdentifier = "share.done"
        doneButton.titleLabel?.adjustsFontForContentSizeCategory = true
    }

    /// Stacks the content inside a scroll view that is as tall as its content whenever that fits.
    private func layOutContent() {
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = Self.padding / 2
        let arranged: [UIView] = [titleLabel, spinner, statusLabel, doneButton]
        for view in arranged {
            stack.addArrangedSubview(view)
        }
        stack.setCustomSpacing(Self.padding, after: statusLabel)
        let nested: [(view: UIView, parent: UIView)] = [(scrollView, container), (stack, scrollView)]
        for pair in nested {
            pair.view.translatesAutoresizingMaskIntoConstraints = false
            pair.parent.addSubview(pair.view)
        }
        let content = scrollView.contentLayoutGuide
        let frame = scrollView.frameLayoutGuide
        let hugsContent = frame.heightAnchor.constraint(equalTo: content.heightAnchor)
        hugsContent.priority = .defaultHigh
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: container.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: Self.padding),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -Self.padding),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: Self.padding),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -Self.padding),
            stack.widthAnchor.constraint(equalTo: frame.widthAnchor, constant: -2 * Self.padding),
            doneButton.heightAnchor.constraint(greaterThanOrEqualToConstant: Self.minimumButtonHeight),
            hugsContent
        ])
    }
}
