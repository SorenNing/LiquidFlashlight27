// Copyright (c) Ning. Independent iOS 17 SystemAperture integration host for iOS 27.3 Dynamic Flashlight.
#import "LF27Integration.h"
#import "LF27RuntimeABI.hpp"
#include "LF27StatePolicy.hpp"
#import "../frontend/LF27PanelController.h"
#import "../backend/LF27TorchBridge.h"
#import <UIKit/UIKit.h>
#include <dlfcn.h>
#include <cmath>
#include <cstdio>
#include <cstring>

using namespace LF27ABI;

@protocol LF27PrivateInitializers
- (instancetype)initWithIdentifier:(id)identifier contentProvider:(id)provider;
- (instancetype)initWithClientIdentifier:(NSString *)clientIdentifier elementIdentifier:(NSString *)elementIdentifier;
- (instancetype)initWithURL:(NSURL *)url;
@end

// Conforming SAElementIdentifying identifier passed to SBSystemApertureProvidedContentElement.
@interface LF27ElementIdentifier : NSObject <NSCopying>
@property(nonatomic,copy,readonly) NSString *clientIdentifier;
@property(nonatomic,copy,readonly) NSString *elementIdentifier;
- (instancetype)initWithClientIdentifier:(NSString *)clientIdentifier elementIdentifier:(NSString *)elementIdentifier;
@end

