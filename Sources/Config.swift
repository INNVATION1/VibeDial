import AppKit
import Carbon.HIToolbox
import Combine
import Foundation

enum AccentColorName: String, Codable, CaseIterable, Identifiable {
    case teal, blue, indigo, pink, purple, orange, cyan, green, red

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .teal: return "青绿"
        case .blue: return "蓝色"
        case .indigo: return "靛蓝"
        case .pink: return "粉色"
        case .purple: return "紫色"
        case .orange: return "橙色"
        case .cyan: return "青蓝"
        case .green: return "绿色"
        case .red: return "红色"
        }
    }

    var nsColor: NSColor {
        switch self {
        case .teal: return .systemTeal
        case .blue: return .systemBlue
        case .indigo: return .systemIndigo
        case .pink: return .systemPink
        case .purple: return .systemPurple
        case .orange: return .systemOrange
        case .cyan: return .systemCyan
        case .green: return .systemGreen
        case .red: return .systemRed
        }
    }
}

enum ActionKind: String, Codable, CaseIterable, Identifiable {
    case none
    case pushToTalk
    case confirm
    case toggleHistoryScroll
    case clearInput
    case injectText
    case shortcut
    case acceptStep
    case rejectStep
    case cancelAgent
    case newConversation
    case toggleVoiceMute
    case switchNextProfile

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .none: return "不触发"
        case .pushToTalk: return "按住说话（松开停止）"
        case .confirm: return "智能确认（Enter / 菜单确认）"
        case .toggleHistoryScroll: return "切换历史上下文阅读模式"
        case .clearInput: return "清空输入框 (⌘A+⌫)"
        case .injectText: return "输入文本 / 斜杠命令"
        case .shortcut: return "发送快捷键组合"
        case .acceptStep: return "批准等待步骤 (⌥↩)"
        case .rejectStep: return "拒绝等待步骤 (⌥⇧⌫)"
        case .cancelAgent: return "中止当前生成 (⌃C)"
        case .newConversation: return "新建对话 (⌘N)"
        case .toggleVoiceMute: return "语音模式静音 (⌥M)"
        case .switchNextProfile: return "切换下一套方案"
        }
    }
}

struct ActionSpec: Codable, Equatable {
    var type: ActionKind
    var text: String?
    var autoSubmit: Bool?
    var modifiers: [String]? // "cmd", "opt", "ctrl", "shift"
    var key: String?         // "enter", "backspace", "esc", "tab", "space", "a".."z", "0".."9", "up", "down", "left", "right", "/", etc.
    var toast: String?
    var color: AccentColorName?

    static let none = ActionSpec(type: .none)
    static let pushToTalk = ActionSpec(type: .pushToTalk)
    static let confirm = ActionSpec(type: .confirm)
    static let toggleHistoryScroll = ActionSpec(type: .toggleHistoryScroll)
    static let clearInput = ActionSpec(type: .clearInput)

    static func inject(_ text: String, autoSubmit: Bool = false, toast: String? = nil, color: AccentColorName = .orange) -> ActionSpec {
        ActionSpec(type: .injectText, text: text, autoSubmit: autoSubmit, toast: toast, color: color)
    }

    static func shortcut(mods: [String], key: String, toast: String? = nil, color: AccentColorName = .blue) -> ActionSpec {
        ActionSpec(type: .shortcut, modifiers: mods, key: key, toast: toast, color: color)
    }

    var summary: String {
        switch type {
        case .none: return "无"
        case .pushToTalk: return "按住说话"
        case .confirm: return "Enter / 确认"
        case .toggleHistoryScroll: return "历史上下文阅读"
        case .clearInput: return "清空输入框"
        case .injectText:
            let t = (text ?? "").trimmingCharacters(in: .whitespaces)
            let suffix = (autoSubmit == true) ? " + ↩" : ""
            return t.isEmpty ? "输入文本" : "\"\(t)\"\(suffix)"
        case .shortcut:
            let m = (modifiers ?? []).map { modSymbol($0) }.joined()
            return "\(m)\((key ?? "").uppercased())"
        case .acceptStep: return "批准步骤 (⌥↩)"
        case .rejectStep: return "拒绝步骤 (⌥⇧⌫)"
        case .cancelAgent: return "中止生成 (⌃C)"
        case .newConversation: return "新建对话 (⌘N)"
        case .toggleVoiceMute: return "语音静音 (⌥M)"
        case .switchNextProfile: return "切换下一套方案"
        }
    }

