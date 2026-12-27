import AppKit
import Carbon.HIToolbox

final class AU05Controller {
    enum Mode: Equatable {
        case chat
        case sidebar
        case composerBar
        case menu(depth: Int)
        case historyScroll

        var displayName: String {
            switch self {
            case .chat: return "对话框（默认）"
            case .sidebar: return "左侧 Session 选择"
            case .composerBar: return "对话框下沿选择 (L1)"
            case .menu(let d): return "下沿子菜单 (L\(d))"
            case .historyScroll: return "历史上下文阅读"
            }
        }
    }

    private enum MenuKind {
        case keyboardMenu       // Base UI ARIA menu driven natively by Up/Down/Right/Left/Enter/Esc
        case axItems            // Custom popover/panel driven by AX element list + AXPress
    }

    private struct MenuLevel {
        var kind: MenuKind
        var items: [AXNodeInfo]
        var index: Int
        var triggerLabel: String
    }

    private struct ButtonRuntimeState {
        var held = false
        var longFired = false
        var longWork: DispatchWorkItem?
    }

    let hid: AU05HIDManager
    let configStore: ConfigStore
    let ax: IDEAdapter
    let hud = HUDOverlay()

    private(set) var mode: Mode = .chat

    private var sidebarItems: [AXNodeInfo] = []
    private var sidebarIndex: Int = 0
    private var pendingSidebarRingWork: DispatchWorkItem?
    private var pendingMenuHUDWork: DispatchWorkItem?
    private var cachedWindowFrame: CGRect?

    private var composerBarItems: [AXNodeInfo] = []
    private var composerBarIndex: Int = 0
    private var menuStack: [MenuLevel] = []

    // Per-button (slots 0, 1, 2) hold/long-press runtime state
    private var buttonStates: [Int: ButtonRuntimeState] = [:]

    // Push-to-talk runtime state
    private var pttActiveSlot: Int?
    private var pttStartedByUs = false

    // Dial single vs double vs long press detection
    private var dialHeld = false
    private var dialSkipReleaseClick = false
    private var pendingDialLongWork: DispatchWorkItem?
    private var pendingDialClickWork: DispatchWorkItem?

    // Auto-return to chat after idle in sidebar / L1 bar
    private var idleResetWork: DispatchWorkItem?

    // History Reading Mode + 120Hz Inertial Physics Scroller
    private var historyViewport: AXNodeInfo?
    private var savedMouseBeforeHistoryScroll: CGPoint?
    private var placedMouseForHistoryScroll: CGPoint?
    private var scrollTimer: DispatchSourceTimer?
    private var scrollLastTickTime: CFTimeInterval = 0
    private var scrollLastImpulseTime: CFTimeInterval = 0
    private var scrollVelocityPxPerSec: Double = 0
    private var scrollFractionalRemainder: Double = 0
    private var scrollBurstLevel: Double = 0
    private var scrollLastStepSign: Int = 0

    var onModeChange: ((Mode) -> Void)?
    var onLog: ((String) -> Void)?

    private var profile: ProfileConfig { configStore.currentProfile }
    private var appearance: AppearanceConfig { configStore.config.appearance }

    init(hid: AU05HIDManager, configStore: ConfigStore, adapter: IDEAdapter = IDEAdapterRegistry.shared.adapter(forID: "antigravity")) {
        self.hid = hid
        self.configStore = configStore
        self.ax = adapter
        applyConfigToRuntime(configStore.config, showReloadToast: false)

        self.hid.onKeyEvent = { [weak self] ev in
            DispatchQueue.main.async {
                self?.handle(ev)
            }
        }
    }

    func applyConfigToRuntime(_ cfg: AppConfig, showReloadToast: Bool) {
        hud.ringSpringOmega = CGFloat(cfg.appearance.springOmega)
        hud.ringEnabled = cfg.appearance.showRing
        hud.pillEnabled = cfg.appearance.showHUD
        if !cfg.appearance.showRing { hud.hideRing() }
        if !cfg.appearance.showHUD { hud.hidePill() }
        hid.applyMicEnable(cfg.device.keepMicEnabled)

        if showReloadToast {
            hud.showPill(
                "🔄 配置已热重载 · 方案：\(cfg.currentProfile.name)",
                color: .systemGreen,
                anchorWindowAXFrame: windowFrame(refresh: true),
                autoHideAfter: 2.0
            )
        }
    }