@implementation LF27ElementIdentifier
+ (void)initialize {
    if (self == [LF27ElementIdentifier class]) {
        Protocol *p = NSProtocolFromString(@"SAElementIdentifying");
        if (p) class_addProtocol(self, p);
    }
}
- (instancetype)initWithClientIdentifier:(NSString *)clientIdentifier elementIdentifier:(NSString *)elementIdentifier {
    if ((self = [super init])) {
        _clientIdentifier = [clientIdentifier copy] ?: @"com.apple.springboard";
        _elementIdentifier = [elementIdentifier copy] ?: @"com.ning.liquidflashlight27.activity";
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone { (void)zone; return self; }
- (BOOL)isEqual:(id)other {
    if (self == other) return YES;
    if (!other) return NO;
    id c = get(other, "clientIdentifier");
    id e = get(other, "elementIdentifier");
    return [c isKindOfClass:NSString.class] && [e isKindOfClass:NSString.class] &&
        [_clientIdentifier isEqualToString:c] && [_elementIdentifier isEqualToString:e];
}
- (NSUInteger)hash { return _clientIdentifier.hash ^ _elementIdentifier.hash; }
- (NSString *)description {
    return [NSString stringWithFormat:@"<LF27ElementIdentifier %@/%@>", _clientIdentifier, _elementIdentifier];
}
@end

@class LF27ActivityManager;

@interface LF27ElementState : NSObject
@property(nonatomic,weak) id element;
@property(nonatomic,weak) LF27ActivityManager *manager;
@property(nonatomic,strong) LF27PanelController *panel;
@property(nonatomic,strong) id leading;
@property(nonatomic,strong) id trailing;
@property(nonatomic,strong) id minimal;
@property(nonatomic,weak) id activityHost;
@property(nonatomic,weak) id gestureHandler;
@property(nonatomic,weak) UIView *container;
@property(nonatomic,strong) id alertAssertion;
@property(nonatomic) BOOL settingLayout;
@property(nonatomic) BOOL observesPanel;
@property(nonatomic) BOOL hostSuppressed;
@property(nonatomic) long long lastLoggedMode;
@property(nonatomic) CGSize lastPreferredSize;
@property(nonatomic) BOOL lastSensorShadowVisible;
- (void)requestExpanded:(BOOL)expanded;
- (void)alert;
- (void)layoutInContainer:(UIView *)container;
- (void)tap:(UITapGestureRecognizer *)tap;
@end

@interface LF27ActivityManager : NSObject <LF27PanelControllerDelegate> {
    LF27Policy::LastOnState _lastOn;
    LF27Policy::Recovery _recovery;
}
@property(nonatomic,strong) NSTimer *persistenceTimer;
@property(nonatomic) BOOL coveragePublished;
@property(nonatomic) BOOL backendWasBound;
@property(nonatomic) CFAbsoluteTime powerOnDeadline;
@property(nonatomic,strong) NSBundle *bundle;
@property(nonatomic,strong) id torch;
@property(nonatomic,strong) id observedFlashlight;
@property(nonatomic,strong) id registration;
@property(nonatomic,strong) id element;
@property(nonatomic,strong) LF27ElementState *state;
@property(nonatomic,weak) id stockManager;
@property(nonatomic) BOOL started;
@property(nonatomic) BOOL refreshing;
@property(nonatomic) BOOL pendingRefresh;
@property(nonatomic) BOOL wasOn;
@property(nonatomic) BOOL observingHardware;
@property(nonatomic) BOOL writesEnabled;
@property(nonatomic) BOOL terminating;
@property(nonatomic) BOOL presentationSuppressed;
@property(nonatomic) BOOL applyingPanelWrite;
@property(nonatomic) BOOL pendingHWFlush;
@property(nonatomic) double pendingHWIntensity;
@property(nonatomic) double pendingHWWidth;
@property(nonatomic) double lastHWIntensity;
@property(nonatomic) double lastHWWidth;
@property(nonatomic) CFAbsoluteTime lastHWWriteTime;
@property(nonatomic) CFAbsoluteTime lastAlertResetTime;
@property(nonatomic) CFAbsoluteTime lastDragCaptureTime;
@property(nonatomic) double width;
@property(nonatomic) double savedIntensity;
@property(nonatomic) unsigned retries;
- (void)start;
- (void)refresh;
- (void)requestRefresh;
- (void)stop;
- (void)suppressStockIfReplaced;
- (bool)readBrightness:(double *)value;
- (bool)setBrightness:(double)value;
- (void)applyHardwareIntensity:(double)intensity width:(double)width;
- (void)dropElement:(NSString *)reason;
- (void)captureTorchState;
- (void)flushTorchState;
- (void)policyEnvironmentChanged;
- (void)disableCoverage;
@end

typedef void (*LF27HookMsgFn)(Class, SEL, IMP, IMP *);

static LF27ActivityManager *gManager;
static Class gElementClass;
static Class gElementBase;
static char gStateKey, gHardwareKVO, gPanelKVO;
static void (*gOriginalSetLevel)(id, SEL, float);
static void (*gOriginalStockLevel)(id, SEL, unsigned long long);
static double (*gOriginalContainerDescCornerRadius)(id, SEL);
static void (*gOriginalContainerSetIDCornerRadius)(id, SEL, double);
static void (*gOriginalContainerSetID0CornerRadius)(id, SEL, double);
static dispatch_queue_t gDiagQueue;

// iOS 27.3 customLayout == 4 (TallRect) continuous corner radius (~72pt vs iOS 17 default 44pt).
static constexpr double kLF27TallRectCornerRadius = 72.0;
static NSString * const kLF27ElementID = @"com.ning.liquidflashlight27.activity";

// Forward declarations for all static helpers (ISO C99/C++ strict order).
static void LF27WriteDiag(NSString *stage, NSString *detail, NSDictionary *extra);
static void LF27RecordException(NSString *stage, NSException *e);
static id LF27MakeIdentifier(void);
static bool LF27IsOurElementIdentity(id ident);
static bool LF27IsOurContainerView(id view);
static double LF27TallRectRadiusForSize(CGSize size);
static double LF27ContainerDescCornerRadius(id self, SEL cmd);
static void LF27ContainerSetIDCornerRadius(id self, SEL cmd, double radius);
static void LF27ContainerSetID0CornerRadius(id self, SEL cmd, double radius);
static void LF27SyncEnclosingContainerRadius(UIView *container, BOOL expanded);
static LF27HookMsgFn LF27TryHookMsgLib(const char *path);
static LF27HookMsgFn LF27FindHookMessageEx(void);
static bool LF27HookObjCMethod(Class cls, SEL sel, IMP replacement, IMP *outOriginal);
static void LF27HardwareSetter(id self, SEL cmd, float level);
static void LF27StockLevel(id self, SEL cmd, unsigned long long level);
static bool LF27BrightnessSet(double value, void *context);
static bool LF27BrightnessRead(double *value, void *context);
static bool LF27CreateElementClass(NSString **outError);
static bool LF27InstallHooks(NSString **outError);
static LF27ElementState *LF27State(id element);
static void LF27Layout(id element, UIView *container);
static void LF27AlertInvalidate(LF27ElementState *state, NSString *reason);
static bool LF27ActiveRegistration(void);
static id LF27MainWindowScene(void);
static id LF27ApertureController(void);
static id LF27CAProvider(NSBundle *bundle, NSString *name);
static void LF27UpdateCA(id provider, NSString *state);
static bool LF27ElementSuppressed(id element);
static bool LF27ReadSavedState(LF27Policy::TorchState *out);
static bool LF27WriteSavedState(LF27Policy::TorchState value);
static bool LF27Number(id value, double *out);
static bool LF27CanShowLocked(id self, SEL cmd);
static bool LF27SuppressCoversheet(id self, SEL cmd);
static bool LF27FixedOrientation(id self, SEL cmd);
static bool LF27SuppressApp(id self, SEL cmd, NSString *bundle);
static void LF27SetSuppressed(id self, SEL cmd, bool suppressed);
static id LF27ActivityHost(id self, SEL cmd);
static void LF27SetActivityHost(id self, SEL cmd, id host);
static id LF27GestureHost(id self, SEL cmd);
static void LF27SetGestureHost(id self, SEL cmd, id host);
static bool LF27HasActivity(id self, SEL cmd);
static id LF27CustomView(id self, SEL cmd);
static id LF27ClientIdentifier(id self, SEL cmd);
static long long LF27CustomLayout(id self, SEL cmd);
static long long LF27LayoutOptions(id self, SEL cmd);
static bool LF27InhibitGesture(id self, SEL cmd);
static void LF27SetLayoutMode(id self, SEL cmd, long long mode, long long reason);
static void LF27DidLayout(id self, SEL cmd, UIView *container);
static void LF27WillTransition(id self, SEL cmd, CGSize size, UIView *container, id coordinator);
static NSDirectionalEdgeInsets LF27Outsets(id self, SEL cmd, long long mode, NSDirectionalEdgeInsets suggested, NSDirectionalEdgeInsets maximum);
static bool LF27Concentric(id self, SEL cmd, id view, long long mode);
static void LF27BackendChanged(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef info);

static CFStringRef const gStateDomain = CFSTR("com.ning.liquidflashlight27.integration");

static void LF27WriteDiag(NSString *stage, NSString *detail, NSDictionary *extra) {
    @try {
        static dispatch_once_t qOnce;
        dispatch_once(&qOnce, ^{
            dispatch_queue_attr_t attr = dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0);
            gDiagQueue = dispatch_queue_create("com.ning.liquidflashlight27.diag", attr);
        });
        NSMutableDictionary *d = [NSMutableDictionary dictionary];
        d[@"version"] = @"0.1.4";
        d[@"stage"] = stage ?: @"unknown";
        if (detail) d[@"detail"] = detail;
        if (extra) [d addEntriesFromDictionary:extra];
        if (gManager) {
            d[@"started"] = @(gManager.started);
            d[@"writesEnabled"] = @(gManager.writesEnabled);
            d[@"wasOn"] = @(gManager.wasOn);
            d[@"backendBound"] = @(gManager.backendWasBound);
            d[@"activeRegistration"] = @(LF27ActiveRegistration());
            d[@"presentationSuppressed"] = @(gManager.presentationSuppressed);
            if (gManager.bundle) d[@"bundlePath"] = gManager.bundle.bundlePath;
            if (gManager.state.panel) {
                d[@"panelReady"] = @(gManager.state.panel.isReady);
                if (gManager.state.panel.failureReason)
                    d[@"panelFailure"] = gManager.state.panel.failureReason.localizedDescription ?: @"unknown";
            }
        }
        d[@"timestamp"] = @((long long)[[NSDate date] timeIntervalSince1970]);
        NSDictionary *snapshot = [d copy];
        // Never perform atomic disk I/O synchronously on SpringBoard's main animation thread.
        dispatch_async(gDiagQueue, ^{
            @try {
                NSData *json = [NSJSONSerialization dataWithJSONObject:snapshot options:NSJSONWritingPrettyPrinted error:nil];
                if (json) [json writeToFile:@"/var/mobile/Library/Caches/lf27-state.json" atomically:YES];
            } @catch (...) {}
        });
    } @catch (...) {}
}

static void LF27RecordException(NSString *stage, NSException *e) {
    NSString *msg = [NSString stringWithFormat:@"%@: %@", e.name ?: @"NSException", e.reason ?: @""];
    NSArray<NSString *> *stack = e.callStackSymbols;
    NSArray<NSString *> *top = stack.count > 6 ? [stack subarrayWithRange:NSMakeRange(0, 6)] : (stack ?: @[]);
    LF27WriteDiag(stage ?: @"exception", msg, @{@"stack": top});
    NSLog(@"[LF27] Caught exception at %@: %@", stage, msg);
}

static id LF27MakeIdentifier(void) {
    NSString *client = @"com.apple.springboard";
    NSString *elem = kLF27ElementID;
    Class sysCls = NSClassFromString(@"SAElementIdentification");
    if (sysCls && method(sysCls, sel_registerName("initWithClientIdentifier:elementIdentifier:"), "@", {"@", "@"})) {
        id obj = [(id<LF27PrivateInitializers>)[sysCls alloc] initWithClientIdentifier:client elementIdentifier:elem];
        if (obj && get(obj, "elementIdentifier") && get(obj, "clientIdentifier")) return obj;
    }
    return [[LF27ElementIdentifier alloc] initWithClientIdentifier:client elementIdentifier:elem];
}

static bool LF27IsOurElementIdentity(id ident) {
    if (!ident) return false;
    id elemID = get(ident, "elementIdentifier");
    return [elemID isKindOfClass:NSString.class] && [(NSString *)elemID isEqualToString:kLF27ElementID];
}

static bool LF27IsOurContainerView(id view) {
    if (!view || !gManager || !gManager.element || !LF27ActiveRegistration()) return false;
    id evc = get(view, "elementViewController");
    id vp = get(evc, "elementViewProvider");
    id elem = get(vp, "element");
    if (elem && elem == gManager.element) return true;
    UIView *c = gManager.state.container;
    return c && [view isKindOfClass:UIView.class] && [c isDescendantOfView:(UIView *)view];
}

static double LF27TallRectRadiusForSize(CGSize size) {
    if (std::isfinite(size.width) && std::isfinite(size.height) && size.width > 180.0 && size.height > 150.0)
        return fmin(kLF27TallRectCornerRadius, fmin(size.width, size.height) * 0.45);
    return kLF27TallRectCornerRadius;
}

static double LF27ContainerDescCornerRadius(id self, SEL cmd) {
    double r = gOriginalContainerDescCornerRadius(self, cmd);
    @try {
        if (!gManager || !gManager.element || !LF27ActiveRegistration()) return r;
        if (r <= 22.0) return r;
        if (!LF27IsOurElementIdentity(get(self, "associatedSystemApertureElementIdentity"))) return r;
        if (object(self, "bounds", @encode(CGRect))) {
            CGRect b = ((CGRect(*)(id, SEL))objc_msgSend)(self, sel_registerName("bounds"));
            if (std::isfinite(b.size.width) && std::isfinite(b.size.height) &&
                b.size.width > 180.0 && b.size.height > 150.0) {
                return LF27TallRectRadiusForSize(b.size);
            }
        }
    } @catch (NSException *e) { LF27RecordException(@"containerDescCornerRadius", e); }
    return r;
}

static void LF27ContainerSetIDCornerRadius(id self, SEL cmd, double radius) {
    @try {
        if (radius >= 30.0 && radius < 70.0 && LF27IsOurContainerView(self) &&
            integer(gManager.element, "layoutMode") == 3) {
            radius = kLF27TallRectCornerRadius;
        }
    } @catch (NSException *e) { LF27RecordException(@"setIDCornerRadius", e); }
    gOriginalContainerSetIDCornerRadius(self, cmd, radius);
}

static void LF27ContainerSetID0CornerRadius(id self, SEL cmd, double radius) {
    @try {
        if (radius >= 30.0 && radius < 70.0 && LF27IsOurContainerView(self) &&
            integer(gManager.element, "layoutMode") == 3) {
            radius = kLF27TallRectCornerRadius;
        }
    } @catch (NSException *e) { LF27RecordException(@"setID0CornerRadius", e); }
    gOriginalContainerSetID0CornerRadius(self, cmd, radius);
}

static void LF27SyncEnclosingContainerRadius(UIView *container, BOOL expanded) {
    if (!expanded || !container) return;
    CGRect b = container.bounds;
    if (!std::isfinite(b.size.width) || !std::isfinite(b.size.height) || b.size.width <= 180.0 || b.size.height <= 150.0) return;
    @try {
        Class cvClass = NSClassFromString(@"SBSystemApertureContainerView");
        if (!cvClass) return;
        UIView *cur = container.superview;
        for (int depth = 0; cur && depth < 6; ++depth, cur = cur.superview) {
            if ([cur isKindOfClass:cvClass]) {
                double target = LF27TallRectRadiusForSize(cur.bounds.size);
                if (cur.layer.cornerRadius < target - 2.0) {
                    if (object(cur, "setIDCornerRadius:", "v", {"d"}))
                        ((void(*)(id, SEL, double))objc_msgSend)(cur, sel_registerName("setIDCornerRadius:"), target);
                    else if (object(cur, "setID0CornerRadius:", "v", {"d"}))
                        ((void(*)(id, SEL, double))objc_msgSend)(cur, sel_registerName("setID0CornerRadius:"), target);
                }
                break;
            }
        }
    } @catch (NSException *e) { LF27RecordException(@"syncContainerRadius", e); }
}

static LF27HookMsgFn LF27TryHookMsgLib(const char *path) {
    if (!path || !path[0]) return nullptr;
    void *h = dlopen(path, RTLD_LAZY | RTLD_LOCAL);
    if (!h) return nullptr;
    void *sym = dlsym(h, "MSHookMessageEx");
    if (!sym) { dlclose(h); return nullptr; }
    return reinterpret_cast<LF27HookMsgFn>(sym);
}

static LF27HookMsgFn LF27FindHookMessageEx(void) {
    if (void *sym = dlsym(RTLD_DEFAULT, "MSHookMessageEx"))
        return reinterpret_cast<LF27HookMsgFn>(sym);
    Dl_info info = {};
    if (dladdr(reinterpret_cast<const void *>(&LF27FindHookMessageEx), &info) && info.dli_fname) {
        char base[1024];
        snprintf(base, sizeof(base), "%s", info.dli_fname);
        const char *rel[] = {
            "/usr/lib/libellekit.dylib",
            "/usr/lib/libsubstrate.dylib",
            "/usr/lib/libhooker.dylib",
            "/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate",
        };
        for (int depth = 0; depth < 6; ++depth) {
            char *slash = strrchr(base, '/');
            if (!slash || slash == base) break;
            *slash = '\0';
            for (unsigned r = 0; r < sizeof(rel) / sizeof(rel[0]); ++r) {
                char candidate[1280];
                snprintf(candidate, sizeof(candidate), "%s%s", base, rel[r]);
                if (LF27HookMsgFn fn = LF27TryHookMsgLib(candidate)) return fn;
            }
        }
    }
    const char *fallbacks[] = {
        "/var/jb/usr/lib/libellekit.dylib",
        "/var/jb/usr/lib/libsubstrate.dylib",
        "/var/jb/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate",
        "/usr/lib/libellekit.dylib",
        "/usr/lib/libsubstrate.dylib",
        "/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate",
    };
    for (unsigned i = 0; i < sizeof(fallbacks) / sizeof(fallbacks[0]); ++i) {
        if (LF27HookMsgFn fn = LF27TryHookMsgLib(fallbacks[i])) return fn;
    }
    return nullptr;
}

static bool LF27HookObjCMethod(Class cls, SEL sel, IMP replacement, IMP *outOriginal) {
    if (!cls || !sel || !replacement || !outOriginal) return false;
    if (LF27HookMsgFn msHook = LF27FindHookMessageEx()) {
        msHook(cls, sel, replacement, outOriginal);
        if (*outOriginal) return true;
    }
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return false;
    IMP orig = method_getImplementation(m);
    if (!orig) return false;
    const char *types = method_getTypeEncoding(m);
    if (class_addMethod(cls, sel, replacement, types)) {
        *outOriginal = orig;
        return true;
    }
    *outOriginal = method_setImplementation(m, replacement);
    return *outOriginal != nullptr;
}

static void LF27BackendChanged(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef info) {
    (void)center; (void)observer; (void)name; (void)object; (void)info;
    dispatch_async(dispatch_get_main_queue(), ^{ [gManager requestRefresh]; });
}

static LF27ElementState *LF27State(id element) { return objc_getAssociatedObject(element, &gStateKey); }

static bool LF27Number(id value, double *out) {
    if (!value || !out || CFGetTypeID((__bridge CFTypeRef)value) != CFNumberGetTypeID()) return false;
    *out = [(NSNumber *)value doubleValue];
    return std::isfinite(*out);
}

static bool LF27ReadSavedState(LF27Policy::TorchState *out) {
    if (!out) return false;
    id raw = CFBridgingRelease(CFPreferencesCopyValue(CFSTR("LastOnState"), gStateDomain,
        kCFPreferencesCurrentUser, kCFPreferencesAnyHost));
    if (![raw isKindOfClass:NSDictionary.class]) return false;
    double schema = 0; LF27Policy::TorchState s;
    if (!LF27Number(raw[@"schema"], &schema) || schema != 1 ||
        !LF27Number(raw[@"intensity"], &s.intensity) || !LF27Number(raw[@"width"], &s.width) ||
        !LF27Policy::valid(s)) return false;
    *out = s;
    return true;
}

static bool LF27WriteSavedState(LF27Policy::TorchState value) {
    if (!LF27Policy::valid(value)) return false;
    NSDictionary *record = @{@"schema": @1, @"intensity": @(value.intensity), @"width": @(value.width)};
    CFPreferencesSetValue(CFSTR("LastOnState"), (__bridge CFPropertyListRef)record, gStateDomain,
        kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    return CFPreferencesSynchronize(gStateDomain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
}

static bool LF27ElementSuppressed(id element) {
    return LF27State(element).hostSuppressed || boolean(element, "isSuppressed");
}

static bool LF27CanShowLocked(id, SEL) { return true; }
static bool LF27SuppressCoversheet(id, SEL) { return false; }
static bool LF27FixedOrientation(id, SEL) { return false; }

static bool LF27SuppressApp(id self, SEL cmd, NSString *bundle) {
    if (LF27Policy::cameraBundle(bundle.UTF8String)) return true;
    Method m = class_getInstanceMethod(gElementBase, cmd);
    return m ? ((bool(*)(id, SEL, id))method_getImplementation(m))(self, cmd, bundle) : false;
}

static void LF27SetSuppressed(id self, SEL cmd, bool suppressed) {
    @try {
        Method m = class_getInstanceMethod(gElementBase, cmd);
        if (m) ((void(*)(id, SEL, bool))method_getImplementation(m))(self, cmd, suppressed);
        LF27ElementState *state = LF27State(self);
        state.hostSuppressed = suppressed;
        if (suppressed) [state.manager flushTorchState];
        [state.manager requestRefresh];
    } @catch (NSException *e) { LF27RecordException(@"setSuppressed", e); }
}

static bool LF27ActiveRegistration(void) { return boolean(gManager.registration, "isValid"); }

static void LF27AlertInvalidate(LF27ElementState *state, NSString *reason) {
    id token = state.alertAssertion;
    state.alertAssertion = nil;
    invalidate(token, reason);
}

static id LF27ActivityHost(id self, SEL) { return LF27State(self).activityHost; }
static void LF27SetActivityHost(id self, SEL, id host) {
    @try {
        LF27ElementState *s = LF27State(self);
        s.activityHost = host;
        if (host && s.manager.wasOn && !s.alertAssertion) {
            __weak LF27ElementState *weakState = s;
            dispatch_async(dispatch_get_main_queue(), ^{
                LF27ElementState *strong = weakState;
                if (strong && strong.activityHost && !strong.alertAssertion && strong.manager.wasOn && LF27ActiveRegistration())
                    [strong alert];
            });
        }
    } @catch (NSException *e) { LF27RecordException(@"setActivityHost", e); }
}
static id LF27GestureHost(id self, SEL) { return LF27State(self).gestureHandler; }
static void LF27SetGestureHost(id self, SEL, id host) { LF27State(self).gestureHandler = host; }
static bool LF27HasActivity(id, SEL) { return true; }
static id LF27CustomView(id self, SEL) { return LF27State(self).panel.view; }
static id LF27ClientIdentifier(id, SEL) { return @"com.apple.springboard"; }
static long long LF27CustomLayout(id, SEL) { return 0; }
static long long LF27LayoutOptions(id, SEL) { return 2; }
static bool LF27InhibitGesture(id self, SEL) { return integer(self, "layoutMode") == 3 || LF27State(self).panel.isExpanded; }

static void LF27SetLayoutMode(id self, SEL cmd, long long mode, long long reason) {
    @try {
        LF27ElementState *s = LF27State(self);
        if (mode != 3) { [s.manager captureTorchState]; [s.manager flushTorchState]; }
        Method m = class_getInstanceMethod(gElementBase, cmd);
        if (m) ((void(*)(id, SEL, long long, long long))method_getImplementation(m))(self, cmd, mode, reason);
        if (!s) return;
        s.settingLayout = YES;
        if (s.panel.expanded != (mode == 3)) [s.panel setExpanded:mode == 3];
        s.settingLayout = NO;
        if (mode != 3) LF27AlertInvalidate(s, @"LF27 host collapsed");
        LF27Layout(self, s.container);
        if (mode != 3 && !s.manager.wasOn) [s.manager dropElement:@"LF27 off and collapsed"];
    } @catch (NSException *e) { LF27RecordException(@"setLayoutMode", e); }
}

static void LF27Layout(id element, UIView *container) {
    if (![container isKindOfClass:UIView.class]) return;
    @try {
        LF27ElementState *state = LF27State(element);
        [state layoutInContainer:container];
        [state.manager captureTorchState];
    } @catch (NSException *e) { LF27RecordException(@"layout", e); }
}

static void LF27DidLayout(id self, SEL cmd, UIView *container) {
    @try {
        Method m = class_getInstanceMethod(gElementBase, cmd);
        if (m) ((void(*)(id, SEL, id))method_getImplementation(m))(self, cmd, container);
        LF27Layout(self, container);
    } @catch (NSException *e) { LF27RecordException(@"didLayout", e); }
}

static void LF27WillTransition(id self, SEL cmd, CGSize size, UIView *container, id coordinator) {
    @try {
        Method m = class_getInstanceMethod(gElementBase, cmd);
        if (m) ((void(*)(id, SEL, CGSize, id, id))method_getImplementation(m))(self, cmd, size, container, coordinator);
        LF27Layout(self, container);
        if ([coordinator conformsToProtocol:@protocol(UIViewControllerTransitionCoordinator)]) {
            __weak id weakElement = self; __weak UIView *weakContainer = container;
            [(id<UIViewControllerTransitionCoordinator>)coordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> context) {
                (void)context; LF27Layout(weakElement, weakContainer);
            } completion:nil];
        }
    } @catch (NSException *e) { LF27RecordException(@"willTransition", e); }
}

static NSDirectionalEdgeInsets LF27Outsets(id self, SEL cmd, long long mode, NSDirectionalEdgeInsets suggested, NSDirectionalEdgeInsets maximum) {
    @try {
        LF27ElementState *s = LF27State(self);
        id host = get(self, "layoutHost");
        if (mode == 3 && object(host, "edgeOutsetsForSize:", @encode(NSDirectionalEdgeInsets), {@encode(CGSize)})) {
            CGSize size = s.panel.preferredContentSize;
            if (std::isfinite(size.width) && std::isfinite(size.height) && size.width > 0 && size.height > 0)
                return ((NSDirectionalEdgeInsets(*)(id, SEL, CGSize))objc_msgSend)(host, sel_registerName("edgeOutsetsForSize:"), size);
        }
        Method m = class_getInstanceMethod(gElementBase, cmd);
        if (m) return ((NSDirectionalEdgeInsets(*)(id, SEL, long long, NSDirectionalEdgeInsets, NSDirectionalEdgeInsets))method_getImplementation(m))(self, cmd, mode, suggested, maximum);
    } @catch (NSException *e) { LF27RecordException(@"outsets", e); }
    return suggested;
}

static bool LF27Concentric(id self, SEL cmd, id view, long long mode) {
    @try {
        if (view == LF27State(self).panel.view) return false;
        Method m = class_getInstanceMethod(gElementBase, cmd);
        return m ? ((bool(*)(id, SEL, id, long long))method_getImplementation(m))(self, cmd, view, mode) : false;
    } @catch (NSException *e) {
        LF27RecordException(@"concentric", e);
        return false;
    }
}

static bool LF27CreateElementClass(NSString **outError) {
    if (gElementClass) return true;
    gElementBase = NSClassFromString(@"SBSystemApertureProvidedContentElement");
    if (!gElementBase) {
        if (outError) *outError = @"SBSystemApertureProvidedContentElement class missing";
        return false;
    }
    struct Required { const char *name, *ret; std::initializer_list<const char *> args; };
    Required required[] = {
        {"initWithIdentifier:contentProvider:", "@", {"@", "@"}},
        {"setLayoutMode:reason:", "v", {"q", "q"}},
        {"layoutHostContainerViewDidLayoutSubviews:", "v", {"@"}},
        {"contentProviderWillTransitionToSize:inContainerView:transitionCoordinator:", "v", {@encode(CGSize), "@", "@"}},
        {"preferredEdgeOutsetsForLayoutMode:suggestedOutsets:maximumOutsets:", @encode(NSDirectionalEdgeInsets), {"q", @encode(NSDirectionalEdgeInsets), @encode(NSDirectionalEdgeInsets)}},
        {"setMinimumSupportedLayoutMode:", "v", {"q"}},
        {"setMaximumSupportedLayoutMode:", "v", {"q"}},
        {"setPreferredLayoutMode:", "v", {"q"}},
        {"layoutHost", "@", {}},
        {"layoutMode", "q", {}},
    };
    for (const auto &r : required) {
        if (!method(gElementBase, sel_registerName(r.name), r.ret, r.args)) {
            if (outError) *outError = [NSString stringWithFormat:@"Missing/mismatched element ABI: %s", r.name];
            return false;
        }
    }
    if (NSClassFromString(@"LF27ActivityElement")) {
        if (outError) *outError = @"LF27ActivityElement class name already exists";
        return false;
    }
    Class cls = objc_allocateClassPair(gElementBase, "LF27ActivityElement", 0);
    if (!cls) {
        if (outError) *outError = @"objc_allocateClassPair returned nil";
        return false;
    }
    bool ok = true;
    auto add = [&](const char *name, IMP imp, const char *types) {
        ok = class_addMethod(cls, sel_registerName(name), imp, types) && ok;
    };
    auto overrideBase = [&](const char *name, IMP imp) {
        Method m = class_getInstanceMethod(gElementBase, sel_registerName(name));
        if (!m) { ok = false; return; }
        add(name, imp, method_getTypeEncoding(m));
    };
    auto overrideOptional = [&](const char *name, IMP imp, const char *ret, std::initializer_list<const char *> args, const char *fallbackTypes) {
        if (method(gElementBase, sel_registerName(name), ret, args))
            overrideBase(name, imp);
        else if (fallbackTypes)
            add(name, imp, fallbackTypes);
    };

    add("hasActivityBehavior", (IMP)LF27HasActivity, "B@:");
    add("activityHost", (IMP)LF27ActivityHost, "@@:");
    add("setActivityHost:", (IMP)LF27SetActivityHost, "v@:@");
    add("gestureHandler", (IMP)LF27GestureHost, "@@:");
    add("setGestureHandler:", (IMP)LF27SetGestureHost, "v@:@");
    add("customView", (IMP)LF27CustomView, "@@:");
    overrideOptional("clientIdentifier", (IMP)LF27ClientIdentifier, "@", {}, "@@:");
    overrideOptional("_canShowWhileLocked", (IMP)LF27CanShowLocked, "B", {}, "B@:");
    overrideOptional("shouldSuppressElementWhileOnCoversheet", (IMP)LF27SuppressCoversheet, "B", {}, "B@:");
    const char *cameraSelector = "shouldSuppressElementWhilePresentingAppWithBundleId:";
    overrideOptional(cameraSelector, (IMP)LF27SuppressApp, "B", {"@"}, "B@:@");
    if (method(gElementBase, sel_registerName("setSuppressed:"), "v", {"B"}))
        overrideBase("setSuppressed:", (IMP)LF27SetSuppressed);
    add("isFixedInOrientation", (IMP)LF27FixedOrientation, "B@:");
    add("systemApertureCustomLayout", (IMP)LF27CustomLayout, "q@:");
    overrideOptional("systemApertureLayoutCustomizingOptions", (IMP)LF27LayoutOptions, "q", {}, "q@:");
    add("inhibitSystemPanGesture", (IMP)LF27InhibitGesture, "B@:");
    add("inhibitSystemLongPressGesture", (IMP)LF27InhibitGesture, "B@:");
    overrideBase("setLayoutMode:reason:", (IMP)LF27SetLayoutMode);
    overrideBase("layoutHostContainerViewDidLayoutSubviews:", (IMP)LF27DidLayout);
    overrideBase("contentProviderWillTransitionToSize:inContainerView:transitionCoordinator:", (IMP)LF27WillTransition);
    overrideBase("preferredEdgeOutsetsForLayoutMode:suggestedOutsets:maximumOutsets:", (IMP)LF27Outsets);
    if (method(gElementBase, sel_registerName("isProvidedViewConcentric:inLayoutMode:"), "B", {"@", "q"}))
        overrideBase("isProvidedViewConcentric:inLayoutMode:", (IMP)LF27Concentric);

    for (NSString *name in @[@"SAActivityBehavior", @"SBSystemApertureGestureCustomizing", @"SBSystemApertureContextProviding", @"SBSystemApertureLayoutCustomizing", @"SBSystemApertureSuppressible"]) {
        Protocol *p = NSProtocolFromString(name);
        if (p) class_addProtocol(cls, p);
    }
    if (!ok) {
        objc_disposeClassPair(cls);
        if (outError) *outError = @"Failed to register methods on LF27ActivityElement";
        return false;
    }
    objc_registerClassPair(cls);
    gElementClass = cls;
    return true;
}

@implementation LF27ElementState
- (instancetype)init {
    if ((self = [super init])) {
        _lastLoggedMode = -1;
    }
    return self;
}

- (void)requestExpanded:(BOOL)expanded {
    if (!self.element) return;
    @try {
        if (!expanded) LF27AlertInvalidate(self, @"LF27 close requested");
        setInteger(self.element, "setPreferredLayoutMode:", expanded ? 3 : 2);
        id host = get(self.element, "layoutHost");
        set(host, "preferredLayoutModeDidInvalidateForLayoutSpecifier:", self.element);
        if (expanded) {
            set(self.gestureHandler, "elementRequestsCancellingResizeGesture:", self.element);
        } else if (!self.manager.wasOn) {
            [self.manager dropElement:@"LF27 dismissed while off"];
        }
    } @catch (NSException *e) { LF27RecordException(@"requestExpanded", e); }
}

- (void)alert {
    @try {
        LF27AlertInvalidate(self, @"LF27 replace alert");
        id host = self.activityHost;
        if (object(host, "alertWithReason:implicitlyDismissable:", "@", {"@", "B"}))
            self.alertAssertion = ((id(*)(id, SEL, id, bool))objc_msgSend)(host, sel_registerName("alertWithReason:implicitlyDismissable:"), @"LF27 system torch on", true);
        else if (object(host, "alertWithReason:", "@", {"@"}))
            self.alertAssertion = ((id(*)(id, SEL, id))objc_msgSend)(host, sel_registerName("alertWithReason:"), @"LF27 system torch on");
        id token = self.alertAssertion;
        if (token && object(token, "addInvalidationBlock:", "v", {"@?"})) {
            __weak LF27ElementState *weakSelf = self; __weak id weakToken = token;
            void (^block)(id, NSString *) = ^(id assertion, NSString *reason) {
                (void)assertion; (void)reason; id expected = weakToken;
                dispatch_async(dispatch_get_main_queue(), ^{
                    LF27ElementState *s = weakSelf;
                    if (s && expected && s.alertAssertion == expected) {
                        s.alertAssertion = nil;
                        [s requestExpanded:NO];
                    }
                });
            };
            ((void(*)(id, SEL, id))objc_msgSend)(token, sel_registerName("addInvalidationBlock:"), block);
        }
        [self requestExpanded:YES];
    } @catch (NSException *e) { LF27RecordException(@"alert", e); }
}

- (void)tap:(UITapGestureRecognizer *)tap {
    if (tap.state == UIGestureRecognizerStateRecognized) {
        if (!self.panel.isExpanded) [self alert];
        else [self requestExpanded:NO];
    }
}

- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)obj change:(NSDictionary *)change context:(void *)context {
    (void)change;
    if (context != &gPanelKVO) {
        [super observeValueForKeyPath:key ofObject:obj change:change context:context];
        return;
    }
    if (self.settingLayout) return;
    @try {
        if ([key isEqualToString:@"expanded"]) {
            if (!self.panel.expanded && integer(self.element, "layoutMode") == 3)
                [self requestExpanded:NO];
            return;
        }
        if ([key isEqualToString:@"preferredContentSize"]) {
            CGSize cur = self.panel.preferredContentSize;
            if (fabs(cur.width - self.lastPreferredSize.width) < 0.5 &&
                fabs(cur.height - self.lastPreferredSize.height) < 0.5) return;
            self.lastPreferredSize = cur;
        }
        id host = get(self.element, "layoutHost");
        set(host, "preferredEdgeOutsetsDidInvalidateForLayoutSpecifier:", self.element);
        [self.container setNeedsLayout];
    } @catch (NSException *e) { LF27RecordException(@"panelKVO", e); }
}

- (void)layoutInContainer:(UIView *)container {
    @try {
        self.container = container;
        long long mode = integer(self.element, "layoutMode");
        BOOL expanded = mode == 3;
        UIView *panel = self.panel.view;
        if (!panel) return;
        if (panel.superview != container) { [panel removeFromSuperview]; [container addSubview:panel]; }
        CGSize desired = self.panel.preferredContentSize;
        CGRect bounds = container.bounds;
        if (!std::isfinite(desired.width) || !std::isfinite(desired.height) || desired.width <= 0 || desired.height <= 0 ||
            !std::isfinite(bounds.origin.x) || !std::isfinite(bounds.origin.y) ||
            !std::isfinite(bounds.size.width) || !std::isfinite(bounds.size.height) ||
            bounds.size.width <= 0 || bounds.size.height <= 0) {
            panel.hidden = YES; panel.userInteractionEnabled = NO; return;
        }
        BOOL displayAllowed = !container.window || container.window.screen == UIScreen.mainScreen;
        if (!displayAllowed) { self.manager.presentationSuppressed = YES; [self.manager requestRefresh]; }
        BOOL suppressed = LF27ElementSuppressed(self.element) || !displayAllowed;
        CGSize size = CGSizeMake(MIN(desired.width, CGRectGetWidth(bounds)), MIN(desired.height, CGRectGetHeight(bounds)));
        panel.frame = CGRectMake(CGRectGetMidX(bounds) - size.width / 2, CGRectGetMidY(bounds) - size.height / 2, size.width, size.height);
        panel.hidden = !expanded || !self.panel.isReady || suppressed;
        panel.userInteractionEnabled = expanded && self.panel.isReady && !suppressed;
        UIView *leading = get(self.element, "leadingView"), *trailing = get(self.element, "trailingView");
        leading.alpha = expanded ? 0 : 1; trailing.alpha = expanded ? 0 : 1;
        leading.userInteractionEnabled = !expanded; trailing.userInteractionEnabled = !expanded;
        if (expanded) {
            [container bringSubviewToFront:panel];
            LF27SyncEnclosingContainerRadius(container, YES);
        }

        if (mode != self.lastLoggedMode) {
            self.lastLoggedMode = mode;
            LF27WriteDiag(@"layout", expanded ? @"expanded-panel-visible" : @"compact-mode", @{
                @"layoutMode": @(mode),
                @"panelHidden": @(panel.hidden),
                @"containerW": @(CGRectGetWidth(bounds)),
                @"containerH": @(CGRectGetHeight(bounds)),
                @"panelW": @(size.width),
                @"panelH": @(size.height),
                @"tallRectCornerRadius": @(kLF27TallRectCornerRadius),
            });
        }

        if (!expanded) {
            if (self.lastSensorShadowVisible) {
                self.lastSensorShadowVisible = NO;
                [self.panel setSensorShadowApertureFrame:CGRectZero visible:NO];
            }
            return;
        }

        id provider = get(self.element, "viewProvider");
        id host = get(self.element, "layoutHost");
        const char *region = "sensorRegionObstructingViewProvider:inContentView:";
        const char *alternate = "sensorRegionInContentView:fromViewProvider:";
        if ((!object(host, region, @encode(CGRect), {"@", "@"}) && !object(host, alternate, @encode(CGRect), {"@", "@"})) ||
            !object(host, "viewProviderShouldMakeSensorShadowVisible:", "B", {"@"})) {
            id aperture = get(UIApplication.sharedApplication, "systemApertureControllerForMainDisplay");
            host = ivarObject(aperture, "_systemApertureViewController");
        }
        BOOL reverse = !object(host, region, @encode(CGRect), {"@", "@"});
        if (reverse) region = alternate;
        BOOL query = provider != nil && object(host, region, @encode(CGRect), {"@", "@"});
        BOOL visible = query && object(host, "viewProviderShouldMakeSensorShadowVisible:", "B", {"@"}) &&
            ((bool(*)(id, SEL, id))objc_msgSend)(host, sel_registerName("viewProviderShouldMakeSensorShadowVisible:"), provider);
        CGRect obstruction = CGRectZero;
        if (visible) obstruction = ((CGRect(*)(id, SEL, id, id))objc_msgSend)(host, sel_registerName(region), reverse ? panel : provider, reverse ? provider : panel);
        if (visible && (CGRectIsNull(obstruction) || CGRectIsInfinite(obstruction) || CGRectIsEmpty(obstruction) ||
            !std::isfinite(obstruction.origin.x) || !std::isfinite(obstruction.origin.y) ||
            !std::isfinite(obstruction.size.width) || !std::isfinite(obstruction.size.height))) visible = NO;
        self.lastSensorShadowVisible = visible;
        [self.panel setSensorShadowApertureFrame:obstruction visible:visible];
        if (!self.panel.isReady) { self.manager.presentationSuppressed = YES; [self.manager requestRefresh]; }
        if (visible && provider && object(host, "viewProviderSensorShadowOpacityFactor:", "d", {"@"})) {
            double factor = ((double(*)(id, SEL, id))objc_msgSend)(host, sel_registerName("viewProviderSensorShadowOpacityFactor:"), provider);
            if (std::isfinite(factor))
                for (CALayer *layer in panel.layer.sublayers)
                    if ([layer isKindOfClass:NSClassFromString(@"CAPortalLayer")])
                        layer.opacity = (float)fmax(0, fmin(1, factor));
        }
    } @catch (NSException *e) { LF27RecordException(@"layoutInContainer", e); }
}

- (void)dealloc {
    if (_observesPanel) {
        [_panel removeObserver:self forKeyPath:@"preferredContentSize" context:&gPanelKVO];
        [_panel removeObserver:self forKeyPath:@"expanded" context:&gPanelKVO];
    }
    invalidate(_alertAssertion, @"LF27 element released");
    [_panel.view removeFromSuperview];
}
@end

static id LF27CAProvider(NSBundle *bundle, NSString *name) {
    @try {
        Class cls = NSClassFromString(@"SBUISystemApertureCAPackageContentProvider");
        if (!method(cls, sel_registerName("initWithURL:"), "@", {"@"}) ||
            !method(cls, sel_registerName("setIntrinsicPackageSize:"), "v", {@encode(CGSize)}) ||
            !method(cls, sel_registerName("setState:animated:"), "B", {"@", "B"}) ||
            !method(cls, sel_registerName("providedView"), "@", {})) return nil;
        NSURL *url = [bundle URLForResource:name withExtension:@"ca"];
        if (!url) return nil;
        id provider = [(id<LF27PrivateInitializers>)[cls alloc] initWithURL:url];
        if (!provider) return nil;
        ((void(*)(id, SEL, CGSize))objc_msgSend)(provider, sel_registerName("setIntrinsicPackageSize:"), CGSizeMake(110.0 / 3.0, 110.0 / 3.0));
        if (![get(provider, "providedView") isKindOfClass:UIView.class]) return nil;
        return provider;
    } @catch (NSException *e) {
        LF27RecordException(@"caProvider", e);
        return nil;
    }
}

static void LF27UpdateCA(id provider, NSString *state) {
    if (object(provider, "setState:animated:", "B", {"@", "B"}))
        ((bool(*)(id, SEL, id, bool))objc_msgSend)(provider, sel_registerName("setState:animated:"), state, true);
}

static id LF27MainWindowScene(void) {
    id app = UIApplication.sharedApplication;
    const char *selectors[] = {"_mainDisplayWindowScene", "embeddedDisplayWindowScene", "activeDisplayWindowScene", "_windowScene"};
    for (unsigned i = 0; i < sizeof(selectors) / sizeof(selectors[0]); ++i) {
        id scene = get(app, selectors[i]);
        if (!scene) continue;
        if (object(scene, "isMainDisplayWindowScene", "B") && object(scene, "isExternalDisplayWindowScene", "B")) {
            if (LF27Policy::mainDisplay(boolean(scene, "isMainDisplayWindowScene"),
                                        boolean(scene, "isExternalDisplayWindowScene")))
                return scene;
            continue;
        }
        return scene;
    }
    return nil;
}

static id LF27ApertureController(void) {
    id app = UIApplication.sharedApplication;
    id controller = get(app, "systemApertureControllerForMainDisplay");
    if (object(controller, "registerElement:", "@", {"@"})) return controller;
    id scene = LF27MainWindowScene();
    id sceneController = get(scene, "systemApertureController");
    return object(sceneController, "registerElement:", "@", {"@"}) ? sceneController : nil;
}

@implementation LF27ActivityManager
- (instancetype)init {
    if ((self = [super init])) {
        LF27Policy::TorchState restored;
        if (LF27ReadSavedState(&restored)) _lastOn.restore(restored);
        _width = _lastOn.value.width;
        _savedIntensity = _lastOn.value.intensity;
    }
    return self;
}

- (void)scheduleTorchStateSave {
    [self.persistenceTimer invalidate];
    NSTimeInterval delay = MAX(0.0, _lastOn.deadline - NSProcessInfo.processInfo.systemUptime);
    __weak LF27ActivityManager *weakSelf = self;
    NSTimer *timer = [NSTimer timerWithTimeInterval:delay repeats:NO block:^(NSTimer *fired) {
        LF27ActivityManager *s = weakSelf;
        if (!s || s.persistenceTimer != fired) return;
        if (s->_lastOn.due(NSProcessInfo.processInfo.systemUptime)) [s flushTorchState];
        else [s scheduleTorchStateSave];
    }];
    timer.tolerance = LF27Policy::persistenceTolerance;
    self.persistenceTimer = timer;
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSDefaultRunLoopMode];
}

