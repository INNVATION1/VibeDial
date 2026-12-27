import AppKit
import QuartzCore

private struct SpringValue {
    var value: CGFloat = 0
    var velocity: CGFloat = 0
    var target: CGFloat = 0

    mutating func snap(_ v: CGFloat) {
        value = v
        target = v
        velocity = 0
    }

    /// Exact analytical critically-damped spring — unconditionally stable at any dt,
    /// zero overshoot, magnetic detent feel.
    mutating func step(dt: CGFloat, omega: CGFloat) -> Bool {
        let x0 = value - target
        let decay = exp(-omega * dt)
        let c2 = velocity + omega * x0
        value = target + (x0 + c2 * dt) * decay
        velocity = (velocity - omega * c2 * dt) * decay
        if abs(target - value) < 0.25 && abs(velocity) < 2.0 {
            value = target
            velocity = 0
            return true
        }
        return false
    }
}

private struct RGBAColor {
    var r: CGFloat
    var g: CGFloat
    var b: CGFloat
    var a: CGFloat

    init(_ nsColor: NSColor) {
        let c = nsColor.usingColorSpace(.sRGB) ?? nsColor
        r = c.redComponent
        g = c.greenComponent
        b = c.blueComponent
        a = c.alphaComponent
    }

    mutating func approach(_ target: RGBAColor, factor: CGFloat) -> Bool {
        r += (target.r - r) * factor
        g += (target.g - g) * factor
        b += (target.b - b) * factor
        a += (target.a - a) * factor
        let diff = abs(target.r - r) + abs(target.g - g) + abs(target.b - b) + abs(target.a - a)
        if diff < 0.008 {
            self = target
            return true
        }
        return false
    }

    func cgColor(alphaMultiplier: CGFloat = 1.0) -> CGColor {
        CGColor(srgbRed: r, green: g, blue: b, alpha: a * alphaMultiplier)
    }
}

final class HUDOverlay {
    // Padding around the ring so the soft GPU glow shadow never clips
    private let ringGlowPad: CGFloat = 14

    private var ringPanel: NSPanel!
    private var ringBoxLayer: CALayer!

    private var pillPanel: NSPanel!
    private var pillVisual: NSVisualEffectView!
    private var pillDotLayer: CALayer!
    private var pillLabel: NSTextField!
    private var pillHideWork: DispatchWorkItem?

    // 120Hz animation timer (suspends automatically when settled -> 0% idle CPU)
    private var animTimer: DispatchSourceTimer?
    private var lastTickTime: CFTimeInterval = 0

    // Ring spring state
    private var ringActive = false
    private var ringVisible = false
    private var ringX = SpringValue()
    private var ringY = SpringValue()
    private var ringW = SpringValue()
    private var ringH = SpringValue()
    private var ringScale = SpringValue()
    private var ringAlpha: CGFloat = 0
    private var ringTargetAlpha: CGFloat = 0
    private var ringFillOpacity: CGFloat = 0.13
    private var ringTargetFillOpacity: CGFloat = 0.13
    private var ringColor = RGBAColor(.systemBlue)
    private var ringTargetColor = RGBAColor(.systemBlue)

    // Pill spring state
    private var pillVisible = false
    private var pillCenterX = SpringValue()
    private var pillBaseY = SpringValue()
    private var pillW = SpringValue()
    private var pillOffsetY = SpringValue()
    private var pillAlpha: CGFloat = 0
    private var pillTargetAlpha: CGFloat = 0
    private var pillColor = RGBAColor(.systemBlue)
    private var pillTargetColor = RGBAColor(.systemBlue)

    private let pillHeight: CGFloat = 36

    // Configurable runtime tuning (updated live from ConfigStore)
    var ringSpringOmega: CGFloat = 48.0
    var ringEnabled: Bool = true
    var pillEnabled: Bool = true

    init() {
        setupRingPanel()
        setupPillPanel()
    }

    private func setupRingPanel() {
        ringPanel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 120, height: 60),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        ringPanel.isOpaque = false
        ringPanel.backgroundColor = .clear
        ringPanel.hasShadow = false
        ringPanel.level = .floating
        ringPanel.ignoresMouseEvents = true
        ringPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        ringPanel.alphaValue = 0

