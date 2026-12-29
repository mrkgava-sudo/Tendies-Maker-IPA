//
//  Hotd0gSafe.m
//  Tendies Maker
//

#import "Hotd0gSafe.h"
#import "Hotd0gShim.h"
#import <dlfcn.h>
#import <objc/message.h>
#import <execinfo.h>
#import <signal.h>
#import <fcntl.h>
#import <unistd.h>
#import <string.h>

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

// MARK: - Обработчики крашей
//
// Пишут причину падения в Documents/crash.log до того, как процесс умрёт:
// необработанный NSException, фатальный сигнал и адреса стека.
// Всё в обработчике сигнала — только async-signal-safe вызовы (write, backtrace_symbols_fd).

static int gCrashFD = -1;
static volatile sig_atomic_t gCrashBusy = 0;

static void CrashWrite(const char *s) {
    if (gCrashFD < 0 || !s) return;
    size_t len = strlen(s);
    while (len > 0) {
        ssize_t n = write(gCrashFD, s, len);
        if (n <= 0) break;
        s += n;
        len -= (size_t)n;
    }
}

static void CrashWriteInt(int value) {
    if (value < 0) {
        CrashWrite("-");
        value = -value;
    }
    char buf[16];
    int i = (int)sizeof(buf);
    buf[--i] = 0;
    if (value == 0) buf[--i] = '0';
    while (value > 0 && i > 0) {
        buf[--i] = (char)('0' + (value % 10));
        value /= 10;
    }
    CrashWrite(&buf[i]);
}

static void HDSignalHandler(int sig) {
    if (gCrashBusy) {
        signal(sig, SIG_DFL);
        raise(sig);
        return;
    }
    gCrashBusy = 1;
    CrashWrite("\n=== CRASH (signal) ===\n");
    CrashWrite("signal ");
    CrashWriteInt(sig);
    switch (sig) {
        case SIGSEGV: CrashWrite(" SIGSEGV"); break;
        case SIGABRT: CrashWrite(" SIGABRT"); break;
        case SIGBUS:  CrashWrite(" SIGBUS"); break;
        case SIGILL:  CrashWrite(" SIGILL"); break;
        case SIGTRAP: CrashWrite(" SIGTRAP"); break;
        case SIGFPE:  CrashWrite(" SIGFPE"); break;
        case SIGSYS:  CrashWrite(" SIGSYS"); break;
        default: break;
    }
    CrashWrite("\n");
    void *frames[48];
    int n = backtrace(frames, 48);
    if (n > 0) backtrace_symbols_fd(frames, n, gCrashFD);
    CrashWrite("=== END ===\n");
    signal(sig, SIG_DFL);
    raise(sig);
}

static void HDUncaughtExceptionHandler(NSException *e) {
    if (gCrashFD < 0) return;
    CrashWrite("\n=== CRASH (exception) ===\n");
    NSString *text = [NSString stringWithFormat:@"%@: %@\n%@\n",
                      e.name ?: @"exception", e.reason ?: @"",
                      [[e callStackSymbols] componentsJoinedByString:@"\n"] ?: @""];
    CrashWrite(text.UTF8String);
    void *frames[48];
    int n = backtrace(frames, 48);
    if (n > 0) backtrace_symbols_fd(frames, n, gCrashFD);
    CrashWrite("=== END ===\n");
}

void tm_install_crash_handlers(const char *logPath) {
    if (gCrashFD >= 0 || !logPath) return;
    gCrashFD = open(logPath, O_WRONLY | O_CREAT | O_APPEND, 0644);
    if (gCrashFD < 0) return;
    NSSetUncaughtExceptionHandler(&HDUncaughtExceptionHandler);
    int signals[] = { SIGSEGV, SIGABRT, SIGBUS, SIGILL, SIGTRAP, SIGFPE, SIGSYS };
    for (size_t i = 0; i < sizeof(signals) / sizeof(signals[0]); i++) {
        signal(signals[i], HDSignalHandler);
    }
}
