import AppKit
import SwiftUI

final class NotchPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(contentRect: contentRect,
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        isExcludedFromWindowsMenu = true
    }

    var acceptsKeyStatus = false
    override var canBecomeKey: Bool { acceptsKeyStatus }
    override var canBecomeMain: Bool { false }

    var earHitWidth: CGFloat = 32
    var neckHeight: CGFloat = 32
    var onLeftEarClick: (() -> Void)?
    var onRightEarClick: (() -> Void)?
    var onDismissKey: (() -> Void)?
    var onRefreshShortcut: (() -> Void)?

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            if let earClick = earClick(at: event.locationInWindow) {
                earClick()
                return
            }
        case .keyDown:
            handleKeyDown(event)
            return
        default:
            break
        }
        super.sendEvent(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard Self.isRefreshShortcut(event) else { return super.performKeyEquivalent(with: event) }
        onRefreshShortcut?()
        return true
    }

    private func earClick(at location: NSPoint) -> (() -> Void)? {
        guard location.y >= frame.height - neckHeight else { return nil }
        if location.x >= 0, location.x <= earHitWidth { return onLeftEarClick }
        if location.x >= frame.width - earHitWidth, location.x <= frame.width { return onRightEarClick }
        return nil
    }

    private func handleKeyDown(_ event: NSEvent) {
        if Self.isRefreshShortcut(event) {
            onRefreshShortcut?()
        } else {
            onDismissKey?()
        }
    }

    static func isRefreshShortcut(_ event: NSEvent) -> Bool {
        event.type == .keyDown
            && event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command
            && event.charactersIgnoringModifiers?.lowercased() == "r"
    }
}

final class PassthroughHostingView<Content: View>: NSHostingView<Content> {
    var interactiveRect: CGRect = .zero
    /// Cleared while the pill is retracted for fullscreen so a hidden pill can never claim a click.
    var interactionEnabled = true
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard interactionEnabled, interactiveRect.contains(point) else { return nil }
        return super.hitTest(point) ?? self
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class IslandWindow {
    private let panel: NotchPanel
    private let hosting: PassthroughHostingView<IslandRootView>
    private let model: AppModel
    /// Cancellable delay before shrinking the panel size (either back to `(collapsedWidth, closedH)`
    /// after collapse, or to a shorter provider height while expanded) so SwiftUI animations settle
    /// without clipping.
    private var shrinkTask: Task<Void, Never>?
    private var scheduledShrinkTargetSize: CGSize?
    private let collapseShrinkDelay = IslandMotion.settle
    private let providerShrinkDelay = IslandMotion.settle
    private var keyHandbackTask: Task<Void, Never>?
    private var resignKeyObserver: NSObjectProtocol?

    init(model: AppModel) {
        self.model = model
        hosting = PassthroughHostingView(rootView: IslandRootView(model: model))
        hosting.sizingOptions = []
        hosting.autoresizingMask = [.width, .height]
        let initW = model.islandWidth
        let initH = IslandLayout.closedHeight(topInset: model.topInset)
        panel = NotchPanel(contentRect: NSRect(x: 0, y: 0, width: initW, height: initH))
        panel.contentView = hosting
        panel.neckHeight = initH
        panel.earHitWidth = IslandLayout.topRadius + IslandLayout.wing + 4
        panel.onLeftEarClick = { [weak self, weak model] in
            guard let self, !self.isRetracted else { return }
            model?.cycleProvider()
        }
        panel.onRightEarClick = { [weak self] in
            guard let self, !self.isRetracted else { return }
            if self.model.isExpanded { self.collapse() } else { self.expand() }
        }
        panel.onDismissKey = { [weak model] in
            model?.isExpanded = false
        }
        panel.onRefreshShortcut = { [weak model] in
            model?.refreshNow()
        }
        resignKeyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: panel, queue: .main
        ) { [weak model] _ in
            MainActor.assumeIsolated {
                guard let model, model.isExpanded else { return }
                model.isExpanded = false
            }
        }
    }

