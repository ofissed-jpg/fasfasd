// C:\Users\krasava\.gemini\antigravity\scratch\ProMaxUI\Tweak.x
#import <UIKit/UIKit.h>
#import <substrate.h>
#import <sys/utsname.h>
#import <sys/sysctl.h>
#import <string.h>

// ===================== НАСТРОЙКИ =====================

// --- Статус-бар ---
static const CGFloat kLeadingOffsetX  =  8.0;
static const CGFloat kLeadingOffsetY  =  2.0;
static const CGFloat kTrailingOffsetX = -8.0;
static const CGFloat kTrailingOffsetY =  2.0;
static const CGFloat kStatusBarScale  =  0.90;

// --- Нижняя полоска ---
static const BOOL kHideHomeBar = YES;

// --- Подмена модели (только в сторонних приложениях) ---
// "iPhone18,2" = iPhone 17 Pro Max
static const BOOL        kOverrideModel  = YES;
static const char *const kCustomMachine  = "iPhone18,2";

// --- Разрешение как на Pro Max (только в сторонних приложениях) ---
// YES = симулирует XS Max / 11 Pro Max (414 x 896 pt, 1242 x 2688 px)
static const BOOL   kOverrideResolution = YES;
static const CGFloat kVirtualWidth       = 414.0;
static const CGFloat kVirtualHeight      = 896.0;
static const CGFloat kVirtualNativeW     = 1242.0;
static const CGFloat kVirtualNativeH     = 2688.0;
static const CGFloat kVirtualScale       = 3.0;

// =====================================================

static BOOL isSpringBoard(void) {
    static BOOL result;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *bid = [[NSBundle mainBundle] bundleIdentifier];
        result = [bid isEqualToString:@"com.apple.springboard"];
    });
    return result;
}

// ==================== СТАТУС-БАР =====================

@interface _UIStatusBar : UIView
@property (nonatomic, readonly) UIView *foregroundView;
@end

static void applyTransformIfNeeded(UIView *view, CGFloat dx, CGFloat dy, CGFloat scale) {
    if (![view isKindOfClass:[UIView class]]) return;
    CGAffineTransform t = CGAffineTransformMakeTranslation(dx, dy);
    CGAffineTransform target = CGAffineTransformScale(t, scale, scale);
    if (!CGAffineTransformEqualToTransform(view.transform, target)) {
        view.transform = target;
    }
}

%hook _UIStatusBar

- (void)layoutSubviews {
    %orig;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf || !strongSelf.window) return;

            UIView *container = strongSelf;
            if ([strongSelf respondsToSelector:@selector(foregroundView)]) {
                UIView *fg = strongSelf.foregroundView;
                if ([fg isKindOfClass:[UIView class]]) container = fg;
            }

            CGFloat midX    = CGRectGetMidX(strongSelf.bounds);
            CGFloat maxWidth = CGRectGetWidth(strongSelf.bounds) * 0.48;
            if (midX <= 0.0) return;

            for (UIView *sub in container.subviews) {
                if (![sub isKindOfClass:[UIView class]]) continue;
                CGRect frame = sub.frame;
                if (frame.size.width <= 0.0 || frame.size.width > maxWidth) continue;
                CGFloat subMidX = CGRectGetMidX(frame);
                if (subMidX < midX)
                    applyTransformIfNeeded(sub, kLeadingOffsetX,  kLeadingOffsetY,  kStatusBarScale);
                else if (subMidX > midX)
                    applyTransformIfNeeded(sub, kTrailingOffsetX, kTrailingOffsetY, kStatusBarScale);
            }
        } @catch (NSException *e) {}
    });
}

%end

// ============= НИЖНЯЯ ПОЛОСКА ========================

@interface MTLumaDodgePillView : UIView
@end
@interface SBHomeGrabberView : UIView
@end

%hook MTLumaDodgePillView
- (void)didMoveToWindow { %orig; if (kHideHomeBar) self.alpha = 0.0; }
- (void)setAlpha:(CGFloat)a { %orig(kHideHomeBar ? 0.0 : a); }
%end