    private func modSymbol(_ mod: String) -> String {
        switch mod.lowercased() {
        case "cmd", "command": return "⌘"
        case "opt", "option", "alt": return "⌥"
        case "ctrl", "control": return "⌃"
        case "shift": return "⇧"
        default: return mod + "+"
        }
    }
}

struct ButtonConfig: Codable, Equatable {
    var shortAction: ActionSpec
    var longAction: ActionSpec
    var longPressMs: Int

    init(shortAction: ActionSpec, longAction: ActionSpec = .none, longPressMs: Int = 1000) {
        self.shortAction = shortAction
        self.longAction = longAction
        self.longPressMs = longPressMs
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        shortAction = try c.decodeIfPresent(ActionSpec.self, forKey: .shortAction) ?? .none
        longAction = try c.decodeIfPresent(ActionSpec.self, forKey: .longAction) ?? .none
        longPressMs = try c.decodeIfPresent(Int.self, forKey: .longPressMs) ?? 1000
    }

    var summary: String {
        if shortAction.type == .pushToTalk || longAction.type == .none {
            return shortAction.summary
        }
        let sec = (longPressMs % 100 == 0)
            ? String(format: "%.1fs", Double(longPressMs) / 1000.0)
            : String(format: "%.2fs", Double(longPressMs) / 1000.0)
        return "短按 \(shortAction.summary) · 长按\(sec) \(longAction.summary)"
    }
}

enum DialClickMode: String, Codable, CaseIterable, Identifiable {
    case sidebar
    case composerBar
    case none

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .sidebar: return "左侧 Session 选择"
        case .composerBar: return "对话框下沿菜单 (L1)"
        case .none: return "不触发"
        }
    }
}

struct DialConfig: Codable, Equatable {
    var invertDirection: Bool
    var doubleClickMs: Int
    var idleResetSeconds: Int
    var singleClickAction: DialClickMode
    var doubleClickAction: DialClickMode
    var longPressAction: ActionSpec
    var longPressMs: Int
    var historyScrollSensitivity: Double

    init(
        invertDirection: Bool,
        doubleClickMs: Int,
        idleResetSeconds: Int,
        singleClickAction: DialClickMode,
        doubleClickAction: DialClickMode,
        longPressAction: ActionSpec = .clearInput,
        longPressMs: Int = 550,
        historyScrollSensitivity: Double = 1.0
    ) {
        self.invertDirection = invertDirection
        self.doubleClickMs = doubleClickMs
        self.idleResetSeconds = idleResetSeconds
        self.singleClickAction = singleClickAction
        self.doubleClickAction = doubleClickAction
        self.longPressAction = longPressAction
        self.longPressMs = longPressMs
        self.historyScrollSensitivity = historyScrollSensitivity
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        invertDirection = try c.decodeIfPresent(Bool.self, forKey: .invertDirection) ?? false
        doubleClickMs = try c.decodeIfPresent(Int.self, forKey: .doubleClickMs) ?? 200
        idleResetSeconds = try c.decodeIfPresent(Int.self, forKey: .idleResetSeconds) ?? 12
        singleClickAction = try c.decodeIfPresent(DialClickMode.self, forKey: .singleClickAction) ?? .sidebar
        doubleClickAction = try c.decodeIfPresent(DialClickMode.self, forKey: .doubleClickAction) ?? .composerBar
        longPressAction = try c.decodeIfPresent(ActionSpec.self, forKey: .longPressAction) ?? .clearInput
        longPressMs = try c.decodeIfPresent(Int.self, forKey: .longPressMs) ?? 550
        historyScrollSensitivity = try c.decodeIfPresent(Double.self, forKey: .historyScrollSensitivity) ?? 1.0
    }

    static let `default` = DialConfig(
        invertDirection: false,
        doubleClickMs: 200,
        idleResetSeconds: 12,
        singleClickAction: .sidebar,
        doubleClickAction: .composerBar,
        longPressAction: .clearInput,
        longPressMs: 550,
        historyScrollSensitivity: 1.0
    )
}

struct ProfileConfig: Codable, Equatable, Identifiable {
    var id: String { name }
    var name: String
    var micButton: ButtonConfig
    var confirmButton: ButtonConfig
    var rejectButton: ButtonConfig
    var dial: DialConfig

