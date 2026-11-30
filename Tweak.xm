#import <UIKit/UIKit.h>
#import <substrate.h>
#import <sys/utsname.h>
#import <sys/sysctl.h>
#import <dlfcn.h>
#import <notify.h>
#import <stdio.h>

#define kDomain @"com.mimi.modelspoofer"
#define kNotif  "com.mimi.modelspoofer/reload"

typedef struct { const char *ident; const char *name; } Model;
static const Model kModels[] = {
    {"iPhone12,1","iPhone 11"},{"iPhone12,3","iPhone 11 Pro"},{"iPhone12,5","iPhone 11 Pro Max"},
    {"iPhone12,8","iPhone SE (2nd generation)"},
    {"iPhone13,1","iPhone 12 mini"},{"iPhone13,2","iPhone 12"},{"iPhone13,3","iPhone 12 Pro"},{"iPhone13,4","iPhone 12 Pro Max"},
    {"iPhone14,4","iPhone 13 mini"},{"iPhone14,5","iPhone 13"},{"iPhone14,2","iPhone 13 Pro"},{"iPhone14,3","iPhone 13 Pro Max"},
    {"iPhone14,6","iPhone SE (3rd generation)"},
    {"iPhone14,7","iPhone 14"},{"iPhone14,8","iPhone 14 Plus"},{"iPhone15,2","iPhone 14 Pro"},{"iPhone15,3","iPhone 14 Pro Max"},
    {"iPhone15,4","iPhone 15"},{"iPhone15,5","iPhone 15 Plus"},{"iPhone16,1","iPhone 15 Pro"},{"iPhone16,2","iPhone 15 Pro Max"},
    {"iPhone17,3","iPhone 16"},{"iPhone17,4","iPhone 16 Plus"},{"iPhone17,1","iPhone 16 Pro"},{"iPhone17,2","iPhone 16 Pro Max"},
    {"iPhone17,5","iPhone 16e"},
    {"iPhone18,3","iPhone 17"},{"iPhone18,1","iPhone 17 Pro"},{"iPhone18,2","iPhone 17 Pro Max"},{"iPhone18,4","iPhone Air"},
    {"iPhone19,1","iPhone 18 Pro"},{"iPhone19,2","iPhone 18 Pro Max"},
};
#define kModelCount (sizeof(kModels)/sizeof(kModels[0]))

// Глобалки — простые C-указатели. Старые значения НЕ освобождаем (утечка пару байт),
// поэтому другие потоки никогда не читают освобождённую память.
static volatile BOOL gEnabled = YES;
static BOOL gIsSettings = NO;
static const char * volatile gMachine = NULL;
static const char * volatile gName    = NULL;
static const char * volatile gVersion = NULL;

static NSString *prefString(NSString *key) {
    CFPropertyListRef v = CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)kDomain);
    NSString *s = nil;
    if (v && CFGetTypeID(v) == CFStringGetTypeID()) s = [(__bridge NSString *)v copy];
    if (v) CFRelease(v);
    return s;
}

static void loadPrefs(void) {
    @autoreleasepool {
        CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);

        BOOL en = YES;
        CFPropertyListRef e = CFPreferencesCopyAppValue(CFSTR("enabled"), (__bridge CFStringRef)kDomain);
        if (e) {
            if (CFGetTypeID(e) == CFBooleanGetTypeID()) en = CFBooleanGetValue((CFBooleanRef)e);
            CFRelease(e);
        }

        NSString *model = prefString(@"model") ?: @"iPhone18,2";
        const char *m = strdup(model.UTF8String);
        const char *nm = NULL;
        for (size_t i = 0; i < kModelCount; i++)
            if (!strcmp(kModels[i].ident, m)) { nm = strdup(kModels[i].name); break; }

        NSString *ver = prefString(@"iosVersion");
        const char *vv = (ver.length && ![ver isEqualToString:@"real"]) ? strdup(ver.UTF8String) : NULL;

        gMachine = m; gName = nm; gVersion = vv; gEnabled = en;
    }
}

