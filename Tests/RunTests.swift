import AppKit
import Foundation

private var passed = 0
private var failed = 0

private func expect(_ condition: Bool, _ message: String, line: Int = #line) {
    if condition {
        passed += 1
    } else {
        failed += 1
        fputs("FAIL [line \(line)]: \(message)\n", stderr)
    }
}

private func makeDbRow(
    id: String,
    title: String = "测试会话",
    status: String = "CASCADE_RUN_STATUS_IDLE",
    notFullyIdle: Bool = false,
    killed: Bool = false,
    parentId: String = "",
    projectId: String = "p1",
    modified: Date
) -> DbSessionRow {
    DbSessionRow(
        conversationId: id,
        title: title,
        preview: "",
        status: status,
        notFullyIdle: notFullyIdle,
        killed: killed,
        parentConversationId: parentId,
        projectId: projectId,
        stepCount: 10,
        lastModifiedTime: modified
    )
}

@main
struct TestMain {
    static func main() {
        let rootPath = CommandLine.arguments.dropFirst().first ?? FileManager.default.currentDirectoryPath
        let rootURL = URL(fileURLWithPath: rootPath)
        let now = Date(timeIntervalSince1970: 1_800_000_000)

        // 1. 测试动态宠物目录扫描、默认嘟嘟解析与全部 12 款内置精灵图加载（含 v1 8x9 与 v2 8x11）
        let catalog = PetCatalog.discover(searchRoots: [rootURL], includeUserDirectories: false)
        expect(catalog.count == 12, "Bundled catalog should contain 12 pets, got \(catalog.count)")
        expect(catalog.first?.id == "dudu" && catalog.first?.displayName == "嘟嘟（坐姿）", "First pet should be dudu")
        expect(catalog.dropFirst().first?.id == "dudu-window" && catalog.dropFirst().first?.displayName == "嘟嘟（窗台）", "Second pet should be dudu-window")
        expect(PetCatalog.resolve(petId: nil, catalog: catalog)?.id == "dudu", "Nil petId should default to dudu")
        expect(PetCatalog.resolve(petId: "missing-pet-id", catalog: catalog)?.id == "dudu", "Unknown petId should fall back to dudu")

        let v2Ids: Set<String> = ["naiwa--sandytruant", "gudong--rank", "minty--somnusochi"]
        for pet in catalog {
            let sheet = SpriteSheet.load(pet: pet)
            expect(!sheet.isPlaceholder, "\(pet.id) should load real webp spritesheet, not placeholder")
            let expectedRows = v2Ids.contains(pet.id) ? 11 : 9
            expect(sheet.gridRows == expectedRows, "\(pet.id) gridRows should be \(expectedRows), got \(sheet.gridRows)")
            for row in PetAnimationRow.allCases {
                expect(
                    sheet.frames(for: row).count == row.frameCount,
                    "\(pet.id) row \(row.rawValue) frame count should be \(row.frameCount)"
                )
            }
        }

        // 1b. 测试本地自定义宠物目录发现与加载（复用 .build/test_scratch，不使用 /tmp 或 rm）
        do {
            let customRoot = rootURL
                .appendingPathComponent(".build/test_scratch/custom_pet_test_\(UUID().uuidString)", isDirectory: true)
            let myPetDir = customRoot.appendingPathComponent("pets/my-custom-pet", isDirectory: true)
            try? FileManager.default.createDirectory(at: myPetDir, withIntermediateDirectories: true)
            let srcDir = rootURL.appendingPathComponent("Resources/pets/dudu", isDirectory: true)
            try? FileManager.default.copyItem(
                at: srcDir.appendingPathComponent("spritesheet.webp"),
                to: myPetDir.appendingPathComponent("spritesheet.webp")
            )
            let customManifest = #"{"id":"my-custom-pet","displayName":"测试自定义猫","spritesheetPath":"spritesheet.webp"}"#
            try? customManifest.data(using: .utf8)?.write(to: myPetDir.appendingPathComponent("pet.json"))

            let customCatalog = PetCatalog.discover(searchRoots: [customRoot], includeUserDirectories: false)
            let customPet = customCatalog.first(where: { $0.id == "my-custom-pet" })
            expect(customPet != nil, "Custom pet directory should be discovered")
            expect(customPet?.displayName == "测试自定义猫", "Custom pet displayName should come from pet.json")
            if let customPet {
                let sheet = SpriteSheet.load(pet: customPet)
                expect(!sheet.isPlaceholder && sheet.frames(for: .idle).count == 6, "Custom pet spritesheet should load")
            }
        }

        // 2. 测试 DB WAITING 状态
        do {
            let rows = [makeDbRow(id: "c-wait-db", status: "CASCADE_RUN_STATUS_WAITING", modified: now)]
            let merged = SessionFusion.merge(dbRows: rows, hookRecords: [:], transcripts: [:], annotations: [:], projectNames: ["p1": "项目A"], now: now)
            expect(merged.count == 1 && merged[0].status == .waitingApproval, "DB WAITING should resolve to waitingApproval")
            expect(merged[0].projectName == "项目A", "Project name should resolve")
        }

        // 3. 测试 Hook ask_question & RequestFeedback 等待批准
        do {
            let rows = [
                makeDbRow(id: "c-ask", status: "CASCADE_RUN_STATUS_RUNNING", modified: now),
                makeDbRow(id: "c-plan", status: "CASCADE_RUN_STATUS_RUNNING", modified: now),
            ]
            let hooks: [String: HookSessionRecord] = [
                "c-ask": HookSessionRecord(conversationId: "c-ask", phase: "waiting_approval", detail: "等待你的回答", waitingReason: "等待你的回答", updatedAt: now),
                "c-plan": HookSessionRecord(conversationId: "c-plan", phase: "waiting_approval", detail: "等待审阅并批准", waitingReason: "等待审阅并批准", updatedAt: now),
            ]
            let merged = SessionFusion.merge(dbRows: rows, hookRecords: hooks, transcripts: [:], annotations: [:], projectNames: [:], now: now)
            expect(merged.count == 2, "Both sessions should be returned")
            expect(merged.allSatisfy { $0.status == .waitingApproval }, "Hook waiting_approval should map cleanly")
        }

        // 4. 测试 Hook pendingTool 停留在需批准工具 >= 3s 触发等待批准
        do {
            let rows = [makeDbRow(id: "c-cmd", status: "CASCADE_RUN_STATUS_RUNNING", modified: now.addingTimeInterval(-5))]
            let pt = HookPendingTool(id: "t1", name: "run_command", summary: "npm test", startedAt: now.addingTimeInterval(-4.5), approvalEligible: true)
            let hooks = ["c-cmd": HookSessionRecord(conversationId: "c-cmd", phase: "tool_running", detail: "调用 run_command", updatedAt: now.addingTimeInterval(-4.5), pendingTool: pt)]
            let merged = SessionFusion.merge(dbRows: rows, hookRecords: hooks, transcripts: [:], annotations: [:], projectNames: [:], now: now)
            expect(merged[0].status == .waitingApproval, "Approval-eligible pendingTool >=3s should resolve to waitingApproval")
            expect(merged[0].detailText.contains("npm test"), "Detail should include tool summary")
        }

        // 5. 测试 Transcript 兜底识别 ask_question 与 run_command 等待批准
        do {
            let rows = [
                makeDbRow(id: "c-tr-ask", status: "CASCADE_RUN_STATUS_RUNNING", modified: now.addingTimeInterval(-2)),
                makeDbRow(id: "c-tr-cmd", status: "CASCADE_RUN_STATUS_RUNNING", modified: now.addingTimeInterval(-6)),
            ]
            let transcripts: [String: TranscriptTailInfo] = [
                "c-tr-ask": TranscriptTailInfo(lastEventType: "PLANNER_RESPONSE", lastStatus: "DONE", lastToolCalls: ["ask_question"], lastError: "", lastEventTime: now.addingTimeInterval(-1), fileMtime: now, endedWithErrorAfterUser: false),
                "c-tr-cmd": TranscriptTailInfo(lastEventType: "PLANNER_RESPONSE", lastStatus: "DONE", lastToolCalls: ["run_command"], lastError: "", lastEventTime: now.addingTimeInterval(-5), fileMtime: now, endedWithErrorAfterUser: false),
            ]
            let merged = SessionFusion.merge(dbRows: rows, hookRecords: [:], transcripts: transcripts, annotations: [:], projectNames: [:], now: now)
            expect(merged.count == 2 && merged.allSatisfy { $0.status == .waitingApproval }, "Transcript fallback should detect ask_question and run_command approval")
        }

        // 6. 测试 running / background / failed / review / idle / 过期 Hook 防护 / 子代理过滤
        do {
            let rows = [
                makeDbRow(id: "c-run", status: "CASCADE_RUN_STATUS_RUNNING", modified: now),
                makeDbRow(id: "c-bg", status: "CASCADE_RUN_STATUS_IDLE", notFullyIdle: true, modified: now),
                makeDbRow(id: "c-fail", status: "CASCADE_RUN_STATUS_IDLE", notFullyIdle: false, modified: now.addingTimeInterval(-10)),
                makeDbRow(id: "c-rev", status: "CASCADE_RUN_STATUS_IDLE", notFullyIdle: false, modified: now.addingTimeInterval(-30)),
                makeDbRow(id: "c-idle", status: "CASCADE_RUN_STATUS_IDLE", notFullyIdle: false, modified: now.addingTimeInterval(-30)),
                makeDbRow(id: "c-stale", status: "CASCADE_RUN_STATUS_IDLE", notFullyIdle: false, modified: now),
                makeDbRow(id: "c-child", status: "CASCADE_RUN_STATUS_RUNNING", parentId: "c-run", modified: now),
                makeDbRow(id: "c-killed", status: "CASCADE_RUN_STATUS_RUNNING", killed: true, modified: now),
            ]
            let hooks: [String: HookSessionRecord] = [
                "c-fail": HookSessionRecord(conversationId: "c-fail", phase: "failed", detail: "命令失败", lastError: "exit 1", updatedAt: now.addingTimeInterval(-5)),
                "c-stale": HookSessionRecord(conversationId: "c-stale", phase: "waiting_approval", detail: "旧等待", updatedAt: now.addingTimeInterval(-30)),
            ]
            let annotations: [String: AnnotationInfo] = [
                "c-fail": AnnotationInfo(title: "失败会话", lastUserViewTime: now.addingTimeInterval(-60)),
                "c-rev": AnnotationInfo(title: "待看会话", lastUserViewTime: now.addingTimeInterval(-60)),
                "c-idle": AnnotationInfo(title: "已看会话", lastUserViewTime: now),
                "c-stale": AnnotationInfo(title: "过期防卡死", lastUserViewTime: now),
            ]
            let merged = SessionFusion.merge(dbRows: rows, hookRecords: hooks, transcripts: [:], annotations: annotations, projectNames: [:], now: now)
            let byId = Dictionary(uniqueKeysWithValues: merged.map { ($0.id, $0) })
            expect(byId["c-run"]?.status == .running, "DB RUNNING -> running")
            expect(byId["c-bg"]?.status == .background, "DB IDLE + notFullyIdle -> background")
            expect(byId["c-fail"]?.status == .failed, "Unread hook failed -> failed")
            expect(byId["c-rev"]?.status == .review, "Unread recent IDLE -> review")
            expect(byId["c-idle"]?.status == .idle, "Viewed IDLE -> idle")
            expect(byId["c-stale"]?.status == .idle, "Stale hook overridden by newer DB IDLE")
            expect(byId["c-child"] == nil && byId["c-killed"] == nil, "Child subagent and killed sessions filtered out")
        }

        // 7. 测试超过 3 个活跃会话（例如 12 个）全部保留，不截断
        do {
            let rows = (1...12).map { i in
                makeDbRow(id: "c-many-\(i)", title: "并行任务 \(i)", status: "CASCADE_RUN_STATUS_RUNNING", modified: now.addingTimeInterval(Double(-i)))
            }
            let merged = SessionFusion.merge(dbRows: rows, hookRecords: [:], transcripts: [:], annotations: [:], projectNames: [:], now: now)
            expect(merged.count == 12, "All 12 active sessions must be preserved without 3-item cap")
        }

        // 8. 测试 PetStateResolver 优先级与庆祝触发
        do {
            let sWait = SessionInfo(id: "1", shortId: "1", title: "w", projectName: "", status: .waitingApproval, detailText: "", toolName: "", updatedAt: now, stepCount: 1, isUnread: true)
            let sFail = SessionInfo(id: "2", shortId: "2", title: "f", projectName: "", status: .failed, detailText: "", toolName: "", updatedAt: now, stepCount: 1, isUnread: true)
            let sRun = SessionInfo(id: "3", shortId: "3", title: "r", projectName: "", status: .running, detailText: "", toolName: "", updatedAt: now, stepCount: 1, isUnread: false)
            let sRev = SessionInfo(id: "4", shortId: "4", title: "v", projectName: "", status: .review, detailText: "", toolName: "", updatedAt: now, stepCount: 1, isUnread: true)

            expect(PetStateResolver.resolve(sessions: [sRun, sWait, sFail], previousActiveIds: []).row == .waiting, "waiting > failed > running")
            expect(PetStateResolver.resolve(sessions: [sRun, sFail], previousActiveIds: []).row == .failed, "failed > running")
            expect(PetStateResolver.resolve(sessions: [sRev, sRun], previousActiveIds: []).row == .running, "running > review")

            let doneRes = PetStateResolver.resolve(sessions: [sRev], previousActiveIds: ["3"])
            expect(doneRes.row == .review && doneRes.triggerCelebration, "Completing an active session triggers celebration")
        }

        // 9. 测试时间解析兼容 SQLite 与 ISO8601
        do {
            expect(SessionMonitor.parseTimestamp("2026-12-08 06:49:54.066333+00:00") != nil, "SQLite fractional timestamp should parse")
            expect(SessionMonitor.parseTimestamp("2026-12-08T06:50:23Z") != nil, "ISO8601 timestamp should parse")
        }

        // 10. 测试慢速与静止动画配置与跳转桥接请求写入 / 在线检测
        do {
            expect(AnimationSpeed.paused.rawValue == 0.0 && AnimationSpeed.paused.isPaused, "Paused speed should be 0.0")
            expect(AnimationSpeed.allCases.first == .paused, "Paused should be the first/default option")
            expect(AnimationSpeed.relaxed.rawValue == 1.8, "Relaxed speed multiplier should be 1.8")
            expect(PetAnimationRow.idle.frameDurations.reduce(0, +) >= 1.5, "Idle loop base duration should be calm (>=1.5s)")
            expect(PetAnimationRow.waiting.frameDurations.reduce(0, +) >= 1.5, "Waiting loop base duration should be calm (>=1.5s)")

            let scratchDir = rootURL.appendingPathComponent(".build/test_scratch/bridge_test_\(UUID().uuidString)")
            let jumpURL = try? AntigravityActivator.writeJumpRequest(
                id: "conv-jump-999",
                title: "跳转测试会话",
                pluginDataDir: scratchDir,
                now: now
            )
            expect(jumpURL != nil, "writeJumpRequest should succeed")
            if let jurl = jumpURL,
               let jdata = try? Data(contentsOf: jurl),
               let jobj = try? JSONSerialization.jsonObject(with: jdata) as? [String: Any] {
                expect((jobj["conversationId"] as? String) == "conv-jump-999", "jump_request.json should contain conversationId")
                expect((jobj["seq"] as? Int64 ?? Int64(jobj["seq"] as? Int ?? 0)) > 0, "jump_request.json should contain seq")
            } else {
                expect(false, "jump_request.json should be valid JSON")
            }

            expect(!AntigravityActivator.isBridgeConnected(pluginDataDir: scratchDir, now: now), "Missing bridge_status.json should be disconnected")
            let statusURL = scratchDir.appendingPathComponent("bridge_status.json")
            let freshStatus: [String: Any] = ["connected": true, "updatedAt": ISO8601DateFormatter().string(from: now.addingTimeInterval(-10))]
            if let sdata = try? JSONSerialization.data(withJSONObject: freshStatus) {
                try? sdata.write(to: statusURL)
            }
            expect(AntigravityActivator.isBridgeConnected(pluginDataDir: scratchDir, now: now), "Fresh bridge_status.json should be connected")
            expect(!AntigravityActivator.isBridgeConnected(pluginDataDir: scratchDir, now: now.addingTimeInterval(180)), "Stale bridge_status.json should be disconnected")
        }

        // 11. 测试跨显示器自由拖动与多屏几何边界
        do {
            let leftScreen = NSRect(x: 0, y: 0, width: 1440, height: 900)
            let rightScreen = NSRect(x: 1440, y: 120, width: 1920, height: 1080)
            let winSize = NSSize(width: 176, height: 156)

            // 跨越左右屏幕接缝 x=1440 时不应被锁回左屏
            let dragged = ScreenGeometry.clampForDrag(
                origin: NSPoint(x: 1500, y: 300),
                windowSize: winSize,
                cursor: NSPoint(x: 1580, y: 380),
                screenFrames: [leftScreen, rightScreen]
            )
            expect(dragged.x == 1500 && dragged.y == 300, "Cross-monitor drag past x=1440 must not clamp back to left screen")

            // 落在 L 形死角（右屏下方空白区 x=1600, y=20）时，松手应自动吸附到右屏 visibleFrame
            let dropped = ScreenGeometry.clampOnDrop(
                origin: NSPoint(x: 1600, y: 20),
                windowSize: winSize,
                visibleFrames: [leftScreen, rightScreen]
            )
            expect(dropped.x == 1600 && dropped.y == 120, "Drop in L-shaped dead corner should snap onto nearest monitor visibleFrame")

            // 拔掉副屏后恢复原副屏坐标，应安全落回主屏
            let recovered = ScreenGeometry.clampOnDrop(
                origin: NSPoint(x: 2200, y: 500),
                windowSize: winSize,
                visibleFrames: [leftScreen]
            )
            expect(recovered.x == 1440 - winSize.width && recovered.y == 500, "Unplugged monitor recovery should clamp onto remaining screen")

            // 浮窗锚定应跟随窗口中心所在显示器
            let anchorOnRight = NSRect(x: 1400, y: 400, width: 176, height: 156) // midX=1488 -> rightScreen
            let picked = ScreenGeometry.screenVisibleFrame(
                forAnchor: anchorOnRight,
                screens: [(leftScreen, leftScreen), (rightScreen, rightScreen)]
            )
            expect(picked == rightScreen, "Tray should follow pet center onto right monitor")
        }

        // 12. 测试放大后的嘟嘟尺寸档位
        do {
            expect(PetSize.small.rawValue == 128, "Small size should be 128pt")
            expect(PetSize.medium.rawValue == 164, "Medium default size should be 164pt")
            expect(PetSize.large.rawValue == 204, "Large size should be 204pt")
            expect(PetSize.extraLarge.rawValue == 248, "ExtraLarge size should be 248pt")
            expect(PetView.preferredWindowSize(for: .medium).width >= 188, "Preferred window width for medium should be >=188pt")
        }

        // 13. 测试浅色/深色模式下「待查看」徽章文字对比度
        do {
            func linearize(_ c: CGFloat) -> CGFloat {
                c <= 0.03928 ? (c / 12.92) : pow((c + 0.055) / 1.055, 2.4)
            }
            func luminance(_ color: NSColor, appearanceName: NSAppearance.Name) -> CGFloat {
                var lum: CGFloat = 0
                if let app = NSAppearance(named: appearanceName) {
                    app.performAsCurrentDrawingAppearance {
                        if let rgb = color.usingColorSpace(.sRGB) {
                            lum = 0.2126 * linearize(rgb.redComponent)
                                + 0.7152 * linearize(rgb.greenComponent)
                                + 0.0722 * linearize(rgb.blueComponent)
                        }
                    }
                }
                return lum
            }
            let lightLum = luminance(SessionStatus.review.badgeTextColor, appearanceName: .aqua)
            let darkLum = luminance(SessionStatus.review.badgeTextColor, appearanceName: .darkAqua)
            expect(lightLum < 0.25, "Light mode review badge text should be dark readable green (lum < 0.25)")
            expect(darkLum > 0.45, "Dark mode review badge text should be bright readable mint (lum > 0.45)")
        }

        // 14. 测试并行工具中某辅助工具已完成、剩余 edit_file/read_file 卡在权限批准时的实时识别
        do {
            // 场景A：['update_focus', 'edit_file', 'edit_file'] 中 update_focus 已完成，edit_file 等批准 >= 1.5s
            let rowsA = [makeDbRow(id: "c-par-write", status: "CASCADE_RUN_STATUS_RUNNING", modified: now.addingTimeInterval(-2))]
            let trA = TranscriptTailInfo(
                lastEventType: "GENERIC",
                lastStatus: "DONE",
                lastToolCalls: ["update_focus", "edit_file", "edit_file"],
                lastError: "",
                lastEventTime: now.addingTimeInterval(-2.0),
                fileMtime: now,
                endedWithErrorAfterUser: false,
                lastPlannerToolCalls: ["update_focus", "edit_file", "edit_file"],
                lastPlannerTime: now.addingTimeInterval(-2.2),
                lastPlannerRequestFeedback: false,
                completedToolStepsAfterPlanner: 1,
                runningToolStepsAfterPlanner: 0
            )
            let hookA = HookSessionRecord(
                conversationId: "c-par-write",
                phase: "running",
                detail: "处理结果: update_focus",
                updatedAt: now.addingTimeInterval(-2.0),
                completedToolsSinceInvoke: ["update_focus"]
            )
            let resA = SessionFusion.merge(dbRows: rowsA, hookRecords: ["c-par-write": hookA], transcripts: ["c-par-write": trA], annotations: [:], projectNames: [:], now: now)
            expect(resA[0].status == .waitingApproval, "Parallel edit_file waiting after update_focus should be waitingApproval")
            expect(resA[0].detailText == "等待批准 · 写入文件", "Detail should indicate write permission approval")

            // 场景B：全部 3 个工具完成后，应立即恢复为 running
            let trB = TranscriptTailInfo(
                lastEventType: "GENERIC",
                lastStatus: "DONE",
                lastToolCalls: ["update_focus", "edit_file", "edit_file"],
                lastError: "",
                lastEventTime: now.addingTimeInterval(-2.0),
                fileMtime: now,
                endedWithErrorAfterUser: false,
                lastPlannerToolCalls: ["update_focus", "edit_file", "edit_file"],
                lastPlannerTime: now.addingTimeInterval(-2.2),
                lastPlannerRequestFeedback: false,
                completedToolStepsAfterPlanner: 3,
                runningToolStepsAfterPlanner: 0
            )
            let resB = SessionFusion.merge(dbRows: rowsA, hookRecords: [:], transcripts: ["c-par-write": trB], annotations: [:], projectNames: [:], now: now)
            expect(resB[0].status == .running, "Once all 3 parallel tools complete, status should return to running")

            // 场景C：run_command 已进入异步执行（runningToolStepsAfterPlanner == 1），不应误报等待批准
            let trC = TranscriptTailInfo(
                lastEventType: "GENERIC",
                lastStatus: "RUNNING",
                lastToolCalls: ["run_command"],
                lastError: "",
                lastEventTime: now.addingTimeInterval(-6.0),
                fileMtime: now,
                endedWithErrorAfterUser: false,
                lastPlannerToolCalls: ["run_command"],
                lastPlannerTime: now.addingTimeInterval(-6.0),
                lastPlannerRequestFeedback: false,
                completedToolStepsAfterPlanner: 0,
                runningToolStepsAfterPlanner: 1
            )
            let resC = SessionFusion.merge(dbRows: rowsA, hookRecords: [:], transcripts: ["c-par-write": trC], annotations: [:], projectNames: [:], now: now)
            expect(resC[0].status == .running, "Actively running run_command (GENERIC RUNNING) must stay running")

            // 场景D：read_file 未完成且 >= 1.5s，应识别为等待批准 · 读取文件
            let trD = TranscriptTailInfo(
                lastEventType: "PLANNER_RESPONSE",
                lastStatus: "DONE",
                lastToolCalls: ["read_file"],
                lastError: "",
                lastEventTime: now.addingTimeInterval(-2.0),
                fileMtime: now,
                endedWithErrorAfterUser: false,
                lastPlannerToolCalls: ["read_file"],
                lastPlannerTime: now.addingTimeInterval(-2.0),
                lastPlannerRequestFeedback: false,
                completedToolStepsAfterPlanner: 0,
                runningToolStepsAfterPlanner: 0
            )
            let resD = SessionFusion.merge(dbRows: rowsA, hookRecords: [:], transcripts: ["c-par-write": trD], annotations: [:], projectNames: [:], now: now)
            expect(resD[0].status == .waitingApproval && resD[0].detailText == "等待批准 · 读取文件", "Unfinished read_file >=1.5s should resolve to waitingApproval")
        }

        // 15. 测试会话浮窗始终展示在宠物下方
        do {
            let vf = NSRect(x: 0, y: 0, width: 1440, height: 900)
            let midPet = NSRect(x: 1100, y: 500, width: 188, height: 202)
            let trayMid = ScreenGeometry.trayFrameBelow(anchorFrame: midPet, trayWidth: 360, desiredHeight: 240, visibleFrame: vf)
            expect(trayMid.maxY == midPet.minY - 6 && trayMid.height == 240, "Tray should sit strictly below pet when space permits")

            let lowPet = NSRect(x: 1100, y: 180, width: 188, height: 202)
            let trayLow = ScreenGeometry.trayFrameBelow(anchorFrame: lowPet, trayWidth: 360, desiredHeight: 240, visibleFrame: vf)
            expect(trayLow.maxY == lowPet.minY - 6 && trayLow.minY >= vf.minY + 8, "Tray should shrink height below pet instead of flipping above")
        }

        // 16. 测试字体大小档位单调性与步进边界
        do {
            let sizes = TrayFontSize.allCases
            expect(sizes == [.small, .medium, .large, .extraLarge], "TrayFontSize should have 4 ascending tiers")
            for i in 0..<(sizes.count - 1) {
                let a = sizes[i]
                let b = sizes[i + 1]
                expect(a.rowTitleSize < b.rowTitleSize, "rowTitleSize should strictly increase")
                expect(a.projectFontSize < b.projectFontSize, "projectFontSize should strictly increase")
                expect(a.badgeFontSize < b.badgeFontSize, "badgeFontSize should strictly increase")
                expect(a.headerTitleSize < b.headerTitleSize, "headerTitleSize should strictly increase")
                expect(a.pillFontSize < b.pillFontSize, "pillFontSize should strictly increase")
                expect(a.rowHeight < b.rowHeight, "rowHeight should strictly increase")
                expect(a.rowHeightWithProject < b.rowHeightWithProject, "rowHeightWithProject should strictly increase")
                expect(a.trayWidth < b.trayWidth, "trayWidth should strictly increase")
                expect(a.pillHeight < b.pillHeight, "pillHeight should strictly increase")
            }
            for s in sizes {
                expect(s.projectFontSize < s.rowTitleSize, "projectFontSize should be smaller than rowTitleSize")
                expect(s.rowHeightWithProject > s.rowHeight, "rowHeightWithProject should exceed single-line rowHeight")
            }
            expect(TrayFontSize.small.smaller == nil && TrayFontSize.small.larger == .medium, "small stepping should be bounded")
            expect(TrayFontSize.extraLarge.larger == nil && TrayFontSize.extraLarge.smaller == .large, "extraLarge stepping should be bounded")
        }

        // 17. 测试 Liquid Glass 封装与视图字体/尺寸/项目名更新
        do {
            _ = NSApplication.shared
            let surface = LiquidGlassSurface(cornerRadius: 18)
            if #available(macOS 26.0, *) {
                expect(surface.usesNativeLiquidGlass, "macOS 26+ should use native NSGlassEffectView")
                expect(surface.hostView is NSGlassEffectView, "hostView should be NSGlassEffectView on macOS 26+")
            }
            let pv = PetView(frame: NSRect(x: 0, y: 0, width: 200, height: 220))
            pv.updateLayout(petSize: .medium, fontSize: .extraLarge)
            expect(pv.statusFontPointSize == TrayFontSize.extraLarge.pillFontSize, "PetView pill font should update with TrayFontSize")
            if #available(macOS 26.0, *) {
                expect(pv.usesNativeLiquidGlassPill, "PetView pill should use native Liquid Glass on macOS 26+")
            }