    func buttonConfig(for slot: Int) -> ButtonConfig? {
        switch slot {
        case 0: return micButton
        case 1: return confirmButton
        case 2: return rejectButton
        default: return nil
        }
    }
}

struct AppearanceConfig: Codable, Equatable {
    var springOmega: Double
    var showRing: Bool
    var showHUD: Bool
    var sidebarColor: AccentColorName
    var composerBarColor: AccentColorName
    var menuL2Color: AccentColorName
    var menuL3Color: AccentColorName
    var historyScrollColor: AccentColorName

    init(
        springOmega: Double,
        showRing: Bool,
        showHUD: Bool,
        sidebarColor: AccentColorName,
        composerBarColor: AccentColorName,
        menuL2Color: AccentColorName,
        menuL3Color: AccentColorName,
        historyScrollColor: AccentColorName = .orange
    ) {
        self.springOmega = springOmega
        self.showRing = showRing
        self.showHUD = showHUD
        self.sidebarColor = sidebarColor
        self.composerBarColor = composerBarColor
        self.menuL2Color = menuL2Color
        self.menuL3Color = menuL3Color
        self.historyScrollColor = historyScrollColor
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        springOmega = try c.decodeIfPresent(Double.self, forKey: .springOmega) ?? 48.0
        showRing = try c.decodeIfPresent(Bool.self, forKey: .showRing) ?? true
        showHUD = try c.decodeIfPresent(Bool.self, forKey: .showHUD) ?? true
        sidebarColor = try c.decodeIfPresent(AccentColorName.self, forKey: .sidebarColor) ?? .teal
        composerBarColor = try c.decodeIfPresent(AccentColorName.self, forKey: .composerBarColor) ?? .blue
        menuL2Color = try c.decodeIfPresent(AccentColorName.self, forKey: .menuL2Color) ?? .indigo
        menuL3Color = try c.decodeIfPresent(AccentColorName.self, forKey: .menuL3Color) ?? .pink
        historyScrollColor = try c.decodeIfPresent(AccentColorName.self, forKey: .historyScrollColor) ?? .orange
    }

    static let `default` = AppearanceConfig(
        springOmega: 48.0,
        showRing: true,
        showHUD: true,
        sidebarColor: .teal,
        composerBarColor: .blue,
        menuL2Color: .indigo,
        menuL3Color: .pink,
        historyScrollColor: .orange
    )
}

struct DeviceConfig: Codable, Equatable {
    var keepMicEnabled: Bool

    static let `default` = DeviceConfig(keepMicEnabled: true)
}

struct AppConfig: Codable, Equatable {
    var version: Int
    var activeProfile: String
    var profiles: [ProfileConfig]
    var appearance: AppearanceConfig
    var device: DeviceConfig

    static func defaultConfig() -> AppConfig {
        let daily = ProfileConfig(
            name: "日常协作",
            micButton: ButtonConfig(shortAction: .pushToTalk, longAction: .none, longPressMs: 1000),
            confirmButton: ButtonConfig(shortAction: .confirm, longAction: .toggleHistoryScroll, longPressMs: 450),
            rejectButton: ButtonConfig(
                shortAction: .inject("/btw ", toast: "💬 已输入 /btw ", color: .cyan),
                longAction: .inject("/swarm ", toast: "⚡ 已输入 /swarm ", color: .orange),
                longPressMs: 1000
            ),
            dial: .default
        )

        let planning = ProfileConfig(
            name: "深度规划",
            micButton: ButtonConfig(shortAction: .pushToTalk, longAction: .none, longPressMs: 1000),
            confirmButton: ButtonConfig(shortAction: .confirm, longAction: .toggleHistoryScroll, longPressMs: 450),
            rejectButton: ButtonConfig(
                shortAction: .inject("/plan ", toast: "🗺 已输入 /plan ", color: .blue),
                longAction: .inject("/grill-me ", toast: "🎯 已输入 /grill-me ", color: .purple),
                longPressMs: 1000
            ),
            dial: .default
        )

        let review = ProfileConfig(
            name: "步骤审批",
            micButton: ButtonConfig(shortAction: .pushToTalk, longAction: .none, longPressMs: 1000),
            confirmButton: ButtonConfig(
                shortAction: ActionSpec(type: .acceptStep),
                longAction: .confirm,
                longPressMs: 700
            ),
            rejectButton: ButtonConfig(
                shortAction: ActionSpec(type: .rejectStep),
                longAction: ActionSpec(type: .cancelAgent),
                longPressMs: 800
            ),
            dial: .default
        )

        return AppConfig(
            version: 1,
            activeProfile: daily.name,
            profiles: [daily, planning, review],
            appearance: .default,
            device: .default
        )
    }

