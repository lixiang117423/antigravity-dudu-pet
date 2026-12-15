import AppKit
import Foundation

/// 会话列表浮窗，采用 Apple Liquid Glass 卡片设计，无条目数量上限（支持原生边缘拖拽缩放与字体大小调节）
public final class SessionTrayWindow: NSPanel, NSWindowDelegate {
    public var onToggleFilter: (() -> Void)?
    public var onSelectSession: ((SessionInfo) -> Void)?
    public var onCopySessionId: ((SessionInfo) -> Void)?
    public var onResizeChanged: ((CGFloat?, CGFloat?) -> Void)?

    public var usesNativeLiquidGlass: Bool { glassSurface.usesNativeLiquidGlass }
    public var currentFontSize: TrayFontSize { fontSize }
    public var currentTrayWidth: CGFloat { effectiveTrayWidth }
    public var effectiveTrayWidth: CGFloat {
        if let w = customWidth {
            return max(Self.minTrayWidth, min(Self.maxTrayWidth, w))
        }
        return trayWidth
    }
    public var hasCustomSize: Bool { customWidth != nil || customHeight != nil }
    public var currentCustomWidth: CGFloat? { customWidth }
    public var currentCustomHeight: CGFloat? { customHeight }
    public var visibleRowCount: Int {
        stackView.arrangedSubviews.filter { $0 is SessionRowView }.count
    }
    public var rowBadgeHasFillFlags: [Bool] {
        stackView.arrangedSubviews.compactMap { ($0 as? SessionRowView)?.hasVisibleBadgeFill }
    }
    public var rootContentViewIsPlainContainer: Bool {
        guard let cv = contentView else { return false }
        if cv is NSVisualEffectView { return false }
        if #available(macOS 26.0, *), cv is NSGlassEffectView { return false }
        return true
    }
    public var headerButtonTitles: [String] {
        headerView.subviews.compactMap { ($0 as? NSButton)?.title }
    }
    public var firstRowObjectIdentifier: ObjectIdentifier? {
        stackView.arrangedSubviews.first(where: { $0 is SessionRowView }).map(ObjectIdentifier.init)
    }
    public var currentScrollOriginY: CGFloat {
        scrollView.contentView.bounds.origin.y
    }
    public func firstRowHitTestAcceptsFirstMouse() -> Bool {
        rootContainer.layoutSubtreeIfNeeded()
        guard let row = stackView.arrangedSubviews.first(where: { $0 is SessionRowView }) as? SessionRowView else {
            return false
        }
        let localCenter = NSPoint(x: row.bounds.midX, y: row.bounds.midY)
        let centerInRowSuperview = row.convert(localCenter, to: row.superview)
        guard let hitOnRow = row.hitTest(centerInRowSuperview), hitOnRow === row else {
            return false
        }
        if let containerSuperview = glassSurface.contentView.superview {
            let centerInContainerSuperview = row.convert(localCenter, to: containerSuperview)
            guard let hitInContainer = glassSurface.contentView.hitTest(centerInContainerSuperview),
                  hitInContainer === row else {
                return false
            }
        }
        if let rootSuperview = rootContainer.superview {
            let centerInRootSuperview = row.convert(localCenter, to: rootSuperview)
            guard rootContainer.hitTest(centerInRootSuperview) === row else {
                return false
            }
        }
        return row.acceptsFirstMouse(for: nil)
    }
    public func scrollToYForTesting(_ y: CGFloat) {
        rootContainer.layoutSubtreeIfNeeded()
        scrollView.documentView?.layoutSubtreeIfNeeded()
        let docHeight = scrollView.documentView?.bounds.height ?? 0
        let clipHeight = scrollView.contentView.bounds.height
        let clampedY = max(0, min(max(0, docHeight - clipHeight), y))
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: clampedY))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    private struct RenderedRowSignature: Equatable {
        let id: String
        let title: String
        let projectName: String
        let status: SessionStatus
        let detailText: String
        let relativeTime: String
    }

    private struct PendingTrayUpdate {
        let sessions: [SessionInfo]
        let showIdle: Bool
        let pinned: Bool
        let anchorFrame: NSRect
    }

    private static let minTrayWidth: CGFloat = 1
    private static let maxTrayWidth: CGFloat = 760
    private static let maxCustomTrayHeight: CGFloat = 860
    private static let minTrayHeight: CGFloat = 78

    private let rootContainer = TrayRootView()
    private let glassSurface = LiquidGlassSurface(
        cornerRadius: 18,
        interactive: false,
        fallbackMaterial: .popover,
        usesAutoLayoutContent: false
    )
    private let headerView = NSView()
    private let titleLabel = NSTextField(labelWithString: "Antigravity 会话")
    private let summaryLabel = NSTextField(labelWithString: "")
    private let filterButton = FirstMouseButton(title: "仅活跃", target: nil, action: nil)

    private let scrollView = NSScrollView()
    private let stackView = NSStackView()
    private let emptyContainer = NSView()
    private let emptyLabel = NSTextField(labelWithString: "嘟嘟正在打盹 · 暂无运行中会话")
    private let showAllButton = FirstMouseButton(title: "查看最近会话", target: nil, action: nil)

    private var headerHeightConstraint: NSLayoutConstraint?
    private var fontSize: TrayFontSize = .medium
    private var trayWidth: CGFloat = TrayFontSize.medium.trayWidth
    private var customWidth: CGFloat?
    private var customHeight: CGFloat?
    private var manualHorizontalOffset: CGFloat = 0
    private var isResizing = false
    private var isTrackingRowClick = false
    private var pendingUpdate: PendingTrayUpdate?
    private var lastRenderedRows: [RenderedRowSignature] = []
    private var lastRenderedFontSize: TrayFontSize?
    private var lastRenderedShowIdle: Bool?
    private var lastRenderedWasEmpty: Bool?
    private var lastRenderedEmptyText: String = ""
    private var lastRenderedShowAllHidden: Bool = true
    private var liveResizeStartFrame: NSRect = .zero
    private var lastAnchorFrame: NSRect = .zero
    private var lastAutoHeight: CGFloat = 180
    private var lastSessions: [SessionInfo] = []
    private var showIdleSessions = false

    public init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: TrayFontSize.medium.trayWidth, height: 180),
            styleMask: [.titled, .fullSizeContentView, .resizable, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isOpaque = false
        backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.005)
        hasShadow = true
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovable = false
        isMovableByWindowBackground = false
        standardWindowButton(.closeButton)?.isHidden = true
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
        delegate = self
        minSize = NSSize(width: Self.minTrayWidth, height: Self.minTrayHeight)
        maxSize = NSSize(width: Self.maxTrayWidth, height: Self.maxCustomTrayHeight)

        setupUI()
        invalidateShadow()
    }

    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }

    public func setAlwaysOnTop(_ onTop: Bool) {
        level = onTop ? .floating : .normal
        isFloatingPanel = onTop
    }

    private func setupUI() {
        rootContainer.frame = NSRect(origin: .zero, size: frame.size)
        rootContainer.autoresizingMask = [.width, .height]
        rootContainer.onEdgeDragStart = { [weak self] in
            self?.isResizing = true
        }
        rootContainer.onEdgeDragDelta = { [weak self] edge, startFrame, delta in
            self?.handleInnerEdgeResize(edge: edge, startFrame: startFrame, delta: delta)
        }
        rootContainer.onEdgeDragEnd = { [weak self] in
            guard let self = self else { return }
            self.isResizing = false
            self.onResizeChanged?(self.customWidth, self.customHeight)
            self.invalidateShadow()
            self.invalidateCursorRects(for: self.rootContainer)
        }
        rootContainer.onDoubleClickEdge = { [weak self] in
            guard let self = self else { return }
            self.setCustomSize(width: nil, height: nil)
            self.onResizeChanged?(nil, nil)
            if self.lastAnchorFrame.width > 0 {
                self.resizeAndAnchor(desiredHeight: self.lastAutoHeight, anchorFrame: self.lastAnchorFrame)
            }
        }
        contentView = rootContainer

        let hostView = glassSurface.hostView
        hostView.frame = rootContainer.bounds
        hostView.autoresizingMask = [.width, .height]
        rootContainer.addSubview(hostView)

        let container = glassSurface.contentView
        container.frame = hostView.bounds

        headerView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(headerView)

        titleLabel.font = NSFont.systemFont(ofSize: fontSize.headerTitleSize, weight: .semibold)
        titleLabel.textColor = .labelColor
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        headerView.addSubview(titleLabel)

        summaryLabel.font = NSFont.monospacedDigitSystemFont(ofSize: fontSize.headerMetaSize, weight: .regular)
        summaryLabel.textColor = .secondaryLabelColor
        summaryLabel.lineBreakMode = .byTruncatingTail
        summaryLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        summaryLabel.translatesAutoresizingMaskIntoConstraints = false
        headerView.addSubview(summaryLabel)

        filterButton.bezelStyle = .rounded
        filterButton.controlSize = .small
        filterButton.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        filterButton.target = self
        filterButton.action = #selector(handleFilterTap)
        filterButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        filterButton.translatesAutoresizingMaskIntoConstraints = false
        headerView.addSubview(filterButton)

        let divider = NSBox()
        divider.boxType = .separator
        divider.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(divider)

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
        container.addSubview(scrollView)

        NSLayoutConstraint.activate([
            docView.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),
        ])

        emptyContainer.translatesAutoresizingMaskIntoConstraints = false
        emptyLabel.font = NSFont.systemFont(ofSize: fontSize.emptyLabelSize)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false

        showAllButton.bezelStyle = .rounded
        showAllButton.controlSize = .small
        showAllButton.font = NSFont.systemFont(ofSize: fontSize.headerMetaSize)
        showAllButton.target = self
        showAllButton.action = #selector(handleFilterTap)
        showAllButton.translatesAutoresizingMaskIntoConstraints = false

        emptyContainer.addSubview(emptyLabel)
        emptyContainer.addSubview(showAllButton)
        container.addSubview(emptyContainer)

        let hdrH = headerView.heightAnchor.constraint(equalToConstant: fontSize.headerHeight)
        headerHeightConstraint = hdrH

        NSLayoutConstraint.activate([
            headerView.topAnchor.constraint(equalTo: container.topAnchor, constant: 8),
            headerView.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            headerView.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -10),
            hdrH,

            titleLabel.leadingAnchor.constraint(equalTo: headerView.leadingAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),

            summaryLabel.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 6),
            summaryLabel.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
            summaryLabel.trailingAnchor.constraint(lessThanOrEqualTo: filterButton.leadingAnchor, constant: -6),

            filterButton.trailingAnchor.constraint(equalTo: headerView.trailingAnchor),
            filterButton.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),

            divider.topAnchor.constraint(equalTo: headerView.bottomAnchor, constant: 6),
            divider.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),
            divider.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -10),

            scrollView.topAnchor.constraint(equalTo: divider.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: container.bottomAnchor),

            emptyContainer.topAnchor.constraint(equalTo: divider.bottomAnchor),
            emptyContainer.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            emptyContainer.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            emptyContainer.bottomAnchor.constraint(equalTo: container.bottomAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: emptyContainer.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: emptyContainer.centerYAnchor, constant: -14),

            showAllButton.topAnchor.constraint(equalTo: emptyLabel.bottomAnchor, constant: 8),
            showAllButton.centerXAnchor.constraint(equalTo: emptyContainer.centerXAnchor),
        ])

        setupResizeGrip(in: container)
        applyFontSize(fontSize)
    }

    private func setupResizeGrip(in container: NSView) {
        let grip = ResizeGripIndicatorView()
        grip.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(grip)
        NSLayoutConstraint.activate([
            grip.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            grip.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            grip.widthAnchor.constraint(equalToConstant: 14),
            grip.heightAnchor.constraint(equalToConstant: 14),
        ])
    }

    public func setFontSize(_ newSize: TrayFontSize) {
        applyFontSize(newSize)
    }

    public func setCustomSize(width: CGFloat?, height: CGFloat?) {
        customWidth = width.map { max(Self.minTrayWidth, min(Self.maxTrayWidth, $0)) }
        customHeight = height.map { max(Self.minTrayHeight, min(Self.maxCustomTrayHeight, $0)) }
        if customWidth == nil {
            manualHorizontalOffset = 0
        }
    }

    // MARK: - NSWindowDelegate (Native WindowServer Live Resize)

    public func windowWillStartLiveResize(_ notification: Notification) {
        isResizing = true
        liveResizeStartFrame = frame
    }

    public func windowDidResize(_ notification: Notification) {
        guard isResizing else { return }
        if abs(frame.width - liveResizeStartFrame.width) > 0.5 {
            customWidth = max(Self.minTrayWidth, min(Self.maxTrayWidth, frame.width))
            if lastAnchorFrame.width > 0 {
                manualHorizontalOffset = frame.midX - lastAnchorFrame.midX
            }
        }
        if abs(frame.height - liveResizeStartFrame.height) > 0.5 {
            customHeight = max(Self.minTrayHeight, min(Self.maxCustomTrayHeight, frame.height))
        }
    }

    public func windowDidEndLiveResize(_ notification: Notification) {
        isResizing = false
        onResizeChanged?(customWidth, customHeight)
        if lastAnchorFrame.width > 0 && abs(frame.maxY - liveResizeStartFrame.maxY) > 1.0 {
            resizeAndAnchor(desiredHeight: customHeight ?? lastAutoHeight, anchorFrame: lastAnchorFrame)
        } else {
            invalidateShadow()
            invalidateCursorRects(for: rootContainer)
        }
    }

    private func handleInnerEdgeResize(edge: ScreenGeometry.TrayResizeEdge, startFrame: NSRect, delta: NSPoint) {
        let vf = ScreenGeometry.screenVisibleFrame(
            forAnchor: startFrame,
            screens: NSScreen.screens.map { ($0.frame, $0.visibleFrame) }
        ) ?? NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let newFrame = ScreenGeometry.resizedTrayFrame(
            edge: edge,
            startFrame: startFrame,
            delta: delta,
            minSize: NSSize(width: Self.minTrayWidth, height: Self.minTrayHeight),
            maxSize: NSSize(width: Self.maxTrayWidth, height: Self.maxCustomTrayHeight),
            visibleFrame: vf
        )
        setFrame(newFrame, display: true)

        if edge.affectsWidth {
            customWidth = newFrame.width
            if lastAnchorFrame.width > 0 {
                manualHorizontalOffset = newFrame.midX - lastAnchorFrame.midX
            }
        }
        if edge.affectsHeight {
            customHeight = newFrame.height
        }
    }

    private func applyFontSize(_ newSize: TrayFontSize) {
        fontSize = newSize
        trayWidth = newSize.trayWidth
        minSize = NSSize(width: Self.minTrayWidth, height: Self.minTrayHeight)
        if let w = customWidth {
            customWidth = max(Self.minTrayWidth, min(Self.maxTrayWidth, w))
        }
        headerHeightConstraint?.constant = newSize.headerHeight
        titleLabel.font = NSFont.systemFont(ofSize: newSize.headerTitleSize, weight: .semibold)
        summaryLabel.font = NSFont.monospacedDigitSystemFont(ofSize: newSize.headerMetaSize, weight: .regular)
        emptyLabel.font = NSFont.systemFont(ofSize: newSize.emptyLabelSize)
        showAllButton.font = NSFont.systemFont(ofSize: newSize.headerMetaSize)
    }

    public func update(
        sessions: [SessionInfo],
        showIdle: Bool,
        pinned: Bool,
        anchorFrame: NSRect
    ) {
        if isTrackingRowClick {
            pendingUpdate = PendingTrayUpdate(
                sessions: sessions,
                showIdle: showIdle,
                pinned: pinned,
                anchorFrame: anchorFrame
            )
            return
        }

        lastAnchorFrame = anchorFrame
        lastSessions = sessions
        showIdleSessions = showIdle

        filterButton.title = showIdle ? "全部最近" : "仅活跃"

        let activeCount = sessions.filter { $0.status.isAttention }.count
        summaryLabel.stringValue = activeCount > 0 ? "(\(activeCount) 活跃)" : "(空闲)"

        let visibleSessions = showIdle
            ? sessions
            : sessions.filter { $0.status.isAttention }

        if visibleSessions.isEmpty {
            let emptyText = showIdle ? "暂未发现本地 Antigravity 会话" : "嘟嘟正在打盹 · 暂无运行中会话"
            let hideShowAll = showIdle || sessions.isEmpty
            let needsEmptyUpdate =
                lastRenderedWasEmpty != true ||
                lastRenderedEmptyText != emptyText ||
                lastRenderedShowAllHidden != hideShowAll ||
                lastRenderedFontSize != fontSize
            if needsEmptyUpdate {
                for view in stackView.arrangedSubviews {
                    stackView.removeArrangedSubview(view)
                    view.removeFromSuperview()
                }
                scrollView.isHidden = true
                emptyContainer.isHidden = false
                emptyLabel.stringValue = emptyText
                showAllButton.isHidden = hideShowAll
                lastRenderedRows = []
                lastRenderedWasEmpty = true
                lastRenderedEmptyText = emptyText
                lastRenderedShowAllHidden = hideShowAll
                lastRenderedFontSize = fontSize
                lastRenderedShowIdle = showIdle
            }
            lastAutoHeight = 120
            if !isResizing {
                resizeAndAnchor(desiredHeight: customHeight ?? lastAutoHeight, anchorFrame: anchorFrame)
            }
            return
        }

        let now = Date()
        let signatures = visibleSessions.map { session in
            RenderedRowSignature(
                id: session.id,
                title: session.title,
                projectName: session.projectName,
                status: session.status,
                detailText: session.detailText,
                relativeTime: SessionRowView.relativeTime(from: session.updatedAt, now: now)
            )
        }

        let needsRowRebuild =
            lastRenderedWasEmpty != false ||
            signatures != lastRenderedRows ||
            lastRenderedFontSize != fontSize ||
            lastRenderedShowIdle != showIdle

        var insertedIdleDivider = false
        if needsRowRebuild {
            let savedScrollY = scrollView.contentView.bounds.origin.y

            NSAnimationContext.beginGrouping()
            NSAnimationContext.current.duration = 0

            for view in stackView.arrangedSubviews {
                stackView.removeArrangedSubview(view)
                view.removeFromSuperview()
            }

            scrollView.isHidden = false
            emptyContainer.isHidden = true

            var sawNonIdleRow = false
            for session in visibleSessions {
                if session.status == .idle {
                    if sawNonIdleRow && !insertedIdleDivider {
                        let sep = IdleSectionDividerView()
                        sep.translatesAutoresizingMaskIntoConstraints = false
                        stackView.addArrangedSubview(sep)
                        sep.widthAnchor.constraint(equalTo: stackView.widthAnchor, constant: -24).isActive = true
                        insertedIdleDivider = true
                    }
                } else {
                    sawNonIdleRow = true
                }

                let row = SessionRowView(session: session, fontSize: fontSize)
                row.onClick = { [weak self] in
                    self?.onSelectSession?(session)
                }
                row.onCopyId = { [weak self] in
                    self?.onCopySessionId?(session)
                }
                row.onPressStateChanged = { [weak self] pressed in
                    self?.handleRowPressStateChanged(pressed)
                }
                row.translatesAutoresizingMaskIntoConstraints = false
                stackView.addArrangedSubview(row)
                row.widthAnchor.constraint(equalTo: stackView.widthAnchor, constant: -16).isActive = true
            }

            lastRenderedRows = signatures
            lastRenderedFontSize = fontSize
            lastRenderedShowIdle = showIdle
            lastRenderedWasEmpty = false
            lastRenderedEmptyText = ""
            lastRenderedShowAllHidden = true

            NSAnimationContext.endGrouping()

            let rowsHeight = visibleSessions.reduce(CGFloat(0)) { partial, session in
                let hasProject = !session.projectName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                return partial + (hasProject ? fontSize.rowHeightWithProject : fontSize.rowHeight)
            }
            let dividerExtra: CGFloat = insertedIdleDivider ? 7.0 : 0.0
            let contentHeight = rowsHeight + CGFloat(max(0, visibleSessions.count - 1)) * 3.0 + dividerExtra + 12.0
            lastAutoHeight = min(fontSize.maxTrayHeight, max(Self.minTrayHeight, fontSize.headerHeight + 16.0 + contentHeight))
            if !isResizing {
                resizeAndAnchor(desiredHeight: customHeight ?? lastAutoHeight, anchorFrame: anchorFrame)
            }

            rootContainer.layoutSubtreeIfNeeded()
            scrollView.documentView?.layoutSubtreeIfNeeded()
            let docHeight = scrollView.documentView?.bounds.height ?? 0
            let clipHeight = scrollView.contentView.bounds.height
            let restoredY = max(0, min(max(0, docHeight - clipHeight), savedScrollY))
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: restoredY))
            scrollView.reflectScrolledClipView(scrollView.contentView)
        } else {
            if !isResizing {
                resizeAndAnchor(desiredHeight: customHeight ?? lastAutoHeight, anchorFrame: anchorFrame)
            }
        }
    }

    private func handleRowPressStateChanged(_ pressed: Bool) {
        isTrackingRowClick = pressed
        if !pressed, let pending = pendingUpdate {
            pendingUpdate = nil
            DispatchQueue.main.async { [weak self] in
                guard let self = self, !self.isTrackingRowClick else { return }
                self.update(
                    sessions: pending.sessions,
                    showIdle: pending.showIdle,
                    pinned: pending.pinned,
                    anchorFrame: pending.anchorFrame
                )
            }
        }
    }

    public func reposition(anchorFrame: NSRect) {
        lastAnchorFrame = anchorFrame
        if !isResizing {
            resizeAndAnchor(desiredHeight: customHeight ?? frame.height, anchorFrame: anchorFrame)
        }
    }

    private func resizeAndAnchor(desiredHeight: CGFloat, anchorFrame: NSRect) {
        let vf = ScreenGeometry.screenVisibleFrame(
            forAnchor: anchorFrame,
            screens: NSScreen.screens.map { ($0.frame, $0.visibleFrame) }
        ) ?? NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let rect = ScreenGeometry.trayFrameBelow(
            anchorFrame: anchorFrame,
            trayWidth: effectiveTrayWidth,
            desiredHeight: desiredHeight,
            visibleFrame: vf,
            horizontalOffset: customWidth != nil ? manualHorizontalOffset : 0
        )
        let frameChanged =
            abs(frame.origin.x - rect.origin.x) > 0.5 ||
            abs(frame.origin.y - rect.origin.y) > 0.5 ||
            abs(frame.size.width - rect.size.width) > 0.5 ||
            abs(frame.size.height - rect.size.height) > 0.5
        if frameChanged {
            setFrame(rect, display: true)
            invalidateShadow()
            invalidateCursorRects(for: rootContainer)
        }
    }

    @objc private func handleFilterTap() { onToggleFilter?() }
}