- (void)captureTorchState {
    double actual = 0;
    BOOL ready = self.started && !self.terminating && self.writesEnabled && LF27ActiveRegistration() &&
        self.state.panel.isReady && !LF27ElementSuppressed(self.element) && LF27ApertureController() &&
        self.state.container.window && self.state.container.window.screen == UIScreen.mainScreen &&
        boolean(self.torch, "isAvailable") && !boolean(self.torch, "isOverheated") &&
        [self readBrightness:&actual];
    if (_lastOn.observe({actual, self.width}, ready, NSProcessInfo.processInfo.systemUptime)) {
        self.savedIntensity = _lastOn.value.intensity;
        [self scheduleTorchStateSave];
    }
}

- (void)flushTorchState {
    [self.persistenceTimer invalidate];
    self.persistenceTimer = nil;
    if (!_lastOn.dirty) return;
    if (LF27WriteSavedState(_lastOn.value)) _lastOn.didSave();
    else NSLog(@"[LF27] Plugin last-on preferences sync failed; retained dirty snapshot");
}

- (void)policyEnvironmentChanged {
    if (!NSThread.isMainThread) {
        __weak LF27ActivityManager *weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf policyEnvironmentChanged]; });
        return;
    }
    if (!self.started) { [self start]; return; }
    double actual = 0;
    BOOL eligible = !self.terminating && self.writesEnabled && LF27ApertureController() &&
        boolean(self.torch, "isAvailable") && !boolean(self.torch, "isOverheated") &&
        [self readBrightness:&actual] && actual > 0;
    if (_recovery.consume(self.presentationSuppressed, eligible)) self.presentationSuppressed = NO;
    [self requestRefresh];
}

