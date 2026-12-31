import AppKit
import TouchStripCore
import TouchStripKit

/// The brightness slider of the status menu. It stays hidden as long as the display has given no
/// reading, so there is never a slider that does nothing.
@MainActor
final class BrightnessRow: NSObject {
    /// Larger than a menu item needs to be: on the strip a point is 0.14 mm, and this row is used
    /// with a finger.
    private static let size = NSSize(width: 320, height: 44)
    /// Where the titles of the items around it start: the menu keeps a column for check marks.
    private static let titleInset: CGFloat = 30
    private static let trailingInset: CGFloat = 14

    private let worker: BrightnessWorker
    private let slider = RowSlider()
    private let label = NSTextField(labelWithString: "")
    private lazy var stack = SlidingStackView(views: [label, slider])
    private let row = NSMenuItem()
    private let separator = NSMenuItem.separator()
    /// The slider was moved after the last reading was asked for, which makes that reading stale.
    private var wasMoved = false

    /// The row and the separator that shows and hides with it.
    var items: [NSMenuItem] { [row, separator] }

    init(worker: BrightnessWorker) {
        self.worker = worker
        super.init()
        setUpView()
        row.view = stack
        show(nil)
    }

    /// Asks the display for its current brightness. The answer arrives while the menu is open.
    func refresh() {
        wasMoved = false
        worker.read { [weak self] reading in
            guard let self, !self.wasMoved else { return }
            self.show(reading)
        }
    }

    /// Drops what is known about the display.
    func forget() {
        show(nil)
    }

    private func show(_ reading: DDC.Reading?) {
        items.forEach { $0.isHidden = reading == nil }
        guard let reading else { return }
        slider.maxValue = Double(reading.maximum)
        slider.integerValue = reading.current
    }

    /// The row outlives the menus it is shown in, so its title and the side it starts from are set
    /// anew for each of them: the language may have changed in between. The slider turns with the
    /// row, as the sliders of macOS do: where writing runs from right to left, so does it.
    func updateLanguage(direction: NSUserInterfaceLayoutDirection = .ofTexts) {
        label.stringValue = Text.brightness.localized
        slider.setAccessibilityLabel(Text.brightness.localized)
        stack.userInterfaceLayoutDirection = direction
        slider.userInterfaceLayoutDirection = direction
    }

    private func setUpView() {
        label.font = .menuFont(ofSize: 0)
        slider.minValue = 0
        slider.isContinuous = true
        slider.target = self
        slider.action = #selector(sliderMoved)
        stack.onSlide = { [weak self] distance in self?.slide(by: distance) }
        stack.spacing = 10
        // A stack view reads these as where its content starts and ends, not as left and right.
        stack.edgeInsets = NSEdgeInsets(top: 0, left: Self.titleInset, bottom: 0, right: Self.trailingInset)
        stack.frame = NSRect(origin: .zero, size: Self.size)
        stack.autoresizingMask = .width
        // The menu asks a view that lays itself out for the height it needs, which for a stack is
        // that of the slider alone. The row is meant to be taller.
        stack.heightAnchor.constraint(equalToConstant: Self.size.height).isActive = true
        updateLanguage()
    }

    @objc private func sliderMoved() {
        wasMoved = true
        worker.write(Int(slider.doubleValue.rounded()))
    }

    /// The slider value after a finger slid `distance` points to the right, for a slider whose knob
    /// travels `trackLength` points over `range`: upwards to the right, or to the left where the
    /// slider runs from right to left.
    nonisolated static func value(_ value: Double, slidBy distance: CGFloat, trackLength: CGFloat,
                                  range: ClosedRange<Double>, isRightToLeft: Bool) -> Double {
        guard trackLength > 0 else { return value }
        let travel = Double((isRightToLeft ? -distance : distance) / trackLength)
        let moved = value + travel * (range.upperBound - range.lowerBound)
        return min(max(moved, range.lowerBound), range.upperBound)
    }

    /// How far a scroll moves the knob to the right, or nil when it must not move it.
    ///
    /// TouchStrip posts its scrolls with the sign of the finger. A trackpad's sign depends on the
    /// scroll direction preference, which `isInvertedFromDevice` reports, and is turned back here
    /// so that the knob follows the fingers under either setting. What coasts on after the finger
    /// has lifted is left out, so that the value stops with the finger.
    nonisolated static func slideDistance(deltaX: CGFloat, isMomentum: Bool, isFromTouchStrip: Bool,
                                          isInvertedFromDevice: Bool) -> CGFloat? {
        guard !isMomentum else { return nil }
        return isFromTouchStrip || isInvertedFromDevice ? deltaX : -deltaX
    }

    private func slide(by distance: CGFloat) {
        let value = Self.value(slider.doubleValue, slidBy: distance,
                               trackLength: slider.bounds.width - slider.knobThickness,
                               range: slider.minValue...slider.maxValue,
                               isRightToLeft: slider.userInterfaceLayoutDirection == .rightToLeft)
        guard value != slider.doubleValue else { return }
        slider.doubleValue = value
        sliderMoved()
    }
}

/// The view of the row. A finger that slides on the strip arrives as scrolling, because moving at
/// once is a scroll by the gesture rules and only a hold followed by movement is a drag. The row
/// therefore turns sideways scrolling anywhere on it into movement of its slider, which also lets
/// two fingers on a trackpad adjust it. Scrolling up or down does nothing.
private final class SlidingStackView: NSStackView {
    var onSlide: ((CGFloat) -> Void)?

    override func scrollWheel(with event: NSEvent) {
        let marker = event.cgEvent?.getIntegerValueField(.eventSourceUserData)
        guard let distance = BrightnessRow.slideDistance(
            deltaX: event.scrollingDeltaX, isMomentum: !event.momentumPhase.isEmpty,
            isFromTouchStrip: marker == EventInjector.eventMarker,
            isInvertedFromDevice: event.isDirectionInvertedFromDevice
        ) else { return }
        onSlide?(distance)
    }
}

/// Leaves scrolling to the row, so that it means the same on the slider as beside it.
private final class RowSlider: NSSlider {
    override func scrollWheel(with event: NSEvent) {
        nextResponder?.scrollWheel(with: event)
    }
}
