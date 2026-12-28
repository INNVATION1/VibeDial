import AppKit
import Carbon.HIToolbox

/// Hardware-agnostic interaction controller coordinating `HardwareHub`, `VoiceDictationCoordinator`,
/// `HistoryScrollEngine`, `SpatialMenuNavigator`, and `HUDOverlay`.
final class VibeDialController {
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

    private struct ButtonRuntimeState {
        var held = false
        var longFired = false
        var snapshotShortAction: ActionSpec = .none
        var activeScrollSign: Double?
        var longWork: DispatchWorkItem?
    }

    private struct DialPressState {
        var held = false
        var skipReleaseClick = false
        var pendingLongWork: DispatchWorkItem?
        var pendingClickWork: DispatchWorkItem?
    }

    let hardware: HardwareHub
    let configStore: ConfigStore
    let ax: IDEAdapter
    let hud = HUDOverlay()

    private let voice: VoiceDictationCoordinator
    private let scrollEngine: HistoryScrollEngine
    private let menuNavigator: SpatialMenuNavigator

    private(set) var mode: Mode = .chat
    private var cachedWindowFrame: CGRect?

    // Scoped per-(provider, button) & per-provider dial runtime states
    private var buttonStates: [ScopedButtonKey: ButtonRuntimeState] = [:]
    private var dialStates: [String: DialPressState] = [:]
    private var idleResetWork: DispatchWorkItem?

    // 2D D-Pad hold auto-repeat engine (epoch-fenced across mode changes)
    private var dpadRepeatTimer: DispatchSourceTimer?
    private var dpadRepeatKey: (providerID: String, direction: DPadDirection)?
    private var dpadRepeatEpoch: UInt64 = 0
    private var lastNavigateBackToChatTime: CFTimeInterval = 0

    var onModeChange: ((Mode) -> Void)?
    var onLog: ((String) -> Void)?

    private var profile: ProfileConfig { configStore.currentProfile }
    private var appearance: AppearanceConfig { configStore.config.appearance }

    init(
        hardware: HardwareHub,
        configStore: ConfigStore,
        adapter: IDEAdapter = IDEAdapterRegistry.shared.adapter(forID: "antigravity")
    ) {
        self.hardware = hardware
        self.configStore = configStore
        self.ax = adapter
        self.voice = VoiceDictationCoordinator(ax: adapter, hardware: hardware, hud: hud)
        self.scrollEngine = HistoryScrollEngine(ax: adapter, hud: hud)
        self.menuNavigator = SpatialMenuNavigator(ax: adapter, hud: hud)

        self.hardware.isTargetIDEFrontmost = { [weak adapter] in
            adapter?.isFrontmost() ?? false
        }

        wireSubsystems()
        applyConfigToRuntime(configStore.config, showReloadToast: false)

        self.hardware.onEvent = { [weak self] providerID, ev in
            self?.handle(providerID: providerID, event: ev)
        }
        self.hardware.onCancelProviderInputs = { [weak self] providerID in
            self?.cancelInputs(for: providerID)
        }
    }

    private func wireSubsystems() {
        voice.windowFrameProvider = { [weak self] refresh in self?.windowFrame(refresh: refresh) }
        voice.onBeforeStartRecording = { [weak self] in
            if self?.mode == .historyScroll {
                self?.resetToChat(focusInput: true, closeOpenPopup: false)
            }
        }
        voice.onLog = { [weak self] msg in self?.onLog?(msg) }

        scrollEngine.sensitivityProvider = { [weak self] in self?.profile.dial.historyScrollSensitivity ?? 1.0 }
        scrollEngine.currentModeProvider = { [weak self] in self?.mode ?? .chat }
        scrollEngine.accentColorProvider = { [weak self] in self?.appearance.historyScrollColor.nsColor ?? .systemOrange }

        menuNavigator.appearanceProvider = { [weak self] in self?.appearance ?? .default }
        menuNavigator.windowFrameProvider = { [weak self] refresh in self?.windowFrame(refresh: refresh) }
        menuNavigator.isVoiceRecordingProvider = { [weak self] in self?.voice.isRecordingActive ?? false }
        menuNavigator.currentModeProvider = { [weak self] in self?.mode ?? .chat }
        menuNavigator.onUpdateMode = { [weak self] newMode in
            guard let self else { return }
            self.cancelDPadRepeat()
            self.mode = newMode
            self.onModeChange?(newMode)
        }
        menuNavigator.onScheduleIdleReset = { [weak self] in self?.scheduleIdleResetIfApplicable() }
        menuNavigator.onCancelIdleReset = { [weak self] in
            self?.idleResetWork?.cancel()
            self?.idleResetWork = nil
        }
        menuNavigator.onResetToChat = { [weak self] focusInput, toast, closePopup in
            self?.resetToChat(focusInput: focusInput, showToast: toast, closeOpenPopup: closePopup)
        }
        menuNavigator.onLog = { [weak self] msg in self?.onLog?(msg) }
    }

