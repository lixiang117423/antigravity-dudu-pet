import AppKit
import Foundation

/// 负责绘制嘟嘟精灵帧、下方 Apple HIG 毛玻璃状态胶囊，并处理点击/双击/拖拽/右键菜单
public final class PetView: NSView {
    public var onSingleClick: (() -> Void)?
    public var onDoubleClick: (() -> Void)?
    public var onDragMoved: ((NSPoint) -> Void)?
    public var onDragEnded: ((NSPoint) -> Void)?
    public var contextMenuProvider: (() -> NSMenu)?

    private let imageView = NSImageView()
    private let pillView = NSVisualEffectView()
    private let dotView = NSView()
    private let statusLabel = NSTextField(labelWithString: "嘟嘟 · 空闲")

    private var spriteSize: CGFloat = PetSize.medium.rawValue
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

        pillView.material = .hudWindow
        pillView.blendingMode = .withinWindow
        pillView.state = .active
        pillView.wantsLayer = true
        pillView.layer?.cornerRadius = 11
        pillView.layer?.masksToBounds = true
        pillView.layer?.borderWidth = 0.5
        pillView.layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.16).cgColor
        pillView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(pillView)

        dotView.wantsLayer = true
        dotView.layer?.cornerRadius = 3.5
        dotView.layer?.backgroundColor = SessionStatus.idle.badgeColor.cgColor
        dotView.translatesAutoresizingMaskIntoConstraints = false
        pillView.addSubview(dotView)

        statusLabel.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        statusLabel.textColor = .labelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.alignment = .center
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        pillView.addSubview(statusLabel)

        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            imageView.centerXAnchor.constraint(equalTo: centerXAnchor),
            imageView.widthAnchor.constraint(equalToConstant: spriteSize),
            imageView.heightAnchor.constraint(equalToConstant: spriteSize * (208.0 / 192.0)),

            pillView.topAnchor.constraint(equalTo: imageView.bottomAnchor, constant: -4),
            pillView.centerXAnchor.constraint(equalTo: centerXAnchor),
            pillView.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -8),
            pillView.heightAnchor.constraint(equalToConstant: 22),
            pillView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),

            dotView.leadingAnchor.constraint(equalTo: pillView.leadingAnchor, constant: 8),
            dotView.centerYAnchor.constraint(equalTo: pillView.centerYAnchor),
            dotView.widthAnchor.constraint(equalToConstant: 7),
            dotView.heightAnchor.constraint(equalToConstant: 7),

            statusLabel.leadingAnchor.constraint(equalTo: dotView.trailingAnchor, constant: 5),
            statusLabel.trailingAnchor.constraint(equalTo: pillView.trailingAnchor, constant: -8),
            statusLabel.centerYAnchor.constraint(equalTo: pillView.centerYAnchor),
        ])
    }

    public func updateLayout(petSize: PetSize) {
        spriteSize = petSize.rawValue
        for c in constraints {
            if c.firstItem === imageView && c.firstAttribute == .width {
                c.constant = spriteSize
            } else if c.firstItem === imageView && c.firstAttribute == .height {
                c.constant = spriteSize * (208.0 / 192.0)
            }
        }
        needsLayout = true
    }

    public static func preferredWindowSize(for petSize: PetSize) -> NSSize {
        let spriteW = petSize.rawValue
        let spriteH = ceil(spriteW * (208.0 / 192.0))
        let width = max(188, spriteW + 24)
        let height = spriteH + 24
        return NSSize(width: width, height: height)
    }

    public func setFrameImage(_ image: NSImage?) {
        imageView.image = image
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