static int (*orig_sctl)(const char *, void *, size_t *, void *, size_t);
static int hook_sctl(const char *n, void *o, size_t *ol, void *nw, size_t nl) {
    const char *mach = gMachine;
    if (gEnabled && !gIsSettings && n && mach && !strcmp(n, "hw.machine")) {
        size_t l = strlen(mach) + 1;
        if (ol) {
            if (!o) { *ol = l; return 0; }
            if (*ol >= l) { memcpy(o, mach, l); *ol = l; return 0; }
        }
    }
    return orig_sctl(n, o, ol, nw, nl);
}

static int (*orig_uname)(struct utsname *);
static int hook_uname(struct utsname *u) {
    int r = orig_uname(u);
    const char *mach = gMachine;
    if (r == 0 && u && gEnabled && !gIsSettings && mach)
        strlcpy(u->machine, mach, sizeof(u->machine));
    return r;
}

static CFTypeRef (*orig_MG)(CFStringRef, void *, void *);
static BOOL keyIs(CFStringRef k, CFStringRef s) { return CFStringCompare(k, s, 0) == kCFCompareEqualTo; }
static CFTypeRef hook_MG(CFStringRef key, void *a, void *b) {
    if (!orig_MG) return NULL;
    const char *mach = gMachine, *nm = gName, *ver = gVersion;
    if (!key || !gEnabled || !mach) return orig_MG(key, a, b);

    // Название модели (Настройки -> Основные -> Об этом устройстве)
    if (nm && (keyIs(key, CFSTR("ArtworkDeviceProductDescription")) ||
               CFStringFind(key, CFSTR("arketing"), 0).location != kCFNotFound))
        return CFStringCreateWithCString(kCFAllocatorDefault, nm, kCFStringEncodingUTF8);

    if (!gIsSettings) {
        if (keyIs(key, CFSTR("ProductType")))
            return CFStringCreateWithCString(kCFAllocatorDefault, mach, kCFStringEncodingUTF8);
        if (ver && keyIs(key, CFSTR("ProductVersion")))
            return CFStringCreateWithCString(kCFAllocatorDefault, ver, kCFStringEncodingUTF8);
    }
    return orig_MG(key, a, b);
}

%hook UIDevice
- (NSString *)systemVersion {
    const char *v = gVersion;
    if (gEnabled && v && !gIsSettings) return @(v);
    return %orig;
}
%end

%hook NSProcessInfo
- (NSOperatingSystemVersion)operatingSystemVersion {
    const char *v = gVersion;
    if (gEnabled && v && !gIsSettings) {
        int a = 0, b = 0, c = 0;
        sscanf(v, "%d.%d.%d", &a, &b, &c);
        NSOperatingSystemVersion r = { a, b, c };
        return r;
    }
    return %orig;
}
%end

%ctor {
    NSString *path = NSBundle.mainBundle.executablePath ?: @"";
    NSString *bid  = NSBundle.mainBundle.bundleIdentifier ?: @"";
    if ([path containsString:@".appex"]) return;
    gIsSettings = [bid isEqualToString:@"com.apple.Preferences"];
    BOOL system = [path hasPrefix:@"/System"] || [path hasPrefix:@"/usr"] || [path hasPrefix:@"/Applications"]
               || [bid hasPrefix:@"com.apple."];
    if (system && !gIsSettings) return;

    loadPrefs();
    static int tok;
    notify_register_dispatch(kNotif, &tok, dispatch_get_main_queue(), ^(int t){ loadPrefs(); });

    if (!gIsSettings) {
        MSHookFunction((void *)sysctlbyname, (void *)hook_sctl, (void **)&orig_sctl);
        MSHookFunction((void *)uname, (void *)hook_uname, (void **)&orig_uname);
    }
    // ВАЖНО: хукаем MGCopyAnswerWithError, а не MGCopyAnswer (она слишком короткая для ElleKit -> краш)
    void *mg = dlopen("/usr/lib/libMobileGestalt.dylib", RTLD_NOW);
    void *fn = mg ? dlsym(mg, "MGCopyAnswerWithError") : NULL;
    if (fn) MSHookFunction(fn, (void *)hook_MG, (void **)&orig_MG);
    %init;
}
