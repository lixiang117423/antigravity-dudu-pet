import AppKit
import Foundation

/// 统筹精灵动画、会话状态监听、浮窗交互与用户偏好持久化
public final class PetAppDelegate: NSObject, NSApplicationDelegate {
    private enum PrefKey {
        static let variant = "dudu.variant"
        static let size = "dudu.size"
        static let fontSize = "dudu.fontSize"
        static let animationSpeed = "dudu.animationSpeed.v2"
        static let alwaysOnTop = "dudu.alwaysOnTop"
        static let autoExpand = "dudu.autoExpand"
        static let trayPinned = "dudu.trayPinned"
        static let showIdle = "dudu.showIdle"
        static let originX = "dudu.originX"
        static let originY = "dudu.originY"
        static let trayCustomWidth = "dudu.trayCustomWidth"
        static let trayCustomHeight = "dudu.trayCustomHeight"
    }

    private let defaults = UserDefaults.standard
    private let monitor = SessionMonitor()

    private var selectedPetId: String = PetCatalog.defaultPetId
    private var petCatalog: [PetDescriptor] = []
    private var petSize: PetSize = .medium
    private var fontSize: TrayFontSize = .medium
    private var animationSpeed: AnimationSpeed = .paused
    private var alwaysOnTop = true
    private var autoExpandOnActive = true
    private var trayPinned = false
    private var showIdleInTray = false
    private var customTrayWidth: CGFloat?
    private var customTrayHeight: CGFloat?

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
        petCatalog = PetCatalog.discover()
        if let resolved = PetCatalog.resolve(petId: selectedPetId, catalog: petCatalog) {
            selectedPetId = resolved.id
            spriteSheet = SpriteSheet.load(pet: resolved)
        } else {
            spriteSheet = SpriteSheet.load(petId: selectedPetId)
        }

        let winSize = PetView.preferredWindowSize(for: petSize, fontSize: fontSize)
        let origin = initialOrigin(windowSize: winSize)

        petWindow = PetWindow(contentRect: NSRect(origin: origin, size: winSize))
        petWindow.setAlwaysOnTop(alwaysOnTop)

