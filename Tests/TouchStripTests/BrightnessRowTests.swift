import AppKit
import Testing
import TouchStripCore
import TouchStripKit
@testable import TouchStrip

@Suite struct BrightnessRowTests {
    @Test func slidingTheWholeTrackCoversTheWholeRange() {
        #expect(BrightnessRow.value(0, slidBy: 150, trackLength: 150, range: 0...100, isRightToLeft: false) == 100)
    }

    @Test func aShortSlideMovesInProportion() {
        #expect(BrightnessRow.value(20, slidBy: 15, trackLength: 150, range: 0...100, isRightToLeft: false) == 30)
        #expect(BrightnessRow.value(20, slidBy: -15, trackLength: 150, range: 0...100, isRightToLeft: false) == 10)
    }

    @Test func stopsAtBothEnds() {
        #expect(BrightnessRow.value(95, slidBy: 60, trackLength: 150, range: 0...100, isRightToLeft: false) == 100)
        #expect(BrightnessRow.value(5, slidBy: -60, trackLength: 150, range: 0...100, isRightToLeft: false) == 0)
    }

    /// Where writing runs from right to left the slider does too: its low end is on the right.
    @Test func aSliderFromRightToLeftRisesToTheLeft() {
        #expect(BrightnessRow.value(20, slidBy: -15, trackLength: 150, range: 0...100, isRightToLeft: true) == 30)
        #expect(BrightnessRow.value(20, slidBy: 15, trackLength: 150, range: 0...100, isRightToLeft: true) == 10)
        #expect(BrightnessRow.value(95, slidBy: -60, trackLength: 150, range: 0...100, isRightToLeft: true) == 100)
        #expect(BrightnessRow.value(5, slidBy: 60, trackLength: 150, range: 0...100, isRightToLeft: true) == 0)
    }

    /// What the rule above rests on: AppKit turns a slider around with its layout direction.
    @MainActor @Test func appKitTurnsASliderAroundWithItsDirection() throws {
        let slider = NSSlider(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
        slider.minValue = 0
        slider.maxValue = 100
        let cell = try #require(slider.cell as? NSSliderCell)
        func knob(at value: Double) -> CGFloat {
            slider.doubleValue = value
            return cell.knobRect(flipped: false).midX
        }
        slider.userInterfaceLayoutDirection = .leftToRight
        #expect(knob(at: 0) < knob(at: 100))
        slider.userInterfaceLayoutDirection = .rightToLeft
        #expect(knob(at: 0) > knob(at: 100))
    }

    @Test func aTrackWithoutLengthChangesNothing() {
        #expect(BrightnessRow.value(40, slidBy: 10, trackLength: 0, range: 0...100, isRightToLeft: false) == 40)
    }

    @Test func aFingerOnTheStripSlidesTheWayItMoves() {
        #expect(BrightnessRow.slideDistance(deltaX: 12, isMomentum: false, isFromTouchStrip: true,
                                            isInvertedFromDevice: false) == 12)
        #expect(BrightnessRow.slideDistance(deltaX: -12, isMomentum: false, isFromTouchStrip: true,
                                            isInvertedFromDevice: false) == -12)
    }

    /// With natural scrolling, fingers moving right arrive as a positive delta. With it switched
    /// off they arrive as a negative one, and the knob still has to follow the fingers.
    @Test func aTrackpadSlidesWithTheFingersUnderEitherScrollDirection() {
        #expect(BrightnessRow.slideDistance(deltaX: 12, isMomentum: false, isFromTouchStrip: false,
                                            isInvertedFromDevice: true) == 12)
        #expect(BrightnessRow.slideDistance(deltaX: -12, isMomentum: false, isFromTouchStrip: false,
                                            isInvertedFromDevice: false) == 12)
    }

    @Test func whatCoastsOnDoesNotSlide() {
        #expect(BrightnessRow.slideDistance(deltaX: 12, isMomentum: true, isFromTouchStrip: true,
                                            isInvertedFromDevice: false) == nil)
    }
}

/// The row as the menu shows it, over a display that answers 20 of 100.
@MainActor
@Suite struct BrightnessRowViewTests {
    private let recorder = BrightnessRecorder()

    @MainActor private struct Shown {
        let row: BrightnessRow
        let view: NSView
        let slider: NSSlider

        var track: CGFloat { slider.bounds.width - slider.knobThickness }

