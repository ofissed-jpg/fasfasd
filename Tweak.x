// ModelSpoofer — iPhone 17 Pro Max + iOS 19.1 system-wide (v1.0.3)
#import <UIKit/UIKit.h>
#import <substrate.h>
#import <sys/utsname.h>
#import <sys/sysctl.h>
#import <string.h>
#import <dlfcn.h>
#import <CoreFoundation/CoreFoundation.h>

// =========== НАСТРОЙКИ ===========
static const char *const kMachine      = "iPhone18,2";       // iPhone 17 Pro Max
static NSString *const   kMarketName   = @"iPhone 17 Pro Max";
static NSString *const   kModelNum     = @"MQAM3";
static NSString *const   kFakeIOSVer   = @"19.1";
static const char *const kFakeKernVer  = "Darwin Kernel Version 25.1.0";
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
    // ProductType — идентификатор железа (iPhone18,2)
    if (CFStringCompare(key, CFSTR("ProductType"), 0) == kCFCompareEqualTo)
        return CFStringCreateWithCString(kCFAllocatorDefault, kMachine, kCFStringEncodingUTF8);
    // Маркетинговое название — ЭТО показывает Settings в "Название модели"
    // ArtworkDeviceProductDescription — ключ который читает Settings.app
    if (CFStringCompare(key, CFSTR("ArtworkDeviceProductDescription"), 0) == kCFCompareEqualTo ||
        CFStringCompare(key, CFSTR("MarketingProductName"), 0) == kCFCompareEqualTo ||
        CFStringCompare(key, CFSTR("marketing-name"), 0) == kCFCompareEqualTo ||
        CFStringCompare(key, CFSTR("DeviceClass"), 0) == kCFCompareEqualTo ||
        CFStringCompare(key, CFSTR("DeviceName"), 0) == kCFCompareEqualTo)
        return (CFTypeRef)CFBridgingRetain(kMarketName);
    // Номер модели
    if (CFStringCompare(key, CFSTR("PartitionType"), 0) == kCFCompareEqualTo)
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
    return [NSString stringWithFormat:@"Version %@ (Build 23A344)", kFakeIOSVer];
}
- (NSOperatingSystemVersion)operatingSystemVersion {
    NSOperatingSystemVersion v; v.majorVersion=19; v.minorVersion=1; v.patchVersion=0;
    return v;
}
%end

%ctor {
    // Не грузимся в системные процессы — клавиатура, демоны
    NSString *proc = [NSProcessInfo processInfo].processName;
    NSArray *skip = @[@"kbd", @"backboardd", @"assertiond",
                      @"nsurlsessiond", @"sharingd", @"SpringBoard",
                      @"itunesstored", @"mobileassetd", @"configd"];
    for (NSString *name in skip) {
        if ([proc isEqualToString:name]) return;
    }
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
