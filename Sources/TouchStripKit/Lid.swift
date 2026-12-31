import Foundation
import IOKit
import IOKit.pwr_mgt

/// The lid of the Mac, as the power management of macOS tells it.
public enum Lid: Equatable, Sendable {
    /// A Mac without a lid.
    case none
    case open
    case closed

    /// The entry of the power management that tells the lid: true while it is closed. A Mac
    /// without a lid is taken to have no such entry, which is not checked on one.
    static let entry = "AppleClamshellState"

    /// From what that entry holds, nil where there is none.
    init(entry: Bool?) {
        switch entry {
        case nil: self = .none
        case false?: self = .open
        case true?: self = .closed
        }
    }

    /// What macOS says now.
    public static func read() -> Lid {
        let root = PowerManagement.root()
        guard root != 0 else { return .none }
        defer { IOObjectRelease(root) }
        let value = IORegistryEntryCreateCFProperty(root, entry as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue()
        return Lid(entry: value as? Bool)
    }
}

/// Tells when the lid is opened or closed. Must be used from the main thread.
public final class LidObserver {
    /// `kIOPMMessageClamshellStateChange` of IOPM.h, a macro that Swift does not see. It is sent
    /// when the lid moves, and also when macOS changes its mind on whether closing it sleeps.
    static let lidMessage: UInt32 = 0xE003_4100

    /// Called on the main queue.
    public var onChange: (() -> Void)?

    private var port: IONotificationPortRef?
    private var notifier: io_object_t = 0

    public init() {}

    deinit {
        // The registered callback holds an unretained pointer to this object.
        stop()
    }

    /// False where macOS has no power management to ask or refuses the request.
    @discardableResult
    public func start() -> Bool {
        guard port == nil else { return true }
        let root = PowerManagement.root()
        guard root != 0 else { return false }
        defer { IOObjectRelease(root) }
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return false }
        IONotificationPortSetDispatchQueue(port, DispatchQueue.main)
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard IOServiceAddInterestNotification(port, root, kIOGeneralInterest, Self.received, context,
                                               &notifier) == KERN_SUCCESS else {
            IONotificationPortDestroy(port)
            return false
        }
        self.port = port
        return true
    }

    public func stop() {
        guard let port else { return }
        IOObjectRelease(notifier)
        notifier = 0
        IONotificationPortDestroy(port)
        self.port = nil
    }

    private static let received: IOServiceInterestCallback = { context, _, message, _ in
        guard message == lidMessage, let context else { return }
        Unmanaged<LidObserver>.fromOpaque(context).takeUnretainedValue().onChange?()
    }
}

/// The power management of macOS.
enum PowerManagement {
    /// Its entry in the registry, to be released by the caller. Zero where there is none.
    static func root() -> io_service_t {
        IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    }

    /// Puts the Mac to sleep, as the Sleep item of the Apple menu does. False where macOS refuses.
    static func sleep() -> Bool {
        let connection = IOPMFindPowerManagement(mach_port_t(MACH_PORT_NULL))
        guard connection != 0 else { return false }
        defer { IOServiceClose(connection) }
        return IOPMSleepSystem(connection) == kIOReturnSuccess
    }
}
