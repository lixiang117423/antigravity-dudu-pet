import AppKit
import Foundation

/// 宠物资源来源
public enum PetSource: String, Equatable {
    case bundled
    case customLocal
}

/// 单个桌面宠物的元数据描述
public struct PetDescriptor: Equatable, Identifiable {
    public let id: String
    public let displayName: String
    public let description: String
    public let spriteVersionNumber: Int?
    public let spritesheetURL: URL
    public let source: PetSource

    public init(
        id: String,
        displayName: String,
        description: String,
        spriteVersionNumber: Int?,
        spritesheetURL: URL,
        source: PetSource
    ) {
        self.id = id
        self.displayName = displayName
        self.description = description
        self.spriteVersionNumber = spriteVersionNumber
        self.spritesheetURL = spritesheetURL
        self.source = source
    }
}

/// 动态扫描内置与本地自定义宠物目录
public enum PetCatalog {
    public static let defaultPetId = "dudu"
    public static let duduWindowId = "dudu-window"

    private struct PetManifest: Decodable {
        let id: String?
        let displayName: String?
        let description: String?
        let spriteVersionNumber: Int?
        let spritesheetPath: String?
    }

    public static func customPetsDirectory() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".gemini/antigravity-dudu-pet/pets", isDirectory: true)
    }

    public static func codexPetsDirectory() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex/pets", isDirectory: true)
    }

    public static func discover(searchRoots: [URL] = [], includeUserDirectories: Bool = true) -> [PetDescriptor] {
        var scanLocations: [(url: URL, source: PetSource)] = []
        if let resURL = Bundle.main.resourceURL {
            scanLocations.append((resURL.appendingPathComponent("pets", isDirectory: true), .bundled))
        }
        for root in searchRoots {
            scanLocations.append((root.appendingPathComponent("Resources/pets", isDirectory: true), .bundled))
            scanLocations.append((root.appendingPathComponent("pets", isDirectory: true), .bundled))
        }
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        scanLocations.append((cwd.appendingPathComponent("Resources/pets", isDirectory: true), .bundled))

        if includeUserDirectories {
            scanLocations.append((customPetsDirectory(), .customLocal))
            scanLocations.append((codexPetsDirectory(), .customLocal))
        }

        let fm = FileManager.default
        var seenIds = Set<String>()
        var descriptors: [PetDescriptor] = []

        for location in scanLocations {
            guard let subdirs = try? fm.contentsOfDirectory(
                at: location.url,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }

            for dir in subdirs {
                let isDir = (try? dir.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                guard isDir else { continue }

                let petId = dir.lastPathComponent
                guard !petId.isEmpty, !seenIds.contains(petId) else { continue }

                let manifestURL = dir.appendingPathComponent("pet.json")
                let manifest: PetManifest? = {
                    guard let data = try? Data(contentsOf: manifestURL) else { return nil }
                    return try? JSONDecoder().decode(PetManifest.self, from: data)
                }()

                let relPath = (manifest?.spritesheetPath?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap {
                    $0.isEmpty ? nil : $0
                } ?? "spritesheet.webp"
                guard let spritesheetURL = safeChildURL(parent: dir, relativePath: relPath),
                      fm.fileExists(atPath: spritesheetURL.path) else {
                    continue
                }

                let resolvedName: String
                if petId == defaultPetId {
                    resolvedName = "嘟嘟（坐姿）"
                } else if petId == duduWindowId {
                    resolvedName = "嘟嘟（窗台）"
                } else if let name = manifest?.displayName?.trimmingCharacters(in: .whitespacesAndNewlines),
                          !name.isEmpty {
                    resolvedName = name
                } else {
                    resolvedName = petId
                }

                seenIds.insert(petId)
                descriptors.append(
                    PetDescriptor(
                        id: petId,
                        displayName: resolvedName,
                        description: manifest?.description ?? "",
                        spriteVersionNumber: manifest?.spriteVersionNumber,
                        spritesheetURL: spritesheetURL,
                        source: location.source
                    )
                )
            }
        }

        return descriptors.sorted { lhs, rhs in
            let rankL = sortRank(for: lhs)
            let rankR = sortRank(for: rhs)
            if rankL != rankR {
                return rankL < rankR
            }
            let cmp = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
            if cmp != .orderedSame {
                return cmp == .orderedAscending
            }
            return lhs.id < rhs.id
        }
    }

    public static func resolve(petId: String?, catalog: [PetDescriptor]) -> PetDescriptor? {
        if let petId, let match = catalog.first(where: { $0.id == petId }) {
            return match
        }
        if let dudu = catalog.first(where: { $0.id == defaultPetId }) {
            return dudu
        }
        return catalog.first
    }

    private static func sortRank(for pet: PetDescriptor) -> Int {
        if pet.id == defaultPetId { return 0 }
        if pet.id == duduWindowId { return 1 }
        return pet.source == .bundled ? 2 : 3
    }

    private static func safeChildURL(parent: URL, relativePath: String) -> URL? {
        if relativePath.hasPrefix("/") || relativePath.contains("..") {
            return nil
        }
        let candidate = parent.appendingPathComponent(relativePath).standardizedFileURL
        let base = parent.standardizedFileURL.path
        let target = candidate.path
        if target == base || target.hasPrefix(base + "/") {
            return candidate
        }
        return nil
    }
}

/// 桌面宠物尺寸档位（点）
public enum PetSize: CGFloat, CaseIterable {
    case small = 128
    case medium = 164
    case large = 204
    case extraLarge = 248

    public var displayName: String {
        switch self {
        case .small: return "小 (128pt)"
        case .medium: return "中 (164pt，默认)"
        case .large: return "大 (204pt)"
        case .extraLarge: return "超大 (248pt)"
        }
    }
}

/// 浮窗与状态胶囊字体大小档位（按行正文基准字号）
public enum TrayFontSize: CGFloat, CaseIterable, Comparable {
    case small = 11
    case medium = 12
    case large = 14
    case extraLarge = 16

    public static func < (lhs: TrayFontSize, rhs: TrayFontSize) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var displayName: String {
        switch self {
        case .small: return "小 (11pt)"
        case .medium: return "标准 (12pt，默认)"
        case .large: return "大 (14pt)"
        case .extraLarge: return "超大 (16pt)"
        }
    }

    public var smaller: TrayFontSize? {
        switch self {
        case .small: return nil
        case .medium: return .small
        case .large: return .medium
        case .extraLarge: return .large
        }
    }

    public var larger: TrayFontSize? {
        switch self {
        case .small: return .medium
        case .medium: return .large
        case .large: return .extraLarge
        case .extraLarge: return nil
        }
    }

    public var rowTitleSize: CGFloat { rawValue }

    public var projectFontSize: CGFloat {
        switch self {
        case .small: return 8.5
        case .medium: return 9.5
        case .large: return 11.0
        case .extraLarge: return 12.5
        }
    }

    public var badgeFontSize: CGFloat {
        switch self {
        case .small: return 9.5
        case .medium: return 10.5
        case .large: return 12.0
        case .extraLarge: return 13.5
        }
    }

    public var timeFontSize: CGFloat {
        switch self {
        case .small: return 9.5
        case .medium: return 10.0
        case .large: return 11.5
        case .extraLarge: return 13.0
        }
    }

    public var headerTitleSize: CGFloat {
        switch self {
        case .small: return 12.0
        case .medium: return 13.0
        case .large: return 15.0
        case .extraLarge: return 17.0
        }
    }

    public var headerMetaSize: CGFloat {
        switch self {
        case .small: return 10.5
        case .medium: return 11.0
        case .large: return 12.5
        case .extraLarge: return 14.0
        }
    }

    public var emptyLabelSize: CGFloat {
        switch self {
        case .small: return 11.0
        case .medium: return 12.0
        case .large: return 14.0
        case .extraLarge: return 15.5
        }
    }

    public var pillFontSize: CGFloat {
        switch self {
        case .small: return 10.5
        case .medium: return 11.0
        case .large: return 12.5
        case .extraLarge: return 14.0
        }
    }

    public var rowHeight: CGFloat {
        switch self {
        case .small: return 28
        case .medium: return 30
        case .large: return 35
        case .extraLarge: return 40
        }
    }

    public var rowHeightWithProject: CGFloat {
        switch self {
        case .small: return 34
        case .medium: return 38
        case .large: return 44
        case .extraLarge: return 50
        }
    }

    public var badgeHeight: CGFloat {
        switch self {
        case .small: return 17
        case .medium: return 18
        case .large: return 21
        case .extraLarge: return 24
        }
    }

    public var headerHeight: CGFloat {
        switch self {
        case .small: return 26
        case .medium: return 28
        case .large: return 30
        case .extraLarge: return 33
        }
    }

    public var pillHeight: CGFloat {
        switch self {
        case .small: return 21
        case .medium: return 22
        case .large: return 25
        case .extraLarge: return 28
        }
    }

    public var trayWidth: CGFloat {
        switch self {
        case .small: return 368
        case .medium: return 384
        case .large: return 420
        case .extraLarge: return 456
        }
    }

    public var maxTrayHeight: CGFloat {
        switch self {
        case .small: return 380
        case .medium: return 400
        case .large: return 440
        case .extraLarge: return 480
        }
    }

    public var dotSize: CGFloat {
        switch self {
        case .small: return 6.5
        case .medium: return 7.0
        case .large: return 8.0
        case .extraLarge: return 9.0
        }
    }
}

/// 动画播放速度倍率（0 表示静止，其余数值越大越慢）
public enum AnimationSpeed: Double, CaseIterable {
    case paused = 0.0
    case verySlow = 2.4
    case relaxed = 1.8
    case normal = 1.25
    case lively = 0.85

    public var isPaused: Bool { self == .paused }

    public var displayName: String {
        switch self {
        case .paused: return "静止（默认）"
        case .verySlow: return "极慢"
        case .relaxed: return "舒缓"
        case .normal: return "标准"
        case .lively: return "轻快"
        }
    }
}

/// Antigravity 会话状态，按优先级排序（数值越小越优先引起注意）
public enum SessionStatus: String, CaseIterable, Comparable {
    case waitingApproval = "waiting_approval"
    case failed = "failed"
    case running = "running"
    case cancelling = "cancelling"
    case background = "background"
    case review = "review"
    case idle = "idle"

    public var priority: Int {
        switch self {
        case .waitingApproval: return 0
        case .failed: return 1
        case .running: return 2
        case .cancelling: return 3
        case .background: return 4
        case .review: return 5
        case .idle: return 6
        }
    }

    public static func < (lhs: SessionStatus, rhs: SessionStatus) -> Bool {
        lhs.priority < rhs.priority
    }

    public var label: String {
        switch self {
        case .waitingApproval: return "等待批准"
        case .failed: return "执行出错"
        case .running: return "正在执行"
        case .cancelling: return "正在取消"
        case .background: return "后台任务"
        case .review: return "待查看"
        case .idle: return "空闲"
        }
    }

    /// 是否属于正在运行或需要用户介入的活跃状态
    public var isActive: Bool {
        switch self {
        case .waitingApproval, .running, .cancelling, .background:
            return true
        case .failed, .review, .idle:
            return false
        }
    }

    /// 是否值得在面板或角标中重点提醒
    public var isAttention: Bool {
        isActive || self == .failed || self == .review
    }

    /// 对应 Apple HIG 语义色（hex: #FF9F0A, #FF453A, #0A84FF, #BF5AF2, #30D158, #8E8E93）
    public var badgeColor: NSColor {
        switch self {
        case .waitingApproval: return NSColor(srgbRed: 1.0, green: 0.624, blue: 0.039, alpha: 1.0)
        case .failed: return NSColor(srgbRed: 1.0, green: 0.271, blue: 0.227, alpha: 1.0)
        case .running: return NSColor(srgbRed: 0.039, green: 0.518, blue: 1.0, alpha: 1.0)
        case .cancelling: return NSColor(srgbRed: 1.0, green: 0.624, blue: 0.039, alpha: 1.0)
        case .background: return NSColor(srgbRed: 0.749, green: 0.353, blue: 0.949, alpha: 1.0)
        case .review: return NSColor(srgbRed: 0.188, green: 0.820, blue: 0.345, alpha: 1.0)
        case .idle: return NSColor(srgbRed: 0.557, green: 0.557, blue: 0.576, alpha: 1.0)
        }
    }

    /// 适配浅色/深色模式的高对比度状态徽章文字颜色
    public var badgeTextColor: NSColor {
        let status = self
        return NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            switch status {
            case .waitingApproval, .cancelling:
                return isDark
                    ? NSColor(srgbRed: 1.000, green: 0.702, blue: 0.251, alpha: 1.0)
                    : NSColor(srgbRed: 0.620, green: 0.325, blue: 0.000, alpha: 1.0)
            case .failed:
                return isDark
                    ? NSColor(srgbRed: 1.000, green: 0.412, blue: 0.380, alpha: 1.0)
                    : NSColor(srgbRed: 0.788, green: 0.114, blue: 0.086, alpha: 1.0)
            case .running:
                return isDark
                    ? NSColor(srgbRed: 0.251, green: 0.612, blue: 1.000, alpha: 1.0)
                    : NSColor(srgbRed: 0.000, green: 0.345, blue: 0.800, alpha: 1.0)
            case .background:
                return isDark
                    ? NSColor(srgbRed: 0.855, green: 0.561, blue: 1.000, alpha: 1.0)
                    : NSColor(srgbRed: 0.494, green: 0.133, blue: 0.659, alpha: 1.0)
            case .review:
                return isDark
                    ? NSColor(srgbRed: 0.298, green: 0.878, blue: 0.451, alpha: 1.0)
                    : NSColor(srgbRed: 0.051, green: 0.369, blue: 0.149, alpha: 1.0)
            case .idle:
                return isDark
                    ? NSColor(srgbRed: 0.682, green: 0.682, blue: 0.698, alpha: 1.0)
                    : NSColor(srgbRed: 0.333, green: 0.333, blue: 0.353, alpha: 1.0)
            }
        }
    }

    /// 适配浅色/深色模式的状态徽章底色
    public var badgeFillColor: NSColor {
        let base = badgeColor
        return NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return base.withAlphaComponent(isDark ? 0.22 : 0.18)
        }
    }
}

