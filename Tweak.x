// C:\Users\krasava\.gemini\antigravity\scratch\ProMaxUI\Tweak.x
// ModelSpoofer — спуфит модель под iPhone 15 Pro Max везде
#import <UIKit/UIKit.h>
#import <substrate.h>
#import <sys/utsname.h>
#import <sys/sysctl.h>
#import <string.h>
#import <CoreFoundation/CoreFoundation.h>

// iPhone 15 Pro Max = iPhone16,2
static const char *const kMachine    = "iPhone16,2";
static NSString *const   kMarketName = @"iPhone 15 Pro Max";

// --- sysctlbyname (hw.machine, hw.product) ---
static int (*orig_sctl)(const char *n, void *o, size_t *ol, void *nw, size_t nl);
static int hook_sctl(const char *n, void *o, size_t *ol, void *nw, size_t nl) {
    if (n && (strcmp(n,"hw.machine")==0 || strcmp(n,"hw.product")==0)) {
        size_t l = strlen(kMachine)+1;
        if (ol) {
            if (!o) { *ol=l; return 0; }
            if (*ol>=l) { memcpy(o,kMachine,l); *ol=l; return 0; }
        }
    }
    return orig_sctl(n,o,ol,nw,nl);
}

// --- uname ---
static int (*orig_uname)(struct utsname *u);
static int hook_uname(struct utsname *u) {
    int r = orig_uname(u);
    if (r==0 && u) strlcpy(u->machine, kMachine, sizeof(u->machine));
    return r;
}

// --- MobileGestalt (MGCopyAnswer) для Settings и системы ---
// Перехватываем ключи ProductType и MarketingProductName
typedef CFTypeRef (*MGCopyAnswerFn)(CFStringRef key);
static MGCopyAnswerFn orig_MGCopyAnswer = NULL;
static CFTypeRef hook_MGCopyAnswer(CFStringRef key) {
    if (!key) return orig_MGCopyAnswer(key);
    if (CFStringCompare(key, CFSTR("ProductType"), 0) == kCFCompareEqualTo ||
        CFStringCompare(key, CFSTR("ArtworkDeviceProductDescription"), 0) == kCFCompareEqualTo) {
        return CFStringCreateWithCString(kCFAllocatorDefault, kMachine, kCFStringEncodingUTF8);
    }
    if (CFStringCompare(key, CFSTR("MarketingProductName"), 0) == kCFCompareEqualTo ||
        CFStringCompare(key, CFSTR("marketing-name"), 0) == kCFCompareEqualTo) {
        return (CFTypeRef)CFBridgingRetain(kMarketName);
    }
    return orig_MGCopyAnswer(key);
}

// --- UIDevice (модель в Settings → Основные → Об этом устройстве) ---
%hook UIDevice
- (NSString *)model          { return @"iPhone"; }
- (NSString *)localizedModel { return @"iPhone"; }
%end

%ctor {
    // sysctlbyname и uname — во всех процессах
    MSHookFunction((void*)sysctlbyname, (void*)hook_sctl,  (void**)&orig_sctl);
    MSHookFunction((void*)uname,        (void*)hook_uname, (void**)&orig_uname);

    // MGCopyAnswer — грузим библиотеку и хукаем
    void *mg = dlopen("/usr/lib/libMobileGestalt.dylib", RTLD_NOLOAD | RTLD_NOW);
    if (!mg) mg = dlopen("/usr/lib/libMobileGestalt.dylib", RTLD_NOW);
    if (mg) {
        void *fn = dlsym(mg, "MGCopyAnswer");
        if (fn) MSHookFunction(fn, (void*)hook_MGCopyAnswer, (void**)&orig_MGCopyAnswer);
    }

    %init;
}
