import AppKit
import Foundation

/// 会话列表浮窗，采用 Apple HIG 毛玻璃卡片设计，无条目数量上限（支持滚动查看全部会话）
public final class SessionTrayWindow: NSPanel {
    public var onToggleFilter: (() -> Void)?
    public var onTogglePin: (() -> Void)?
    public var onClose: (() -> Void)?
    public var onSelectSession: ((SessionInfo) -> Void)?
    public var onCopySessionId: ((SessionInfo) -> Void)?

    private let glassView = NSVisualEffectView()
    private let titleLabel = NSTextField(labelWithString: "Antigravity 会话")
    private let summaryLabel = NSTextField(labelWithString: "")
    private let filterButton = NSButton(title: "仅活跃", target: nil, action: nil)
    private let pinButton = NSButton(title: "📌", target: nil, action: nil)
    private let closeButton = NSButton(title: "✕", target: nil, action: nil)

    private let scrollView = NSScrollView()
    private let stackView = NSStackView()
    private let emptyContainer = NSView()
    private let emptyLabel = NSTextField(labelWithString: "嘟嘟正在打盹 · 暂无运行中会话")
    private let showAllButton = NSButton(title: "查看最近会话", target: nil, action: nil)

    private var trayWidth: CGFloat = 360
    private var lastSessions: [SessionInfo] = []
    private var showIdleSessions = false
    private var isPinned = false

