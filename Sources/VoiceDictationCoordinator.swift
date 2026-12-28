import AppKit

/// Owns push-to-talk (PTT) dictation lifecycle, hardware mic LED feedback, and optional hybrid tap-to-latch
/// behavior for pulse-firmware Bluetooth remotes, ensuring a single unified `forceStop` teardown path.
final class VoiceDictationCoordinator {
    private let ax: IDEAdapter
    private let hardware: HardwareHub
    private let hud: HUDOverlay

    private(set) var activeKey: ScopedButtonKey?
    private(set) var latched = false
    private(set) var startedByUs = false

    private var pressStartTime: CFTimeInterval = 0
    private var earlyTapLatchPending = false
    private var ignoreNextUpKey: ScopedButtonKey?
    private var pendingStopWork: DispatchWorkItem?
    private var sessionEpoch: UInt64 = 0

    var windowFrameProvider: ((Bool) -> CGRect?)?
    var onBeforeStartRecording: (() -> Void)?
    var onLog: ((String) -> Void)?

    var isRecordingActive: Bool {
        activeKey != nil || latched || startedByUs || earlyTapLatchPending
    }

    init(ax: IDEAdapter, hardware: HardwareHub, hud: HUDOverlay) {
        self.ax = ax
        self.hardware = hardware
        self.hud = hud
    }

    func ownsRelease(for key: ScopedButtonKey) -> Bool {
        activeKey == key || ignoreNextUpKey == key
    }

    /// Handles press/release of a PTT-bound button.
    /// - Parameter allowTapLatch: `false` (default for AU05) uses strict hold-to-talk; `true` allows `< 250ms`
    ///   taps or 30–80ms BLE remote pulses to latch recording ON until pressed again.
    func handle(key: ScopedButtonKey, down: Bool, allowTapLatch: Bool) {
        if down {
            pendingStopWork?.cancel()
            pendingStopWork = nil

            // Pressing again while latched toggles dictation OFF cleanly
            if latched {
                ignoreNextUpKey = key
                stopNow(showStoppedToast: true)
                return
            }

            guard activeKey == nil else { return }
            activeKey = key
            pressStartTime = CACurrentMediaTime()
            earlyTapLatchPending = false
            sessionEpoch &+= 1
            let epoch = sessionEpoch

            onBeforeStartRecording?()

            let switched = ax.activateIfNeeded()
            let delay: TimeInterval = switched ? 0.08 : 0.0
            let startBlock = { [weak self] in
                guard let self, self.sessionEpoch == epoch else { return }
                let stillHolding = (self.activeKey == key)
                let latchedPulse = self.earlyTapLatchPending
                guard stillHolding || latchedPulse else { return }

                let alreadyRec = self.ax.isVoiceDictationRecording() ?? false
                if !alreadyRec {
                    self.ax.toggleVoiceDictation()
                }
                self.startedByUs = true
                self.hardware.setVoiceRecordingFeedback(true)

                if latchedPulse {
                    self.earlyTapLatchPending = false
                    self.latched = true
                    self.hud.showPill(
                        "🎙 正在语音输入…（再按停止 · 确认发送）",
                        color: .systemRed,
                        anchorWindowAXFrame: self.windowFrameProvider?(true),
                        autoHideAfter: nil
                    )
                } else {
                    self.hud.showPill(
                        "🎙 正在语音输入…（松开停止）",
                        color: .systemRed,
                        anchorWindowAXFrame: self.windowFrameProvider?(true),
                        autoHideAfter: nil
                    )
                }
                self.onLog?("PTT \(key.providerID):\(key.channelID) DOWN -> dictation started (alreadyRec=\(alreadyRec), latched=\(self.latched))")
            }

            if delay > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: startBlock)
            } else {
                startBlock()
            }
        } else {
            if ignoreNextUpKey == key {
                ignoreNextUpKey = nil
                return
            }
            guard activeKey == key else { return }
            activeKey = nil

            if allowTapLatch {
                let heldSec = CACurrentMediaTime() - pressStartTime
                if heldSec < 0.25 {
                    if startedByUs {
                        latched = true
                        hud.showPill(
                            "🎙 正在语音输入…（再按停止 · 确认发送）",
                            color: .systemRed,
                            anchorWindowAXFrame: windowFrameProvider?(false),
                            autoHideAfter: nil
                        )
                        onLog?("PTT quick tap (\(Int(heldSec * 1000))ms) -> latched recording ON")
                    } else {
                        earlyTapLatchPending = true
                        onLog?("PTT quick pulse (\(Int(heldSec * 1000))ms) during activation -> pending latch ON")
                    }
                    return
                }
            }

            stopNow(showStoppedToast: true)
        }
    }

    /// Stops any active or latched dictation cleanly, waiting briefly before `completion` if a toggle was sent.
    func stopNow(showStoppedToast: Bool, completion: (() -> Void)? = nil) {
        sessionEpoch &+= 1
        let wasStarted = startedByUs
        activeKey = nil
        latched = false
        earlyTapLatchPending = false
        startedByUs = false
        pendingStopWork?.cancel()
        pendingStopWork = nil
        hardware.setVoiceRecordingFeedback(false)

        guard wasStarted else {
            hud.hidePill()
            completion?()
            return
        }

        let switched = ax.activateIfNeeded()
        let stopDelay: TimeInterval = switched ? 0.08 : 0.04
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.activeKey == nil, !self.latched else { return }
            self.pendingStopWork = nil
            let stillRec = self.ax.isVoiceDictationRecording()
            if stillRec != false {
                self.ax.toggleVoiceDictation()
            }
            if showStoppedToast {
                self.hud.showPill(
                    "🎙 录音已停止 · 按确认键发送",
                    color: .systemGreen,
                    anchorWindowAXFrame: self.windowFrameProvider?(false),
                    autoHideAfter: 1.8
                )
            } else {
                self.hud.hidePill()
            }
            self.onLog?("PTT stopped (stillRec=\(String(describing: stillRec)))")
            if let completion {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: completion)
            }
        }
        pendingStopWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + stopDelay, execute: work)
    }

    /// Cancels PTT owned by a disconnecting/pausing/sleeping provider without latching or leaving mic stuck ON.
    func cancelForProvider(_ providerID: String) {
        if let k = activeKey, k.providerID == providerID {
            stopNow(showStoppedToast: false)
        } else if let k = ignoreNextUpKey, k.providerID == providerID {
            ignoreNextUpKey = nil
        } else if latched || earlyTapLatchPending || startedByUs {
            stopNow(showStoppedToast: false)
        }
    }
}
