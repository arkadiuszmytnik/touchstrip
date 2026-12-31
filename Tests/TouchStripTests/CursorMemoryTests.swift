import CoreGraphics
import Testing
@testable import TouchStripKit

@Suite struct CursorMemoryTests {
    private let start = CGPoint(x: 10, y: 10)
    private let elsewhere = CGPoint(x: 500, y: 40)
    private let touch = CGPoint(x: -100, y: 300)

    private func interaction() -> CursorMemory {
        var memory = CursorMemory()
        memory.remember(start)
        memory.place(at: touch)
        return memory
    }

    @Test func returnsToWhereTheInteractionBegan() {
        var memory = interaction()
        memory.remember(touch)
        #expect(memory.finish(current: CGPoint(x: touch.x + 2, y: touch.y)) == start)
        #expect(memory.finish(current: touch) == nil)
    }

    @Test func leavesACursorTheUserHasMoved() {
        var memory = interaction()
        #expect(memory.userMovedPointer(current: elsewhere))
        #expect(memory.finish(current: elsewhere) == nil)
    }

    @Test func aNewGestureReturnsToWhereTheUserMovedInBetween() {
        var memory = interaction()
        memory.beginGesture(current: elsewhere)
        memory.remember(elsewhere)
        memory.place(at: touch)
        #expect(memory.finish(current: touch) == elsewhere)
    }

    @Test func aNewGestureKeepsTheSavedPositionOfAnUntouchedCursor() {
        var memory = interaction()
        memory.beginGesture(current: touch)
        #expect(memory.finish(current: touch) == start)
    }
}
