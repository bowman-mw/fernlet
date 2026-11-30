import UIKit

/// The application object's "open this URL" message, declared under a name of this file's own.
///
/// `UIApplication.open(_:options:completionHandler:)` is marked unavailable to app extensions, so it
/// cannot be called by name here. This protocol restates its Objective-C selector so that
/// ``ContainingAppOpener`` can send the message to the object it finds in the responder chain. The
/// method is optional and is only ever called through optional dispatch: an object that does not
/// answer the selector is a "no", not a crash.
@objc private protocol ContainingAppURLOpening {
    /// `openURL:options:completionHandler:` as the application object implements it.
    @objc(openURL:options:completionHandler:)
    optional func fernletOpen(_ url: URL, options: [String: Any], completionHandler: ((Bool) -> Void)?)
}

/// Tries to open Fernlet from the share extension, so a shared recipe lands on its review screen.
///
/// **This is an undocumented route, chosen knowingly by the owner on 2026-11-30.** iOS gives a share
/// extension no supported way to open its containing app. The common workaround is used: walk up the
/// responder chain from the extension's view controller to the hosting application object and send
/// it `openURL:options:completionHandler:` (see `ContainingAppURLOpening` above). When no application
/// object is found, or it says no, the public `NSExtensionContext.open(_:completionHandler:)` is
/// tried, which answers false for share extensions on most systems.
///
/// **Failure is expected and handled.** A system that closes this route makes ``open(_:from:context:)``
/// answer false, and the share card then rests on "Saved. Open Fernlet to check the recipe." The
/// record is already in the inbox by then, so nothing is lost either way.
///
/// The URL carries nothing but the record's opaque id (`fernlet://shared-recipe/<id>`); the shared
/// content stays in the inbox file. Every wait is answered once and within ``timeoutSeconds``
/// (``SingleAnswer``), so a completion that never fires reads as false.
@MainActor
enum ContainingAppOpener {
    /// Most responders looked at on the way up the chain (R2).
    static let maxResponderHops = 32
    /// Longest wait for each route's answer, in seconds.
    static let timeoutSeconds: Double = 2

    /// Asks the system to open `url` in the containing app.
    ///
    /// - Parameters:
    ///   - url: The app's own link for the saved record.
    ///   - responder: Where the walk up the responder chain starts: the extension's view controller.
    ///   - context: The extension context, for the public fallback route.
    /// - Returns: True when a route reported that the app opened.
    static func open(_ url: URL, from responder: UIResponder, context: NSExtensionContext?) async -> Bool {
        if let application = hostApplication(above: responder) {
            let opened = await ask(application: application, toOpen: url)
            if opened { return true }
        }
        guard let context else { return false }
        return await ask(context: context, toOpen: url)
    }

    /// The application object in `responder`'s chain, or nil when the chain ends (or runs past
    /// ``maxResponderHops``) without one.
    private static func hostApplication(above responder: UIResponder) -> UIResponder? {
        var candidate: UIResponder? = responder
        for _ in 0..<maxResponderHops {
            guard let current = candidate else { return nil }
            if current is UIApplication { return current }
            candidate = current.next
        }
        return nil
    }

    /// Sends the application object the open message through optional dynamic dispatch. False when
    /// it does not answer the selector, reports failure, or never calls back.
    private static func ask(application: UIResponder, toOpen url: URL) async -> Bool {
        await SingleAnswer<Bool>.first(within: timeoutSeconds, fallback: false) { answer in
            let target = application as AnyObject
            let sent: Void? = target.fernletOpen?(url, options: [:], completionHandler: { @Sendable opened in
                answer.resolveFromAnyThread(opened)
            })
            if sent == nil {
                answer.resolve(false)   // no such method on this object: this route is closed
            }
        }
    }

    /// The public route. False when the system declines or never calls back.
    private static func ask(context: NSExtensionContext, toOpen url: URL) async -> Bool {
        await SingleAnswer<Bool>.first(within: timeoutSeconds, fallback: false) { answer in
            context.open(url, completionHandler: { @Sendable opened in
                answer.resolveFromAnyThread(opened)
            })
        }
    }
}
