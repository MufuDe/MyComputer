import AppKit
#if canImport(Sparkle) && !APPSTORE
import Sparkle
#endif

/// The two ways Arbor ships: the notarized download (every feature, Sparkle updates) and the
/// sandboxed Mac App Store build (compiled with `APPSTORE`).
enum Edition {
    #if APPSTORE
    static let isAppStore = true
    #else
    static let isAppStore = false
    #endif

    /// The store build can't make itself the default folder viewer or update itself.
    static var canSetDefaultFolderViewer: Bool { !isAppStore }
}

// MARK: - Mac App Store: disk access

/// A sandboxed app can only see what the user hands it. Arbor asks once for a disk (normally the
/// startup disk, which covers everything) and keeps that access in a security-scoped bookmark.
enum SandboxAccess {
    private static let bookmarksKey = "SandboxBookmarks"
    private static var active: [URL] = []
    /// Saved access that couldn't be used yet, normally because its drive isn't connected.
    private static var waiting: [Data] = []

    static var grantedLocations: [URL] { active }

    /// Restores access granted in earlier sessions. Call at launch.
    static func restore() {
        guard Edition.isAppStore else { return }
        use(UserDefaults.standard.array(forKey: bookmarksKey) as? [Data] ?? [])
    }

    /// A drive was connected: use the access saved for it. Returns true if there was some.
    @discardableResult
    static func restoreWaiting() -> Bool {
        guard Edition.isAppStore, !waiting.isEmpty else { return false }
        let before = active.count
        use(UserDefaults.standard.array(forKey: bookmarksKey) as? [Data] ?? [], only: Set(waiting))
        return active.count > before
    }

    private static func use(_ stored: [Data], only wanted: Set<Data>? = nil) {
        let result = restored(stored, only: wanted, open: open)
        active += result.opened
        waiting = result.waiting
        UserDefaults.standard.set(result.saved, forKey: bookmarksKey)
    }

    /// Opens each saved bookmark (all, or those in `wanted`). One that can't be opened now stays saved:
    /// dropping it would make the user grant the same drive again after starting Arbor without it.
    static func restored(_ stored: [Data], only wanted: Set<Data>? = nil, open: (Data) -> (url: URL, data: Data)?)
        -> (opened: [URL], saved: [Data], waiting: [Data]) {
        var opened: [URL] = [], saved: [Data] = [], waiting: [Data] = []
        for data in stored {
            if let wanted, !wanted.contains(data) {
                saved.append(data)
            } else if let result = open(data) {
                opened.append(result.url)
                saved.append(result.data)
            } else {
                saved.append(data)
                waiting.append(data)
            }
        }
        return (opened, saved, waiting)
    }

    /// The location of a saved bookmark, with access started, and the bookmark to keep (renewed when macOS
    /// asks for it). Never mounts anything: a bookmark would otherwise reconnect a share or an ejected disk image.
    private static func open(_ data: Data) -> (url: URL, data: Data)? {
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutMounting, .withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale),
              url.startAccessingSecurityScopedResource() else { return nil }
        let renewed = stale ? try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil) : nil
        return (url, renewed ?? data)
    }

    static var needsAccess: Bool { Edition.isAppStore && active.isEmpty }

    /// Shows the explanation and an open panel pointed at the startup disk. Returns true if access was granted.
    @discardableResult
    static func requestAccess(suggesting folder: URL = URL(fileURLWithPath: "/")) -> Bool {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = folder
        panel.prompt = String(localized: "Grant Access")
        panel.message = String(localized: "Arbor is sandboxed in the App Store version. Choose your startup disk (Macintosh HD) to let Arbor show all your files, or choose a single folder.")
        guard panel.runModal() == .OK, let url = panel.url,
              let data = try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil),
              url.startAccessingSecurityScopedResource() else { return false }
        active.append(url)
        var stored = UserDefaults.standard.array(forKey: bookmarksKey) as? [Data] ?? []
        stored.append(data)
        UserDefaults.standard.set(stored, forKey: bookmarksKey)
        NotificationCenter.default.post(name: .arborPreferencesChanged, object: nil)
        return true
    }
}

// MARK: - Download: 统一更新器

/// 以前这里跑 Sparkle（要 appcast.xml + ED 签名密钥）；六个应用统一界面后，
/// 改成和码路/一截/豆包监控完全同一套：读 GitHub Releases → 下载 → 提权替换 → 重启。
/// 保留 isAvailable / start / checkForUpdates 三个入口，调用方（MainMenu / AppDelegate）不用改。
final class Updater: NSObject {
    static let shared = Updater()

    var isAvailable: Bool { true }

    func start() {
        AppUpdater.shared.autoCheckIfDue()
    }

    @objc func checkForUpdates(_ sender: Any?) {
        AppUpdater.shared.checkManual()
    }

    @objc func showUpdateSettings(_ sender: Any?) {
        AppUpdater.shared.showSettings()
    }
}
