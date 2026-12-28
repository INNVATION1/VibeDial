import AppKit
import QuartzCore

/// Encapsulates the 120Hz inertial physics scroll engine, AX chat-viewport caching,
/// safe right-margin cursor placement (escaping centered code-block scrollbars), and cursor restoration.
final class HistoryScrollEngine {
    private let ax: IDEAdapter
    private let hud: HUDOverlay

    private var viewport: AXNodeInfo?
    private var viewportCacheTime: CFTimeInterval = 0
    private var savedMouseLocation: CGPoint?
    private var placedMouseLocation: CGPoint?

    private var timer: DispatchSourceTimer?
    private var lastTickTime: CFTimeInterval = 0
    private var lastImpulseTime: CFTimeInterval = 0
    private var velocityPxPerSec: Double = 0
    private var fractionalRemainder: Double = 0
    private var burstLevel: Double = 0
    private var lastStepSign: Int = 0

    var sensitivityProvider: () -> Double = { 1.0 }
    var isInHistoryMode: () -> Bool = { false }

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

    func stop(clearViewport: Bool = false, restoreCursor: Bool = false) {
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

    private func tick() {
        guard isInHistoryMode(), ax.isFrontmost() else {
            stop()
            return
        }

        let now = CACurrentMediaTime()
        let dt = min(max(now - lastTickTime, 0.002), 0.025)
        lastTickTime = now

        let frictionK: Double = 10.5
        let decay = exp(-frictionK * dt)
        // Exact analytical integral of v(t) = v0 * e^(-k*t) over [0, dt]
        let displacement = velocityPxPerSec * (1.0 - decay) / frictionK
        velocityPxPerSec *= decay

        let total = displacement + fractionalRemainder
        let emit = Int32(total.rounded(.towardZero))
        fractionalRemainder = total - Double(emit)

        if emit != 0 {
            ax.sendSmoothScroll(pixelDeltaY: emit)
        }

        if abs(velocityPxPerSec) < 18.0 {
            let tail = Int32(fractionalRemainder.rounded())
            if tail != 0 {
                ax.sendSmoothScroll(pixelDeltaY: tail)
            }
            stop()
        }
    }
}
