import AppKit
import Carbon.HIToolbox
import Combine
import Foundation

// MARK: - Lossless Native JSON Container (for zero-conflict per-device configs)

enum JSONValue: Codable, Equatable {
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])
    case null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self = .null
            return
        }
        // Strict Bool -> Int -> Double order preserves exact booleans and avoids `.0` float pollution on integers
        if let b = try? c.decode(Bool.self) {
            self = .bool(b)
            return
        }
        if let i = try? c.decode(Int.self) {
            self = .int(i)
            return
        }
        if let d = try? c.decode(Double.self) {
            self = .double(d)
            return
        }
        if let s = try? c.decode(String.self) {
            self = .string(s)
            return
        }
        if let arr = try? c.decode([JSONValue].self) {
            self = .array(arr)
            return
        }
        if let obj = try? c.decode([String: JSONValue].self) {
            self = .object(obj)
            return
        }
        throw DecodingError.dataCorruptedError(in: c, debugDescription: "Unsupported JSON value type")
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .bool(let b): try c.encode(b)
        case .int(let i): try c.encode(i)
        case .double(let d): try c.encode(d)
        case .string(let s): try c.encode(s)
        case .array(let arr): try c.encode(arr)
        case .object(let obj): try c.encode(obj)
        case .null: try c.encodeNil()
        }
    }

    var boolValue: Bool? {
        if case .bool(let b) = self { return b }
        return nil
    }

    var objectValue: [String: JSONValue]? {
        if case .object(let obj) = self { return obj }
        return nil
    }

    subscript(key: String) -> JSONValue? {
        get {
            guard case .object(let obj) = self else { return nil }
            return obj[key]
        }
        set {
            var obj = objectValue ?? [:]
            obj[key] = newValue
            self = .object(obj)
        }
    }

    static func fromEncodable<T: Encodable>(_ value: T) -> JSONValue? {
        guard let data = try? JSONEncoder().encode(value) else { return nil }
        return try? JSONDecoder().decode(JSONValue.self, from: data)
    }

    func decode<T: Decodable>(_ type: T.Type) throws -> T {
        let data = try JSONEncoder().encode(self)
        return try JSONDecoder().decode(T.self, from: data)
    }
}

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
    case scrollHistoryUp
    case scrollHistoryDown
    case toggleSidebar
    case toggleComposerBar
    case navigateBack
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

    /// Actions that run continuously while held (press to engage, release to disengage).
    var isHoldContinuous: Bool {
        switch self {
        case .pushToTalk, .scrollHistoryUp, .scrollHistoryDown:
            return true
        default:
            return false
        }
    }

    var displayName: String {
        switch self {
        case .none: return "不触发"
        case .pushToTalk: return "按住说话（松开停止）"
        case .confirm: return "智能确认（Enter / 菜单确认）"
        case .toggleHistoryScroll: return "切换历史上下文阅读模式"
        case .scrollHistoryUp: return "按住向上滚聊天历史"
        case .scrollHistoryDown: return "按住向下滚聊天历史"
        case .toggleSidebar: return "切换左侧 Session 列表"
        case .toggleComposerBar: return "切换对话框下沿菜单 (L1)"
        case .navigateBack: return "安全逐级返回 / Esc"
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
    static let scrollHistoryUp = ActionSpec(type: .scrollHistoryUp)
    static let scrollHistoryDown = ActionSpec(type: .scrollHistoryDown)
    static let toggleSidebar = ActionSpec(type: .toggleSidebar)
    static let toggleComposerBar = ActionSpec(type: .toggleComposerBar)
    static let navigateBack = ActionSpec(type: .navigateBack)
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
        case .scrollHistoryUp: return "按住上滚历史"
        case .scrollHistoryDown: return "按住下滚历史"
        case .toggleSidebar: return "左侧 Session"
        case .toggleComposerBar: return "下沿菜单 (L1)"
        case .navigateBack: return "返回 / Esc"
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
        if shortAction.type.isHoldContinuous || longAction.type == .none {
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

/// Legacy v1 top-level `device` block retained exclusively for lossless v1 -> v2 migration.
private struct LegacyDeviceConfig: Codable {
    var keepMicEnabled: Bool?
}

struct AppConfig: Codable, Equatable {
    var version: Int
    var activeProfile: String
    var profiles: [ProfileConfig]
    var appearance: AppearanceConfig
    var devices: [String: JSONValue]

    /// True when decoded from a v1 schema so `ConfigStore` can persist the upgraded v2 file cleanly once.
    private(set) var decodedFromLegacyVersion: Bool = false

    private enum CodingKeys: String, CodingKey {
        case version
        case activeProfile
        case profiles
        case appearance
        case devices
        case legacyDevice = "device"
    }

    static func == (lhs: AppConfig, rhs: AppConfig) -> Bool {
        lhs.version == rhs.version
            && lhs.activeProfile == rhs.activeProfile
            && lhs.profiles == rhs.profiles
            && lhs.appearance == rhs.appearance
            && lhs.devices == rhs.devices
    }

    init(
        version: Int = 2,
        activeProfile: String,
        profiles: [ProfileConfig],
        appearance: AppearanceConfig,
        devices: [String: JSONValue] = [:]
    ) {
        self.version = version
        self.activeProfile = activeProfile
        self.profiles = profiles
        self.appearance = appearance
        self.devices = devices
        self.decodedFromLegacyVersion = false
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = Self.defaultConfig()
        let rawVersion = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        let hadDevicesKey = c.contains(.devices)
        let legacy = try c.decodeIfPresent(LegacyDeviceConfig.self, forKey: .legacyDevice)

        version = max(2, rawVersion)
        decodedFromLegacyVersion = (rawVersion < 2) || !hadDevicesKey || (legacy != nil)
        profiles = try c.decodeIfPresent([ProfileConfig].self, forKey: .profiles) ?? fallback.profiles
        let rawActive = try c.decodeIfPresent(String.self, forKey: .activeProfile) ?? fallback.activeProfile
        activeProfile = profiles.contains(where: { $0.name == rawActive }) ? rawActive : (profiles.first?.name ?? fallback.activeProfile)
        appearance = try c.decodeIfPresent(AppearanceConfig.self, forKey: .appearance) ?? .default

        var loadedDevices = try c.decodeIfPresent([String: JSONValue].self, forKey: .devices) ?? [:]
        if let legacyMic = legacy?.keepMicEnabled {
            var au05Obj = loadedDevices["au05"]?.objectValue ?? ["enabled": .bool(true)]
            if au05Obj["keepMicEnabled"] == nil {
                au05Obj["keepMicEnabled"] = .bool(legacyMic)
            }
            if au05Obj["enabled"] == nil {
                au05Obj["enabled"] = .bool(true)
            }
            loadedDevices["au05"] = .object(au05Obj)
        }
        devices = loadedDevices
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(max(2, version), forKey: .version)
        try c.encode(activeProfile, forKey: .activeProfile)
        try c.encode(profiles, forKey: .profiles)
        try c.encode(appearance, forKey: .appearance)
        try c.encode(devices, forKey: .devices)
    }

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
            version: 2,
            activeProfile: daily.name,
            profiles: [daily, planning, review],
            appearance: .default,
            devices: [:]
        )
    }

    var currentProfile: ProfileConfig {
        if let found = profiles.first(where: { $0.name == activeProfile }) {
            return found
        }
        return profiles.first ?? Self.defaultConfig().profiles[0]
    }

    func deviceBool(_ deviceID: String, key: String, default defaultValue: Bool) -> Bool {
        devices[deviceID]?[key]?.boolValue ?? defaultValue
    }

    mutating func setDeviceField(_ deviceID: String, key: String, value: JSONValue) {
        var obj = devices[deviceID]?.objectValue ?? [:]
        obj[key] = value
        devices[deviceID] = .object(obj)
    }

    func decodeDevice<T: Decodable>(_ deviceID: String, as type: T.Type) throws -> T? {
        guard let raw = devices[deviceID], raw != .null else { return nil }
        return try raw.decode(T.self)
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
    @Published var deviceConfigWarning: String?

    let configDirURL: URL
    let configFileURL: URL

    var onConfigChanged: ((AppConfig, Bool) -> Void)? // (config, fromExternalReload)
    var onLog: ((String) -> Void)?

    private var registeredDeviceDefaults: [String: JSONValue] = [:]
    private var dirWatcher: DispatchSourceFileSystemObject?
    private var pendingReloadWork: DispatchWorkItem?
    private var lastSelfSaveTime: Date = .distantPast
    private var lastDiskSignature: String = ""
    private var started = false

    init(autoLoad: Bool = true) {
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
        if autoLoad {
            loadAndStartWatching(deviceDefaults: [:])
        }
    }

    deinit {
        dirWatcher?.cancel()
    }

    /// Loads config once after `onLog` and device defaults are registered (avoiding startup double-writes
    /// and never overwriting a syntax-broken user `config.json`).
    func loadAndStartWatching(deviceDefaults: [String: JSONValue]) {
        guard !started else {
            seedRegisteredDeviceDefaults(deviceDefaults)
            return
        }
        started = true
        registeredDeviceDefaults = deviceDefaults
        loadOrCreateInitial()
        startWatching()
    }

    /// Performs safe top-level key backfill under `devices.<id>` without deep-merging nested `ActionSpec` fields.
    func seedRegisteredDeviceDefaults(_ defaults: [String: JSONValue]) {
        registeredDeviceDefaults = defaults
        guard lastError == nil else { return }
        var copy = config
        if Self.backfillDeviceDefaults(into: &copy.devices, defaults: defaults) {
            config = copy
            saveToDisk()
        }
    }

    private static func backfillDeviceDefaults(into devices: inout [String: JSONValue], defaults: [String: JSONValue]) -> Bool {
        var changed = false
        for (id, defVal) in defaults {
            if devices[id] == nil || devices[id] == .null {
                devices[id] = defVal
                changed = true
            } else if var existingObj = devices[id]?.objectValue, let defObj = defVal.objectValue {
                var subChanged = false
                for (k, v) in defObj where existingObj[k] == nil {
                    existingObj[k] = v
                    subChanged = true
                }
                if subChanged {
                    devices[id] = .object(existingObj)
                    changed = true
                }
            }
        }
        return changed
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
        var fresh = AppConfig.defaultConfig()
        _ = Self.backfillDeviceDefaults(into: &fresh.devices, defaults: registeredDeviceDefaults)
        config = fresh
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
            _ = Self.backfillDeviceDefaults(into: &normalized.devices, defaults: registeredDeviceDefaults)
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
            guard lastError == nil else { return }
            var needsSave = config.decodedFromLegacyVersion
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
            var backfilled = config
            if Self.backfillDeviceDefaults(into: &backfilled.devices, defaults: registeredDeviceDefaults) {
                config = backfilled
                needsSave = true
            }
            if needsSave {
                saveToDisk()
            }
        } else {
            var fresh = AppConfig.defaultConfig()
            _ = Self.backfillDeviceDefaults(into: &fresh.devices, defaults: registeredDeviceDefaults)
            config = fresh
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
