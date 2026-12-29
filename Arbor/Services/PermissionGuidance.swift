import AppKit

/// 把用户直接送到「系统设置 › 隐私与安全性」里对应的那一页，
/// 省得他们自己在一堆面板里翻。macOS 13+ 用新的面板标识，打不开时退回旧标识。
enum PermissionGuidance {
    private static let modernFilesAndFolders = "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_FilesAndFolders"
    private static let modernFullDiskAccess = "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles"
    private static let legacyFilesAndFolders = "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders"
    private static let legacyFullDiskAccess = "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"

    /// 「文件与文件夹」页：App 访问桌面 / 文稿 / 下载等受保护位置时的那份清单。
    static func openFilesAndFolders() {
        open(modern: modernFilesAndFolders, legacy: legacyFilesAndFolders)
    }

    /// 「完全磁盘访问权限」页：要读别的用户目录、/System 之类的位置时才有用。
    static func openFullDiskAccess() {
        open(modern: modernFullDiskAccess, legacy: legacyFullDiskAccess)
    }

    private static func open(modern: String, legacy: String) {
        if let url = URL(string: modern), NSWorkspace.shared.open(url) { return }
        if let url = URL(string: legacy) { NSWorkspace.shared.open(url) }
    }
}