private final class FirstMouseButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private final class FlippedDocumentView: NSView {
    override var isFlipped: Bool { true }
}

/// 单行会话卡片，支持悬停高亮、点击唤醒 Antigravity 和右键菜单
private final class SessionRowView: NSView {
    var onClick: (() -> Void)?
    var onCopyId: (() -> Void)?
    var onPressStateChanged: ((Bool) -> Void)?

    private let session: SessionInfo
    private let fontSize: TrayFontSize
    private let badgeView = NSView()
    private var tracking: NSTrackingArea?
    private var isPressed = false
    private var isHovered = false {
        didSet { updateBackground() }
    }

    var hasVisibleBadgeFill: Bool {
        guard let color = badgeView.layer?.backgroundColor else { return false }
        return color.alpha > 0.01
    }

    init(session: SessionInfo, fontSize: TrayFontSize) {
        self.session = session
        self.fontSize = fontSize
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.borderWidth = 0.5
        setupContent()
        updateBackground()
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
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        return bounds.contains(local) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        isPressed = true
        onPressStateChanged?(true)
        updateBackground()
    }

    override func mouseUp(with event: NSEvent) {
        let wasPressed = isPressed
        isPressed = false
        onPressStateChanged?(false)
        updateBackground()
        let local = convert(event.locationInWindow, from: nil)
        if wasPressed && bounds.contains(local) {
            onClick?()
        }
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
            let isIdle = session.status == .idle
            let isUrgent = session.status == .waitingApproval || session.status == .failed
            if isPressed {
                layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(isIdle ? 0.10 : 0.14).cgColor
                layer?.borderColor = isIdle
                    ? NSColor.labelColor.withAlphaComponent(0.20).cgColor
                    : session.status.badgeColor.withAlphaComponent(0.55).cgColor
            } else if isHovered {
                layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(isIdle ? 0.065 : 0.09).cgColor
                layer?.borderColor = isIdle
                    ? NSColor.labelColor.withAlphaComponent(0.14).cgColor
                    : session.status.badgeColor.withAlphaComponent(0.45).cgColor
            } else if isUrgent {
                layer?.backgroundColor = session.status.badgeColor.withAlphaComponent(0.10).cgColor
                layer?.borderColor = session.status.badgeColor.withAlphaComponent(0.35).cgColor
            } else if isIdle {
                layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.015).cgColor
                layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.04).cgColor
            } else {
                layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.05).cgColor
                layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.10).cgColor
            }
            badgeView.layer?.backgroundColor = isIdle
                ? NSColor.clear.cgColor
                : session.status.badgeFillColor.cgColor
        }
    }

    private func setupContent() {
        let isIdle = session.status == .idle
        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.cornerRadius = fontSize.dotSize / 2
        dot.layer?.backgroundColor = session.status.badgeColor.withAlphaComponent(isIdle ? 0.45 : 1.0).cgColor
        dot.translatesAutoresizingMaskIntoConstraints = false
        addSubview(dot)

        let titleField = NSTextField(labelWithString: session.title)
        titleField.font = NSFont.systemFont(ofSize: fontSize.rowTitleSize, weight: isIdle ? .regular : .medium)
        titleField.textColor = isIdle ? .secondaryLabelColor : .labelColor
        titleField.lineBreakMode = .byTruncatingTail
        titleField.maximumNumberOfLines = 1
        titleField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleField.translatesAutoresizingMaskIntoConstraints = false

        let projectText = session.projectName.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasProject = !projectText.isEmpty

        let textContainer: NSView
        if hasProject {
            let projectField = NSTextField(labelWithString: projectText)
            projectField.font = NSFont.systemFont(ofSize: fontSize.projectFontSize, weight: .regular)
            projectField.textColor = isIdle ? .tertiaryLabelColor : .secondaryLabelColor
            projectField.lineBreakMode = .byTruncatingTail
            projectField.maximumNumberOfLines = 1
            projectField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            projectField.translatesAutoresizingMaskIntoConstraints = false

            let textStack = NSStackView(views: [titleField, projectField])
            textStack.orientation = .vertical
            textStack.alignment = .leading
            textStack.spacing = fontSize >= .large ? 1.5 : 1.0
            textStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            textStack.translatesAutoresizingMaskIntoConstraints = false
            addSubview(textStack)

            NSLayoutConstraint.activate([
                titleField.widthAnchor.constraint(lessThanOrEqualTo: textStack.widthAnchor),
                projectField.widthAnchor.constraint(lessThanOrEqualTo: textStack.widthAnchor),
            ])
            textContainer = textStack
        } else {
            addSubview(titleField)
            textContainer = titleField
        }

        badgeView.wantsLayer = true
        badgeView.layer?.cornerRadius = fontSize.badgeHeight / 2
        badgeView.layer?.borderWidth = 0
        badgeView.setContentCompressionResistancePriority(.required, for: .horizontal)
        badgeView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(badgeView)

        let badgeLabel = NSTextField(labelWithString: session.status.label)
        badgeLabel.font = NSFont.systemFont(ofSize: fontSize.badgeFontSize, weight: isIdle ? .regular : .semibold)
        badgeLabel.textColor = isIdle ? .tertiaryLabelColor : session.status.badgeTextColor
        badgeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        badgeLabel.translatesAutoresizingMaskIntoConstraints = false
        badgeView.addSubview(badgeLabel)

        let timeField = NSTextField(labelWithString: Self.relativeTime(from: session.updatedAt))
        timeField.font = NSFont.monospacedDigitSystemFont(ofSize: fontSize.timeFontSize, weight: .regular)
        timeField.textColor = isIdle ? NSColor.tertiaryLabelColor.withAlphaComponent(0.75) : .tertiaryLabelColor
        timeField.setContentCompressionResistancePriority(.required, for: .horizontal)
        timeField.translatesAutoresizingMaskIntoConstraints = false
        addSubview(timeField)

        var tipParts = [session.title]
        let statusLine = (!session.detailText.isEmpty && session.detailText != session.status.label)
            ? "状态：\(session.status.label) · \(session.detailText)"
            : "状态：\(session.status.label)"
        tipParts.append(statusLine)
        if hasProject {
            tipParts.append("项目：\(projectText)")
        }
        self.toolTip = tipParts.joined(separator: "\n")

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: hasProject ? fontSize.rowHeightWithProject : fontSize.rowHeight),

            dot.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            dot.centerYAnchor.constraint(equalTo: centerYAnchor),
            dot.widthAnchor.constraint(equalToConstant: fontSize.dotSize),
            dot.heightAnchor.constraint(equalToConstant: fontSize.dotSize),

            textContainer.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 6),
            textContainer.centerYAnchor.constraint(equalTo: centerYAnchor),
            textContainer.trailingAnchor.constraint(lessThanOrEqualTo: badgeView.leadingAnchor, constant: -6),

            badgeView.trailingAnchor.constraint(equalTo: timeField.leadingAnchor, constant: -6),
            badgeView.centerYAnchor.constraint(equalTo: centerYAnchor),
            badgeView.heightAnchor.constraint(equalToConstant: fontSize.badgeHeight),

            badgeLabel.leadingAnchor.constraint(equalTo: badgeView.leadingAnchor, constant: 6),
            badgeLabel.trailingAnchor.constraint(equalTo: badgeView.trailingAnchor, constant: -6),
            badgeLabel.centerYAnchor.constraint(equalTo: badgeView.centerYAnchor),

            timeField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            timeField.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    static func relativeTime(from date: Date, now: Date = Date()) -> String {
        let sec = max(0, Int(now.timeIntervalSince(date)))
        if sec < 60 { return "刚刚" }
        if sec < 3600 { return "\(sec / 60)m" }
        if sec < 86400 { return "\(sec / 3600)h" }
        return "\(sec / 86400)d"
    }
}

