import AppKit
import Quartz

/// 分栏视图最右侧的预览列：上面是 Quick Look 预览，下面是名称、类型/大小、创建与修改时间、标签。
///
/// 和访达的分栏预览列一个思路：只有一列，永远贴在最后；内容超出可上下滚动。
final class ColumnPreviewView: NSView {
    private let scrollView = NSScrollView()
    private let content = FlippedView()
    private var previewView: QLPreviewView?
    private let previewBox = NSView()
    private let nameLabel = NSTextField.label("", size: 13, weight: .semibold)
    private let infoLabel = NSTextField.label("", size: 11, color: .secondaryLabelColor)
    private let infoHeader = NSTextField.label("", size: 11, weight: .semibold, color: .secondaryLabelColor)
    private let createdLabel = NSTextField.label("", size: 11, color: .secondaryLabelColor)
    private let modifiedLabel = NSTextField.label("", size: 11, color: .secondaryLabelColor)
    private let tagsHeader = NSTextField.label("", size: 11, weight: .semibold, color: .secondaryLabelColor)
    private let tagsLabel = NSTextField.label("", size: 11, color: .secondaryLabelColor)
    private let moreButton = NSButton(title: "", target: nil, action: nil)
    private let messageLabel = NSTextField.label("", size: 12, color: .secondaryLabelColor)
    /// 文件没有可预览内容（0 字节、没有 Quick Look 生成器）时，卡片里显示这行灰字，而不是一个大图标。
    private let noPreviewLabel = NSTextField.label("", size: 12, color: .secondaryLabelColor)
    private var previewHeightConstraint: NSLayoutConstraint?
    private var shownURL: URL?
    private var didClosePreview = false

    private static let padding: CGFloat = 14
    /// 预览区的最小/最大高度：窗口矮时别把下面的信息挤没，窗口高时也别一味发胖。
    private static let minPreviewHeight: CGFloat = 200
    private static let maxPreviewHeight: CGFloat = 520

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func setup() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor

        let separator = NSView()
        separator.translatesAutoresizingMaskIntoConstraints = false
        separator.wantsLayer = true
        separator.layer?.backgroundColor = NSColor.separatorColor.cgColor
        addSubview(separator)

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.documentView = content
        addSubview(scrollView)

        NSLayoutConstraint.activate([
            separator.leadingAnchor.constraint(equalTo: leadingAnchor),
            separator.topAnchor.constraint(equalTo: topAnchor),
            separator.bottomAnchor.constraint(equalTo: bottomAnchor),
            separator.widthAnchor.constraint(equalToConstant: 1),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: separator.trailingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])

        // 预览卡片
        previewBox.translatesAutoresizingMaskIntoConstraints = false
        previewBox.wantsLayer = true
        previewBox.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        previewBox.layer?.cornerRadius = 6
        previewBox.layer?.borderWidth = 1
        previewBox.layer?.borderColor = NSColor.separatorColor.cgColor

        let preview = QLPreviewView(frame: .zero, style: .normal)
        preview?.translatesAutoresizingMaskIntoConstraints = false
        preview?.autostarts = true
        preview?.shouldCloseWithWindow = false
        previewView = preview

        messageLabel.alignment = .center
        messageLabel.maximumNumberOfLines = 0

        moreButton.translatesAutoresizingMaskIntoConstraints = false
        moreButton.isBordered = false
        moreButton.bezelStyle = .inline
        moreButton.font = NSFont.systemFont(ofSize: 11)
        moreButton.contentTintColor = .controlAccentColor
        moreButton.title = String(localized: "More info…")
        moreButton.target = self
        moreButton.action = #selector(showMoreInfo)

        noPreviewLabel.alignment = .center
        noPreviewLabel.maximumNumberOfLines = 0
        noPreviewLabel.isHidden = true
        previewBox.addSubview(noPreviewLabel)

        for view in [previewBox, nameLabel, infoLabel, infoHeader, createdLabel, modifiedLabel, tagsHeader, tagsLabel, moreButton, messageLabel] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        if let preview { previewBox.addSubview(preview) }

