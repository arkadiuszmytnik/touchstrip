import CoreGraphics
import Foundation

/// Finds the target display and reports when the display arrangement changes.
/// Must be used from the main thread.
public final class DisplayLocator {
    /// A single change produces several callbacks, so notification waits for this much quiet.
    private static let debounceInterval: TimeInterval = 0.3

    private let vendorID: UInt32
    private let modelID: UInt32

    /// Called on the main queue after the display configuration has settled.
    public var onChange: (() -> Void)?

    private var isObserving = false
    private var pendingNotification: DispatchWorkItem?

    public init(vendorID: UInt32 = Hardware.displayVendorID, modelID: UInt32 = Hardware.displayModelID) {
        self.vendorID = vendorID
        self.modelID = modelID
    }

    deinit {
        // The registered callback holds an unretained pointer to this object.
        stopObserving()
    }

    /// The target display, or `nil` if it is not online.
    public func current() -> DisplayInfo? {
        Self.onlineDisplayIDs()
            .first { CGDisplayVendorNumber($0) == vendorID && CGDisplayModelNumber($0) == modelID }
            .map { Self.info(for: $0) }
    }

    /// Every online display, for diagnostics and fallbacks.
    public static func allDisplays() -> [DisplayInfo] {
        onlineDisplayIDs().map { info(for: $0) }
    }

    public func startObserving() {
        guard !isObserving else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        isObserving = CGDisplayRegisterReconfigurationCallback(Self.reconfigured, context) == .success
    }

    public func stopObserving() {
        pendingNotification?.cancel()
        pendingNotification = nil
        guard isObserving else { return }
        CGDisplayRemoveReconfigurationCallback(Self.reconfigured, Unmanaged.passUnretained(self).toOpaque())
        isObserving = false
    }

    private static let reconfigured: CGDisplayReconfigurationCallBack = { _, flags, context in
        // The "begin" call precedes the change, when the new geometry is not readable yet.
        guard let context, !flags.contains(.beginConfigurationFlag) else { return }
        Unmanaged<DisplayLocator>.fromOpaque(context).takeUnretainedValue().scheduleNotification()
    }

    private func scheduleNotification() {
        pendingNotification?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.onChange?()
        }
        pendingNotification = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.debounceInterval, execute: work)
    }

    static func onlineDisplayIDs() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }

    /// The display whose desktop a display shows, given what `CGDisplayMirrorsDisplay` says
    /// about it: itself, or the display it mirrors.
    static func desktop(of id: CGDirectDisplayID, mirrored: CGDirectDisplayID) -> CGDirectDisplayID {
        mirrored == kCGNullDirectDisplay ? id : mirrored
    }

    /// - Parameters:
    ///   - mirrored: What a display mirrors, `kCGNullDirectDisplay` for none.
    ///   - bounds: The bounds of a display. Both are the calls of CoreGraphics unless a test
    ///     says otherwise.
    static func info(for id: CGDirectDisplayID,
                     mirrored: (CGDirectDisplayID) -> CGDirectDisplayID = CGDisplayMirrorsDisplay,
                     bounds: (CGDirectDisplayID) -> CGRect = CGDisplayBounds) -> DisplayInfo {
        let pixelSize = CGDisplayCopyDisplayMode(id).map {
            CGSize(width: $0.pixelWidth, height: $0.pixelHeight)
        }
        // A mirroring display still reports bounds of its own, with the size of its own mode.
        // The picture on it is the desktop of the display it mirrors, which may have another size.
        let desktop = desktop(of: id, mirrored: mirrored(id))
        return DisplayInfo(id: id,
                           desktopID: desktop,
                           bounds: bounds(desktop),
                           rotationDegrees: CGDisplayRotation(id),
                           pixelSize: pixelSize ?? .zero)
    }
}
