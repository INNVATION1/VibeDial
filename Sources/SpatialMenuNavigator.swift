import AppKit
import Carbon.HIToolbox

/// Manages Accessibility-driven spatial UI navigation across Sidebar sessions, Composer Bottom Bar (L1),
/// and nested ARIA / custom popover menus (L2, L3+), with epoch-guarded async transitions and HUD rendering.
final class SpatialMenuNavigator {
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

    private let ax: IDEAdapter
    private let hud: HUDOverlay

    private var sidebarItems: [AXNodeInfo] = []
    private var sidebarIndex: Int = 0
    private var pendingSidebarRingWork: DispatchWorkItem?
    private var pendingMenuHUDWork: DispatchWorkItem?

    private var composerBarItems: [AXNodeInfo] = []
    private var composerBarIndex: Int = 0
    private var menuStack: [MenuLevel] = []

    /// Prevents duplicate async menu transitions when users rapidly double-tap during Chromium's 140–180ms popup settle window.
    private var isMenuTransitioning = false
    private var menuTransitionEpoch: UInt64 = 0

    var appearanceProvider: () -> AppearanceConfig = { .default }
    var windowFrameProvider: (Bool) -> CGRect? = { _ in nil }
    var isVoiceRecordingProvider: () -> Bool = { false }
    var currentModeProvider: () -> VibeDialController.Mode = { .chat }
    var onUpdateMode: ((VibeDialController.Mode) -> Void)?
    var onScheduleIdleReset: (() -> Void)?
    var onCancelIdleReset: (() -> Void)?
    var onResetToChat: ((Bool, String?, Bool) -> Void)?
    var onLog: ((String) -> Void)?

    init(ax: IDEAdapter, hud: HUDOverlay) {
        self.ax = ax
        self.hud = hud
    }

    func resetState() {
        isMenuTransitioning = false
        menuTransitionEpoch &+= 1
        menuStack.removeAll()
        sidebarItems.removeAll()
        composerBarItems.removeAll()
        pendingSidebarRingWork?.cancel()
        pendingSidebarRingWork = nil
        pendingMenuHUDWork?.cancel()
        pendingMenuHUDWork = nil
    }

    // MARK: - Sidebar Navigation

    func enterSidebar() {
        _ = windowFrameProvider(true)
        sidebarItems = ax.sidebarSessionItems()
        onUpdateMode?(.sidebar)
        onScheduleIdleReset?()

        if sidebarItems.isEmpty {
            hud.hideRing()
            if !isVoiceRecordingProvider() {
                hud.showPill(
                    "📂 左侧 Session 模式 · 转动切换对话",
                    color: appearanceProvider().sidebarColor.nsColor,
                    anchorWindowAXFrame: windowFrameProvider(false),
                    autoHideAfter: 2.5
                )
            }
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

    func stepSidebar(step: Int, clampAtBounds: Bool, switchedDelay: TimeInterval) {
        onScheduleIdleReset?()
        if sidebarItems.isEmpty {
            let vk = step < 0 ? CGKeyCode(kVK_UpArrow) : CGKeyCode(kVK_DownArrow)
            let send = { [weak self] in
                guard let self else { return }
                self.ax.sendKey(keyCode: vk, flags: .maskAlternate)
                if !self.isVoiceRecordingProvider() {
                    self.hud.showPill(
                        "左侧 Session · \(step < 0 ? "上一对话" : "下一对话")",
                        color: self.appearanceProvider().sidebarColor.nsColor,
                        anchorWindowAXFrame: self.windowFrameProvider(false),
                        autoHideAfter: 1.8
                    )
                }
            }
            if switchedDelay > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + switchedDelay, execute: send)
            } else {
                send()
            }
        } else {
            let next: Int
            if clampAtBounds {
                next = min(max(sidebarIndex + step, 0), sidebarItems.count - 1)
                if next == sidebarIndex { return }
            } else {
                next = (sidebarIndex + step + sidebarItems.count) % sidebarItems.count
            }
            sidebarIndex = next
            highlightCurrentSidebarItem()
        }
    }

