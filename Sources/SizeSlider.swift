import AppKit

/// The size slider of the Move Lyrics card, drawn by hand as an `NSView` subclass so `PlacementCard.hitTest`
/// (`is SizeSlider`) recognizes it and first-click + scroll-wheel gestures work even when Sonic is inactive.
final class SizeSlider: NSView {
    /// While dragging, changes are passed on at most this far apart (each one redraws every visible style); the exact
    /// value always follows on release.
    private static let step = 0.05
    private static let knob: CGFloat = 16
    private static let track: CGFloat = 5

    private static let coralNS = NSColor(srgbRed: 1.0, green: 0.373, blue: 0.369, alpha: 1.0)
    private static let amberNS = NSColor(srgbRed: 1.0, green: 0.702, blue: 0.420, alpha: 1.0)
    private static let fillGradient = NSGradient(starting: coralNS, ending: amberNS)

    let range: ClosedRange<Double>
    var value: Double { didSet { needsDisplay = true; setAccessibilityValue(value) } }
    var onChange: (Double) -> Void
    private var lastSent = Date.distantPast
    private var settle: DispatchWorkItem?
    private var isPressed = false { didSet { if isPressed != oldValue { needsDisplay = true } } }

    init(frame: NSRect, value: Double, range: ClosedRange<Double>, onChange: @escaping (Double) -> Void) {
        self.range = range
        self.value = value
        self.onChange = onChange
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
        setAccessibilityLabel("Size of the style")
        setAccessibilityValue(value)
        toolTip = "Scales the whole style: words, cards and pictures"
    }

    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: Self.knob + 6) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var usable: ClosedRange<CGFloat> { (bounds.minX + Self.knob / 2)...(bounds.maxX - Self.knob / 2) }

    private var fraction: CGFloat {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return CGFloat(min(max((value - range.lowerBound) / span, 0), 1))
    }

    override func draw(_ dirtyRect: NSRect) {
        let midY = bounds.midY
        let knobX = usable.lowerBound + fraction * (usable.upperBound - usable.lowerBound)
        let full = NSRect(x: usable.lowerBound, y: midY - Self.track / 2,
                          width: max(0, usable.upperBound - usable.lowerBound), height: Self.track)
        let trackPath = NSBezierPath(roundedRect: full, xRadius: Self.track / 2, yRadius: Self.track / 2)

        // Recessed glass capsule track
        NSColor(white: 1.0, alpha: 0.14).setFill()
        trackPath.fill()
        NSColor(white: 1.0, alpha: 0.16).setStroke()
        trackPath.lineWidth = 0.75
        trackPath.stroke()

        // Luminous coral-to-amber active fill
        let filledWidth = max(0, knobX - full.minX)
        if filledWidth > 0.5 {
            let filled = NSRect(x: full.minX, y: full.minY, width: filledWidth, height: Self.track)
            let filledPath = NSBezierPath(roundedRect: filled, xRadius: Self.track / 2, yRadius: Self.track / 2)
            NSGraphicsContext.saveGraphicsState()
            let glow = NSShadow()
            glow.shadowColor = Self.coralNS.withAlphaComponent(0.45)
            glow.shadowBlurRadius = 5
            glow.shadowOffset = .zero
            glow.set()
            Self.fillGradient?.draw(in: filledPath, angle: 0)
            NSGraphicsContext.restoreGraphicsState()
        }

        // Crisp specular Liquid Glass knob
        let knobSize = isPressed ? Self.knob + 1.5 : Self.knob
        let knobRect = NSRect(x: knobX - knobSize / 2, y: midY - knobSize / 2, width: knobSize, height: knobSize)
        let knobPath = NSBezierPath(ovalIn: knobRect)

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.38)
        shadow.shadowBlurRadius = 4
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        shadow.set()
        NSColor(white: 0.98, alpha: 0.96).setFill()
        knobPath.fill()
        NSGraphicsContext.restoreGraphicsState()

        // Subtle inner sheen + rim
        if let sheen = NSGradient(starting: NSColor.white.withAlphaComponent(0.95),
                                  ending: NSColor(white: 0.86, alpha: 0.92)) {
            sheen.draw(in: knobPath, angle: -90)
        }
        NSColor(white: 1.0, alpha: 0.85).setStroke()
        knobPath.lineWidth = 1.0
        NSBezierPath(ovalIn: knobRect.insetBy(dx: 0.5, dy: 0.5)).stroke()
    }

    /// The mouse wheel or a two-finger swipe moves it too; the exact value follows once the scrolling stops.
    override func scrollWheel(with event: NSEvent) {
        let change = ScrollAdjust.change(for: event, span: range.upperBound - range.lowerBound)
        guard change != 0 else { return }
        value = min(max(value + change, range.lowerBound), range.upperBound)
        settle?.cancel()
        let now = Date()
        if now.timeIntervalSince(lastSent) >= Self.step {
            lastSent = now
            onChange(value)
        }
        let finish = DispatchWorkItem { [weak self] in self.map { $0.onChange($0.value) } }
        settle = finish
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.step * 2, execute: finish)
    }

    override func mouseDown(with event: NSEvent) {
        isPressed = true
        track(event, final: false)
    }

    override func mouseDragged(with event: NSEvent) {
        track(event, final: false)
    }

    override func mouseUp(with event: NSEvent) {
        isPressed = false
        track(event, final: true)
    }

    private func track(_ event: NSEvent, final: Bool) {
        let x = convert(event.locationInWindow, from: nil).x
        let span = usable.upperBound - usable.lowerBound
        let share = span > 0 ? Double((min(max(x, usable.lowerBound), usable.upperBound) - usable.lowerBound) / span) : 0
        value = range.lowerBound + share * (range.upperBound - range.lowerBound)
        let now = Date()
        guard final || now.timeIntervalSince(lastSent) >= Self.step else { return }
        lastSent = now
        onChange(value)
    }
}