    func previewRingAnimation() {
        guard let wf = windowFrame(refresh: true) else { return }
        let items = ax.composerBottomBarItems()
        let firstRect = items.first?.frame ?? CGRect(x: wf.midX - 100, y: wf.maxY - 60, width: 120, height: 32)
        let secondRect = items.last?.frame ?? CGRect(x: wf.midX + 40, y: wf.maxY - 60, width: 120, height: 32)
        hud.showRing(axFrame: firstRect, color: appearance.composerBarColor.nsColor)
        hud.showPill("✨ 弹簧预览 (ω = \(Int(appearance.springOmega)))", color: appearance.menuL3Color.nsColor, anchorWindowAXFrame: wf, autoHideAfter: 1.8)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self else { return }
            self.hud.showRing(axFrame: secondRect, color: self.appearance.menuL3Color.nsColor)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.05) { [weak self] in
            guard let self, self.mode == .chat else { return }
            self.hud.hideRing()
        }
    }

    func resetToChat(focusInput: Bool = false, showToast: String? = nil) {
        stopHistoryScrollEngine()
        restoreMouseAfterHistoryScrollIfUntouched()
        historyViewport = nil
        mode = .chat
        menuStack.removeAll()
        sidebarItems.removeAll()
        composerBarItems.removeAll()
        pendingSidebarRingWork?.cancel()
        pendingSidebarRingWork = nil
        pendingMenuHUDWork?.cancel()
        pendingMenuHUDWork = nil
        idleResetWork?.cancel()
        hud.hideRing()
        if focusInput {
            ax.focusMessageBox()
        }
        if let toast = showToast {
            hud.showPill(toast, color: .systemGreen, anchorWindowAXFrame: windowFrame(), autoHideAfter: 1.5)
        }
        onModeChange?(mode)
    }

    private func windowFrame(refresh: Bool = false) -> CGRect? {
        if refresh || cachedWindowFrame == nil {
            cachedWindowFrame = ax.mainWindowFrame()
        }
        return cachedWindowFrame
    }

    private func scheduleIdleResetIfApplicable() {
        idleResetWork?.cancel()
        let seconds = profile.dial.idleResetSeconds
        guard seconds > 0 else { return }
        switch mode {
        case .sidebar, .composerBar:
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                if self.mode == .sidebar || self.mode == .composerBar {
                    self.onLog?("Idle timeout -> returning to chat mode")
                    self.resetToChat(focusInput: false, showToast: "已自动回到对话框")
                }
            }
            idleResetWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + TimeInterval(seconds), execute: work)
        case .chat, .menu, .historyScroll:
            break
        }
    }

    private func handle(_ ev: AU05KeyEvent) {
        onLog?("Event slot=\(ev.slot) down=\(ev.down) code=0x\(String(format: "%02x", ev.logicalCode)) mode=\(mode)")
        switch ev.slot {
        case 0, 1, 2:
            handleConfiguredButton(slot: ev.slot, down: ev.down)
        case 3:
            handleDialPress(down: ev.down)
        case 4:
            if ev.down { handleDialRotate(step: profile.dial.invertDirection ? -1 : +1) }
        case 5:
            if ev.down { handleDialRotate(step: profile.dial.invertDirection ? +1 : -1) }
        default:
            break
        }
    }

    // MARK: Generic Configurable Button Engine (Slots 0, 1, 2)
    private func handleConfiguredButton(slot: Int, down: Bool) {
        guard let cfg = profile.buttonConfig(for: slot) else { return }

        // Fast path 1: Strict Push-to-Talk (zero delay on both press & release)
        if cfg.shortAction.type == .pushToTalk && cfg.longAction.type == .none {
            handlePushToTalk(slot: slot, down: down)
            return
        }

        // Fast path 2: No long-press action -> fire immediately on press DOWN (zero latency!)
        if cfg.longAction.type == .none {
            if down {
                executeAction(cfg.shortAction, slot: slot)
            }
            return
        }

        // Dual short/long press path
        var state = buttonStates[slot] ?? ButtonRuntimeState()
        if down {
            guard !state.held else { return }
            state.held = true
            state.longFired = false
            state.longWork?.cancel()

            // If short action is push-to-talk while long action is ALSO set, fallback to standard hold timing
            let threshold = max(0.25, Double(cfg.longPressMs) / 1000.0)
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                var st = self.buttonStates[slot] ?? ButtonRuntimeState()
                guard st.held else { return }
                st.longFired = true
                st.longWork = nil
                self.buttonStates[slot] = st
                self.executeAction(cfg.longAction, slot: slot)
            }
            state.longWork = work
            buttonStates[slot] = state
            DispatchQueue.main.asyncAfter(deadline: .now() + threshold, execute: work)
        } else {
            guard state.held else { return }
            state.held = false
            state.longWork?.cancel()
            state.longWork = nil
            let firedLong = state.longFired
            state.longFired = false
            buttonStates[slot] = state
            if !firedLong {
                executeAction(cfg.shortAction, slot: slot)
            }
        }
    }

    private func handlePushToTalk(slot: Int, down: Bool) {
        if down {
            guard pttActiveSlot == nil else { return }
            pttActiveSlot = slot
            if mode == .historyScroll {
                resetToChat(focusInput: true)
            }
            let switched = ax.activateIfNeeded()
            let delay: TimeInterval = switched ? 0.08 : 0.0
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.pttActiveSlot == slot else { return }
                let alreadyRec = self.ax.isVoiceDictationRecording() ?? false
                if !alreadyRec {
                    self.ax.toggleVoiceDictation()
                }
                self.pttStartedByUs = true
                if self.hid.wantMicEnabled {
                    _ = self.hid.sendPayload(AU05Protocol.setMicEnable(true))
                }
                self.hid.setMicFlick(true)
                self.hud.showPill("🎙 正在语音输入…（松开停止）", color: .systemRed, anchorWindowAXFrame: self.windowFrame(refresh: true), autoHideAfter: nil)
                self.onLog?("PTT slot=\(slot) DOWN -> dictation started (alreadyRec=\(alreadyRec))")
            }
        } else {
            guard pttActiveSlot == slot else { return }
            pttActiveSlot = nil
            hid.setMicFlick(false)
            guard pttStartedByUs else {
                hud.hidePill()
                return
            }
            pttStartedByUs = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self] in
                guard let self else { return }
                let stillRec = self.ax.isVoiceDictationRecording()
                if stillRec != false {
                    self.ax.toggleVoiceDictation()
                }
                self.hud.showPill("🎙 录音已停止 · 按确认键发送", color: .systemGreen, anchorWindowAXFrame: self.windowFrame(), autoHideAfter: 1.8)
                self.onLog?("PTT slot=\(slot) UP -> dictation stopped (stillRec=\(String(describing: stillRec)))")
            }
        }
    }

    private func executeAction(_ action: ActionSpec, slot: Int) {
        switch action.type {
        case .none:
            break
        case .pushToTalk:
            _ = ax.activateIfNeeded()
            ax.toggleVoiceDictation()
            hud.showPill("🎙 切换语音听写", color: .systemRed, anchorWindowAXFrame: windowFrame(refresh: true), autoHideAfter: 1.5)
        case .confirm:
            handleConfirmPress()
        case .toggleHistoryScroll:
            handleToggleHistoryScroll()
        case .clearInput:
            handleClearInput()
        case .injectText:
            let text = action.text ?? ""
            guard !text.isEmpty else { return }
            let toast = (action.toast?.isEmpty == false) ? action.toast! : "⚡ 已输入 \(text.trimmingCharacters(in: .whitespaces))"
            let color = (action.color ?? .orange).nsColor
            injectSlashCommand(text, autoSubmit: action.autoSubmit == true, toast: toast, color: color)
        case .shortcut:
            guard let keyName = action.key, let vk = KeyCodeLookup.keyCode(for: keyName) else { return }
            let flags = KeyCodeLookup.flags(for: action.modifiers ?? [])
            let switched = ax.activateIfNeeded()
            let delay: TimeInterval = switched ? 0.06 : 0.0
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self else { return }
                self.ax.sendKey(keyCode: vk, flags: flags)
                let label = (action.toast?.isEmpty == false) ? action.toast! : "⌨️ \(action.summary)"
                self.hud.showPill(label, color: (action.color ?? .blue).nsColor, anchorWindowAXFrame: self.windowFrame(), autoHideAfter: 1.4)
                self.onLog?("Slot \(slot) -> shortcut \(action.summary)")
            }
        case .acceptStep:
            _ = ax.activateIfNeeded()
            ax.acceptWaitingStep()
            hud.showPill("✅ 已批准步骤 (⌥↩)", color: .systemGreen, anchorWindowAXFrame: windowFrame(), autoHideAfter: 1.5)
        case .rejectStep:
            _ = ax.activateIfNeeded()
            ax.rejectWaitingStep()
            hud.showPill("⛔ 已拒绝步骤 (⌥⇧⌫)", color: .systemRed, anchorWindowAXFrame: windowFrame(), autoHideAfter: 1.5)
        case .cancelAgent:
            _ = ax.activateIfNeeded()
            ax.cancelGeneration()
            hud.showPill("🛑 已中止生成 (⌃C)", color: .systemRed, anchorWindowAXFrame: windowFrame(), autoHideAfter: 1.5)
        case .newConversation:
            if mode != .chat { resetToChat(focusInput: false) }
            _ = ax.activateIfNeeded()
            ax.newConversation()
            hud.showPill("✨ 新建对话 (⌘N)", color: .systemBlue, anchorWindowAXFrame: windowFrame(refresh: true), autoHideAfter: 1.5)
        case .toggleVoiceMute:
            _ = ax.activateIfNeeded()
            ax.toggleVoiceModeMute()
            hud.showPill("🔇 切换语音模式静音 (⌥M)", color: .systemOrange, anchorWindowAXFrame: windowFrame(), autoHideAfter: 1.5)
        case .switchNextProfile:
            let next = configStore.cycleNextProfile()
            hud.showPill("🎛 已切换方案：\(next.name)", color: .systemPurple, anchorWindowAXFrame: windowFrame(refresh: true), autoHideAfter: 2.0)
            onLog?("Switched to next profile: \(next.name)")
        }
    }

    private func handleConfirmPress() {
        _ = ax.activateIfNeeded()
        switch mode {
        case .chat:
            ax.sendKey(keyCode: CGKeyCode(kVK_Return))
            onLog?("Confirm in chat -> Enter")
        case .sidebar:
            confirmSidebarSelection()
        case .composerBar:
            drillDownFromComposerBar()
        case .menu:
            drillDownOrSelectMenuItem()
        case .historyScroll:
            resetToChat(focusInput: true, showToast: "↩ 已回到输入框")
        }
    }

    private func injectSlashCommand(_ command: String, autoSubmit: Bool, toast: String, color: NSColor) {
        if mode != .chat {
            resetToChat(focusInput: false)
        }
        let switched = ax.activateIfNeeded()
        let delay: TimeInterval = switched ? 0.08 : 0.0
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            self.ax.focusMessageBox()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                self.ax.injectTextPreservingClipboard(command)
                if autoSubmit {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                        self.ax.sendKey(keyCode: CGKeyCode(kVK_Return))
                    }
                }
                self.hud.showPill(toast, color: color, anchorWindowAXFrame: self.windowFrame(refresh: true), autoHideAfter: 1.6)
                self.onLog?("Injected '\(command)' (autoSubmit=\(autoSubmit))")
            }
        }
    }

    private func handleClearInput() {
        if mode != .chat {
            resetToChat(focusInput: false)
        }
        // If voice dictation was somehow still running, stop it first cleanly
        if pttStartedByUs {
            pttStartedByUs = false
            pttActiveSlot = nil
            hid.setMicFlick(false)
            ax.toggleVoiceDictation()
        }
        let switched = ax.activateIfNeeded()
        let delay: TimeInterval = switched ? 0.08 : 0.0
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            guard self.ax.focusMessageBoxVerified() else {
                self.hud.showPill("未检测到输入框，已取消清空", color: .systemOrange, anchorWindowAXFrame: self.windowFrame(refresh: true), autoHideAfter: 1.6)
                self.onLog?("clearInput aborted: AXTextArea not focused")
                return
            }
            self.ax.sendKey(keyCode: CGKeyCode(kVK_ANSI_A), flags: .maskCommand)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.025) {
                self.ax.sendKey(keyCode: CGKeyCode(kVK_Delete))
                self.hud.showPill("🗑 已清空输入框 · 可重新语音输入", color: .systemRed, anchorWindowAXFrame: self.windowFrame(refresh: true), autoHideAfter: 1.6)
                self.onLog?("clearInput -> Cmd+A + Backspace in message box")
            }
        }
    }

    // MARK: Slot 3 — Dial Press (Single vs Double vs Long Press)
    private func handleDialPress(down: Bool) {
        if down {
            guard !dialHeld else { return }
            dialHeld = true

            // Second press inside double-click window -> fire double-click immediately!
            if let pending = pendingDialClickWork {
                pending.cancel()
                pendingDialClickWork = nil
                pendingDialLongWork?.cancel()
                pendingDialLongWork = nil
                dialSkipReleaseClick = true
                handleDialDoubleClick()
                return
            }

            dialSkipReleaseClick = false
            pendingDialLongWork?.cancel()
            pendingDialLongWork = nil

            let longAction = profile.dial.longPressAction
            if longAction.type != .none {
                let threshold = max(0.25, Double(profile.dial.longPressMs) / 1000.0)
                let work = DispatchWorkItem { [weak self] in
                    guard let self, self.dialHeld else { return }
                    self.dialSkipReleaseClick = true
                    self.pendingDialLongWork = nil
                    self.onLog?("Dial long-press fired -> \(longAction.summary)")
                    self.executeAction(longAction, slot: 3)
                }
                pendingDialLongWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + threshold, execute: work)
            }
        } else {
            guard dialHeld else { return }
            dialHeld = false
            pendingDialLongWork?.cancel()
            pendingDialLongWork = nil

            if dialSkipReleaseClick {
                dialSkipReleaseClick = false
                return
            }

            let windowSec = max(0.12, min(0.45, Double(profile.dial.doubleClickMs) / 1000.0))
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.pendingDialClickWork = nil
                self.handleDialSingleClick()
            }
            pendingDialClickWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + windowSec, execute: work)
        }
    }

    private func handleDialSingleClick() {
        let switched = ax.activateIfNeeded()
        let delay: TimeInterval = switched ? 0.06 : 0.0
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            switch self.mode {
            case .chat:
                self.triggerDialEntry(self.profile.dial.singleClickAction)
            case .sidebar:
                self.confirmSidebarSelection()
            case .composerBar:
                self.drillDownFromComposerBar()
            case .menu:
                self.drillDownOrSelectMenuItem()
            case .historyScroll:
                self.stopHistoryScrollEngine()
                self.restoreMouseAfterHistoryScrollIfUntouched()
                self.historyViewport = nil
                self.enterSidebarMode()
            }
        }
    }

    private func handleDialDoubleClick() {
        let switched = ax.activateIfNeeded()
        let delay: TimeInterval = switched ? 0.06 : 0.0
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            switch self.mode {
            case .chat:
                self.triggerDialEntry(self.profile.dial.doubleClickAction)
            case .sidebar:
                self.resetToChat(focusInput: true, showToast: "↩ 已回到对话框")
            case .composerBar:
                self.resetToChat(focusInput: true, showToast: "↩ 已回到对话框")
            case .menu:
                self.stepBackMenuLevel()
            case .historyScroll:
                self.resetToChat(focusInput: true, showToast: "↩ 已回到输入框")
            }
        }
    }

    private func triggerDialEntry(_ target: DialClickMode) {
        switch target {
        case .sidebar: enterSidebarMode()
        case .composerBar: enterComposerBarMode()
        case .none: break
        }
    }

    // MARK: Slot 4/5 — Dial Rotate (step: -1 = CCW/Left/Up, +1 = CW/Right/Down)
    private func handleDialRotate(step: Int) {
        let switched = ax.activateIfNeeded()
        switch mode {
        case .chat:
            let vk = step < 0 ? CGKeyCode(kVK_UpArrow) : CGKeyCode(kVK_DownArrow)
            ax.sendKey(keyCode: vk)
        case .sidebar:
            scheduleIdleResetIfApplicable()
            if sidebarItems.isEmpty {
                let vk = step < 0 ? CGKeyCode(kVK_UpArrow) : CGKeyCode(kVK_DownArrow)
                ax.sendKey(keyCode: vk, flags: .maskAlternate)
                hud.showPill("左侧 Session · \(step < 0 ? "上一对话" : "下一对话")", color: appearance.sidebarColor.nsColor, anchorWindowAXFrame: windowFrame(), autoHideAfter: 1.8)
            } else {
                sidebarIndex = (sidebarIndex + step + sidebarItems.count) % sidebarItems.count
                highlightCurrentSidebarItem()
            }
        case .composerBar:
            scheduleIdleResetIfApplicable()
            guard !composerBarItems.isEmpty else {
                enterComposerBarMode()
                return
            }
            composerBarIndex = (composerBarIndex + step + composerBarItems.count) % composerBarItems.count
            highlightCurrentComposerBarItem()
        case .menu:
            guard var top = menuStack.popLast() else {
                enterComposerBarMode()
                return
            }
            switch top.kind {
            case .keyboardMenu:
                menuStack.append(top)
                let vk = step < 0 ? CGKeyCode(kVK_UpArrow) : CGKeyCode(kVK_DownArrow)
                ax.sendKey(keyCode: vk)
                pendingMenuHUDWork?.cancel()
                let work = DispatchWorkItem { [weak self] in
                    self?.syncKeyboardMenuHUD()
                }
                pendingMenuHUDWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.022, execute: work)
            case .axItems:
                guard !top.items.isEmpty else {
                    enterComposerBarMode()
                    return
                }
                top.index = (top.index + step + top.items.count) % top.items.count
                menuStack.append(top)
                highlightCurrentMenuItem()
            }
        case .historyScroll:
            if switched {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
                    self?.applyHistoryScrollImpulse(step: step)
                }
            } else {
                applyHistoryScrollImpulse(step: step)
            }
        }
    }

    // MARK: History Context Reading Mode & 120Hz Inertial Physics Scroller
    private func handleToggleHistoryScroll() {
        if mode == .historyScroll {
            resetToChat(focusInput: true, showToast: "↩ 已回到输入框")
            onLog?("Exited historyScroll mode via toggle")
            return
        }
        enterHistoryScrollMode()
    }

    private func enterHistoryScrollMode() {
        if case .menu = mode {
            ax.sendKey(keyCode: CGKeyCode(kVK_Escape))
        }
        stopHistoryScrollEngine()
        menuStack.removeAll()
        sidebarItems.removeAll()
        composerBarItems.removeAll()
        pendingSidebarRingWork?.cancel()
        pendingMenuHUDWork?.cancel()
        idleResetWork?.cancel()

        let switched = ax.activateIfNeeded()
        let delay: TimeInterval = switched ? 0.08 : 0.0
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            _ = self.windowFrame(refresh: true)
            guard let vp = self.ax.chatHistoryViewport() else {
                self.hud.showPill("未检测到聊天历史区域（请确认 Antigravity 窗口在前台）", color: .systemOrange, anchorWindowAXFrame: self.windowFrame(), autoHideAfter: 2.0)
                self.onLog?("enterHistoryScrollMode failed: viewport not found")
                return
            }

            self.historyViewport = vp
            self.mode = .historyScroll
            self.onModeChange?(self.mode)

            // Move keyboard focus cleanly out of the message box onto the chat transcript container
            _ = self.ax.focusElement(vp.element)

            // Position cursor inside a safe margin of the viewport if currently outside
            self.ensureCursorInHistoryViewport(vp.frame)

            // Draw a crystal-clear transparent-center 120Hz glowing border around the chat viewport
            let borderFrame = vp.frame.insetBy(dx: 6, dy: 6)
            let accent = self.appearance.historyScrollColor.nsColor
            self.hud.showRing(axFrame: borderFrame, color: accent, fillOpacity: 0.0)
            self.hud.showPill(
                "📜 历史上下文阅读 · 转动浏览 · 确认回到输入框",
                color: accent,
                anchorWindowAXFrame: self.windowFrame(),
                autoHideAfter: 2.8
            )
            self.onLog?("Entered historyScroll mode (viewport=\(Int(vp.frame.minX)),\(Int(vp.frame.minY)),\(Int(vp.frame.width))x\(Int(vp.frame.height)))")
        }
    }

    private func ensureCursorInHistoryViewport(_ vpFrame: CGRect) {
        let cur = CGEvent(source: nil)?.location ?? .zero
        let safeInner = vpFrame.insetBy(dx: 16, dy: 24)
        if safeInner.contains(cur) {
            return
        }
        if savedMouseBeforeHistoryScroll == nil {
            savedMouseBeforeHistoryScroll = cur
        }
        // Anchor near the empty right padding of the scroll viewport so we never hover over links
        // or get trapped inside an inner horizontally scrollable code block.
        let targetX = max(vpFrame.minX + 24, vpFrame.maxX - 28)
        let targetY = vpFrame.midY
        let target = CGPoint(x: targetX, y: targetY)
        CGWarpMouseCursorPosition(target)
        CGAssociateMouseAndMouseCursorPosition(1)
        placedMouseForHistoryScroll = target
    }

    private func restoreMouseAfterHistoryScrollIfUntouched() {
        defer {
            savedMouseBeforeHistoryScroll = nil
            placedMouseForHistoryScroll = nil
        }
        guard let saved = savedMouseBeforeHistoryScroll,
              let placed = placedMouseForHistoryScroll else { return }
        let cur = CGEvent(source: nil)?.location ?? .zero
        let movedByUser = hypot(cur.x - placed.x, cur.y - placed.y) > 8.0
        if !movedByUser {
            CGWarpMouseCursorPosition(saved)
            CGAssociateMouseAndMouseCursorPosition(1)
        }
    }

    private func applyHistoryScrollImpulse(step: Int) {
        guard step != 0 else { return }
        if let vp = historyViewport {
            ensureCursorInHistoryViewport(vp.frame)
        } else if let vp = ax.chatHistoryViewport() {
            historyViewport = vp
            ensureCursorInHistoryViewport(vp.frame)
        }

        let now = CACurrentMediaTime()
        let sensitivity = max(0.4, min(2.5, profile.dial.historyScrollSensitivity))
        // step < 0 (same dial turn as UpArrow in menus) -> positive pixelDeltaY -> scrolls UP to earlier history
        // step > 0 (same dial turn as DownArrow in menus) -> negative pixelDeltaY -> scrolls DOWN to newer messages
        let scrollSign = -Double(step)
        let stepSign = step < 0 ? -1 : 1

        // Instant zero-mush braking when reversing direction
        if scrollVelocityPxPerSec != 0 && ((scrollVelocityPxPerSec > 0) != (scrollSign > 0)) {
            scrollVelocityPxPerSec = 0
            scrollFractionalRemainder = 0
            scrollBurstLevel = 0
        }

        let dtImpulse = now - scrollLastImpulseTime
        if stepSign == scrollLastStepSign && dtImpulse < 0.24 {
            scrollBurstLevel = min(1.0, scrollBurstLevel + (0.24 - dtImpulse) * 3.8)
        } else {
            scrollBurstLevel = max(0.0, scrollBurstLevel * 0.22)
        }
        scrollLastImpulseTime = now
        scrollLastStepSign = stepSign

        // Exponential viscous friction rate k = 10.5 /s (95% settled in ~285ms)
        let frictionK: Double = 10.5
        // Smooth quadratic speed curve: 1.0x (~155px) on careful single clicks, up to 3.6x (~560px/click) on fast spin
        let accelMultiplier = 1.0 + 2.6 * scrollBurstLevel * scrollBurstLevel
        let targetGlidePx = 155.0 * sensitivity * accelMultiplier
        let maxVel = 6800.0 * sensitivity

        scrollVelocityPxPerSec = max(-maxVel, min(maxVel, scrollVelocityPxPerSec + scrollSign * targetGlidePx * frictionK))
        startHistoryScrollTimerIfNeeded()
    }

    private func startHistoryScrollTimerIfNeeded() {
        guard scrollTimer == nil else { return }
        scrollLastTickTime = CACurrentMediaTime()
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
        t.schedule(deadline: .now(), repeating: .milliseconds(8), leeway: .milliseconds(1))
        t.setEventHandler { [weak self] in
            self?.historyScrollTick()
        }
        scrollTimer = t
        t.resume()
    }

    private func stopHistoryScrollEngine() {
        scrollTimer?.cancel()
        scrollTimer = nil
        scrollVelocityPxPerSec = 0
        scrollFractionalRemainder = 0
        scrollBurstLevel = 0
        scrollLastStepSign = 0
    }

    private func historyScrollTick() {
        guard mode == .historyScroll, ax.isFrontmost() else {
            stopHistoryScrollEngine()
            return
        }

        let now = CACurrentMediaTime()
        let dt = min(max(now - scrollLastTickTime, 0.002), 0.025)
        scrollLastTickTime = now

        let frictionK: Double = 10.5
        let decay = exp(-frictionK * dt)
        // Exact analytical integral of v(t) = v0 * e^(-k*t) over [0, dt]
        let displacement = scrollVelocityPxPerSec * (1.0 - decay) / frictionK
        scrollVelocityPxPerSec *= decay

        let total = displacement + scrollFractionalRemainder
        let emit = Int32(total.rounded(.towardZero))
        scrollFractionalRemainder = total - Double(emit)

        if emit != 0 {
            ax.sendSmoothScroll(pixelDeltaY: emit)
        }

        if abs(scrollVelocityPxPerSec) < 18.0 {
            let tail = Int32(scrollFractionalRemainder.rounded())
            if tail != 0 {
                ax.sendSmoothScroll(pixelDeltaY: tail)
            }
            stopHistoryScrollEngine()
        }
    }

    // MARK: Sidebar Mode Helpers
    private func enterSidebarMode() {
        _ = windowFrame(refresh: true)
        sidebarItems = ax.sidebarSessionItems()
        mode = .sidebar
        onModeChange?(mode)
        scheduleIdleResetIfApplicable()

        if sidebarItems.isEmpty {
            hud.hideRing()
            hud.showPill("📂 左侧 Session 模式 · 转动切换对话", color: appearance.sidebarColor.nsColor, anchorWindowAXFrame: windowFrame(), autoHideAfter: 2.5)
            onLog?("Entered sidebar mode (native Option+Up/Down fallback)")
        } else {
            let winTitle = ax.activeWindowTitle()
            if !winTitle.isEmpty,
               let matchIdx = sidebarItems.firstIndex(where: { $0.label.count >= 3 && winTitle.contains($0.label) }) {
                sidebarIndex = matchIdx
            } else {
                sidebarIndex = min(sidebarIndex, sidebarItems.count - 1)
            }
            highlightCurrentSidebarItem()
            onLog?("Entered sidebar mode with \(sidebarItems.count) total items (initial idx=\(sidebarIndex))")
        }
    }

    private func highlightCurrentSidebarItem() {
        guard sidebarIndex >= 0 && sidebarIndex < sidebarItems.count else { return }
        pendingSidebarRingWork?.cancel()
        let idx = sidebarIndex
        let item = sidebarItems[idx]

        let shortLabel = String(item.label.prefix(28))
        let winF = windowFrame()
        let color = appearance.sidebarColor.nsColor
        hud.showPill("📂 Session (\(idx + 1)/\(sidebarItems.count)) · \(shortLabel)", color: color, anchorWindowAXFrame: winF, autoHideAfter: 4.0)

        let immediateFrame = ax.elementFrame(item.element)
        let needsScroll: Bool = {
            if immediateFrame.height < 28 || immediateFrame.width < 100 { return true }
            if let wf = winF, (immediateFrame.minY < wf.minY + 235 || immediateFrame.maxY > wf.maxY - 65) { return true }
            return false
        }()

        if immediateFrame.height >= 16 && immediateFrame.width >= 100 {
            hud.showRing(axFrame: immediateFrame, color: color)
        }

        if needsScroll {
            ax.scrollElementToVisible(item.element)
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.mode == .sidebar, self.sidebarIndex == idx else { return }
                let scrolledFrame = self.ax.elementFrame(item.element)
                if scrolledFrame.height >= 12 && scrolledFrame.width >= 80 {
                    self.hud.showRing(axFrame: scrolledFrame, color: self.appearance.sidebarColor.nsColor)
                }
            }
            pendingSidebarRingWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.065, execute: work)
        }
    }

    private func confirmSidebarSelection() {
        if !sidebarItems.isEmpty && sidebarIndex < sidebarItems.count {
            let item = sidebarItems[sidebarIndex]
            _ = ax.pressElement(item.element)
            let shortLabel = String(item.label.prefix(24))
            onLog?("Selected sidebar session: \(item.label)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                self?.resetToChat(focusInput: true, showToast: "📂 已切换：\(shortLabel)")
            }
        } else {
            resetToChat(focusInput: true, showToast: "↩ 已回到对话框")
        }
    }

    // MARK: Composer Bottom Bar (L1) & Nested Menus (L2, L3...)
    private func enterComposerBarMode() {
        _ = windowFrame(refresh: true)
        composerBarItems = ax.composerBottomBarItems()
        guard !composerBarItems.isEmpty else {
            hud.showPill("未检测到对话框下沿控件（请确认 Antigravity 窗口在前台）", color: .systemOrange, anchorWindowAXFrame: windowFrame(), autoHideAfter: 2.2)
            onLog?("Composer bar empty")
            return
        }
        menuStack.removeAll()
        mode = .composerBar
        composerBarIndex = min(composerBarIndex, composerBarItems.count - 1)
        onModeChange?(mode)
        scheduleIdleResetIfApplicable()
        highlightCurrentComposerBarItem()
        onLog?("Entered composer bar L1 (\(composerBarItems.count) controls)")
    }

    private func highlightCurrentComposerBarItem() {
        guard composerBarIndex >= 0 && composerBarIndex < composerBarItems.count else { return }
        let item = composerBarItems[composerBarIndex]
        let freshFrame = ax.elementFrame(item.element)
        let f = freshFrame.width > 10 ? freshFrame : item.frame
        let color = appearance.composerBarColor.nsColor
        hud.showRing(axFrame: f, color: color)
        let label = friendlyControlName(item.label)
        hud.showPill("🎛 下沿 L1 (\(composerBarIndex + 1)/\(composerBarItems.count)) · \(label)", color: color, anchorWindowAXFrame: windowFrame(), autoHideAfter: 4.0)
    }

    private func drillDownFromComposerBar() {
        guard composerBarIndex >= 0 && composerBarIndex < composerBarItems.count else { return }
        let trigger = composerBarItems[composerBarIndex]
        let triggerLabel = friendlyControlName(trigger.label)
        let beforeSigs = ax.snapshotInteractiveSignatures()
        let barMinY = trigger.frame.minY

        let isModelSelector = ax.isModelSelectorControl(trigger, indexInBar: composerBarIndex)
        if isModelSelector {
            ax.openModelSelector()
            onLog?("Opened L1 model selector via adapter shortcut (keyboard menu mode)")
        } else {
            _ = ax.pressElement(trigger.element)
            onLog?("Pressed L1 composer control: \(trigger.label)")
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
            guard let self else { return }
            if let foc = self.ax.focusedElement(), foc.role == "AXMenuItem" {
                self.menuStack.append(MenuLevel(kind: .keyboardMenu, items: [], index: 0, triggerLabel: triggerLabel))
                self.mode = .menu(depth: self.menuStack.count + 1)
                self.idleResetWork?.cancel()
                self.onModeChange?(self.mode)
                self.syncKeyboardMenuHUD()
                self.onLog?("Entered keyboardMenu L2 for '\(triggerLabel)' (focused='\(foc.label)' hp=\(foc.hasPopup))")
                return
            }

            if isModelSelector {
                self.ax.sendKey(keyCode: CGKeyCode(kVK_DownArrow))
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.10) { [weak self] in
                    guard let self else { return }
                    if let foc = self.ax.focusedElement(), foc.role == "AXMenuItem" {
                        self.menuStack.append(MenuLevel(kind: .keyboardMenu, items: [], index: 0, triggerLabel: triggerLabel))
                        self.mode = .menu(depth: self.menuStack.count + 1)
                        self.idleResetWork?.cancel()
                        self.onModeChange?(self.mode)
                        self.syncKeyboardMenuHUD()
                        self.onLog?("Entered keyboardMenu L2 after Down nudge (focused='\(foc.label)' hp=\(foc.hasPopup))")
                        return
                    }
                    self.finishAXItemsFallback(beforeSigs: beforeSigs, barMinY: barMinY, triggerLabel: triggerLabel)
                }
                return
            }

            self.finishAXItemsFallback(beforeSigs: beforeSigs, barMinY: barMinY, triggerLabel: triggerLabel)
        }
    }

    private func finishAXItemsFallback(beforeSigs: Set<String>, barMinY: CGFloat, triggerLabel: String) {
        let newItems = ax.findPopupItems(beforeSignatures: beforeSigs, excludeBelowY: barMinY)
        if !newItems.isEmpty {
            menuStack.append(MenuLevel(kind: .axItems, items: newItems, index: 0, triggerLabel: triggerLabel))
            mode = .menu(depth: menuStack.count + 1)
            idleResetWork?.cancel()
            onModeChange?(mode)
            highlightCurrentMenuItem()
            onLog?("Opened axItems L2 menu for '\(triggerLabel)' with \(newItems.count) items")
        } else {
            resetToChat(focusInput: false, showToast: "✅ 已触发：\(triggerLabel)")
        }
    }

    private func menuAccent(forDepth depth: Int) -> NSColor {
        depth == 2 ? appearance.menuL2Color.nsColor : appearance.menuL3Color.nsColor
    }

    private func syncKeyboardMenuHUD() {
        guard let top = menuStack.last else { return }
        let depth = menuStack.count + 1
        guard let foc = ax.focusedElement() else { return }
        let accent = menuAccent(forDepth: depth)
        if foc.frame.width >= 16 && foc.frame.height >= 14 {
            hud.showRing(axFrame: foc.frame, color: accent)
        } else {
            hud.hideRing()
        }
        let itemName = friendlyControlName(foc.label.isEmpty ? "当前项" : foc.label)
        let suffix = foc.hasPopup ? " ›" : ""
        hud.showPill("📑 L\(depth) · \(top.triggerLabel) › \(itemName)\(suffix)", color: accent, anchorWindowAXFrame: windowFrame(), autoHideAfter: 5.0)
    }

    private func highlightCurrentMenuItem() {
        guard let top = menuStack.last else { return }
        if top.kind == .keyboardMenu {
            syncKeyboardMenuHUD()
            return
        }
        guard top.index >= 0 && top.index < top.items.count else { return }
        let item = top.items[top.index]
        ax.scrollElementToVisible(item.element)
        let freshFrame = ax.elementFrame(item.element)
        let f = freshFrame.width > 10 ? freshFrame : item.frame
        let depth = menuStack.count + 1
        let accent = menuAccent(forDepth: depth)
        hud.showRing(axFrame: f, color: accent)
        let label = friendlyControlName(item.label.isEmpty ? "选项 \(top.index + 1)" : item.label)
        hud.showPill("📑 L\(depth) · \(top.triggerLabel) › \(label) (\(top.index + 1)/\(top.items.count))", color: accent, anchorWindowAXFrame: windowFrame(), autoHideAfter: 5.0)
    }

    private func drillDownOrSelectMenuItem() {
        guard let top = menuStack.last else {
            enterComposerBarMode()
            return
        }

        if top.kind == .keyboardMenu {
            guard let foc = ax.focusedElement() else {
                enterComposerBarMode()
                return
            }
            let focLabel = friendlyControlName(foc.label.isEmpty ? "当前项" : foc.label)
            if foc.hasPopup {
                let beforeSig = foc.signature
                ax.sendKey(keyCode: CGKeyCode(kVK_RightArrow))
                onLog?("KeyboardMenu L\(menuStack.count + 1) hasPopup item '\(foc.label)' -> RightArrow into submenu")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
                    guard let self else { return }
                    if let afterFoc = self.ax.focusedElement(), afterFoc.role == "AXMenuItem", afterFoc.signature != beforeSig {
                        self.menuStack.append(MenuLevel(kind: .keyboardMenu, items: [], index: 0, triggerLabel: focLabel))
                        self.mode = .menu(depth: self.menuStack.count + 1)
                        self.onModeChange?(self.mode)
                        self.syncKeyboardMenuHUD()
                        self.onLog?("Entered keyboardMenu L\(self.menuStack.count + 1) submenu (focused='\(afterFoc.label)')")
                    } else {
                        self.onLog?("RightArrow did not change focus -> fallback Enter")
                        self.activateKeyboardMenuLeaf(label: focLabel)
                    }
                }
            } else {
                activateKeyboardMenuLeaf(label: focLabel)
            }
            return
        }

        guard top.index >= 0 && top.index < top.items.count else {
            enterComposerBarMode()
            return
        }
        let chosen = top.items[top.index]
        let chosenLabel = friendlyControlName(chosen.label.isEmpty ? "选项 \(top.index + 1)" : chosen.label)
        let beforeSigs = ax.snapshotInteractiveSignatures()
        let barMinY = composerBarItems.first?.frame.minY

        _ = ax.pressElement(chosen.element)
        onLog?("Pressed axItems menu L\(menuStack.count + 1) item: \(chosen.label)")

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
            guard let self else { return }
            let deeperItems = self.ax.findPopupItems(beforeSignatures: beforeSigs, excludeBelowY: barMinY)
            if !deeperItems.isEmpty {
                self.menuStack.append(MenuLevel(kind: .axItems, items: deeperItems, index: 0, triggerLabel: chosenLabel))
                self.mode = .menu(depth: self.menuStack.count + 1)
                self.onModeChange?(self.mode)
                self.highlightCurrentMenuItem()
                self.onLog?("Drilled into axItems L\(self.menuStack.count + 1) submenu with \(deeperItems.count) items")
                return
            }

            let stillOpen = top.items.contains { self.ax.isElementAlive($0.element) }
            if !stillOpen {
                self.resetToChat(focusInput: true, showToast: "✅ 已选择：\(chosenLabel)")
                self.onLog?("Leaf item closed popup -> returned to chat")
            } else {
                self.highlightCurrentMenuItem()
                self.hud.showPill("✓ \(chosenLabel)（双击滚轮返回）", color: self.menuAccent(forDepth: self.menuStack.count + 1), anchorWindowAXFrame: self.windowFrame(), autoHideAfter: 2.5)
            }
        }
    }

    private func activateKeyboardMenuLeaf(label: String) {
        let parentLabel = menuStack.last?.triggerLabel ?? ""
        ax.sendKey(keyCode: CGKeyCode(kVK_Return))
        onLog?("KeyboardMenu leaf '\(label)' -> Enter")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
            guard let self else { return }
            if let afterFoc = self.ax.focusedElement(), afterFoc.role == "AXMenuItem" {
                self.syncKeyboardMenuHUD()
            } else {
                let summary = parentLabel.isEmpty ? label : "\(parentLabel) · \(label)"
                self.resetToChat(focusInput: true, showToast: "✅ 已选择：\(summary)")
                self.onLog?("KeyboardMenu leaf applied -> returned to chat (\(summary))")
            }
        }
    }

    private func stepBackMenuLevel() {
        guard let top = menuStack.last else {
            resetToChat(focusInput: true, showToast: "↩ 已回到对话框")
            return
        }

        if top.kind == .keyboardMenu && menuStack.count >= 2 {
            ax.sendKey(keyCode: CGKeyCode(kVK_LeftArrow))
            _ = menuStack.popLast()
            onLog?("Stepping back keyboardMenu L\(menuStack.count + 2) -> L\(menuStack.count + 1) via LeftArrow")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.10) { [weak self] in
                guard let self else { return }
                if let foc = self.ax.focusedElement(), foc.role == "AXMenuItem" {
                    self.mode = .menu(depth: self.menuStack.count + 1)
                    self.onModeChange?(self.mode)
                    self.syncKeyboardMenuHUD()
                    self.onLog?("Back at keyboardMenu L\(self.menuStack.count + 1) (focused='\(foc.label)')")
                } else {
                    self.returnToComposerBarL1()
                }
            }
            return
        }

        ax.sendKey(keyCode: CGKeyCode(kVK_Escape))
        _ = menuStack.popLast()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self else { return }
            while let parent = self.menuStack.last {
                if parent.kind == .keyboardMenu {
                    if let foc = self.ax.focusedElement(), foc.role == "AXMenuItem" {
                        self.mode = .menu(depth: self.menuStack.count + 1)
                        self.onModeChange?(self.mode)
                        self.syncKeyboardMenuHUD()
                        return
                    }
                    _ = self.menuStack.popLast()
                } else {
                    let alive = parent.items.contains { self.ax.isElementAlive($0.element) }
                    if alive {
                        self.mode = .menu(depth: self.menuStack.count + 1)
                        self.onModeChange?(self.mode)
                        self.highlightCurrentMenuItem()
                        self.onLog?("Stepped back to axItems L\(self.menuStack.count + 1)")
                        return
                    }
                    _ = self.menuStack.popLast()
                }
            }
            self.returnToComposerBarL1()
        }
    }

    private func returnToComposerBarL1() {
        composerBarItems = ax.composerBottomBarItems()
        if !composerBarItems.isEmpty {
            mode = .composerBar
            composerBarIndex = min(composerBarIndex, composerBarItems.count - 1)
            onModeChange?(mode)
            scheduleIdleResetIfApplicable()
            highlightCurrentComposerBarItem()
            onLog?("Stepped back to L1 composer bar")
        } else {
            resetToChat(focusInput: true, showToast: "↩ 已回到对话框")
        }
    }

    private func friendlyControlName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "未命名控件" }
        if let dot = trimmed.firstIndex(of: ".") {
            return String(trimmed[..<dot])
        }
        if trimmed.count > 28 {
            return String(trimmed.prefix(28)) + "…"
        }
        return trimmed
    }
}