        petView = PetView(frame: NSRect(origin: .zero, size: winSize))
        petView.updateLayout(petSize: petSize, fontSize: fontSize)
        petView.setTrayVisible(trayVisible)
        petView.onSingleClick = { [weak self] in self?.handlePetSingleClick() }
        petView.onDoubleClick = { AntigravityActivator.activateOrLaunch() }
        petView.onDragMoved = { [weak self] _ in
            guard let self = self, self.trayVisible else { return }
            self.trayWindow.reposition(anchorFrame: self.trayAnchorFrame())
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
        trayWindow.setFontSize(fontSize)
        trayWindow.setCustomSize(width: customTrayWidth, height: customTrayHeight)
        trayWindow.onChangeFontSize = { [weak self] newSize in
            self?.applyFontSize(newSize)
        }
        trayWindow.onResizeChanged = { [weak self] width, height in
            guard let self = self else { return }
            self.customTrayWidth = width
            self.customTrayHeight = height
            if let width {
                self.defaults.set(Double(width), forKey: PrefKey.trayCustomWidth)
            } else {
                self.defaults.removeObject(forKey: PrefKey.trayCustomWidth)
            }
            if let height {
                self.defaults.set(Double(height), forKey: PrefKey.trayCustomHeight)
            } else {
                self.defaults.removeObject(forKey: PrefKey.trayCustomHeight)
            }
        }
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
        if let rawPetId = defaults.string(forKey: PrefKey.variant), !rawPetId.isEmpty {
            selectedPetId = rawPetId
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
        if let rawFont = defaults.object(forKey: PrefKey.fontSize) as? Double,
           let fs = TrayFontSize(rawValue: CGFloat(rawFont)) {
            fontSize = fs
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
        if let w = defaults.object(forKey: PrefKey.trayCustomWidth) as? Double, w > 0 {
            customTrayWidth = CGFloat(w)
        }
        if let h = defaults.object(forKey: PrefKey.trayCustomHeight) as? Double, h > 0 {
            customTrayHeight = CGFloat(h)
        }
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
        petView.setTrayVisible(visible)
        if visible {
            refreshTray()
            trayWindow.orderFrontRegardless()
        } else {
            trayWindow.orderOut(nil)
        }
    }

    private func trayAnchorFrame() -> NSRect {
        let f = petWindow.frame
        let lift = fontSize.pillHeight + 4
        return NSRect(
            x: f.origin.x,
            y: f.origin.y + lift,
            width: f.width,
            height: max(1, f.height - lift)
        )
    }

    private func refreshTray() {
        trayWindow.update(
            sessions: currentSessions,
            showIdle: showIdleInTray,
            pinned: trayPinned,
            anchorFrame: trayAnchorFrame()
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

        petCatalog = PetCatalog.discover()
        let petMenu = NSMenu()
        let duduPets = petCatalog.filter { $0.id == PetCatalog.defaultPetId || $0.id == PetCatalog.duduWindowId }
        let communityBundledPets = petCatalog.filter {
            $0.source == .bundled && $0.id != PetCatalog.defaultPetId && $0.id != PetCatalog.duduWindowId
        }
        let customPets = petCatalog.filter { $0.source == .customLocal }

        func addPetMenuItem(_ pet: PetDescriptor) {
            let item = NSMenuItem(title: pet.displayName, action: #selector(menuSelectPet(_:)), keyEquivalent: "")
            item.representedObject = pet.id
            item.state = (pet.id == selectedPetId) ? .on : .off
            item.target = self
            petMenu.addItem(item)
        }

        for pet in duduPets {
            addPetMenuItem(pet)
        }
        if !duduPets.isEmpty && !communityBundledPets.isEmpty {
            petMenu.addItem(.separator())
        }
        for pet in communityBundledPets {
            addPetMenuItem(pet)
        }
        if !customPets.isEmpty {
            petMenu.addItem(.separator())
            let header = NSMenuItem(title: "本地自定义宠物", action: nil, keyEquivalent: "")
            header.isEnabled = false
            petMenu.addItem(header)
            for pet in customPets {
                addPetMenuItem(pet)
            }
        }
        petMenu.addItem(.separator())
        let openCustomDirItem = NSMenuItem(title: "打开自定义宠物目录…", action: #selector(menuOpenCustomPetsDirectory), keyEquivalent: "")
        openCustomDirItem.target = self
        petMenu.addItem(openCustomDirItem)

        let petRoot = NSMenuItem(title: "切换宠物", action: nil, keyEquivalent: "")
        petRoot.submenu = petMenu
        menu.addItem(petRoot)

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

        let fontMenu = NSMenu()
        for fs in TrayFontSize.allCases {
            let item = NSMenuItem(title: fs.displayName, action: #selector(menuSelectFontSize(_:)), keyEquivalent: "")
            item.representedObject = Double(fs.rawValue)
            item.state = (fs == fontSize) ? .on : .off
            item.target = self
            fontMenu.addItem(item)
        }
        let fontRoot = NSMenuItem(title: "字体大小", action: nil, keyEquivalent: "")
        fontRoot.submenu = fontMenu
        menu.addItem(fontRoot)

        let resetTrayItem = NSMenuItem(title: "重置浮窗大小", action: #selector(menuResetTraySize), keyEquivalent: "")
        resetTrayItem.isEnabled = trayWindow.hasCustomSize
        resetTrayItem.target = self
        menu.addItem(resetTrayItem)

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

    @objc private func menuSelectPet(_ sender: NSMenuItem) {
        guard let petId = sender.representedObject as? String, !petId.isEmpty else { return }
        petCatalog = PetCatalog.discover()
        selectedPetId = petId
        defaults.set(petId, forKey: PrefKey.variant)
        if let pet = petCatalog.first(where: { $0.id == petId }) {
            spriteSheet = SpriteSheet.load(pet: pet)
        } else {
            spriteSheet = SpriteSheet.load(petId: petId)
        }
        scheduleNextAnimationFrame(resetIndex: true)
    }

    @objc private func menuOpenCustomPetsDirectory() {
        let dir = PetCatalog.customPetsDirectory()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
    }

    @objc private func menuSelectSize(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? Double, let s = PetSize(rawValue: CGFloat(raw)) else { return }
        petSize = s
        defaults.set(raw, forKey: PrefKey.size)
        resizePetWindowKeepingAnchor()
    }

    @objc private func menuSelectFontSize(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? Double, let fs = TrayFontSize(rawValue: CGFloat(raw)) else { return }
        applyFontSize(fs)
    }

    @objc private func menuResetTraySize() {
        customTrayWidth = nil
        customTrayHeight = nil
        defaults.removeObject(forKey: PrefKey.trayCustomWidth)
        defaults.removeObject(forKey: PrefKey.trayCustomHeight)
        trayWindow.setCustomSize(width: nil, height: nil)
        if trayVisible {
            refreshTray()
        }
    }

    private func applyFontSize(_ newSize: TrayFontSize) {
        fontSize = newSize
        defaults.set(Double(newSize.rawValue), forKey: PrefKey.fontSize)
        resizePetWindowKeepingAnchor()
        trayWindow.setFontSize(newSize)
        if trayVisible {
            refreshTray()
        }
    }

    private func resizePetWindowKeepingAnchor() {
        let newSize = PetView.preferredWindowSize(for: petSize, fontSize: fontSize)
        let oldFrame = petWindow.frame
        let rawOrigin = NSPoint(x: oldFrame.maxX - newSize.width, y: oldFrame.minY)
        let clampedOrigin = ScreenGeometry.clampOnDrop(
            origin: rawOrigin,
            windowSize: newSize,
            visibleFrames: NSScreen.screens.map { $0.visibleFrame }
        )
        petWindow.setFrame(NSRect(origin: clampedOrigin, size: newSize), display: true)
        petView.updateLayout(petSize: petSize, fontSize: fontSize)
        if trayVisible {
            trayWindow.reposition(anchorFrame: trayAnchorFrame())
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
            trayWindow.reposition(anchorFrame: trayAnchorFrame())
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
        alert.informativeText = "默认以「嘟嘟」为桌面伙伴，内置 10 款 MIT / CC BY 4.0 开源社区宠物，并支持本地自定义宠物目录扩展。\n实时展示等待批准、正在执行、后台任务、执行出错与待查看会话。"
        alert.alertStyle = .informational
        alert.runModal()
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }
}
