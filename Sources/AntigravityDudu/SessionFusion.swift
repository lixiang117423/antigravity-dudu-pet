import Foundation

/// 来自 `conversation_summaries.db` 的原始会话行
public struct DbSessionRow: Equatable {
    public let conversationId: String
    public let title: String
    public let preview: String
    public let status: String
    public let notFullyIdle: Bool
    public let killed: Bool
    public let parentConversationId: String
    public let projectId: String
    public let stepCount: Int
    public let lastModifiedTime: Date

    public init(
        conversationId: String,
        title: String,
        preview: String,
        status: String,
        notFullyIdle: Bool,
        killed: Bool,
        parentConversationId: String,
        projectId: String,
        stepCount: Int,
        lastModifiedTime: Date
    ) {
        self.conversationId = conversationId
        self.title = title
        self.preview = preview
        self.status = status
        self.notFullyIdle = notFullyIdle
        self.killed = killed
        self.parentConversationId = parentConversationId
        self.projectId = projectId
        self.stepCount = stepCount
        self.lastModifiedTime = lastModifiedTime
    }
}

/// 来自 `dudu_hook.py` 写入的 `live_sessions.json` 单条记录
public struct HookPendingTool: Equatable {
    public let id: String
    public let name: String
    public let summary: String
    public let startedAt: Date
    public let approvalEligible: Bool

    public init(id: String, name: String, summary: String, startedAt: Date, approvalEligible: Bool) {
        self.id = id
        self.name = name
        self.summary = summary
        self.startedAt = startedAt
        self.approvalEligible = approvalEligible
    }
}

public struct HookSessionRecord: Equatable {
    public let conversationId: String
    public let phase: String
    public let detail: String
    public let waitingReason: String
    public let lastError: String
    public let updatedAt: Date
    public let pendingTool: HookPendingTool?
    public let completedToolsSinceInvoke: [String]
    public let lastInvokeAt: Date?

    public init(
        conversationId: String,
        phase: String,
        detail: String,
        waitingReason: String = "",
        lastError: String = "",
        updatedAt: Date,
        pendingTool: HookPendingTool? = nil,
        completedToolsSinceInvoke: [String] = [],
        lastInvokeAt: Date? = nil
    ) {
        self.conversationId = conversationId
        self.phase = phase
        self.detail = detail
        self.waitingReason = waitingReason
        self.lastError = lastError
        self.updatedAt = updatedAt
        self.pendingTool = pendingTool
        self.completedToolsSinceInvoke = completedToolsSinceInvoke
        self.lastInvokeAt = lastInvokeAt
    }
}

/// 来自 `transcript.jsonl` 尾部的轻量解析结果
public struct TranscriptTailInfo: Equatable {
    public let lastEventType: String
    public let lastStatus: String
    public let lastToolCalls: [String]
    public let lastError: String
    public let lastEventTime: Date?
    public let fileMtime: Date?
    public let endedWithErrorAfterUser: Bool
    public let lastPlannerToolCalls: [String]
    public let lastPlannerTime: Date?
    public let lastPlannerRequestFeedback: Bool
    public let completedToolStepsAfterPlanner: Int
    public let runningToolStepsAfterPlanner: Int

    public init(
        lastEventType: String,
        lastStatus: String,
        lastToolCalls: [String],
        lastError: String,
        lastEventTime: Date?,
        fileMtime: Date?,
        endedWithErrorAfterUser: Bool,
        lastPlannerToolCalls: [String]? = nil,
        lastPlannerTime: Date? = nil,
        lastPlannerRequestFeedback: Bool = false,
        completedToolStepsAfterPlanner: Int = 0,
        runningToolStepsAfterPlanner: Int = 0
    ) {
        self.lastEventType = lastEventType
        self.lastStatus = lastStatus
        self.lastToolCalls = lastToolCalls
        self.lastError = lastError
        self.lastEventTime = lastEventTime
        self.fileMtime = fileMtime
        self.endedWithErrorAfterUser = endedWithErrorAfterUser
        if let explicitCalls = lastPlannerToolCalls {
            self.lastPlannerToolCalls = explicitCalls
        } else if lastEventType == "PLANNER_RESPONSE" {
            self.lastPlannerToolCalls = lastToolCalls
        } else {
            self.lastPlannerToolCalls = []
        }
        self.lastPlannerTime = lastPlannerTime ?? (lastEventType == "PLANNER_RESPONSE" ? lastEventTime : nil)
        self.lastPlannerRequestFeedback = lastPlannerRequestFeedback
        self.completedToolStepsAfterPlanner = completedToolStepsAfterPlanner
        self.runningToolStepsAfterPlanner = runningToolStepsAfterPlanner
    }
}