    func applyConfigToRuntime(_ cfg: AppConfig, showReloadToast: Bool) {
        hud.ringSpringOmega = CGFloat(cfg.appearance.springOmega)
        hud.ringEnabled = cfg.appearance.showRing
        hud.pillEnabled = cfg.appearance.showHUD
        if !cfg.appearance.showRing { hud.hideRing() }
        if !cfg.appearance.showHUD { hud.hidePill() }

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

    /// Explicitly cancels all held inputs and timers owned by a disconnecting, paused, or sleeping provider
    /// without firing short-press actions, dial clicks, or PTT latches.
    func cancelInputs(for providerID: String) {
        let keysToCancel = buttonStates.keys.filter { $0.providerID == providerID }
        for k in keysToCancel {
            buttonStates[k]?.longWork?.cancel()
            buttonStates.removeValue(forKey: k)
        }
        if let ds = dialStates.removeValue(forKey: providerID) {
            ds.pendingLongWork?.cancel()
            ds.pendingClickWork?.cancel()
        }
        if dpadRepeatKey?.providerID == providerID {
            cancelDPadRepeat()
        }
        scrollEngine.cancelHolds(for: providerID)
        voice.cancelForProvider(providerID)
    }

    private func cleanupTransientStateBeforeModeSwitch(closeOpenPopup: Bool) {
        if closeOpenPopup, case .menu = mode, ax.isFrontmost() {
            ax.sendKey(keyCode: CGKeyCode(kVK_Escape))
        }
        cancelDPadRepeat()
        scrollEngine.stop(clearViewport: true, restoreCursor: true)
        menuNavigator.resetState()
        idleResetWork?.cancel()
        idleResetWork = nil
    }

    func resetToChat(focusInput: Bool = false, showToast: String? = nil, closeOpenPopup: Bool = true) {
        cleanupTransientStateBeforeModeSwitch(closeOpenPopup: closeOpenPopup)
        for (_, ds) in dialStates {
            ds.pendingClickWork?.cancel()
            ds.pendingLongWork?.cancel()
        }
        mode = .chat
        hud.hideRing()
        if focusInput {
            ax.focusMessageBox()
        }
        if let toast = showToast, !voice.isRecordingActive {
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

    private func resolveButtonConfig(for slot: ProfileButtonSlot) -> ButtonConfig {
        switch slot {
        case .mic: return profile.micButton
        case .confirm: return profile.confirmButton
        case .secondary: return profile.rejectButton
        }
    }

    // MARK: - Unified Event Dispatch

    private func handle(providerID: String, event: HardwareEvent) {
        onLog?("Event provider=\(providerID) event=\(event) mode=\(mode)")
        switch event {
        case .rotaryStep(let rawStep):
            guard rawStep != 0 else { return }
            let step = profile.dial.invertDirection ? -rawStep : rawStep
            handleDialRotate(step: step)
        case .dialPress(let dialProviderID, let down):
            handleDialPress(providerID: dialProviderID, down: down)
        case .dpad(let direction, let down):
            handleDPad(providerID: providerID, direction: direction, down: down)
        case .profileButton(let key, let slot, let isMenuConfirm, let down):
            let cfg = resolveButtonConfig(for: slot)
            handleConfiguredButton(key: key, config: cfg, isMenuConfirm: isMenuConfirm, down: down)
        case .customButton(let key, let cfg, let isMenuConfirm, let down):
            handleConfiguredButton(key: key, config: cfg, isMenuConfirm: isMenuConfirm, down: down)
        }
    }

    // MARK: - Scoped Button Engine

    private func handleConfiguredButton(key: ScopedButtonKey, config: ButtonConfig, isMenuConfirm: Bool, down: Bool) {
        if !down {
            if voice.ownsRelease(for: key) {
                voice.handle(key: key, down: false, allowTapLatch: hardware.prefersHybridPTT(for: key.providerID))
                return
            }
            guard var state = buttonStates.removeValue(forKey: key), state.held else { return }
            state.longWork?.cancel()
            state.longWork = nil
            if state.activeScrollSign != nil {
                scrollEngine.handleContinuousHold(key: key, sign: 0, down: false)
                return
            }
            if !state.longFired {
                executeAction(state.snapshotShortAction, sourceKey: key)
            }
            return
        }

        // Fast path 0: D-Pad center OK button inside navigation modes confirms immediately at 0ms latency
        if isMenuConfirm && mode != .chat {
            guard buttonStates[key]?.held != true else { return }
            var state = ButtonRuntimeState()
            state.held = true
            state.longFired = true
            buttonStates[key] = state
            handleConfirmPress()
            return
        }

        // Fast path 1: Push-to-Talk (strict hold-to-talk for AU05; optional tap-latch for pulse remotes)
        if config.shortAction.type == .pushToTalk && config.longAction.type == .none {
            voice.handle(key: key, down: true, allowTapLatch: hardware.prefersHybridPTT(for: key.providerID))
            return
        }

        // Fast path 2: Continuous hold-to-scroll history (`scrollHistoryUp` / `scrollHistoryDown`)
        if (config.shortAction.type == .scrollHistoryUp || config.shortAction.type == .scrollHistoryDown)
            && config.longAction.type == .none {
            guard buttonStates[key]?.held != true else { return }
            let sign: Double = (config.shortAction.type == .scrollHistoryUp) ? 1.0 : -1.0
            var state = ButtonRuntimeState()
            state.held = true
            state.activeScrollSign = sign
            buttonStates[key] = state
            scrollEngine.handleContinuousHold(key: key, sign: sign, down: true)
            return
        }

        // Fast path 2: Short-only action fires immediately on press DOWN (0ms latency)
        if config.longAction.type == .none {
            executeAction(config.shortAction, sourceKey: key)
            return
        }

        // Dual short/long press path (snapshots shortAction so mid-press profile changes never strand held state)
        guard buttonStates[key]?.held != true else { return }
        var state = ButtonRuntimeState()
        state.held = true
        state.longFired = false
        state.snapshotShortAction = config.shortAction

        let threshold = max(0.25, Double(config.longPressMs) / 1000.0)
        let work = DispatchWorkItem { [weak self] in
            guard let self, var st = self.buttonStates[key], st.held else { return }
            st.longFired = true
            st.longWork = nil
            self.buttonStates[key] = st
            self.executeAction(config.longAction, sourceKey: key)
        }
        state.longWork = work
        buttonStates[key] = state
        DispatchQueue.main.asyncAfter(deadline: .now() + threshold, execute: work)
    }

    // MARK: - Action Execution

    private func executeAction(_ action: ActionSpec, sourceKey: ScopedButtonKey) {
        switch action.type {
        case .none:
            break
        case .pushToTalk:
            if voice.isRecordingActive {
                voice.stopNow(showStoppedToast: true)
            } else {
                let switched = ax.activateIfNeeded()
                let delay: TimeInterval = switched ? 0.08 : 0.0
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    guard let self else { return }
                    self.ax.toggleVoiceDictation()
                    self.hud.showPill("🎙 切换语音听写", color: .systemRed, anchorWindowAXFrame: self.windowFrame(refresh: true), autoHideAfter: 1.5)
                }
            }
        case .confirm:
            handleConfirmPress()
        case .toggleHistoryScroll:
            handleToggleHistoryScroll()
        case .scrollHistoryUp:
            scrollEngine.performDiscreteNudge(sign: 1.0)
        case .scrollHistoryDown:
            scrollEngine.performDiscreteNudge(sign: -1.0)
        case .toggleSidebar:
            if mode == .sidebar {
                resetToChat(focusInput: true, showToast: "↩ 已回到对话框", closeOpenPopup: false)
            } else {
                enterSidebarMode()
            }
        case .toggleComposerBar:
            if mode == .composerBar {
                resetToChat(focusInput: true, showToast: "↩ 已回到对话框", closeOpenPopup: false)
            } else if case .menu = mode {
                resetToChat(focusInput: true, showToast: "↩ 已回到对话框", closeOpenPopup: true)
            } else {
                enterComposerBarMode()
            }
        case .navigateBack:
            handleNavigateBack()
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
                self.onLog?("\(sourceKey.providerID):\(sourceKey.channelID) -> shortcut \(action.summary)")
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
        let switched = ax.activateIfNeeded()
        let perform = { [weak self] in
            guard let self else { return }
            switch self.mode {
            case .chat:
                if self.voice.latched || self.voice.startedByUs {
                    self.voice.stopNow(showStoppedToast: false) { [weak self] in
                        self?.ax.sendKey(keyCode: CGKeyCode(kVK_Return))
                        self?.onLog?("Confirm in chat (after stopping dictation) -> Enter")
                    }
                } else {
                    self.ax.sendKey(keyCode: CGKeyCode(kVK_Return))
                    self.onLog?("Confirm in chat -> Enter")
                }
            case .sidebar:
                self.menuNavigator.confirmSidebarSelection()
            case .composerBar:
                self.menuNavigator.drillDownFromComposerBar()
            case .menu:
                self.menuNavigator.drillDownOrSelectMenuItem()
            case .historyScroll:
                self.resetToChat(focusInput: true, showToast: "↩ 已回到输入框", closeOpenPopup: false)
            }
        }
        if switched {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06, execute: perform)
        } else {
            perform()
        }
    }

    private func handleNavigateBack() {
        let now = CACurrentMediaTime()
        let switched = ax.activateIfNeeded()
        let perform = { [weak self] in
            guard let self else { return }
            switch self.mode {
            case .menu:
                self.menuNavigator.stepBackMenuLevel()
            case .composerBar, .sidebar, .historyScroll:
                self.lastNavigateBackToChatTime = now
                self.resetToChat(focusInput: true, showToast: "↩ 已回到对话框", closeOpenPopup: false)
            case .chat:
                if self.voice.isRecordingActive {
                    self.voice.stopNow(showStoppedToast: true)
                    return
                }
                // Absorb rapid multi-tap Back presses within 300ms of exiting a navigation overlay
                if now - self.lastNavigateBackToChatTime < 0.30 {
                    return
                }
                self.ax.sendKey(keyCode: CGKeyCode(kVK_Escape))
                self.onLog?("navigateBack in chat -> Escape")
            }
        }
        if switched {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06, execute: perform)
        } else {
            perform()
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
        let clearBlock = { [weak self] in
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

        if voice.isRecordingActive {
            voice.stopNow(showStoppedToast: false, completion: clearBlock)
            return
        }

        let switched = ax.activateIfNeeded()
        if switched {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: clearBlock)
        } else {
            clearBlock()
        }
    }

    // MARK: - Rotary Dial Press (Per-Provider Scoped Single vs Double vs Long Press)

    private func handleDialPress(providerID: String, down: Bool) {
        var st = dialStates[providerID] ?? DialPressState()
        if down {
            guard !st.held else { return }
            st.held = true

            if let pending = st.pendingClickWork {
                pending.cancel()
                st.pendingClickWork = nil
                st.pendingLongWork?.cancel()
                st.pendingLongWork = nil
                st.skipReleaseClick = true
                dialStates[providerID] = st
                handleDialDoubleClick()
                return
            }

            st.skipReleaseClick = false
            st.pendingLongWork?.cancel()
            st.pendingLongWork = nil

            let longAction = profile.dial.longPressAction
            if longAction.type != .none {
                let threshold = max(0.25, Double(profile.dial.longPressMs) / 1000.0)
                let work = DispatchWorkItem { [weak self] in
                    guard let self, var cur = self.dialStates[providerID], cur.held else { return }
                    cur.skipReleaseClick = true
                    cur.pendingLongWork = nil
                    self.dialStates[providerID] = cur
                    self.onLog?("Dial long-press fired (\(providerID)) -> \(longAction.summary)")
                    self.executeAction(longAction, sourceKey: ScopedButtonKey(providerID: providerID, channelID: "dialPress"))
                }
                st.pendingLongWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + threshold, execute: work)
            }
            dialStates[providerID] = st
        } else {
            guard st.held else { return }
            st.held = false
            st.pendingLongWork?.cancel()
            st.pendingLongWork = nil

            if st.skipReleaseClick {
                st.skipReleaseClick = false
                dialStates[providerID] = st
                return
            }

            let windowSec = max(0.12, min(0.45, Double(profile.dial.doubleClickMs) / 1000.0))
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.dialStates[providerID]?.pendingClickWork = nil
                self.handleDialSingleClick()
            }
            st.pendingClickWork = work
            dialStates[providerID] = st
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
                self.menuNavigator.confirmSidebarSelection()
            case .composerBar:
                self.menuNavigator.drillDownFromComposerBar()
            case .menu:
                self.menuNavigator.drillDownOrSelectMenuItem()
            case .historyScroll:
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
            case .sidebar, .composerBar:
                self.resetToChat(focusInput: true, showToast: "↩ 已回到对话框", closeOpenPopup: false)
            case .menu:
                self.menuNavigator.stepBackMenuLevel()
            case .historyScroll:
                self.resetToChat(focusInput: true, showToast: "↩ 已回到输入框", closeOpenPopup: false)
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

    // MARK: - 1D Rotary Dial Rotate

    private func handleDialRotate(step: Int) {
        let switched = ax.activateIfNeeded()
        let delay: TimeInterval = switched ? 0.06 : 0.0

        switch mode {
        case .chat:
            let vk = step < 0 ? CGKeyCode(kVK_UpArrow) : CGKeyCode(kVK_DownArrow)
            if switched {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    self?.ax.sendKey(keyCode: vk)
                }
            } else {
                ax.sendKey(keyCode: vk)
            }
        case .sidebar:
            menuNavigator.stepSidebar(step: step, clampAtBounds: false, switchedDelay: delay)
        case .composerBar:
            menuNavigator.stepComposerBar(step: step)
        case .menu:
            menuNavigator.stepCurrentMenu(step: step, switchedDelay: delay)
        case .historyScroll:
            if switched {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    self?.scrollEngine.applyRotaryImpulse(step: step)
                }
            } else {
                scrollEngine.applyRotaryImpulse(step: step)
            }
        }
    }

