import AppKit
import TouchStripCore

/// Shows five targets one at a time and fits a calibration to the taps on them.
final class CalibrationView: OverlayView {
    private let geometry: DisplayGeometry
    private let onFinish: (Calibration) -> Void
    private var pairs: [Calibration.Pair] = []
    /// Worded when it is drawn, in the language shown then.
    private var message: () -> String = { Text.tapTheCross.localized }
    private var isDone = false

    init(geometry: DisplayGeometry, onFinish: @escaping (Calibration) -> Void) {
        self.geometry = geometry
        self.onFinish = onFinish
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("This view is only created in code.")
    }

    /// Takes the raw panel position of one tap.
    func tapped(at measured: UnitPoint) {
        guard !isDone else { return }
        defer { needsDisplay = true }

        let targets = CalibrationAcceptance.targets
        let target = targets[pairs.count]
        guard CalibrationAcceptance.isAimed(measured, at: target) else {
            message = { Text.tapTooFar.localized }
            return
        }
        pairs.append(Calibration.Pair(measured: measured, expected: target))
        let next = pairs.count + 1
        message = { Text.targetOf.localized(next, targets.count) }
        guard pairs.count == targets.count else { return }

        if let calibration = CalibrationAcceptance.calibration(from: pairs) {
            isDone = true
            message = { Text.calibrationSaved.localized }
            onFinish(calibration)
        } else {
            pairs = []
            message = { Text.tapsDisagree.localized }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if !isDone {
            let global = DisplayMapper.globalPoint(for: CalibrationAcceptance.targets[pairs.count], in: geometry)
            let local = CGPoint(x: global.x - geometry.bounds.minX, y: global.y - geometry.bounds.minY)
            drawCrosshair(at: local, color: .systemGreen)
        }
        drawText(message(), centeredAt: CGPoint(x: bounds.midX, y: bounds.height * 0.3))
    }
}
