import SwiftUI

/// a file through the system's picker on an iphone or ipad (the in-app browser sees only the app's own
/// folder there): copied out while the app may read it, the core gets the copy. tag: one folder per
/// kind, only its latest pick kept
@MainActor
final class SystemFile {
    enum Picked { case file(String), tooBig, unreadable, none }
    let tag: String
    let max: Int
    let done: (Picked) -> Void
    /// a folder, kept where it is (not copied): the library reads it from there from now on
    var folder = false

    init(tag: String, max: Int, done: @escaping (Picked) -> Void) {
        self.tag = tag
        self.max = max
        self.done = done
    }

    /// a library folder through the system's picker (files › on my iphone, icloud, a usb drive, a server
    /// the files app knows): .file(path) while the app may read it, now and after a restart
    static func folder(_ done: @escaping (Picked) -> Void) -> SystemFile {
        let f = SystemFile(tag: "folder", max: 0, done: done)
        f.folder = true
        return f
    }

    static var available: Bool {
        #if os(iOS)
        true
        #else
        false
        #endif
    }

    func finish(_ url: URL?) {
        guard let url else { done(.none); return }
        if folder { done(FolderAccess.keep(url).map { .file($0) } ?? .unreadable); return }
        let tag = tag, max = max, done = done
        Task.detached(priority: .userInitiated) {
            let r = Self.copy(url, tag: tag, max: max)
            await MainActor.run { done(r) }
        }
    }

    nonisolated private static func copy(_ url: URL, tag: String, max: Int) -> Picked {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        if let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size > max { return .tooBig }
        guard let data = try? Data(contentsOf: url) else { return .unreadable }
        if data.count > max { return .tooBig }
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appending(path: "picked/" + tag.filter(\.isLetter), directoryHint: .isDirectory)
        try? fm.removeItem(at: dir)
        guard (try? fm.createDirectory(at: dir, withIntermediateDirectories: true)) != nil else { return .unreadable }
        // the name is kept for its extension and the subtitle list: no hidden files
        var name = String(url.lastPathComponent.drop(while: { $0 == "." }).suffix(120))
        if name.isEmpty { name = "file" }
        let out = dir.appending(path: name, directoryHint: .notDirectory)
        guard (try? data.write(to: out)) != nil else { return .unreadable }
        return .file(out.path)
    }
}

/// library folders picked through the system (ios): the app may read one only while it holds its
/// permission, so a bookmark of each is kept and opened again on every start, before the library scans
@MainActor
enum FolderAccess {
    private static let key = "folderBookmarks"
    private static var open: [String: URL] = [:]

    private static var saved: [String: Data] {
        get { UserDefaults.standard.dictionary(forKey: key) as? [String: Data] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    /// the picked folder: its permission held and remembered; its path, or nil when it can't be read
    static func keep(_ url: URL) -> String? {
        guard url.startAccessingSecurityScopedResource() else { return nil }
        let path = url.standardizedFileURL.path(percentEncoded: false)
        guard let mark = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) else {
            url.stopAccessingSecurityScopedResource()
            return nil
        }
        open[path]?.stopAccessingSecurityScopedResource()
        open[path] = url
        saved[path] = mark
        return path
    }

    /// taken out of the library: its permission goes too
    static func forget(_ path: String) {
        guard saved[path] != nil else { return }
        open.removeValue(forKey: path)?.stopAccessingSecurityScopedResource()
        saved[path] = nil
    }

    /// on start: every kept folder readable again. one that moved has its new path in the library
    /// (removed and added there), one that's gone stays listed (a usb drive may come back)
    static func restore() async {
        for (path, mark) in saved {
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: mark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale),
                  url.startAccessingSecurityScopedResource() else { continue }
            let now = url.standardizedFileURL.path(percentEncoded: false)
            open[now] = url
            let fresh = stale ? (try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)) ?? mark : mark
            saved[path] = nil
            saved[now] = fresh
            if now != path {
                _ = try? await Core.shared.raw("library.removeFolder", ["path": path])
                _ = try? await Core.shared.raw("library.addFolder", ["path": now])
            }
        }
    }
}