/// 来自 `annotations/<id>.pbtxt` 的标题与最后查看时间
public struct AnnotationInfo: Equatable {
    public let title: String
    public let lastUserViewTime: Date?

    public init(title: String, lastUserViewTime: Date?) {
        self.title = title
        self.lastUserViewTime = lastUserViewTime
    }
}

/// 纯函数多源状态融合器，负责输出准确且可单测的 Antigravity 会话状态
public enum SessionFusion {
    public static let approvalEligibleTools: Set<String> = [
        "run_command",
        "write_file",
        "edit_file",
        "call_mcp_tool",
        "invoke_subagent",
        "run_workflow",
        "schedule",
        "browser",
    ]

    public static func merge(
        dbRows: [DbSessionRow],
        hookRecords: [String: HookSessionRecord],
        transcripts: [String: TranscriptTailInfo],
        annotations: [String: AnnotationInfo],
        projectNames: [String: String],
        now: Date
    ) -> [SessionInfo] {
        var result: [SessionInfo] = []

        for row in dbRows {
            let cid = row.conversationId.trimmingCharacters(in: .whitespacesAndNewlines)
            if cid.isEmpty || row.killed {
                continue
            }
            // 过滤子代理会话，只展示主会话
            if !row.parentConversationId.isEmpty && row.parentConversationId != cid {
                continue
            }

            let hook = hookRecords[cid]
            let transcript = transcripts[cid]
            let annotation = annotations[cid]

            let titleCandidates = [
                row.title.trimmingCharacters(in: .whitespacesAndNewlines),
                annotation?.title.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                row.preview.trimmingCharacters(in: .whitespacesAndNewlines),
                "会话 \(String(cid.prefix(8)))",
            ]
            let title = titleCandidates.first(where: { !$0.isEmpty }) ?? "会话"
            let projectName = resolveProjectName(projectId: row.projectId, projectNames: projectNames)

            let lastView = annotation?.lastUserViewTime
            let isUnread: Bool = {
                guard let viewTime = lastView else {
                    return now.timeIntervalSince(row.lastModifiedTime) <= 15 * 60
                }
                return row.lastModifiedTime.timeIntervalSince(viewTime) > 2.0
            }()

            let resolved = resolveStatus(
                row: row,
                hook: hook,
                transcript: transcript,
                isUnread: isUnread,
                now: now
            )

            let effectiveUpdated = maxDate(row.lastModifiedTime, hook?.updatedAt)
            result.append(
                SessionInfo(
                    id: cid,
                    shortId: String(cid.prefix(8)),
                    title: String(title.prefix(80)),
                    projectName: projectName,
                    status: resolved.status,
                    detailText: resolved.detail,
                    toolName: resolved.toolName,
                    updatedAt: effectiveUpdated,
                    stepCount: row.stepCount,
                    isUnread: isUnread
                )
            )
        }

        result.sort { lhs, rhs in
            if lhs.status.priority != rhs.status.priority {
                return lhs.status.priority < rhs.status.priority
            }
            return lhs.updatedAt > rhs.updatedAt
        }
        return result
    }

    private static func resolveProjectName(projectId: String, projectNames: [String: String]) -> String {
        if projectId.isEmpty || projectId == "outside-of-project" || projectId == "default-cli-project" {
            return ""
        }
        return projectNames[projectId] ?? ""
    }

    private static func maxDate(_ a: Date, _ b: Date?) -> Date {
        guard let b = b else { return a }
        return a >= b ? a : b
    }