            let tray = SessionTrayWindow()
            tray.setFontSize(.extraLarge)
            expect(tray.currentFontSize == .extraLarge && tray.currentTrayWidth == TrayFontSize.extraLarge.trayWidth, "SessionTrayWindow should update fontSize and trayWidth")
            if #available(macOS 26.0, *) {
                expect(tray.usesNativeLiquidGlass, "SessionTrayWindow should use native Liquid Glass on macOS 26+")
            }

            let sWithProject = SessionInfo(
                id: "s-proj-1",
                shortId: "s-proj-1",
                title: "桌面宠物优化",
                projectName: "测试项目",
                status: .running,
                detailText: "正在执行",
                toolName: "",
                updatedAt: now,
                stepCount: 12,
                isUnread: false
            )
            let sNoProject = SessionInfo(
                id: "s-proj-2",
                shortId: "s-proj-2",
                title: "无项目会话",
                projectName: "",
                status: .waitingApproval,
                detailText: "等待批准",
                toolName: "",
                updatedAt: now,
                stepCount: 5,
                isUnread: true
            )
            let sIdle = SessionInfo(
                id: "s-idle-1",
                shortId: "s-idle-1",
                title: "空闲会话",
                projectName: "测试项目",
                status: .idle,
                detailText: "空闲",
                toolName: "",
                updatedAt: now.addingTimeInterval(-300),
                stepCount: 3,
                isUnread: false
            )
            tray.update(
                sessions: [sWithProject, sNoProject, sIdle],
                showIdle: true,
                pinned: false,
                anchorFrame: NSRect(x: 1100, y: 500, width: 188, height: 202)
            )
            expect(tray.visibleRowCount == 3, "Tray should count 3 SessionRowView rows (excluding divider)")
            expect(tray.rowBadgeHasFillFlags == [true, true, false], "Active rows should have tinted badge fill while idle row has clear badge fill")
            expect(tray.headerButtonTitles == ["全部最近"], "Tray header should only display the filter button (no A-, A+, pin, or close buttons)")
            tray.update(
                sessions: [sWithProject, sNoProject, sIdle],
                showIdle: false,
                pinned: false,
                anchorFrame: NSRect(x: 1100, y: 500, width: 188, height: 202)
            )
            expect(tray.headerButtonTitles == ["仅活跃"], "Tray header should only display 仅活跃 when idle filter is off")

            // 18. 测试宠物底部状态胶囊按需显示：仅在面板收起且存在活跃/关注会话时显示
            expect(!pv.isStatusPillVisible, "Status pill should start hidden when idle")
            pv.updateStatusSummary(sessions: [sWithProject])
            expect(pv.isStatusPillVisible, "Status pill should show when active session exists and tray is hidden")
            pv.setTrayVisible(true)
            expect(!pv.isStatusPillVisible, "Status pill should hide when tray is visible")
            pv.setTrayVisible(false)
            expect(pv.isStatusPillVisible, "Status pill should reappear when tray closes with active session")
            pv.updateStatusSummary(sessions: [])
            expect(!pv.isStatusPillVisible, "Status pill should hide when back to idle")

            // 19. 测试浮窗自定义宽高拖拽几何与重置
            let vf = NSRect(x: 0, y: 0, width: 1440, height: 900)
            let start = NSRect(x: 500, y: 400, width: 384, height: 240)
            let minSz = NSSize(width: 344, height: 78)
            let maxSz = NSSize(width: 760, height: 860)

            let rRight = ScreenGeometry.resizedTrayFrame(edge: .right, startFrame: start, delta: NSPoint(x: 120, y: 0), minSize: minSz, maxSize: maxSz, visibleFrame: vf)
            expect(rRight.width == 504 && rRight.minX == 500 && rRight.maxY == start.maxY, "Right edge drag should widen rightwards keeping minX and maxY fixed")

            let rLeft = ScreenGeometry.resizedTrayFrame(edge: .left, startFrame: start, delta: NSPoint(x: -80, y: 0), minSize: minSz, maxSize: maxSz, visibleFrame: vf)
            expect(rLeft.width == 464 && rLeft.maxX == start.maxX && rLeft.maxY == start.maxY, "Left edge drag should widen leftwards keeping maxX and maxY fixed")

            let rBottomRight = ScreenGeometry.resizedTrayFrame(edge: .bottomRight, startFrame: start, delta: NSPoint(x: 50, y: -100), minSize: minSz, maxSize: maxSz, visibleFrame: vf)
            expect(rBottomRight.width == 434 && rBottomRight.height == 340 && rBottomRight.maxY == start.maxY, "BottomRight drag should resize both width and height keeping top edge anchored")

            let rClamped = ScreenGeometry.resizedTrayFrame(edge: .bottomLeft, startFrame: start, delta: NSPoint(x: 300, y: 500), minSize: minSz, maxSize: maxSz, visibleFrame: vf)
            expect(rClamped.width == minSz.width && rClamped.height == minSz.height, "Shrinking past minSize should clamp cleanly")

            tray.setCustomSize(width: 520, height: 320)
            expect(tray.hasCustomSize && tray.effectiveTrayWidth == 520 && tray.currentCustomHeight == 320, "Custom tray size should apply")
            tray.update(sessions: [sWithProject, sIdle], showIdle: true, pinned: false, anchorFrame: NSRect(x: 600, y: 650, width: 188, height: 202))
            expect(tray.frame.width == 520 && tray.frame.height == 320, "Tray update should honor custom width and height")
            tray.setCustomSize(width: 120, height: 320)
            tray.update(sessions: [sWithProject, sIdle], showIdle: true, pinned: false, anchorFrame: NSRect(x: 600, y: 650, width: 188, height: 202))
            expect(tray.frame.width == 120, "Tray should allow widths below the previous font-based minimum")
            expect(tray.styleMask.contains([.titled, .resizable, .fullSizeContentView, .nonactivatingPanel]), "Tray should use resizable nonactivatingPanel so clicking sessions does not steal focus or bounce Antigravity")
            expect(tray.isFloatingPanel && !tray.canBecomeKey, "Tray should remain a non-key floating panel")
            expect(tray.rootContentViewIsPlainContainer, "Tray contentView should be plain TrayRootView wrapping NSGlassEffectView")
            expect(tray.titlebarAppearsTransparent && tray.titleVisibility == .hidden, "Tray titlebar should remain completely hidden")
            expect(tray.minSize.width <= 1 && tray.maxSize.width == 760, "Tray native minSize should be effectively unrestricted while maxSize stays configured")
            tray.setCustomSize(width: nil, height: nil)
            expect(!tray.hasCustomSize && tray.effectiveTrayWidth == TrayFontSize.extraLarge.trayWidth, "Resetting custom size should restore automatic width")

            // 20. 测试单次点击命中、无变化复用行视图与刷新保留滚动位置
            expect(tray.firstRowHitTestAcceptsFirstMouse(), "Clicking a session row should hit SessionRowView directly with acceptsFirstMouse == true")
            let firstRowIdBefore = tray.firstRowObjectIdentifier
            tray.update(sessions: [sWithProject, sIdle], showIdle: true, pinned: false, anchorFrame: NSRect(x: 600, y: 650, width: 188, height: 202))
            expect(tray.firstRowObjectIdentifier == firstRowIdBefore, "Repeated tray update with unchanged rows should reuse existing SessionRowView instances")

            let manySessions: [SessionInfo] = (0..<12).map { idx in
                SessionInfo(
                    id: "s-scroll-\(idx)",
                    shortId: "s-scroll-\(idx)",
                    title: "滚动会话 \(idx)",
                    projectName: "测试项目",
                    status: idx == 0 ? .running : .idle,
                    detailText: idx == 0 ? "正在执行" : "空闲",
                    toolName: "",
                    updatedAt: now.addingTimeInterval(TimeInterval(-idx * 120)),
                    stepCount: 1,
                    isUnread: false
                )
            }
            tray.setCustomSize(width: 360, height: 160)
            tray.update(sessions: manySessions, showIdle: true, pinned: false, anchorFrame: NSRect(x: 600, y: 650, width: 188, height: 202))
            tray.scrollToYForTesting(80)
            expect(tray.currentScrollOriginY > 0, "Scroll offset should move down before update")

            var updatedManySessions = manySessions
            updatedManySessions[0] = SessionInfo(
                id: "s-scroll-0",
                shortId: "s-scroll-0",
                title: "滚动会话 0",
                projectName: "测试项目",
                status: .review,
                detailText: "待查看",
                toolName: "",
                updatedAt: now,
                stepCount: 2,
                isUnread: false
            )
            tray.update(sessions: updatedManySessions, showIdle: true, pinned: false, anchorFrame: NSRect(x: 600, y: 650, width: 188, height: 202))
            expect(tray.currentScrollOriginY > 0, "Rebuilding tray rows on status change should preserve vertical scroll offset")
            tray.setCustomSize(width: nil, height: nil)
        }

        print("Swift tests: \(passed) passed, \(failed) failed")
        exit(failed == 0 ? 0 : 1)
    }
}
