import AppKit
import Combine
import SwiftUI

/// Never takes focus, like the pill: the reader must not steal the app being read.
private final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Takes the first click, so a button in a panel that never becomes key works on
/// the first press.
private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The floating reader: the icon (and its control strip) on a screen edge, the
/// banner at the top right, and the optional navigator panel beside the icon.
@MainActor
public final class ReadingIconWindow {
    private let controller: ReadingController
    private let settings: () -> ReadingSettings
    private let model = ReadingIconModel()
    private var iconPanel: NSPanel?
    private var iconHost: NSView?
    private var bannerPanel: NSPanel?
    private var panelPanel: NSPanel?
    private var cancellables: Set<AnyCancellable> = []
    private var bannerTask: Task<Void, Never>?
    private var lastBanner: ReadingBannerText?
    private var lastState: ReadingState = .idle
    private var motionTimer: Timer?
    private var motionStarted = Date()

    static let iconWidth: CGFloat = 70
    static let edgeInset: CGFloat = 6
    static let bannerWidth: CGFloat = 300
    static let panelSize = NSSize(width: 340, height: 520)

    public init(controller: ReadingController, settings: @escaping () -> ReadingSettings) {
        self.controller = controller
        self.settings = settings
        // Delivered on the next main-queue turn, so `note` set alongside the state
        // has landed by the time the banner reads it.
        controller.session.$state
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                MainActor.assumeIsolated { self?.stateChanged(state) }
            }
            .store(in: &cancellables)
        controller.$note
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.noteChanged() }
            }
            .store(in: &cancellables)
        model.$stripOpen
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.fitIconPanel() }
            }
            .store(in: &cancellables)
    }

    public func show() {
        guard settings().showIcon else {
            iconPanel?.orderOut(nil)
            return
        }
        let panel = iconPanel ?? makeIconPanel()
        iconPanel = panel
        fitIconPanel()
        panel.orderFrontRegardless()
    }

    public func hide() {
        stopMotion()
        bannerTask?.cancel()
        iconPanel?.orderOut(nil)
        bannerPanel?.orderOut(nil)
        panelPanel?.orderOut(nil)
    }

    /// Re-reads the settings: which edge, and whether the icon shows at all.
    /// The Reading screen calls this so a change applies at once.
    public func refresh() {
        show()
        if let panelPanel, panelPanel.isVisible { placeNavigator(panelPanel) }
    }

    // MARK: - Panels

    private func makePanel(size: NSSize) -> NSPanel {
        let panel = FloatingPanel(contentRect: NSRect(origin: .zero, size: size),
                                  styleMask: [.borderless, .nonactivatingPanel],
                                  backing: .buffered, defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        // Always dark, whatever the app appearance — see RawiColors.pill.
        panel.appearance = NSAppearance(named: .darkAqua)
        return panel
    }

    private func makeIconPanel() -> NSPanel {
        let panel = makePanel(size: NSSize(width: Self.iconWidth, height: Self.iconWidth))
        let view = ReadingIconView(controller: controller, session: controller.session, model: model,
                                   settings: settings,
                                   onPanel: { [weak self] in self?.toggleNavigator() })
        let host = FirstClickHostingView(rootView: view)
        panel.contentView = host
        iconHost = host
        return panel
    }

    /// Sizes the icon panel to what it shows, so the empty space below a closed
    /// strip never swallows clicks meant for the app behind it. The icon stays
    /// put; the strip grows downward from it.
    private func fitIconPanel() {
        guard let panel = iconPanel, let host = iconHost,
              let screen = panel.screen ?? NSScreen.main else { return }
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize
        let frame = screen.visibleFrame
        let x = settings().iconEdge == .right
            ? frame.maxX - size.width - Self.edgeInset
            : frame.minX + Self.edgeInset
        let top = frame.midY + Self.iconWidth / 2
        panel.setFrame(NSRect(x: x, y: top - size.height, width: size.width, height: size.height),
                       display: true)
    }

    private func placeNavigator(_ panel: NSPanel) {
        guard let screen = NSScreen.main else { return }
        let f = screen.visibleFrame
        let size = Self.panelSize
        let gap = Self.iconWidth + Self.edgeInset + 8
        let x = settings().iconEdge == .right ? f.maxX - size.width - gap : f.minX + gap
        panel.setFrame(NSRect(x: x, y: f.midY - size.height / 2, width: size.width, height: size.height),
                       display: true)
    }

    private func toggleNavigator() {
        if let panelPanel, panelPanel.isVisible { panelPanel.orderOut(nil); return }
        openNavigator()
    }

    private func openNavigator() {
        let panel = panelPanel ?? makePanel(size: Self.panelSize)
        if panelPanel == nil {
            panel.contentView = FirstClickHostingView(rootView: ReadingPanelView(session: controller.session))
            panelPanel = panel
        }
        placeNavigator(panel)
        panel.orderFrontRegardless()
    }

    // MARK: - State

    private func stateChanged(_ state: ReadingState) {
        let previous = lastState
        lastState = state

        if state != .idle { show() }
        switch state {
        case .idle, .finished, .failed:
            model.stripOpen = false
            panelPanel?.orderOut(nil)
        case .reading where previous == .loading:
            if settings().autoPanel { openNavigator() }
        default: break
        }
        if state == .idle { lastBanner = nil }
        updateMotion(for: state, from: previous)
        updateBanner(for: state)
    }

    private func noteChanged() {
        lastBanner = nil
        updateBanner(for: controller.session.state)
    }

    private func updateBanner(for state: ReadingState) {
        guard let text = ReadingIconStyle.banner(for: state, note: controller.note) else {
            bannerTask?.cancel()
            bannerPanel?.orderOut(nil)
            lastBanner = nil
            return
        }
        // Pausing and resuming must not bring a note back the user already saw.
        if text == lastBanner, !ReadingIconStyle.bannerIsSticky(state) { return }
        lastBanner = text
        bannerTask?.cancel()

        let panel = bannerPanel ?? makePanel(size: NSSize(width: Self.bannerWidth, height: 60))
        bannerPanel = panel
        let host = FirstClickHostingView(rootView: ReadingBannerView(text: text, onDismiss: { [weak self] in
            self?.dismissBanner()
        }))
        panel.contentView = host
        let size = host.fittingSize
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            panel.setFrame(NSRect(x: f.maxX - size.width - 16, y: f.maxY - size.height - 10,
                                  width: size.width, height: size.height), display: true)
        }
        panel.orderFrontRegardless()

        // Information goes away on its own; errors wait to be dismissed.
        if ReadingIconStyle.bannerIsSticky(state) { return }
        let seconds = state == .loading ? 8.0 : 5.0
        bannerTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.bannerPanel?.orderOut(nil)
        }
    }

    private func dismissBanner() {
        bannerTask?.cancel()
        bannerPanel?.orderOut(nil)
    }

    // MARK: - Motion

    /// The mark flattens and a bump travels along it while Rawi works, from the
    /// same `MarkMotion` the menu bar and pill use. The frame timer runs only
    /// while there is motion to draw.
    private func updateMotion(for state: ReadingState, from previous: ReadingState) {
        let working = ReadingIconStyle.isWorking(state)
        // Loading into reading is one stretch of work: keep the bump's phase.
        if working && !ReadingIconStyle.isWorking(previous) { motionStarted = Date() }
        if working || !model.motion.isSettled { startMotion() }
    }

    private func startMotion() {
        guard motionTimer == nil else { return }
        let dt = 1.0 / 30
        motionTimer = Timer.scheduledTimer(withTimeInterval: dt, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick(dt: dt) }
        }
    }

    private func tick(dt: Double) {
        let working = ReadingIconStyle.isWorking(controller.session.state)
        var motion = model.motion
        motion.advance(to: working ? .transcribing : .idle, dt: dt,
                       elapsed: Date().timeIntervalSince(motionStarted))
        model.motion = motion
        if !working && motion.isSettled {
            model.motion = .rest
            stopMotion()
        }
    }

    private func stopMotion() {
        motionTimer?.invalidate()
        motionTimer = nil
    }
}