    private func expand() {
        cancelPendingShrink()
        var opening = Transaction()
        opening.disablesAnimations = true
        withTransaction(opening) { model.isShowingSettings = false }
        if let frame = restingFrame(expanded: true) { applyFrame(frame) }
        panel.acceptsKeyStatus = true
        panel.makeKey()
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isRetracted else { return }
            withAnimation(IslandMotion.expand) { self.model.isExpanded = true }
        }
    }

    private func collapse() {
        withAnimation(IslandMotion.collapse) { model.isExpanded = false }
    }

    private func updateKeyStatus() {
        let wantsKey = model.isExpanded && !isRetracted
        panel.acceptsKeyStatus = wantsKey
        if wantsKey {
            keyHandbackTask?.cancel()
            keyHandbackTask = nil
            if !panel.isKeyWindow { panel.makeKey() }
        } else if panel.isKeyWindow {
            scheduleKeyHandback()
        }
    }

    private func scheduleKeyHandback() {
        guard keyHandbackTask == nil else { return }
        let delay = collapseShrinkDelay
        keyHandbackTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }
            guard let self else { return }
            self.keyHandbackTask = nil
            guard !self.model.isExpanded, self.panel.isKeyWindow else { return }
            NSApp.deactivate()
        }
    }

    /// Resting frame for the requested expansion state, fixed at `model.islandWidth`, centered on
    /// `screen.frame.midX`, and flush to `screen.frame.maxY`.
    private func restingFrame(expanded: Bool) -> NSRect? {
        guard let screen = NSScreen.island else { return nil }
        let width = model.islandWidth
        let closedH = IslandLayout.closedHeight(topInset: model.topInset)
        let height = expanded ? closedH + model.expandedDropHeight : closedH
        let x = round(screen.frame.midX - width / 2)
        return NSRect(x: x, y: screen.frame.maxY - height, width: width, height: height)
    }

    private func applyFrame(_ frame: NSRect) {
        panel.neckHeight = IslandLayout.closedHeight(topInset: model.topInset)
        panel.earHitWidth = IslandLayout.topRadius + IslandLayout.wing + 4
        if panel.frame != frame {
            panel.setFrame(frame, display: true)
        }
        let contentRect = NSRect(origin: .zero, size: frame.size)
        if hosting.frame != contentRect {
            hosting.frame = contentRect
        }
        updateInteractiveZone()
    }

    /// Position the compact panel on the notched screen (or main), flush to its top.
    /// Called on launch and whenever the display configuration changes.
    ///
    /// Retract-aware: `sync()` also runs this on Claude launch/quit and screen-parameter changes,
    /// which can happen mid-fullscreen. A retracted pill must stay retracted, or an invisible
    /// (alpha-0) panel would be parked back over the fullscreen app until the next show().
    func relayout() {
        cancelPendingShrink()
        guard var frame = restingFrame(expanded: model.isExpanded) else { return }
        if isRetracted { frame.origin.y += slideDistance }
        applyFrame(frame)
    }

    /// Syncs panel width/height and click-zone with `model.isExpanded` and `model.expandedDropHeight`.
    /// - Expanding or growing: cancels any pending shrink and immediately grows centered on
    ///   `screen.frame.midX` downward from `screen.frame.maxY`.
    /// - Shrinking while expanded (e.g. Antigravity → Codex): delays shrink slightly so the provider
    ///   cross-fade animation never hard-clips the bottom.
    /// - Collapsing: immediately shrinks `interactiveRect` to the centered collapsed pill so clicks on
    ///   adjacent menu bar controls pass through right away, then shrinks `panel.frame` back to
    ///   `(collapsedWidth, closedH)` after the spring settles.
    func syncExpansion() {
        updateKeyStatus()
        guard !isRetracted else {
            cancelPendingShrink()
            updateInteractiveZone()
            return
        }
        guard let target = restingFrame(expanded: model.isExpanded) else { return }
        if model.isExpanded {
            if target.height >= panel.frame.height || target.width > panel.frame.width || target.origin.x != panel.frame.origin.x {
                cancelPendingShrink()
                applyFrame(target)
            } else {
                updateInteractiveZone()
                scheduleShrink(toSize: target.size, delay: providerShrinkDelay, expectedExpanded: true)
            }
        } else {
            updateInteractiveZone()
            if panel.frame == target {
                cancelPendingShrink()
            } else {
                scheduleShrink(toSize: target.size, delay: collapseShrinkDelay, expectedExpanded: false)
            }
        }
    }

    private func scheduleShrink(toSize targetSize: CGSize, delay: Duration, expectedExpanded: Bool) {
        if shrinkTask != nil, scheduledShrinkTargetSize == targetSize {
            return
        }
        cancelPendingShrink()
        scheduledShrinkTargetSize = targetSize
        shrinkTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }
            guard let self,
                  !Task.isCancelled,
                  !self.isRetracted,
                  self.model.isExpanded == expectedExpanded else { return }
            self.shrinkTask = nil
            self.scheduledShrinkTargetSize = nil
            if let frame = self.restingFrame(expanded: expectedExpanded) {
                self.applyFrame(frame)
            }
        }
    }

    private func cancelPendingShrink() {
        shrinkTask?.cancel()
        shrinkTask = nil
        scheduledShrinkTargetSize = nil
    }

    /// Match the click-catcher strictly to the fixed-width pill's current footprint.
    func updateInteractiveZone() {
        let closedH = IslandLayout.closedHeight(topInset: model.topInset)
        let zoneW = min(hosting.bounds.width, model.islandWidth)
        let zoneH = min(
            hosting.bounds.height,
            model.isExpanded ? closedH + model.expandedDropHeight : closedH
        )
        let w = hosting.bounds.width
        let h = hosting.bounds.height
        hosting.interactiveRect = CGRect(x: (w - zoneW) / 2, y: h - zoneH, width: zoneW, height: zoneH)
    }

    /// How far the pill travels up (into the notch) when hiding for fullscreen. Enough to clear the
    /// collapsed pill + Clawd; paired with a fade so the retract reads cleanly.
    private let slideDistance: CGFloat = 110

    /// True while the pill is retracted for fullscreen: slid up, alpha 0, but still in the window
    /// list (see hide() for why it's never ordered out). relayout() consults this.
    private(set) var isRetracted = false

    /// Slide the pill down out of the notch into its resting spot. Used when leaving fullscreen or
    /// turning the option off.
    func show() {
        cancelPendingShrink()
        isRetracted = false
        hosting.interactionEnabled = true                      // interactive again
        guard let rest = restingFrame(expanded: model.isExpanded) else {
            panel.orderFrontRegardless()
            return
        }
        if !panel.isVisible {                                  // first appearance: start retracted
            var start = rest; start.origin.y += slideDistance
            applyFrame(start)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
        }
        updateInteractiveZone()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.28
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(rest, display: true)
            panel.animator().alphaValue = 1
        }
    }

    /// Slide the pill up into the notch and fade it out. The panel is NOT ordered out — removing it
    /// from the window list while a fullscreen Space is active makes macOS drop its
    /// `.canJoinAllSpaces` membership, pinning it to one Space afterward. Staying in the list (just
    /// transparent + slid up) keeps it on every Space.
    ///
    /// While retracted, interaction is additionally gated off at the view level (see
    /// PassthroughHostingView.interactionEnabled) so a hidden pill can never claim a click even if
    /// something repositions it on-screen. Window-server click-through of transparent pixels stays
    /// untouched — `ignoresMouseEvents` must never be set explicitly (see the note on the view).
    func hide() {
        cancelPendingShrink()
        model.isExpanded = false                               // never slide away mid-expand
        isRetracted = true
        hosting.interactionEnabled = false                     // a hidden pill must never eat clicks
        guard let rest = restingFrame(expanded: false) else { return }
        var end = rest; end.origin.y += slideDistance
        // Shrink immediately to collapsed footprint before animating away so an expanded panel
        // never lingers invisibly over a fullscreen app.
        let collapsedTop = NSRect(x: rest.origin.x, y: rest.origin.y, width: rest.width, height: rest.height)
        applyFrame(collapsedTop)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.28
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().setFrame(end, display: true)
            panel.animator().alphaValue = 0
        }
    }
}