    var currentProfile: ProfileConfig {
        if let found = profiles.first(where: { $0.name == activeProfile }) {
            return found
        }
        return profiles.first ?? Self.defaultConfig().profiles[0]
    }
}

enum KeyCodeLookup {
    static let allKeyNames: [String] = [
        "enter", "backspace", "delete", "esc", "tab", "space",
        "up", "down", "left", "right",
        "a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l", "m",
        "n", "o", "p", "q", "r", "s", "t", "u", "v", "w", "x", "y", "z",
        "0", "1", "2", "3", "4", "5", "6", "7", "8", "9",
        "/", ".", ",", ";", "[", "]", "-", "="
    ]

    static func keyCode(for name: String) -> CGKeyCode? {
        switch name.lowercased().trimmingCharacters(in: .whitespaces) {
        case "enter", "return": return CGKeyCode(kVK_Return)
        case "backspace": return CGKeyCode(kVK_Delete)
        case "delete", "forwarddelete": return CGKeyCode(kVK_ForwardDelete)
        case "esc", "escape": return CGKeyCode(kVK_Escape)
        case "tab": return CGKeyCode(kVK_Tab)
        case "space": return CGKeyCode(kVK_Space)
        case "up": return CGKeyCode(kVK_UpArrow)
        case "down": return CGKeyCode(kVK_DownArrow)
        case "left": return CGKeyCode(kVK_LeftArrow)
        case "right": return CGKeyCode(kVK_RightArrow)
        case "a": return CGKeyCode(kVK_ANSI_A)
        case "b": return CGKeyCode(kVK_ANSI_B)
        case "c": return CGKeyCode(kVK_ANSI_C)
        case "d": return CGKeyCode(kVK_ANSI_D)
        case "e": return CGKeyCode(kVK_ANSI_E)
        case "f": return CGKeyCode(kVK_ANSI_F)
        case "g": return CGKeyCode(kVK_ANSI_G)
        case "h": return CGKeyCode(kVK_ANSI_H)
        case "i": return CGKeyCode(kVK_ANSI_I)
        case "j": return CGKeyCode(kVK_ANSI_J)
        case "k": return CGKeyCode(kVK_ANSI_K)
        case "l": return CGKeyCode(kVK_ANSI_L)
        case "m": return CGKeyCode(kVK_ANSI_M)
        case "n": return CGKeyCode(kVK_ANSI_N)
        case "o": return CGKeyCode(kVK_ANSI_O)
        case "p": return CGKeyCode(kVK_ANSI_P)
        case "q": return CGKeyCode(kVK_ANSI_Q)
        case "r": return CGKeyCode(kVK_ANSI_R)
        case "s": return CGKeyCode(kVK_ANSI_S)
        case "t": return CGKeyCode(kVK_ANSI_T)
        case "u": return CGKeyCode(kVK_ANSI_U)
        case "v": return CGKeyCode(kVK_ANSI_V)
        case "w": return CGKeyCode(kVK_ANSI_W)
        case "x": return CGKeyCode(kVK_ANSI_X)
        case "y": return CGKeyCode(kVK_ANSI_Y)
        case "z": return CGKeyCode(kVK_ANSI_Z)
        case "0": return CGKeyCode(kVK_ANSI_0)
        case "1": return CGKeyCode(kVK_ANSI_1)
        case "2": return CGKeyCode(kVK_ANSI_2)
        case "3": return CGKeyCode(kVK_ANSI_3)
        case "4": return CGKeyCode(kVK_ANSI_4)
        case "5": return CGKeyCode(kVK_ANSI_5)
        case "6": return CGKeyCode(kVK_ANSI_6)
        case "7": return CGKeyCode(kVK_ANSI_7)
        case "8": return CGKeyCode(kVK_ANSI_8)
        case "9": return CGKeyCode(kVK_ANSI_9)
        case "/": return CGKeyCode(kVK_ANSI_Slash)
        case ".": return CGKeyCode(kVK_ANSI_Period)
        case ",": return CGKeyCode(kVK_ANSI_Comma)
        case ";": return CGKeyCode(kVK_ANSI_Semicolon)
        case "[": return CGKeyCode(kVK_ANSI_LeftBracket)
        case "]": return CGKeyCode(kVK_ANSI_RightBracket)
        case "-": return CGKeyCode(kVK_ANSI_Minus)
        case "=": return CGKeyCode(kVK_ANSI_Equal)
        default: return nil
        }
    }

