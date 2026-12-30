import AppKit

/// Finder 式分栏视图（Column View）：每一列是一个文件夹的内容，选中其中的文件夹，右侧就展开它。
///
/// 列链最左端固定在“进入分栏视图时所在的文件夹”（`chainRoot`），往深处走由
/// `BrowserViewController` 真正导航（地址栏、前进/后退、状态栏都跟着更新），这里只负责
/// 把从 `chainRoot` 到当前文件夹的每一层都摆成一列，并把选中的那一项对齐。
final class ColumnPresenter: NSViewController, ItemPresenter, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    weak var delegate: ItemPresenterDelegate?

    static let columnWidth: CGFloat = 260
    /// 预览列宽度可拖拽调整，默认 320，记住上次拖动结果。
    static let defaultPreviewWidth: CGFloat = 320
    static let minPreviewWidth: CGFloat = 200
    static let maxPreviewWidth: CGFloat = 640
    private static let previewWidthKey = "ColumnPreviewWidth"
    private static let rowHeight: CGFloat = 26

    private let scrollView = ColumnCanvasScrollView()
    /// 列容器（手动布局，避免 NSStackView 与列宽/列高约束互相打架）。
    private let canvas = FlippedView()
    private var columns: [Column] = []
    private var context = PresentationContext(showExtensions: false, cutPaths: [], isSearch: false, viewMode: .columns, sort: SortOrder())
    /// 列链的根：第一次进入分栏视图时所在的文件夹。
    private var chainRoot: URL?
    private var chain: [URL] = []
    private var cache: [String: [FileItem]] = [:]
    private var loading: Set<String> = []
    /// 程序化改选中（重建列、外部 select）期间不再触发“选中文件夹就展开”。
    private var restoring = false
    private var selectedKeys: Set<String> = []
    private var moveAnchor: Int?
    private var moveFocus: Int?
    private var renameState: (column: Column, row: Int, item: FileItem, field: NSTextField)?
    /// 最右侧的预览列（访达的分栏预览列）。
    private let previewColumn = ColumnPreviewView()
    private let divider = ColumnDividerView()
    /// 底部的横向拖动条（列链比窗口宽时出现）。
    private let panBar = ColumnPanBar()
    private var isPreviewHidden = true
    private var previewWidth: CGFloat = {
        let stored = UserDefaults.standard.double(forKey: "ColumnPreviewWidth")
        guard stored > 0 else { return ColumnPresenter.defaultPreviewWidth }
        return min(max(CGFloat(stored), ColumnPresenter.minPreviewWidth), ColumnPresenter.maxPreviewWidth)
    }()

    // MARK: - View

    override func loadView() {
        // 横向滚动条自己画（见 ColumnPanBar），系统那条在「滚动时才显示」的设置下抓不到。
        scrollView.hasHorizontalScroller = false
        scrollView.hasVerticalScroller = false
        scrollView.autohidesScrollers = false
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .windowBackgroundColor
        // 手一停就把横向偏移对回整列，别停在「半列」上。
        scrollView.onScrollSettled = { [weak self] in
            guard let self else { return }
            let x = alignedOffset(scrollView.contentView.bounds.origin.x)
            guard abs(x - scrollView.contentView.bounds.origin.x) > 0.5 else { return }
            scrollView.contentView.scroll(to: NSPoint(x: x, y: 0))
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
        // 任何一个滚动入口（拖动条、手势、滚动条）动了偏移，都要把拖动条的把手跟着挪。
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification,
                                               object: scrollView.contentView, queue: .main) { [weak self] _ in
            self?.updatePanBar()
        }
        panBar.isHidden = true
        panBar.onScroll = { [weak self] fraction in
            guard let self else { return }
            let maxOffset = max(0, canvas.frame.width - scrollView.contentSize.width)
            scrollView.contentView.scroll(to: NSPoint(x: fraction * maxOffset, y: 0))
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
        panBar.onScrollEnd = { [weak self] in
            guard let self else { return }
            let x = alignedOffset(scrollView.contentView.bounds.origin.x)
            scrollView.contentView.scroll(to: NSPoint(x: x, y: 0))
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
        scrollView.addSubview(panBar, positioned: .above, relativeTo: nil)

        canvas.frame = NSRect(x: 0, y: 0, width: 0, height: 0)
        scrollView.documentView = canvas
        // documentView 一设，clip view 会盖到已有子视图上面，拖动条得重新提到最上层。
        scrollView.addSubview(panBar, positioned: .above, relativeTo: nil)
        previewColumn.isHidden = true
        canvas.addSubview(previewColumn)
        divider.isHidden = true
        divider.onDrag = { [weak self] delta in
            guard let self else { return }
            let next = min(max(previewWidth + delta, Self.minPreviewWidth), Self.maxPreviewWidth)
            guard abs(next - previewWidth) > 0.5 else { return }
            previewWidth = next
            layoutColumns()
        }
        divider.onDragEnd = { [weak self] in
            guard let self else { return }
            UserDefaults.standard.set(Double(previewWidth), forKey: Self.previewWidthKey)
        }
        divider.onReset = { [weak self] in
            guard let self else { return }
            previewWidth = Self.defaultPreviewWidth
            UserDefaults.standard.set(Double(previewWidth), forKey: Self.previewWidthKey)
            layoutColumns()
        }
        canvas.addSubview(divider)
        view = scrollView
    }

    // MARK: - ItemPresenter

    var keyView: NSView { columns.last?.tableView ?? view }

    var selectedItems: [FileItem] {
        var items: [FileItem] = []
        for column in columns {
            for row in column.tableView.selectedRowIndexes where column.items.indices.contains(row) {
                items.append(column.items[row])
            }
        }
        return items
    }

    var containsFirstResponder: Bool {
        guard let responder = view.window?.firstResponder as? NSView else { return false }
        return columns.contains { responder === $0.tableView || responder.isDescendant(of: $0.tableView) }
    }

    func show(items: [FileItem], context newContext: PresentationContext, scrollToTop: Bool) {
        endRename(commit: false)
        context = newContext
        guard let folder = newContext.folder else {
            // 搜索结果、压缩包等没有单一文件夹的场景：只摆一列，不做分栏。
            chainRoot = nil
            chain = []
            cache = [:]
            rebuild(singleItems: items, folder: nil)
            return
        }
        cache[folder.pathKey] = items
        if let root = chainRoot, folder.pathKey == root.pathKey || isInside(folder, root) {
            chain = chainFolders(from: root, to: folder)
        } else {
            chainRoot = folder
            chain = [folder]
        }
        loadMissingAncestors()
        rebuild(singleItems: nil, folder: folder)
    }

    func updateDecorations(_ newContext: PresentationContext) {
        context = newContext
        for column in columns { column.tableView.reloadData() }
    }

    func select(_ urls: Set<URL>, scroll: Bool) {
        guard !urls.isEmpty else { return }
        let keys = pathKeys(urls)
        selectedKeys = keys
        restoring = true
        for column in columns {
            let rows = IndexSet(column.items.indices.filter { keys.contains(rowKey(column.items[$0])) })
            column.tableView.selectRowIndexes(rows, byExtendingSelection: false)
            if scroll, let first = rows.first { column.tableView.scrollRowToVisible(first) }
        }
        restoring = false
    }

    func selectAllItems() {
        endRename(commit: true)
        columns.last?.tableView.selectAll(nil)
    }

    func selectNoItems() {
        endRename(commit: true)
        restoring = true
        for column in columns { column.tableView.deselectAll(nil) }
        restoring = false
        selectedKeys = []
    }

    func invertSelection() {
        guard let table = columns.last?.tableView else { return }
        let all = IndexSet(integersIn: 0..<table.numberOfRows)
        restoring = true
        table.selectRowIndexes(all.subtracting(table.selectedRowIndexes), byExtendingSelection: false)
        restoring = false
    }

    func selectEdge(last: Bool) {
        moveSelection(last ? .last : .first, extend: false)
    }

    func moveSelection(_ move: SelectionMove, extend: Bool) {
        guard let column = focusedColumn else { return }
        let count = column.items.count
        guard count > 0 else { return }
        let selected = Array(column.tableView.selectedRowIndexes)
        var resolved = move
        let visible = column.tableView.rows(in: column.tableView.visibleRect).length
        if case .pageDown = move { resolved = .pageDown(page: visible) }
        if case .pageUp = move { resolved = .pageUp(page: visible) }
        guard let result = resolved.apply(count: count, selected: selected, anchor: extend ? moveAnchor : nil,
                                          focus: moveFocus, extend: extend) else { return }
        restoring = true
        column.tableView.selectRowIndexes(IndexSet(result.selection), byExtendingSelection: false)
        restoring = false
        moveAnchor = result.anchor
        moveFocus = result.focus
        column.tableView.scrollRowToVisible(result.focus)
        delegate?.presenterSelectionDidChange(self)
    }

    func selectionRect() -> NSRect? {
        guard let column = focusedColumn, let row = column.tableView.selectedRowIndexes.first else { return nil }
        let rect = column.tableView.rect(ofRow: row)
        guard column.tableView.visibleRect.intersects(rect) else { return nil }
        return view.convert(rect, from: column.tableView)
    }

    func focusContent() {
        view.window?.makeFirstResponder(focusedColumn?.tableView ?? columns.last?.tableView)
    }

    // MARK: - 列链

    private func isInside(_ url: URL, _ root: URL) -> Bool {
        let key = url.pathKey
        let rootKey = root.pathKey
        if rootKey == "/" { return key.hasPrefix("/") }
        return key.hasPrefix(rootKey + "/")
    }

    private func chainFolders(from root: URL, to folder: URL) -> [URL] {
        var ups: [URL] = []
        var current = folder
        while current.pathKey != root.pathKey {
            ups.append(current)
            let parent = current.deletingLastPathComponent()
            if parent.pathKey == current.pathKey { return [folder] }
            current = parent
        }
        return [root] + ups.reversed()
    }

    /// 上游的每一层都需要内容：缺的异步读进来，读完再重建列。
    private func loadMissingAncestors() {
        let showHidden = Preferences.shared.showHidden
        for folder in chain.dropLast() where cache[folder.pathKey] == nil && !loading.contains(folder.pathKey) {
            let key = folder.pathKey
            loading.insert(key)
            Task { [weak self] in
                let items = (try? await DirectoryLoader.load(folder, showHidden: showHidden)) ?? []
                await MainActor.run {
                    guard let self else { return }
                    self.loading.remove(key)
                    if self.cache[key] == nil { self.cache[key] = items }
                    self.rebuild(singleItems: nil, folder: self.chain.last)
                }
            }
        }
    }

    private func rebuild(singleItems: [FileItem]?, folder: URL?) {
        restoring = true
        defer {
            restoring = false
            // 列容器是手动 frame 布局：新加的列必须立刻排一次，否则它会是零尺寸（AX 里能看到行，屏幕上却是空白）。
            layoutColumns()
            updatePreviewColumn()
            layoutColumns()
            scrollToEnd(resetToStart: singleItems != nil)
        }

        var next: [Column] = []
        if let singleItems, folder == nil {
            // 单列模式（搜索/压缩包）：始终复用第一列
            let only = columns.first ?? Column(folder: URL(fileURLWithPath: "/"))
            only.items = singleItems
            next = [only]
        } else {
            for target in chain {
                if let existing = columns.first(where: { $0.folder.pathKey == target.pathKey }) {
                    existing.items = cache[target.pathKey] ?? existing.items
                    next.append(existing)
                } else {
                    let column = Column(folder: target)
                    column.items = cache[target.pathKey] ?? []
                    next.append(column)
                }
            }
        }

        for column in columns where !next.contains(where: { $0 === column }) {
            column.container.removeFromSuperview()
        }

        // 先把新列链交给 dataSource（numberOfRows 靠 tag 找列），再刷新内容。
        columns = next
        for (index, column) in next.enumerated() {
            column.tableView.tag = index
            configure(column)
            column.tableView.reloadData()
            if column.container.superview !== canvas {
                column.container.removeFromSuperview()
                canvas.addSubview(column.container)
            }
            column.container.frame = NSRect(x: CGFloat(index) * Self.columnWidth, y: 0,
                                            width: Self.columnWidth,
                                            height: max(scrollView.contentSize.height, 1))
        }

        // 对齐：父列里把“通向下一列的那个文件夹”选中；最新一列恢复原来的选择。
        for index in 0..<max(0, columns.count - 1) {
            let column = columns[index]
            let child = chain[index + 1]
            let rows = IndexSet(column.items.indices.filter { rowKey(column.items[$0]) == child.pathKey || rowKey(column.items[$0]) == child.lexicalPathKey })
            column.tableView.selectRowIndexes(rows, byExtendingSelection: false)
            if let first = rows.first { column.tableView.scrollRowToVisible(first) }
        }
        if let last = columns.last {
            let rows = IndexSet(last.items.indices.filter { selectedKeys.contains(rowKey(last.items[$0])) })
            if rows.isEmpty { last.tableView.deselectAll(nil) } else { last.tableView.selectRowIndexes(rows, byExtendingSelection: false) }
        }
    }

    private func configure(_ column: Column) {
        column.tableView.dataSource = self
        column.tableView.delegate = self
        column.tableView.target = self
        column.tableView.doubleAction = #selector(doubleClicked(_:))
        column.tableView.menuProvider = { [weak self, weak column] row in
            guard let self, let column else { return nil }
            if row < 0 {
                column.tableView.deselectAll(nil)
                return self.delegate?.presenter(self, menuFor: [])
            }
            return self.delegate?.presenter(self, menuFor: self.selectedItems)
        }
        column.tableView.onSlowClick = { [weak self, weak column] row in
            guard let self, let column, column.items.indices.contains(row) else { return }
            self.beginRename(column.items[row].url)
        }
        column.tableView.onSingleClickOpen = { [weak self, weak column] row in
            guard let self, let column, column.items.indices.contains(row) else { return }
            self.delegate?.presenter(self, open: [column.items[row]])
        }
        column.tableView.isSingleClickMode = { DisplayOptions.current.singleClickToOpen }
        column.scrollView.backgroundMenuProvider = { [weak self, weak column] in
            guard let self else { return nil }
            column?.tableView.deselectAll(nil)
            return self.delegate?.presenter(self, menuFor: [])
        }
        // 列本身只能纵向滚：横向的滚动手势交给画布，整条列链一起左右走（访达的手感）。
        column.scrollView.horizontalScrollHandler = { [weak self] event in
            guard let self else { return false }
            return scrollCanvas(by: event)
        }
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        layoutColumns()
    }

    /// 把横向偏移对齐到整列边界，避免只露出半列（文件名开头被切掉）。
    /// 访达里列永远是整列出现，所以这里只接受「列宽的整数倍」偏移。
    /// 注意可滚范围本身往往不是列宽的整数倍（预览列宽度任意），不能直接把偏移夹到 `maxOffset`，
    /// 那会落到一个非整数倍的偏移上，把最外层那列切成半个字 —— 只能退到「不超过它的最大整列偏移」。
    private func alignedOffset(_ raw: CGFloat) -> CGFloat {
        let maxOffset = max(0, canvas.frame.width - scrollView.contentSize.width)
        // 已经拖到最右端就贴着收住：这一端只要求最深的那一列完整露出来，
        // 再按整列向下取整会往回弹几十 pt（用户看到的“自己弹回来一下”）。
        if raw >= maxOffset - 0.5 { return maxOffset }
        let lastAligned = (maxOffset / Self.columnWidth).rounded(.down) * Self.columnWidth
        let snapped = (raw / Self.columnWidth).rounded(.down) * Self.columnWidth
        return min(max(snapped, 0), lastAligned)
    }

    private func layoutColumns() {
        let height = max(scrollView.contentSize.height, 1)
        let width = scrollView.contentSize.width
        for (index, column) in columns.enumerated() {
            column.container.frame = NSRect(x: CGFloat(index) * Self.columnWidth, y: 0, width: Self.columnWidth, height: height)
        }
        let previewX = CGFloat(columns.count) * Self.columnWidth
        previewColumn.frame = NSRect(x: previewX, y: 0, width: previewWidth, height: height)
        divider.frame = NSRect(x: previewX - 9, y: 0, width: 18, height: height)
        divider.isHidden = isPreviewHidden
        let total = previewX + (isPreviewHidden ? 0 : previewWidth)
        canvas.frame = NSRect(x: 0, y: 0, width: max(total, width), height: height)
        // 内容能整屏放下时，横向偏移必须是 0：布局早期按陈旧宽度滚过一次会留下十几到几十 pt 的偏移，
        // 把第一列左侧（图标 + 文件名开头）裁掉一截。
        let maxOffset = max(0, canvas.frame.width - width)
        let current = scrollView.contentView.bounds.origin.x
        if current > maxOffset {
            scrollView.contentView.scroll(to: NSPoint(x: maxOffset, y: 0))
            scrollView.reflectScrolledClipView(scrollView.contentView)
        } else if current > 0 {
            // 窗格宽度变了（拖动预览窗格 / 开关侧栏）以后，原来的偏移可能落在半列上，
            // 最外层那列就只露出半截字。这里把它对回整列边界。
            let aligned = alignedOffset(current)
            if abs(aligned - current) > 0.5 {
                scrollView.contentView.scroll(to: NSPoint(x: aligned, y: 0))
                scrollView.reflectScrolledClipView(scrollView.contentView)
            }
        }
        updatePanBar()
    }

    /// 层级一深，最外层的列就被推到左边看不见了。内容比可视区宽时，底部常驻一条可以拖的横向条
    /// （系统滚动条在「滚动时才显示」的系统设置下抓不到，所以自己画一条）；不宽的时候收起来。
    private func updatePanBar() {
        let visible = scrollView.contentSize.width
        let total = canvas.frame.width
        let maxOffset = max(0, total - visible)
        guard maxOffset > 0.5, visible > 1 else {
            panBar.isHidden = true
            return
        }
        panBar.isHidden = false
        // NSScrollView 是 flipped 的：y = 0 在顶部，要贴底就得自己算。
        let height = ColumnPanBar.height
        let y = scrollView.isFlipped ? max(0, scrollView.bounds.height - height) : 0
        panBar.frame = NSRect(x: 0, y: y, width: visible, height: height)
        panBar.knobLength = min(1, visible / total)
        panBar.knobFraction = min(1, max(0, scrollView.contentView.bounds.origin.x / maxOffset))
    }

    private func scrollToEnd(resetToStart: Bool) {
        view.layoutSubtreeIfNeeded()
        let visible = scrollView.contentSize.width
        let x: CGFloat
        if resetToStart || columns.count <= 1 {
            x = 0
        } else if let last = columns.last {
            x = max(0, last.container.frame.maxX - visible + 2)
        } else {
            x = 0
        }
        // 夹到真正能滚动的范围：布局早期 contentSize 可能还是旧值/零值，
        // 直接按它算会把内容滚过头，第一列被裁掉一截（预览列改高度后暴露过一次）。
        scrollView.contentView.scroll(to: NSPoint(x: alignedOffset(x), y: 0))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    /// 右上角的「预览 / 详细信息」窗格（侧边窗格）开着的时候，分栏自带的预览列要让位：
    /// 两个预览同时在右边是重复的，也会把列链挤得更短（访达也是关掉一个只剩一个）。
    var sidePaneIsOpen: Bool {
        Preferences.shared.showPreviewPane || Preferences.shared.showDetailsPane
    }

    /// 侧边窗格（右上「预览 / 详细信息」）在分栏里该看哪一项：最深处那一项。
    /// 分栏里父级列必然留着选中（为了展开下一列），聚合起来就是一串文件夹，
    /// 窗格只会显示「已选择 N 个项目」，看不到任何内容。
    var deepestSelectionItems: [FileItem] {
        guard let last = columns.last else { return [] }
        let rows = last.tableView.selectedRowIndexes
        guard rows.count == 1, let row = rows.first, last.items.indices.contains(row) else {
            return selectedItems
        }
        return [last.items[row]]
    }

    /// 外部（切换预览/详细信息窗格）调用：重新算一次预览列该不该出现。
    func refreshPreviewColumn() {
        updatePreviewColumn()
    }

    /// 刷新最右侧的预览列：只有末列正好选中一项时才显示（访达行为）。
    private func updatePreviewColumn() {
        guard !restoring else { return }
        let item: FileItem? = {
            guard let last = columns.last else { return nil }
            let rows = last.tableView.selectedRowIndexes
            guard rows.count == 1, let row = rows.first, last.items.indices.contains(row) else { return nil }
            return last.items[row]
        }()
        if !Preferences.shared[.showColumnPreview] || sidePaneIsOpen {
            isPreviewHidden = true
            previewColumn.isHidden = true
            divider.isHidden = true
            previewColumn.show(nil, context: context)
            layoutColumns()
            return
        }
        let wasHidden = isPreviewHidden
        isPreviewHidden = item == nil
        previewColumn.isHidden = item == nil
        divider.isHidden = item == nil
        previewColumn.show(item, context: context)
        layoutColumns()
        // 预览列刚出现、又在可视区之外时，往右滚一屏把它露出来（访达也是这个手感）。
        if wasHidden, !isPreviewHidden { revealPreviewColumn() }
    }

    /// 整条列链左右移动。手势被吃掉时返回 true（列内本来就没有横向可滚的内容）。
    @discardableResult
    private func scrollCanvas(by event: NSEvent) -> Bool {
        let maxOffset = max(0, canvas.frame.width - scrollView.contentSize.width)
        let step = event.hasPreciseScrollingDeltas ? event.scrollingDeltaX : event.scrollingDeltaX * 10
        guard maxOffset > 0, abs(step) > 0 else { return false }
        let x = min(max(scrollView.contentView.bounds.origin.x - step, 0), maxOffset)
        scrollView.contentView.scroll(to: NSPoint(x: x, y: 0))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        if event.phase == .ended || event.momentumPhase == .ended { scrollView.onScrollSettled?() }
        return true
    }

    private func revealPreviewColumn() {
        let visible = scrollView.contentSize.width
        let total = canvas.frame.width
        // 只有预览列真的在可视区之外才滚。宽高相差几十 pt 是布局早期的陈旧 contentSize 造成的，
        // 照着它滚会把第一列裁掉一截（预览列高度改成自适应后暴露过）。
        guard total > visible, total - visible > 44 else { return }
        let x = alignedOffset(total - visible)
        if scrollView.contentView.bounds.origin.x < x {
            scrollView.contentView.scroll(to: NSPoint(x: x, y: 0))
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
    }

    private var focusedColumn: Column? {
        if let responder = view.window?.firstResponder as? NSView,
           let column = columns.first(where: { responder === $0.tableView || responder.isDescendant(of: $0.tableView) }) {
            return column
        }
        return columns.last
    }

    private func column(of tableView: NSTableView) -> Column? {
        columns.indices.contains(tableView.tag) ? columns[tableView.tag] : nil
    }

    // MARK: - 表格

    func numberOfRows(in tableView: NSTableView) -> Int {
        column(of: tableView)?.items.count ?? 0
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat { Self.rowHeight }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let column = column(of: tableView), column.items.indices.contains(row) else { return nil }
        let item = column.items[row]
        let identifier = NSUserInterfaceItemIdentifier("columnEntry")
        let cell = (tableView.makeView(withIdentifier: identifier, owner: self) as? ColumnEntryView) ?? ColumnEntryView(identifier: identifier)
        cell.configure(item: item, context: context)
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !restoring, let table = notification.object as? NSTableView, let column = column(of: table) else { return }
        moveAnchor = nil
        moveFocus = nil
        selectedKeys = Set(selectedItems.map { rowKey($0) })
        delegate?.presenterSelectionDidChange(self)
        updatePreviewColumn()

        // 和访达一致：单击（或方向键走到）一个文件夹，就在右侧展开它。
        guard table.selectedRowIndexes.count == 1, let row = table.selectedRowIndexes.first,
              column.items.indices.contains(row), column.items[row].isFolder else { return }
        delegate?.presenter(self, open: [column.items[row]])
    }

    @objc private func doubleClicked(_ sender: NSTableView) {
        guard let column = column(of: sender) else { return }
        let row = sender.clickedRow >= 0 ? sender.clickedRow : sender.selectedRow
        guard column.items.indices.contains(row) else { return }
        delegate?.presenter(self, open: [column.items[row]])
    }

    // MARK: - 拖拽

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard renameState == nil, let column = column(of: tableView), column.items.indices.contains(row) else { return nil }
        return DragDrop.pasteboardWriter(for: column.items[row])
    }

    private func dropTarget(_ tableView: NSTableView, row: Int, operation: NSTableView.DropOperation) -> FileItem? {
        guard operation == .on, let column = column(of: tableView), column.items.indices.contains(row),
              column.items[row].isFolder else { return nil }
        return column.items[row]
    }

    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        let target = dropTarget(tableView, row: row, operation: dropOperation)
        if target == nil { tableView.setDropRow(-1, dropOperation: .on) }
        return delegate?.presenter(self, dropOperationFor: info, onto: target) ?? []
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        delegate?.presenter(self, acceptDrop: info, onto: dropTarget(tableView, row: row, operation: dropOperation)) ?? false
    }

    // MARK: - 重命名

    func beginRename(_ url: URL) {
        guard let column = columns.first(where: { $0.items.contains { $0.url.lexicalPathKey == url.lexicalPathKey } }),
              let row = column.items.firstIndex(where: { $0.url.lexicalPathKey == url.lexicalPathKey }) else { return }
        endRename(commit: false)
        restoring = true
        column.tableView.selectRowIndexes([row], byExtendingSelection: false)
        restoring = false
        column.tableView.scrollRowToVisible(row)

        let item = column.items[row]
        let field = NSTextField(string: item.name)
        field.font = .systemFont(ofSize: 12)
        field.isBordered = false
        field.drawsBackground = true
        field.backgroundColor = .textBackgroundColor
        field.focusRingType = .none
        field.delegate = self
        let rowRect = column.tableView.rect(ofRow: row)
        field.frame = NSRect(x: 26, y: rowRect.minY + 3, width: max(60, rowRect.width - 30), height: rowRect.height - 6)
        column.tableView.addSubview(field)
        renameState = (column, row, item, field)
        view.window?.makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
    }

    private func endRename(commit: Bool) {
        guard let state = renameState else { return }
        renameState = nil
        state.field.delegate = nil
        state.field.removeFromSuperview()
        guard commit else { return }
        let name = state.field.stringValue.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, name != state.item.name else { return }
        _ = delegate?.presenter(self, rename: state.item, to: name)
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard renameState != nil else { return }
        let commit = (obj.userInfo?["NSTextMovement"] as? Int).map { $0 != NSTextMovement.cancel.rawValue } ?? true
        endRename(commit: commit)
    }
}

// MARK: - 一列

extension ColumnPresenter {
    final class Column {
        let folder: URL
        let container = NSView()
        let scrollView = ExplorerScrollView()
        let tableView = ExplorerTableView()
        var items: [FileItem] = []
        /// 列高与滚动视图同高（只加一次约束）。
        var fillsHeight = false

        init(folder: URL) {
            self.folder = folder

            let separator = NSView()
            separator.translatesAutoresizingMaskIntoConstraints = false
            separator.wantsLayer = true
            separator.layer?.backgroundColor = NSColor.separatorColor.cgColor

            tableView.rowHeight = ColumnPresenter.rowHeight
            tableView.style = .fullWidth
            tableView.headerView = nil
            tableView.intercellSpacing = NSSize(width: 4, height: 0)
            tableView.allowsMultipleSelection = true
            tableView.allowsEmptySelection = true
            tableView.allowsTypeSelect = true
            tableView.usesAlternatingRowBackgroundColors = false
            tableView.gridStyleMask = []
            tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
            tableView.focusRingType = .none
            let entry = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("entry"))
            entry.width = ColumnPresenter.columnWidth - 16
            entry.minWidth = 60
            entry.resizingMask = .autoresizingMask
            tableView.addTableColumn(entry)
            tableView.registerForDraggedTypes(DragDrop.draggedTypes)
            tableView.setDraggingSourceOperationMask([.copy, .move, .generic, .link], forLocal: false)
            tableView.setDraggingSourceOperationMask([.copy, .move, .generic, .link], forLocal: true)
            tableView.draggingDestinationFeedbackStyle = .regular

            scrollView.documentView = tableView
            scrollView.hasVerticalScroller = true
            scrollView.autohidesScrollers = true
            scrollView.borderType = .noBorder
            scrollView.drawsBackground = false
            scrollView.translatesAutoresizingMaskIntoConstraints = false

            container.addSubview(scrollView)
            container.addSubview(separator)
            NSLayoutConstraint.activate([
                scrollView.topAnchor.constraint(equalTo: container.topAnchor),
                scrollView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
                scrollView.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 6),
                scrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                separator.widthAnchor.constraint(equalToConstant: 1),
                separator.topAnchor.constraint(equalTo: container.topAnchor),
                separator.bottomAnchor.constraint(equalTo: container.bottomAnchor),
                separator.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            ])
            tableView.autoresizingMask = [.width]
        }
    }
}