- (void)disableCoverage {
    if (!self.coveragePublished) return;
    self.coveragePublished = NO;
    BOOL published = LF27PublishBeamWidth(self.width, false);
    double actual = 0;
    if (published && !self.terminating && self.started && boolean(self.torch, "isAvailable") &&
        !boolean(self.torch, "isOverheated") && [self readBrightness:&actual] && actual > 0)
        [self setBrightness:actual];
}

- (void)start {
    if (self.started || self.terminating) return;
    @try {
        Class cls = NSClassFromString(@"SBUIFlashlightController");
        self.torch = get(cls, "sharedInstance");
        BOOL valid = object(self.torch, "level", "Q") && object(self.torch, "isAvailable", "B") &&
            object(self.torch, "isOverheated", "B") && object(self.torch, "_setFlashlightLevel:", "v", {"f"}) &&
            object(self.torch, "turnFlashlightOnForReason:", "v", {"@"}) && object(self.torch, "turnFlashlightOffForReason:", "v", {"@"}) &&
            object(self.torch, "addObserver:", "v", {"@"}) && object(self.torch, "removeObserver:", "v", {"@"});
        id hardware = ivarObject(self.torch, "_flashlight");
        valid = valid && object(hardware, "flashlightLevel", "f");
        id aperture = LF27ApertureController();
        NSString *elemError = nil;
        BOOL elemOK = LF27CreateElementClass(&elemError);
        if (!valid || !aperture || !elemOK) {
            NSString *why = !valid ? @"SBUIFlashlightController/_flashlight ABI unavailable"
                          : !aperture ? @"systemApertureControllerForMainDisplay not ready yet"
                          : (elemError ?: @"element class creation failed");
            if (++self.retries <= 30) {
                LF27WriteDiag(@"start-retry", why, @{@"retries": @(self.retries)});
                __weak LF27ActivityManager *weakSelf = self;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{ [weakSelf start]; });
            } else {
                LF27WriteDiag(@"start-failed", why, @{@"retries": @(self.retries)});
                NSLog(@"[LF27] Integration disabled: %@", why);
            }
            return;
        }
        NSString *hookError = nil;
        if (!LF27InstallHooks(&hookError)) {
            LF27WriteDiag(@"hooks-failed", hookError ?: @"hook installation failed", nil);
            NSLog(@"[LF27] Integration disabled: %@", hookError);
            return;
        }
        self.started = YES;
        self.writesEnabled = YES;
        LF27TorchBridgeConfigureBrightness(LF27BrightnessSet, LF27BrightnessRead, (__bridge void *)self);
        set(self.torch, "addObserver:", self);
        self.observedFlashlight = hardware;
        @try {
            [hardware addObserver:self forKeyPath:@"flashlightLevel" options:0 context:&gHardwareKVO];
            self.observingHardware = YES;
        } @catch (NSException *exception) {
            NSLog(@"[LF27] Hardware KVO unavailable: %@; setter and SBUI observer remain active", exception.name);
        }
        LF27PublishBeamWidth(self.width, false);
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), (__bridge const void *)self,
            LF27BackendChanged, CFSTR(LF27_STATUS_CHANNEL), nullptr, CFNotificationSuspensionBehaviorDeliverImmediately);
        LF27WriteDiag(@"started", @"SpringBoard integration active", nil);
        [self refresh];
    } @catch (NSException *e) {
        LF27RecordException(@"start-exception", e);
    }
}