    static func flags(for mods: [String]) -> CGEventFlags {
        var f: CGEventFlags = []
        for m in mods {
            switch m.lowercased() {
            case "cmd", "command": f.insert(.maskCommand)
            case "opt", "option", "alt": f.insert(.maskAlternate)
            case "ctrl", "control": f.insert(.maskControl)
            case "shift": f.insert(.maskShift)
            default: break
            }
        }
        return f
    }
}

enum ConfigErrorFormatter {
    static func describe(_ error: Error) -> String {
        guard let decErr = error as? DecodingError else {
            return error.localizedDescription
        }
        func pathString(_ keys: [CodingKey]) -> String {
            if keys.isEmpty { return "根对象" }
            var out = ""
            for k in keys {
                if let idx = k.intValue {
                    out += "[\(idx)]"
                } else {
                    out += out.isEmpty ? k.stringValue : ".\(k.stringValue)"
                }
            }
            return out
        }
        switch decErr {
        case .typeMismatch(let expected, let ctx):
            return "字段 `\(pathString(ctx.codingPath))` 类型错误（应为 \(expected)）"
        case .valueNotFound(let expected, let ctx):
            return "字段 `\(pathString(ctx.codingPath))` 缺少值（应为 \(expected)）"
        case .keyNotFound(let key, let ctx):
            return "缺少必填字段 `\(pathString(ctx.codingPath + [key]))`"
        case .dataCorrupted(let ctx):
            let nsDebug = (ctx.underlyingError as NSError?)?.userInfo[NSDebugDescriptionErrorKey] as? String
            let detail = nsDebug ?? ctx.debugDescription
            let prefix = ctx.codingPath.isEmpty ? "" : "`\(pathString(ctx.codingPath))`: "
            return "\(prefix)\(detail)"
        @unknown default:
            return decErr.localizedDescription
        }
    }
}

final class ConfigStore: ObservableObject {
    @Published var config: AppConfig
    @Published var lastReloadMessage: String = "已就绪"
    @Published var lastError: String?

    let configDirURL: URL
    let configFileURL: URL

    var onConfigChanged: ((AppConfig, Bool) -> Void)? // (config, fromExternalReload)
    var onLog: ((String) -> Void)?

    private var dirWatcher: DispatchSourceFileSystemObject?
    private var pendingReloadWork: DispatchWorkItem?
    private var lastSelfSaveTime: Date = .distantPast
    private var lastDiskSignature: String = ""