/// 分栏里的一行：图标 + 文件名，文件夹带一个向右的小箭头（表示“点它会展开”）。
final class ColumnEntryView: NSView {
    private let iconView = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private let chevron = NSImageView()

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.imageScaling = .scaleProportionallyDown
        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = .systemFont(ofSize: 12)
        label.lineBreakMode = .byTruncatingMiddle
        label.maximumNumberOfLines = 1
        chevron.translatesAutoresizingMaskIntoConstraints = false
        chevron.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 9, weight: .semibold))
        chevron.contentTintColor = .tertiaryLabelColor
        addSubview(iconView)
        addSubview(label)
        addSubview(chevron)
        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 18),
            iconView.heightAnchor.constraint(equalToConstant: 18),
            label.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 6),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            chevron.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            chevron.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: chevron.leadingAnchor, constant: -4),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(item: FileItem, context: PresentationContext) {
        iconView.image = IconCache.fastIcon(for: item)
        label.stringValue = item.displayName(showExtensions: context.showExtensions)
        let dimmed = context.isDimmed(item)
        label.textColor = dimmed ? .secondaryLabelColor : .labelColor
        iconView.alphaValue = dimmed ? 0.5 : 1
        chevron.isHidden = !item.isFolder
        toolTip = item.name
    }
}

