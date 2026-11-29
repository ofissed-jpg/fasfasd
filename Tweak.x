// C:\Users\krasava\.gemini\antigravity\scratch\ProMaxUI\Tweak.x
#import <UIKit/UIKit.h>
#import <substrate.h>
#import <sys/utsname.h>
#import <sys/sysctl.h>
#import <string.h>

// ===================== НАСТРОЙКИ =====================

static const CGFloat kLeadingOffsetX  =  8.0;
static const CGFloat kLeadingOffsetY  =  2.0;
static const CGFloat kTrailingOffsetX = -8.0;
static const CGFloat kTrailingOffsetY =  2.0;
static const CGFloat kStatusBarScale  =  0.90;
static const BOOL    kHideHomeBar     =  YES;
static const BOOL    kOverrideModel   =  YES;
static const char *const kCustomMachine = "iPhone18,2";

// iPhone 17 Pro Max: 440 x 956 pt
static const BOOL    kOverrideResolution = YES;
static const CGFloat kVW = 440.0;
static const CGFloat kVH = 956.0;
static const CGFloat kVNW = 1320.0;
static const CGFloat kVNH = 2868.0;

// =====================================================

static BOOL gIsSB = NO; // YES только в SpringBoard

// ==================== СТАТУС-БАР =====================

@interface _UIStatusBar : UIView
@property (nonatomic, readonly) UIView *foregroundView;
@end

static void applyT(UIView *v, CGFloat dx, CGFloat dy, CGFloat s) {
    if (![v isKindOfClass:[UIView class]]) return;
    CGAffineTransform t = CGAffineTransformScale(CGAffineTransformMakeTranslation(dx, dy), s, s);
    if (!CGAffineTransformEqualToTransform(v.transform, t)) v.transform = t;
}

%hook _UIStatusBar
- (void)layoutSubviews {
    %orig;
    __weak typeof(self) w = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            __strong typeof(w) s = w;
            if (!s || !s.window) return;
            UIView *c = s;
            if ([s respondsToSelector:@selector(foregroundView)]) {
                UIView *fg = s.foregroundView;
                if ([fg isKindOfClass:[UIView class]]) c = fg;
            }
            CGFloat mid = CGRectGetMidX(s.bounds), mw = CGRectGetWidth(s.bounds) * 0.48;
            if (mid <= 0) return;
            for (UIView *sub in c.subviews) {
                CGRect f = sub.frame;
                if (f.size.width <= 0 || f.size.width > mw) continue;
                CGFloat mx = CGRectGetMidX(f);
                if (mx < mid) applyT(sub, kLeadingOffsetX,  kLeadingOffsetY,  kStatusBarScale);
                else if (mx > mid) applyT(sub, kTrailingOffsetX, kTrailingOffsetY, kStatusBarScale);
            }
        } @catch (...) {}
    });
}
%end

// ============= НИЖНЯЯ ПОЛОСКА ========================

@interface MTLumaDodgePillView : UIView @end
@interface SBHomeGrabberView : UIView @end

%hook MTLumaDodgePillView
- (void)didMoveToWindow { %orig; if (kHideHomeBar) self.alpha = 0; }
- (void)setAlpha:(CGFloat)a { %orig(kHideHomeBar ? 0 : a); }
%end

%hook SBHomeGrabberView
- (void)didMoveToWindow { %orig; if (kHideHomeBar) self.alpha = 0; }
- (void)setAlpha:(CGFloat)a { %orig(kHideHomeBar ? 0 : a); }
%end

// ============= РАЗРЕШЕНИЕ (только SpringBoard) =======
// SpringBoard — хозяин оконного сервера. Если он видит бо́льший экран,
// то coordinate space автоматически масштабируется и приложения
// получают правильные safe area без ломки лейаута.

%hook UIScreen
- (CGRect)bounds {
    CGRect o = %orig;
    if (!kOverrideResolution || !gIsSB) return o;
    return o.size.height > o.size.width ? CGRectMake(0,0,kVW,kVH) : CGRectMake(0,0,kVH,kVW);
}
- (CGRect)nativeBounds {
    CGRect o = %orig;
    if (!kOverrideResolution || !gIsSB) return o;
    return o.size.height > o.size.width ? CGRectMake(0,0,kVNW,kVNH) : CGRectMake(0,0,kVNH,kVNW);
}
- (CGFloat)scale       { return (!kOverrideResolution || !gIsSB) ? %orig : 3.0; }
- (CGFloat)nativeScale { return (!kOverrideResolution || !gIsSB) ? %orig : 3.0; }
%end

%hook UIWindow
- (void)setFrame:(CGRect)f {
    if (kOverrideResolution && gIsSB && f.size.width > 0 && f.size.height > 0)
        f.size = f.size.height >= f.size.width ? CGSizeMake(kVW,kVH) : CGSizeMake(kVH,kVW);
    %orig(f);
}
%end

// ============= ПОДМЕНА МОДЕЛИ ========================

static int (*orig_uname)(struct utsname *n);
static int hook_uname(struct utsname *n) {
    int r = orig_uname(n);
    if (r == 0 && n) strlcpy(n->machine, kCustomMachine, sizeof(n->machine));
    return r;
}
static int (*orig_sctl)(const char *n, void *o, size_t *ol, void *nw, size_t nl);
static int hook_sctl(const char *n, void *o, size_t *ol, void *nw, size_t nl) {
    if (n && (strcmp(n,"hw.machine")==0 || strcmp(n,"hw.product")==0)) {
        size_t l = strlen(kCustomMachine)+1;
        if (ol) { if (!o) { *ol=l; return 0; } if (*ol>=l) { memcpy(o,kCustomMachine,l); *ol=l; return 0; } }
    }
    return orig_sctl(n,o,ol,nw,nl);
}

%ctor {
    NSString *bid = [[NSBundle mainBundle] bundleIdentifier] ?: @"";
    gIsSB = [bid isEqualToString:@"com.apple.springboard"];
    BOOL isApple = [bid hasPrefix:@"com.apple."];
    if (kOverrideModel && !isApple) {
        MSHookFunction((void*)uname,         (void*)hook_uname, (void**)&orig_uname);
        MSHookFunction((void*)sysctlbyname,  (void*)hook_sctl,  (void**)&orig_sctl);
    }
    %init;
}