    public init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 180),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false

        setupUI()
    }

    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }

    public func setAlwaysOnTop(_ onTop: Bool) {
        level = onTop ? .floating : .normal
        isFloatingPanel = onTop
    }

    private func setupUI() {
        glassView.material = .popover
        glassView.blendingMode = .behindWindow
        glassView.state = .active
        glassView.wantsLayer = true
        glassView.layer?.cornerRadius = 14
        glassView.layer?.masksToBounds = true
        glassView.layer?.borderWidth = 0.5
        glassView.layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.14).cgColor
        contentView = glassView

        let header = NSView()
        header.translatesAutoresizingMaskIntoConstraints = false
        glassView.addSubview(header)

        titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        titleLabel.textColor = .labelColor
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(titleLabel)

        summaryLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        summaryLabel.textColor = .secondaryLabelColor
        summaryLabel.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(summaryLabel)

        filterButton.bezelStyle = .rounded
        filterButton.controlSize = .small
        filterButton.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        filterButton.target = self
        filterButton.action = #selector(handleFilterTap)
        filterButton.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(filterButton)

        pinButton.isBordered = false
        pinButton.font = NSFont.systemFont(ofSize: 12)
        pinButton.toolTip = "固定/取消固定会话面板"
        pinButton.target = self
        pinButton.action = #selector(handlePinTap)
        pinButton.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(pinButton)

        closeButton.isBordered = false
        closeButton.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        closeButton.toolTip = "收起面板"
        closeButton.target = self
        closeButton.action = #selector(handleCloseTap)
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(closeButton)

        let divider = NSBox()
        divider.boxType = .separator
        divider.translatesAutoresizingMaskIntoConstraints = false
        glassView.addSubview(divider)

        stackView.orientation = .vertical
        stackView.alignment = .leading
        stackView.spacing = 3
        stackView.edgeInsets = NSEdgeInsets(top: 5, left: 8, bottom: 6, right: 8)
        stackView.translatesAutoresizingMaskIntoConstraints = false

        let docView = FlippedDocumentView()
        docView.translatesAutoresizingMaskIntoConstraints = false
        docView.addSubview(stackView)
        NSLayoutConstraint.activate([
            stackView.topAnchor.constraint(equalTo: docView.topAnchor),
            stackView.leadingAnchor.constraint(equalTo: docView.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: docView.trailingAnchor),
            stackView.bottomAnchor.constraint(equalTo: docView.bottomAnchor),
            stackView.widthAnchor.constraint(equalTo: docView.widthAnchor),
        ])

        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.documentView = docView
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        glassView.addSubview(scrollView)

        NSLayoutConstraint.activate([
            docView.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),
        ])

        emptyContainer.translatesAutoresizingMaskIntoConstraints = false
        emptyLabel.font = NSFont.systemFont(ofSize: 12)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false

        showAllButton.bezelStyle = .rounded
        showAllButton.controlSize = .small
        showAllButton.font = NSFont.systemFont(ofSize: 11)
        showAllButton.target = self
        showAllButton.action = #selector(handleFilterTap)
        showAllButton.translatesAutoresizingMaskIntoConstraints = false

        emptyContainer.addSubview(emptyLabel)
        emptyContainer.addSubview(showAllButton)
        glassView.addSubview(emptyContainer)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: glassView.topAnchor, constant: 8),
            header.leadingAnchor.constraint(equalTo: glassView.leadingAnchor, constant: 12),
            header.trailingAnchor.constraint(equalTo: glassView.trailingAnchor, constant: -10),
            header.heightAnchor.constraint(equalToConstant: 26),

            titleLabel.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            summaryLabel.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 6),
            summaryLabel.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            closeButton.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            closeButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 22),

            pinButton.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -2),
            pinButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            pinButton.widthAnchor.constraint(equalToConstant: 24),

            filterButton.trailingAnchor.constraint(equalTo: pinButton.leadingAnchor, constant: -6),
            filterButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            divider.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 6),
            divider.leadingAnchor.constraint(equalTo: glassView.leadingAnchor, constant: 10),
            divider.trailingAnchor.constraint(equalTo: glassView.trailingAnchor, constant: -10),

            scrollView.topAnchor.constraint(equalTo: divider.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: glassView.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: glassView.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: glassView.bottomAnchor),

            emptyContainer.topAnchor.constraint(equalTo: divider.bottomAnchor),
            emptyContainer.leadingAnchor.constraint(equalTo: glassView.leadingAnchor),
            emptyContainer.trailingAnchor.constraint(equalTo: glassView.trailingAnchor),
            emptyContainer.bottomAnchor.constraint(equalTo: glassView.bottomAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: emptyContainer.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: emptyContainer.centerYAnchor, constant: -14),

            showAllButton.topAnchor.constraint(equalTo: emptyLabel.bottomAnchor, constant: 8),
            showAllButton.centerXAnchor.constraint(equalTo: emptyContainer.centerXAnchor),
        ])
    }

    public func update(
        sessions: [SessionInfo],
        showIdle: Bool,
        pinned: Bool,
        anchorFrame: NSRect
    ) {
        lastSessions = sessions
        showIdleSessions = showIdle
        isPinned = pinned

        filterButton.title = showIdle ? "全部最近" : "仅活跃"
        pinButton.alphaValue = pinned ? 1.0 : 0.45

        let activeCount = sessions.filter { $0.status.isAttention }.count
        summaryLabel.stringValue = activeCount > 0 ? "(\(activeCount) 活跃)" : "(空闲)"

        let visibleSessions = showIdle
            ? sessions
            : sessions.filter { $0.status.isAttention }

        for view in stackView.arrangedSubviews {
            stackView.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        if visibleSessions.isEmpty {
            scrollView.isHidden = true
            emptyContainer.isHidden = false
            emptyLabel.stringValue = showIdle ? "暂未发现本地 Antigravity 会话" : "嘟嘟正在打盹 · 暂无运行中会话"
            showAllButton.isHidden = showIdle || sessions.isEmpty
            resizeAndAnchor(desiredHeight: 120, anchorFrame: anchorFrame)
            return
        }

        scrollView.isHidden = false
        emptyContainer.isHidden = true

        for session in visibleSessions {
            let row = SessionRowView(session: session)
            row.onClick = { [weak self] in
                self?.onSelectSession?(session)
            }
            row.onCopyId = { [weak self] in
                self?.onCopySessionId?(session)
            }
            row.translatesAutoresizingMaskIntoConstraints = false
            stackView.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stackView.widthAnchor, constant: -16).isActive = true
        }

        let contentHeight = CGFloat(visibleSessions.count) * 30.0 + CGFloat(max(0, visibleSessions.count - 1)) * 3.0 + 12.0
        let desiredHeight = min(400.0, max(78.0, 42.0 + contentHeight))
        resizeAndAnchor(desiredHeight: desiredHeight, anchorFrame: anchorFrame)
    }

    public func reposition(anchorFrame: NSRect) {
        resizeAndAnchor(desiredHeight: frame.height, anchorFrame: anchorFrame)
    }

    private func resizeAndAnchor(desiredHeight: CGFloat, anchorFrame: NSRect) {
        let vf = ScreenGeometry.screenVisibleFrame(
            forAnchor: anchorFrame,
            screens: NSScreen.screens.map { ($0.frame, $0.visibleFrame) }
        ) ?? NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let rect = ScreenGeometry.trayFrameBelow(
            anchorFrame: anchorFrame,
            trayWidth: trayWidth,
            desiredHeight: desiredHeight,
            visibleFrame: vf
        )
        setFrame(rect, display: true)
    }

    @objc private func handleFilterTap() { onToggleFilter?() }
    @objc private func handlePinTap() { onTogglePin?() }
    @objc private func handleCloseTap() { onClose?() }
}

private final class FlippedDocumentView: NSView {
    override var isFlipped: Bool { true }
}

/// 单行会话卡片，支持悬停高亮、点击唤醒 Antigravity 和右键菜单
private final class SessionRowView: NSView {
    var onClick: (() -> Void)?
    var onCopyId: (() -> Void)?

    private let session: SessionInfo
    private let badgeView = NSView()
    private var tracking: NSTrackingArea?
    private var isHovered = false {
        didSet { updateBackground() }
    }

