import UIKit

/// The share-sheet entry point: saves what was shared into Fernlet's recipe inbox, then tries to
/// open the app at the review screen for it.
///
/// This is the extension's `NSExtensionPrincipalClass` (declared in `Info.plist`), created by iOS
/// when someone shares a web page, a link, text or up to 20 images and picks Fernlet. On first appearance
/// it:
///
/// 1. gathers the share's content (``SharePayloadReader``): the page Safari already loaded, a link,
///    text, the shared pictures, each reduced;
/// 2. writes ONE record file for it into the App-Group inbox, with its pictures beside it
///    (``SharedRecipeInboxWriter``);
/// 3. asks the system to open `fernlet://shared-recipe/<id>` (``ContainingAppOpener``), a link that
///    carries only the record's id.
///
/// When the app opens, the request completes at once. Otherwise the card (``ShareStatusCard``) rests
/// on one of three messages with a Done button (``ShareStatus``): saved but not opened, nothing
/// usable in the share, or the save failed. Done completes the request in the first case and cancels
/// it with a ``ShareExtensionError`` in the other two.
///
/// The extension makes no network request and never reads the pasteboard: a page's content is what
/// Safari hands over, and the app does the reading later. Each status change is also posted as a
/// VoiceOver announcement.
final class ShareViewController: UIViewController {
    /// Guards against a second save if the system calls `viewDidAppear(_:)` more than once for the
    /// same share.
    private var didStartImport = false

    /// What the card is showing; decides what Done does.
    private var status = ShareStatus.working

    /// The card, built on first use. Its Done button ends the request.
    private lazy var card = ShareStatusCard { [weak self] in
        self?.finish()
    }

    /// Puts the card on a dimmed background, in its working state.
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.black.withAlphaComponent(0.4)
        card.install(in: view)
        show(.working)
    }

    /// Starts the one-shot save the first time the view appears.
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didStartImport else { return }
        didStartImport = true
        Task {
            await importShare()
        }
    }

    /// Gathers the share, writes its record, and tries to open the app at it.
    private func importShare() async {
        let payload = await SharePayloadReader.read(from: extensionContext)
        guard !payload.isEmpty else {
            show(.nothingUsable)
            return
        }
        let id = UUID()
        do {
            try SharedRecipeInboxWriter().save(payload.record(id: id), photos: payload.photos)
        } catch {
            show(.saveFailed)
            return
        }
        guard let link = URL(string: "fernlet://shared-recipe/\(id.uuidString)") else {
            show(.saved)
            return
        }
        let opened = await ContainingAppOpener.open(link, from: self, context: extensionContext)
        guard opened else {
            show(.saved)
            return
        }
        extensionContext?.completeRequest(returningItems: nil)
    }

    /// Shows `newStatus` on the card and speaks it.
    private func show(_ newStatus: ShareStatus) {
        status = newStatus
        let text = newStatus.text
        card.show(text, isWorking: newStatus == .working)
        UIAccessibility.post(notification: .announcement, argument: text)
    }

    /// Ends the request from the Done button: completes it when the share was saved, cancels it with
    /// the status's own sentence otherwise. Does nothing while still working (Done is hidden then).
    private func finish() {
        switch status {
        case .working:
            return
        case .saved:
            extensionContext?.completeRequest(returningItems: nil)
        case .nothingUsable, .saveFailed:
            extensionContext?.cancelRequest(withError: ShareExtensionError(status: status))
        }
    }
}

/// What the share card is telling the person: working, or one of the three resting outcomes.
enum ShareStatus: Equatable, Sendable {
    /// The share is being read and saved.
    case working
    /// The record is in the inbox, but the app could not be opened from here.
    case saved
    /// The share held no link, text, page or photo to save.
    case nothingUsable
    /// The record could not be written.
    case saveFailed

    /// The status line, in the person's language.
    var text: String {
        switch self {
        case .working:
            String(localized: "share.status.saving", defaultValue: "Saving to Fernlet…",
                   comment: "Status on the share card while what was shared is being saved for Fernlet.")
        case .saved:
            String(localized: "share.status.saved", defaultValue: "Saved. Open Fernlet to check the recipe.",
                   comment: "Status on the share card when the share was saved but Fernlet could not be opened from the share sheet.")
        case .nothingUsable:
            String(localized: "share.status.nothingUsable",
                   defaultValue: "Fernlet couldn't find a recipe link, text or photo in this share.",
                   comment: "Status on the share card, and the error given to the share sheet, when the share held nothing Fernlet can read a recipe from.")
        case .saveFailed:
            String(localized: "share.status.saveFailed", defaultValue: "Fernlet couldn't save this share. Try again.",
                   comment: "Status on the share card, and the error given to the share sheet, when the share could not be saved.")
        }
    }
}

/// The error a failed share is cancelled with; its description is the status line the card showed.
struct ShareExtensionError: LocalizedError {
    /// The resting status the share ended on.
    let status: ShareStatus

    /// The status line, so the share sheet and the card say the same thing.
    var errorDescription: String? { status.text }
}