%hook SBHomeGrabberView
- (void)didMoveToWindow { %orig; if (kHideHomeBar) self.alpha = 0.0; }
- (void)setAlpha:(CGFloat)a { %orig(kHideHomeBar ? 0.0 : a); }
%end

%hook UIViewController
- (BOOL)prefersHomeIndicatorAutoHidden { return kHideHomeBar ? YES : %orig; }
%end

// ============= РАЗРЕШЕНИЕ ЭКРАНА =====================
// Только для сторонних приложений (не SpringBoard, не системные)
// Эффект: приложения думают, что экран 414×896 и рендерят больше контента.
// SpringBoard не затронут — иконки и рабочий стол не ломаются.

%hook UIScreen

- (CGRect)bounds {
    CGRect orig = %orig;
    if (!kOverrideResolution || isSpringBoard()) return orig;
    if (orig.size.height > orig.size.width)
        return CGRectMake(0, 0, kVirtualWidth, kVirtualHeight);
    return CGRectMake(0, 0, kVirtualHeight, kVirtualWidth); // landscape
}

- (CGRect)nativeBounds {
    CGRect orig = %orig;
    if (!kOverrideResolution || isSpringBoard()) return orig;
    if (orig.size.height > orig.size.width)
        return CGRectMake(0, 0, kVirtualNativeW, kVirtualNativeH);
    return CGRectMake(0, 0, kVirtualNativeH, kVirtualNativeW);
}

- (CGFloat)scale {
    if (!kOverrideResolution || isSpringBoard()) return %orig;
    return kVirtualScale;
}

- (CGFloat)nativeScale {
    if (!kOverrideResolution || isSpringBoard()) return %orig;
    return kVirtualScale;
}

%end

// Главное окно — растягиваем на виртуальный размер
%hook UIWindow

- (void)setFrame:(CGRect)frame {
    if (!kOverrideResolution || isSpringBoard()) { %orig(frame); return; }
    if (frame.size.width > 0 && frame.size.height > 0) {
        if (frame.size.height >= frame.size.width)
            frame.size = CGSizeMake(kVirtualWidth, kVirtualHeight);
        else
            frame.size = CGSizeMake(kVirtualHeight, kVirtualWidth);
    }
    %orig(frame);
}

%end

// ============= ПОДМЕНА МОДЕЛИ ========================

static int (*orig_uname)(struct utsname *name);
static int hook_uname(struct utsname *name) {
    int ret = orig_uname(name);
    if (ret == 0 && name)
        strlcpy(name->machine, kCustomMachine, sizeof(name->machine));
    return ret;
}

static int (*orig_sysctlbyname)(const char *name, void *oldp, size_t *oldlenp, void *newp, size_t newlen);
static int hook_sysctlbyname(const char *name, void *oldp, size_t *oldlenp, void *newp, size_t newlen) {
    if (name && (strcmp(name, "hw.machine") == 0 || strcmp(name, "hw.product") == 0)) {
        size_t len = strlen(kCustomMachine) + 1;
        if (oldlenp) {
            if (!oldp) { *oldlenp = len; return 0; }
            if (*oldlenp >= len) { memcpy(oldp, kCustomMachine, len); *oldlenp = len; return 0; }
        }
    }
    return orig_sysctlbyname(name, oldp, oldlenp, newp, newlen);
}

%ctor {
    NSString *bundleID = [[NSBundle mainBundle] bundleIdentifier];
    BOOL isApple = !bundleID || [bundleID hasPrefix:@"com.apple."];

    if (kOverrideModel && !isApple) {
        MSHookFunction((void *)uname,          (void *)hook_uname,          (void **)&orig_uname);
        MSHookFunction((void *)sysctlbyname,   (void *)hook_sysctlbyname,   (void **)&orig_sysctlbyname);
    }

    // UIScreen и UIWindow хуки инициализируем всегда через %init,
    // но isSpringBoard() внутри хуков защищает от ломки рабочего стола
    %init;
}