        let root = NSView(frame: ringPanel.contentView!.bounds)
        root.autoresizingMask = [.width, .height]
        root.wantsLayer = true
        root.layer?.masksToBounds = false

        let box = CALayer()
        box.cornerRadius = 10
        box.borderWidth = 2.2
        box.shadowOffset = .zero
        box.shadowRadius = 8
        box.shadowOpacity = 0.45
        box.actions = [
            "bounds": NSNull(),
            "position": NSNull(),
            "frame": NSNull(),
            "backgroundColor": NSNull(),
            "borderColor": NSNull(),
            "shadowColor": NSNull(),
            "cornerRadius": NSNull(),
        ]
        root.layer?.addSublayer(box)
        ringBoxLayer = box
        ringPanel.contentView = root
    }

    private func setupPillPanel() {
        pillPanel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 280, height: pillHeight),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        pillPanel.isOpaque = false
        pillPanel.backgroundColor = .clear
        pillPanel.hasShadow = true
        pillPanel.level = .statusBar
        pillPanel.ignoresMouseEvents = true
        pillPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        pillPanel.alphaValue = 0

        let visual = NSVisualEffectView(frame: pillPanel.contentView!.bounds)
        visual.autoresizingMask = [.width, .height]
        visual.material = .hudWindow
        visual.blendingMode = .behindWindow
        visual.state = .active
        visual.wantsLayer = true
        visual.layer?.cornerRadius = pillHeight / 2
        visual.layer?.borderWidth = 1.0
        visual.layer?.borderColor = NSColor.white.withAlphaComponent(0.20).cgColor

        let dot = CALayer()
        dot.frame = CGRect(x: 14, y: (pillHeight - 8) / 2, width: 8, height: 8)
        dot.cornerRadius = 4
        dot.backgroundColor = NSColor.systemBlue.cgColor
        dot.shadowOffset = .zero
        dot.shadowRadius = 4
        dot.shadowOpacity = 0.65
        dot.actions = ["backgroundColor": NSNull(), "shadowColor": NSNull()]
        visual.layer?.addSublayer(dot)
        pillDotLayer = dot

        pillLabel = NSTextField(labelWithString: "")
        pillLabel.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        pillLabel.textColor = .labelColor
        pillLabel.alignment = .left
        pillLabel.lineBreakMode = .byTruncatingTail
        pillLabel.translatesAutoresizingMaskIntoConstraints = false

        visual.addSubview(pillLabel)
        NSLayoutConstraint.activate([
            pillLabel.leadingAnchor.constraint(equalTo: visual.leadingAnchor, constant: 28),
            pillLabel.trailingAnchor.constraint(equalTo: visual.trailingAnchor, constant: -16),
            pillLabel.centerYAnchor.constraint(equalTo: visual.centerYAnchor),
        ])
        pillVisual = visual
        pillPanel.contentView = visual
    }

    /// Converts macOS AX / Quartz top-left coordinates to AppKit bottom-left coordinates.
    private func axToAppKit(_ axRect: CGRect) -> NSRect {
        let primaryHeight = NSScreen.screens.first(where: { $0.frame.origin == .zero })?.frame.height
            ?? NSScreen.main?.frame.height
            ?? 1080
        let y = primaryHeight - axRect.origin.y - axRect.size.height
        return NSRect(x: axRect.origin.x, y: y, width: axRect.size.width, height: axRect.size.height)
    }

    func showRing(axFrame: CGRect, color: NSColor = .systemBlue, fillOpacity: CGFloat = 0.13) {
        guard ringEnabled else {
            hideRing()
            return
        }
        let targetAppKit = axToAppKit(axFrame.insetBy(dx: -4, dy: -4))
        let targetRGBA = RGBAColor(color)

        if !ringVisible || ringAlpha < 0.05 {
            // Fresh entrance: snap position immediately, spring gently from 1.05x -> 1.0x + fade in
            ringX.snap(targetAppKit.origin.x)
            ringY.snap(targetAppKit.origin.y)
            ringW.snap(targetAppKit.size.width)
            ringH.snap(targetAppKit.size.height)
            ringScale.value = 1.05
            ringScale.velocity = 0
            ringScale.target = 1.0
            ringColor = targetRGBA
            ringTargetColor = targetRGBA
            ringFillOpacity = fillOpacity
            ringTargetFillOpacity = fillOpacity
            ringAlpha = max(ringAlpha, 0.01)
            ringVisible = true
            applyRingGeometry()
            ringPanel.orderFrontRegardless()
        } else {
            // Smooth liquid spring glide to new target (preserving velocity!)
            ringX.target = targetAppKit.origin.x
            ringY.target = targetAppKit.origin.y
            ringW.target = targetAppKit.size.width
            ringH.target = targetAppKit.size.height
            ringScale.target = 1.0
            ringTargetColor = targetRGBA
            ringTargetFillOpacity = fillOpacity
        }

        ringActive = true
        ringTargetAlpha = 1.0
        ensureTimerRunning()
    }

    func hideRing() {
        ringActive = false
        ringTargetAlpha = 0.0
        ringScale.target = 0.97
        if ringVisible {
            ensureTimerRunning()
        }
    }

    func showPill(_ text: String, color: NSColor? = nil, anchorWindowAXFrame: CGRect? = nil, autoHideAfter: TimeInterval? = 2.0) {
        guard pillEnabled else {
            hidePill()
            return
        }
        pillHideWork?.cancel()
        pillHideWork = nil

        pillLabel.stringValue = text
        pillLabel.sizeToFit()
        let targetWidth = max(168, min(520, ceil(pillLabel.frame.width) + 46))

        let centerX: CGFloat
        let baseY: CGFloat
        if let wf = anchorWindowAXFrame {
            let appKitWin = axToAppKit(wf)
            centerX = appKitWin.midX
            baseY = max(appKitWin.minY + 14, 24)
        } else if let screen = NSScreen.main {
            centerX = screen.visibleFrame.midX
            baseY = screen.visibleFrame.minY + 32
        } else {
            centerX = 600
            baseY = 48
        }

        if let c = color {
            pillTargetColor = RGBAColor(c)
        } else if ringActive {
            pillTargetColor = ringTargetColor
        } else {
            pillTargetColor = RGBAColor(.systemBlue)
        }

        if !pillVisible || pillAlpha < 0.05 {
            pillCenterX.snap(centerX)
            pillBaseY.snap(baseY)
            pillW.snap(targetWidth)
            pillOffsetY.value = -8.0
            pillOffsetY.velocity = 0
            pillOffsetY.target = 0.0
            pillColor = pillTargetColor
            pillAlpha = max(pillAlpha, 0.01)
            pillVisible = true
            applyPillGeometry()
            pillPanel.orderFrontRegardless()
        } else {
            pillCenterX.target = centerX
            pillBaseY.target = baseY
            pillW.target = targetWidth
            pillOffsetY.target = 0.0
        }

        pillTargetAlpha = 1.0
        ensureTimerRunning()

        if let delay = autoHideAfter {
            let work = DispatchWorkItem { [weak self] in
                self?.hidePill()
            }
            pillHideWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    func hidePill() {
        pillHideWork?.cancel()
        pillHideWork = nil
        pillTargetAlpha = 0.0
        pillOffsetY.target = -6.0
        if pillVisible {
            ensureTimerRunning()
        }
    }

    // MARK: 120Hz Spring Integrator
    private func ensureTimerRunning() {
        guard animTimer == nil else { return }
        lastTickTime = CACurrentMediaTime()
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
        t.schedule(deadline: .now(), repeating: .milliseconds(8), leeway: .milliseconds(1))
        t.setEventHandler { [weak self] in
            self?.animationTick()
        }
        animTimer = t
        t.resume()
    }

    private func stopTimerIfIdle() {
        animTimer?.cancel()
        animTimer = nil
    }

    private func animationTick() {
        let now = CACurrentMediaTime()
        let dt = CGFloat(min(max(now - lastTickTime, 0.002), 0.020))
        lastTickTime = now

        var allSettled = true

        // 1. Step Ring (live configurable omega, default 48 rad/s)
        if ringVisible {
            let omega: CGFloat = max(18, min(75, ringSpringOmega))
            let sx = ringX.step(dt: dt, omega: omega)
            let sy = ringY.step(dt: dt, omega: omega)
            let sw = ringW.step(dt: dt, omega: omega)
            let sh = ringH.step(dt: dt, omega: omega)
            let ss = ringScale.step(dt: dt, omega: max(18, omega * 0.88))
            let sc = ringColor.approach(ringTargetColor, factor: min(1, dt * 28))

            ringFillOpacity += (ringTargetFillOpacity - ringFillOpacity) * min(1, dt * 24)
            var sf = false
            if abs(ringTargetFillOpacity - ringFillOpacity) < 0.002 {
                ringFillOpacity = ringTargetFillOpacity
                sf = true
            }

            let alphaSpeed: CGFloat = ringTargetAlpha > ringAlpha ? 32.0 : 24.0
            ringAlpha += (ringTargetAlpha - ringAlpha) * min(1, dt * alphaSpeed)
            var sa = false
            if abs(ringTargetAlpha - ringAlpha) < 0.008 {
                ringAlpha = ringTargetAlpha
                sa = true
            }

            applyRingGeometry()

            if ringAlpha <= 0.001 && ringTargetAlpha == 0 {
                ringPanel.orderOut(nil)
                ringVisible = false
            } else if !(sx && sy && sw && sh && ss && sc && sf && sa) {
                allSettled = false
            }
        }

        // 2. Step Pill (scales proportionally with spring omega)
        if pillVisible {
            let pOmega: CGFloat = max(18, min(65, ringSpringOmega * 0.85))
            let px = pillCenterX.step(dt: dt, omega: pOmega)
            let py = pillBaseY.step(dt: dt, omega: pOmega)
            let pw = pillW.step(dt: dt, omega: pOmega)
            let po = pillOffsetY.step(dt: dt, omega: max(18, pOmega * 0.95))
            let pcol = pillColor.approach(pillTargetColor, factor: min(1, dt * 24))

            let alphaSpeed: CGFloat = pillTargetAlpha > pillAlpha ? 30.0 : 20.0
            pillAlpha += (pillTargetAlpha - pillAlpha) * min(1, dt * alphaSpeed)
            var pa = false
            if abs(pillTargetAlpha - pillAlpha) < 0.008 {
                pillAlpha = pillTargetAlpha
                pa = true
            }

            applyPillGeometry()

            if pillAlpha <= 0.001 && pillTargetAlpha == 0 {
                pillPanel.orderOut(nil)
                pillVisible = false
            } else if !(px && py && pw && po && pcol && pa) {
                allSettled = false
            }
        }

        if allSettled {
            stopTimerIfIdle()
        }
    }

    private func applyRingGeometry() {
        let w = max(12, ringW.value * ringScale.value)
        let h = max(12, ringH.value * ringScale.value)
        let cx = ringX.value + ringW.value * 0.5
        let cy = ringY.value + ringH.value * 0.5
        let boxX = cx - w * 0.5
        let boxY = cy - h * 0.5

        let pad = ringGlowPad
        let panelFrame = NSRect(x: boxX - pad, y: boxY - pad, width: w + pad * 2, height: h + pad * 2)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ringPanel.setFrame(panelFrame, display: false)
        ringPanel.alphaValue = ringAlpha
        ringBoxLayer.frame = CGRect(x: pad, y: pad, width: w, height: h)
        ringBoxLayer.cornerRadius = min(10, min(w, h) * 0.35)
        ringBoxLayer.backgroundColor = ringColor.cgColor(alphaMultiplier: ringFillOpacity)
        ringBoxLayer.borderColor = ringColor.cgColor(alphaMultiplier: 0.94)
        ringBoxLayer.shadowColor = ringColor.cgColor(alphaMultiplier: 0.85)
        CATransaction.commit()
    }

    private func applyPillGeometry() {
        let w = max(120, pillW.value)
        let x = pillCenterX.value - w * 0.5
        let y = pillBaseY.value + pillOffsetY.value
        let frame = NSRect(x: x, y: y, width: w, height: pillHeight)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pillPanel.setFrame(frame, display: false)
        pillPanel.alphaValue = pillAlpha
        pillDotLayer.backgroundColor = pillColor.cgColor(alphaMultiplier: 0.95)
        pillDotLayer.shadowColor = pillColor.cgColor(alphaMultiplier: 0.9)
        pillVisual.layer?.borderColor = pillColor.cgColor(alphaMultiplier: 0.32)
        CATransaction.commit()
    }
}