/// 融合后的单条 Antigravity 会话信息
public struct SessionInfo: Equatable {
    public let id: String
    public let shortId: String
    public let title: String
    public let projectName: String
    public let status: SessionStatus
    public let detailText: String
    public let toolName: String
    public let updatedAt: Date
    public let stepCount: Int
    public let isUnread: Bool

    public init(
        id: String,
        shortId: String,
        title: String,
        projectName: String,
        status: SessionStatus,
        detailText: String,
        toolName: String,
        updatedAt: Date,
        stepCount: Int,
        isUnread: Bool
    ) {
        self.id = id
        self.shortId = shortId
        self.title = title
        self.projectName = projectName
        self.status = status
        self.detailText = detailText
        self.toolName = toolName
        self.updatedAt = updatedAt
        self.stepCount = stepCount
        self.isUnread = isUnread
    }
}

/// Codex v1 精灵图（8 列 × 9 行，1536×1872，单格 192×208）动画行定义
public enum PetAnimationRow: Int, CaseIterable {
    case idle = 0
    case runningRight = 1
    case runningLeft = 2
    case waving = 3
    case jumping = 4
    case failed = 5
    case waiting = 6
    case running = 7
    case review = 8

    public var frameCount: Int {
        switch self {
        case .idle: return 6
        case .runningRight: return 8
        case .runningLeft: return 8
        case .waving: return 4
        case .jumping: return 5
        case .failed: return 8
        case .waiting: return 6
        case .running: return 6
        case .review: return 6
        }
    }

    public var frameDurations: [TimeInterval] {
        switch self {
        case .idle:
            return [0.34, 0.16, 0.16, 0.20, 0.20, 0.65]
        case .runningRight, .runningLeft:
            return [0.18, 0.18, 0.18, 0.18, 0.18, 0.18, 0.18, 0.34]
        case .waving:
            return [0.18, 0.18, 0.18, 0.36]
        case .jumping:
            return [0.16, 0.16, 0.16, 0.16, 0.34]
        case .failed:
            return [0.20, 0.20, 0.20, 0.20, 0.20, 0.20, 0.20, 0.42]
        case .waiting:
            return [0.22, 0.22, 0.22, 0.22, 0.22, 0.50]
        case .running:
            return [0.18, 0.18, 0.18, 0.18, 0.18, 0.36]
        case .review:
            return [0.22, 0.22, 0.22, 0.22, 0.22, 0.55]
        }
    }
}