    func confirmSidebarSelection() {
        if !sidebarItems.isEmpty && sidebarIndex < sidebarItems.count {
            let item = sidebarItems[sidebarIndex]
            _ = ax.pressElement(item.element)
            let shortLabel = String(item.label.prefix(24))
            onLog?("Selected sidebar session: \(item.label)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                self?.onResetToChat?(true, "📂 已切换：\(shortLabel)", false)
            }
        } else {
            onResetToChat?(true, "↩ 已回到对话框", false)
        }
    }

    private func highlightCurrentSidebarItem() {
        guard sidebarIndex >= 0 && sidebarIndex < sidebarItems.count else { return }
        pendingSidebarRingWork?.cancel()
        let idx = sidebarIndex
        let item = sidebarItems[idx]

        let shortLabel = String(item.label.prefix(28))
        let winF = windowFrameProvider(false)
        let color = appearanceProvider().sidebarColor.nsColor
        if !isVoiceRecordingProvider() {
            hud.showPill("📂 Session (\(idx + 1)/\(sidebarItems.count)) · \(shortLabel)", color: color, anchorWindowAXFrame: winF, autoHideAfter: 4.0)
        }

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
                guard let self, self.currentModeProvider() == .sidebar, self.sidebarIndex == idx else { return }
                let scrolledFrame = self.ax.elementFrame(item.element)
                if scrolledFrame.height >= 12 && scrolledFrame.width >= 80 {
                    self.hud.showRing(axFrame: scrolledFrame, color: self.appearanceProvider().sidebarColor.nsColor)
                }
            }
            pendingSidebarRingWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.065, execute: work)
        }
    }

    // MARK: - Composer Bottom Bar (L1) & Nested Menus (L2, L3+)

    func enterComposerBar() {
        _ = windowFrameProvider(true)
        let items = ax.composerBottomBarItems()
        guard !items.isEmpty else {
            onUpdateMode?(.chat)
            hud.hideRing()
            if !isVoiceRecordingProvider() {
                hud.showPill(
                    "未检测到对话框下沿控件（请确认 \(ax.displayName) 窗口在前台）",
                    color: .systemOrange,
                    anchorWindowAXFrame: windowFrameProvider(false),
                    autoHideAfter: 2.2
                )
            }
            onLog?("Composer bar empty")
            return
        }
        composerBarItems = items
        composerBarIndex = min(composerBarIndex, composerBarItems.count - 1)
        onUpdateMode?(.composerBar)
        onScheduleIdleReset?()
        highlightCurrentComposerBarItem()
        onLog?("Entered composer bar L1 (\(composerBarItems.count) controls)")
    }

    func stepComposerBar(step: Int) {
        onScheduleIdleReset?()
        guard !composerBarItems.isEmpty else {
            enterComposerBar()
            return
        }
        composerBarIndex = (composerBarIndex + step + composerBarItems.count) % composerBarItems.count
        highlightCurrentComposerBarItem()
    }

    func stepCurrentMenu(step: Int, switchedDelay: TimeInterval) {
        guard var top = menuStack.popLast() else {
            enterComposerBar()
            return
        }
        switch top.kind {
        case .keyboardMenu:
            menuStack.append(top)
            let vk = step < 0 ? CGKeyCode(kVK_UpArrow) : CGKeyCode(kVK_DownArrow)
            let send = { [weak self] in
                guard let self else { return }
                self.ax.sendKey(keyCode: vk)
                self.pendingMenuHUDWork?.cancel()
                let work = DispatchWorkItem { [weak self] in
                    self?.syncKeyboardMenuHUD()
                }
                self.pendingMenuHUDWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.022, execute: work)
            }
            if switchedDelay > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + switchedDelay, execute: send)
            } else {
                send()
            }
        case .axItems:
            guard !top.items.isEmpty else {
                enterComposerBar()
                return
            }
            top.index = (top.index + step + top.items.count) % top.items.count
            menuStack.append(top)
            highlightCurrentMenuItem()
        }
    }

    func drillDownFromComposerBar() {
        guard !isMenuTransitioning, composerBarIndex >= 0 && composerBarIndex < composerBarItems.count else { return }
        isMenuTransitioning = true
        menuTransitionEpoch &+= 1
        let epoch = menuTransitionEpoch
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
            guard let self, self.menuTransitionEpoch == epoch else { return }
            if let foc = self.ax.focusedElement(), foc.role == "AXMenuItem" {
                self.isMenuTransitioning = false
                self.menuStack.append(MenuLevel(kind: .keyboardMenu, items: [], index: 0, triggerLabel: triggerLabel))
                self.onCancelIdleReset?()
                self.onUpdateMode?(.menu(depth: self.menuStack.count + 1))
                self.syncKeyboardMenuHUD()
                self.onLog?("Entered keyboardMenu L2 for '\(triggerLabel)' (focused='\(foc.label)' hp=\(foc.hasPopup))")
                return
            }

            if isModelSelector {
                self.ax.sendKey(keyCode: CGKeyCode(kVK_DownArrow))
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.10) { [weak self] in
                    guard let self, self.menuTransitionEpoch == epoch else { return }
                    self.isMenuTransitioning = false
                    if let foc = self.ax.focusedElement(), foc.role == "AXMenuItem" {
                        self.menuStack.append(MenuLevel(kind: .keyboardMenu, items: [], index: 0, triggerLabel: triggerLabel))
                        self.onCancelIdleReset?()
                        self.onUpdateMode?(.menu(depth: self.menuStack.count + 1))
                        self.syncKeyboardMenuHUD()
                        self.onLog?("Entered keyboardMenu L2 after Down nudge (focused='\(foc.label)' hp=\(foc.hasPopup))")
                        return
                    }
                    self.finishAXItemsFallback(beforeSigs: beforeSigs, barMinY: barMinY, triggerLabel: triggerLabel)
                }
                return
            }

            self.isMenuTransitioning = false
            self.finishAXItemsFallback(beforeSigs: beforeSigs, barMinY: barMinY, triggerLabel: triggerLabel)
        }
    }

    func drillDownOrSelectMenuItem() {
        guard !isMenuTransitioning else { return }
        guard let top = menuStack.last else {
            enterComposerBar()
            return
        }

        if top.kind == .keyboardMenu {
            guard let foc = ax.focusedElement(), foc.role == "AXMenuItem" else {
                enterComposerBar()
                return
            }
            let focLabel = friendlyControlName(foc.label.isEmpty ? "当前项" : foc.label)
            if foc.hasPopup {
                isMenuTransitioning = true
                menuTransitionEpoch &+= 1
                let epoch = menuTransitionEpoch
                let beforeSig = foc.signature
                ax.sendKey(keyCode: CGKeyCode(kVK_RightArrow))
                onLog?("KeyboardMenu L\(menuStack.count + 1) hasPopup item '\(foc.label)' -> RightArrow into submenu")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
                    guard let self, self.menuTransitionEpoch == epoch else { return }
                    self.isMenuTransitioning = false
                    if let afterFoc = self.ax.focusedElement(), afterFoc.role == "AXMenuItem", afterFoc.signature != beforeSig {
                        self.menuStack.append(MenuLevel(kind: .keyboardMenu, items: [], index: 0, triggerLabel: focLabel))
                        self.onUpdateMode?(.menu(depth: self.menuStack.count + 1))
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
            enterComposerBar()
            return
        }
        isMenuTransitioning = true
        menuTransitionEpoch &+= 1
        let epoch = menuTransitionEpoch
        let chosen = top.items[top.index]
        let chosenLabel = friendlyControlName(chosen.label.isEmpty ? "选项 \(top.index + 1)" : chosen.label)
        let beforeSigs = ax.snapshotInteractiveSignatures()
        let barMinY = composerBarItems.first?.frame.minY

        _ = ax.pressElement(chosen.element)
        onLog?("Pressed axItems menu L\(menuStack.count + 1) item: \(chosen.label)")

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
            guard let self, self.menuTransitionEpoch == epoch else { return }
            self.isMenuTransitioning = false
            let deeperItems = self.ax.findPopupItems(beforeSignatures: beforeSigs, excludeBelowY: barMinY)
            if !deeperItems.isEmpty {
                self.menuStack.append(MenuLevel(kind: .axItems, items: deeperItems, index: 0, triggerLabel: chosenLabel))
                self.onUpdateMode?(.menu(depth: self.menuStack.count + 1))
                self.highlightCurrentMenuItem()
                self.onLog?("Drilled into axItems L\(self.menuStack.count + 1) submenu with \(deeperItems.count) items")
                return
            }

            let stillOpen = top.items.contains { self.ax.isElementAlive($0.element) }
            if !stillOpen {
                self.onResetToChat?(true, "✅ 已选择：\(chosenLabel)", false)
                self.onLog?("Leaf item closed popup -> returned to chat")
            } else {
                self.highlightCurrentMenuItem()
                if !self.isVoiceRecordingProvider() {
                    self.hud.showPill(
                        "✓ \(chosenLabel)（双击滚轮返回）",
                        color: self.menuAccent(forDepth: self.menuStack.count + 1),
                        anchorWindowAXFrame: self.windowFrameProvider(false),
                        autoHideAfter: 2.5
                    )
                }
            }
        }
    }

    func stepBackMenuLevel() {
        guard !isMenuTransitioning else { return }
        guard let top = menuStack.last else {
            onResetToChat?(true, "↩ 已回到对话框", false)
            return
        }

        isMenuTransitioning = true
        menuTransitionEpoch &+= 1
        let epoch = menuTransitionEpoch

        if top.kind == .keyboardMenu && menuStack.count >= 2 {
            ax.sendKey(keyCode: CGKeyCode(kVK_LeftArrow))
            _ = menuStack.popLast()
            onLog?("Stepping back keyboardMenu L\(menuStack.count + 2) -> L\(menuStack.count + 1) via LeftArrow")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.10) { [weak self] in
                guard let self, self.menuTransitionEpoch == epoch else { return }
                self.isMenuTransitioning = false
                if let foc = self.ax.focusedElement(), foc.role == "AXMenuItem" {
                    self.onUpdateMode?(.menu(depth: self.menuStack.count + 1))
                    self.syncKeyboardMenuHUD()
                    self.onLog?("Back at keyboardMenu L\(self.menuStack.count + 1) (focused='\(foc.label)')")
                } else {
                    self.menuStack.removeAll()
                    self.returnToComposerBarL1()
                }
            }
            return
        }

        ax.sendKey(keyCode: CGKeyCode(kVK_Escape))
        _ = menuStack.popLast()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self, self.menuTransitionEpoch == epoch else { return }
            self.isMenuTransitioning = false
            while let parent = self.menuStack.last {
                if parent.kind == .keyboardMenu {
                    if let foc = self.ax.focusedElement(), foc.role == "AXMenuItem" {
                        self.onUpdateMode?(.menu(depth: self.menuStack.count + 1))
                        self.syncKeyboardMenuHUD()
                        return
                    }
                    _ = self.menuStack.popLast()
                } else {
                    let alive = parent.items.contains { self.ax.isElementAlive($0.element) }
                    if alive {
                        self.onUpdateMode?(.menu(depth: self.menuStack.count + 1))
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

    /// 2D horizontal navigation inside an open menu (`Right` expands `hasPopup` submenus without ever firing
    /// leaf `Enter`; `Left` steps back from L3+ to L2; same-row items inside custom popovers step horizontally).
    func stepOrExpandMenuHorizontally(right: Bool, switchedDelay: TimeInterval) -> Bool {
        guard var top = menuStack.last else { return false }

        // Symmetric same-row neighbor lookup for multi-column custom popovers (`axItems`)
        if top.kind == .axItems, top.index >= 0, top.index < top.items.count {
            let cur = top.items[top.index]
            let sameRowNeighbor: Int? = {
                if right {
                    return top.items.indices
                        .filter { abs(top.items[$0].frame.midY - cur.frame.midY) <= 10 && top.items[$0].frame.midX > cur.frame.midX + 4 }
                        .min(by: { top.items[$0].frame.midX < top.items[$1].frame.midX })
                } else {
                    return top.items.indices
                        .filter { abs(top.items[$0].frame.midY - cur.frame.midY) <= 10 && top.items[$0].frame.midX < cur.frame.midX - 4 }
                        .max(by: { top.items[$0].frame.midX < top.items[$1].frame.midX })
                }
            }()
            if let nextIdx = sameRowNeighbor {
                _ = menuStack.popLast()
                top.index = nextIdx
                menuStack.append(top)
                highlightCurrentMenuItem()
                return true
            }
        }

        if right {
            guard !isMenuTransitioning else { return false }
            if top.kind == .keyboardMenu {
                guard let foc = ax.focusedElement(), foc.role == "AXMenuItem", foc.hasPopup else { return false }
                isMenuTransitioning = true
                menuTransitionEpoch &+= 1
                let epoch = menuTransitionEpoch
                let focLabel = friendlyControlName(foc.label.isEmpty ? "当前项" : foc.label)
                let beforeSig = foc.signature
                let expand = { [weak self] in
                    guard let self, self.menuTransitionEpoch == epoch else { return }
                    self.ax.sendKey(keyCode: CGKeyCode(kVK_RightArrow))
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
                        guard let self, self.menuTransitionEpoch == epoch else { return }
                        self.isMenuTransitioning = false
                        guard case .menu = self.currentModeProvider() else { return }
                        if let afterFoc = self.ax.focusedElement(), afterFoc.role == "AXMenuItem", afterFoc.signature != beforeSig {
                            self.menuStack.append(MenuLevel(kind: .keyboardMenu, items: [], index: 0, triggerLabel: focLabel))
                            self.onUpdateMode?(.menu(depth: self.menuStack.count + 1))
                            self.syncKeyboardMenuHUD()
                        }
                    }
                }
                if switchedDelay > 0 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + switchedDelay, execute: expand)
                } else {
                    expand()
                }
            } else if top.index >= 0 && top.index < top.items.count && top.items[top.index].hasPopup {
                drillDownOrSelectMenuItem()
            }
            return false
        } else {
            if menuStack.count >= 2 {
                stepBackMenuLevel()
            }
            return false
        }
    }

    private func highlightCurrentComposerBarItem() {
        guard composerBarIndex >= 0 && composerBarIndex < composerBarItems.count else { return }
        let item = composerBarItems[composerBarIndex]
        let freshFrame = ax.elementFrame(item.element)
        let f = freshFrame.width > 10 ? freshFrame : item.frame
        let color = appearanceProvider().composerBarColor.nsColor
        hud.showRing(axFrame: f, color: color)
        let label = friendlyControlName(item.label)
        if !isVoiceRecordingProvider() {
            hud.showPill("🎛 下沿 L1 (\(composerBarIndex + 1)/\(composerBarItems.count)) · \(label)", color: color, anchorWindowAXFrame: windowFrameProvider(false), autoHideAfter: 4.0)
        }
    }

    private func finishAXItemsFallback(beforeSigs: Set<String>, barMinY: CGFloat, triggerLabel: String) {
        let newItems = ax.findPopupItems(beforeSignatures: beforeSigs, excludeBelowY: barMinY)
        if !newItems.isEmpty {
            menuStack.append(MenuLevel(kind: .axItems, items: newItems, index: 0, triggerLabel: triggerLabel))
            onCancelIdleReset?()
            onUpdateMode?(.menu(depth: menuStack.count + 1))
            highlightCurrentMenuItem()
            onLog?("Opened axItems L2 menu for '\(triggerLabel)' with \(newItems.count) items")
        } else {
            onResetToChat?(false, "✅ 已触发：\(triggerLabel)", false)
        }
    }

    private func menuAccent(forDepth depth: Int) -> NSColor {
        let app = appearanceProvider()
        return depth == 2 ? app.menuL2Color.nsColor : app.menuL3Color.nsColor
    }

    private func syncKeyboardMenuHUD() {
        guard let top = menuStack.last else { return }
        let depth = menuStack.count + 1
        guard let foc = ax.focusedElement() else {
            hud.hideRing()
            return
        }
        if foc.role == "AXMenu" { return }
        guard foc.role == "AXMenuItem" else {
            onLog?("KeyboardMenu focus left AXMenuItem (now '\(foc.role)') -> unwinding menu state")
            menuStack.removeAll()
            if foc.role == "AXTextArea" {
                onResetToChat?(false, nil, false)
            } else {
                returnToComposerBarL1()
            }
            return
        }
        let accent = menuAccent(forDepth: depth)
        if foc.frame.width >= 16 && foc.frame.height >= 14 {
            hud.showRing(axFrame: foc.frame, color: accent)
        } else {
            hud.hideRing()
        }
        let itemName = friendlyControlName(foc.label.isEmpty ? "当前项" : foc.label)
        let suffix = foc.hasPopup ? " ›" : ""
        if !isVoiceRecordingProvider() {
            hud.showPill("📑 L\(depth) · \(top.triggerLabel) › \(itemName)\(suffix)", color: accent, anchorWindowAXFrame: windowFrameProvider(false), autoHideAfter: 5.0)
        }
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
        if !isVoiceRecordingProvider() {
            hud.showPill("📑 L\(depth) · \(top.triggerLabel) › \(label) (\(top.index + 1)/\(top.items.count))", color: accent, anchorWindowAXFrame: windowFrameProvider(false), autoHideAfter: 5.0)
        }
    }

    private func activateKeyboardMenuLeaf(label: String) {
        isMenuTransitioning = true
        menuTransitionEpoch &+= 1
        let epoch = menuTransitionEpoch
        let parentLabel = menuStack.last?.triggerLabel ?? ""
        ax.sendKey(keyCode: CGKeyCode(kVK_Return))
        onLog?("KeyboardMenu leaf '\(label)' -> Enter")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
            guard let self, self.menuTransitionEpoch == epoch else { return }
            self.isMenuTransitioning = false
            if let afterFoc = self.ax.focusedElement(), afterFoc.role == "AXMenuItem" {
                self.syncKeyboardMenuHUD()
            } else {
                let summary = parentLabel.isEmpty ? label : "\(parentLabel) · \(label)"
                self.onResetToChat?(true, "✅ 已选择：\(summary)", false)
                self.onLog?("KeyboardMenu leaf applied -> returned to chat (\(summary))")
            }
        }
    }

    private func returnToComposerBarL1() {
        composerBarItems = ax.composerBottomBarItems()
        if !composerBarItems.isEmpty {
            composerBarIndex = min(composerBarIndex, composerBarItems.count - 1)
            onUpdateMode?(.composerBar)
            onScheduleIdleReset?()
            highlightCurrentComposerBarItem()
            onLog?("Stepped back to L1 composer bar")
        } else {
            onResetToChat?(true, "↩ 已回到对话框", false)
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
