import AppKit
import XCTest
@testable import MyComputer

/// Regression tests for the problems found in the review after 1.0.4.
final class ReviewFixesTests: XCTestCase {
    // MARK: Right to left

    /// A table that was right to left from the start, as every table is when Arbor runs in Arabic.
    private func table(rightToLeft: Bool) -> ExplorerTableView {
        let table = ExplorerTableView(frame: .zero)
        table.userInterfaceLayoutDirection = rightToLeft ? .rightToLeft : .leftToRight
        table.columnAutoresizingStyle = .noColumnAutoresizing
        table.style = .fullWidth
        for (name, width) in [("name", 270.0), ("type", 168), ("size", 100)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(name))
            column.width = width
            table.addTableColumn(column)
        }
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 1200, height: 300))
        scroll.documentView = table
        table.dataSource = rows
        table.delegate = rows
        table.reloadData()
        scroll.layoutSubtreeIfNeeded()
        table.tile()
        scrollViews.append(scroll)
        return table
    }

    private var scrollViews: [NSScrollView] = []
    private let rows = TwoRows()

    private final class TwoRows: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        func numberOfRows(in tableView: NSTableView) -> Int { 2 }
        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? { NSView() }
    }

    func testEveryColumnCanBeClickedInBothDirections() {
        for rightToLeft in [false, true] {
            let table = table(rightToLeft: rightToLeft)
            XCTAssertEqual(table.rect(ofColumn: 0).minX > table.rect(ofColumn: 2).minX, rightToLeft, "AppKit mirrors the columns")
            let y = table.rect(ofRow: 1).midY
            for column in 0..<3 {
                XCTAssertEqual(table.hitRow(at: NSPoint(x: table.rect(ofColumn: column).midX, y: y)), 1, "column \(column), right to left: \(rightToLeft)")
            }
            // The space past the last column is still empty folder space.
            XCTAssertEqual(table.hitRow(at: NSPoint(x: rightToLeft ? 20 : table.bounds.maxX - 20, y: y)), -1)
        }
    }

    func testSelectionCoversTheColumnsInBothDirections() {
        for rightToLeft in [false, true] {
            let table = table(rightToLeft: rightToLeft)
            let highlight = table.rowHighlightRect(for: 0)
            for column in 0..<3 {
                let middle = NSPoint(x: table.rect(ofColumn: column).midX, y: highlight.midY)
                XCTAssertTrue(highlight.contains(middle), "column \(column), right to left: \(rightToLeft)")
            }
            XCTAssertLessThan(highlight.width, table.bounds.width - 300)
        }
    }

    func testIconRowsAreMirrored() {
        for style in [IconItemView.Style.row, .tile, .content] {
            var frames: [Bool: (icon: NSRect, title: NSRect)] = [:]
            for rightToLeft in [false, true] {
                let view = IconItemView(frame: NSRect(x: 0, y: 0, width: 400, height: 60))
                view.userInterfaceLayoutDirection = rightToLeft ? .rightToLeft : .leftToRight
                view.iconSize = 32
                view.style = style
                view.title = "Report.txt"
                view.needsLayout = true
                view.layoutSubtreeIfNeeded()
                frames[rightToLeft] = (view.imageView.frame, view.titleField.frame)
                XCTAssertEqual(view.titleField.alignment, rightToLeft ? .right : .left)
            }
            guard let normal = frames[false], let mirrored = frames[true] else { return XCTFail("no layout") }
            XCTAssertLessThan(normal.icon.minX, normal.title.minX)
            XCTAssertEqual(mirrored.icon.minX, 400 - normal.icon.maxX, accuracy: 0.5)
            XCTAssertEqual(mirrored.title.minX, 400 - normal.title.maxX, accuracy: 0.5)
        }
    }

    // MARK: Drives

    func testFreeSpaceOfDrivesWithoutTheImportantUsageFigure() {
        XCTAssertEqual(VolumeInfo.available(important: 0, plain: 66_058_752), 66_058_752)  // FAT32, exFAT
        XCTAssertEqual(VolumeInfo.available(important: nil, plain: 5), 5)
        XCTAssertEqual(VolumeInfo.available(important: 118, plain: 108), 118)
        XCTAssertEqual(VolumeInfo.available(important: 0, plain: 0), 0)
    }

    func testSavedDiskAccessSurvivesAMissingDrive() {
        let here = Data("here".utf8), away = Data("away".utf8), renewed = Data("renewed".utf8)
        let disk = URL(fileURLWithPath: "/", isDirectory: true), stick = URL(fileURLWithPath: "/Volumes/Stick", isDirectory: true)
        let first = SandboxAccess.restored([away, here]) { $0 == here ? (disk, renewed) : nil }
        XCTAssertEqual(first.opened, [disk])
        XCTAssertEqual(first.saved, [away, renewed])
        XCTAssertEqual(first.waiting, [away])
        // Connecting the drive opens only what was waiting.
        let second = SandboxAccess.restored(first.saved, only: Set(first.waiting)) { $0 == away ? (stick, away) : (disk, here) }
        XCTAssertEqual(second.opened, [stick])
        XCTAssertEqual(second.saved, [away, renewed])
        XCTAssertTrue(second.waiting.isEmpty)
    }

    // MARK: New menu

    func testPowerPointTemplateIsComplete() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("arbor-pptx-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let template = try XCTUnwrap(NewItemTemplates.availableTemplates { $0 == "com.microsoft.Powerpoint" }.first { $0.source == .officePptx })
        let file = try NewItemTemplates.create(template, in: folder)
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        unzip.arguments = ["-q", file.path, "-d", folder.appendingPathComponent("x").path]
        try unzip.run()
        unzip.waitUntilExit()

        let root = folder.appendingPathComponent("x")
        let types = try XMLDocument(contentsOf: root.appendingPathComponent("[Content_Types].xml"))
        let parts = try types.nodes(forXPath: "//*[local-name()='Override']/@PartName").compactMap(\.stringValue)
        XCTAssertEqual(parts.count, 5)
        // Every listed part exists and is well formed, and every relationship leads to a file.
        for part in parts {
            let url = root.appendingPathComponent(part)
            _ = try XMLDocument(contentsOf: url)
            let links = url.deletingLastPathComponent().appendingPathComponent("_rels/\(url.lastPathComponent).rels")
            guard FileManager.default.fileExists(atPath: links.path) else { continue }
            for target in try XMLDocument(contentsOf: links).nodes(forXPath: "//@Target").compactMap(\.stringValue) {
                let linked = url.deletingLastPathComponent().appendingPathComponent(target).standardizedFileURL
                XCTAssertTrue(FileManager.default.fileExists(atPath: linked.path), "\(part) → \(target)")
            }
        }
        let presentation = try XMLDocument(contentsOf: root.appendingPathComponent("ppt/presentation.xml"))
        for name in ["sldMasterId", "sldId", "sldSz", "notesSz"] {
            XCTAssertEqual(try presentation.nodes(forXPath: "//*[local-name()='\(name)']").count, 1, name)
        }
    }

    // MARK: Welcome page and Folder Options

    func testGetStartedActsOnlyOnBoxesTheUserChanged() {
        XCTAssertNil(Welcome.change(shown: false, now: false, live: true))  // turned on in Folder Options meanwhile
        XCTAssertNil(Welcome.change(shown: true, now: true, live: false))
        XCTAssertNil(Welcome.change(shown: false, now: true, live: true))
        XCTAssertEqual(Welcome.change(shown: false, now: true, live: false), true)
        XCTAssertEqual(Welcome.change(shown: true, now: false, live: true), false)
    }

    func testFolderOptionsKeepsSettingsChangedElsewhere() {
        let base = FolderOptionsDraft(options: [.windowsCaptionButtons: false, .showExtensions: false, .compactView: false],
                                      start: .home, language: .system, hotKey: .off, loginItem: false, menuStyle: .grouped)
        var draft = base
        draft.options[.compactView] = true
        draft.hotKey = .optionCommandE
        var live = base  // the welcome page changed these meanwhile
        live.options[.windowsCaptionButtons] = true
        live.options[.showExtensions] = true
        live.menuStyle = .compact
        live.loginItem = true
        let result = draft.rebased(from: base, onto: live)
        XCTAssertEqual(result.options, [.windowsCaptionButtons: true, .showExtensions: true, .compactView: true])
        XCTAssertEqual(result.hotKey, .optionCommandE)
        XCTAssertEqual(result.menuStyle, .compact)
        XCTAssertTrue(result.loginItem)
        XCTAssertEqual(base.rebased(from: base, onto: live), live)
    }

    // MARK: Search, menus and Dual Pane

    func testFilesStillInICloudAreRecognised() throws {
        XCTAssertTrue(SearchService.isOnlyInCloud(flags: 0x4000_0000 | 0x20))
        XCTAssertFalse(SearchService.isOnlyInCloud(flags: 0x20))
        XCTAssertFalse(SearchService.isOnlyInCloud(URL(fileURLWithPath: "/etc/hosts")))
    }

    func testFolderChecksForManyItemsDoNotTouchTheDisk() {
        let folder = URL(fileURLWithPath: "/tmp/arbor-does-not-exist", isDirectory: true)
        let urls = (0..<20_000).map { folder.appendingPathComponent("file \($0)") }
        XCTAssertTrue(URL.shareOneFolder(urls))
        XCTAssertFalse(URL.shareOneFolder(urls + [URL(fileURLWithPath: "/tmp/other")]))
        XCTAssertFalse(URL.shareOneFolder([]))
        XCTAssertFalse(urls.contains(where: \.isInTrashFolder))
        XCTAssertTrue(FileManager.default.userTrashURL.appendingPathComponent("a.txt").isInTrashFolder)
    }

    func testRightHalfOfDualPaneKeepsItsSidePaneToItself() {
        let preferences = Preferences.shared
        let saved = (preferences.showPreviewPane, preferences.showDetailsPane)
        defer { (preferences.showPreviewPane, preferences.showDetailsPane) = saved }
        (preferences.showPreviewPane, preferences.showDetailsPane) = (false, false)
        let folder = Location.folder(FileManager.default.temporaryDirectory)
        let right = BrowserViewController(location: folder, isSecondary: true)
        right.view.setFrameSize(NSSize(width: 1000, height: 600))
        right.setSidePane(.preview)
        XCTAssertFalse(preferences.showPreviewPane)
        let left = BrowserViewController(location: folder)
        left.view.setFrameSize(NSSize(width: 1000, height: 600))
        left.setSidePane(.details)
        XCTAssertTrue(preferences.showDetailsPane)
        right.setSidePane(.none)
        XCTAssertTrue(preferences.showDetailsPane)
    }
}
