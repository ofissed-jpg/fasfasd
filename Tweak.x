#import <UIKit/UIKit.h>
#import <substrate.h>
#import <sys/utsname.h>
#import <sys/sysctl.h>
#import <string.h>
#import <dlfcn.h>
#import <CoreFoundation/CoreFoundation.h>

// =========== НАСТРОЙКИ ===========
static const char *const kMachine     = "iPhone18,2";       // iPhone 17 Pro Max
static CFStringRef const kMarketName  = CFSTR("iPhone 17 Pro Max");
static CFStringRef const kModelNum    = CFSTR("MQAM3");
static CFStringRef const kFakeIOSVer  = CFSTR("26.0");      // Можешь поменять на 19.1 если нужно
static const char *const kFakeKernVer = "Darwin Kernel Version 25.1.0";
// =================================

// --- sysctlbyname ---
static int (*orig_sctl)(const char *n, void *o, size_t *ol, void *nw, size_t nl);
static int hook_sctl(const char *n, void *o, size_t *ol, void *nw, size_t nl) {
    if (n) {
        if (strcmp(n, "hw.machine") == 0 || strcmp(n, "hw.product") == 0) {
            size_t l = strlen(kMachine) + 1;
            if (ol) {
                if (!o) { *ol = l; return 0; }
                if (*ol >= l) { memcpy(o, kMachine, l); *ol = l; return 0; }
            }
        }
        if (strcmp(n, "kern.version") == 0) {
            size_t l = strlen(kFakeKernVer) + 1;
            if (ol) {
                if (!o) { *ol = l; return 0; }
                if (*ol >= l) { memcpy(o, kFakeKernVer, l); *ol = l; return 0; }
            }
        }
    }
    return orig_sctl(n, o, ol, nw, nl);
}

// --- uname ---
static int (*orig_uname)(struct utsname *u);
static int hook_uname(struct utsname *u) {
    int r = orig_uname(u);
    if (r == 0 && u) {
        strlcpy(u->machine, kMachine, sizeof(u->machine));
        strlcpy(u->release, "25.1.0", sizeof(u->release));
        strlcpy(u->version, kFakeKernVer, sizeof(u->version));
    }
    return r;
}

// --- MobileGestalt (MGCopyAnswer) ---
typedef CFTypeRef (*MGFn)(CFStringRef);
static MGFn orig_MG = NULL;
static CFTypeRef hook_MG(CFStringRef key) {
    if (!key) return orig_MG(key);

    if (CFStringCompare(key, CFSTR("ProductType"), 0) == kCFCompareEqualTo) {
        return CFStringCreateWithCString(kCFAllocatorDefault, kMachine, kCFStringEncodingUTF8);
    }

    // Только маркетинговые ключи (DeviceClass НЕ трогаем, иначе падает клавиатура!)
    if (CFStringCompare(key, CFSTR("ArtworkDeviceProductDescription"), 0) == kCFCompareEqualTo ||
        CFStringCompare(key, CFSTR("MarketingProductName"), 0) == kCFCompareEqualTo ||
        CFStringCompare(key, CFSTR("marketing-name"), 0) == kCFCompareEqualTo) {
        return CFRetain(kMarketName);
    }

    if (CFStringCompare(key, CFSTR("ModelNumber"), 0) == kCFCompareEqualTo) {
        return CFRetain(kModelNum);
    }

    if (CFStringCompare(key, CFSTR("ProductVersion"), 0) == kCFCompareEqualTo) {
        return CFRetain(kFakeIOSVer);
    }

    return orig_MG(key);
}

// --- UIDevice ---
%hook UIDevice
- (NSString *)systemVersion { return (__bridge NSString *)kFakeIOSVer; }
%end

// --- NSProcessInfo ---
%hook NSProcessInfo
- (NSString *)operatingSystemVersionString {
    return [NSString stringWithFormat:@"Version %@ (Build 23A344)", (__bridge NSString *)kFakeIOSVer];
}
- (NSOperatingSystemVersion)operatingSystemVersion {
    NSOperatingSystemVersion v;
    v.majorVersion = 26; // Поменяй на 19, если нужно 19.1
    v.minorVersion = 0;
    v.patchVersion = 0;
    return v;
}
%end

%ctor {
    // Белый список: грузимся ТОЛЬКО в нужные приложения, системные демоны и клавиатура не затрагиваются
    NSString *bundleID = [[NSBundle mainBundle] bundleIdentifier];
    if (!bundleID) return;

    NSArray *allowed = @[
        @"ph.telegra.Telegraph",          // Официальный Telegram
        @"app.swiftgram.Swiftgram",       // Swiftgram (основной)
        @"ru.keepcoder.Telegram",         // Альтернативный Bundle ID TG
        @"com.apple.Preferences"          // Настройки iOS
    ];

    // Разрешаем также любые клоны Swiftgram/Telegram по префиксу
    BOOL isAllowed = [allowed containsObject:bundleID] ||
                     [bundleID containsString:@"swiftgram"] ||
                     [bundleID containsString:@"telegra"];

    if (!isAllowed) return;

    MSHookFunction((void *)sysctlbyname, (void *)hook_sctl, (void **)&orig_sctl);
    MSHookFunction((void *)uname, (void *)hook_uname, (void **)&orig_uname);

    void *mg = dlopen("/usr/lib/libMobileGestalt.dylib", RTLD_NOLOAD | RTLD_NOW);
    if (!mg) mg = dlopen("/usr/lib/libMobileGestalt.dylib", RTLD_NOW);
    if (mg) {
        void *fn = dlsym(mg, "MGCopyAnswer");
        if (fn) MSHookFunction(fn, (void *)hook_MG, (void **)&orig_MG);
    }

    %init;
}
