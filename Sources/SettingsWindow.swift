import AppKit
import ServiceManagement
import SwiftUI

final class DeviceStatusModel: ObservableObject {
    enum BadgeTone {
        case green, yellow, orange, red, gray

        var color: Color {
            switch self {
            case .green: return .green
            case .yellow: return .yellow
            case .orange: return .orange
            case .red: return .red
            case .gray: return .gray
            }
        }
    }

    @Published var snapshots: [HardwareStatusSnapshot] = []
    @Published var paused = false
    @Published var badgeText: String = "未连接"
    @Published var badgeTone: BadgeTone = .gray
    @Published var firmwareVersion: String?
    @Published var currentModeName: String = "对话框（默认）"
    @Published var axTrusted: Bool = true
    @Published var launchAtLogin: Bool = false
    @Published var loginItemError: String?

    func sync(from hub: HardwareHub, mode: VibeDialController.Mode) {
        let snaps = hub.snapshots
        snapshots = snaps
        paused = hub.paused
        firmwareVersion = hub.primaryFirmwareVersion()
        currentModeName = mode.displayName
        axTrusted = AXIsProcessTrusted()
        launchAtLogin = (SMAppService.mainApp.status == .enabled)

        if hub.paused {
            badgeText = "已暂停"
            badgeTone = .orange
            return
        }

        let actives = snaps.filter { $0.state.isActive }
        if actives.count == 1, let dev = actives.first {
            let bat = dev.battery.map { " \($0.percent)%" } ?? ""
            badgeText = snaps.count == 1 ? "在线\(bat)" : "在线 · \(dev.shortName)\(bat)"
            badgeTone = .green
            return
        }
        if actives.count > 1 {
            badgeText = "\(actives.count) 台设备在线"
            badgeTone = .green
            return
        }
        if snaps.contains(where: { snap in
            if snap.configError != nil { return true }
            if case .error = snap.state { return true }
            return false
        }) {
            badgeText = "设备异常"
            badgeTone = .red
            return
        }
        if let st = snaps.first(where: { if case .standby = $0.state { return true }; return false }) {
            badgeText = snaps.count == 1 ? "待机中" : "\(st.shortName) 待机中"
            badgeTone = .yellow
            return
        }
        if snaps.contains(where: { $0.state == .connecting }) {
            badgeText = "连接中…"
            badgeTone = .yellow
            return
        }
        if !snaps.isEmpty && snaps.allSatisfy({ $0.state == .disabled }) {
            badgeText = "已禁用"
            badgeTone = .gray
            return
        }
        badgeText = "未连接"
        badgeTone = .gray
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginItemError = nil
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        } catch {
            loginItemError = "开机启动设置失败（请先将 App 放到 /Applications）：\(error.localizedDescription)"
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        }
    }
}

private enum SettingsTab: String, CaseIterable, Identifiable {
    case buttons = "按键映射"
    case dial = "滚轮控制"
    case appearance = "动效与外观"
    case json = "配置与设备"

    var id: String { rawValue }
}

private struct ColorDot: View {
    let color: AccentColorName
    var body: some View {
        Circle()
            .fill(Color(nsColor: color.nsColor))
            .frame(width: 10, height: 10)
    }
}

private struct ActionSpecEditor: View {
    let title: String
    @Binding var spec: ActionSpec
    let allowPushToTalk: Bool
    var allowContinuousHold: Bool = true

    private let slashPresets = ["/btw ", "/swarm ", "/plan ", "/grill-me ", "/boost ", "/compact "]
    private let modPairs: [(String, String)] = [("cmd", "⌘"), ("opt", "⌥"), ("ctrl", "⌃"), ("shift", "⇧")]

