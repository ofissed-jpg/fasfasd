// C:\Users\krasava\.gemini\antigravity\scratch\ProMaxUI\Tweak.x
// ModelSpoofer — iPhone 15 Pro Max + iOS 17.4.1 system-wide
#import <UIKit/UIKit.h>
#import <substrate.h>
#import <sys/utsname.h>
#import <sys/sysctl.h>
#import <string.h>
#import <dlfcn.h>
#import <CoreFoundation/CoreFoundation.h>

// =========== НАСТРОЙКИ ===========
static const char *const kMachine      = "iPhone16,2";       // iPhone 15 Pro Max
static NSString *const   kMarketName   = @"iPhone 15 Pro Max";
static NSString *const   kModelNum     = @"MQAM3";           // iPhone 15 Pro Max номер модели
static NSString *const   kFakeIOSVer   = @"17.4.1";
static const char *const kFakeKernVer  = "Darwin Kernel Version 23.4.0";
// =================================

// --- sysctlbyname ---
static int (*orig_sctl)(const char *n, void *o, size_t *ol, void *nw, size_t nl);
static int hook_sctl(const char *n, void *o, size_t *ol, void *nw, size_t nl) {
    if (n) {
        if (strcmp(n,"hw.machine")==0 || strcmp(n,"hw.product")==0) {
            size_t l = strlen(kMachine)+1;
            if (ol) { if (!o){*ol=l;return 0;} if(*ol>=l){memcpy(o,kMachine,l);*ol=l;return 0;} }
        }
        if (strcmp(n,"kern.version")==0) {
            size_t l = strlen(kFakeKernVer)+1;
            if (ol) { if (!o){*ol=l;return 0;} if(*ol>=l){memcpy(o,kFakeKernVer,l);*ol=l;return 0;} }
        }
    }
    return orig_sctl(n,o,ol,nw,nl);
}

// --- uname ---
static int (*orig_uname)(struct utsname *u);
static int hook_uname(struct utsname *u) {
    int r = orig_uname(u);
    if (r==0 && u) {
        strlcpy(u->machine, kMachine, sizeof(u->machine));
        strlcpy(u->release, "23.4.0", sizeof(u->release));
        strlcpy(u->version, kFakeKernVer, sizeof(u->version));
    }
    return r;
}

// --- MobileGestalt (MGCopyAnswer) ---
typedef CFTypeRef (*MGFn)(CFStringRef);
static MGFn orig_MG = NULL;
static CFTypeRef hook_MG(CFStringRef key) {
    if (!key) return orig_MG(key);
    // Модель
    if (CFStringCompare(key, CFSTR("ProductType"), 0) == kCFCompareEqualTo ||
        CFStringCompare(key, CFSTR("ArtworkDeviceProductDescription"), 0) == kCFCompareEqualTo)
        return CFStringCreateWithCString(kCFAllocatorDefault, kMachine, kCFStringEncodingUTF8);
    // Маркетинговое название (Название модели в Настройках)
    if (CFStringCompare(key, CFSTR("MarketingProductName"), 0) == kCFCompareEqualTo ||
        CFStringCompare(key, CFSTR("marketing-name"), 0) == kCFCompareEqualTo ||
        CFStringCompare(key, CFSTR("DeviceName"), 0) == kCFCompareEqualTo)
        return (CFTypeRef)CFBridgingRetain(kMarketName);
    // Номер модели
    if (CFStringCompare(key, CFSTR("RegionalBehaviorNFC"), 0) != kCFCompareEqualTo &&
        CFStringCompare(key, CFSTR("PartitionType"), 0) == kCFCompareEqualTo)
        return (CFTypeRef)CFBridgingRetain(kModelNum);
    // Версия iOS через MG
    if (CFStringCompare(key, CFSTR("ProductVersion"), 0) == kCFCompareEqualTo)
        return (CFTypeRef)CFBridgingRetain(kFakeIOSVer);
    return orig_MG(key);
}

// --- UIDevice (для приложений) ---
%hook UIDevice
- (NSString *)systemVersion { return kFakeIOSVer; }
- (NSString *)systemName    { return @"iOS"; }
- (NSString *)model         { return @"iPhone"; }
- (NSString *)localizedModel{ return @"iPhone"; }
%end

// --- NSProcessInfo (для приложений которые используют его) ---
%hook NSProcessInfo
- (NSString *)operatingSystemVersionString {
    return [NSString stringWithFormat:@"Version %@ (Build 21E237)", kFakeIOSVer];
}
- (NSOperatingSystemVersion)operatingSystemVersion {
    NSOperatingSystemVersion v; v.majorVersion=17; v.minorVersion=4; v.patchVersion=1;
    return v;
}
%end

%ctor {
    MSHookFunction((void*)sysctlbyname, (void*)hook_sctl,  (void**)&orig_sctl);
    MSHookFunction((void*)uname,        (void*)hook_uname, (void**)&orig_uname);
    void *mg = dlopen("/usr/lib/libMobileGestalt.dylib", RTLD_NOLOAD | RTLD_NOW);
    if (!mg) mg = dlopen("/usr/lib/libMobileGestalt.dylib", RTLD_NOW);
    if (mg) {
        void *fn = dlsym(mg, "MGCopyAnswer");
        if (fn) MSHookFunction(fn, (void*)hook_MG, (void**)&orig_MG);
    }
    %init;
}
