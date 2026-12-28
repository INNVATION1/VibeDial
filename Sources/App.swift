import AppKit
import ApplicationServices
import ServiceManagement
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let reopenNotification = Notification.Name("dev.vibedial.app.openSettings")

    private var statusItem: NSStatusItem!
    private let configStore = ConfigStore(autoLoad: false)
    private let hardwareHub = HardwareHub()
    private let deviceStatus = DeviceStatusModel()
    private let permissionModel = PermissionStatusModel()
    private var controller: VibeDialController!
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private var permissionPollTimer: Timer?
    private var signalSources: [DispatchSourceSignal] = []
    private let logQueue = DispatchQueue(label: "dev.vibedial.log", qos: .utility)
    private let logDateFormatter = ISO8601DateFormatter()

    private var logURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/VibeDial.log")
    }

    func log(_ msg: String) {
        let now = Date()
        let url = logURL
        logQueue.async { [logDateFormatter] in
            let line = "\(logDateFormatter.string(from: now)) \(msg)\n"
            if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
               let size = attrs[.size] as? Int, size > 512_000 {
                try? Data().write(to: url)
            }
            if !FileManager.default.fileExists(atPath: url.path) {
                FileManager.default.createFile(atPath: url.path, contents: nil)
            }
            if let fh = try? FileHandle(forWritingTo: url) {
                defer { try? fh.close() }
                _ = try? fh.seekToEnd()
                try? fh.write(contentsOf: Data(line.utf8))
            }
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Single-instance check: if another instance is already running, ask it to pop open Settings and exit.
        if let bid = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: bid).count > 1 {
            DistributedNotificationCenter.default().postNotificationName(
                Self.reopenNotification,
                object: nil,
                userInfo: nil,
                deliverImmediately: true
            )
            NSApp.terminate(nil)
            return
        }

        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(openSettingsWindow),
            name: Self.reopenNotification,
            object: nil
        )

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "dial.medium", accessibilityDescription: "VibeDial")

        configStore.onLog = { [weak self] m in self?.log("[CFG] \(m)") }
        hardwareHub.onLog = { [weak self] m in self?.log(m) }
        hardwareHub.onConfigWarningChange = { [weak self] warn in
            DispatchQueue.main.async {
                self?.configStore.deviceConfigWarning = warn
            }
        }

        configStore.loadAndStartWatching(deviceDefaults: hardwareHub.defaultDeviceConfigs())
        hardwareHub.applyConfig(configStore.config, forceAll: true)

        controller = VibeDialController(hardware: hardwareHub, configStore: configStore)
        controller.onLog = { [weak self] m in self?.log("[CTRL] \(m)") }

        configStore.onConfigChanged = { [weak self] cfg, fromExternal in
            DispatchQueue.main.async {
                guard let self else { return }
                self.hardwareHub.applyConfig(cfg)
                self.controller.applyConfigToRuntime(cfg, showReloadToast: fromExternal)
                self.refreshUI()
            }
        }
        hardwareHub.onStateChange = { [weak self] in
            DispatchQueue.main.async { self?.refreshUI() }
        }
        controller.onModeChange = { [weak self] _ in
            DispatchQueue.main.async { self?.refreshUI() }
        }

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(willSleep),
            name: NSWorkspace.willSleepNotification, object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(didWake),
            name: NSWorkspace.didWakeNotification, object: nil
        )

        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            src.setEventHandler { NSApp.terminate(nil) }
            src.resume()
            signalSources.append(src)
        }

        permissionModel.refresh()
        log("VibeDial launched (AXTrusted=\(permissionModel.accessibilityGranted), InputMon=\(permissionModel.inputMonitoringGranted), providers=\(hardwareHub.providers.map(\.id)), config=\(configStore.configFileURL.path))")

        hardwareHub.start()
        refreshUI()

        if !permissionModel.allGranted {
            openOnboardingWindow()
        } else if CommandLine.arguments.contains("--settings") {
            openSettingsWindow()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettingsWindow()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        log("VibeDial terminating cleanly")
        permissionPollTimer?.invalidate()
        hardwareHub.stop()
        controller.resetToChat(focusInput: false)
    }

    @objc private func willSleep() {
        hardwareHub.handleWillSleep()
        controller.resetToChat(focusInput: false)
    }

    @objc private func didWake() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.hardwareHub.handleDidWake()
        }
    }

    private func statusSummary() -> String {
        hardwareHub.statusSummary(targetAppName: controller.ax.displayName)
    }

    private func refreshUI() {
        permissionModel.refresh()
        deviceStatus.sync(from: hardwareHub, mode: controller.mode)
        refreshMenu()
    }

    private func refreshMenu() {
        if let bat = hardwareHub.primaryBatteryForMenuBar() {
            statusItem.button?.title = " \(bat.percent)%" + (bat.charging ? "⚡" : "")
        } else {
            statusItem.button?.title = ""
        }
        statusItem.button?.toolTip = "VibeDial · \(configStore.currentProfile.name) · \(statusSummary())"

        let menu = NSMenu()
        menu.delegate = self

        let header = NSMenuItem(title: "VibeDial · \(configStore.currentProfile.name)", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        let st = NSMenuItem(title: "状态：\(statusSummary())", action: nil, keyEquivalent: "")
        st.isEnabled = false
        menu.addItem(st)

        let snaps = hardwareHub.snapshots
        if snaps.count == 1, let only = snaps.first {
            if let bat = only.battery {
                let mvPart = bat.millivolts.map { "（\($0) mV）" } ?? ""
                let bStr = "电量：\(bat.percent)%\(mvPart)" + (bat.charging ? " · 充电中" : "")
                let bi = NSMenuItem(title: bStr, action: nil, keyEquivalent: "")
                bi.isEnabled = false
                menu.addItem(bi)
            }
            let modeTitle: String
            if let fw = only.firmwareVersion {
                modeTitle = "固件：v\(fw) · 当前模式：\(controller.mode.displayName)"
            } else {
                modeTitle = "当前模式：\(controller.mode.displayName)"
            }
            let mi = NSMenuItem(title: modeTitle, action: nil, keyEquivalent: "")
            mi.isEnabled = false
            menu.addItem(mi)
        } else {
            let mi = NSMenuItem(title: "当前模式：\(controller.mode.displayName)", action: nil, keyEquivalent: "")
            mi.isEnabled = false
            menu.addItem(mi)

            let notable = snaps.filter { snap in
                if snap.configError != nil { return true }
                switch snap.state {
                case .active, .standby, .connecting, .error:
                    return true
                case .disabled, .disconnected:
                    return false
                }
            }
            for snap in notable {
                let di = NSMenuItem(title: "  • \(snap.detailLine)", action: nil, keyEquivalent: "")
                di.isEnabled = false
                menu.addItem(di)
            }
        }

        if !permissionModel.allGranted {
            let permItem = NSMenuItem(title: "⚠️ 权限未完成：点击打开引导…", action: #selector(openOnboardingWindow), keyEquivalent: "")
            permItem.target = self
            menu.addItem(permItem)
        }

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "偏好设置与键位配置…", action: #selector(openSettingsWindow), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let profileMenuItem = NSMenuItem(title: "切换配置方案（当前：\(configStore.currentProfile.name)）", action: nil, keyEquivalent: "")
        let profileSubmenu = NSMenu()
        for p in configStore.config.profiles {
            let pi = NSMenuItem(title: p.name, action: #selector(selectProfileFromMenu(_:)), keyEquivalent: "")
            pi.target = self
            pi.representedObject = p.name
            pi.state = (p.name == configStore.config.activeProfile) ? .on : .off
            profileSubmenu.addItem(pi)
        }
        profileMenuItem.submenu = profileSubmenu
        menu.addItem(profileMenuItem)

        menu.addItem(.separator())

        let p = configStore.currentProfile
        for line in [
            "当前方案键位：",
            "  🎙 麦克风键：\(p.micButton.summary)",
            "  ✅ 确认键：\(p.confirmButton.summary)",
            "  💬 拒绝键：\(p.rejectButton.summary)",
            "  🎛 滚轮：单击 \(p.dial.singleClickAction.displayName) · 双击 \(p.dial.doubleClickAction.displayName) · 长按 \(p.dial.longPressAction.summary)",
        ] {
            let mi = NSMenuItem(title: line, action: nil, keyEquivalent: "")
            mi.isEnabled = false
            menu.addItem(mi)
        }

        menu.addItem(.separator())

        let pauseItem = NSMenuItem(
            title: hardwareHub.paused ? "恢复映射" : "暂停映射（交还硬件原生按键）",
            action: #selector(togglePause),
            keyEquivalent: "p"
        )
        pauseItem.target = self
        menu.addItem(pauseItem)

        let resetModeItem = NSMenuItem(title: "重置交互态到对话框 (L0)", action: #selector(resetMode), keyEquivalent: "r")
        resetModeItem.target = self
        menu.addItem(resetModeItem)

        let loginItem = NSMenuItem(title: "开机自动启动", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        loginItem.target = self
        loginItem.state = deviceStatus.launchAtLogin ? .on : .off
        menu.addItem(loginItem)

        let openCfgItem = NSMenuItem(title: "打开 config.json…", action: #selector(openConfigFile), keyEquivalent: "")
        openCfgItem.target = self
        menu.addItem(openCfgItem)

        let reloadCfgItem = NSMenuItem(title: "立即重载 config.json", action: #selector(reloadConfig), keyEquivalent: "")
        reloadCfgItem.target = self
        menu.addItem(reloadCfgItem)

        let logItem = NSMenuItem(title: "查看运行日志…", action: #selector(openLog), keyEquivalent: "")
        logItem.target = self
        menu.addItem(logItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 VibeDial", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    @objc func openOnboardingWindow() {
        permissionModel.refresh()
        if let win = onboardingWindow {
            NSApp.activate()
            win.makeKeyAndOrderFront(nil)
            return
        }
        let view = PermissionOnboardingView(model: permissionModel) { [weak self] in
            guard let self else { return }
            self.onboardingWindow?.close()
            self.permissionPollTimer?.invalidate()
            self.permissionPollTimer = nil
            self.hardwareHub.forceProbe()
            self.refreshUI()
            if self.permissionModel.allGranted {
                self.openSettingsWindow()
            }
        }
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 320),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.title = "权限引导 · VibeDial"
        win.contentView = NSHostingView(rootView: view)
        win.isReleasedWhenClosed = false
        win.center()
        onboardingWindow = win
        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: win,
            queue: .main
        ) { [weak self] _ in
            self?.permissionPollTimer?.invalidate()
            self?.permissionPollTimer = nil
        }
        NSApp.activate()
        win.makeKeyAndOrderFront(nil)

        permissionPollTimer?.invalidate()
        permissionPollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            self.permissionModel.refresh()
            if self.permissionModel.allGranted {
                timer.invalidate()
                self.permissionPollTimer = nil
                self.hardwareHub.forceProbe()
                self.refreshUI()
            }
        }
    }

    @objc func openSettingsWindow() {
        if let win = settingsWindow {
            NSApp.activate()
            win.makeKeyAndOrderFront(nil)
            return
        }

        let rootView = SettingsRootView(
            store: configStore,
            deviceStatus: deviceStatus,
            onPreviewHUD: { [weak self] in self?.controller.previewRingAnimation() },
            onOpenConfigFile: { [weak self] in self?.openConfigFile() },
            onRevealConfigFile: { [weak self] in self?.revealConfigFile() }
        )
        let hosting = NSHostingView(rootView: rootView)
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 610),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = "VibeDial 偏好设置"
        win.contentView = hosting
        win.isReleasedWhenClosed = false
        win.center()
        settingsWindow = win
        NSApp.activate()
        win.makeKeyAndOrderFront(nil)
    }

    @objc private func selectProfileFromMenu(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        configStore.selectProfile(named: name)
        controller.hud.showPill("🎛 已切换方案：\(name)", color: .systemPurple, anchorWindowAXFrame: controller.ax.mainWindowFrame(), autoHideAfter: 1.8)
    }

    @objc private func togglePause() {
        let nextPaused = !hardwareHub.paused
        hardwareHub.setPaused(nextPaused)
        if nextPaused { controller.resetToChat(focusInput: false) }
        refreshUI()
    }

    @objc private func resetMode() {
        controller.resetToChat(focusInput: true, showToast: "↩ 已重置回对话框态")
    }

    @objc private func toggleLaunchAtLogin() {
        deviceStatus.setLaunchAtLogin(!deviceStatus.launchAtLogin)
        refreshMenu()
    }

    @objc private func openConfigFile() {
        NSWorkspace.shared.open(configStore.configFileURL)
    }

    @objc private func revealConfigFile() {
        NSWorkspace.shared.activateFileViewerSelecting([configStore.configFileURL])
    }

    @objc private func reloadConfig() {
        configStore.reloadFromDisk(manual: true)
    }

    @objc private func openLog() {
        NSWorkspace.shared.open(logURL)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

@main
struct VibeDialMain {
    static func main() {
        if CommandLine.arguments.contains("--dump-hid")
            || ProcessInfo.processInfo.environment["VIBEDIAL_HID_DEBUG"] == "1" {
            HIDDebugDumper.runNeverReturning()
        }

        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}