    private var availableKinds: [ActionKind] {
        ActionKind.allCases.filter { kind in
            if kind == .pushToTalk && !allowPushToTalk { return false }
            if !allowContinuousHold && kind.isHoldContinuous { return false }
            return true
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .frame(width: 72, alignment: .leading)
                Picker("", selection: Binding(
                    get: { spec.type },
                    set: { newKind in
                        spec.type = newKind
                        if newKind == .injectText && (spec.text ?? "").isEmpty {
                            spec.text = "/btw "
                            spec.color = spec.color ?? .cyan
                        } else if newKind == .shortcut && (spec.key ?? "").isEmpty {
                            spec.modifiers = spec.modifiers ?? ["cmd"]
                            spec.key = "k"
                            spec.color = spec.color ?? .blue
                        }
                    }
                )) {
                    ForEach(availableKinds) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                .labelsHidden()
            }

            if spec.type == .injectText {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text("注入文本")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .frame(width: 72, alignment: .leading)
                        TextField("例如 /btw  或 /swarm ", text: Binding(
                            get: { spec.text ?? "" },
                            set: { spec.text = $0 }
                        ))
                        .textFieldStyle(.roundedBorder)

                        Toggle("自动回车", isOn: Binding(
                            get: { spec.autoSubmit ?? false },
                            set: { spec.autoSubmit = $0 }
                        ))
                        .toggleStyle(.checkbox)
                    }

                    HStack(spacing: 6) {
                        Text("常用预设")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .frame(width: 72, alignment: .leading)
                        ForEach(slashPresets, id: \.self) { cmd in
                            Button(cmd.trimmingCharacters(in: .whitespaces)) {
                                spec.text = cmd
                                spec.toast = "⚡ 已输入 \(cmd.trimmingCharacters(in: .whitespaces))"
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                    }

                    HStack(spacing: 8) {
                        Text("胶囊配色")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .frame(width: 72, alignment: .leading)
                        Picker("", selection: Binding(
                            get: { spec.color ?? .orange },
                            set: { spec.color = $0 }
                        )) {
                            ForEach(AccentColorName.allCases) { c in
                                HStack {
                                    ColorDot(color: c)
                                    Text(c.displayName)
                                }.tag(c)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 110)

                        TextField("自定义提示文案（留空自动生成）", text: Binding(
                            get: { spec.toast ?? "" },
                            set: { spec.toast = $0.isEmpty ? nil : $0 }
                        ))
                        .textFieldStyle(.roundedBorder)
                    }
                }
            } else if spec.type == .shortcut {
                HStack(spacing: 8) {
                    Text("修饰键")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .frame(width: 72, alignment: .leading)
                    ForEach(modPairs, id: \.0) { code, sym in
                        let isOn = (spec.modifiers ?? []).contains(code)
                        Button(sym) {
                            var mods = spec.modifiers ?? []
                            if let idx = mods.firstIndex(of: code) {
                                mods.remove(at: idx)
                            } else {
                                mods.append(code)
                            }
                            spec.modifiers = mods
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(isOn ? .accentColor : .gray.opacity(0.35))
                        .controlSize(.small)
                    }
                    Text("+")
                        .foregroundColor(.secondary)
                    Picker("", selection: Binding(
                        get: { spec.key ?? "enter" },
                        set: { spec.key = $0 }
                    )) {
                        ForEach(KeyCodeLookup.allKeyNames, id: \.self) { k in
                            Text(k.uppercased()).tag(k)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 110)
                }
            }
        }
    }
}

private struct ButtonCardEditor: View {
    let icon: String
    let title: String
    let subtitle: String
    @Binding var button: ButtonConfig
    let allowPushToTalk: Bool

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(icon)
                        .font(.title3)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title).font(.headline)
                        Text(subtitle).font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    Text(button.summary)
                        .font(.caption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.12))
                        .cornerRadius(6)
                }

                Divider()

                ActionSpecEditor(
                    title: "短按 / 按住",
                    spec: Binding(
                        get: { button.shortAction },
                        set: { newSpec in
                            button.shortAction = newSpec
                            if newSpec.type.isHoldContinuous {
                                button.longAction = .none
                            }
                        }
                    ),
                    allowPushToTalk: allowPushToTalk,
                    allowContinuousHold: true
                )

