#import <UIKit/UIKit.h>
#import <substrate.h>
#import <sys/utsname.h>
#import <sys/sysctl.h>
#import <dlfcn.h>
#import <notify.h>

#define kDomain @"com.yourname.modelspoofer"
#define kNotif  "com.yourname.modelspoofer/reload"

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

static BOOL gEnabled = YES, gIsSettings = NO;
static NSString *gMachine = nil, *gName = nil, *gVersion = nil;

static void loadPrefs(void) {
    NSUserDefaults *d = [[NSUserDefaults alloc] initWithSuiteName:kDomain];
    id en = [d objectForKey:@"enabled"];
    gEnabled = en ? [en boolValue] : YES;
    NSString *id_ = [d stringForKey:@"model"] ?: @"iPhone18,2";
    gMachine = id_; gName = nil;
    for (size_t i = 0; i < kModelCount; i++)
        if (!strcmp(kModels[i].ident, id_.UTF8String)) { gName = @(kModels[i].name); break; }
    NSString *v = [d stringForKey:@"iosVersion"];
    gVersion = (v.length && ![v isEqualToString:@"real"]) ? v : nil;
}

// --- sysctlbyname (только hw.machine, только в сторонних приложениях) ---
static int (*orig_sctl)(const char *, void *, size_t *, void *, size_t);
static int hook_sctl(const char *n, void *o, size_t *ol, void *nw, size_t nl) {
    if (gEnabled && !gIsSettings && n && gMachine && !strcmp(n, "hw.machine")) {
        const char *m = gMachine.UTF8String; size_t l = strlen(m) + 1;
        if (ol) {
            if (!o) { *ol = l; return 0; }
            if (*ol >= l) { memcpy(o, m, l); *ol = l; return 0; }
        }
    }
    return orig_sctl(n, o, ol, nw, nl);
}

// --- uname (только machine) ---
static int (*orig_uname)(struct utsname *);
static int hook_uname(struct utsname *u) {
    int r = orig_uname(u);
    if (r == 0 && u && gEnabled && !gIsSettings && gMachine)
        strlcpy(u->machine, gMachine.UTF8String, sizeof(u->machine));
    return r;
}

// --- MobileGestalt ---
static CFTypeRef (*orig_MG)(CFStringRef);
static BOOL keyIs(CFStringRef k, CFStringRef s) { return CFStringCompare(k, s, 0) == kCFCompareEqualTo; }
static CFTypeRef hook_MG(CFStringRef key) {
    if (!orig_MG) return NULL;
    if (!key || !gEnabled || !gMachine) return orig_MG(key);
    // Название модели (Настройки -> Об устройстве)
    if (gName && (keyIs(key, CFSTR("marketing-name")) ||
                  keyIs(key, CFSTR("ArtworkDeviceProductDescription")) ||
                  keyIs(key, CFSTR("MarketingProductName"))))
        return CFStringCreateCopy(kCFAllocatorDefault, (__bridge CFStringRef)gName);
    if (!gIsSettings) {
        if (keyIs(key, CFSTR("ProductType")))
            return CFStringCreateCopy(kCFAllocatorDefault, (__bridge CFStringRef)gMachine);
        if (gVersion && keyIs(key, CFSTR("ProductVersion")))
            return CFStringCreateCopy(kCFAllocatorDefault, (__bridge CFStringRef)gVersion);
    }
    return orig_MG(key);
}

// --- Только версия, и только если выбрана в настройках ---
%hook UIDevice
- (NSString *)systemVersion { return (gEnabled && gVersion && !gIsSettings) ? gVersion : %orig; }
%end

%hook NSProcessInfo
- (NSOperatingSystemVersion)operatingSystemVersion {
    if (gEnabled && gVersion && !gIsSettings) {
        NSArray *p = [gVersion componentsSeparatedByString:@"."];
        NSOperatingSystemVersion v = { [p[0] integerValue], p.count > 1 ? [p[1] integerValue] : 0, p.count > 2 ? [p[2] integerValue] : 0 };
        return v;
    }
    return %orig;
}
%end

%ctor {
    NSString *path = NSBundle.mainBundle.executablePath ?: @"";
    NSString *bid  = NSBundle.mainBundle.bundleIdentifier ?: @"";
    if ([path containsString:@".appex"]) return;                  // клавиатуры, виджеты, расширения
    gIsSettings = [bid isEqualToString:@"com.apple.Preferences"];
    BOOL system = [path hasPrefix:@"/System"] || [path hasPrefix:@"/usr"] || [path hasPrefix:@"/Applications"]
               || [bid hasPrefix:@"com.apple."];
    if (system && !gIsSettings) return;                           // системщину не трогаем

    loadPrefs();
    int tok; notify_register_dispatch(kNotif, &tok, dispatch_get_main_queue(), ^(int t){ loadPrefs(); });

    MSHookFunction((void *)sysctlbyname, (void *)hook_sctl, (void **)&orig_sctl);
    MSHookFunction((void *)uname, (void *)hook_uname, (void **)&orig_uname);
    void *mg = dlopen("/usr/lib/libMobileGestalt.dylib", RTLD_NOW);
    void *fn = mg ? dlsym(mg, "MGCopyAnswer") : NULL;
    if (fn) MSHookFunction(fn, (void *)hook_MG, (void **)&orig_MG);
    %init;
}
