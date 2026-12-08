import AppKit
import Foundation

/// 嘟嘟桌面宠物外观变体
public enum PetVariant: String, CaseIterable {
    case dudu = "dudu"
    case duduWindow = "dudu-window"

    public var displayName: String {
        switch self {
        case .dudu: return "嘟嘟（坐姿）"
        case .duduWindow: return "嘟嘟（窗台）"
        }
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