private final class IdleSectionDividerView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 4).isActive = true

        let line = NSView()
        line.wantsLayer = true
        line.layer?.backgroundColor = NSColor.separatorColor.withAlphaComponent(0.45).cgColor
        line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)
        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: leadingAnchor),
            line.trailingAnchor.constraint(equalTo: trailingAnchor),
            line.centerYAnchor.constraint(equalTo: centerYAnchor),
            line.heightAnchor.constraint(equalToConstant: 0.5),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// 浮窗根容器视图：包裹 NSGlassEffectView，并在圆角/边缘区域提供可靠的缩放光标与拖拽缩放
private final class TrayRootView: NSView {
    var onEdgeDragStart: (() -> Void)?
    var onEdgeDragDelta: ((ScreenGeometry.TrayResizeEdge, NSRect, NSPoint) -> Void)?
    var onEdgeDragEnd: (() -> Void)?
    var onDoubleClickEdge: (() -> Void)?

    private var trackingAreaRef: NSTrackingArea?
    private var activeDragEdge: ScreenGeometry.TrayResizeEdge?
    private var dragStartMouse: NSPoint = .zero
    private var dragStartFrame: NSRect = .zero

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func resizeEdge(at point: NSPoint) -> ScreenGeometry.TrayResizeEdge? {
        guard bounds.width > 40, bounds.height > 48 else { return nil }
        if point.y > bounds.maxY - 38 { return nil }

        let corner: CGFloat = 14.0
        let edge: CGFloat = 6.0

        if point.x <= corner && point.y <= corner {
            return .bottomLeft
        }
        if point.x >= bounds.maxX - corner && point.y <= corner {
            return .bottomRight
        }
        if point.x <= edge {
            return .left
        }
        if point.x >= bounds.maxX - edge {
            return .right
        }
        if point.y <= edge {
            return .bottom
        }
        return nil
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        if bounds.contains(local), resizeEdge(at: local) != nil {
            return self
        }
        return super.hitTest(point)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        let corner: CGFloat = 14.0
        let edge: CGFloat = 6.0
        let topLimit = max(corner, bounds.height - 38)
        guard bounds.width > corner * 2, topLimit > corner else { return }

        addCursorRect(NSRect(x: 0, y: 0, width: corner, height: corner), cursor: resizeCursor(for: .bottomLeft))
        addCursorRect(NSRect(x: bounds.width - corner, y: 0, width: corner, height: corner), cursor: resizeCursor(for: .bottomRight))
        addCursorRect(NSRect(x: 0, y: corner, width: edge, height: topLimit - corner), cursor: resizeCursor(for: .left))
        addCursorRect(NSRect(x: bounds.width - edge, y: corner, width: edge, height: topLimit - corner), cursor: resizeCursor(for: .right))
        addCursorRect(NSRect(x: corner, y: 0, width: bounds.width - corner * 2, height: edge), cursor: resizeCursor(for: .bottom))
    }

