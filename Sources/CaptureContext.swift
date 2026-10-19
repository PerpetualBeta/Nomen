import AppKit
import NomenCore

/// Which app a screenshot came from.
///
/// Uses the captured rectangle macOS records on the file, matched against the windows on
/// screen now. App names come from `kCGWindowOwnerName`, which needs no permission. Window
/// titles would need Screen Recording, and Nomen does not ask for it, so titles are only
/// used if the user has granted that for some other reason.
enum CaptureContext {

    struct Context {
        let appName: String?
        let windowTitle: String?
    }

    /// `frontmostAtCapture` is the app that was in front when the screenshot was taken, from
    /// `ActivationRecorder`, or nil when that is not known. See `WindowPicker.pick`.
    static func find(for metadata: ScreenshotMetadata, frontmostAtCapture: String?) -> Context {
        switch metadata.type {
        case .display:
            // A whole-display capture is of everything; the app in front is the best guess,
            // and the one in front when it was taken beats the one in front now.
            return Context(appName: frontmostAtCapture ?? frontmostAppName(), windowTitle: nil)
        default:
            guard let rect = metadata.rect else {
                return Context(appName: frontmostAtCapture ?? frontmostAppName(), windowTitle: nil)
            }
            if let p = WindowPicker.pick(for: rect, among: onScreenWindows(),
                                         frontmostAtCapture: frontmostAtCapture) {
                let title = (p.window?.title?.isEmpty ?? true) ? nil : p.window?.title
                return Context(appName: p.appName, windowTitle: title)
            }
            return Context(appName: nil, windowTitle: nil)
        }
    }

    private static func frontmostAppName() -> String? {
        let app = NSWorkspace.shared.frontmostApplication
        return app?.bundleIdentifier == Bundle.main.bundleIdentifier ? nil : app?.localizedName
    }

    /// On-screen windows, front to back, as `WindowPicker` expects.
    static func onScreenWindows() -> [WindowInfo] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return [] }
        return list.compactMap { d in
            guard let owner = d[kCGWindowOwnerName as String] as? String,
                  let pid = d[kCGWindowOwnerPID as String] as? Int32,
                  let layer = d[kCGWindowLayer as String] as? Int,
                  let bd = d[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: bd as CFDictionary) else { return nil }
            return WindowInfo(ownerName: owner, ownerPID: pid,
                              title: d[kCGWindowName as String] as? String,
                              bounds: bounds, layer: layer)
        }
    }
}

/// Records every change of frontmost app, so a screenshot can be named after the app that was
/// in front when it was taken rather than when its file arrived. See `ActivationHistory`.
///
/// `didActivateApplicationNotification` is posted to any app that listens and needs no
/// permission; only app names are kept, never window titles.
@MainActor
final class ActivationRecorder {
    private(set) var history = ActivationHistory()
    private var observer: NSObjectProtocol?

    func start() {
        // The app already in front when Nomen starts has no activation to report.
        if let app = NSWorkspace.shared.frontmostApplication,
           app.bundleIdentifier != Bundle.main.bundleIdentifier, let name = app.localizedName {
            history.record(name, at: Date())
        }
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier != Bundle.main.bundleIdentifier,
                  let name = app.localizedName else { return }
            let now = Date()
            MainActor.assumeIsolated { self?.history.record(name, at: now) }
        }
    }

    func stop() {
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observer = nil
    }
}
