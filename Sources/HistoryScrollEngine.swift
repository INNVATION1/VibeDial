import AppKit
import QuartzCore

/// Encapsulates the 120Hz driven-damped physics scroll engine, AX chat-viewport caching,
/// safe right-margin cursor placement (escaping centered code-block scrollbars), and cursor restoration.
final class HistoryScrollEngine {
    private struct ContinuousHold {
        var sign: Double // +1.0 = scroll UP to earlier history, -1.0 = scroll DOWN to newer messages
        var startTime: CFTimeInterval
    }

    private let ax: IDEAdapter
    private let hud: HUDOverlay

    private var viewport: AXNodeInfo?
    private var viewportCacheTime: CFTimeInterval = 0
    private var savedMouseLocation: CGPoint?
    private var placedMouseLocation: CGPoint?

    private var activeHolds: [ScopedButtonKey: ContinuousHold] = [:]
    private var directScrollRingVisible = false
    private var pendingDirectStartWork: DispatchWorkItem?
    private var timer: DispatchSourceTimer?
    private var lastTickTime: CFTimeInterval = 0
    private var lastImpulseTime: CFTimeInterval = 0
    private var velocityPxPerSec: Double = 0
    private var fractionalRemainder: Double = 0
    private var burstLevel: Double = 0
    private var lastStepSign: Int = 0

    var sensitivityProvider: () -> Double = { 1.0 }
    var currentModeProvider: () -> VibeDialController.Mode = { .chat }
    var accentColorProvider: () -> NSColor = { .systemOrange }

    init(ax: IDEAdapter, hud: HUDOverlay) {
        self.ax = ax
        self.hud = hud
    }

    func resolveViewport(forceRefresh: Bool = false) -> AXNodeInfo? {
        let now = CACurrentMediaTime()
        if !forceRefresh, let cached = viewport, (now - viewportCacheTime) < 2.0 {
            return cached
        }
        if let fresh = ax.chatHistoryViewport() {
            viewport = fresh
            viewportCacheTime = now
            return fresh
        }
        return nil
    }

    func ensureCursorInViewport(_ vpFrame: CGRect) {
        let cur = CGEvent(source: nil)?.location ?? .zero
        // Refresh saved coordinate if user physically moved their mouse away from our last placement
        if let placed = placedMouseLocation, hypot(cur.x - placed.x, cur.y - placed.y) > 8.0 {
            savedMouseLocation = cur
        }
        // Anchor strictly inside the empty right margin strip so wheel events are never trapped
        // inside centered `<pre><code>` / diff inner scrollbars (`overscroll-behavior: contain`).
        let stripMinX = max(vpFrame.minX + 16, vpFrame.maxX - 44)
        let stripWidth = max(12, vpFrame.maxX - 10 - stripMinX)
        let safeRightStrip = CGRect(
            x: stripMinX,
            y: vpFrame.minY + 24,
            width: stripWidth,
            height: max(20, vpFrame.height - 48)
        )
        if safeRightStrip.contains(cur) {
            return
        }
        if savedMouseLocation == nil {
            savedMouseLocation = cur
        }
        let target = CGPoint(x: max(vpFrame.minX + 24, vpFrame.maxX - 28), y: vpFrame.midY)
        CGWarpMouseCursorPosition(target)
        CGAssociateMouseAndMouseCursorPosition(1)
        placedMouseLocation = target
    }

    func restoreMouseIfUntouched() {
        defer {
            savedMouseLocation = nil
            placedMouseLocation = nil
        }
        guard let saved = savedMouseLocation, let placed = placedMouseLocation else { return }
        let cur = CGEvent(source: nil)?.location ?? .zero
        if hypot(cur.x - placed.x, cur.y - placed.y) <= 8.0 {
            CGWarpMouseCursorPosition(saved)
            CGAssociateMouseAndMouseCursorPosition(1)
        }
    }

