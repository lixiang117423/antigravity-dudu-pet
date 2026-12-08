import Foundation
import SQLite3

/// 只读采集本地 Antigravity SQLite、项目配置、Annotations、Hook 状态与 Transcript 尾部
public final class SessionMonitor {
    private let antigravityDir: URL
    private let projectsDir: URL
    private let hookFile: URL
    private let queue = DispatchQueue(label: "com.local.antigravity-dudu-pet.monitor", qos: .utility)

    private var timer: Timer?
    private var onUpdate: (([SessionInfo]) -> Void)?

    private var lastDbMtime: TimeInterval = 0
    private var cachedDbRows: [DbSessionRow] = []

    private var lastHookMtime: TimeInterval = 0
    private var cachedHookRecords: [String: HookSessionRecord] = [:]

    private var lastProjectsCheck: Date = .distantPast
    private var cachedProjectNames: [String: String] = [:]

    private var annotationCache: [String: (mtime: TimeInterval, info: AnnotationInfo)] = [:]
    private var transcriptCache: [String: (mtime: TimeInterval, size: UInt64, info: TranscriptTailInfo)] = [:]

    private var lastPublishedSessions: [SessionInfo] = []
    private var lastPublishedTime: Date = .distantPast

    public init(homeDir: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.antigravityDir = homeDir.appendingPathComponent(".gemini/antigravity")
        self.projectsDir = homeDir.appendingPathComponent(".gemini/config/projects")
        self.hookFile = antigravityDir.appendingPathComponent("plugin_data/antigravity-dudu-pet/live_sessions.json")
    }

