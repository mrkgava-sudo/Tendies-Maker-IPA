//
//  Hotd0gSafe.m
//  Tendies Maker
//

#import "Hotd0gSafe.h"
#import "Hotd0gShim.h"
#import <dlfcn.h>
#import <objc/message.h>

static NSDictionary *HDSafeException(NSException *e) {
    NSString *name = e.name ?: @"exception";
    NSString *reason = e.reason ?: @"";
    return @{ @"ok": @NO, @"error": [NSString stringWithFormat:@"%@: %@", name, reason] };
}

NSDictionary *hd_safe_connect(void) {
    @autoreleasepool {
        @try { return hd_connect(); }
        @catch (NSException *e) { return HDSafeException(e); }
    }
}

NSDictionary *hd_safe_photos_grant(NSString *path) {
    @autoreleasepool {
        @try { return hd_photos_grant(path); }
        @catch (NSException *e) { return HDSafeException(e); }
    }
}

NSDictionary *hd_safe_fid_grant(NSString *path) {
    @autoreleasepool {
        @try { return hd_fid_grant(path); }
        @catch (NSException *e) { return HDSafeException(e); }
    }
}

NSDictionary *hd_safe_status(NSString *path) {
    @autoreleasepool {
        @try { return hd_status(path); }
        @catch (NSException *e) { return HDSafeException(e); }
    }
}

BOOL tm_open_app(NSString *bundleID) {
    @autoreleasepool {
        @try {
            Class ws = NSClassFromString(@"LSApplicationWorkspace");
            if (!ws) {
                dlopen("/System/Library/PrivateFrameworks/MobileCoreServices.framework/MobileCoreServices", RTLD_NOW);
                ws = NSClassFromString(@"LSApplicationWorkspace");
            }
            if (!ws) return NO;
            id workspace = ((id (*)(id, SEL))objc_msgSend)(ws, sel_registerName("defaultWorkspace"));
            if (!workspace) return NO;
            SEL sel = sel_registerName("openApplicationWithBundleID:");
            if (![workspace respondsToSelector:sel]) return NO;
            return ((BOOL (*)(id, SEL, id))objc_msgSend)(workspace, sel, bundleID);
        } @catch (NSException *e) {
            return NO;
        }
    }
}