/// 预览列左边的拖拽手柄：拖动改宽度，双击回到默认宽度。
final class ColumnDividerView: NSView {
    var onDrag: ((CGFloat) -> Void)?
    var onDragEnd: (() -> Void)?
    var onReset: (() -> Void)?
    private var lastWindowX: CGFloat = 0
    private var hovered = false
    private var trackingAreaRef: NSTrackingArea?

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .resizeLeftRight)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.splitter)
        setAccessibilityLabel(String(localized: "Preview column width"))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingAreaRef { removeTrackingArea(trackingAreaRef) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        // 常驻一条细分隔线，鼠标移上去变粗变蓝，让人知道这里能拖。
        let lineX = bounds.midX
        if hovered {
            NSColor.controlAccentColor.setFill()
            NSRect(x: lineX - 1, y: 0, width: 2, height: bounds.height).fill()
        } else {
            NSColor.separatorColor.setFill()
            NSRect(x: lineX - 0.5, y: 0, width: 1, height: bounds.height).fill()
        }
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onReset?()
            return
        }
        lastWindowX = event.locationInWindow.x
    }

    override func mouseDragged(with event: NSEvent) {
        let x = event.locationInWindow.x
        let delta = x - lastWindowX
        lastWindowX = x
        onDrag?(delta)
    }

    override func mouseUp(with event: NSEvent) {
        onDragEnd?()
    }
}

