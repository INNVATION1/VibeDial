import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// Native macOS Accessibility adapter for Google Antigravity App (`com.google.antigravity`).
/// Supports both Chinese (`zh-CN`) and English (`en-US`) UIs as well as locale-agnostic geometric fallbacks.
final class AntigravityAX: IDEAdapter {
    static let defaultBundleID = "com.google.antigravity"

    let id = "antigravity"
    let displayName = "Google Antigravity"
    let bundleID = AntigravityAX.defaultBundleID

    private let eventSource = CGEventSource(stateID: .hidSystemState)
    private var lastManualAXPid: pid_t = 0
    private let frontmostLock = NSLock()
    private var cachedFrontmostBundleID: String?
    private var workspaceObserver: NSObjectProtocol?

    init() {
        cachedFrontmostBundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let bid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
                ?? NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            self?.updateCachedFrontmost(bid)
        }
    }

    deinit {
        if let obs = workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
        }
    }

    private func updateCachedFrontmost(_ bundleID: String?) {
        frontmostLock.lock()
        cachedFrontmostBundleID = bundleID
        frontmostLock.unlock()
    }

    func runningApp() -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: Self.defaultBundleID).first
    }

    func isRunning() -> Bool {
        runningApp() != nil
    }

    /// Thread-safe O(1) check backed by `NSWorkspace.didActivateApplicationNotification` so background
    /// HID and `CGEventTap` threads can safely query frontmost status without touching AppKit.
    func isFrontmost() -> Bool {
        if Thread.isMainThread {
            let live = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            updateCachedFrontmost(live)
            return live == Self.defaultBundleID
        }
        frontmostLock.lock()
        let cached = cachedFrontmostBundleID
        frontmostLock.unlock()
        return cached == Self.defaultBundleID
    }

    @discardableResult
    func activateIfNeeded() -> Bool {
        guard let app = runningApp() else { return false }
        if !app.isActive {
            app.activate()
            return true
        }
        return false
    }

    private func axAppElement() -> AXUIElement? {
        guard let app = runningApp() else { return nil }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        if lastManualAXPid != app.processIdentifier {
            AXUIElementSetAttributeValue(axApp, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            lastManualAXPid = app.processIdentifier
        }
        return axApp
    }

    func mainWindow() -> (AXUIElement, CGRect)? {
        guard let axApp = axAppElement() else { return nil }
        var ref: CFTypeRef?
        if AXUIElementCopyAttributeValue(axApp, kAXFocusedWindowAttribute as CFString, &ref) == .success,
           let w = ref {
            let win = w as! AXUIElement
            let f = Self.frame(of: win)
            if f.width > 100 && f.height > 100 { return (win, f) }
        }
        if AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &ref) == .success,
           let wins = ref as? [AXUIElement], let win = wins.first {
            return (win, Self.frame(of: win))
        }
        return nil
    }

    func mainWindowFrame() -> CGRect? {
        mainWindow()?.1
    }

    func elementFrame(_ el: AXUIElement) -> CGRect {
        Self.frame(of: el)
    }

    static func attrString(_ el: AXUIElement, _ key: String) -> String {
        var ref: CFTypeRef?
        if AXUIElementCopyAttributeValue(el, key as CFString, &ref) == .success {
            if let s = ref as? String { return s }
        }
        return ""
    }

    func focusedElement() -> AXNodeInfo? {
        guard let axApp = axAppElement() else { return nil }
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXFocusedUIElementAttribute as CFString, &ref) == .success,
              let raw = ref else { return nil }
        let el = raw as! AXUIElement
        let role = Self.attrString(el, kAXRoleAttribute)
        let subrole = Self.attrString(el, kAXSubroleAttribute)
        let label = Self.displayLabel(of: el)
        var f = Self.frame(of: el)
        let hp = Self.attrBool(el, "AXHasPopup")

        // Nested Base UI flyout submenus (e.g. Model Thinking Effort L3: Low/Medium/High/Extra)
        // report exact Y & height in AX while Chromium clips their width to 1px at the parent menu's edge.
        // Reconstruct their real unclipped horizontal frame from the parent AXMenu's CSS width class.
        if role == "AXMenuItem" && f.width < 16 && f.height >= 14 {
            f = Self.reconstructClippedSubmenuItemFrame(el: el, clippedFrame: f)
        }

        return AXNodeInfo(element: el, role: role, subrole: subrole, label: label, frame: f, hasPopup: hp)
    }

    private static func reconstructClippedSubmenuItemFrame(el: AXUIElement, clippedFrame: CGRect) -> CGRect {
        var menuWidth: CGFloat = 160 // matches Antigravity `min-w-[160px] min-w-40`
        var parentMenuFrame: CGRect?
        var cur: AXUIElement? = el
        for _ in 0..<5 {
            var pRef: CFTypeRef?
            guard let c = cur,
                  AXUIElementCopyAttributeValue(c, kAXParentAttribute as CFString, &pRef) == .success,
                  let parentRaw = pRef else { break }
            let parentEl = parentRaw as! AXUIElement
            let pRole = attrString(parentEl, kAXRoleAttribute)
            if pRole == "AXMenu" || pRole == "AXGroup" {
                var clsRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(parentEl, "AXDOMClassList" as CFString, &clsRef) == .success,
                   let classes = clsRef as? [String],
                   let parsed = parseTailwindMinWidth(classes) {
                    menuWidth = parsed
                }
                let pf = frame(of: parentEl)
                if pf.width >= 150 && parentMenuFrame == nil {
                    parentMenuFrame = pf
                }
            }
            cur = parentEl
        }

        let itemWidth = max(110, menuWidth - 10)
        // Handle both right-side flyout (default) and left-side flip (narrow screen near right edge)
        if let pf = parentMenuFrame, clippedFrame.minX <= pf.minX + 6 {
            return CGRect(
                x: clippedFrame.minX - itemWidth - 14,
                y: clippedFrame.minY,
                width: itemWidth,
                height: clippedFrame.height
            )
        }
        return CGRect(
            x: clippedFrame.minX + 15,
            y: clippedFrame.minY,
            width: itemWidth,
            height: clippedFrame.height
        )
    }

    private static func parseTailwindMinWidth(_ classes: [String]) -> CGFloat? {
        for cls in classes {
            for prefix in ["min-w-[", "w-["] {
                if cls.hasPrefix(prefix) && cls.hasSuffix("px]") {
                    let inner = cls.dropFirst(prefix.count).dropLast(3)
                    if let v = Double(inner), v >= 80 && v <= 420 {
                        return CGFloat(v)
                    }
                }
            }
            if cls.hasPrefix("min-w-"), let units = Double(cls.dropFirst(6)), units >= 20 && units <= 100 {
                return CGFloat(units * 4.0)
            }
        }
        return nil
    }

    static func attrBool(_ el: AXUIElement, _ key: String) -> Bool {
        var ref: CFTypeRef?
        if AXUIElementCopyAttributeValue(el, key as CFString, &ref) == .success {
            if let b = ref as? Bool { return b }
            if let n = ref as? NSNumber { return n.boolValue }
        }
        return false
    }

    static func frame(of el: AXUIElement) -> CGRect {
        var posRef: CFTypeRef?, sizeRef: CFTypeRef?
        var pos = CGPoint.zero, size = CGSize.zero
        if AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &posRef) == .success, let p = posRef {
            AXValueGetValue(p as! AXValue, .cgPoint, &pos)
        }
        if AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &sizeRef) == .success, let s = sizeRef {
            AXValueGetValue(s as! AXValue, .cgSize, &size)
        }
        return CGRect(origin: pos, size: size)
    }

    static func displayLabel(of el: AXUIElement) -> String {
        let desc = attrString(el, kAXDescriptionAttribute).trimmingCharacters(in: .whitespacesAndNewlines)
        if !desc.isEmpty { return desc }
        let title = attrString(el, kAXTitleAttribute).trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty { return title }
        let help = attrString(el, kAXHelpAttribute).trimmingCharacters(in: .whitespacesAndNewlines)
        if !help.isEmpty { return help }
        let val = attrString(el, kAXValueAttribute).trimmingCharacters(in: .whitespacesAndNewlines)
        if !val.isEmpty { return String(val.prefix(40)) }
        var childrenRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &childrenRef) == .success,
           let children = childrenRef as? [AXUIElement] {
            var texts: [String] = []
            for c in children.prefix(6) {
                let r = attrString(c, kAXRoleAttribute)
                if r == "AXStaticText" {
                    let v = attrString(c, kAXValueAttribute).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !v.isEmpty { texts.append(v) }
                }
            }
            if !texts.isEmpty { return texts.joined(separator: " ") }
        }
        return ""
    }

    private func collectInteractiveNodes(maxNodes: Int = 5500) -> (winFrame: CGRect, composer: AXNodeInfo?, nodes: [AXNodeInfo])? {
        guard let (win, winFrame) = mainWindow() else { return nil }
        let interactiveRoles: Set<String> = [
            "AXButton", "AXPopUpButton", "AXMenuButton", "AXMenuItem",
            "AXRadioButton", "AXCheckBox", "AXLink", "AXTab", "AXTextArea",
            "AXTextField", "AXComboBox", "AXSwitch"
        ]
        var visited = 0
        var nodes: [AXNodeInfo] = []
        var composer: AXNodeInfo?

        func walk(_ el: AXUIElement, depth: Int) {
            if depth > 42 || visited >= maxNodes { return }
            visited += 1
            let role = Self.attrString(el, kAXRoleAttribute)
            let subrole = Self.attrString(el, kAXSubroleAttribute)
            if interactiveRoles.contains(role) {
                let f = Self.frame(of: el)
                if f.width >= 10 && f.height >= 12 && winFrame.intersects(f.insetBy(dx: -4, dy: -4)) {
                    let label = Self.displayLabel(of: el)
                    let hp = Self.attrBool(el, "AXHasPopup")
                    let info = AXNodeInfo(element: el, role: role, subrole: subrole, label: label, frame: f, hasPopup: hp)
                    nodes.append(info)
                    if role == "AXTextArea" && f.width > 200 {
                        if composer == nil || f.minY > composer!.frame.minY {
                            composer = info
                        }
                    }
                }
            }
            var childrenRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &childrenRef) == .success,
               let children = childrenRef as? [AXUIElement] {
                for c in children {
                    walk(c, depth: depth + 1)
                    if visited >= maxNodes { break }
                }
            }
        }

        walk(win, depth: 0)
        return (winFrame, composer, nodes)
    }

    func composerBottomBarItems() -> [AXNodeInfo] {
        guard let snap = collectInteractiveNodes(), let cf = snap.composer?.frame else { return [] }
        let buttonRoles: Set<String> = ["AXButton", "AXPopUpButton", "AXMenuButton", "AXCheckBox", "AXSwitch"]
        let items = snap.nodes.filter { n in
            buttonRoles.contains(n.role)
                && n.frame.minY >= cf.maxY - 8
                && n.frame.minY <= cf.maxY + 56
                && n.frame.minX >= cf.minX - 24
                && n.frame.maxX <= cf.maxX + 44
                && n.frame.height >= 16
        }
        return items.sorted { $0.frame.minX < $1.frame.minX }
    }

    /// Locale-agnostic sidebar discovery:
    /// 1. Prefers an AXGroup labeled "边栏" / "Sidebar" / "Navigation".
    /// 2. Falls back geometrically to the leftmost full-height panel (`minX ≈ win.minX`, width 160..360).
    /// Collects ALL session AXLinks (including 1px clipped offscreen ones!) plus top-nav AXButtons (Automations / 自动化).
    func sidebarSessionItems() -> [AXNodeInfo] {
        guard let (win, winFrame) = mainWindow() else { return [] }

        var labelSidebar: AXUIElement?
        var geomSidebar: AXUIElement?
        var findVisited = 0

        func findSidebar(_ el: AXUIElement, depth: Int) {
            if depth > 22 || findVisited > 2200 || labelSidebar != nil { return }
            findVisited += 1
            let role = Self.attrString(el, kAXRoleAttribute)
            if role == "AXGroup" {
                let f = Self.frame(of: el)
                let desc = Self.attrString(el, kAXDescriptionAttribute).lowercased()
                if f.width >= 150 && f.width <= 380 && f.height >= winFrame.height * 0.65 && f.minX <= winFrame.minX + 12 {
                    if desc == "边栏" || desc.contains("sidebar") || desc.contains("navigation") {
                        labelSidebar = el
                        return
                    }
                    if geomSidebar == nil {
                        geomSidebar = el
                    }
                }
            }
            var chRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &chRef) == .success,
               let ch = chRef as? [AXUIElement] {
                for c in ch { findSidebar(c, depth: depth + 1) }
            }
        }
        findSidebar(win, depth: 0)

        let sidebar = labelSidebar ?? geomSidebar
        let root = sidebar ?? win
        let sidebarMaxX = sidebar.map { Self.frame(of: $0).maxX + 10 } ?? (winFrame.minX + 320)
        var items: [AXNodeInfo] = []
        var visited = 0

        func walk(_ el: AXUIElement, depth: Int) {
            if depth > 32 || visited > 5000 { return }
            visited += 1
            let role = Self.attrString(el, kAXRoleAttribute)
            if role == "AXLink" {
                let f = Self.frame(of: el)
                if f.width >= 120 && f.height >= 1 && f.minX >= winFrame.minX && f.maxX <= sidebarMaxX {
                    let label = Self.displayLabel(of: el)
                    if !label.isEmpty {
                        let sub = Self.attrString(el, kAXSubroleAttribute)
                        let hp = Self.attrBool(el, "AXHasPopup")
                        items.append(AXNodeInfo(element: el, role: role, subrole: sub, label: label, frame: f, hasPopup: hp))
                    }
                }
            } else if role == "AXButton" {
                let f = Self.frame(of: el)
                let label = Self.displayLabel(of: el)
                let low = label.lowercased()
                let isTopNavButton = !label.isEmpty
                    && f.width >= 160 && f.height >= 20
                    && f.minX <= winFrame.minX + 18 && f.maxX <= sidebarMaxX
                    && (label == "自动化"
                        || low.contains("automation")
                        || low.contains("scheduled")
                        || (f.minY >= winFrame.minY + 35 && f.minY < winFrame.minY + 200))
                if isTopNavButton {
                    let sub = Self.attrString(el, kAXSubroleAttribute)
                    let hp = Self.attrBool(el, "AXHasPopup")
                    items.append(AXNodeInfo(element: el, role: role, subrole: sub, label: label, frame: f, hasPopup: hp))
                }
            }
            var chRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &chRef) == .success,
               let ch = chRef as? [AXUIElement] {
                for c in ch { walk(c, depth: depth + 1) }
            }
        }
        walk(root, depth: 0)
        return items
    }

    func chatHistoryViewport() -> AXNodeInfo? {
        guard let (win, winFrame) = mainWindow() else { return nil }
        var composerFrame: CGRect?
        var candidates: [(el: AXUIElement, frame: CGRect, depth: Int)] = []
        var visited = 0

        func walk(_ el: AXUIElement, depth: Int) {
            if depth > 38 || visited > 6500 { return }
            visited += 1
            let role = Self.attrString(el, kAXRoleAttribute)
            let f = Self.frame(of: el)
            if role == "AXTextArea" && f.width > 200 && winFrame.intersects(f) {
                if composerFrame == nil || f.minY > composerFrame!.minY {
                    composerFrame = f
                }
            }
            if (role == "AXGroup" || role == "AXScrollArea") && f.width >= 260 && f.height >= 160 && winFrame.intersects(f) {
                var clsRef: CFTypeRef?
                var isScrollable = (role == "AXScrollArea")
                if !isScrollable,
                   AXUIElementCopyAttributeValue(el, "AXDOMClassList" as CFString, &clsRef) == .success,
                   let classes = clsRef as? [String] {
                    for c in classes where c.contains("overflow-y-auto") || c.contains("overflow-auto") {
                        isScrollable = true
                        break
                    }
                }
                if isScrollable {
                    candidates.append((el, f, depth))
                }
            }
            var chRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &chRef) == .success,
               let ch = chRef as? [AXUIElement] {
                for c in ch {
                    walk(c, depth: depth + 1)
                    if visited > 6500 { break }
                }
            }
        }
        walk(win, depth: 0)

        // Prefer the deepest scrollable container horizontally aligned with the composer
        // and sitting directly above the composer box (handles split panes & side panels cleanly).
        if let cf = composerFrame {
            let aboveComposer = candidates.filter { cand in
                cand.frame.minX <= cf.midX && cand.frame.maxX >= cf.midX
                    && cand.frame.maxY <= cf.minY + 40
                    && cand.frame.height >= 160
            }
            if let best = aboveComposer.max(by: { $0.depth < $1.depth }) {
                return AXNodeInfo(element: best.el, role: "AXGroup", subrole: "", label: "聊天历史区域", frame: best.frame, hasPopup: false)
            }
            let aligned = candidates.filter { cand in
                cand.frame.minX <= cf.midX && cand.frame.maxX >= cf.midX && cand.frame.height >= 200
            }
            if let best = aligned.max(by: { $0.depth < $1.depth }) {
                return AXNodeInfo(element: best.el, role: "AXGroup", subrole: "", label: "聊天历史区域", frame: best.frame, hasPopup: false)
            }
            // Geometric fallback directly above the composer
            let fallbackX = max(winFrame.minX + 256, cf.minX - 120)
            let fallbackW = min(winFrame.maxX - fallbackX, max(cf.width + 240, 600))
            let fallbackY = winFrame.minY + 44
            let fallbackH = max(200, cf.minY - fallbackY - 6)
            return AXNodeInfo(
                element: win,
                role: "AXGroup",
                subrole: "",
                label: "聊天历史区域",
                frame: CGRect(x: fallbackX, y: fallbackY, width: fallbackW, height: fallbackH),
                hasPopup: false
            )
        }

        // No composer detected (e.g. read-only view): pick deepest wide scrollable container right of sidebar
        let mainPanes = candidates.filter { $0.frame.width >= 360 && $0.frame.minX >= winFrame.minX + 180 }
        if let best = mainPanes.max(by: { $0.depth < $1.depth }) {
            return AXNodeInfo(element: best.el, role: "AXGroup", subrole: "", label: "聊天历史区域", frame: best.frame, hasPopup: false)
        }
        return nil
    }

    func activeWindowTitle() -> String {
        guard let (win, _) = mainWindow() else { return "" }
        return Self.attrString(win, kAXTitleAttribute)
    }

    func snapshotInteractiveSignatures() -> Set<String> {
        guard let snap = collectInteractiveNodes() else { return [] }
        return Set(snap.nodes.map(\.signature))
    }

    func findPopupItems(beforeSignatures: Set<String>, excludeBelowY: CGFloat? = nil) -> [AXNodeInfo] {
        guard let (win, winFrame) = mainWindow() else { return [] }
        let popupContainerRoles: Set<String> = ["AXMenu", "AXPopover", "AXDialog", "AXSheet"]
        let itemRoles: Set<String> = [
            "AXMenuItem", "AXButton", "AXRadioButton", "AXCheckBox",
            "AXPopUpButton", "AXMenuButton", "AXTab", "AXSwitch", "AXLink"
        ]
        var visited = 0
        var popupContainers: [AXUIElement] = []

        func findContainers(_ el: AXUIElement, depth: Int) {
            if depth > 40 || visited > 5500 { return }
            visited += 1
            let role = Self.attrString(el, kAXRoleAttribute)
            let subrole = Self.attrString(el, kAXSubroleAttribute)
            if popupContainerRoles.contains(role) || subrole == "AXApplicationDialog" {
                let f = Self.frame(of: el)
                if f.width > 40 && f.height > 20 && winFrame.intersects(f) {
                    popupContainers.append(el)
                }
            }
            var childrenRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &childrenRef) == .success,
               let children = childrenRef as? [AXUIElement] {
                for c in children { findContainers(c, depth: depth + 1) }
            }
        }
        findContainers(win, depth: 0)

        func extractItems(from root: AXUIElement) -> [AXNodeInfo] {
            var out: [AXNodeInfo] = []
            var v = 0
            func walk(_ el: AXUIElement, depth: Int) {
                if depth > 20 || v > 800 { return }
                v += 1
                let role = Self.attrString(el, kAXRoleAttribute)
                let subrole = Self.attrString(el, kAXSubroleAttribute)
                if itemRoles.contains(role) {
                    let f = Self.frame(of: el)
                    if f.width >= 16 && f.height >= 14 && winFrame.intersects(f) {
                        let label = Self.displayLabel(of: el)
                        let hp = Self.attrBool(el, "AXHasPopup")
                        out.append(AXNodeInfo(element: el, role: role, subrole: subrole, label: label, frame: f, hasPopup: hp))
                    }
                }
                var childrenRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &childrenRef) == .success,
                   let children = childrenRef as? [AXUIElement] {
                    for c in children { walk(c, depth: depth + 1) }
                }
            }
            walk(root, depth: 0)
            return out
        }

        var containerNewItems: [AXNodeInfo] = []
        for container in popupContainers.reversed() {
            let items = extractItems(from: container)
            let newOnes = items.filter { !beforeSignatures.contains($0.signature) }
            if !newOnes.isEmpty {
                containerNewItems = newOnes
                break
            }
        }
        if !containerNewItems.isEmpty {
            return sortMenuItems(containerNewItems)
        }

        guard let snap = collectInteractiveNodes() else { return [] }
        let sidebarMaxX = snap.winFrame.minX + 270
        let newNodes = snap.nodes.filter { n in
            itemRoles.contains(n.role)
                && !beforeSignatures.contains(n.signature)
                && n.frame.minX > sidebarMaxX
                && (excludeBelowY == nil || n.frame.maxY < excludeBelowY! + 10)
        }
        return sortMenuItems(newNodes)
    }

    private func sortMenuItems(_ items: [AXNodeInfo]) -> [AXNodeInfo] {
        var dedup: [AXNodeInfo] = []
        for it in items {
            if !dedup.contains(where: { abs($0.frame.minX - it.frame.minX) < 4 && abs($0.frame.minY - it.frame.minY) < 4 }) {
                dedup.append(it)
            }
        }
        return dedup.sorted {
            if abs($0.frame.minY - $1.frame.minY) > 8 {
                return $0.frame.minY < $1.frame.minY
            }
            return $0.frame.minX < $1.frame.minX
        }
    }

    func isElementAlive(_ el: AXUIElement) -> Bool {
        let f = Self.frame(of: el)
        return f.width >= 10 && f.height >= 10
    }

    func isVoiceDictationRecording() -> Bool? {
        let bar = composerBottomBarItems()
        for item in bar {
            let l = item.label.lowercased()
            if l.contains("停止") && (l.contains("录") || l.contains("语音") || l.contains("听写")) {
                return true
            }
            if l.contains("stop") && (l.contains("record") || l.contains("dictat") || l.contains("voice") || l.contains("memo")) {
                return true
            }
            if l.contains("录制语音") || l.contains("record voice") || l.contains("voice memo") || l.contains("start dictat") || l.contains("voice input") || l.contains("dictate") {
                return false
            }
        }
        return nil
    }

    func isModelSelectorControl(_ item: AXNodeInfo, indexInBar: Int) -> Bool {
        let l = item.label.lowercased()
        if item.label.contains("选择模型") || l.contains("model") || l.contains("gemini") || l.contains("claude") || l.contains("orchestrator") {
            return true
        }
        // Geometric fallback: 2nd popup button on composer bar with wide pill width (>= 80px)
        return item.role == "AXPopUpButton" && indexInBar == 1 && item.frame.width >= 80
    }

    func openModelSelector() {
        sendKey(keyCode: CGKeyCode(kVK_ANSI_Slash), flags: .maskCommand)
    }

    func toggleVoiceDictation() {
        sendKey(keyCode: CGKeyCode(kVK_ANSI_M), flags: .maskControl)
    }

    func acceptWaitingStep() {
        sendKey(keyCode: CGKeyCode(kVK_Return), flags: .maskAlternate)
    }

    func rejectWaitingStep() {
        sendKey(keyCode: CGKeyCode(kVK_Delete), flags: [.maskAlternate, .maskShift])
    }

    func cancelGeneration() {
        sendKey(keyCode: CGKeyCode(kVK_ANSI_C), flags: .maskControl)
    }

    func newConversation() {
        sendKey(keyCode: CGKeyCode(kVK_ANSI_N), flags: .maskCommand)
    }

    func toggleVoiceModeMute() {
        sendKey(keyCode: CGKeyCode(kVK_ANSI_M), flags: .maskAlternate)
    }

    func pressElement(_ el: AXUIElement) -> Bool {
        AXUIElementPerformAction(el, "AXScrollToVisible" as CFString)
        let rc = AXUIElementPerformAction(el, kAXPressAction as CFString)
        return rc == .success
    }

    @discardableResult
    func focusElement(_ el: AXUIElement) -> Bool {
        AXUIElementSetAttributeValue(el, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success
    }

    func scrollElementToVisible(_ el: AXUIElement) {
        AXUIElementPerformAction(el, "AXScrollToVisible" as CFString)
    }

    func focusMessageBox() {
        if let snap = collectInteractiveNodes(), let composer = snap.composer {
            AXUIElementSetAttributeValue(composer.element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
            _ = AXUIElementPerformAction(composer.element, kAXPressAction as CFString)
        } else {
            sendKey(keyCode: CGKeyCode(kVK_ANSI_L), flags: .maskCommand)
        }
    }

    func focusMessageBoxVerified() -> Bool {
        if let foc = focusedElement(), foc.role == "AXTextArea" {
            return true
        }
        if let snap = collectInteractiveNodes(), let composer = snap.composer {
            AXUIElementSetAttributeValue(composer.element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
            _ = AXUIElementPerformAction(composer.element, kAXPressAction as CFString)
            usleep(25_000)
            if let foc = focusedElement(), foc.role == "AXTextArea" {
                return true
            }
        }
        sendKey(keyCode: CGKeyCode(kVK_ANSI_L), flags: .maskCommand)
        usleep(35_000)
        return focusedElement()?.role == "AXTextArea"
    }

    func sendKey(keyCode: CGKeyCode, flags: CGEventFlags = []) {
        guard let down = CGEvent(keyboardEventSource: eventSource, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: eventSource, virtualKey: keyCode, keyDown: false) else { return }
        down.flags = flags
        up.flags = flags
        down.setIntegerValueField(.eventSourceUserData, value: VibeDialSyntheticEvent.userDataTag)
        up.setIntegerValueField(.eventSourceUserData, value: VibeDialSyntheticEvent.userDataTag)
        down.post(tap: .cghidEventTap)
        usleep(4_000)
        up.post(tap: .cghidEventTap)
    }

    func sendSmoothScroll(pixelDeltaY: Int32) {
        guard pixelDeltaY != 0, isFrontmost() else { return }
        guard let ev = CGEvent(
            scrollWheelEvent2Source: eventSource,
            units: .pixel,
            wheelCount: 1,
            wheel1: pixelDeltaY,
            wheel2: 0,
            wheel3: 0
        ) else { return }
        ev.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        ev.setIntegerValueField(.eventSourceUserData, value: VibeDialSyntheticEvent.userDataTag)
        ev.post(tap: .cghidEventTap)
    }

    func injectTextPreservingClipboard(_ text: String) {
        let pb = NSPasteboard.general
        var savedItems: [[(NSPasteboard.PasteboardType, Data)]] = []
        if let items = pb.pasteboardItems {
            for item in items {
                var pairs: [(NSPasteboard.PasteboardType, Data)] = []
                for type in item.types {
                    if let data = item.data(forType: type) {
                        pairs.append((type, data))
                    }
                }
                if !pairs.isEmpty { savedItems.append(pairs) }
            }
        }

        pb.clearContents()
        pb.setString(text, forType: .string)
        let changeCountAfterSet = pb.changeCount

        sendKey(keyCode: CGKeyCode(kVK_ANSI_V), flags: .maskCommand)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
            guard pb.changeCount == changeCountAfterSet else { return }
            pb.clearContents()
            if !savedItems.isEmpty {
                var newItems: [NSPasteboardItem] = []
                for pairs in savedItems {
                    let ni = NSPasteboardItem()
                    for (t, d) in pairs { ni.setData(d, forType: t) }
                    newItems.append(ni)
                }
                pb.writeObjects(newItems)
            }
        }
    }
}
