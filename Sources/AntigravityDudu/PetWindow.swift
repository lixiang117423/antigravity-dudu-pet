import AppKit
import Foundation

/// 多显示器几何计算（纯函数，支持跨屏自由拖动、L 形死角吸附与拔屏恢复）
public enum ScreenGeometry {
    public static func clampForDrag(
        origin: NSPoint,
        windowSize: NSSize,
        cursor: NSPoint,
        screenFrames: [NSRect]
    ) -> NSPoint {
        guard let first = screenFrames.first else { return origin }
        let unionRect = screenFrames.dropFirst().reduce(first) { $0.union($1) }
        let maxX = max(unionRect.minX, unionRect.maxX - windowSize.width)
        let maxY = max(unionRect.minY, unionRect.maxY - windowSize.height)
        return NSPoint(
            x: max(unionRect.minX, min(maxX, origin.x)),
            y: max(unionRect.minY, min(maxY, origin.y))
        )
    }

    public static func clampOnDrop(
        origin: NSPoint,
        windowSize: NSSize,
        visibleFrames: [NSRect]
    ) -> NSPoint {
        guard !visibleFrames.isEmpty else { return origin }
        let center = NSPoint(
            x: origin.x + windowSize.width / 2.0,
            y: origin.y + windowSize.height / 2.0
        )

        let targetFrame: NSRect
        if let containing = visibleFrames.first(where: { $0.contains(center) }) {
            targetFrame = containing
        } else {
            targetFrame = visibleFrames.min(by: { a, b in
                distanceSquared(from: center, toRect: a) < distanceSquared(from: center, toRect: b)
            }) ?? visibleFrames[0]
        }

        let maxX = max(targetFrame.minX, targetFrame.maxX - windowSize.width)
        let maxY = max(targetFrame.minY, targetFrame.maxY - windowSize.height)
        return NSPoint(
            x: max(targetFrame.minX, min(maxX, origin.x)),
            y: max(targetFrame.minY, min(maxY, origin.y))
        )
    }

    public static func screenVisibleFrame(
        forAnchor anchorFrame: NSRect,
        screens: [(frame: NSRect, visibleFrame: NSRect)]
    ) -> NSRect? {
        guard !screens.isEmpty else { return nil }
        let center = NSPoint(x: anchorFrame.midX, y: anchorFrame.midY)
        if let exact = screens.first(where: { $0.frame.contains(center) }) {
            return exact.visibleFrame
        }
        if let bestOverlap = screens.max(by: { a, b in
            let ia = a.frame.intersection(anchorFrame)
            let ib = b.frame.intersection(anchorFrame)
            let areaA = ia.isNull ? 0 : ia.width * ia.height
            let areaB = ib.isNull ? 0 : ib.width * ib.height
            return areaA < areaB
        }) {
            return bestOverlap.visibleFrame
        }
        return screens.first?.visibleFrame
    }

    private static func distanceSquared(from point: NSPoint, toRect rect: NSRect) -> CGFloat {
        let clampedX = max(rect.minX, min(rect.maxX, point.x))
        let clampedY = max(rect.minY, min(rect.maxY, point.y))
        let dx = point.x - clampedX
        let dy = point.y - clampedY
        return dx * dx + dy * dy
    }

    /// 始终将浮窗锚定在宠物下方；靠近屏幕底边时自动收缩高度，绝不翻到上方
    public static func trayFrameBelow(
        anchorFrame: NSRect,
        trayWidth: CGFloat,
        desiredHeight: CGFloat,
        visibleFrame vf: NSRect
    ) -> NSRect {
        let gap: CGFloat = 6
        let x = max(vf.minX + 8, min(vf.maxX - trayWidth - 8, anchorFrame.midX - trayWidth / 2.0))
        let availableBelow = anchorFrame.minY - gap - (vf.minY + 8)
        if availableBelow >= 78 {
            let height = min(desiredHeight, availableBelow)
            let y = anchorFrame.minY - gap - height
            return NSRect(x: x, y: y, width: trayWidth, height: height)
        }
        let height = min(desiredHeight, max(78, vf.height - 16))
        let y = vf.minY + 8
        return NSRect(x: x, y: y, width: trayWidth, height: height)
    }
}

/// 无边框、透明、置顶（可切换）、跨桌面空间的宠物承载窗口
public final class PetWindow: NSPanel {
    public init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isMovableByWindowBackground = false
        ignoresMouseEvents = false
    }

    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }

    public func setAlwaysOnTop(_ onTop: Bool) {
        level = onTop ? .floating : .normal
        isFloatingPanel = onTop
    }
}
