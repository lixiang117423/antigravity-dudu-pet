import AppKit
import CoreGraphics
import Foundation
import ImageIO

/// 负责从本地 `spritesheet.webp` 切分 9 行动作帧，并在缺图时提供矢量猫占位回退
public final class SpriteSheet {
    public static let expectedWidth = 1536
    public static let expectedHeight = 1872
    public static let cellWidth = 192
    public static let cellHeight = 208

    public let variant: PetVariant
    public let framesByRow: [PetAnimationRow: [NSImage]]
    public let isPlaceholder: Bool

    private init(variant: PetVariant, framesByRow: [PetAnimationRow: [NSImage]], isPlaceholder: Bool) {
        self.variant = variant
        self.framesByRow = framesByRow
        self.isPlaceholder = isPlaceholder
    }

    public func frames(for row: PetAnimationRow) -> [NSImage] {
        framesByRow[row] ?? framesByRow[.idle] ?? []
    }

    /// 优先从 App Bundle 加载，其次尝试源码目录和 `~/.codex/pets/`，失败则回退占位图
    public static func load(variant: PetVariant, searchRoots: [URL] = []) -> SpriteSheet {
        var candidates: [URL] = []
        if let resURL = Bundle.main.resourceURL {
            candidates.append(resURL.appendingPathComponent("pets/\(variant.rawValue)/spritesheet.webp"))
        }
        for root in searchRoots {
            candidates.append(root.appendingPathComponent("Resources/pets/\(variant.rawValue)/spritesheet.webp"))
            candidates.append(root.appendingPathComponent("pets/\(variant.rawValue)/spritesheet.webp"))
        }
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        candidates.append(cwd.appendingPathComponent("Resources/pets/\(variant.rawValue)/spritesheet.webp"))
        let codexFallback = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex/pets/\(variant.rawValue)/spritesheet.webp")
        candidates.append(codexFallback)

        for url in candidates {
            if let sheet = loadFromFile(url: url, variant: variant) {
                return sheet
            }
        }
        return SpriteSheet(variant: variant, framesByRow: makePlaceholderFrames(), isPlaceholder: true)
    }

    public static func loadFromFile(url: URL, variant: PetVariant) -> SpriteSheet? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }

        // 兼容 1536x1872（8x9）按比例计算单元格尺寸
        let width = cgImage.width
        let height = cgImage.height
        guard width >= 8, height >= 9 else { return nil }
        let cellW = width / 8
        let cellH = height / 9

        var map: [PetAnimationRow: [NSImage]] = [:]
        for row in PetAnimationRow.allCases {
            var rowFrames: [NSImage] = []
            for col in 0..<row.frameCount {
                let rect = CGRect(
                    x: col * cellW,
                    y: row.rawValue * cellH,
                    width: cellW,
                    height: cellH
                )
                if let cropped = cgImage.cropping(to: rect) {
                    let img = NSImage(cgImage: cropped, size: NSSize(width: cellW, height: cellH))
                    rowFrames.append(img)
                }
            }
            if !rowFrames.isEmpty {
                map[row] = rowFrames
            }
        }
        guard !(map[.idle]?.isEmpty ?? true) else { return nil }
        return SpriteSheet(variant: variant, framesByRow: map, isPlaceholder: false)
    }

    /// 缺图时的简洁灰白猫占位图，确保 App 永远可运行
    public static func makePlaceholderFrames() -> [PetAnimationRow: [NSImage]] {
        let size = NSSize(width: cellWidth, height: cellHeight)
        let img = NSImage(size: size)
        img.lockFocus()
        NSColor.clear.setFill()
        NSRect(origin: .zero, size: size).fill()

        let bodyRect = NSRect(x: 42, y: 24, width: 108, height: 92)
        NSColor(srgbRed: 0.48, green: 0.50, blue: 0.54, alpha: 1.0).setFill()
        NSBezierPath(ovalIn: bodyRect).fill()

        let headRect = NSRect(x: 46, y: 84, width: 100, height: 84)
        NSBezierPath(ovalIn: headRect).fill()

        let leftEar = NSBezierPath()
        leftEar.move(to: NSPoint(x: 54, y: 150))
        leftEar.line(to: NSPoint(x: 44, y: 186))
        leftEar.line(to: NSPoint(x: 80, y: 164))
        leftEar.close()
        leftEar.fill()

        let rightEar = NSBezierPath()
        rightEar.move(to: NSPoint(x: 138, y: 150))
        rightEar.line(to: NSPoint(x: 148, y: 186))
        rightEar.line(to: NSPoint(x: 112, y: 164))
        rightEar.close()
        rightEar.fill()

        NSColor.white.setFill()
        NSBezierPath(ovalIn: NSRect(x: 68, y: 34, width: 56, height: 64)).fill()

        NSColor(srgbRed: 0.95, green: 0.65, blue: 0.25, alpha: 1.0).setFill()
        NSBezierPath(ovalIn: NSRect(x: 68, y: 120, width: 14, height: 14)).fill()
        NSBezierPath(ovalIn: NSRect(x: 110, y: 120, width: 14, height: 14)).fill()
        img.unlockFocus()

        var dict: [PetAnimationRow: [NSImage]] = [:]
        for row in PetAnimationRow.allCases {
            dict[row] = Array(repeating: img, count: row.frameCount)
        }
        return dict
    }
}
