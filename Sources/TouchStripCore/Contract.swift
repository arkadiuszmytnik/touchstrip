// Public types shared by every part of TouchStripCore.
// This file is the contract between modules: change it only together with docs/design.md.

import CoreGraphics
import Foundation

/// A point in the unit square. The origin is the top-left corner of the panel
/// in its native (unrotated, landscape) orientation; x grows right, y grows down.
public struct UnitPoint: Equatable, Sendable, Codable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// One decoded report from the touch controller's absolute pointer interface (HID report 0x07).
public struct TouchSample: Equatable, Sendable {
    /// Largest raw X the report descriptor declares. The controller has been seen to send 16384; parsers clamp.
    public static let maxX: UInt16 = 16383
    /// Largest raw Y the report descriptor declares.
    public static let maxY: UInt16 = 9599

    /// True while a finger is on the glass (bit 0 of the button byte).
    public var isDown: Bool
    /// Raw X in device units, already clamped to `0...maxX`.
    public var x: UInt16
    /// Raw Y in device units, already clamped to `0...maxY`.
    public var y: UInt16

    public init(isDown: Bool, x: UInt16, y: UInt16) {
        self.isDown = isDown
        self.x = x
        self.y = y
    }

    /// The sample position as a fraction of the panel.
    public var unitPoint: UnitPoint {
        UnitPoint(x: Double(x) / Double(Self.maxX), y: Double(y) / Double(Self.maxY))
    }
}

/// How the picture is rotated relative to the panel's native landscape orientation.
/// The raw value is the clockwise rotation of the image in degrees.
public enum DisplayRotation: Int, Sendable, Codable, CaseIterable {
    case none = 0
    case clockwise90 = 90
    case half = 180
    case clockwise270 = 270
}

/// Where the target display sits in the global coordinate space.
public struct DisplayGeometry: Equatable, Sendable {
    /// Display bounds in global display coordinates (points, origin at the top-left of the main display,
    /// y grows down). This is what `CGDisplayBounds` returns.
    public var bounds: CGRect
    public var rotation: DisplayRotation

    public init(bounds: CGRect, rotation: DisplayRotation = .none) {
        self.bounds = bounds
        self.rotation = rotation
    }
}

/// Tunable thresholds of the gesture recognizer. Distances are in points of the target display.
public struct GestureConfig: Equatable, Sendable, Codable {
    /// Movement up to this distance from the touch-down point still counts as a stationary touch.
    public var moveThreshold: Double = 14
    /// A finger that strays further than this from its touch-down point before the long press time has
    /// elapsed is no longer holding still, so moving on later scrolls instead of dragging.
    /// About 1 mm on the strip.
    public var holdSlop: Double = 7
    /// A stationary touch held at least this long becomes a long press.
    public var longPressDuration: TimeInterval = 0.45
    /// A stationary touch held this long right clicks at once, while the finger is still down, as
    /// a finger that waits for a menu expects. Until then a long press can still turn into a drag,
    /// which is why this is not shorter: on the strip a finger rested for up to 1.2 s before it
    /// set off to drag.
    public var autoRightClickDuration: TimeInterval = 1.5
    /// Maximum time between the end of one tap and the start of the next for them to chain into a multi-click.
    public var doubleTapInterval: TimeInterval = 0.35
    /// Maximum distance between chained taps.
    public var doubleTapDistance: Double = 40
    /// If a finger-down sample arrives this long after the previous one, the release report was lost:
    /// the gesture in flight is finished and a new touch starts.
    public var staleTouchGap: TimeInterval = 0.25
    /// Lift-off velocity is measured over this trailing window.
    public var velocityWindow: TimeInterval = 0.10

    public init() {}
}

/// What the recognizer asks the host to do. Points are global display coordinates.
public enum GestureAction: Equatable, Sendable {
    /// A primary click. `count` is 1 for a single tap, 2 for the second tap of a double tap, and so on.
    case click(at: CGPoint, count: Int)
    /// A secondary click, produced by a long press that is released without moving, or, while the
    /// finger is still down, by one that has kept still for `autoRightClickDuration`.
    case rightClick(at: CGPoint)

    /// The finger set off before it had held still for the long press time: scrolling begins under `at`.
    case scrollBegan(at: CGPoint)
    /// The finger moved by `delta` points since the previous sample (x right, y down).
    case scrollChanged(delta: CGVector)
    /// The finger lifted. `velocity` is in points per second and is zero if the finger paused first.
    case scrollEnded(velocity: CGVector)

    /// The finger moved after a long press: a drag starts at the original touch point.
    case dragBegan(at: CGPoint)
    case dragMoved(to: CGPoint)
    case dragEnded(at: CGPoint)
}