    init() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        configDirURL = home.appendingPathComponent(".config/vibedial", isDirectory: true)
        configFileURL = configDirURL.appendingPathComponent("config.json")
        config = AppConfig.defaultConfig()
        // Auto-migrate legacy ~/.config/au05-antigravity/config.json if present
        let legacyURL = home.appendingPathComponent(".config/au05-antigravity/config.json")
        if !FileManager.default.fileExists(atPath: configFileURL.path),
           FileManager.default.fileExists(atPath: legacyURL.path) {
            try? FileManager.default.createDirectory(at: configDirURL, withIntermediateDirectories: true)
            try? FileManager.default.copyItem(at: legacyURL, to: configFileURL)
        }
        loadOrCreateInitial()
        startWatching()
    }

    deinit {
        dirWatcher?.cancel()
    }

    var currentProfile: ProfileConfig {
        config.currentProfile
    }

    var currentProfileIndex: Int {
        config.profiles.firstIndex(where: { $0.name == config.activeProfile }) ?? 0
    }

    func formattedJSON() -> String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? enc.encode(config), let str = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return str
    }

    func update(_ mutate: (inout AppConfig) -> Void) {
        var copy = config
        mutate(&copy)
        if copy.profiles.isEmpty {
            copy.profiles = AppConfig.defaultConfig().profiles
        }
        if !copy.profiles.contains(where: { $0.name == copy.activeProfile }) {
            copy.activeProfile = copy.profiles[0].name
        }
        config = copy
        saveToDisk()
        onConfigChanged?(config, false)
    }

    func selectProfile(named name: String) {
        guard config.profiles.contains(where: { $0.name == name }) else { return }
        update { $0.activeProfile = name }
    }

    @discardableResult
    func cycleNextProfile() -> ProfileConfig {
        guard !config.profiles.isEmpty else { return currentProfile }
        let nextIdx = (currentProfileIndex + 1) % config.profiles.count
        let next = config.profiles[nextIdx]
        update { $0.activeProfile = next.name }
        return next
    }

    func resetToDefaults() {
        config = AppConfig.defaultConfig()
        lastError = nil
        lastReloadMessage = "已恢复默认配置"
        saveToDisk()
        onConfigChanged?(config, false)
    }

    func reloadFromDisk(manual: Bool = false) {
        guard FileManager.default.fileExists(atPath: configFileURL.path) else {
            saveToDisk()
            return
        }
        do {
            let data = try Data(contentsOf: configFileURL)
            let sig = "\(data.count)-\(data.hashValue)"
            // Check `lastError == nil` so undoing (`Cmd+Z`) back to the prior valid file clears stale error banners
            if !manual && sig == lastDiskSignature && lastError == nil { return }
            let decoded = try JSONDecoder().decode(AppConfig.self, from: data)
            guard !decoded.profiles.isEmpty else {
                throw NSError(domain: "ConfigStore", code: 1, userInfo: [NSLocalizedDescriptionKey: "profiles 不能为空"])
            }
            lastDiskSignature = sig
            var normalized = decoded
            if !normalized.profiles.contains(where: { $0.name == normalized.activeProfile }) {
                normalized.activeProfile = normalized.profiles[0].name
            }
            config = normalized
            lastError = nil
            let timeStr = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
            lastReloadMessage = manual ? "已手动重载 (\(timeStr))" : "已热重载 config.json (\(timeStr))"
            onLog?("Reloaded config.json (activeProfile='\(config.activeProfile)', profiles=\(config.profiles.count))")
            onConfigChanged?(config, !manual)
        } catch {
            let readable = ConfigErrorFormatter.describe(error)
            lastError = "config.json 解析失败：\(readable)"
            onLog?("Config reload error: \(readable)")
        }
    }

    private func loadOrCreateInitial() {
        try? FileManager.default.createDirectory(at: configDirURL, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: configFileURL.path) {
            let rawText = (try? String(contentsOf: configFileURL, encoding: .utf8)) ?? ""
            reloadFromDisk(manual: true)
            var needsSave = false
            if !rawText.contains("longPressAction") {
                needsSave = true
            }
            if !rawText.contains("historyScrollSensitivity") {
                var migrated = config
                for i in migrated.profiles.indices {
                    if migrated.profiles[i].confirmButton.shortAction.type == .confirm
                        && migrated.profiles[i].confirmButton.longAction.type == .none {
                        migrated.profiles[i].confirmButton.longAction = .toggleHistoryScroll
                        migrated.profiles[i].confirmButton.longPressMs = 450
                    }
                }
                config = migrated
                needsSave = true
            }
            if needsSave && lastError == nil {
                saveToDisk()
            }
        } else {
            saveToDisk()
            lastReloadMessage = "已创建默认 config.json"
        }
    }

    private func saveToDisk() {
        do {
            try FileManager.default.createDirectory(at: configDirURL, withIntermediateDirectories: true)
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            let data = try enc.encode(config)
            lastSelfSaveTime = Date()
            lastDiskSignature = "\(data.count)-\(data.hashValue)"
            try data.write(to: configFileURL, options: .atomic)
            lastError = nil
            let timeStr = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
            lastReloadMessage = "已自动保存 (\(timeStr))"
        } catch {
            lastError = "保存 config.json 失败：\(error.localizedDescription)"
            onLog?("Config save error: \(error.localizedDescription)")
        }
    }

    private func startWatching() {
        try? FileManager.default.createDirectory(at: configDirURL, withIntermediateDirectories: true)
        let fd = open(configDirURL.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .extend, .attrib],
            queue: .main
        )
        src.setCancelHandler {
            close(fd)
        }
        src.setEventHandler { [weak self] in
            guard let self else { return }
            // Ignore our own atomic write events within 400ms
            if Date().timeIntervalSince(self.lastSelfSaveTime) < 0.4 { return }
            self.pendingReloadWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                self?.reloadFromDisk(manual: false)
            }
            self.pendingReloadWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
        }
        src.resume()
        dirWatcher = src
    }
}
