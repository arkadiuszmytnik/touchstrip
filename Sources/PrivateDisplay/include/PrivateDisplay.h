#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// A display that exists only in software, for as long as this object does.
///
/// Made with the CGVirtualDisplay classes of CoreGraphics, which have no public header. They are
/// looked up by name when a display is asked for: where one of them is missing, or does not
/// answer a message this file sends, no display is made and nothing fails to link or launch.
/// This is Objective-C because Swift cannot catch the exception such a class may raise.
@interface TSVirtualDisplay : NSObject

/// Whether this macOS has the classes and they answer what is asked of them here.
@property (class, nonatomic, readonly) BOOL isAvailable;

/// Makes a display with one mode of `sizeInPoints`, drawn at twice that size in pixels.
///
/// Call it on the main thread. Nil where macOS does not offer such displays or refuses this
/// one. A display that shares vendor, product and serial number with a live one is refused.
+ (nullable instancetype)displayNamed:(NSString *)name
                             vendorID:(uint32_t)vendorID
                            productID:(uint32_t)productID
                         serialNumber:(uint32_t)serialNumber
                    sizeInMillimeters:(CGSize)sizeInMillimeters
                         sizeInPoints:(CGSize)sizeInPoints
                          refreshRate:(double)refreshRate;

- (instancetype)init NS_UNAVAILABLE;

@property (nonatomic, readonly) CGDirectDisplayID displayID;

@end

// The modes of a display as macOS numbers them, among them those `CGDisplayCopyAllDisplayModes`
// leaves out. The two calls behind this have no public header either and are looked up by name.

/// Whether this macOS has both calls.
FOUNDATION_EXPORT BOOL TSCanConfigureDisplayMode(void);

/// The number of the mode a display is in, -1 where it cannot be told.
FOUNDATION_EXPORT int32_t TSCurrentDisplayMode(CGDirectDisplayID display);

/// Adds to a display configuration that a display goes to the mode with that number.
FOUNDATION_EXPORT CGError TSConfigureDisplayMode(CGDisplayConfigRef config, CGDirectDisplayID display,
                                                 int32_t mode);

NS_ASSUME_NONNULL_END