        func value(afterSliding distance: CGFloat) -> Double {
            BrightnessRow.value(20, slidBy: distance, trackLength: track, range: 0...100, isRightToLeft: false)
        }
    }

    private func shownRow() async throws -> Shown {
        let control = BrightnessControl(FakeChannel(recorder, replies: [Panel.reply]), recorder)
        let row = BrightnessRow(worker: BrightnessWorker(control: control))
        row.refresh()
        for _ in 0..<500 where row.items[0].isHidden {
            try await Task.sleep(for: .milliseconds(2))
        }
        try #require(!row.items[0].isHidden)
        let view = try #require(row.items[0].view)
        view.layoutSubtreeIfNeeded()
        let slider = try #require(view.subviews.compactMap { $0 as? NSSlider }.first)
        let shown = Shown(row: row, view: view, slider: slider)
        try #require(shown.track > 100)
        try #require(slider.doubleValue == 20)
        return shown
    }

    /// A scroll as TouchStrip posts it for a finger that moved `dx` points right and `dy` down.
    private func scroll(dx: Int32 = 0, dy: Int32 = 0, momentumPhase: Int64 = 0) throws -> NSEvent {
        let event = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                         wheel1: dy, wheel2: dx, wheel3: 0))
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentumPhase)
        event.setIntegerValueField(.eventSourceUserData, value: EventInjector.eventMarker)
        return try #require(NSEvent(cgEvent: event))
    }

    @Test func aSlideOnTheRowMovesTheSliderAndSetsTheDisplay() async throws {
        let shown = try await shownRow()
        shown.view.scrollWheel(with: try scroll(dx: 40))

        let expected = shown.value(afterSliding: 40)
        #expect(expected > 30)
        #expect(shown.slider.doubleValue == expected)
        let sent = Panel.set(UInt8(expected.rounded()))
        for _ in 0..<500 where !recorder.events.contains(sent) {
            try await Task.sleep(for: .milliseconds(2))
        }
        #expect(recorder.events.contains(sent))
    }

    /// This shows that a scroll on the slider reaches the row. It cannot show that the slider's
    /// own reaction to scrolling is gone: that reaction was only seen in the open menu on the
    /// panel, and a slider outside a menu does not have it.
    @Test func aSlideOnTheSliderItselfCountsTheSame() async throws {
        let shown = try await shownRow()
        shown.slider.scrollWheel(with: try scroll(dx: 40))
        #expect(shown.slider.doubleValue == shown.value(afterSliding: 40))
    }

    /// In Arabic the row starts on the right and its slider rises to the left, so a finger that
    /// moves right turns the brightness down.
    @Test func aRowFromRightToLeftSlidesTheOtherWay() async throws {
        let shown = try await shownRow()
        shown.row.updateLanguage(direction: .rightToLeft)
        #expect(shown.view.userInterfaceLayoutDirection == .rightToLeft)
        #expect(shown.slider.userInterfaceLayoutDirection == .rightToLeft)

        shown.view.scrollWheel(with: try scroll(dx: 40))
        let expected = BrightnessRow.value(20, slidBy: 40, trackLength: shown.track, range: 0...100,
                                           isRightToLeft: true)
        #expect(expected < 10)
        #expect(shown.slider.doubleValue == expected)

        // And back, as when the language is changed under Settings.
        shown.row.updateLanguage(direction: .leftToRight)
        #expect(shown.view.userInterfaceLayoutDirection == .leftToRight)
        #expect(shown.slider.userInterfaceLayoutDirection == .leftToRight)
    }

    @Test func whatCoastsOnAfterTheFingerLeavesTheSliderAlone() async throws {
        let shown = try await shownRow()
        shown.view.scrollWheel(with: try scroll(dx: 40, momentumPhase: 2))
        #expect(shown.slider.doubleValue == 20)
    }

    /// Seen on the panel: a slide is never quite level, and the slider's own reaction to the
    /// vertical part turned the screen dark.
    @Test func movingUpOrDownChangesNothing() async throws {
        let shown = try await shownRow()
        shown.view.scrollWheel(with: try scroll(dy: 40))
        shown.slider.scrollWheel(with: try scroll(dy: -40))
        #expect(shown.slider.doubleValue == 20)
    }

    @Test func isTallEnoughForAFinger() async throws {
        let shown = try await shownRow()
        #expect(shown.view.fittingSize.height == 44)
    }
}
