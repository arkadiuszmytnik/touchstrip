#import "PrivateDisplay.h"

// What the private classes are sent, declared so that the messages compile. No class is named
// here: naming one would make the app refuse to launch on a macOS that has dropped it.

@protocol TSDescriptor <NSObject>
@property (nonatomic, copy) NSString *name;
@property (nonatomic) uint32_t vendorID;
@property (nonatomic) uint32_t productID;
@property (nonatomic) uint32_t serialNum;
@property (nonatomic) CGSize sizeInMillimeters;
@property (nonatomic) uint32_t maxPixelsWide;
@property (nonatomic) uint32_t maxPixelsHigh;
@property (nonatomic) CGPoint redPrimary;
@property (nonatomic) CGPoint greenPrimary;
@property (nonatomic) CGPoint bluePrimary;
@property (nonatomic) CGPoint whitePoint;
@property (nonatomic, strong) dispatch_queue_t queue;
@end

@protocol TSMode <NSObject>
- (instancetype)initWithWidth:(uint32_t)width height:(uint32_t)height refreshRate:(double)refreshRate;
@end

@protocol TSSettings <NSObject>
@property (nonatomic, strong) NSArray *modes;
@property (nonatomic) uint32_t hiDPI;
@end

@protocol TSDisplay <NSObject>
- (instancetype)initWithDescriptor:(id)descriptor;
- (BOOL)applySettings:(id)settings;
@property (nonatomic, readonly) CGDirectDisplayID displayID;
@end

static Class DescriptorClass(void) { return NSClassFromString(@"CGVirtualDisplayDescriptor"); }
static Class ModeClass(void) { return NSClassFromString(@"CGVirtualDisplayMode"); }
static Class SettingsClass(void) { return NSClassFromString(@"CGVirtualDisplaySettings"); }
static Class DisplayClass(void) { return NSClassFromString(@"CGVirtualDisplay"); }

static BOOL Answers(Class class, NSArray<NSString *> *selectors) {
    if (class == Nil) return NO;
    for (NSString *selector in selectors) {
        if (![class instancesRespondToSelector:NSSelectorFromString(selector)]) return NO;
    }
    return YES;
}

@implementation TSVirtualDisplay {
    // The display is there for as long as this object is.
    id<TSDisplay> _display;
}

+ (BOOL)isAvailable {
    static BOOL isAvailable;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        isAvailable =
            Answers(DescriptorClass(), @[@"setName:", @"setVendorID:", @"setProductID:", @"setSerialNum:",
                                         @"setSizeInMillimeters:", @"setMaxPixelsWide:", @"setMaxPixelsHigh:",
                                         @"setRedPrimary:", @"setGreenPrimary:", @"setBluePrimary:",
                                         @"setWhitePoint:", @"setQueue:"])
            && Answers(ModeClass(), @[@"initWithWidth:height:refreshRate:"])
            && Answers(SettingsClass(), @[@"setModes:", @"setHiDPI:"])
            && Answers(DisplayClass(), @[@"initWithDescriptor:", @"applySettings:", @"displayID"]);
    });
    return isAvailable;
}

+ (nullable instancetype)displayNamed:(NSString *)name
                             vendorID:(uint32_t)vendorID
                            productID:(uint32_t)productID
                         serialNumber:(uint32_t)serialNumber
                    sizeInMillimeters:(CGSize)sizeInMillimeters
                         sizeInPoints:(CGSize)sizeInPoints
                          refreshRate:(double)refreshRate {
    if (!self.isAvailable) return nil;
    uint32_t width = (uint32_t)sizeInPoints.width;
    uint32_t height = (uint32_t)sizeInPoints.height;
    if (width == 0 || height == 0) return nil;

    // Declared out here: what is declared inside the @try is not released when an exception
    // leaves it, and a display left behind that way would stay until the app quits.
    id<TSDisplay> display = nil;
    @try {
        id<TSDescriptor> descriptor = [[DescriptorClass() alloc] init];
        descriptor.name = name;
        // Without a vendor macOS makes no display.
        descriptor.vendorID = vendorID;
        descriptor.productID = productID;
        descriptor.serialNum = serialNumber;
        descriptor.sizeInMillimeters = sizeInMillimeters;
        // With double density the modes are given in points and drawn at twice the size.
        descriptor.maxPixelsWide = width * 2;
        descriptor.maxPixelsHigh = height * 2;
        // sRGB with a D65 white point. Some versions of macOS make no display without them.
        descriptor.redPrimary = CGPointMake(0.64, 0.33);
        descriptor.greenPrimary = CGPointMake(0.30, 0.60);
        descriptor.bluePrimary = CGPointMake(0.15, 0.06);
        descriptor.whitePoint = CGPointMake(0.3127, 0.3290);
        descriptor.queue = dispatch_get_main_queue();

        display = [[DisplayClass() alloc] initWithDescriptor:descriptor];
        if (display == nil) return nil;

        id<TSSettings> settings = [[SettingsClass() alloc] init];
        settings.hiDPI = 1;
        id<TSMode> mode = [[ModeClass() alloc] initWithWidth:width height:height refreshRate:refreshRate];
        if (mode == nil) return nil;
        settings.modes = @[mode];
        if (![display applySettings:settings]) return nil;
        if (display.displayID == kCGNullDirectDisplay) return nil;

        TSVirtualDisplay *made = [[self alloc] initWithDisplay:display];
        return made;
    } @catch (NSException *exception) {
        return nil;
    }
}

- (instancetype)initWithDisplay:(id<TSDisplay>)display {
    self = [super init];
    if (self) {
        _display = display;
    }
    return self;
}

- (CGDirectDisplayID)displayID {
    return _display.displayID;
}

@end
