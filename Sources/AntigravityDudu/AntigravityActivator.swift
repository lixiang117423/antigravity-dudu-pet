import AppKit
import Foundation

/// 负责激活或启动 Antigravity 桌面应用，并通过 Sidecar 桥接直达指定会话
public enum AntigravityActivator {
    public static let bundleId = "com.google.antigravity"
    public static let appPath = "/Applications/Antigravity.app"

    public static var defaultPluginDataDir: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".gemini/antigravity/plugin_data/antigravity-dudu-pet")
    }

    public static func activateOrLaunch(onlyIfInactive: Bool = false) {
        if let running = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundleId }) {
            if onlyIfInactive && running.isActive {
                return
            }
            running.activate()
            return
        }
        let appURL = URL(fileURLWithPath: appPath)
        if FileManager.default.fileExists(atPath: appURL.path) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: appURL, configuration: config, completionHandler: nil)
        }
    }

    /// 写入原子跳转请求并按需置前 Antigravity；Sidecar 桥接会自动切换到对应会话
    public static func openConversation(id: String, title: String, pluginDataDir: URL? = nil) {
        _ = try? writeJumpRequest(id: id, title: title, pluginDataDir: pluginDataDir)
        activateOrLaunch(onlyIfInactive: true)
    }

    @discardableResult
    public static func writeJumpRequest(
        id: String,
        title: String,
        pluginDataDir: URL? = nil,
        now: Date = Date()
    ) throws -> URL {
        let dir = pluginDataDir ?? defaultPluginDataDir
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let jumpURL = dir.appendingPathComponent("jump_request.json")
        let tmpURL = dir.appendingPathComponent("jump_request.tmp.\(ProcessInfo.processInfo.processIdentifier).json")

        let seq = Int64(now.timeIntervalSince1970 * 1000.0)
        let iso = ISO8601DateFormatter().string(from: now)
        let payload: [String: Any] = [
            "seq": seq,
            "conversationId": id,
            "title": title,
            "ts": iso,
        ]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: tmpURL, options: .atomic)
        // 使用 POSIX rename 原子替换，无需任何删除操作
        if Darwin.rename(tmpURL.path, jumpURL.path) != 0 {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: nil)
        }
        return jumpURL
    }

    /// 检查 `dudu-bridge` Sidecar 前端是否在线（90 秒内有心跳且 connected=true）
    public static func isBridgeConnected(pluginDataDir: URL? = nil, now: Date = Date()) -> Bool {
        let dir = pluginDataDir ?? defaultPluginDataDir
        let statusURL = dir.appendingPathComponent("bridge_status.json")
        guard let data = try? Data(contentsOf: statusURL),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let connected = obj["connected"] as? Bool,
              connected,
              let updatedStr = obj["updatedAt"] as? String,
              let updatedDate = SessionMonitor.parseTimestamp(updatedStr) else {
            return false
        }
        return now.timeIntervalSince(updatedDate) <= 90.0
    }
}