                if !button.shortAction.type.isHoldContinuous {
                    Divider()
                    ActionSpecEditor(
                        title: "长按动作",
                        spec: $button.longAction,
                        allowPushToTalk: false,
                        allowContinuousHold: false
                    )

                    if button.longAction.type != .none {
                        HStack {
                            Text("长按阈值")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .frame(width: 72, alignment: .leading)
                            Slider(
                                value: Binding(
                                    get: { Double(button.longPressMs) / 1000.0 },
                                    set: { button.longPressMs = Int(($0 * 20.0).rounded()) * 50 }
                                ),
                                in: 0.30...2.00,
                                step: 0.05
                            )
                            Text(String(format: "%.2f 秒", Double(button.longPressMs) / 1000.0))
                                .font(.caption.monospacedDigit())
                                .frame(width: 54, alignment: .trailing)
                        }
                    }
                }
            }
            .padding(6)
        }
    }
}

struct SettingsRootView: View {
    @ObservedObject var store: ConfigStore
    @ObservedObject var deviceStatus: DeviceStatusModel
    var onPreviewHUD: () -> Void
    var onOpenConfigFile: () -> Void
    var onRevealConfigFile: () -> Void

    @State private var selectedTab: SettingsTab = .buttons
    @State private var showingNewProfileSheet = false
    @State private var newProfileName = ""

    private var activeProfileBinding: Binding<ProfileConfig> {
        Binding(
            get: { store.currentProfile },
            set: { updated in
                store.update { cfg in
                    if let idx = cfg.profiles.firstIndex(where: { $0.name == cfg.activeProfile }) {
                        cfg.profiles[idx] = updated
                    }
                }
            }
        )
    }

    private var appearanceBinding: Binding<AppearanceConfig> {
        Binding(
            get: { store.config.appearance },
            set: { updated in
                store.update { $0.appearance = updated }
            }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            Picker("", selection: $selectedTab) {
                ForEach(SettingsTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch selectedTab {
                    case .buttons:
                        buttonsTab
                    case .dial:
                        dialTab
                    case .appearance:
                        appearanceTab
                    case .json:
                        jsonTab
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 18)
            }

            Divider()
            footerBar
        }
        .frame(width: 680, height: 610)
        .sheet(isPresented: $showingNewProfileSheet) {
            VStack(spacing: 14) {
                Text("新建配置方案").font(.headline)
                TextField("方案名称（例如：Code Review）", text: $newProfileName)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 260)
                HStack {
                    Button("取消") { showingNewProfileSheet = false }
                    Button("复制当前方案并创建") {
                        let trimmed = newProfileName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty, !store.config.profiles.contains(where: { $0.name == trimmed }) else { return }
                        var copy = store.currentProfile
                        copy.name = trimmed
                        store.update { cfg in
                            cfg.profiles.append(copy)
                            cfg.activeProfile = trimmed
                        }
                        newProfileName = ""
                        showingNewProfileSheet = false
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(newProfileName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(22)
        }
    }

    private var headerBar: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.accentColor.opacity(0.14))
                    .frame(width: 40, height: 40)
                Image(systemName: "dial.medium.fill")
                    .font(.title2)
                    .foregroundColor(.accentColor)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("VibeDial").font(.headline)
                    statusPill
                }
                Text("模式：\(deviceStatus.currentModeName)" + (deviceStatus.firmwareVersion.map { " · 固件 v\($0)" } ?? ""))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Spacer()

            HStack(spacing: 6) {
                Text("方案").font(.caption).foregroundColor(.secondary)
                Picker("", selection: Binding(
                    get: { store.config.activeProfile },
                    set: { store.selectProfile(named: $0) }
                )) {
                    ForEach(store.config.profiles) { p in
                        Text(p.name).tag(p.name)
                    }
                }
                .labelsHidden()
                .frame(width: 120)

                Button {
                    newProfileName = ""
                    showingNewProfileSheet = true
                } label: {
                    Image(systemName: "plus")
                }
                .help("基于当前方案新建方案")

                Button {
                    let target = store.config.activeProfile
                    guard store.config.profiles.count > 1 else { return }
                    store.update { cfg in
                        cfg.profiles.removeAll { $0.name == target }
                        cfg.activeProfile = cfg.profiles.first?.name ?? ""
                    }
                } label: {
                    Image(systemName: "trash")
                }
                .disabled(store.config.profiles.count <= 1)
                .help("删除当前方案")
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private var statusPill: some View {
        let color = deviceStatus.badgeTone.color
        return HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(deviceStatus.badgeText).font(.caption2.weight(.semibold))
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(color.opacity(0.14))
        .cornerRadius(8)
    }

    private var buttonsTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            ButtonCardEditor(
                icon: "🎙",
                title: "麦克风键（Slot 0 · 上键）",
                subtitle: "支持严格按住说话（松开停止）或任意短按/长按动作",
                button: Binding(
                    get: { activeProfileBinding.wrappedValue.micButton },
                    set: { activeProfileBinding.wrappedValue.micButton = $0 }
                ),
                allowPushToTalk: true
            )

            ButtonCardEditor(
                icon: "✅",
                title: "确认键（Slot 1 · 中键）",
                subtitle: "短按 Enter / 确认 · 默认长按 0.45s 切换历史上下文阅读模式",
                button: Binding(
                    get: { activeProfileBinding.wrappedValue.confirmButton },
                    set: { activeProfileBinding.wrappedValue.confirmButton = $0 }
                ),
                allowPushToTalk: false
            )

            ButtonCardEditor(
                icon: "💬",
                title: "拒绝键（Slot 2 · 下键）",
                subtitle: "支持短按 + 长按双功能，输入斜杠命令自动免疫中文输入法",
                button: Binding(
                    get: { activeProfileBinding.wrappedValue.rejectButton },
                    set: { activeProfileBinding.wrappedValue.rejectButton = $0 }
                ),
                allowPushToTalk: false
            )
        }
    }

    private var dialTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            GroupBox("滚轮入口手势（在对话框默认态下）") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("单击滚轮")
                            .frame(width: 110, alignment: .leading)
                        Picker("", selection: Binding(
                            get: { activeProfileBinding.wrappedValue.dial.singleClickAction },
                            set: { activeProfileBinding.wrappedValue.dial.singleClickAction = $0 }
                        )) {
                            ForEach(DialClickMode.allCases) { m in
                                Text(m.displayName).tag(m)
                            }
                        }
                        .labelsHidden()
                    }