    init(session: SessionInfo) {
        self.session = session
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 7
        layer?.borderWidth = 0.5
        updateBackground()
        setupContent()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = tracking {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    override func mouseUp(with event: NSEvent) {
        onClick?()
    }

    override func rightMouseDown(with event: NSEvent) {
        let menu = NSMenu()
        let openItem = NSMenuItem(title: "打开 Antigravity", action: #selector(handleOpen), keyEquivalent: "")
        openItem.target = self
        let copyItem = NSMenuItem(title: "复制会话 ID (\(session.shortId))", action: #selector(handleCopy), keyEquivalent: "")
        copyItem.target = self
        menu.addItem(openItem)
        menu.addItem(copyItem)
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    @objc private func handleOpen() { onClick?() }
    @objc private func handleCopy() { onCopyId?() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateBackground()
    }

    private func updateBackground() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let isUrgent = session.status == .waitingApproval || session.status == .failed
            if isHovered {
                layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.08).cgColor
                layer?.borderColor = session.status.badgeColor.withAlphaComponent(0.45).cgColor
            } else if isUrgent {
                layer?.backgroundColor = session.status.badgeColor.withAlphaComponent(0.10).cgColor
                layer?.borderColor = session.status.badgeColor.withAlphaComponent(0.35).cgColor
            } else {
                layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.035).cgColor
                layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.08).cgColor
            }
            badgeView.layer?.backgroundColor = session.status.badgeFillColor.cgColor
            badgeView.layer?.borderColor = session.status.badgeColor.withAlphaComponent(0.32).cgColor
        }
    }

    private func setupContent() {
        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 3.5
        dot.layer?.backgroundColor = session.status.badgeColor.cgColor
        dot.translatesAutoresizingMaskIntoConstraints = false
        addSubview(dot)

        let titleField = NSTextField(labelWithString: session.title)
        titleField.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        titleField.textColor = .labelColor
        titleField.lineBreakMode = .byTruncatingTail
        titleField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleField.translatesAutoresizingMaskIntoConstraints = false
        addSubview(titleField)

        badgeView.wantsLayer = true
        badgeView.layer?.cornerRadius = 5
        badgeView.layer?.borderWidth = 0.5
        badgeView.setContentCompressionResistancePriority(.required, for: .horizontal)
        badgeView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(badgeView)

        let badgeLabel = NSTextField(labelWithString: session.status.label)
        badgeLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
        badgeLabel.textColor = session.status.badgeTextColor
        badgeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        badgeLabel.translatesAutoresizingMaskIntoConstraints = false
        badgeView.addSubview(badgeLabel)

        let timeField = NSTextField(labelWithString: Self.relativeTime(from: session.updatedAt))
        timeField.font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular)
        timeField.textColor = .tertiaryLabelColor
        timeField.setContentCompressionResistancePriority(.required, for: .horizontal)
        timeField.translatesAutoresizingMaskIntoConstraints = false
        addSubview(timeField)

        var tipParts = [session.title]
        let statusLine = (!session.detailText.isEmpty && session.detailText != session.status.label)
            ? "状态：\(session.status.label) · \(session.detailText)"
            : "状态：\(session.status.label)"
        tipParts.append(statusLine)
        if !session.projectName.isEmpty {
            tipParts.append("项目：\(session.projectName)")
        }
        self.toolTip = tipParts.joined(separator: "\n")

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 30),

            dot.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            dot.centerYAnchor.constraint(equalTo: centerYAnchor),
            dot.widthAnchor.constraint(equalToConstant: 7),
            dot.heightAnchor.constraint(equalToConstant: 7),

            titleField.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 6),
            titleField.centerYAnchor.constraint(equalTo: centerYAnchor),
            titleField.trailingAnchor.constraint(lessThanOrEqualTo: badgeView.leadingAnchor, constant: -6),

            badgeView.trailingAnchor.constraint(equalTo: timeField.leadingAnchor, constant: -6),
            badgeView.centerYAnchor.constraint(equalTo: centerYAnchor),
            badgeView.heightAnchor.constraint(equalToConstant: 18),

            badgeLabel.leadingAnchor.constraint(equalTo: badgeView.leadingAnchor, constant: 6),
            badgeLabel.trailingAnchor.constraint(equalTo: badgeView.trailingAnchor, constant: -6),
            badgeLabel.centerYAnchor.constraint(equalTo: badgeView.centerYAnchor),

            timeField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            timeField.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    private static func relativeTime(from date: Date) -> String {
        let sec = max(0, Int(Date().timeIntervalSince(date)))
        if sec < 60 { return "刚刚" }
        if sec < 3600 { return "\(sec / 60)m" }
        if sec < 86400 { return "\(sec / 3600)h" }
        return "\(sec / 86400)d"
    }
}