        var constraints: [NSLayoutConstraint] = [
            previewBox.topAnchor.constraint(equalTo: content.topAnchor, constant: Self.padding),
            previewBox.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: Self.padding),
            previewBox.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -Self.padding),

            nameLabel.topAnchor.constraint(equalTo: previewBox.bottomAnchor, constant: 12),
            nameLabel.leadingAnchor.constraint(equalTo: previewBox.leadingAnchor),
            nameLabel.trailingAnchor.constraint(equalTo: previewBox.trailingAnchor),

            infoLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 3),
            infoLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            infoLabel.trailingAnchor.constraint(equalTo: nameLabel.trailingAnchor),

            infoHeader.topAnchor.constraint(equalTo: infoLabel.bottomAnchor, constant: 14),
            infoHeader.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            infoHeader.trailingAnchor.constraint(equalTo: nameLabel.trailingAnchor),

            createdLabel.topAnchor.constraint(equalTo: infoHeader.bottomAnchor, constant: 6),
            createdLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            createdLabel.trailingAnchor.constraint(equalTo: nameLabel.trailingAnchor),

            modifiedLabel.topAnchor.constraint(equalTo: createdLabel.bottomAnchor, constant: 3),
            modifiedLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            modifiedLabel.trailingAnchor.constraint(equalTo: nameLabel.trailingAnchor),

            tagsHeader.topAnchor.constraint(equalTo: modifiedLabel.bottomAnchor, constant: 14),
            tagsHeader.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            tagsHeader.trailingAnchor.constraint(equalTo: nameLabel.trailingAnchor),

            tagsLabel.topAnchor.constraint(equalTo: tagsHeader.bottomAnchor, constant: 6),
            tagsLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            tagsLabel.trailingAnchor.constraint(equalTo: nameLabel.trailingAnchor),

            moreButton.topAnchor.constraint(equalTo: tagsLabel.bottomAnchor, constant: 10),
            moreButton.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),

            messageLabel.topAnchor.constraint(equalTo: content.topAnchor, constant: 40),
            messageLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: Self.padding),
            messageLabel.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -Self.padding),
        ]
        let heightConstraint = previewBox.heightAnchor.constraint(equalToConstant: 300)
        previewHeightConstraint = heightConstraint
        constraints.append(heightConstraint)

        if let preview {
            constraints += [
                preview.topAnchor.constraint(equalTo: previewBox.topAnchor, constant: 6),
                preview.leadingAnchor.constraint(equalTo: previewBox.leadingAnchor, constant: 6),
                preview.trailingAnchor.constraint(equalTo: previewBox.trailingAnchor, constant: -6),
                preview.bottomAnchor.constraint(equalTo: previewBox.bottomAnchor, constant: -6),
            ]
        }
        constraints += [
            noPreviewLabel.centerXAnchor.constraint(equalTo: previewBox.centerXAnchor),
            noPreviewLabel.centerYAnchor.constraint(equalTo: previewBox.centerYAnchor),
            noPreviewLabel.leadingAnchor.constraint(greaterThanOrEqualTo: previewBox.leadingAnchor, constant: 10),
            noPreviewLabel.trailingAnchor.constraint(lessThanOrEqualTo: previewBox.trailingAnchor, constant: -10),
        ]
        NSLayoutConstraint.activate(constraints)

        nameLabel.maximumNumberOfLines = 3
        nameLabel.lineBreakMode = .byWordWrapping
        nameLabel.cell?.wraps = true
        infoLabel.maximumNumberOfLines = 2
        tagsLabel.maximumNumberOfLines = 3

        // 内容高度跟着最后一行走，滚动视图才知道能滚多远。
        content.bottomAnchor.constraint(greaterThanOrEqualTo: moreButton.bottomAnchor, constant: Self.padding).isActive = true

        show(nil, context: nil)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsLayout = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        NotificationCenter.default.addObserver(self, selector: #selector(closePreview),
                                               name: NSWindow.willCloseNotification, object: window)
        NotificationCenter.default.addObserver(self, selector: #selector(closePreview),
                                               name: NSApplication.willTerminateNotification, object: nil)
        content.frame = NSRect(x: 0, y: 0, width: bounds.width, height: 0)
    }

    override func layout() {
        super.layout()
        // 预览区高度跟着窗口走：约占可视高度的 55%，夹在 200–520 之间，并且给下面的名称/信息留够位置。
        let visible = scrollView.contentSize.height
        if visible > 0 {
            let room = max(visible - 240, Self.minPreviewHeight)
            let target = min(max(visible * 0.55, Self.minPreviewHeight), min(Self.maxPreviewHeight, room))
            if let constraint = previewHeightConstraint, abs(constraint.constant - target) > 0.5 {
                constraint.constant = target
            }
        }
        content.layoutSubtreeIfNeeded()
        // 用自身宽度推内容宽度：scrollView.contentSize 在列刚改宽时还是旧值，卡片会跟着错。
        let width = max(bounds.width - 1, 0)
        // 用最后一行控件的实际底边算文档高度，比 fittingSize 稳（多行标签 + 按钮时 fittingSize 会算小，把底部按钮裁掉）。
        let needed = max(moreButton.frame.maxY + Self.padding, scrollView.contentSize.height)
        if abs(content.frame.width - width) > 0.5 || abs(content.frame.height - needed) > 0.5 {
            content.setFrameSize(NSSize(width: width, height: needed))
        }
    }

    @objc private func showMoreInfo() {
        guard let url = shownURL else { return }
        PropertiesWindowController.show(for: [url])
    }

    @objc private func closePreview() {
        guard !didClosePreview, let previewView else { return }
        didClosePreview = true
        previewView.previewItem = nil
        previewView.close()
    }

    deinit {
        // 退出时窗口不会发 willClose，这里兜一次（QLPreviewView 二次 deactivate 会断言）。
        if !didClosePreview, let previewView {
            didClosePreview = true
            previewView.previewItem = nil
            previewView.close()
        }
    }

    /// 传 nil 表示“没有选中项”：只显示一行提示。
    func show(_ item: FileItem?, context: PresentationContext?) {
        guard let item else {
            previewView?.previewItem = nil
            shownURL = nil
            previewBox.isHidden = true
            nameLabel.isHidden = true
            infoLabel.isHidden = true
            infoHeader.isHidden = true
            createdLabel.isHidden = true
            modifiedLabel.isHidden = true
            tagsHeader.isHidden = true
            tagsLabel.isHidden = true
            moreButton.isHidden = true
            messageLabel.isHidden = false
            messageLabel.stringValue = String(localized: "Select a file to preview.")
            return
        }

        previewBox.isHidden = false
        nameLabel.isHidden = false
        infoLabel.isHidden = false
        infoHeader.isHidden = false
        tagsHeader.isHidden = false
        moreButton.isHidden = false
        messageLabel.isHidden = true

        // 0 字节的文件在 Quick Look 里只会回退成"该类型的默认图标"（比如 PDF 显示成 Edge 图标），
        // 那种画面会让人以为预览坏了，所以直接说明没有内容可预览。
        let hasPreview = (item.size ?? 1) > 0
        noPreviewLabel.isHidden = hasPreview
        noPreviewLabel.stringValue = String(localized: "No preview available")
        previewView?.isHidden = !hasPreview
        if !hasPreview {
            previewView?.previewItem = nil
            shownURL = nil
        } else if shownURL?.isSameItem(as: item.url) != true {
            previewView?.previewItem = item.url as NSURL
            shownURL = item.url
        }

        nameLabel.stringValue = item.displayName(showExtensions: context?.showExtensions ?? false)

        var info: [String] = [item.kind]
        if let size = item.size { info.append(Format.bytes(size)) }
        infoLabel.stringValue = info.joined(separator: " · ")

        infoHeader.stringValue = String(localized: "Info")
        if let created = item.created {
            createdLabel.isHidden = false
            createdLabel.stringValue = String(localized: "Created \(Format.date(created))")
        } else {
            createdLabel.isHidden = true
        }
        if let modified = item.modified {
            modifiedLabel.isHidden = false
            modifiedLabel.stringValue = String(localized: "Modified \(Format.date(modified))")
        } else {
            modifiedLabel.isHidden = true
        }
        infoHeader.isHidden = createdLabel.isHidden && modifiedLabel.isHidden

        tagsHeader.stringValue = String(localized: "Tags")
        let tags = item.tags
        if tags.isEmpty {
            tagsLabel.isHidden = true
            tagsHeader.isHidden = true
        } else {
            tagsLabel.isHidden = false
            // 每个标签前面带一个对应颜色的小圆点，和访达的标签胶囊一个观感。
            let text = NSMutableAttributedString()
            let font = NSFont.systemFont(ofSize: 11)
            for (index, tag) in tags.enumerated() {
                if index > 0 { text.append(NSAttributedString(string: "\n")) }
                let dot = NSTextAttachment()
                dot.image = FinderTags.dotImage(for: tag.color, diameter: 9)
                text.append(NSAttributedString(attachment: dot))
                text.append(NSAttributedString(string: " " + tag.displayName,
                                               attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor]))
            }
            tagsLabel.attributedStringValue = text
        }

        needsLayout = true
    }
}