                    HStack {
                        Text("双击滚轮")
                            .frame(width: 110, alignment: .leading)
                        Picker("", selection: Binding(
                            get: { activeProfileBinding.wrappedValue.dial.doubleClickAction },
                            set: { activeProfileBinding.wrappedValue.dial.doubleClickAction = $0 }
                        )) {
                            ForEach(DialClickMode.allCases) { m in
                                Text(m.displayName).tag(m)
                            }
                        }
                        .labelsHidden()
                    }

                    Text("进入菜单后：单击点进下一级 / 确认选中，双击逐级回退（L3 → L2 → L1 → 对话框）。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(8)
            }

            GroupBox("长按滚轮动作（全局可用，默认清空输入框）") {
                VStack(alignment: .leading, spacing: 10) {
                    ActionSpecEditor(
                        title: "长按动作",
                        spec: Binding(
                            get: { activeProfileBinding.wrappedValue.dial.longPressAction },
                            set: { activeProfileBinding.wrappedValue.dial.longPressAction = $0 }
                        ),
                        allowPushToTalk: false,
                        allowContinuousHold: false
                    )

                    if activeProfileBinding.wrappedValue.dial.longPressAction.type != .none {
                        HStack {
                            Text("长按阈值")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .frame(width: 72, alignment: .leading)
                            Slider(
                                value: Binding(
                                    get: { Double(activeProfileBinding.wrappedValue.dial.longPressMs) / 1000.0 },
                                    set: { activeProfileBinding.wrappedValue.dial.longPressMs = Int(($0 * 20.0).rounded()) * 50 }
                                ),
                                in: 0.30...1.50,
                                step: 0.05
                            )
                            Text(String(format: "%.2f 秒", Double(activeProfileBinding.wrappedValue.dial.longPressMs) / 1000.0))
                                .font(.caption.monospacedDigit())
                                .frame(width: 54, alignment: .trailing)
                        }
                    }
                }
                .padding(8)
            }

