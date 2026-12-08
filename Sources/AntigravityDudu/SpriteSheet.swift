import AppKit
import CoreGraphics
import Foundation
import ImageIO

/// 负责从本地 `spritesheet.webp` 切分动作帧（兼容 Codex v1 8×9 与 v2 8×11），缺图时提供矢量猫占位回退
public final class SpriteSheet {
    public static let expectedWidth = 1536
    public static let expectedHeight = 1872
    public static let cellWidth = 192
    public static let cellHeight = 208

    public let petId: String
    public let gridRows: Int
    public let cellSize: CGSize
    public let framesByRow: [PetAnimationRow: [NSImage]]
    public let isPlaceholder: Bool

    private init(
        petId: String,
        gridRows: Int,
        cellSize: CGSize,
        framesByRow: [PetAnimationRow: [NSImage]],
        isPlaceholder: Bool
    ) {
        self.petId = petId
        self.gridRows = gridRows
        self.cellSize = cellSize
        self.framesByRow = framesByRow
        self.isPlaceholder = isPlaceholder
    }

    public func frames(for row: PetAnimationRow) -> [NSImage] {
        framesByRow[row] ?? framesByRow[.idle] ?? []
    }

    /// 直接从已解析的 PetDescriptor 加载精灵图，失败时回退占位图
    public static func load(pet: PetDescriptor) -> SpriteSheet {
        if let sheet = loadFromFile(
            url: pet.spritesheetURL,
            petId: pet.id,
            declaredVersion: pet.spriteVersionNumber
        ) {
            return sheet
        }
        return SpriteSheet(
            petId: pet.id,
            gridRows: 9,
            cellSize: CGSize(width: cellWidth, height: cellHeight),
            framesByRow: makePlaceholderFrames(),
            isPlaceholder: true
        )
    }

    /// 通过 PetCatalog 查找并加载指定宠物 ID，找不到则回退默认宠物或占位图
    public static func load(
        petId: String,
        searchRoots: [URL] = [],
        includeUserDirectories: Bool = true
    ) -> SpriteSheet {
        let catalog = PetCatalog.discover(searchRoots: searchRoots, includeUserDirectories: includeUserDirectories)
        if let exact = catalog.first(where: { $0.id == petId }),
           let sheet = loadFromFile(url: exact.spritesheetURL, petId: exact.id, declaredVersion: exact.spriteVersionNumber) {
            return sheet
        }
        if let fallback = PetCatalog.resolve(petId: petId, catalog: catalog),
           let sheet = loadFromFile(url: fallback.spritesheetURL, petId: fallback.id, declaredVersion: fallback.spriteVersionNumber) {
            return sheet
        }
        return SpriteSheet(
            petId: petId,
            gridRows: 9,
            cellSize: CGSize(width: cellWidth, height: cellHeight),
            framesByRow: makePlaceholderFrames(),
            isPlaceholder: true
        )
    }

    public static func loadFromFile(
        url: URL,
        petId: String,
        declaredVersion: Int? = nil
    ) -> SpriteSheet? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }

        // 兼容 Codex Pet v1（1536x1872，8x9）与 v2（1536x2288，8x11，前 9 行与 v1 一致）
        let width = cgImage.width
        let height = cgImage.height
        guard width >= 8, height >= 9 else { return nil }

        let aspectRatio = Double(height) / Double(width)
        let totalRows: Int
        if aspectRatio > 1.35 {
            totalRows = 11
        } else if aspectRatio < 1.30 {
            totalRows = 9
        } else {
            totalRows = (declaredVersion == 2) ? 11 : 9
        }

        let cellW = width / 8
        let cellH = height / totalRows
        guard cellW > 0, cellH > 0 else { return nil }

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
        return SpriteSheet(
            petId: petId,
            gridRows: totalRows,
            cellSize: CGSize(width: cellW, height: cellH),
            framesByRow: map,
            isPlaceholder: false
        )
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