    override func cursorUpdate(with event: NSEvent) {
        updateCursor(for: event)
    }

    override func mouseMoved(with event: NSEvent) {
        updateCursor(for: event)
    }

    override func mouseExited(with event: NSEvent) {
        if activeDragEdge == nil {
            NSCursor.arrow.set()
        }
    }

    override func mouseDown(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        guard let edge = resizeEdge(at: local) else {
            super.mouseDown(with: event)
            return
        }
        if event.clickCount == 2 {
            onDoubleClickEdge?()
            return
        }
        guard let win = window else { return }
        activeDragEdge = edge
        dragStartMouse = NSEvent.mouseLocation
        dragStartFrame = win.frame
        resizeCursor(for: edge).set()
        onEdgeDragStart?()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let edge = activeDragEdge else {
            super.mouseDragged(with: event)
            return
        }
        let current = NSEvent.mouseLocation
        let delta = NSPoint(x: current.x - dragStartMouse.x, y: current.y - dragStartMouse.y)
        onEdgeDragDelta?(edge, dragStartFrame, delta)
    }

    override func mouseUp(with event: NSEvent) {
        guard activeDragEdge != nil else {
            super.mouseUp(with: event)
            return
        }
        activeDragEdge = nil
        NSCursor.arrow.set()
        onEdgeDragEnd?()
    }