    private static func resolveStatus(
        row: DbSessionRow,
        hook: HookSessionRecord?,
        transcript: TranscriptTailInfo?,
        isUnread: Bool,
        now: Date
    ) -> (status: SessionStatus, detail: String, toolName: String) {
        let dbStatus = row.status
        let dbIsIdle = dbStatus == "CASCADE_RUN_STATUS_IDLE" || dbStatus.isEmpty
        let dbIsRunning = dbStatus.contains("RUNNING")
        let dbIsCancelling = dbStatus.contains("CANCEL")

        // 判断 Hook 是否已被更晚的 DB IDLE 覆盖（防止进程异常退出残留假活跃）
        let hookIsStaleAgainstIdle: Bool = {
            guard let hook = hook else { return true }
            if dbIsIdle && !row.notFullyIdle {
                if row.lastModifiedTime.timeIntervalSince(hook.updatedAt) > 1.0 {
                    return true
                }
                if now.timeIntervalSince(hook.updatedAt) > 20.0 {
                    return true
                }
            }
            return false
        }()

        // 1. 显式 DB WAITING 状态
        if dbStatus.contains("WAITING") {
            let detail = (hook?.detail.isEmpty == false ? hook?.detail : nil) ?? "等待你的批准"
            return (.waitingApproval, detail, hook?.pendingTool?.name ?? "")
        }

        // 2. Hook 直接标记 waiting_approval（ask_question / RequestFeedback）
        if let hook = hook, !hookIsStaleAgainstIdle, hook.phase == "waiting_approval" {
            let detail = hook.waitingReason.isEmpty ? (hook.detail.isEmpty ? "等待批准" : hook.detail) : hook.waitingReason
            return (.waitingApproval, detail, hook.pendingTool?.name ?? "")
        }

        // 3. Hook pendingTool 停留在需批准工具 >= 3s，且 transcript 未显示该工具已结束或进入后续执行
        if let hook = hook, !hookIsStaleAgainstIdle,
           let pending = hook.pendingTool, pending.approvalEligible,
           dbIsRunning || now.timeIntervalSince(hook.updatedAt) <= 120.0 {
            let elapsed = now.timeIntervalSince(pending.startedAt)
            if elapsed >= 3.0 {
                let transcriptAdvanced: Bool = {
                    guard let t = transcript, let tTime = t.lastEventTime else { return false }
                    // 若 transcript 在 pendingTool 启动后仍产生了新的非 PLANNER_RESPONSE 事件，说明工具已经开始或完成
                    return tTime.timeIntervalSince(pending.startedAt) > 0.8 && t.lastEventType != "PLANNER_RESPONSE"
                }()
                if !transcriptAdvanced {
                    let detail = pending.summary.isEmpty
                        ? "等待批准 · \(pending.name)"
                        : "等待批准 · \(pending.summary)"
                    return (.waitingApproval, detail, pending.name)
                }
            }
        }

        // 4. Transcript + Hook 精确未完成工具账本：即使同一轮有 update_focus 等并行工具先完成，也能识别卡在权限审批的工具
        if dbIsRunning, let t = transcript, !t.lastPlannerToolCalls.isEmpty {
            let unfinishedTools = computeUnfinishedTools(transcript: t, hook: hook)
            if !unfinishedTools.isEmpty {
                let waitAnchor = maxDate(t.lastPlannerTime ?? .distantPast, t.lastEventTime ?? t.fileMtime)
                let elapsed = max(0, now.timeIntervalSince(waitAnchor))

                if unfinishedTools.contains("ask_question") {
                    return (.waitingApproval, "等待你的回答", "ask_question")
                }
                if t.lastPlannerRequestFeedback {
                    let targetTool = unfinishedTools.first(where: { $0 == "write_file" || $0 == "edit_file" }) ?? "write_file"
                    return (.waitingApproval, "等待审阅并批准", targetTool)
                }

                let writeTools: Set<String> = ["write_file", "edit_file"]
                let readTools: Set<String> = ["read_file", "view_file", "list_dir", "grep_search", "find_by_name"]
                let commandTools: Set<String> = ["run_command", "call_mcp_tool", "invoke_subagent", "run_workflow", "schedule", "browser"]

                if let wTool = unfinishedTools.first(where: { writeTools.contains($0) }), elapsed >= 1.5 {
                    return (.waitingApproval, "等待批准 · 写入文件", wTool)
                }
                if let rTool = unfinishedTools.first(where: { readTools.contains($0) }), elapsed >= 1.5 {
                    return (.waitingApproval, "等待批准 · 读取文件", rTool)
                }
                if let cTool = unfinishedTools.first(where: { commandTools.contains($0) }),
                   t.runningToolStepsAfterPlanner == 0,
                   elapsed >= 3.5 {
                    return (.waitingApproval, "等待批准 · \(cTool)", cTool)
                }
            }
        }

        // 5. 正在取消
        if dbIsCancelling {
            return (.cancelling, "正在取消执行", "")
        }

        // 6. 正在执行（DB RUNNING 或新鲜 Hook 活跃）
        if dbIsRunning || (hook != nil && !hookIsStaleAgainstIdle && ["thinking", "tool_running", "running"].contains(hook!.phase)) {
            if let hook = hook, !hookIsStaleAgainstIdle, !hook.detail.isEmpty {
                return (.running, hook.detail, hook.pendingTool?.name ?? "")
            }
            if let t = transcript, !t.lastToolCalls.isEmpty {
                let tool = t.lastToolCalls.last ?? ""
                return (.running, tool.isEmpty ? "正在执行" : "调用 \(tool)", tool)
            }
            return (.running, "正在执行", "")
        }

        // 7. 后台任务运行中（主轮已结束但 not_fully_idle = 1）
        if (dbIsIdle && row.notFullyIdle) || (hook != nil && !hookIsStaleAgainstIdle && hook!.phase == "background") {
            return (.background, "后台任务运行中", "")
        }

        // 8. 执行出错（10 分钟内未读错误）
        if let hook = hook, hook.phase == "failed",
           now.timeIntervalSince(hook.updatedAt) <= 600.0,
           hook.updatedAt.timeIntervalSince(row.lastModifiedTime) >= -5.0,
           isUnread {
            let err = hook.lastError.isEmpty ? (hook.detail.isEmpty ? "执行出错" : hook.detail) : hook.lastError
            return (.failed, err, "")
        }
        if let t = transcript, t.endedWithErrorAfterUser,
           now.timeIntervalSince(row.lastModifiedTime) <= 600.0, isUnread {
            let err = t.lastError.isEmpty ? "执行出错" : t.lastError
            return (.failed, err, "")
        }

        // 9. 刚完成且尚未查看（15 分钟内）
        if dbIsIdle && !row.notFullyIdle && now.timeIntervalSince(row.lastModifiedTime) <= 15 * 60 && isUnread {
            return (.review, "刚完成 · 待查看", "")
        }

        // 10. 空闲
        return (.idle, "空闲", "")
    }

