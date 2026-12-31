#import "PrivateDisplay.h"
#import <dlfcn.h>

typedef CGError (*CurrentModeCall)(CGDirectDisplayID, int32_t *);
typedef CGError (*ConfigureModeCall)(CGDisplayConfigRef, CGDirectDisplayID, int32_t);

static CurrentModeCall CurrentMode(void) {
    static CurrentModeCall call;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ call = (CurrentModeCall)dlsym(RTLD_DEFAULT, "CGSGetCurrentDisplayMode"); });
    return call;
}

static ConfigureModeCall ConfigureMode(void) {
    static ConfigureModeCall call;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ call = (ConfigureModeCall)dlsym(RTLD_DEFAULT, "CGSConfigureDisplayMode"); });
    return call;
}

BOOL TSCanConfigureDisplayMode(void) {
    return CurrentMode() != NULL && ConfigureMode() != NULL;
}

int32_t TSCurrentDisplayMode(CGDirectDisplayID display) {
    CurrentModeCall call = CurrentMode();
    int32_t mode = -1;
    if (call == NULL || call(display, &mode) != kCGErrorSuccess) return -1;
    return mode;
}

CGError TSConfigureDisplayMode(CGDisplayConfigRef config, CGDirectDisplayID display, int32_t mode) {
    ConfigureModeCall call = ConfigureMode();
    if (call == NULL || mode < 0) return kCGErrorFailure;
    return call(config, display, mode);
}
