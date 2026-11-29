// C:\Users\krasava\.gemini\antigravity\scratch\ProMaxUI\Tweak.x
#import <UIKit/UIKit.h>
#import <substrate.h>
#import <sys/utsname.h>
#import <sys/sysctl.h>
#import <string.h>

// --- Настройки сдвигов и масштаба статус-бара ---
static const CGFloat kLeadingOffsetX  =  4.0;   // сдвиг времени вправо (+) / влево (-)
static const CGFloat kLeadingOffsetY  =  1.0;   // сдвиг времени вниз (+) / вверх (-)
static const CGFloat kTrailingOffsetX = -4.0;   // сдвиг иконок/батареи влево (-) / вправо (+)
static const CGFloat kTrailingOffsetY =  1.0;   // сдвиг иконок/батареи вниз (+) / вверх (-)
static const CGFloat kStatusBarScale  =  0.94;  // масштаб элементов статус-бара (1.0 = без изменений)
static const BOOL    kHideHomeBar     =  YES;   // скрыть нижнюю полоску (Home Indicator)

// --- Подмена идентификатора модели для сторонних приложений ---
// "iPhone18,2" = iPhone 17 Pro Max | "iPhone17,2" = iPhone 16 Pro Max
static const BOOL        kOverrideModel = YES;
static const char *const kCustomMachine = "iPhone18,2";

@interface _UIStatusBarRegion : NSObject
@property (nonatomic, readonly) UIView *contentView;
@end

@interface _UIStatusBar : UIView
@property (nonatomic, readonly) NSDictionary<NSString *, _UIStatusBarRegion *> *regions;
@end

%hook _UIStatusBar

- (void)layoutSubviews {
    %orig;

    @try {
        if (![self respondsToSelector:@selector(regions)]) {
            return;
        }

        NSDictionary *regions = self.regions;
        if (![regions isKindOfClass:[NSDictionary class]]) {
            return;
        }

        _UIStatusBarRegion *leading = regions[@"leading"];
        if (leading && [leading respondsToSelector:@selector(contentView)]) {
            UIView *view = leading.contentView;
            if ([view isKindOfClass:[UIView class]]) {
                CGAffineTransform t = CGAffineTransformMakeTranslation(kLeadingOffsetX, kLeadingOffsetY);
                view.transform = CGAffineTransformScale(t, kStatusBarScale, kStatusBarScale);
            }
        }

        _UIStatusBarRegion *trailing = regions[@"trailing"];
        if (trailing && [trailing respondsToSelector:@selector(contentView)]) {
            UIView *view = trailing.contentView;
            if ([view isKindOfClass:[UIView class]]) {
                CGAffineTransform t = CGAffineTransformMakeTranslation(kTrailingOffsetX, kTrailingOffsetY);
                view.transform = CGAffineTransformScale(t, kStatusBarScale, kStatusBarScale);
            }
        }
    } @catch (NSException *exception) {
    }
}

%end

// --- Скрытие нижней полоски (Home Indicator) ---

@interface MTLumaDodgePillView : UIView
@end

@interface SBHomeGrabberView : UIView
@end

%hook MTLumaDodgePillView

- (void)didMoveToWindow {
    %orig;
    if (kHideHomeBar) {
        self.hidden = YES;
        self.alpha = 0.0;
    }
}

- (void)setHidden:(BOOL)hidden {
    %orig(kHideHomeBar ? YES : hidden);
}

- (void)setAlpha:(CGFloat)alpha {
    %orig(kHideHomeBar ? 0.0 : alpha);
}

%end

%hook SBHomeGrabberView

- (void)didMoveToWindow {
    %orig;
    if (kHideHomeBar) {
        self.hidden = YES;
        self.alpha = 0.0;
    }
}

- (void)setHidden:(BOOL)hidden {
    %orig(kHideHomeBar ? YES : hidden);
}

- (void)setAlpha:(CGFloat)alpha {
    %orig(kHideHomeBar ? 0.0 : alpha);
}

%end

%hook UIViewController

- (BOOL)prefersHomeIndicatorAutoHidden {
    return kHideHomeBar ? YES : %orig;
}

%end

// --- Хуки uname и sysctlbyname только для сторонних приложений (не com.apple.*) ---

static int (*orig_uname)(struct utsname *name);
static int hook_uname(struct utsname *name) {
    int ret = orig_uname(name);
    if (ret == 0 && name) {
        strlcpy(name->machine, kCustomMachine, sizeof(name->machine));
    }
    return ret;
}

static int (*orig_sysctlbyname)(const char *name, void *oldp, size_t *oldlenp, void *newp, size_t newlen);
static int hook_sysctlbyname(const char *name, void *oldp, size_t *oldlenp, void *newp, size_t newlen) {
    if (name && (strcmp(name, "hw.machine") == 0 || strcmp(name, "hw.product") == 0)) {
        size_t len = strlen(kCustomMachine) + 1;
        if (oldlenp) {
            if (!oldp) {
                *oldlenp = len;
                return 0;
            }
            if (*oldlenp >= len) {
                memcpy(oldp, kCustomMachine, len);
                *oldlenp = len;
                return 0;
            }
        }
    }
    return orig_sysctlbyname(name, oldp, oldlenp, newp, newlen);
}

%ctor {
    if (kOverrideModel) {
        NSString *bundleID = [[NSBundle mainBundle] bundleIdentifier];
        if (bundleID && ![bundleID hasPrefix:@"com.apple."]) {
            MSHookFunction((void *)uname, (void *)hook_uname, (void **)&orig_uname);
            MSHookFunction((void *)sysctlbyname, (void *)hook_sysctlbyname, (void **)&orig_sysctlbyname);
        }
    }
}
