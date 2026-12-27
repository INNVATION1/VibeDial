import AppKit
import ApplicationServices
import IOKit.hid
import SwiftUI

final class PermissionStatusModel: ObservableObject {
    @Published var accessibilityGranted: Bool = false
    @Published var inputMonitoringGranted: Bool = false

    var allGranted: Bool {
        accessibilityGranted && inputMonitoringGranted
    }

    func refresh() {
        accessibilityGranted = AXIsProcessTrusted()
        let hidAccess = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent)
        inputMonitoringGranted = (hidAccess == kIOHIDAccessTypeGranted)
    }

    func requestAccessibility() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func requestInputMonitoring() {
        _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
    }
}

struct PermissionOnboardingView: View {
    @ObservedObject var model: PermissionStatusModel
    var onContinue: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.accentColor.opacity(0.15))
                        .frame(width: 48, height: 48)
                    Image(systemName: "dial.medium.fill")
                        .font(.title)
                        .foregroundColor(.accentColor)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("欢迎使用 VibeDial")
                        .font(.title3.weight(.semibold))
                    Text("需要以下两项本地 macOS 权限以读取 Ulanzi AU05 旋钮并控制 AI 编程客户端界面（完全离线、不上传任何数据）。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            Divider()

            permissionRow(
                title: "1. 辅助功能 (Accessibility)",
                subtitle: "用于在 Antigravity 侧栏、下沿菜单与输入框之间绘制光环并触发操作",
                granted: model.accessibilityGranted,
                actionTitle: "打开辅助功能设置",
                action: { model.requestAccessibility() }
            )

            permissionRow(
                title: "2. 输入监控 (Input Monitoring)",
                subtitle: "用于通过 USB HID 读取 Ulanzi AU05 物理按键与旋钮信号",
                granted: model.inputMonitoringGranted,
                actionTitle: "打开输入监控设置",
                action: { model.requestInputMonitoring() }
            )

            Divider()

            HStack {
                Text(model.allGranted ? "✅ 所有权限已就绪！" : "授权后会自动检测；如刚勾选，可能需要重启应用生效。")
                    .font(.caption)
                    .foregroundColor(model.allGranted ? .green : .secondary)
                Spacer()
                Button(model.allGranted ? "开始使用" : "稍后再说") {
                    onContinue()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(22)
        .frame(width: 520)
    }

    private func permissionRow(title: String, subtitle: String, granted: Bool, actionTitle: String, action: @escaping () -> Void) -> some View {
        GroupBox {
            HStack(spacing: 12) {
                Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .font(.title2)
                    .foregroundColor(granted ? .green : .orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold))
                    Text(subtitle).font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                if granted {
                    Text("已授权")
                        .font(.caption.weight(.medium))
                        .foregroundColor(.green)
                } else {
                    Button(actionTitle, action: action)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }
            .padding(6)
        }
    }
}
