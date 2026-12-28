# Privacy Policy / 隐私说明

**VibeDial** is 100% local, offline, and open source.

- **Zero network requests**: The application never connects to the internet, collects telemetry, or sends analytics.
- **No audio capture**: Although VibeDial can toggle the Ulanzi AU05 hardware microphone enable flag via local USB HID, it never opens an audio stream, records audio, or reads your voice dictation text.
- **Local-only Accessibility & HID**:
  - **Normal menu bar mode**: Input Monitoring is used exclusively by enabled `HardwareProvider` drivers (by default, only the Ulanzi AU05 USB HID vendor interface `VID 0xFFF1`, `PID 0x00DD`, `UsagePage 0xFFFC`). In normal mode, VibeDial does not log keystrokes from your Mac keyboard.
  - **Opt-in CLI diagnostic mode (`--dump-hid` / `VIBEDIAL_HID_DEBUG=1`)**: Only when you explicitly invoke the CLI HID sniffer from Terminal to map a new hardware controller, VibeDial opens a passive `IOHIDManager` listener across attached HID devices and prints raw `(VID, PID, UsagePage, Usage, Val)` tuples strictly to your local terminal `stdout` (never saved to disk or transmitted). Avoid typing passwords while `--dump-hid` is running.
  - **Accessibility** is used solely to locate UI controls inside the configured target AI coding client (e.g., Google Antigravity) and render the click-through highlight ring.
- **Local files only**:
  - User configuration is stored locally at `~/.config/vibedial/config.json`.
  - Diagnostic logs are stored locally at `~/Library/Logs/VibeDial.log` and truncated automatically when exceeding 512 KB. Note that logs may record hardware events, mode transitions, selected sidebar/menu labels, injected slash commands, and your local `config.json` path—please review and sanitize logs before attaching them to a public GitHub issue.

---

**VibeDial** 完全本地离线运行、开源透明：

- **零网络通信**：不联网、无遥测、无埋点统计。
- **不采集音频与语音转写文本**：仅通过本地 USB HID 控制设备状态，不读取麦克风音频流，也不记录语音识别内容。
- **严格区分常规模式与调试嗅探权限范围**：
  - **常规菜单栏运行模式**：输入监控仅由已启用的 `HardwareProvider` 驱动使用（默认仅监听 Ulanzi AU05 厂商通道 `0xFFF1:0x00DD / 0xFFFC`），不监听系统键盘输入；
  - **显式 CLI 调试模式（`--dump-hid` / `VIBEDIAL_HID_DEBUG=1`）**：仅在你在终端主动运行硬件嗅探命令排查新外设键值时，程序才会被动监听本机 HID 设备并将原始 `(VID, PID, UsagePage, Usage, Val)` 打印到当前终端 `stdout`（不落盘、不联网；运行该命令期间请勿输入密码）；
  - **辅助功能**仅用于定位目标 AI 编程客户端的界面控件与绘制鼠标穿透光环。
- **数据仅存本地**：配置文件位于 `~/.config/vibedial/config.json`，本地诊断日志位于 `~/Library/Logs/VibeDial.log`（超过 512 KB 自动截断清空；日志可能包含选中的侧栏会话标题、菜单项标签、注入命令与本地配置路径，提交公开 Issue 前请先自行脱敏检查）。