    /// Mode-less continuous hold-to-scroll (e.g. remote Volume+/Volume- or D-Pad in `historyScroll`):
    /// preserves composer `AXTextArea` keyboard focus while smoothly scrolling transcript history.
    func handleContinuousHold(key: ScopedButtonKey, sign: Double, down: Bool) {
        if !down {
            activeHolds.removeValue(forKey: key)
            // If an opposing hold was previously cancelling this one out and timer stopped, resume immediately
            if !activeHolds.isEmpty && timer == nil {
                startTimerIfNeeded()
            }
            return
        }

        // Do not warp cursor or scroll underneath an open popup menu
        if case .menu = currentModeProvider() { return }

        // Always cancel any stale delayed activation block before scheduling or starting synchronously
        pendingDirectStartWork?.cancel()
        pendingDirectStartWork = nil

        let now = CACurrentMediaTime()
        activeHolds[key] = ContinuousHold(sign: sign, startTime: now)

        let switched = ax.activateIfNeeded()
        let startBlock = { [weak self] in
            guard let self else { return }
            self.pendingDirectStartWork = nil
            if case .menu = self.currentModeProvider() {
                self.activeHolds.removeValue(forKey: key)
                return
            }
            guard self.ax.isFrontmost(), let vp = self.resolveViewport(forceRefresh: false) else {
                self.activeHolds.removeValue(forKey: key)
                return
            }
            self.ensureCursorInViewport(vp.frame)

            // Draw a subtle hollow viewport border in `.chat` mode only (never overwrite sidebar/L1 ring or PTT pill)
            if self.currentModeProvider() == .chat && !self.directScrollRingVisible {
                self.directScrollRingVisible = true
                self.hud.showRing(axFrame: vp.frame.insetBy(dx: 6, dy: 6), color: self.accentColorProvider(), fillOpacity: 0.0)
            }

            let sensitivity = max(0.4, min(2.5, self.sensitivityProvider()))
            if self.velocityPxPerSec != 0 && ((self.velocityPxPerSec > 0) != (sign > 0)) {
                self.velocityPxPerSec = 0
                self.fractionalRemainder = 0
                self.burstLevel = 0
            }
            // Crisp initial velocity kick (~90px even on a quick 30ms tap)
            let minKick = 950.0 * sensitivity
            if abs(self.velocityPxPerSec) < minKick {
                self.velocityPxPerSec = sign * minKick
            }
            self.startTimerIfNeeded()
        }

        if switched {
            let work = DispatchWorkItem(block: startBlock)
            pendingDirectStartWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work)
        } else {
            startBlock()
        }
    }

    func performDiscreteNudge(sign: Double) {
        if case .menu = currentModeProvider() { return }
        let tempKey = ScopedButtonKey(providerID: "nudge", channelID: "impulse")
        handleContinuousHold(key: tempKey, sign: sign, down: true)
        activeHolds.removeValue(forKey: tempKey)
    }

    func cancelHolds(for providerID: String) {
        let keys = activeHolds.keys.filter { $0.providerID == providerID }
        for k in keys {
            activeHolds.removeValue(forKey: k)
        }
        if activeHolds.isEmpty {
            pendingDirectStartWork?.cancel()
            pendingDirectStartWork = nil
        }
    }

    func applyRotaryImpulse(step: Int) {
        guard step != 0 else { return }
        if let vp = resolveViewport(forceRefresh: false) {
            ensureCursorInViewport(vp.frame)
        }

        let now = CACurrentMediaTime()
        let sensitivity = max(0.4, min(2.5, sensitivityProvider()))
        // step < 0 (same dial turn as UpArrow in menus) -> positive pixelDeltaY -> scrolls UP to earlier history
        // step > 0 (same dial turn as DownArrow in menus) -> negative pixelDeltaY -> scrolls DOWN to newer messages
        let scrollSign = -Double(step)
        let stepSign = step < 0 ? -1 : 1

        // Instant zero-mush braking when reversing direction
        if velocityPxPerSec != 0 && ((velocityPxPerSec > 0) != (scrollSign > 0)) {
            velocityPxPerSec = 0
            fractionalRemainder = 0
            burstLevel = 0
        }

        let dtImpulse = now - lastImpulseTime
        if stepSign == lastStepSign && dtImpulse < 0.24 {
            burstLevel = min(1.0, burstLevel + (0.24 - dtImpulse) * 3.8)
        } else {
            burstLevel = max(0.0, burstLevel * 0.22)
        }
        lastImpulseTime = now
        lastStepSign = stepSign

        // Exponential viscous friction rate k = 10.5 /s (95% settled in ~285ms)
        let frictionK: Double = 10.5
        let accelMultiplier = 1.0 + 2.6 * burstLevel * burstLevel
        let targetGlidePx = 155.0 * sensitivity * accelMultiplier
        let maxVel = 6800.0 * sensitivity

        velocityPxPerSec = max(-maxVel, min(maxVel, velocityPxPerSec + scrollSign * targetGlidePx * frictionK))
        startTimerIfNeeded()
    }

    func stop(clearViewport: Bool = false, restoreCursor: Bool = false, clearHolds: Bool = true) {
        pendingDirectStartWork?.cancel()
        pendingDirectStartWork = nil
        if clearHolds {
            activeHolds.removeAll()
        }
        timer?.cancel()
        timer = nil
        velocityPxPerSec = 0
        fractionalRemainder = 0
        burstLevel = 0
        lastStepSign = 0
        if clearViewport {
            viewport = nil
        }
        if restoreCursor {
            restoreMouseIfUntouched()
        }
        if directScrollRingVisible && (clearViewport || restoreCursor) {
            directScrollRingVisible = false
            if currentModeProvider() == .chat {
                hud.hideRing()
            }
        }
    }

    private func startTimerIfNeeded() {
        guard timer == nil else { return }
        lastTickTime = CACurrentMediaTime()
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
        t.schedule(deadline: .now(), repeating: .milliseconds(8), leeway: .milliseconds(1))
        t.setEventHandler { [weak self] in
            self?.tick()
        }
        timer = t
        t.resume()
    }

    /// Computes smooth cubic-Hermite target cruise velocity (`650 -> 2400 px/s` over a 1.20s ramp
    /// after a 0.12s deadzone); opposing simultaneous holds cancel out cleanly to `0`.
    private func activeDriveVelocity(now: CFTimeInterval) -> Double {
        guard !activeHolds.isEmpty else { return 0 }
        var netSign: Double = 0
        for h in activeHolds.values {
            netSign += h.sign
        }
        guard abs(netSign) > 0.1 else { return 0 }
        let holdSign: Double = netSign > 0 ? 1.0 : -1.0
        let earliestStart = activeHolds.values
            .filter { ($0.sign > 0) == (holdSign > 0) }
            .map(\.startTime)
            .min() ?? now
        let tau = max(0, now - earliestStart)
        let u = min(1.0, max(0.0, (tau - 0.12) / 1.20))
        let smooth = u * u * (3.0 - 2.0 * u)
        let sensitivity = max(0.4, min(2.5, sensitivityProvider()))
        return holdSign * sensitivity * (650.0 + (2400.0 - 650.0) * smooth)
    }

    private func tick() {
        let inHistoryMode = (currentModeProvider() == .historyScroll)
        let isTransientActive = !activeHolds.isEmpty || directScrollRingVisible || abs(velocityPxPerSec) >= 18.0
        guard (inHistoryMode || isTransientActive), ax.isFrontmost() else {
            stop(clearViewport: !inHistoryMode, restoreCursor: !inHistoryMode, clearHolds: true)
            return
        }

        let now = CACurrentMediaTime()
        let dt = min(max(now - lastTickTime, 0.002), 0.025)
        lastTickTime = now

        let frictionK: Double = 10.5
        let decay = exp(-frictionK * dt)
        let vDrive = activeDriveVelocity(now: now)
        let v0 = velocityPxPerSec

        // Exact analytical integral of dv/dt = -k * (v - vDrive) over [0, dt].
        // When vDrive == 0, reduces strictly to `v0 * (1 - decay) / k` (identical to AU05 rotary inertia).
        let displacement = vDrive * dt + (v0 - vDrive) * (1.0 - decay) / frictionK
        velocityPxPerSec = vDrive + (v0 - vDrive) * decay

        let total = displacement + fractionalRemainder
        let emit = Int32(total.rounded(.towardZero))
        fractionalRemainder = total - Double(emit)

        if emit != 0 {
            ax.sendSmoothScroll(pixelDeltaY: emit)
        }

        if vDrive == 0 && abs(velocityPxPerSec) < 18.0 {
            let tail = Int32(fractionalRemainder.rounded())
            if tail != 0 {
                ax.sendSmoothScroll(pixelDeltaY: tail)
            }
            // Keep `activeHolds` if opposing keys are still held so releasing one resumes scrolling smoothly
            let shouldRestoreTransient = !inHistoryMode && activeHolds.isEmpty
            stop(clearViewport: shouldRestoreTransient, restoreCursor: shouldRestoreTransient, clearHolds: false)
        }
    }
}
