import CoreGraphics
import Testing
@testable import TouchStrip

@Suite struct ChecklistLayoutTests {
    /// Marks 20 wide, a gap of 10 and titles of up to 100: a block of 130 around 500, from 435 to 565.
    private func layout(isRightToLeft: Bool) -> ChecklistLayout {
        ChecklistLayout(titleWidths: [60, 100, 80], markWidth: 20, gap: 10, centre: 500, isRightToLeft: isRightToLeft,
                        limits: 0...1000)
    }

    @Test func fromLeftToRightTheMarksAreOnTheLeftAndTheTitlesShareALeftEdge() {
        let layout = layout(isRightToLeft: false)
        #expect(layout.markCentre == 445)
        #expect(layout.titleLeft(width: 100) == 465)
        #expect(layout.titleLeft(width: 60) == 465)
        // The widest line ends where the block does.
        #expect(layout.titleLeft(width: 100) + 100 == 565)
    }

    @Test func fromRightToLeftTheMarksAreOnTheRightAndTheTitlesShareARightEdge() {
        let layout = layout(isRightToLeft: true)
        #expect(layout.markCentre == 555)
        #expect(layout.titleLeft(width: 100) + 100 == 535)
        #expect(layout.titleLeft(width: 60) + 60 == 535)
        // The widest line starts where the block does.
        #expect(layout.titleLeft(width: 100) == 435)
    }

    /// The same block either way: one is the mirror image of the other around the centre.
    @Test func bothWaysCoverTheSameGround() {
        let leftToRight = layout(isRightToLeft: false)
        let rightToLeft = layout(isRightToLeft: true)
        #expect(leftToRight.markCentre - 500 == 500 - rightToLeft.markCentre)
        #expect(leftToRight.titleEdge - 500 == 500 - rightToLeft.titleEdge)
    }

    @Test func withoutTitlesThereIsStillAColumnOfMarks() {
        let layout = ChecklistLayout(titleWidths: [], markWidth: 20, gap: 10, centre: 100, isRightToLeft: false,
                                     limits: 0...1000)
        #expect(layout.markCentre == 95)
        #expect(layout.titleEdge == 115)
    }

    /// On a strip turned upright the view is 720 wide and the list is centred at 216. A title of
    /// 490, as the longer translations have, would start left of the screen, marks and all.
    @Test(arguments: [false, true])
    func aListTooWideForItsPlaceMovesOverAndStaysOnTheScreen(isRightToLeft: Bool) {
        let centre: CGFloat = isRightToLeft ? 720 - 216 : 216
        let layout = ChecklistLayout(titleWidths: [490], markWidth: 14, gap: 14, centre: centre,
                                     isRightToLeft: isRightToLeft, limits: 22...698)
        let marks = (layout.markCentre - 7)...(layout.markCentre + 7)
        let title = layout.titleLeft(width: 490)...(layout.titleLeft(width: 490) + 490)
        #expect(min(marks.lowerBound, title.lowerBound) >= 22)
        #expect(max(marks.upperBound, title.upperBound) <= 698)
        // It moves no further than it has to: the side it starts from sits on the limit.
        #expect(isRightToLeft ? marks.upperBound == 698 : marks.lowerBound == 22)
    }

    @Test func aListThatFitsIsNotMoved() {
        let wide = ChecklistLayout(titleWidths: [100], markWidth: 20, gap: 10, centre: 500, isRightToLeft: false,
                                   limits: 0...1000)
        let narrow = ChecklistLayout(titleWidths: [100], markWidth: 20, gap: 10, centre: 500, isRightToLeft: false,
                                     limits: 435...565)
        #expect(wide == narrow)
    }

    /// Wider than the screen, the list keeps the side it starts from: the marks stay in sight.
    @Test func aListWiderThanTheScreenKeepsItsMarksInSight() {
        let leftToRight = ChecklistLayout(titleWidths: [900], markWidth: 20, gap: 10, centre: 216,
                                          isRightToLeft: false, limits: 22...698)
        #expect(leftToRight.markCentre == 32)
        let rightToLeft = ChecklistLayout(titleWidths: [900], markWidth: 20, gap: 10, centre: 504,
                                          isRightToLeft: true, limits: 22...698)
        #expect(rightToLeft.markCentre == 688)
    }
}
