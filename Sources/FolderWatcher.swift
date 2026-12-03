import Foundation

/// Calls back when the contents of one folder change.
///
/// A vnode source on the folder's descriptor fires on every entry added, removed or renamed
/// in it, which is all Nomen needs: it then lists the folder itself and decides what is new.
/// FSEvents would add history and recursion that a single screenshot folder does not use.
/// Events arrive in bursts (screencaptureui writes, renames and sets attributes in quick
/// succession), so they are coalesced into one callback after a short quiet period.
///
/// The engine also scans on a timer as a safety net: this descriptor is on the inode the
/// folder held when it was opened, and a folder replaced in place leaves the descriptor
/// behind. The scan follows the folder's path fresh each time, so it still sees new
/// files.
final class FolderWatcher {

    /// Quiet time after the last event before the folder is looked at. Long enough to fold
    /// one save's burst of events into one look, short enough to feel immediate.
    static let coalesceDelay: TimeInterval = 0.4

    let folder: URL
    private let onChange: () -> Void
    private var source: DispatchSourceFileSystemObject?
    private var pending: DispatchWorkItem?

    init?(folder: URL, onChange: @escaping () -> Void) {
        self.folder = folder
        self.onChange = onChange
        let fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else {
            nmLog("watcher: cannot open \(folder.path) (errno \(errno))")
            return nil
        }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
        source.setEventHandler { [weak self] in self?.schedule() }
        source.setCancelHandler { close(fd) }
        self.source = source
        source.resume()
        nmLog("watcher: watching \(folder.path)\(Self.resolutionNote(for: folder))")
    }

    /// What the watched path resolves to, for the log. The screenshot location is often a
    /// symlink (a Dropbox or iCloud Desktop points into `~/Library/CloudStorage`), and the
    /// descriptor opened here is on the resolved folder, so that is what is actually
    /// watched. Naming it makes a silent cloud-sync folder visible in the log.
    static func resolutionNote(for folder: URL) -> String {
        var buf = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard realpath(folder.path, &buf) != nil, String(cString: buf) != folder.path
        else { return "" }
        let resolved = String(cString: buf)
        let cloudRoot = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/CloudStorage", isDirectory: true).path
        return resolved.hasPrefix(cloudRoot)
            ? " (resolves to \(resolved); managed by a cloud sync provider)"
            : " (resolves to \(resolved))"
    }

    deinit { source?.cancel() }

    func stop() {
        pending?.cancel()
        source?.cancel()
        source = nil
    }

    private func schedule() {
        pending?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.onChange() }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.coalesceDelay, execute: item)
    }
}
