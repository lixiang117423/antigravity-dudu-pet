import AppKit
import Foundation

/// 统筹精灵动画、会话状态监听、浮窗交互与用户偏好持久化
public final class PetAppDelegate: NSObject, NSApplicationDelegate {
    private enum PrefKey {
        static let variant = "dudu.variant"
        static let size = "dudu.size"
        static let animationSpeed = "dudu.animationSpeed.v2"
        static let alwaysOnTop = "dudu.alwaysOnTop"
        static let autoExpand = "dudu.autoExpand"
        static let trayPinned = "dudu.trayPinned"
        static let showIdle = "dudu.showIdle"
        static let originX = "dudu.originX"
        static let originY = "dudu.originY"
    }

    private let defaults = UserDefaults.standard
    private let monitor = SessionMonitor()

    private var variant: PetVariant = .dudu
    private var petSize: PetSize = .medium
    private var animationSpeed: AnimationSpeed = .paused
    private var alwaysOnTop = true
    private var autoExpandOnActive = true
    private var trayPinned = false
    private var showIdleInTray = false

    private var spriteSheet: SpriteSheet!
    private var petWindow: PetWindow!
    private var petView: PetView!
    private var trayWindow: SessionTrayWindow!

    private var animTimer: Timer?
    private var currentRow: PetAnimationRow = .idle
    private var baseRow: PetAnimationRow = .idle
    private var frameIndex = 0
    private var overrideRowUntil: Date = .distantPast

    private var currentSessions: [SessionInfo] = []
    private var previousActiveIds: Set<String> = []
    private var trayVisible = false

    public func applicationDidFinishLaunching(_ notification: Notification) {
        loadPreferences()
        spriteSheet = SpriteSheet.load(variant: variant)

        let winSize = PetView.preferredWindowSize(for: petSize)
        let origin = initialOrigin(windowSize: winSize)

        petWindow = PetWindow(contentRect: NSRect(origin: origin, size: winSize))
        petWindow.setAlwaysOnTop(alwaysOnTop)

        petView = PetView(frame: NSRect(origin: .zero, size: winSize))
        petView.updateLayout(petSize: petSize)
        petView.onSingleClick = { [weak self] in self?.handlePetSingleClick() }
        petView.onDoubleClick = { AntigravityActivator.activateOrLaunch() }
        petView.onDragMoved = { [weak self] _ in
            guard let self = self, self.trayVisible else { return }
            self.trayWindow.reposition(anchorFrame: self.petWindow.frame)
        }
        petView.onDragEnded = { [weak self] newOrigin in
            self?.defaults.set(Double(newOrigin.x), forKey: PrefKey.originX)
            self?.defaults.set(Double(newOrigin.y), forKey: PrefKey.originY)
        }
        petView.contextMenuProvider = { [weak self] in self?.buildContextMenu() ?? NSMenu() }

        petWindow.contentView = petView
        petWindow.orderFrontRegardless()

        trayWindow = SessionTrayWindow()
        trayWindow.setAlwaysOnTop(alwaysOnTop)
        trayWindow.onToggleFilter = { [weak self] in
            guard let self = self else { return }
            self.showIdleInTray.toggle()
            self.defaults.set(self.showIdleInTray, forKey: PrefKey.showIdle)
            self.refreshTray()
        }
        trayWindow.onTogglePin = { [weak self] in
            guard let self = self else { return }
            self.trayPinned.toggle()
            self.defaults.set(self.trayPinned, forKey: PrefKey.trayPinned)
            self.refreshTray()
        }
        trayWindow.onClose = { [weak self] in
            self?.setTrayVisible(false)
        }
        trayWindow.onSelectSession = { session in
            AntigravityActivator.openConversation(id: session.id, title: session.title)
        }
        trayWindow.onCopySessionId = { session in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(session.id, forType: .string)
        }

        scheduleNextAnimationFrame(resetIndex: true)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleScreenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )

