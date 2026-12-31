import AppKit
import TouchStripCore
import TouchStripKit

/// The full screen overlay on the strip, in either test or calibration mode.
@MainActor
final class TestScreenWindow: NSObject {
    /// Long enough to read that the calibration was saved.
    private static let closingDelay: TimeInterval = 1.5

    private var panel: OverlayPanel?

    /// While true the host must not inject events and must pass taps to `calibrationTapped(at:)`.
    var isCalibrating: Bool { panel?.contentView is CalibrationView }

    func showTest(on display: DisplayInfo) {
        guard let screen = NSScreen.screen(for: display.desktopID) else { return }
        let view = TestView()
        // The view draws its own Close button, so that the screen can be left by touch.
        view.onClose = { [weak self] in self?.close() }
        show(view, on: screen)
    }

    func showCalibration(on display: DisplayInfo, onFinish: @escaping (Calibration) -> Void) {
        guard let screen = NSScreen.screen(for: display.desktopID) else { return }
        let view = CalibrationView(geometry: DisplayGeometry(display)) { [weak self] calibration in
            onFinish(calibration)
            self?.closeCalibration(after: Self.closingDelay)
        }
        show(view, on: screen)
    }

    /// For what an open overlay shows that is not drawn by an event, such as a new language.
    func redraw() {
        panel?.contentView?.needsDisplay = true
    }

    func calibrationTapped(at point: UnitPoint) {
        (panel?.contentView as? CalibrationView)?.tapped(at: point)
    }

    /// Closes the overlay only if it is calibrating, which needs a working controller.
    func closeCalibration() {
        if isCalibrating { close() }
    }

    func close() {
        panel?.orderOut(nil)
        panel = nil
    }

    private func closeCalibration(after delay: TimeInterval) {
        let finished = panel
        _ = Timer.onMain(every: delay, repeats: false) { [weak self] in
            // Another overlay may have replaced the finished one in the meantime.
            if self?.panel === finished { self?.close() }
        }
    }

    private func show(_ view: NSView, on screen: NSScreen) {
        close()
        let panel = OverlayPanel(screen: screen, content: view)
        panel.onCancel = { [weak self] in self?.close() }
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        self.panel = panel
    }
}