- (bool)readBrightness:(double *)value {
    if (!value || !NSThread.isMainThread) return false;
    id hw = ivarObject(self.torch, "_flashlight");
    if (!object(hw, "flashlightLevel", "f")) return false;
    float actual = ((float(*)(id, SEL))objc_msgSend)(hw, sel_registerName("flashlightLevel"));
    if (!std::isfinite(actual) || actual < 0 || actual > 1) return false;
    *value = actual;
    return true;
}

- (bool)setBrightness:(double)value {
    if (!self.writesEnabled || !NSThread.isMainThread || !std::isfinite(value) || value < 0 || value > 1 ||
        !object(self.torch, "_setFlashlightLevel:", "v", {"f"}) ||
        (value > 0 && (!boolean(self.torch, "isAvailable") || boolean(self.torch, "isOverheated")))) return false;
    ((void(*)(id, SEL, float))objc_msgSend)(self.torch, sel_registerName("_setFlashlightLevel:"), (float)value);
    return true;
}

- (void)requestRefresh {
    if (!NSThread.isMainThread) {
        __weak LF27ActivityManager *weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf requestRefresh]; });
        return;
    }
    if (self.pendingRefresh || self.terminating) return;
    self.pendingRefresh = YES;
    __weak LF27ActivityManager *weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        LF27ActivityManager *s = weakSelf;
        s.pendingRefresh = NO;
        [s refresh];
    });
}