    private static func computeUnfinishedTools(transcript t: TranscriptTailInfo, hook: HookSessionRecord?) -> [String] {
        let plannerCalls = t.lastPlannerToolCalls
        guard !plannerCalls.isEmpty else { return [] }

        let totalFinishedOrRunning = t.completedToolStepsAfterPlanner + t.runningToolStepsAfterPlanner
        if totalFinishedOrRunning >= plannerCalls.count {
            return []
        }

        // 若 Hook 提供了本轮已完成的精确工具名列表，优先按多重集逐一扣减
        if let hook = hook,
           !hook.completedToolsSinceInvoke.isEmpty,
           let plannerTime = t.lastPlannerTime,
           hook.updatedAt.timeIntervalSince(plannerTime) >= -2.0 {
            var remaining = plannerCalls
            var subtractions = 0
            let maxAllowed = max(t.completedToolStepsAfterPlanner, hook.completedToolsSinceInvoke.count)
            for doneTool in hook.completedToolsSinceInvoke where subtractions < maxAllowed {
                if let idx = remaining.firstIndex(of: doneTool) {
                    remaining.remove(at: idx)
                    subtractions += 1
                }
            }
            let targetRemainingCount = max(0, plannerCalls.count - max(subtractions, totalFinishedOrRunning))
            if remaining.count > targetRemainingCount {
                return Array(remaining.suffix(targetRemainingCount))
            }
            return remaining
        }

        // 无 Hook 记录时，先剔除最先完成且无需审批的 UI 辅助工具
        let uiHelperTools: Set<String> = ["update_focus", "update_steps"]
        var remaining = plannerCalls
        var toRemove = totalFinishedOrRunning
        if toRemove > 0 {
            remaining.removeAll { tool in
                if toRemove > 0 && uiHelperTools.contains(tool) {
                    toRemove -= 1
                    return true
                }
                return false
            }
            while toRemove > 0 && !remaining.isEmpty {
                remaining.removeFirst()
                toRemove -= 1
            }
        }
        return remaining
    }
}

/// 根据所有会话状态决定嘟嘟当前应播放的动画行与庆祝触发
public enum PetStateResolver {
    public static func resolve(
        sessions: [SessionInfo],
        previousActiveIds: Set<String>
    ) -> (row: PetAnimationRow, triggerCelebration: Bool, currentActiveIds: Set<String>) {
        let currentActiveIds = Set(sessions.filter { $0.status.isActive }.map { $0.id })

        let hasWaiting = sessions.contains { $0.status == .waitingApproval }
        let hasFailed = sessions.contains { $0.status == .failed }
        let hasRunning = sessions.contains {
            $0.status == .running || $0.status == .cancelling || $0.status == .background
        }
        let hasReview = sessions.contains { $0.status == .review }

        let finishedPreviouslyActive = !previousActiveIds.subtracting(currentActiveIds).isEmpty
        let triggerCelebration = finishedPreviouslyActive && !hasWaiting && !hasFailed

        let row: PetAnimationRow
        if hasWaiting {
            row = .waiting
        } else if hasFailed {
            row = .failed
        } else if hasRunning {
            row = .running
        } else if hasReview {
            row = .review
        } else {
            row = .idle
        }

        return (row, triggerCelebration, currentActiveIds)
    }
}