    // MARK: - 2D D-Pad Spatial Navigation & Epoch-Fenced Auto-Repeat

    private func handleDPad(providerID: String, direction: DPadDirection, down: Bool) {
        let scrollKey = ScopedButtonKey(providerID: providerID, channelID: "dpad.\(direction.rawValue)")

        if !down {
            if let active = dpadRepeatKey, active.providerID == providerID && active.direction == direction {
                cancelDPadRepeat()
            }
            scrollEngine.handleContinuousHold(key: scrollKey, sign: 0, down: false)
            return
        }

        if mode == .historyScroll {
            switch direction {
            case .up:
                cancelDPadRepeat()
                scrollEngine.handleContinuousHold(key: scrollKey, sign: 1.0, down: true)
            case .down:
                cancelDPadRepeat()
                scrollEngine.handleContinuousHold(key: scrollKey, sign: -1.0, down: true)
            case .left, .right:
                break // Ignore lateral thumb roll on circular D-Pad rings while scrolling history
            }
            return
        }

        let repeatable = performDPadStep(direction: direction, isRepeat: false)
        if repeatable {
            startDPadRepeat(providerID: providerID, direction: direction)
        } else {
            cancelDPadRepeat()
        }
    }

    private func startDPadRepeat(providerID: String, direction: DPadDirection) {
        cancelDPadRepeat()
        dpadRepeatKey = (providerID, direction)
        let epoch = dpadRepeatEpoch
        let startMode = mode

        let t = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
        t.schedule(deadline: .now() + .milliseconds(300), repeating: .milliseconds(70), leeway: .milliseconds(4))
        t.setEventHandler { [weak self] in
            guard let self, self.dpadRepeatEpoch == epoch, self.mode == startMode else {
                self?.cancelDPadRepeat()
                return
            }
            if !self.performDPadStep(direction: direction, isRepeat: true) {
                self.cancelDPadRepeat()
            }
        }
        dpadRepeatTimer = t
        t.resume()
    }

