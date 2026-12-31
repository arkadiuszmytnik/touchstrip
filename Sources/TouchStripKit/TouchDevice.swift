import AppKit
import IOKit.hid

/// Takes exclusive ownership of the touch controller and delivers its raw input reports.
///
/// The device is seized so that macOS stops treating it as an ordinary absolute mouse.
/// The controller exposes several HID interfaces, but only the mouse interface ever sends reports,
/// so it alone decides `state`. A failure to open a silent interface, for instance because another
/// tool has seized it, must not reopen everything and interrupt gestures although touch works.
/// All callbacks arrive on the main run loop, and all methods must be called on the main thread.
public final class TouchDevice {
    private static let retryInterval: TimeInterval = 2
    private static let seizeOptions = IOOptionBits(kIOHIDOptionsTypeSeizeDevice)

    private let vendorID: Int
    private let productID: Int

    /// Called for every input report of every matched interface. The first byte is the report ID.
    /// The buffer belongs to IOKit and is only valid for the duration of the call.
    /// The time is when the report was received, in monotonic seconds.
    public var onReport: ((UnsafeBufferPointer<UInt8>, TimeInterval) -> Void)?
    /// Called whenever `state` changes. A live connection that is closed and reopened passes through
    /// `.disconnected`, because reports were interrupted and a release may have been lost.
    public var onStateChange: ((TouchDeviceState) -> Void)?
    public private(set) var state: TouchDeviceState = .disconnected {
        didSet {
            if state != oldValue { onStateChange?(state) }
        }
    }

    private var manager: IOHIDManager?
    /// The attached mouse interfaces, each with the result of opening it.
    private var pointers: [IOHIDDevice: IOReturn] = [:]
    private var retryTimer: Timer?
    private var wakeObserver: NSObjectProtocol?

    public init(vendorID: Int = Hardware.touchVendorID, productID: Int = Hardware.touchProductID) {
        self.vendorID = vendorID
        self.productID = productID
    }

    deinit {
        // The callbacks hold an unretained pointer to this object, so the manager must go first.
        removeWakeObserver()
        closeManager()
    }

    /// Begins watching for the controller and seizes it as soon as it is present.
    public func start() {
        guard wakeObserver == nil else { return }
        // A seize does not reliably survive sleep, so it is taken again after every wake.
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.openManager()
        }
        openManager()
    }

    /// Releases the controller so that macOS handles it again.
    public func stop() {
        removeWakeObserver()
        closeManager()
        state = .disconnected
    }

    private func removeWakeObserver() {
        guard let wakeObserver else { return }
        NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        self.wakeObserver = nil
    }

    /// Replaces any existing manager with a fresh one, so there is never more than one alive.
    private func openManager() {
        if manager != nil {
            closeManager()
            state = .disconnected
        }

        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matching = [kIOHIDVendorIDKey: vendorID, kIOHIDProductIDKey: productID]
        IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)

        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, _, _, device in
            guard let context else { return }
            Unmanaged<TouchDevice>.fromOpaque(context).takeUnretainedValue().deviceMatched(device)
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, device in
            guard let context else { return }
            Unmanaged<TouchDevice>.fromOpaque(context).takeUnretainedValue().deviceRemoved(device)
        }, context)
        IOHIDManagerRegisterInputReportWithTimeStampCallback(manager, { context, result, _, _, _, report, length, timeStamp in
            guard let context, result == kIOReturnSuccess, length > 0 else { return }
            let touchDevice = Unmanaged<TouchDevice>.fromOpaque(context).takeUnretainedValue()
            touchDevice.onReport?(UnsafeBufferPointer(start: report, count: length),
                                  TouchDevice.seconds(fromHIDTimeStamp: timeStamp))
        }, context)

        // Common modes keep touch working while a menu is being tracked.
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        // The overall result also reflects the silent interfaces, so the pointer is asked by itself.
        _ = IOHIDManagerOpen(manager, Self.seizeOptions)
        self.manager = manager
        let present = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> ?? []
        present.forEach(openIfPointer)
        updateState()
    }

    private static let secondsPerTick: Double = {
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        return Double(timebase.numer) / Double(timebase.denom) / 1_000_000_000
    }()

    /// Converts the time a report was received, in mach absolute time units, to seconds.
    ///
    /// The time of reception is used rather than the time the callback runs. When the main thread
    /// is busy for a moment, the queued reports are delivered in a burst, and stamping them on
    /// delivery would turn a slow movement into a fast flick and a long press into a tap.
    private static func seconds(fromHIDTimeStamp timeStamp: UInt64) -> TimeInterval {
        // Zero means that no time was supplied, so the time of delivery has to do.
        timeStamp == 0 ? ProcessInfo.processInfo.systemUptime : Double(timeStamp) * secondsPerTick
    }

    private func closeManager() {
        retryTimer?.invalidate()
        retryTimer = nil
        guard let manager else { return }
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        self.manager = nil
        pointers = [:]
    }

    private func deviceMatched(_ device: IOHIDDevice) {
        openIfPointer(device)
        updateState()
    }

    private func deviceRemoved(_ device: IOHIDDevice) {
        pointers[device] = nil
        updateState()
    }

    /// Opens `device` if it is a mouse interface and records how that went.
    ///
    /// The manager opens its devices itself but does not report the outcome for each one. Opening
    /// again is harmless when that worked and yields the error code when it did not. A device that
    /// was present when the manager was opened is also announced by the matching callback, so a
    /// recorded one is skipped: a second refused attempt would request the permission again.
    private func openIfPointer(_ device: IOHIDDevice) {
        guard pointers[device] == nil,
              IOHIDDeviceConformsTo(device, UInt32(kHIDPage_GenericDesktop), UInt32(kHIDUsage_GD_Mouse))
        else { return }
        pointers[device] = IOHIDDeviceOpen(device, Self.seizeOptions)
    }

    /// Derives `state` from the attached mouse interfaces, and arms or disarms the retry.
    /// `state` is assigned last because its observer may call back into this object.
    private func updateState() {
        let failure = pointers.values.first { $0 != kIOReturnSuccess }
        // `kIOReturnNotPermitted` means that Input Monitoring is missing. Retrying cannot succeed
        // and each attempt makes another permission request, so the host restarts the device when
        // the permission arrives.
        if let failure, failure != kIOReturnNotPermitted {
            scheduleRetry()
        } else {
            retryTimer?.invalidate()
            retryTimer = nil
        }

        if pointers.isEmpty {
            state = .disconnected
        } else if let failure {
            state = .failed(failure)
        } else {
            state = .seized
        }
    }

    private func scheduleRetry() {
        guard retryTimer == nil else { return }
        let timer = Timer(timeInterval: Self.retryInterval, repeats: false) { [weak self] _ in
            self?.openManager()
        }
        RunLoop.main.add(timer, forMode: .common)
        retryTimer = timer
    }
}
