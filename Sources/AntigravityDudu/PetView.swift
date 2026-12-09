import AppKit
import Foundation

/// 负责绘制嘟嘟精灵帧、下方 Apple Liquid Glass 状态胶囊，并处理点击/双击/拖拽/右键菜单
public final class PetView: NSView {
    public var onSingleClick: (() -> Void)?
    public var onDoubleClick: (() -> Void)?
    public var onDragMoved: ((NSPoint) -> Void)?
    public var onDragEnded: ((NSPoint) -> Void)?
    public var contextMenuProvider: (() -> NSMenu)?

    public var usesNativeLiquidGlassPill: Bool { pillGlass.usesNativeLiquidGlass }
    public var statusFontPointSize: CGFloat { statusLabel.font?.pointSize ?? 0 }
    public var isStatusPillVisible: Bool { !pillGlass.hostView.isHidden }

    private let imageView = NSImageView()
    private let pillGlass = LiquidGlassSurface(
        cornerRadius: TrayFontSize.medium.pillHeight / 2,
        interactive: true,
        fallbackMaterial: .hudWindow,
        usesAutoLayoutContent: true
    )
    private let dotView = NSView()
    private let statusLabel = NSTextField(labelWithString: "嘟嘟 · 空闲")

    private var spriteSize: CGFloat = PetSize.medium.rawValue
    private var currentFontSize: TrayFontSize = .medium
    private var hasAttentionStatus = false
    private var trayVisible = false
    private var imageWidthConstraint: NSLayoutConstraint?
    private var imageHeightConstraint: NSLayoutConstraint?
    private var pillHeightConstraint: NSLayoutConstraint?
    private var dotWidthConstraint: NSLayoutConstraint?
    private var dotHeightConstraint: NSLayoutConstraint?
    private var mouseDownScreenPoint: NSPoint = .zero
    private var windowOriginAtMouseDown: NSPoint = .zero
    private var isDragging = false

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        setupSubviews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupSubviews() {
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.imageAlignment = .alignBottom
        imageView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(imageView)

        let pillHost = pillGlass.hostView
        pillHost.translatesAutoresizingMaskIntoConstraints = false
        pillHost.isHidden = true
        addSubview(pillHost)

        let pillContent = pillGlass.contentView
        dotView.wantsLayer = true
        dotView.layer?.cornerRadius = currentFontSize.dotSize / 2
        dotView.layer?.backgroundColor = SessionStatus.idle.badgeColor.cgColor
        dotView.translatesAutoresizingMaskIntoConstraints = false
        pillContent.addSubview(dotView)

        statusLabel.font = NSFont.systemFont(ofSize: currentFontSize.pillFontSize, weight: .medium)
        statusLabel.textColor = .labelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.alignment = .center
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        pillContent.addSubview(statusLabel)

        let imgW = imageView.widthAnchor.constraint(equalToConstant: spriteSize)
        let imgH = imageView.heightAnchor.constraint(equalToConstant: spriteSize * (208.0 / 192.0))
        let pillH = pillHost.heightAnchor.constraint(equalToConstant: currentFontSize.pillHeight)
        let dotW = dotView.widthAnchor.constraint(equalToConstant: currentFontSize.dotSize)
        let dotH = dotView.heightAnchor.constraint(equalToConstant: currentFontSize.dotSize)
        imageWidthConstraint = imgW
        imageHeightConstraint = imgH
        pillHeightConstraint = pillH
        dotWidthConstraint = dotW
        dotHeightConstraint = dotH

        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            imageView.centerXAnchor.constraint(equalTo: centerXAnchor),
            imgW,
            imgH,

            pillHost.topAnchor.constraint(equalTo: imageView.bottomAnchor, constant: -4),
            pillHost.centerXAnchor.constraint(equalTo: centerXAnchor),
            pillHost.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -8),
            pillH,
            pillHost.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),

            dotView.leadingAnchor.constraint(equalTo: pillContent.leadingAnchor, constant: 9),
            dotView.centerYAnchor.constraint(equalTo: pillContent.centerYAnchor),
            dotW,
            dotH,

            statusLabel.leadingAnchor.constraint(equalTo: dotView.trailingAnchor, constant: 5),
            statusLabel.trailingAnchor.constraint(equalTo: pillContent.trailingAnchor, constant: -9),
            statusLabel.centerYAnchor.constraint(equalTo: pillContent.centerYAnchor),
        ])
    }

    public func updateLayout(petSize: PetSize, fontSize: TrayFontSize = .medium) {
        spriteSize = petSize.rawValue
        currentFontSize = fontSize
        imageWidthConstraint?.constant = spriteSize
        imageHeightConstraint?.constant = spriteSize * (208.0 / 192.0)
        pillHeightConstraint?.constant = fontSize.pillHeight
        pillGlass.setCornerRadius(fontSize.pillHeight / 2)
        dotWidthConstraint?.constant = fontSize.dotSize
        dotHeightConstraint?.constant = fontSize.dotSize
        dotView.layer?.cornerRadius = fontSize.dotSize / 2
        statusLabel.font = NSFont.systemFont(ofSize: fontSize.pillFontSize, weight: .medium)
        needsLayout = true
    }

    public static func preferredWindowSize(for petSize: PetSize, fontSize: TrayFontSize = .medium) -> NSSize {
        let spriteW = petSize.rawValue
        let spriteH = ceil(spriteW * (208.0 / 192.0))
        let minWidth = 188 + max(0, fontSize.rawValue - 12) * 8
        let width = max(minWidth, spriteW + 24)
        let height = spriteH + fontSize.pillHeight + 6
        return NSSize(width: width, height: height)
    }

    public func setFrameImage(_ image: NSImage?) {
        imageView.image = image
    }

    public func setTrayVisible(_ visible: Bool) {
        trayVisible = visible
        updatePillVisibility()
    }

    private func updatePillVisibility() {
        pillGlass.hostView.isHidden = !(!trayVisible && hasAttentionStatus)
    }

    public func updateStatusSummary(sessions: [SessionInfo]) {
        let waitingCount = sessions.filter { $0.status == .waitingApproval }.count
        let failedCount = sessions.filter { $0.status == .failed }.count
        let runningCount = sessions.filter {
            $0.status == .running || $0.status == .cancelling || $0.status == .background
        }.count
        let reviewCount = sessions.filter { $0.status == .review }.count

        var parts: [String] = []
        if waitingCount > 0 { parts.append("\(waitingCount) 等待批准") }
        if failedCount > 0 { parts.append("\(failedCount) 出错") }
        if runningCount > 0 { parts.append("\(runningCount) 执行中") }
        if parts.isEmpty && reviewCount > 0 { parts.append("\(reviewCount) 待查看") }

        let dotColor: NSColor
        if waitingCount > 0 {
            dotColor = SessionStatus.waitingApproval.badgeColor
        } else if failedCount > 0 {
            dotColor = SessionStatus.failed.badgeColor
        } else if runningCount > 0 {
            dotColor = SessionStatus.running.badgeColor
        } else if reviewCount > 0 {
            dotColor = SessionStatus.review.badgeColor
        } else {
            dotColor = SessionStatus.idle.badgeColor
        }

        dotView.layer?.backgroundColor = dotColor.cgColor
        statusLabel.stringValue = parts.isEmpty ? "嘟嘟 · 空闲" : parts.joined(separator: " · ")
        hasAttentionStatus = !parts.isEmpty
        updatePillVisibility()
    }

    // MARK: - 鼠标交互

    public override func mouseDown(with event: NSEvent) {
        guard let win = window else { return }
        mouseDownScreenPoint = NSEvent.mouseLocation
        windowOriginAtMouseDown = win.frame.origin
        isDragging = false
    }

    public override func mouseDragged(with event: NSEvent) {
        guard let win = window else { return }
        let current = NSEvent.mouseLocation
        let dx = current.x - mouseDownScreenPoint.x
        let dy = current.y - mouseDownScreenPoint.y
        if !isDragging && hypot(dx, dy) >= 5.0 {
            isDragging = true
        }
        if isDragging {
            let candidate = NSPoint(
                x: windowOriginAtMouseDown.x + dx,
                y: windowOriginAtMouseDown.y + dy
            )
            let newOrigin = ScreenGeometry.clampForDrag(
                origin: candidate,
                windowSize: win.frame.size,
                cursor: current,
                screenFrames: NSScreen.screens.map { $0.frame }
            )
            win.setFrameOrigin(newOrigin)
            onDragMoved?(newOrigin)
        }
    }

    public override func mouseUp(with event: NSEvent) {
        guard let win = window else { return }
        if isDragging {
            isDragging = false
            let finalOrigin = ScreenGeometry.clampOnDrop(
                origin: win.frame.origin,
                windowSize: win.frame.size,
                visibleFrames: NSScreen.screens.map { $0.visibleFrame }
            )
            if finalOrigin != win.frame.origin {
                win.setFrameOrigin(finalOrigin)
                onDragMoved?(finalOrigin)
            }
            onDragEnded?(finalOrigin)
            return
        }
        if event.clickCount == 2 {
            onDoubleClick?()
        } else {
            onSingleClick?()
        }
    }

    public override func rightMouseDown(with event: NSEvent) {
        if let menu = contextMenuProvider?() {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        }
    }
}