/// 分栏画布的外层滚动视图：列链比窗口宽时，这里负责左右移动。
/// 除了滚动条和触控板的横向滑动，再补一条鼠标用户最常用的「Shift + 滚轮 = 横向卷动」。
final class ColumnCanvasScrollView: NSScrollView {
    /// 手势结束时通知上层：把横向偏移对回整列（避免停在半列上）。
    var onScrollSettled: (() -> Void)?

    override func scrollWheel(with event: NSEvent) {
        if event.modifierFlags.contains(.shift), abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) {
            scrollHorizontally(by: event.scrollingDeltaY)
        } else {
            super.scrollWheel(with: event)
        }
        if event.phase == .ended || event.momentumPhase == .ended { onScrollSettled?() }
    }

    func scrollHorizontally(by delta: CGFloat) {
        guard let documentView else { return }
        let maxOffset = max(0, documentView.frame.width - contentSize.width)
        guard maxOffset > 0, abs(delta) > 0 else { return }
        let x = min(max(contentView.bounds.origin.x - delta, 0), maxOffset)
        contentView.scroll(to: NSPoint(x: x, y: 0))
        reflectScrolledClipView(contentView)
    }
}

/// 分栏底部的横向拖动条。层级一深，最外层的列会被推到左边看不见，
/// 这条常驻的细条可以按住左右拖，把列链整体挪回去看外层目录。
final class ColumnPanBar: NSView {
    static let height: CGFloat = 11
    /// 把手在 0…1 上的位置。
    var knobFraction: CGFloat = 0 { didSet { if abs(oldValue - knobFraction) > 0.0005 { needsDisplay = true } } }
    /// 把手长度占比（可视宽度 / 内容宽度）。
    var knobLength: CGFloat = 1 { didSet { if abs(oldValue - knobLength) > 0.0005 { needsDisplay = true } } }
    /// 拖动时回调目标位置 0…1。
    var onScroll: ((CGFloat) -> Void)?
    /// 松手回调（用来把偏移对回整列）。
    var onScrollEnd: (() -> Void)?
    private var grabOffset: CGFloat?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.scrollBar)
        setAccessibilityLabel(String(localized: "Columns scroll"))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }

    private var trackRect: NSRect { bounds.insetBy(dx: 6, dy: 3) }

    private var knobRect: NSRect {
        let track = trackRect
        let width = max(24, track.width * min(max(knobLength, 0), 1))
        let x = track.minX + (track.width - width) * min(max(knobFraction, 0), 1)
        return NSRect(x: x, y: track.minY, width: width, height: track.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.labelColor.withAlphaComponent(0.07).setFill()
        NSBezierPath(roundedRect: trackRect, xRadius: 2, yRadius: 2).fill()
        NSColor.secondaryLabelColor.withAlphaComponent(isHovered ? 0.75 : 0.5).setFill()
        NSBezierPath(roundedRect: knobRect, xRadius: 2.5, yRadius: 2.5).fill()
    }

    private var isHovered = false
    private var hoverArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { isHovered = false; needsDisplay = true }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let knob = knobRect
        if knob.contains(point) {
            grabOffset = point.x - knob.minX
        } else {
            // 点在轨道上：把把手中心对到鼠标处，然后接着拖。
            grabOffset = knob.width / 2
            move(to: point)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        move(to: convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        grabOffset = nil
        onScrollEnd?()
    }

    private func move(to point: NSPoint) {
        let track = trackRect
        let span = max(track.width - knobRect.width, 1)
        let x = point.x - (grabOffset ?? 0) - track.minX
        onScroll?(min(max(x / span, 0), 1))
    }
}
