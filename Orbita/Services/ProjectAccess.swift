#if ORBITA_STORE
import Foundation

/// Reopen user-selected files and project folders after a sandboxed app restart.
@MainActor
enum ProjectAccess {
    private static let key = "orbita.store.bookmarks"
    private static var active: [String: URL] = [:]

    static func remember(_ url: URL) {
        let path = url.standardizedFileURL.path
        guard active[path] == nil, url.startAccessingSecurityScopedResource() else { return }
        active[path] = url
        persist(url, path: path)
    }

    private static func persist(_ url: URL, path: String) {
        guard let data = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) else { return }
        var entries = UserDefaults.standard.dictionary(forKey: key) as? [String: Data] ?? [:]
        entries[path] = data
        UserDefaults.standard.set(entries, forKey: key)
    }

    static func resume(_ path: String) {
        let entries = UserDefaults.standard.dictionary(forKey: key) as? [String: Data] ?? [:]
        var candidate = URL(fileURLWithPath: path).standardizedFileURL
        while candidate.path != "/" {
            let scope = candidate.path
            if active[scope] != nil { return }
            if let data = entries[scope] {
                var stale = false
                if let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale),
                   url.startAccessingSecurityScopedResource() {
                    active[scope] = url
                    if stale { persist(url, path: scope) }
                    return
                }
            }
            candidate.deleteLastPathComponent()
            if candidate.path.isEmpty { return }
        }
    }
}
#endif
