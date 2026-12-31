import Foundation
import IOKit

/// The I2C channel to one external display, through which DDC/CI messages travel.
///
/// It moves raw bytes and knows nothing about what they mean. It does no locking: its owner must use
/// it from one serial queue. It stays bound to the connection it was opened on, so once the display
/// has been unplugged the transfers fail and the owner has to open a new channel.
///
/// Apple Silicon offers no public API for this, so it relies on the private `IOAVService` functions of
/// IOKit. Private functions can disappear with any system update. They are therefore looked up at run
/// time: linking against them would keep the whole app, touch included, from launching on a system
/// that lacks one, while a failed lookup only leaves this channel unavailable.
public final class DisplayChannel {
    private let functions: AVServiceFunctions
    private let service: CFTypeRef

    /// Nil when no display with these EDID identifiers is attached, or when the system no longer offers
    /// the functions this relies on.
    public init?(vendorID: UInt32 = Hardware.displayVendorID, productID: UInt32 = Hardware.displayModelID) {
        guard let functions = AVServiceFunctions.system,
              let controller = Self.controllerName(vendorID: vendorID, productID: productID),
              let service = Self.externalService(of: controller, using: functions)
        else { return nil }
        self.functions = functions
        self.service = service
    }

    /// Sends `bytes` to the I2C device at the 7-bit address `chip`, with `address` as the data address.
    /// True when the transfer succeeded, which does not tell whether the display acted on it.
    public func write(_ bytes: [UInt8], chip: UInt8, address: UInt8) -> Bool {
        guard !bytes.isEmpty else { return false }
        var buffer = bytes
        let result = buffer.withUnsafeMutableBytes {
            functions.write(service, UInt32(chip), UInt32(address), $0.baseAddress!, UInt32($0.count))
        }
        return result == kIOReturnSuccess
    }

    /// Reads `count` bytes from the I2C device at the 7-bit address `chip`, starting at `address`.
    /// Nil when the transfer failed. The content is not checked.
    public func read(count: Int, chip: UInt8, address: UInt8) -> [UInt8]? {
        guard count > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: count)
        let result = buffer.withUnsafeMutableBytes {
            functions.read(service, UInt32(chip), UInt32(address), $0.baseAddress!, UInt32($0.count))
        }
        return result == kIOReturnSuccess ? buffer : nil
    }

    // MARK: - Finding the display

    // The EDID identifiers and the I2C service sit in different branches of the registry. What links
    // them is the display controller: the framebuffer that knows the identifiers is its child (say of
    // `dispext0`), and the service proxy hangs below an entry named after it (`dispext0:...`).

    /// The name of the display controller that drives the display with these identifiers.
    private static func controllerName(vendorID: UInt32, productID: UInt32) -> String? {
        firstResult(amongServicesOfClass: "IOMobileFramebufferShim") { framebuffer in
            let attributes = property("DisplayAttributes", of: framebuffer) as? [String: Any]
            let product = attributes?["ProductAttributes"] as? [String: Any]
            guard product?["LegacyManufacturerID"] as? Int == Int(vendorID),
                  product?["ProductID"] as? Int == Int(productID)
            else { return nil }
            return parentName(of: framebuffer)
        }
    }

    /// The I2C service of the external display on that controller. There is deliberately no fallback
    /// to another external display: it would change the brightness of the wrong monitor.
    private static func externalService(of controller: String, using functions: AVServiceFunctions) -> CFTypeRef? {
        firstResult(amongServicesOfClass: "DCPAVServiceProxy") { proxy in
            guard property("Location", of: proxy) as? String == "External",
                  parentName(of: proxy)?.hasPrefix(controller + ":") == true
            else { return nil }
            return functions.create(kCFAllocatorDefault, proxy)?.takeRetainedValue()
        }
    }

    // MARK: - IORegistry

    /// The first non-nil result of `transform` over the services of a class. The entry passed to
    /// `transform` is valid only during the call.
    private static func firstResult<Result>(
        amongServicesOfClass className: String,
        _ transform: (io_service_t) -> Result?
    ) -> Result? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(className), &iterator) == KERN_SUCCESS
        else { return nil }
        defer { IOObjectRelease(iterator) }

        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            if let result = transform(service) { return result }
        }
        return nil
    }

    private static func property(_ key: String, of entry: io_registry_entry_t) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    private static func parentName(of entry: io_registry_entry_t) -> String? {
        var parent: io_registry_entry_t = 0
        guard IORegistryEntryGetParentEntry(entry, kIOServicePlane, &parent) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(parent) }

        var name = [CChar](repeating: 0, count: MemoryLayout<io_name_t>.size)
        guard IORegistryEntryGetName(parent, &name) == KERN_SUCCESS else { return nil }
        return String(cString: name)
    }
}

/// The private IOKit functions behind `DisplayChannel`.
private struct AVServiceFunctions {
    typealias Create = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    /// Service, chip address, offset or data address, buffer, buffer size. Reading and writing share it.
    typealias Transfer = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn

    let create: Create
    let read: Transfer
    let write: Transfer

    /// Nil when IOKit lacks any of the three.
    static let system: AVServiceFunctions? = {
        // Never closed: the function pointers have to stay valid for the life of the process.
        guard let iokit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY),
              let create = dlsym(iokit, "IOAVServiceCreateWithService"),
              let read = dlsym(iokit, "IOAVServiceReadI2C"),
              let write = dlsym(iokit, "IOAVServiceWriteI2C")
        else { return nil }
        return AVServiceFunctions(
            create: unsafeBitCast(create, to: Create.self),
            read: unsafeBitCast(read, to: Transfer.self),
            write: unsafeBitCast(write, to: Transfer.self)
        )
    }()
}