    private func updateCursor(for event: NSEvent) {
        if let active = activeDragEdge {
            resizeCursor(for: active).set()
            return
        }
        let local = convert(event.locationInWindow, from: nil)
        if let edge = resizeEdge(at: local) {
            resizeCursor(for: edge).set()
        } else {
            NSCursor.arrow.set()
        }
    }

    private func resizeCursor(for edge: ScreenGeometry.TrayResizeEdge) -> NSCursor {
        if #available(macOS 15.0, *) {
            let pos: NSCursor.FrameResizePosition
            switch edge {
            case .left: pos = .left
            case .right: pos = .right
            case .bottom: pos = .bottom
            case .bottomLeft: pos = .bottomLeft
            case .bottomRight: pos = .bottomRight
            }
            return NSCursor.frameResize(position: pos, directions: .all)
        }
        switch edge {
        case .left, .right:
            return .resizeLeftRight
        case .bottom, .bottomLeft, .bottomRight:
            return .resizeUpDown
        }
    }
}

/// 右下角极细握把指示器（穿透鼠标事件）
private final class ResizeGripIndicatorView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        NSColor.tertiaryLabelColor.withAlphaComponent(0.42).setStroke()
        let path = NSBezierPath()
        path.lineWidth = 1.0
        path.lineCapStyle = .round
        path.move(to: NSPoint(x: bounds.maxX - 9, y: bounds.minY + 3))
        path.line(to: NSPoint(x: bounds.maxX - 3, y: bounds.minY + 9))
        path.move(to: NSPoint(x: bounds.maxX - 5, y: bounds.minY + 3))
        path.line(to: NSPoint(x: bounds.maxX - 3, y: bounds.minY + 5))
        path.stroke()
    }
}