    private func cancelDPadRepeat() {
        dpadRepeatTimer?.cancel()
        dpadRepeatTimer = nil
        dpadRepeatKey = nil
        dpadRepeatEpoch &+= 1
    }

    /// Executes one 2D D-Pad step and returns `true` iff holding the button should auto-repeat in the current mode.
    private func performDPadStep(direction: DPadDirection, isRepeat: Bool) -> Bool {
        let switched = ax.activateIfNeeded()
        let delay: TimeInterval = switched ? 0.06 : 0.0

        switch mode {
        case .chat:
            let vk: CGKeyCode
            switch direction {
            case .up: vk = CGKeyCode(kVK_UpArrow)
            case .down: vk = CGKeyCode(kVK_DownArrow)
            case .left: vk = CGKeyCode(kVK_LeftArrow)
            case .right: vk = CGKeyCode(kVK_RightArrow)
            }
            if switched {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    self?.ax.sendKey(keyCode: vk)
                }
            } else {
                ax.sendKey(keyCode: vk)
            }
            return true

        case .sidebar:
            switch direction {
            case .up:
                menuNavigator.stepSidebar(step: -1, clampAtBounds: isRepeat, switchedDelay: delay)
                return true
            case .down:
                menuNavigator.stepSidebar(step: +1, clampAtBounds: isRepeat, switchedDelay: delay)
                return true
            case .right:
                resetToChat(focusInput: true, showToast: "↩ 已回到对话框", closeOpenPopup: false)
                return false
            case .left:
                scheduleIdleResetIfApplicable()
                return false
            }

        case .composerBar:
            switch direction {
            case .left:
                menuNavigator.stepComposerBar(step: -1)
                return true
            case .right:
                menuNavigator.stepComposerBar(step: +1)
                return true
            case .up:
                // Composer bar sits physically below AXTextArea -> Up returns naturally to the input box
                resetToChat(focusInput: true, showToast: "↩ 已回到输入框", closeOpenPopup: false)
                return false
            case .down:
                scheduleIdleResetIfApplicable()
                return false
            }

        case .menu:
            switch direction {
            case .up:
                menuNavigator.stepCurrentMenu(step: -1, switchedDelay: delay)
                return true
            case .down:
                menuNavigator.stepCurrentMenu(step: +1, switchedDelay: delay)
                return true
            case .right:
                return menuNavigator.stepOrExpandMenuHorizontally(right: true, switchedDelay: delay)
            case .left:
                return menuNavigator.stepOrExpandMenuHorizontally(right: false, switchedDelay: delay)
            }

        case .historyScroll:
            return false
        }
    }

    // MARK: - Mode Entry Helpers

    private func enterSidebarMode() {
        cleanupTransientStateBeforeModeSwitch(closeOpenPopup: true)
        menuNavigator.enterSidebar()
    }

    private func enterComposerBarMode() {
        cleanupTransientStateBeforeModeSwitch(closeOpenPopup: true)
        menuNavigator.enterComposerBar()
    }

    private func handleToggleHistoryScroll() {
        if mode == .historyScroll {
            resetToChat(focusInput: true, showToast: "↩ 已回到输入框", closeOpenPopup: false)
            onLog?("Exited historyScroll mode via toggle")
            return
        }
        enterHistoryScrollMode()
    }

    private func enterHistoryScrollMode() {
        cleanupTransientStateBeforeModeSwitch(closeOpenPopup: true)

        let switched = ax.activateIfNeeded()
        let delay: TimeInterval = switched ? 0.08 : 0.0
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            _ = self.windowFrame(refresh: true)
            guard let vp = self.scrollEngine.resolveViewport(forceRefresh: true) else {
                self.mode = .chat
                self.hud.hideRing()
                self.onModeChange?(self.mode)
                self.hud.showPill("未检测到聊天历史区域（请确认 \(self.ax.displayName) 窗口在前台）", color: .systemOrange, anchorWindowAXFrame: self.windowFrame(), autoHideAfter: 2.0)
                self.onLog?("enterHistoryScrollMode failed: viewport not found")
                return
            }

            self.mode = .historyScroll
            self.onModeChange?(self.mode)
            _ = self.ax.focusElement(vp.element)
            self.scrollEngine.ensureCursorInViewport(vp.frame)

            let borderFrame = vp.frame.insetBy(dx: 6, dy: 6)
            let accent = self.appearance.historyScrollColor.nsColor
            self.hud.showRing(axFrame: borderFrame, color: accent, fillOpacity: 0.0)
            if !self.voice.isRecordingActive {
                self.hud.showPill(
                    "📜 历史上下文阅读 · 转动浏览 · 确认回到输入框",
                    color: accent,
                    anchorWindowAXFrame: self.windowFrame(),
                    autoHideAfter: 2.8
                )
            }
            self.onLog?("Entered historyScroll mode (viewport=\(Int(vp.frame.minX)),\(Int(vp.frame.minY)),\(Int(vp.frame.width))x\(Int(vp.frame.height)))")
        }
    }
}
