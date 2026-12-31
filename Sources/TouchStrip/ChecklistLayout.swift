import CoreGraphics

/// Where the checklist of the test screen goes: a column of marks beside a column of titles, as
/// wide together as the widest line and centred on a point, or as near to it as the screen allows.
///
/// The widths are measured ones. A count of characters says nothing about the width of a line of
/// Chinese, Hindi or Arabic. The marks come first the way the language is written: on the left,
/// or on the right where writing runs from right to left, and the titles start beside them.
struct ChecklistLayout: Equatable {
    /// The middle of the column of marks.
    let markCentre: CGFloat
    /// The edge all titles start from: their left edge, or their right one from right to left.
    let titleEdge: CGFloat
    let isRightToLeft: Bool

    /// - Parameter limits: The left and right edge the list has to stay between. On a strip
    ///   turned upright the longest titles are wider than the place meant for them, and the list
    ///   moves over rather than lose its marks off the edge. Wider than the limits, it keeps the
    ///   side it starts from.
    init(titleWidths: [CGFloat], markWidth: CGFloat, gap: CGFloat, centre: CGFloat, isRightToLeft: Bool,
         limits: ClosedRange<CGFloat>) {
        let width = markWidth + gap + (titleWidths.max() ?? 0)
        // Towards the end of a line: to the right, or to the left from right to left.
        let onward: CGFloat = isRightToLeft ? -1 : 1
        var start = centre - onward * width / 2
        if isRightToLeft {
            start = min(max(start, limits.lowerBound + width), limits.upperBound)
        } else {
            start = max(min(start, limits.upperBound - width), limits.lowerBound)
        }
        markCentre = start + onward * markWidth / 2
        titleEdge = start + onward * (markWidth + gap)
        self.isRightToLeft = isRightToLeft
    }

    /// The left edge of a title that is `width` wide.
    func titleLeft(width: CGFloat) -> CGFloat {
        isRightToLeft ? titleEdge - width : titleEdge
    }
}
