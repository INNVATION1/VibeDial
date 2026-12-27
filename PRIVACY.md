# Privacy Policy / 隐私说明

**VibeDial** is 100% local, offline, and open source.

- **Zero network requests**: The application never connects to the internet, collects telemetry, or sends analytics.
- **No audio capture**: Although VibeDial can toggle the Ulanzi AU05 hardware microphone enable flag via local USB HID, it never opens an audio stream, records audio, or reads your voice dictation text.
- **Local-only Accessibility & HID**:
  - **Input Monitoring** is scoped exclusively to the Ulanzi AU05 USB HID vendor interface (`VID 0xFFF1`, `PID 0x00DD`, `UsagePage 0xFFFC`). It never logs keystrokes from your Mac keyboard.
  - **Accessibility** is used solely to locate UI controls inside the configured target AI coding client (e.g., Google Antigravity) and render the click-through highlight ring.
- **Local files only**:
  - User configuration is stored at `~/.config/vibedial/config.json`.
  - Diagnostic logs (hardware attach/detach and control slot indices only, rotated at 512 KB) are stored locally at `~/Library/Logs/VibeDial.log`. Review and sanitize logs before attaching them to a public GitHub issue.

---

**VibeDial** 完全本地离线运行、开源透明：

- **零网络通信**：不联网、无遥测、无埋点统计。
- **不采集音频与文本**：仅通过本地 USB HID 控制设备状态，不读取麦克风音频流，也不记录语音转写内容。
- **严格限定权限范围**：输入监控仅监听 Ulanzi AU05 厂商通道（`0xFFF1:0x00DD / 0xFFFC`），不监听系统键盘输入；辅助功能仅用于定位目标 AI 编程客户端的界面控件与绘制光环。
- **数据仅存本地**：配置文件位于 `~/.config/vibedial/config.json`，本地日志位于 `~/Library/Logs/VibeDial.log`（超过 512 KB 自动轮转）。提交 Issue 前请先检查日志内容。