    public func start(interval: TimeInterval = 1.0, onUpdate: @escaping ([SessionInfo]) -> Void) {
        self.onUpdate = onUpdate
        pollNow(forcePublish: true)
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.pollNow(forcePublish: false)
        }
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
    }

    public func pollNow(forcePublish: Bool = true) {
        queue.async { [weak self] in
            guard let self = self else { return }
            let now = Date()
            let sessions = self.collectSnapshotSync(now: now)
            let elapsedSincePublish = now.timeIntervalSince(self.lastPublishedTime)
            if forcePublish || sessions != self.lastPublishedSessions || elapsedSincePublish >= 15.0 {
                self.lastPublishedSessions = sessions
                self.lastPublishedTime = now
                DispatchQueue.main.async {
                    self.onUpdate?(sessions)
                }
            }
        }
    }

    /// 同步采集一次完整快照（供 `--dump-sessions` CLI 与后台轮询共用）
    public func collectSnapshotSync(now: Date = Date()) -> [SessionInfo] {
        let dbRows = readDbRows()
        let hookRecords = readHookRecords()
        let projectNames = readProjectNames(now: now)

        var annotations: [String: AnnotationInfo] = [:]
        var transcripts: [String: TranscriptTailInfo] = [:]

        for row in dbRows {
            let cid = row.conversationId
            if cid.isEmpty || row.killed { continue }
            if !row.parentConversationId.isEmpty && row.parentConversationId != cid { continue }

            if let ann = readAnnotation(conversationId: cid) {
                annotations[cid] = ann
            }

            let hookActive = hookRecords[cid].map {
                ["thinking", "tool_running", "running", "waiting_approval", "failed", "background"].contains($0.phase)
            } ?? false
            let recentEnough = now.timeIntervalSince(row.lastModifiedTime) <= 15 * 60
            if row.status != "CASCADE_RUN_STATUS_IDLE" || row.notFullyIdle || hookActive || recentEnough {
                if let tail = readTranscriptTail(conversationId: cid) {
                    transcripts[cid] = tail
                }
            }
        }

        return SessionFusion.merge(
            dbRows: dbRows,
            hookRecords: hookRecords,
            transcripts: transcripts,
            annotations: annotations,
            projectNames: projectNames,
            now: now
        )
    }

    // MARK: - SQLite 只读读取

    private func readDbRows() -> [DbSessionRow] {
        let dbURL = antigravityDir.appendingPathComponent("conversation_summaries.db")
        let walURL = antigravityDir.appendingPathComponent("conversation_summaries.db-wal")
        let mtime = max(fileMtime(dbURL), fileMtime(walURL))
        guard mtime > 0 else { return [] }
        if mtime == lastDbMtime && !cachedDbRows.isEmpty {
            return cachedDbRows
        }

        var db: OpaquePointer?
        let uri = "file:\(dbURL.path)?mode=ro"
        let rc = sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil)
        guard rc == SQLITE_OK, let handle = db else {
            if let handle = db { sqlite3_close(handle) }
            return cachedDbRows
        }
        defer { sqlite3_close(handle) }

        sqlite3_busy_timeout(handle, 200)
        sqlite3_exec(handle, "PRAGMA query_only = ON;", nil, nil, nil)

        let sql = """
        SELECT conversation_id, title, preview, status, not_fully_idle, killed,
               parent_conversation_id, project_id, step_count, last_modified_time
        FROM conversation_summaries
        ORDER BY last_modified_time DESC
        LIMIT 60;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let statement = stmt else {
            return cachedDbRows
        }
        defer { sqlite3_finalize(statement) }

        var rows: [DbSessionRow] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let cid = colString(statement, 0)
            let title = colString(statement, 1)
            let preview = colString(statement, 2)
            let status = colString(statement, 3)
            let notFullyIdle = sqlite3_column_int(statement, 4) != 0
            let killed = sqlite3_column_int(statement, 5) != 0
            let parentId = colString(statement, 6)
            let projectId = colString(statement, 7)
            let stepCount = Int(sqlite3_column_int(statement, 8))
            let modifiedStr = colString(statement, 9)
            let modifiedDate = Self.parseTimestamp(modifiedStr) ?? Date.distantPast

            rows.append(
                DbSessionRow(
                    conversationId: cid,
                    title: title,
                    preview: preview,
                    status: status,
                    notFullyIdle: notFullyIdle,
                    killed: killed,
                    parentConversationId: parentId,
                    projectId: projectId,
                    stepCount: stepCount,
                    lastModifiedTime: modifiedDate
                )
            )
        }

        cachedDbRows = rows
        lastDbMtime = mtime
        return rows
    }

    private func colString(_ stmt: OpaquePointer, _ idx: Int32) -> String {
        guard let cstr = sqlite3_column_text(stmt, idx) else { return "" }
        return String(cString: cstr)
    }

    // MARK: - Hook JSON 读取

    private func readHookRecords() -> [String: HookSessionRecord] {
        let mtime = fileMtime(hookFile)
        guard mtime > 0 else {
            lastHookMtime = 0
            cachedHookRecords = [:]
            return [:]
        }
        if mtime == lastHookMtime {
            return cachedHookRecords
        }
        guard let data = try? Data(contentsOf: hookFile),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sessions = root["sessions"] as? [String: Any] else {
            return cachedHookRecords
        }

        var map: [String: HookSessionRecord] = [:]
        for (cid, rawVal) in sessions {
            guard let obj = rawVal as? [String: Any] else { continue }
            let phase = (obj["phase"] as? String) ?? ""
            let detail = (obj["detail"] as? String) ?? ""
            let waitingReason = (obj["waitingReason"] as? String) ?? ""
            let lastError = (obj["lastError"] as? String) ?? ""
            let updatedSec = (obj["updatedAt"] as? Double) ?? 0
            let updatedAt = Date(timeIntervalSince1970: updatedSec)
            let completedTools = (obj["completedToolsSinceInvoke"] as? [String]) ?? []
            let lastInvokeAt = (obj["lastInvokeAt"] as? Double).map { Date(timeIntervalSince1970: $0) }

            var pendingTool: HookPendingTool?
            if let pt = obj["pendingTool"] as? [String: Any],
               let name = pt["name"] as? String {
                let ptId = (pt["id"] as? String) ?? ""
                let summary = (pt["summary"] as? String) ?? ""
                let startedSec = (pt["startedAt"] as? Double) ?? updatedSec
                let eligible = (pt["approvalEligible"] as? Bool) ?? false
                pendingTool = HookPendingTool(
                    id: ptId,
                    name: name,
                    summary: summary,
                    startedAt: Date(timeIntervalSince1970: startedSec),
                    approvalEligible: eligible
                )
            }

            map[cid] = HookSessionRecord(
                conversationId: cid,
                phase: phase,
                detail: detail,
                waitingReason: waitingReason,
                lastError: lastError,
                updatedAt: updatedAt,
                pendingTool: pendingTool,
                completedToolsSinceInvoke: completedTools,
                lastInvokeAt: lastInvokeAt
            )
        }

        cachedHookRecords = map
        lastHookMtime = mtime
        return map
    }

    // MARK: - 项目名称映射

    private func readProjectNames(now: Date) -> [String: String] {
        if now.timeIntervalSince(lastProjectsCheck) < 15.0 && !cachedProjectNames.isEmpty {
            return cachedProjectNames
        }
        lastProjectsCheck = now
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: projectsDir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return cachedProjectNames
        }

        var names: [String: String] = [:]
        for file in files where file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let pid = obj["id"] as? String,
                  let name = obj["name"] as? String else {
                continue
            }
            names[pid] = name
        }
        cachedProjectNames = names
        return names
    }

    // MARK: - Annotation 读取

    private func readAnnotation(conversationId: String) -> AnnotationInfo? {
        let url = antigravityDir.appendingPathComponent("annotations/\(conversationId).pbtxt")
        let mtime = fileMtime(url)
        guard mtime > 0 else { return nil }
        if let hit = annotationCache[conversationId], hit.mtime == mtime {
            return hit.info
        }
        guard let content = try? String(contentsOf: url, encoding: .utf8) else { return nil }

        let title = Self.extractRegex(#"title:"([^"]*)""#, in: content) ?? ""
        let viewSecondsStr = Self.extractRegex(#"last_user_view_time:\{seconds:(\d+)"#, in: content)
        let viewDate = viewSecondsStr.flatMap { Double($0) }.map { Date(timeIntervalSince1970: $0) }

        let info = AnnotationInfo(title: title, lastUserViewTime: viewDate)
        annotationCache[conversationId] = (mtime, info)
        return info
    }

    // MARK: - Transcript 尾部 8KB 读取

    private func readTranscriptTail(conversationId: String) -> TranscriptTailInfo? {
        let url = antigravityDir.appendingPathComponent("brain/\(conversationId)/.system_generated/logs/transcript.jsonl")
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let mtimeDate = attrs[.modificationDate] as? Date,
              let sizeNum = attrs[.size] as? NSNumber else {
            return nil
        }
        let mtime = mtimeDate.timeIntervalSince1970
        let size = sizeNum.uint64Value
        if let hit = transcriptCache[conversationId], hit.mtime == mtime, hit.size == size {
            return hit.info
        }

        guard let fh = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? fh.close() }

        let tailBytes: UInt64 = 65536
        let offset = size > tailBytes ? (size - tailBytes) : 0
        do {
            try fh.seek(toOffset: offset)
        } catch {
            return nil
        }
        let data = fh.readDataToEndOfFile()
        guard let text = String(data: data, encoding: .utf8) else { return nil }

        var lines = text.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        if offset > 0 && lines.count > 1 {
            // 丢弃可能被截断的第一行
            lines.removeFirst()
        }

        var lastType = ""
        var lastStatus = ""
        var lastTools: [String] = []
        var lastError = ""
        var lastTime: Date?
        var seenErrorAfterUser = false
        var lastPlannerCalls: [String] = []
        var lastPlannerTime: Date?
        var lastPlannerRequestFeedback = false
        var completedAfterPlanner = 0
        var runningAfterPlanner = 0

        for line in lines {
            guard let lineData = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any] else {
                continue
            }
            let type = (obj["type"] as? String) ?? ""
            let status = (obj["status"] as? String) ?? ""
            var parsedTime: Date?
            if let created = obj["created_at"] as? String, let parsed = Self.parseTimestamp(created) {
                parsedTime = parsed
                lastTime = parsed
            }
            lastType = type
            lastStatus = status

            if type == "USER_INPUT" {
                seenErrorAfterUser = false
                lastError = ""
                lastPlannerCalls = []
                lastPlannerTime = nil
                lastPlannerRequestFeedback = false
                completedAfterPlanner = 0
                runningAfterPlanner = 0
            } else if type == "ERROR_MESSAGE" || status == "ERROR" {
                seenErrorAfterUser = true
                lastError = (obj["error"] as? String) ?? "执行出错"
                if !lastPlannerCalls.isEmpty && type == "GENERIC" {
                    completedAfterPlanner += 1
                }
            } else if type == "PLANNER_RESPONSE" {
                seenErrorAfterUser = false
                if let tc = obj["tool_calls"] as? [[String: Any]] {
                    let names = tc.compactMap { $0["name"] as? String }
                    lastTools = names
                    lastPlannerCalls = names
                    lastPlannerTime = parsedTime
                    lastPlannerRequestFeedback = tc.contains { call in
                        guard let args = call["args"] as? [String: Any],
                              let meta = args["ArtifactMetadata"] as? [String: Any],
                              let rf = meta["RequestFeedback"] as? Bool else {
                            return false
                        }
                        return rf
                    }
                    completedAfterPlanner = 0
                    runningAfterPlanner = 0
                } else {
                    lastPlannerCalls = []
                    lastPlannerTime = nil
                    lastPlannerRequestFeedback = false
                    completedAfterPlanner = 0
                    runningAfterPlanner = 0
                }
            } else if type == "GENERIC" && !lastPlannerCalls.isEmpty {
                if status == "RUNNING" {
                    runningAfterPlanner += 1
                } else if ["DONE", "ERROR", "CANCELED", "INVALID"].contains(status) {
                    completedAfterPlanner += 1
                }
            }
        }

        let info = TranscriptTailInfo(
            lastEventType: lastType,
            lastStatus: lastStatus,
            lastToolCalls: lastTools,
            lastError: lastError,
            lastEventTime: lastTime,
            fileMtime: mtimeDate,
            endedWithErrorAfterUser: seenErrorAfterUser,
            lastPlannerToolCalls: lastPlannerCalls,
            lastPlannerTime: lastPlannerTime,
            lastPlannerRequestFeedback: lastPlannerRequestFeedback,
            completedToolStepsAfterPlanner: completedAfterPlanner,
            runningToolStepsAfterPlanner: runningAfterPlanner
        )
        transcriptCache[conversationId] = (mtime, size, info)
        return info
    }

    // MARK: - 工具函数

    private func fileMtime(_ url: URL) -> TimeInterval {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let date = attrs[.modificationDate] as? Date else {
            return 0
        }
        return date.timeIntervalSince1970
    }

    private static func extractRegex(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[range])
    }

    public static func parseTimestamp(_ raw: String) -> Date? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }

        // 统一将空间分隔转为 T，并裁剪超过 3 位的小数秒
        var normalized = s.replacingOccurrences(of: " ", with: "T")
        if normalized.hasSuffix("+00:00") {
            normalized = String(normalized.dropLast(6)) + "Z"
        }

        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = isoFrac.date(from: normalized) { return d }

        let isoPlain = ISO8601DateFormatter()
        isoPlain.formatOptions = [.withInternetDateTime]
        if let d = isoPlain.date(from: normalized) { return d }

        // 兜底：去除小数秒再试
        if let dotIdx = normalized.firstIndex(of: ".") {
            let suffixStart = normalized[dotIdx...].firstIndex(where: { $0 == "Z" || $0 == "+" || $0 == "-" })
            let trimmed = suffixStart.map { String(normalized[..<dotIdx]) + String(normalized[$0...]) }
                ?? (String(normalized[..<dotIdx]) + "Z")
            if let d = isoPlain.date(from: trimmed) { return d }
        }
        return nil
    }
}