- (void)flashlightLevelDidChange:(unsigned long long)level {
    (void)level;
    if (self.applyingPanelWrite) return;
    [self requestRefresh];
}
- (void)flashlightAvailabilityDidChange:(bool)available {
    if (available) [self policyEnvironmentChanged]; else [self requestRefresh];
}
- (void)flashlightOverheatedDidChange:(bool)overheated {
    if (!overheated) [self policyEnvironmentChanged]; else [self requestRefresh];
}

- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)obj change:(NSDictionary *)change context:(void *)context {
    if (context == &gHardwareKVO) {
        if (!self.applyingPanelWrite) [self requestRefresh];
        return;
    }
    [super observeValueForKeyPath:key ofObject:obj change:change context:context];
}

- (void)refresh {
    if (!self.started || self.refreshing || self.terminating) return;
    self.refreshing = YES;
    @try {
        double brightness = 0;
        BOOL available = boolean(self.torch, "isAvailable") && !boolean(self.torch, "isOverheated");
        BOOL readable = [self readBrightness:&brightness];
        unsigned long long level = ((unsigned long long(*)(id, SEL))objc_msgSend)(self.torch, sel_registerName("level"));
        BOOL on = readable ? brightness > 0 : level != 0;
        if (readable) LF27TorchBridgeBrightnessDidChange(brightness);
        BOOL rising = readable && on && !self.wasOn;
        BOOL falling = readable && !on && self.wasOn;
        if (readable) self.wasOn = on;
        if (rising) { self.presentationSuppressed = NO; _recovery.newOnCycle(); }
        if (on || falling) self.powerOnDeadline = 0;
        if (falling) [self flushTorchState];

        LF27BackendStatus admission = {};
        BOOL backendBound = LF27ReadBackendStatus(&admission) && (admission.flags & LF27StatusBound) && admission.error == LF27ErrorNone;
        self.backendWasBound = backendBound;
        BOOL displayReady = LF27ApertureController() != nil;
        if (self.state && !self.state.panel.isReady) self.presentationSuppressed = YES;
        BOOL admitted = LF27Policy::canPresent(available, readable, self.writesEnabled, self.presentationSuppressed) && displayReady;
        if (!admitted && self.element) {
            self.presentationSuppressed = YES;
            [self dropElement:@"LF27 unavailable, non-main host or rejected panel"];
        }
        if (!on) [self disableCoverage];
        BOOL newRegistration = NO;
        if (admitted && on && !self.element) {
            LF27PanelController *panel = [[LF27PanelController alloc] initWithResourceBundle:self.bundle];
            [panel loadViewIfNeeded];
            id leading = panel.isReady ? LF27CAProvider(self.bundle, @"Flashlight-Leading-D83") : nil;
            id trailing = leading ? LF27CAProvider(self.bundle, @"Flashlight-Leading-Expanded-D83") : nil;
            id minimal = leading ? LF27CAProvider(self.bundle, @"Flashlight-Leading-D83") : nil;
            Class cpClass = NSClassFromString(@"SBUISystemApertureContentProvider");
            if (panel.isReady && leading && trailing &&
                method(cpClass, sel_registerName("setLeadingContentViewProvider:"), "v", {"@"}) &&
                method(cpClass, sel_registerName("setTrailingContentViewProvider:"), "v", {"@"})) {
                id cp = [[cpClass alloc] init];
                set(cp, "setLeadingContentViewProvider:", leading);
                set(cp, "setTrailingContentViewProvider:", trailing);
                set(cp, "setMinimalContentViewProvider:", minimal ?: leading);
                // Must pass an SAElementIdentifying object (not NSString) to initWithIdentifier:contentProvider:.
                id identifier = LF27MakeIdentifier();
                id element = [(id<LF27PrivateInitializers>)[gElementClass alloc] initWithIdentifier:identifier contentProvider:cp];
                if (!element) {
                    self.presentationSuppressed = YES;
                    LF27WriteDiag(@"element-init-nil", @"initWithIdentifier:contentProvider: returned nil", nil);
                } else {
                    LF27ElementState *state = [LF27ElementState new];
                    state.element = element; state.manager = self;
                    state.panel = panel; state.leading = leading; state.trailing = trailing; state.minimal = minimal;
                    panel.delegate = self;
                    objc_setAssociatedObject(element, &gStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    setInteger(element, "setMinimumSupportedLayoutMode:", 1);
                    setInteger(element, "setMaximumSupportedLayoutMode:", 3);
                    setInteger(element, "setPreferredLayoutMode:", 3);
                    [panel setExpanded:NO];
                    [panel addObserver:state forKeyPath:@"preferredContentSize" options:0 context:&gPanelKVO];
                    [panel addObserver:state forKeyPath:@"expanded" options:0 context:&gPanelKVO];
                    state.observesPanel = YES;
                    NSMutableArray *providers = [NSMutableArray arrayWithObjects:leading, trailing, nil];
                    if (minimal) [providers addObject:minimal];
                    for (id p in providers) {
                        UIView *view = get(p, "providedView");
                        view.userInteractionEnabled = YES;
                        [view addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:state action:@selector(tap:)]];
                    }
                    self.state = state;
                    self.element = element;
                    id host = LF27ApertureController();
                    self.registration = ((id(*)(id, SEL, id))objc_msgSend)(host, sel_registerName("registerElement:"), element);
                    newRegistration = LF27ActiveRegistration();
                    if (!newRegistration) {
                        self.presentationSuppressed = YES;
                        LF27WriteDiag(@"register-rejected", @"registerElement: returned invalid assertion", nil);
                        [self dropElement:@"LF27 host rejected registration"];
                    } else {
                        LF27WriteDiag(@"registered", @"Custom 27.3 Dynamic Island element registered", @{@"brightness": @(brightness), @"width": @(self.width)});
                        if (object(self.registration, "addInvalidationBlock:", "v", {"@?"})) {
                            __weak LF27ActivityManager *weakSelf = self; __weak id weakRegistration = self.registration;
                            void (^block)(id, NSString *) = ^(id assertion, NSString *reason) {
                                (void)assertion; (void)reason; id expected = weakRegistration;
                                dispatch_async(dispatch_get_main_queue(), ^{
                                    LF27ActivityManager *s = weakSelf;
                                    if (s && expected && s.registration == expected) {
                                        s.presentationSuppressed = YES;
                                        [s dropElement:@"LF27 host invalidated activity"];
                                    }
                                });
                            };
                            ((void(*)(id, SEL, id))objc_msgSend)(self.registration, sel_registerName("addInvalidationBlock:"), block);
                        }
                    }
                }
            } else {
                self.presentationSuppressed = YES;
                NSString *reason = panel.failureReason.localizedDescription
                    ?: (!leading ? @"leading CA provider nil" : !trailing ? @"trailing CA provider nil" : @"SBUISystemApertureContentProvider ABI mismatch");
                LF27WriteDiag(@"panel-create-failed", reason, nil);
                NSLog(@"[LF27] Native panel/CA provider refused; preserving stock activity: %@", reason);
            }
        }
        if (self.state) {
            BOOL suppressed = LF27ElementSuppressed(self.element);
            [self.state.panel updateIntensity:brightness width:self.width on:on available:available && readable && !suppressed];
            NSString *caState = !available ? @"unavailable" : on ? @"ON" : @"OFF";
            LF27UpdateCA(self.state.leading, caState);
            LF27UpdateCA(self.state.trailing, caState);
            if (self.state.minimal) LF27UpdateCA(self.state.minimal, caState);
            if (suppressed) {
                [self disableCoverage];
            } else if (on && LF27ActiveRegistration() && !self.coveragePublished) {
                if (LF27PublishBeamWidth(self.width, true)) {
                    self.coveragePublished = YES;
                    if (backendBound) [self setBrightness:brightness];
                }
            }
            if ((rising || newRegistration) && !suppressed && !self.state.alertAssertion) [self.state alert];
            [self captureTorchState];
            if (!on && !self.state.panel.expanded) [self dropElement:@"LF27 torch off"];
        }
        [self suppressStockIfReplaced];
    } @catch (NSException *e) {
        self.presentationSuppressed = YES;
        LF27RecordException(@"refresh-exception", e);
        [self dropElement:@"LF27 exception fail-safe"];
    } @finally {
        self.refreshing = NO;
    }
}