        monitor.start(interval: 0.5) { [weak self] sessions in
            self?.handleSessionsUpdate(sessions)
        }
    }

    public func applicationWillTerminate(_ notification: Notification) {
        NotificationCenter.default.removeObserver(self)
        animTimer?.invalidate()
        monitor.stop()
    }

    // MARK: - 偏好设置

    private func loadPreferences() {
        if let rawVar = defaults.string(forKey: PrefKey.variant), let v = PetVariant(rawValue: rawVar) {
            variant = v
        }
        if let rawSize = defaults.object(forKey: PrefKey.size) as? Double {
            switch rawSize {
            case 88: petSize = .small
            case 112: petSize = .medium
            case 136: petSize = .large
            default:
                if let s = PetSize(rawValue: CGFloat(rawSize)) {
                    petSize = s
                }
            }
        }
        if let rawSpeed = defaults.object(forKey: PrefKey.animationSpeed) as? Double,
           let spd = AnimationSpeed(rawValue: rawSpeed) {
            animationSpeed = spd
        }
        if defaults.object(forKey: PrefKey.alwaysOnTop) != nil {
            alwaysOnTop = defaults.bool(forKey: PrefKey.alwaysOnTop)
        }
        if defaults.object(forKey: PrefKey.autoExpand) != nil {
            autoExpandOnActive = defaults.bool(forKey: PrefKey.autoExpand)
        }
        trayPinned = defaults.bool(forKey: PrefKey.trayPinned)
        showIdleInTray = defaults.bool(forKey: PrefKey.showIdle)
    }

    private func initialOrigin(windowSize: NSSize) -> NSPoint {
        if defaults.object(forKey: PrefKey.originX) != nil && defaults.object(forKey: PrefKey.originY) != nil {
            let saved = NSPoint(
                x: defaults.double(forKey: PrefKey.originX),
                y: defaults.double(forKey: PrefKey.originY)
            )
            return ScreenGeometry.clampOnDrop(
                origin: saved,
                windowSize: windowSize,
                visibleFrames: NSScreen.screens.map { $0.visibleFrame }
            )
        }
        let vf = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSPoint(x: vf.maxX - windowSize.width - 28, y: max(vf.minY + 24, vf.maxY - windowSize.height - 100))
    }

    // MARK: - 会话状态更新

    private func handleSessionsUpdate(_ sessions: [SessionInfo]) {
        currentSessions = sessions
        petView.updateStatusSummary(sessions: sessions)

        let resolved = PetStateResolver.resolve(sessions: sessions, previousActiveIds: previousActiveIds)
        previousActiveIds = resolved.currentActiveIds
        baseRow = resolved.row

        if resolved.triggerCelebration {
            playTemporaryRow(.jumping, duration: 2.2)
        } else if Date() >= overrideRowUntil && currentRow != baseRow {
            currentRow = baseRow
            scheduleNextAnimationFrame(resetIndex: true)
        }

        let hasActive = sessions.contains { $0.status.isActive || $0.status == .failed }
        if autoExpandOnActive && hasActive && !trayVisible {
            setTrayVisible(true)
        } else if !trayPinned && !hasActive && trayVisible && !showIdleInTray {
            setTrayVisible(false)
        } else if trayVisible {
            refreshTray()
        }
    }

    private func handlePetSingleClick() {
        playTemporaryRow(.waving, duration: 1.2)
        setTrayVisible(!trayVisible)
    }

    private func setTrayVisible(_ visible: Bool) {
        trayVisible = visible
        if visible {
            refreshTray()
            trayWindow.orderFrontRegardless()
        } else {
            trayWindow.orderOut(nil)
        }
    }

    private func refreshTray() {
        trayWindow.update(
            sessions: currentSessions,
            showIdle: showIdleInTray,
            pinned: trayPinned,
            anchorFrame: petWindow.frame
        )
    }

    // MARK: - 帧动画循环

    private func playTemporaryRow(_ row: PetAnimationRow, duration: TimeInterval) {
        guard !animationSpeed.isPaused else { return }
        overrideRowUntil = Date().addingTimeInterval(duration)
        currentRow = row
        scheduleNextAnimationFrame(resetIndex: true)
    }

    private func scheduleNextAnimationFrame(resetIndex: Bool) {
        animTimer?.invalidate()
        animTimer = nil
        if resetIndex {
            frameIndex = 0
        }
        let now = Date()
        if animationSpeed.isPaused {
            currentRow = baseRow
            frameIndex = 0
            let frames = spriteSheet.frames(for: currentRow)
            if let first = frames.first {
                petView.setFrameImage(first)
            }
            return
        }

        if now >= overrideRowUntil && currentRow != baseRow {
            currentRow = baseRow
            frameIndex = 0
        }

        let frames = spriteSheet.frames(for: currentRow)
        guard !frames.isEmpty else { return }
        let idx = frameIndex % frames.count
        petView.setFrameImage(frames[idx])

        let durations = currentRow.frameDurations
        let baseDelay = idx < durations.count ? durations[idx] : 0.22
        let multiplier = (now < overrideRowUntil) ? min(animationSpeed.rawValue, 1.3) : animationSpeed.rawValue
        let delay = baseDelay * multiplier
        frameIndex = (idx + 1) % frames.count

        animTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            self?.scheduleNextAnimationFrame(resetIndex: false)
        }
    }

    // MARK: - 右键菜单

    private func buildContextMenu() -> NSMenu {
        let menu = NSMenu()

        let openItem = NSMenuItem(title: "打开 Antigravity", action: #selector(menuOpenAntigravity), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        let trayTitle = trayVisible ? "收起会话面板" : "展开会话面板"
        let trayItem = NSMenuItem(title: trayTitle, action: #selector(menuToggleTray), keyEquivalent: "")
        trayItem.target = self
        menu.addItem(trayItem)

        let pinItem = NSMenuItem(title: "固定面板（不自动收起）", action: #selector(menuTogglePin), keyEquivalent: "")
        pinItem.state = trayPinned ? .on : .off
        pinItem.target = self
        menu.addItem(pinItem)

        let autoItem = NSMenuItem(title: "有活跃会话时自动展开", action: #selector(menuToggleAutoExpand), keyEquivalent: "")
        autoItem.state = autoExpandOnActive ? .on : .off
        autoItem.target = self
        menu.addItem(autoItem)

        let idleItem = NSMenuItem(title: "面板显示最近空闲会话", action: #selector(menuToggleShowIdle), keyEquivalent: "")
        idleItem.state = showIdleInTray ? .on : .off
        idleItem.target = self
        menu.addItem(idleItem)

        menu.addItem(.separator())

        let variantMenu = NSMenu()
        for v in PetVariant.allCases {
            let item = NSMenuItem(title: v.displayName, action: #selector(menuSelectVariant(_:)), keyEquivalent: "")
            item.representedObject = v.rawValue
            item.state = (v == variant) ? .on : .off
            item.target = self
            variantMenu.addItem(item)
        }
        let variantRoot = NSMenuItem(title: "切换嘟嘟外观", action: nil, keyEquivalent: "")
        variantRoot.submenu = variantMenu
        menu.addItem(variantRoot)

        let sizeMenu = NSMenu()
        for s in PetSize.allCases {
            let item = NSMenuItem(title: s.displayName, action: #selector(menuSelectSize(_:)), keyEquivalent: "")
            item.representedObject = Double(s.rawValue)
            item.state = (s == petSize) ? .on : .off
            item.target = self
            sizeMenu.addItem(item)
        }
        let sizeRoot = NSMenuItem(title: "宠物大小", action: nil, keyEquivalent: "")
        sizeRoot.submenu = sizeMenu
        menu.addItem(sizeRoot)

        let speedMenu = NSMenu()
        for spd in AnimationSpeed.allCases {
            let item = NSMenuItem(title: spd.displayName, action: #selector(menuSelectSpeed(_:)), keyEquivalent: "")
            item.representedObject = spd.rawValue
            item.state = (spd == animationSpeed) ? .on : .off
            item.target = self
            speedMenu.addItem(item)
        }
        let speedRoot = NSMenuItem(title: "动画速度", action: nil, keyEquivalent: "")
        speedRoot.submenu = speedMenu
        menu.addItem(speedRoot)

        let topItem = NSMenuItem(title: "始终置顶", action: #selector(menuToggleAlwaysOnTop), keyEquivalent: "")
        topItem.state = alwaysOnTop ? .on : .off
        topItem.target = self
        menu.addItem(topItem)

        menu.addItem(.separator())

        let refreshItem = NSMenuItem(title: "立即刷新会话", action: #selector(menuRefreshNow), keyEquivalent: "")
        refreshItem.target = self
        menu.addItem(refreshItem)

        let aboutItem = NSMenuItem(title: "关于 Antigravity 嘟嘟", action: #selector(menuAbout), keyEquivalent: "")
        aboutItem.target = self
        menu.addItem(aboutItem)

        let quitItem = NSMenuItem(title: "退出嘟嘟", action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    @objc private func menuOpenAntigravity() { AntigravityActivator.activateOrLaunch() }
    @objc private func menuToggleTray() { setTrayVisible(!trayVisible) }

    @objc private func menuTogglePin() {
        trayPinned.toggle()
        defaults.set(trayPinned, forKey: PrefKey.trayPinned)
        if trayVisible { refreshTray() }
    }

    @objc private func menuToggleAutoExpand() {
        autoExpandOnActive.toggle()
        defaults.set(autoExpandOnActive, forKey: PrefKey.autoExpand)
    }

    @objc private func menuToggleShowIdle() {
        showIdleInTray.toggle()
        defaults.set(showIdleInTray, forKey: PrefKey.showIdle)
        if trayVisible { refreshTray() }
    }

    @objc private func menuSelectVariant(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let v = PetVariant(rawValue: raw) else { return }
        variant = v
        defaults.set(v.rawValue, forKey: PrefKey.variant)
        spriteSheet = SpriteSheet.load(variant: v)
        scheduleNextAnimationFrame(resetIndex: true)
    }

    @objc private func menuSelectSize(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? Double, let s = PetSize(rawValue: CGFloat(raw)) else { return }
        petSize = s
        defaults.set(raw, forKey: PrefKey.size)
        let newSize = PetView.preferredWindowSize(for: s)
        let oldFrame = petWindow.frame
        let rawOrigin = NSPoint(x: oldFrame.maxX - newSize.width, y: oldFrame.minY)
        let clampedOrigin = ScreenGeometry.clampOnDrop(
            origin: rawOrigin,
            windowSize: newSize,
            visibleFrames: NSScreen.screens.map { $0.visibleFrame }
        )
        petWindow.setFrame(NSRect(origin: clampedOrigin, size: newSize), display: true)
        petView.updateLayout(petSize: s)
        if trayVisible {
            trayWindow.reposition(anchorFrame: petWindow.frame)
        }
    }

    @objc private func handleScreenParametersChanged() {
        let clamped = ScreenGeometry.clampOnDrop(
            origin: petWindow.frame.origin,
            windowSize: petWindow.frame.size,
            visibleFrames: NSScreen.screens.map { $0.visibleFrame }
        )
        if clamped != petWindow.frame.origin {
            petWindow.setFrameOrigin(clamped)
        }
        if trayVisible {
            trayWindow.reposition(anchorFrame: petWindow.frame)
        }
    }

    @objc private func menuSelectSpeed(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? Double, let spd = AnimationSpeed(rawValue: raw) else { return }
        animationSpeed = spd
        defaults.set(raw, forKey: PrefKey.animationSpeed)
        scheduleNextAnimationFrame(resetIndex: false)
    }

    @objc private func menuToggleAlwaysOnTop() {
        alwaysOnTop.toggle()
        defaults.set(alwaysOnTop, forKey: PrefKey.alwaysOnTop)
        petWindow.setAlwaysOnTop(alwaysOnTop)
        trayWindow.setAlwaysOnTop(alwaysOnTop)
    }

    @objc private func menuRefreshNow() {
        monitor.pollNow(forcePublish: true)
    }

    @objc private func menuAbout() {
        let alert = NSAlert()
        alert.messageText = "Antigravity 桌面宠物「嘟嘟」"
        alert.informativeText = "基于本地 Codex 嘟嘟精灵图适配 Antigravity。\n实时展示等待批准、正在执行、后台任务、执行出错与待查看会话。"
        alert.alertStyle = .informational
        alert.runModal()
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }
}
