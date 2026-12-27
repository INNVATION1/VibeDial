# VibeDial

> **面向 AI 编程客户端的 120Hz 空间旋钮与语音控制器** —— 开箱支持 **Ulanzi AU05 Vibe Key** + **Google Antigravity**（基于 [`IDEAdapter`](Sources/IDEAdapter.swift) 协议，易于扩展至 Cursor / Claude Code / VS Code / Zed）。

🌐 [English](README.md) · **简体中文** · [适配更多 IDE](docs/ADDING_AN_IDE.md) · [隐私说明](PRIVACY.md) · [观看 1080p 演示视频](https://github.com/INNVATION1/VibeDial/releases/tag/v1.0.0)

[![VibeDial 原生 SwiftUI 配置面板与硬件联动预览](docs/preview.jpg)](https://github.com/INNVATION1/VibeDial/releases/tag/v1.0.0)

---

## 为什么 VibeDial 不只是「又一个改键工具」？

市面上已有的 AU05 驱动大多是通用改键器（物理键 → 固定快捷键）。**VibeDial** 通过原生 macOS Accessibility 与 GPU 加速 `CALayer` 浮层，让桌面旋钮真正**读懂 AI 编程客户端的实时界面结构**，打造面向语音 Vibe Coding 的完整交互闭环：

- **🎛 空间层级 Click-Wheel**：单击进左侧全部 Session（自动翻滚屏外会话并包含「自动化」）；双击进对话框下沿选择条（L1 蓝）→ 单击下钻模型列表（L2 靛蓝）→ 再单击穿透进入思考力度二级弹层（L3 粉色光环！）→ 双击逐级回退（`L3 → L2 → L1 → 对话框`）；
- **📜 120Hz 惯性历史上下文阅读**：长按确认键 `0.45s` 将焦点平滑移出输入框并点亮聊天区透明发光边框，此时拧旋钮即以 120Hz 物理惯性平滑滚动聊天历史（慢拧精读、快拧加速翻页，零触摸板操作）；短按确认键、双击滚轮或直接按住麦键说话均可一键回到输入框；
- **✨ 120Hz 解析临界阻尼弹簧光环**：纯 GPU 图层渲染柔和外发光 + 自适应伸缩状态胶囊，跟手磁吸、零过冲、静止后 0% CPU；
- **🎙 语音 Vibe Coding 全闭环**：
  - 严格按住说话、松开停止（结合 UI 录音态防反相 + 机身麦灯提示）；
  - 语音识别歪了？**长按滚轮 `0.55s`** 安全清空输入框（校验 `AXTextArea` 焦点后 `⌘A+⌫`），光标留原地直接重说；
  - 短按原拒绝键输入 `"/btw "`，长按 1 秒输入 `"/swarm "`，**100% 免疫中文输入法**且自动保护剪贴板；
- **⚙️ 原生 SwiftUI 设置窗 + JSON 热重载**：内置 3 套场景方案（日常协作 / 深度规划 / 步骤审批），支持新建/切换方案，可视化改键或直接改 `~/.config/vibedial/config.json` 即刻热生效；
- **🛡 非破坏式硬件控制**：走厂商 Hook 会话（已实测兼容固件 `v4.6.3`），不改写设备板载 Flash；暂停、休眠或退出即优雅交还原生按键。

---

## 快速开始（macOS 13+）

```bash
git clone https://github.com/INNVATION1/VibeDial.git
cd VibeDial

# 方式 1：本地编译并直接运行
./build.sh
open VibeDial.app

# 方式 2：编译并安装到 /Applications（支持开机自启）
./install.sh
```

首次启动会自动弹出**权限引导窗口**，按提示勾选 **辅助功能** 和 **输入监控** 即可。

---

## 致谢与许可

感谢开源社区对 Ulanzi AU05 硬件协议的开创性研究：[MrCroxx/olanzi](https://github.com/MrCroxx/olanzi) · [palaemonboy/OpenVibeKey](https://github.com/palaemonboy/OpenVibeKey) · [elliclee/ulanzi-au05-keys](https://github.com/elliclee/ulanzi-au05-keys) · [arumwu/vibekey-lite](https://github.com/arumwu/vibekey-lite)

按 [MIT License](LICENSE) 开源。