- (void)applyHardwareIntensity:(double)intensity width:(double)width {
    if (!self.started || self.terminating || !self.writesEnabled || !LF27ActiveRegistration() ||
        !self.state.panel.isReady || LF27ElementSuppressed(self.element)) return;
    if (!self.coveragePublished || fabs(width - self.lastHWWidth) >= 0.004) {
        if (LF27PublishBeamWidth(width, true)) self.coveragePublished = YES;
    }
    BOOL ok = NO;
    self.applyingPanelWrite = YES;
    @try {
        ok = LF27SetTorchBrightness(intensity);
    } @finally {
        self.applyingPanelWrite = NO;
    }
    if (!ok) {
        self.writesEnabled = NO;
        [self dropElement:@"LF27 continuous setter unavailable"];
        return;
    }
    self.lastHWIntensity = intensity;
    self.lastHWWidth = width;
    self.lastHWWriteTime = NSProcessInfo.processInfo.systemUptime;
    self.width = width;
}

- (void)panelRequestedIntensity:(double)intensity width:(double)width {
    @try {
        if (!self.started || self.terminating || !std::isfinite(intensity) || !std::isfinite(width) ||
            intensity < 0 || intensity > 1 || width < 0 || width > 1) return;
        if (intensity <= 0) {
            self.pendingHWFlush = NO;
            [self panelRequestedPower:NO];
            return;
        }
        if (!self.writesEnabled || !LF27ActiveRegistration() || !self.state.panel.isReady ||
            LF27ElementSuppressed(self.element) || !LF27ApertureController() ||
            !boolean(self.torch, "isAvailable") || boolean(self.torch, "isOverheated")) return;
        CFAbsoluteTime now = NSProcessInfo.processInfo.systemUptime;
        if (!self.wasOn && now > self.powerOnDeadline) return;

        self.width = width;
        if (now - self.lastAlertResetTime >= 0.5) {
            self.lastAlertResetTime = now;
            id alert = self.state.alertAssertion;
            if (object(alert, "resetAutomaticInvalidationTimer", "v"))
                ((void(*)(id, SEL))objc_msgSend)(alert, sel_registerName("resetAutomaticInvalidationTimer"));
        }
        if (now - self.lastDragCaptureTime >= 0.25) {
            self.lastDragCaptureTime = now;
            [self captureTorchState];
        }

        // Cap hardware/IPC writes to <= ~60Hz with guaranteed trailing flush so 120Hz CA visuals stay silky smooth.
        if (!self.coveragePublished || (now - self.lastHWWriteTime) >= 0.016) {
            self.pendingHWFlush = NO;
            [self applyHardwareIntensity:intensity width:width];
        } else {
            self.pendingHWIntensity = intensity;
            self.pendingHWWidth = width;
            if (!self.pendingHWFlush) {
                self.pendingHWFlush = YES;
                __weak LF27ActivityManager *weakSelf = self;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(18 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
                    LF27ActivityManager *s = weakSelf;
                    if (!s || !s.pendingHWFlush) return;
                    s.pendingHWFlush = NO;
                    [s applyHardwareIntensity:s.pendingHWIntensity width:s.pendingHWWidth];
                    [s captureTorchState];
                });
            }
        }
    } @catch (NSException *e) { LF27RecordException(@"panelRequestedIntensity", e); }
}

