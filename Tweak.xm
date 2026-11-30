#import <UIKit/UIKit.h>
#import <substrate.h>
#import <sys/utsname.h>
#import <sys/sysctl.h>
#import <dlfcn.h>
#import <notify.h>
#import <stdio.h>
#import <stdarg.h>
#import <os/lock.h>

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


// ---------- диагностика (лог в файл) ----------
static const char *kLogPaths[] = {
    "/var/jb/var/mobile/modelspoofer_log.txt",
    "/var/tmp/modelspoofer_log.txt",
    "/var/jb/tmp/modelspoofer_log.txt",
};
static void logLine(const char *fmt, ...) {
    for (size_t i = 0; i < sizeof(kLogPaths)/sizeof(kLogPaths[0]); i++) {
        FILE *f = fopen(kLogPaths[i], "a");
        if (!f) continue;
        va_list ap; va_start(ap, fmt); vfprintf(f, fmt, ap); va_end(ap);
        fputc('\n', f); fclose(f);
    }
}
static os_unfair_lock gLogLock = OS_UNFAIR_LOCK_INIT;
static char gSeen[300][80];
static int gSeenN = 0;
static BOOL seenBefore(const char *k) {
    BOOL found = NO;
    os_unfair_lock_lock(&gLogLock);
    for (int i = 0; i < gSeenN; i++) if (!strcmp(gSeen[i], k)) { found = YES; break; }
    if (!found && gSeenN < 300) strlcpy(gSeen[gSeenN++], k, 80);
    os_unfair_lock_unlock(&gLogLock);
    return found;
}
static void logModelValue(CFStringRef key, CFStringRef val) {
    if (CFStringFind(val, CFSTR("iPhone"), 0).location == kCFNotFound) return;
    char kb[80], vb[120];
    if (!CFStringGetCString(key, kb, sizeof(kb), kCFStringEncodingUTF8)) return;
    if (!CFStringGetCString(val, vb, sizeof(vb), kCFStringEncodingUTF8)) return;
    if (seenBefore(kb)) return;
    logLine("MG key with iPhone value: %s = %s", kb, vb);
}

// ---------- чтение настроек ----------
static NSDictionary *readPlist(void) {
    NSArray *paths = @[
        @"/var/jb/var/mobile/Library/Preferences/com.mimi.modelspoofer.plist",
        @"/var/mobile/Library/Preferences/com.mimi.modelspoofer.plist",
    ];
    for (NSString *p in paths) {
        NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:p];
        if (d) return d;
    }
    return nil;
}
static id prefObject(NSDictionary *plist, NSString *key) {
    id fromFile = plist[key];
    id fromCF = nil;
    CFPropertyListRef cf = CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)kDomain);
    if (cf) fromCF = CFBridgingRelease(cf);
    // В Настройках свежее значение в CFPreferences, в приложениях (песочница) — в файле
    return gIsSettings ? (fromCF ?: fromFile) : (fromFile ?: fromCF);
}

static void loadPrefs(void) {
    @autoreleasepool {
        CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
        NSDictionary *plist = readPlist();

        id e = prefObject(plist, @"enabled");
        BOOL en = [e isKindOfClass:[NSNumber class]] ? [e boolValue] : YES;

        id mo = prefObject(plist, @"model");
        NSString *model = [mo isKindOfClass:[NSString class]] ? mo : @"iPhone18,2";
        const char *m = strdup(model.UTF8String);
        const char *nm = NULL;
        for (size_t i = 0; i < kModelCount; i++)
            if (!strcmp(kModels[i].ident, m)) { nm = strdup(kModels[i].name); break; }

        id vo = prefObject(plist, @"iosVersion");
        NSString *ver = [vo isKindOfClass:[NSString class]] ? vo : nil;
        const char *vv = (ver.length && ![ver isEqualToString:@"real"]) ? strdup(ver.UTF8String) : NULL;

        gMachine = m; gName = nm; gVersion = vv; gEnabled = en;
        logLine("[%s] loadPrefs: model=%s plistRead=%d enabled=%d", NSBundle.mainBundle.bundleIdentifier.UTF8String ?: "?", m, plist ? 1 : 0, en);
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
    CFTypeRef r = orig_MG(key, a, b);
    if (gIsSettings && r && CFGetTypeID(r) == CFStringGetTypeID()) logModelValue(key, (CFStringRef)r);
    return r;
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

@interface PSSpecifier : NSObject
- (id)performGetter;
@end

%group SettingsHooks
%hook PSSpecifier
- (id)performGetter {
    id r = %orig;
    if (gEnabled && [r isKindOfClass:[NSString class]] && [(NSString *)r hasPrefix:@"iPhone"]) {
        int ct = -1;
        NSString *nameStr = nil, *idStr = nil;
        @try {
            ct = [[self valueForKey:@"cellType"] intValue];
            nameStr = [self valueForKey:@"name"];
            idStr = [self valueForKey:@"identifier"];
        } @catch (__unused id ex) {}
        char key[200];
        snprintf(key, sizeof(key), "PS|%s|%s|%d", nameStr.UTF8String ?: "?", ((NSString *)r).UTF8String, ct);
        if (!seenBefore(key))
            logLine("PSSpecifier getter: name=%s id=%s cellType=%d value=%s", nameStr.UTF8String ?: "?", idStr.UTF8String ?: "?", ct, ((NSString *)r).UTF8String);
        const char *nm = gName;
        NSString *rs = r;
        // Строка "Название модели" в Об этом устройстве: ячейка "заголовок-значение", значение вида "iPhone ..."
        if (nm && ct == 4 && ![rs containsString:@"'"] && ![rs containsString:@"\u2019"])
            return @(nm);
    }
    return r;
}
%end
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
    logLine("[%s] MGCopyAnswerWithError hook: %s", bid.UTF8String ?: "?", fn ? "installed" : "NOT FOUND");
    %init;
    if (gIsSettings) { %init(SettingsHooks); }
}