            GroupBox("方向与灵敏度") {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle("反转滚轮旋转方向", isOn: Binding(
                        get: { activeProfileBinding.wrappedValue.dial.invertDirection },
                        set: { activeProfileBinding.wrappedValue.dial.invertDirection = $0 }
                    ))

                    HStack {
                        Text("历史阅读滚动速度")
                            .frame(width: 130, alignment: .leading)
                        Text("精细").font(.caption).foregroundColor(.secondary)
                        Slider(
                            value: Binding(
                                get: { activeProfileBinding.wrappedValue.dial.historyScrollSensitivity },
                                set: { activeProfileBinding.wrappedValue.dial.historyScrollSensitivity = ($0 * 10.0).rounded() / 10.0 }
                            ),
                            in: 0.5...2.5,
                            step: 0.1
                        )
                        Text("疾速").font(.caption).foregroundColor(.secondary)
                        Text(String(format: "%.1fx", activeProfileBinding.wrappedValue.dial.historyScrollSensitivity))
                            .font(.caption.monospacedDigit())
                            .frame(width: 42, alignment: .trailing)
                    }

                    HStack {
                        Text("单/双击判定窗口")
                            .frame(width: 130, alignment: .leading)
                        Slider(
                            value: Binding(
                                get: { Double(activeProfileBinding.wrappedValue.dial.doubleClickMs) },
                                set: { activeProfileBinding.wrappedValue.dial.doubleClickMs = Int($0.rounded()) }
                            ),
                            in: 140...350,
                            step: 10
                        )
                        Text("\(activeProfileBinding.wrappedValue.dial.doubleClickMs) ms")
                            .font(.caption.monospacedDigit())
                            .frame(width: 56, alignment: .trailing)
                    }

                    HStack {
                        Text("闲置自动回对话框")
                            .frame(width: 130, alignment: .leading)
                        Slider(
                            value: Binding(
                                get: { Double(activeProfileBinding.wrappedValue.dial.idleResetSeconds) },
                                set: { activeProfileBinding.wrappedValue.dial.idleResetSeconds = Int($0.rounded()) }
                            ),
                            in: 0...30,
                            step: 1
                        )
                        let sec = activeProfileBinding.wrappedValue.dial.idleResetSeconds
                        Text(sec == 0 ? "关闭" : "\(sec) 秒")
                            .font(.caption.monospacedDigit())
                            .frame(width: 56, alignment: .trailing)
                    }
                }
                .padding(8)
            }
        }
    }

    private var appearanceTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            GroupBox("120Hz 弹簧与视觉开关") {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Toggle("显示屏幕高亮光环", isOn: appearanceBinding.showRing)
                        Spacer()
                        Toggle("显示底部状态胶囊", isOn: appearanceBinding.showHUD)
                    }

                    HStack {
                        Text("弹簧跟手度 (ω)")
                            .frame(width: 115, alignment: .leading)
                        Text("柔和").font(.caption).foregroundColor(.secondary)
                        Slider(value: appearanceBinding.springOmega, in: 22...68, step: 2)
                        Text("极速").font(.caption).foregroundColor(.secondary)
                        Text("\(Int(appearanceBinding.wrappedValue.springOmega))")
                            .font(.caption.monospacedDigit())
                            .frame(width: 28, alignment: .trailing)
                    }

                    HStack {
                        Spacer()
                        Button("✨ 预览光环动效") {
                            onPreviewHUD()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }
                .padding(8)
            }

            GroupBox("各层级光环配色") {
                VStack(spacing: 10) {
                    colorRow("左侧 Session 列表", selection: appearanceBinding.sidebarColor)
                    colorRow("对话框下沿选择 (L1)", selection: appearanceBinding.composerBarColor)
                    colorRow("一级弹层菜单 (L2)", selection: appearanceBinding.menuL2Color)
                    colorRow("二级子菜单 (L3 · 思考力度)", selection: appearanceBinding.menuL3Color)
                    colorRow("历史上下文阅读边框", selection: appearanceBinding.historyScrollColor)
                }
                .padding(8)
            }
        }
    }

    private func colorRow(_ title: String, selection: Binding<AccentColorName>) -> some View {
        HStack {
            Text(title)
            Spacer()
            ColorDot(color: selection.wrappedValue)
            Picker("", selection: selection) {
                ForEach(AccentColorName.allCases) { c in
                    Text(c.displayName).tag(c)
                }
            }
            .labelsHidden()
            .frame(width: 100)
        }
    }

    private func snapshotDotColor(_ snap: HardwareStatusSnapshot) -> Color {
        if snap.configError != nil { return .red }
        switch snap.state {
        case .active: return .green
        case .standby, .connecting: return .yellow
        case .error: return .red
        case .disabled, .disconnected: return .gray
        }
    }

    private var jsonTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            GroupBox("硬件驱动与系统行为") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(deviceStatus.snapshots) { snap in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(snapshotDotColor(snap))
                                    .frame(width: 8, height: 8)
                                Text(snap.detailLine)
                                    .font(.subheadline)
                                Spacer()
                                Toggle("启用", isOn: Binding(
                                    get: { store.config.deviceBool(snap.id, key: "enabled", default: true) },
                                    set: { newVal in
                                        store.update { $0.setDeviceField(snap.id, key: "enabled", value: .bool(newVal)) }
                                    }
                                ))
                                .toggleStyle(.switch)
                                .controlSize(.small)
                            }

                            if store.config.deviceBool(snap.id, key: "enabled", default: true) {
                                ForEach(snap.settingsToggles) { toggle in
                                    Toggle(toggle.title, isOn: Binding(
                                        get: { store.config.deviceBool(snap.id, key: toggle.key, default: toggle.defaultValue) },
                                        set: { newVal in
                                            store.update { $0.setDeviceField(snap.id, key: toggle.key, value: .bool(newVal)) }
                                        }
                                    ))
                                    .font(.caption)
                                    .padding(.leading, 16)
                                }
                            }
                        }
                    }

                    Divider()

                    Toggle("登录 macOS 时自动启动 VibeDial", isOn: Binding(
                        get: { deviceStatus.launchAtLogin },
                        set: { deviceStatus.setLaunchAtLogin($0) }
                    ))
                    if let lerr = deviceStatus.loginItemError {
                        Text("⚠️ \(lerr)")
                            .font(.caption)
                            .foregroundColor(.orange)
                    }
                }
                .padding(8)
            }

            GroupBox("JSON 配置文件（支持外部编辑自动热重载）") {
                VStack(alignment: .leading, spacing: 10) {
                    Text(store.configFileURL.path)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .foregroundColor(.secondary)

                    HStack(spacing: 8) {
                        Button("编辑 config.json") { onOpenConfigFile() }
                        Button("在 Finder 中显示") { onRevealConfigFile() }
                        Button("手动重载") { store.reloadFromDisk(manual: true) }
                        Spacer()
                        Button("恢复默认配置") { store.resetToDefaults() }
                            .foregroundColor(.red)
                    }

                    if let err = store.lastError {
                        Text("⚠️ \(err)")
                            .font(.caption)
                            .foregroundColor(.red)
                    } else if let warn = store.deviceConfigWarning {
                        Text("⚠️ 部分设备配置存在问题（已隔离）：\(warn)")
                            .font(.caption)
                            .foregroundColor(.orange)
                    }

                    ScrollView {
                        Text(store.formattedJSON())
                            .font(.system(size: 11, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                            .padding(8)
                    }
                    .frame(height: 220)
                    .background(Color(nsColor: .textBackgroundColor))
                    .cornerRadius(8)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.2)))
                }
                .padding(8)
            }
        }
    }

    private var footerBar: some View {
        let iconName: String
        let iconColor: Color
        let message: String
        if let err = store.lastError {
            iconName = "exclamationmark.triangle.fill"
            iconColor = .red
            message = err
        } else if let warn = store.deviceConfigWarning {
            iconName = "exclamationmark.triangle.fill"
            iconColor = .orange
            message = "设备配置警告：\(warn)"
        } else {
            iconName = "checkmark.circle.fill"
            iconColor = .green
            message = store.lastReloadMessage
        }

        return HStack {
            Image(systemName: iconName)
                .foregroundColor(iconColor)
            Text(message)
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer()
            Button("打开 JSON") { onOpenConfigFile() }
                .controlSize(.small)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 9)
    }
}