- (void)panelRequestedPower:(BOOL)on {
    @try {
        if (!self.started || self.terminating) return;
        self.pendingHWFlush = NO;
        if (!on) {
            [self captureTorchState]; [self flushTorchState]; self.powerOnDeadline = 0;
            if (LF27PublishBeamWidth(self.width, false)) self.coveragePublished = NO;
            set(self.torch, "turnFlashlightOffForReason:", @"LiquidFlashlight27 native panel");
            [self requestRefresh];
            return;
        }
        if (!self.writesEnabled || !LF27ActiveRegistration() || !self.state.panel.isReady ||
            LF27ElementSuppressed(self.element) || !LF27ApertureController() ||
            !boolean(self.torch, "isAvailable") || boolean(self.torch, "isOverheated")) return;
        if (LF27PublishBeamWidth(self.width, true)) self.coveragePublished = YES;
        self.powerOnDeadline = NSProcessInfo.processInfo.systemUptime + 0.5;
        set(self.torch, "turnFlashlightOnForReason:", @"LiquidFlashlight27 native panel");
        self.applyingPanelWrite = YES;
        BOOL ok = NO;
        @try {
            ok = LF27SetTorchBrightness(self.savedIntensity);
        } @finally {
            self.applyingPanelWrite = NO;
        }
        if (!ok) {
            self.writesEnabled = NO;
            [self dropElement:@"LF27 power-on setter rejected"];
        }
        [self requestRefresh];
    } @catch (NSException *e) { LF27RecordException(@"panelRequestedPower", e); }
}

- (void)dropElement:(NSString *)reason {
    @try {
        id old = self.registration; self.registration = nil;
        LF27ElementState *state = self.state; self.state = nil;
        state.settingLayout = YES;
        LF27AlertInvalidate(state, reason);
        [state.panel setExpanded:NO];
        [state.panel.view removeFromSuperview];
        state.panel.delegate = nil;
        invalidate(old, reason);
        self.element = nil;
        if (old) LF27WriteDiag(@"dropped", reason, nil);
        id stock = self.stockManager;
        if (old && stock && gOriginalStockLevel && object(self.torch, "level", "Q")) {
            unsigned long long level = ((unsigned long long(*)(id, SEL))objc_msgSend)(self.torch, sel_registerName("level"));
            gOriginalStockLevel(stock, sel_registerName("flashlightLevelDidChange:"), level);
        }
        if (!self.terminating && self.started) {
            double actual = 0;
            if (LF27PublishBeamWidth(self.width, false) && [self readBrightness:&actual] && actual > 0)
                [self setBrightness:actual];
        }
    } @catch (NSException *e) { LF27RecordException(@"dropElement", e); }
}

- (void)suppressStockIfReplaced {
    if (!LF27ActiveRegistration() || !self.state.panel.isReady) return;
    id token = ivarObject(self.stockManager, "_flashlightActivityAssertion");
    invalidate(token, @"LF27 verified custom activity owns presentation");
}

- (void)stop {
    if (self.terminating) return;
    // Capture while registration/panel and lifecycle admission are still intact.
    if (self.started) [self captureTorchState];
    [self flushTorchState]; // Synchronous: do not lose the pending debounce on exit.
    [self dropElement:@"LF27 SpringBoard lifecycle stop"];
    self.terminating = YES; self.started = NO;
    LF27WriteDiag(@"stopped", @"SpringBoard lifecycle stop", nil);
    CFNotificationCenterRemoveObserver(CFNotificationCenterGetDarwinNotifyCenter(), (__bridge const void *)self, CFSTR(LF27_STATUS_CHANNEL), nullptr);
    set(self.torch, "removeObserver:", self);
    if (self.observingHardware) {
        [self.observedFlashlight removeObserver:self forKeyPath:@"flashlightLevel" context:&gHardwareKVO];
        self.observingHardware = NO;
    }
    self.observedFlashlight = nil;
    LF27TorchBridgeConfigureBrightness(nullptr, nullptr, nullptr);
}
@end

static bool LF27BrightnessSet(double value, void *context) { return [(__bridge LF27ActivityManager *)context setBrightness:value]; }
static bool LF27BrightnessRead(double *value, void *context) { return [(__bridge LF27ActivityManager *)context readBrightness:value]; }

static void LF27HardwareSetter(id self, SEL cmd, float level) {
    gOriginalSetLevel(self, cmd, level);
    if (gManager && gManager.applyingPanelWrite) return;
    dispatch_async(dispatch_get_main_queue(), ^{ if (self == gManager.torch) [gManager requestRefresh]; });
}

static void LF27StockLevel(id self, SEL cmd, unsigned long long level) {
    gOriginalStockLevel(self, cmd, level);
    if (gManager) {
        gManager.stockManager = self;
        if (level > 0 && LF27ActiveRegistration() && gManager.state.panel.isReady)
            [gManager suppressStockIfReplaced];
    }
    if (gManager && gManager.applyingPanelWrite) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        gManager.stockManager = self;
        [gManager requestRefresh];
    });
}

static bool LF27InstallHooks(NSString **outError) {
    static bool tried = false, installed = false;
    if (tried) return installed;
    tried = true;
    Class torch = NSClassFromString(@"SBUIFlashlightController");
    Class stock = NSClassFromString(@"SBFlashlightActivityManager");
    SEL torchSEL = sel_registerName("_setFlashlightLevel:");
    SEL stockSEL = sel_registerName("flashlightLevelDidChange:");
    if (!method(torch, torchSEL, "v", {"f"})) {
        if (outError) *outError = @"SBUIFlashlightController _setFlashlightLevel: ABI mismatch";
        return false;
    }
    if (!LF27HookObjCMethod(torch, torchSEL, (IMP)LF27HardwareSetter, (IMP *)&gOriginalSetLevel)) {
        if (outError) *outError = @"Failed to hook SBUIFlashlightController _setFlashlightLevel:";
        return false;
    }
    if (method(stock, stockSEL, "v", {"Q"})) {
        LF27HookObjCMethod(stock, stockSEL, (IMP)LF27StockLevel, (IMP *)&gOriginalStockLevel);
    }
    // Optional iOS 27.3 TallRect (~72pt continuous corner radius) container hooks scoped strictly to our element.
    Class descCls = NSClassFromString(@"SBSAContainerViewDescription");
    SEL crSEL = sel_registerName("cornerRadius");
    if (descCls && method(descCls, crSEL, "d", {})) {
        LF27HookObjCMethod(descCls, crSEL, (IMP)LF27ContainerDescCornerRadius, (IMP *)&gOriginalContainerDescCornerRadius);
    }
    Class containerCls = NSClassFromString(@"SBSystemApertureContainerView");
    SEL idCR = sel_registerName("setIDCornerRadius:");
    SEL id0CR = sel_registerName("setID0CornerRadius:");
    if (containerCls && method(containerCls, idCR, "v", {"d"})) {
        LF27HookObjCMethod(containerCls, idCR, (IMP)LF27ContainerSetIDCornerRadius, (IMP *)&gOriginalContainerSetIDCornerRadius);
    }
    if (containerCls && method(containerCls, id0CR, "v", {"d"})) {
        LF27HookObjCMethod(containerCls, id0CR, (IMP)LF27ContainerSetID0CornerRadius, (IMP *)&gOriginalContainerSetID0CornerRadius);
    }
    installed = gOriginalSetLevel != nullptr;
    return installed;
}

extern "C" void LF27InstallIntegration(NSBundle *resourceBundle) {
    if (!resourceBundle) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
            gManager = [LF27ActivityManager new];
            gManager.bundle = resourceBundle;
            LF27WriteDiag(@"integration-install", @"LF27InstallIntegration entered", nil);
            NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
            [nc addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) { (void)n; [gManager start]; }];
            [nc addObserverForName:UISceneDidActivateNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) { (void)n; [gManager start]; [gManager requestRefresh]; }];
            [nc addObserverForName:UIApplicationWillTerminateNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) { (void)n; [gManager stop]; }];
            [gManager start];
        });
    });
}
