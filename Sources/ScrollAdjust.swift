import AppKit
import SwiftUI

/// Turning a scroll (mouse wheel or two-finger swipe) into a slider change.
enum ScrollAdjust {
    /// A trackpad swipe of this many points, or this many wheel notches, crosses the whole range.
    private static let pointsPerRange = 400.0, notchesPerRange = 40.0

    /// How far `event` moves a slider whose range is `span` wide: up or right is more, as the hand moves, whatever the
    /// system's natural-scrolling setting. Zero for an event with no movement.
    static func change(for event: NSEvent, span: Double) -> Double {
        let horizontal = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
        // Natural scrolling flips the vertical delta; undo that so a physical move up always means bigger.
        let raw = horizontal ? -Double(event.scrollingDeltaX) : Double(event.scrollingDeltaY)
        let hand = event.isDirectionInvertedFromDevice ? -raw : raw
        return hand * span / (event.hasPreciseScrollingDeltas ? pointsPerRange : notchesPerRange)
    }

    /// Horizontal-only slider delta used by trackpad gestures so vertical finger drift cannot flip the axis mid-swipe.
    static func horizontalChange(deltaX: Double, inverted: Bool, hasPreciseDeltas: Bool, span: Double) -> Double {
        let raw = -deltaX
        let hand = inverted ? -raw : raw
        return hand * span / (hasPreciseDeltas ? pointsPerRange : notchesPerRange)
    }

    /// Pure state machine that distinguishes intentional horizontal trackpad slider adjustments from vertical scrolling.
    struct GestureFilter {
        enum State: Equatable {
            case idle
            case pending
            case owned
            case momentum
            case rejected
        }

        static let commitDistance = 4.0
        static let horizontalRatio = 1.5
        static let rejectVerticalDistance = 2.0

        private(set) var state: State = .idle
        private var pendingDX = 0.0
        private var pendingDY = 0.0

        mutating func reset() {
            state = .idle
            pendingDX = 0
            pendingDY = 0
        }

        mutating func shouldConsume(
            phase: NSEvent.Phase,
            momentumPhase: NSEvent.Phase,
            hasPreciseDeltas: Bool,
            deltaX: Double,
            deltaY: Double,
            inside: Bool,
            isEnabled: Bool
        ) -> Bool {
            guard isEnabled else {
                reset()
                return false
            }

            let isGesture = !phase.isEmpty || !momentumPhase.isEmpty
            if isGesture {
                if !momentumPhase.isEmpty {
                    let consume = (state == .momentum)
                    if momentumPhase.contains(.ended) || momentumPhase.contains(.cancelled) {
                        reset()
                    }
                    return consume
                }

                if phase.contains(.mayBegin) {
                    return false
                }
                if phase.contains(.began) {
                    pendingDX = 0
                    pendingDY = 0
                    state = inside ? .pending : .rejected
                }
                if phase.contains(.ended) || phase.contains(.cancelled) {
                    pendingDX = 0
                    pendingDY = 0
                    state = (state == .owned) ? .momentum : .idle
                    return false
                }

                switch state {
                case .pending:
                    pendingDX += abs(deltaX)
                    pendingDY += abs(deltaY)
                    if pendingDX == 0 && pendingDY == 0 { return false }
                    // Vertical trackpad swipes scroll the surrounding menu/page instead of activating the slider.
                    if pendingDY >= Self.rejectVerticalDistance && pendingDX <= pendingDY * Self.horizontalRatio {
                        state = .rejected
                        return false
                    }
                    if pendingDX >= Self.commitDistance && pendingDX > pendingDY * Self.horizontalRatio {
                        state = .owned
                        return true
                    }
                    if pendingDY > pendingDX && pendingDY >= 1.0 {
                        state = .rejected
                        return false
                    }
                    return false
                case .owned:
                    return true
                case .idle, .momentum, .rejected:
                    return false
                }
            }

            // A non-phased event means no active trackpad gesture momentum is in flight.
            if state == .momentum { reset() }

            // Unphased precise events (e.g. trackpad without phase info): require clear horizontal intent.
            if hasPreciseDeltas {
                return inside && abs(deltaX) > abs(deltaY) * Self.horizontalRatio && abs(deltaX) >= 1.0
            }

            // Classic discrete mouse wheel goes by where the pointer is.
            return inside
        }
    }
}

extension View {
    /// Lets the mouse wheel or a trackpad swipe move a slider while the pointer is over it.
    func adjustsWithScroll(_ value: Binding<Double>, in range: ClosedRange<Double>) -> some View {
        background(ScrollCatcher(value: value, range: range))
    }
}

/// Watches scroll events inside its own bounds without taking clicks or drags from the slider it sits behind.
private struct ScrollCatcher: NSViewRepresentable {
    @Environment(\.isEnabled) private var isEnabled
    let value: Binding<Double>
    let range: ClosedRange<Double>

    func makeNSView(context: Context) -> CatcherView { CatcherView() }

    func updateNSView(_ view: CatcherView, context: Context) {
        view.isAdjustEnabled = isEnabled
        view.onScroll = { event, horizontalOnly in
            let span = range.upperBound - range.lowerBound
            let delta = horizontalOnly
                ? ScrollAdjust.horizontalChange(deltaX: Double(event.scrollingDeltaX),
                                                inverted: event.isDirectionInvertedFromDevice,
                                                hasPreciseDeltas: event.hasPreciseScrollingDeltas,
                                                span: span)
                : ScrollAdjust.change(for: event, span: span)
            let next = value.wrappedValue + delta
            value.wrappedValue = min(max(next, range.lowerBound), range.upperBound)
        }
    }

    static func dismantleNSView(_ view: CatcherView, coordinator: ()) { view.stopWatching() }
}

private final class CatcherView: NSView {
    var isAdjustEnabled = true {
        didSet {
            if !isAdjustEnabled { gestureFilter.reset() }
        }
    }
    var onScroll: ((NSEvent, Bool) -> Void)?
    private var monitor: Any?
    private var gestureFilter = ScrollAdjust.GestureFilter()

    /// Clicks and drags go straight to the slider in front.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stopWatching()
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, let window, event.window === window else { return event }
            guard isAdjustEnabled, !isHiddenOrHasHiddenAncestor, !visibleRect.isEmpty else {
                gestureFilter.reset()
                return event
            }
            // Only the part of the slider that can be seen counts, not one scrolled away inside a panel.
            let inside = visibleRect.contains(convert(event.locationInWindow, from: nil))
            let consume = gestureFilter.shouldConsume(
                phase: event.phase,
                momentumPhase: event.momentumPhase,
                hasPreciseDeltas: event.hasPreciseScrollingDeltas,
                deltaX: Double(event.scrollingDeltaX),
                deltaY: Double(event.scrollingDeltaY),
                inside: inside,
                isEnabled: isAdjustEnabled
            )
            guard consume else { return event }
            let horizontalOnly = event.hasPreciseScrollingDeltas || !event.phase.isEmpty || !event.momentumPhase.isEmpty
            onScroll?(event, horizontalOnly)
            return nil
        }
    }

    func stopWatching() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        gestureFilter.reset()
    }
}
