// Ning&bazik1337. iOS 17 SystemAperture compatibility host, not a UIWindow overlay.
#import "LF27Integration.h"
#import "LF27RuntimeABI.hpp"
#include "LF27StatePolicy.hpp"
#import "../frontend/LF27PanelController.h"
#import "../backend/LF27TorchBridge.h"
#import <UIKit/UIKit.h>
#include <dlfcn.h>
#include <cmath>
using namespace LF27ABI;
@protocol LF27PrivateInitializers
- (instancetype)initWithIdentifier:(NSString *)identifier contentProvider:(id)provider;
- (instancetype)initWithURL:(NSURL *)url;
@end
@class LF27ActivityManager;
@interface LF27ElementState : NSObject
@property(nonatomic,weak) id element;
@property(nonatomic,weak) LF27ActivityManager *manager;
@property(nonatomic,strong) LF27PanelController *panel;
@property(nonatomic,strong) id leading;
@property(nonatomic,strong) id trailing;
@property(nonatomic,weak) id activityHost;
@property(nonatomic,weak) id gestureHandler;
@property(nonatomic,weak) UIView *container;
@property(nonatomic,strong) id alertAssertion;
@property(nonatomic) BOOL settingLayout;
@property(nonatomic) BOOL observesPanel;
@property(nonatomic) BOOL hostSuppressed;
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
- (void)dropElement:(NSString *)reason;
- (void)captureTorchState;
- (void)flushTorchState;
- (void)policyEnvironmentChanged;
- (void)disableCoverage;
@end
static LF27ActivityManager *gManager;
static Class gElementClass;
static Class gElementBase;
static char gStateKey,gHardwareKVO,gPanelKVO;
static void (*gOriginalSetLevel)(id,SEL,float);
static void (*gOriginalStockLevel)(id,SEL,unsigned long long);
static void LF27HardwareSetter(id self,SEL cmd,float level);
static void LF27StockLevel(id self,SEL cmd,unsigned long long level);
static bool LF27BrightnessSet(double value,void *context);
static bool LF27BrightnessRead(double *value,void *context);
static bool LF27CreateElementClass(void);
static bool LF27InstallHooks(void);
static LF27ElementState *LF27State(id element);
static void LF27Layout(id element,UIView *container);
static void LF27AlertInvalidate(LF27ElementState *state,NSString *reason);
static bool LF27ActiveRegistration(void);
static id LF27MainWindowScene(void);
static bool LF27ElementSuppressed(id element);
static bool LF27ReadSavedState(LF27Policy::TorchState *out);
static bool LF27WriteSavedState(LF27Policy::TorchState value);
static bool LF27Number(id value,double *out);
static bool LF27CanShowLocked(id self,SEL cmd);
static bool LF27SuppressCoversheet(id self,SEL cmd);
static bool LF27FixedOrientation(id self,SEL cmd);
static bool LF27SuppressApp(id self,SEL cmd,NSString *bundle);
static void LF27SetSuppressed(id self,SEL cmd,bool suppressed);
static void LF27BackendChanged(CFNotificationCenterRef center,void *observer,CFStringRef name,const void *object,CFDictionaryRef info){
    (void)center;(void)observer;(void)name;(void)object;(void)info;
    dispatch_async(dispatch_get_main_queue(),^{[gManager requestRefresh];});
}

static LF27ElementState *LF27State(id element){return objc_getAssociatedObject(element,&gStateKey);}
static CFStringRef const gStateDomain=CFSTR("com.ning.liquidflashlight27.integration");
static bool LF27Number(id value,double *out){
    if(!value||!out||CFGetTypeID((__bridge CFTypeRef)value)!=CFNumberGetTypeID())return false;
    *out=[(NSNumber *)value doubleValue];return std::isfinite(*out);
}
static bool LF27ReadSavedState(LF27Policy::TorchState *out){
    if(!out)return false;
    id raw=CFBridgingRelease(CFPreferencesCopyValue(CFSTR("LastOnState"),gStateDomain,
        kCFPreferencesCurrentUser,kCFPreferencesAnyHost));
    if(![raw isKindOfClass:NSDictionary.class])return false;
    double schema=0;LF27Policy::TorchState s;
    if(!LF27Number(raw[@"schema"],&schema)||schema!=1||
       !LF27Number(raw[@"intensity"],&s.intensity)||!LF27Number(raw[@"width"],&s.width)||
       !LF27Policy::valid(s))return false;
    *out=s;return true;
}
static bool LF27WriteSavedState(LF27Policy::TorchState value){
    if(!LF27Policy::valid(value))return false;
    // Our plugin domain/key/schema ONLY; never write or invent Apple's torch preference keys.
    NSDictionary *record=@{@"schema":@1,@"intensity":@(value.intensity),@"width":@(value.width)};
    CFPreferencesSetValue(CFSTR("LastOnState"),(__bridge CFPropertyListRef)record,gStateDomain,
        kCFPreferencesCurrentUser,kCFPreferencesAnyHost);
    return CFPreferencesSynchronize(gStateDomain,kCFPreferencesCurrentUser,kCFPreferencesAnyHost);
}
static bool LF27ElementSuppressed(id element){
    return LF27State(element).hostSuppressed||boolean(element,"isSuppressed");
}
static bool LF27CanShowLocked(id,SEL){return true;}
static bool LF27SuppressCoversheet(id,SEL){return false;}
static bool LF27FixedOrientation(id,SEL){return false;}
static bool LF27SuppressApp(id self,SEL cmd,NSString *bundle){
    if(LF27Policy::cameraBundle(bundle.UTF8String))return true;
    Method m=class_getInstanceMethod(gElementBase,cmd);
    return m?((bool(*)(id,SEL,id))method_getImplementation(m))(self,cmd,bundle):false;
}
static void LF27SetSuppressed(id self,SEL cmd,bool suppressed){
    Method m=class_getInstanceMethod(gElementBase,cmd);
    ((void(*)(id,SEL,bool))method_getImplementation(m))(self,cmd,suppressed);
    LF27ElementState *state=LF27State(self);state.hostSuppressed=suppressed;
    if(suppressed)[state.manager flushTorchState];
    [state.manager requestRefresh];
}
static bool LF27ActiveRegistration(void){return boolean(gManager.registration,"isValid");}
static void LF27AlertInvalidate(LF27ElementState *state,NSString *reason){
    id token=state.alertAssertion;state.alertAssertion=nil;
    invalidate(token,reason);
}
static id LF27ActivityHost(id self,SEL){return LF27State(self).activityHost;}
static void LF27SetActivityHost(id self,SEL,id host){
    LF27ElementState *s=LF27State(self);s.activityHost=host;
    if(host && s.manager.wasOn)[s alert];
}
static id LF27GestureHost(id self,SEL){return LF27State(self).gestureHandler;}
static void LF27SetGestureHost(id self,SEL,id host){LF27State(self).gestureHandler=host;}
static bool LF27HasActivity(id,SEL){return true;}
static id LF27CustomView(id self,SEL){return LF27State(self).panel.view;}
static id LF27ClientIdentifier(id,SEL){return @"com.apple.springboard";}
static long long LF27CustomLayout(id,SEL){return 0;}
static long long LF27LayoutOptions(id,SEL){return 2;}
static bool LF27InhibitGesture(id self,SEL){return LF27State(self).panel.isExpanded;}
static void LF27SetLayoutMode(id self,SEL cmd,long long mode,long long reason){
    LF27ElementState *s=LF27State(self);
    if(mode!=3){[s.manager captureTorchState];[s.manager flushTorchState];}
    Method m=class_getInstanceMethod(gElementBase,cmd);
    ((void(*)(id,SEL,long long,long long))method_getImplementation(m))(self,cmd,mode,reason);
    if(!s)return;
    s.settingLayout=YES;
    if(s.panel.expanded!=(mode==3))[s.panel setExpanded:mode==3];
    s.settingLayout=NO;
    if(mode!=3)LF27AlertInvalidate(s,@"LF27 host collapsed");
    LF27Layout(self,s.container);
    if(mode!=3 && !s.manager.wasOn)[s.manager dropElement:@"LF27 off and collapsed"];
}
static void LF27Layout(id element,UIView *container){
    if(![container isKindOfClass:UIView.class])return;
    LF27ElementState *state=LF27State(element);
    [state layoutInContainer:container];
    [state.manager captureTorchState];
}
static void LF27DidLayout(id self,SEL cmd,UIView *container){
    Method m=class_getInstanceMethod(gElementBase,cmd);
    ((void(*)(id,SEL,id))method_getImplementation(m))(self,cmd,container);
    LF27Layout(self,container);
}
static void LF27WillTransition(id self,SEL cmd,CGSize size,UIView *container,id coordinator){
    Method m=class_getInstanceMethod(gElementBase,cmd);
    ((void(*)(id,SEL,CGSize,id,id))method_getImplementation(m))(self,cmd,size,container,coordinator);
    LF27Layout(self,container);
    // The host's transition coordinator already owns geometry animation timing.
    if([coordinator conformsToProtocol:@protocol(UIViewControllerTransitionCoordinator)]){
        __weak id weakElement=self;__weak UIView *weakContainer=container;
        [(id<UIViewControllerTransitionCoordinator>)coordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> context){
            (void)context;LF27Layout(weakElement,weakContainer);
        } completion:nil];
    }
}
static NSDirectionalEdgeInsets LF27Outsets(id self,SEL cmd,long long mode,NSDirectionalEdgeInsets suggested,NSDirectionalEdgeInsets maximum){
    LF27ElementState *s=LF27State(self);id host=get(self,"layoutHost");
    if(mode==3 && object(host,"edgeOutsetsForSize:",@encode(NSDirectionalEdgeInsets),{@encode(CGSize)})){
        CGSize size=s.panel.preferredContentSize;
        if(std::isfinite(size.width)&&std::isfinite(size.height)&&size.width>0&&size.height>0)
            return ((NSDirectionalEdgeInsets(*)(id,SEL,CGSize))objc_msgSend)(host,sel_registerName("edgeOutsetsForSize:"),size);
    }
    Method m=class_getInstanceMethod(gElementBase,cmd);
    return ((NSDirectionalEdgeInsets(*)(id,SEL,long long,NSDirectionalEdgeInsets,NSDirectionalEdgeInsets))method_getImplementation(m))(self,cmd,mode,suggested,maximum);
}
static bool LF27Concentric(id self,SEL cmd,id view,long long mode){
    if(view==LF27State(self).panel.view)return false;
    Method m=class_getInstanceMethod(gElementBase,cmd);
    return m?((bool(*)(id,SEL,id,long long))method_getImplementation(m))(self,cmd,view,mode):false;
}
static bool LF27CreateElementClass(void){
    if(gElementClass)return true;
    gElementBase=NSClassFromString(@"SBSystemApertureProvidedContentElement");
    struct Required {const char *name,*ret;std::initializer_list<const char *> args;};
    Required required[]={
        {"initWithIdentifier:contentProvider:","@",{"@","@"}},
        {"setLayoutMode:reason:","v",{"q","q"}},
        {"layoutHostContainerViewDidLayoutSubviews:","v",{"@"}},
        {"contentProviderWillTransitionToSize:inContainerView:transitionCoordinator:","v",{@encode(CGSize),"@","@"}},
        {"preferredEdgeOutsetsForLayoutMode:suggestedOutsets:maximumOutsets:",@encode(NSDirectionalEdgeInsets),{"q",@encode(NSDirectionalEdgeInsets),@encode(NSDirectionalEdgeInsets)}},
        {"setMinimumSupportedLayoutMode:","v",{"q"}},{"setMaximumSupportedLayoutMode:","v",{"q"}},
        {"setPreferredLayoutMode:","v",{"q"}},{"layoutHost","@",{}},{"leadingView","@",{}},{"trailingView","@",{}},
        {"clientIdentifier","@",{}},{"viewProvider","@",{}},{"layoutMode","q",{}},
        {"_canShowWhileLocked","B",{}},{"shouldSuppressElementWhileOnCoversheet","B",{}},
        {"systemApertureLayoutCustomizingOptions","q",{}}
    };
    for(const auto &r:required)if(!method(gElementBase,sel_registerName(r.name),r.ret,r.args))return false;
    const char *cameraSelector="shouldSuppressElementWhilePresentingAppWithBundleId:";
    if(class_getInstanceMethod(gElementBase,sel_registerName(cameraSelector))&&
       !method(gElementBase,sel_registerName(cameraSelector),"B",{"@"}))return false;
    if(class_getInstanceMethod(gElementBase,sel_registerName("setSuppressed:"))&&
       !method(gElementBase,sel_registerName("setSuppressed:"),"v",{"B"}))return false;
    // A colliding class means another implementation owns the name. Never mutate it.
    if(NSClassFromString(@"LF27ActivityElement"))return false;
    Class cls=objc_allocateClassPair(gElementBase,"LF27ActivityElement",0);
    if(!cls)return false;
    bool ok=true;
    auto add=[&](const char *name,IMP imp,const char *types){ok=class_addMethod(cls,sel_registerName(name),imp,types)&&ok;};
    auto overrideBase=[&](const char *name,IMP imp){Method m=class_getInstanceMethod(gElementBase,sel_registerName(name));if(!m){ok=false;return;}add(name,imp,method_getTypeEncoding(m));};
    add("hasActivityBehavior",(IMP)LF27HasActivity,"B@:");
    add("activityHost",(IMP)LF27ActivityHost,"@@:");add("setActivityHost:",(IMP)LF27SetActivityHost,"v@:@");
    add("gestureHandler",(IMP)LF27GestureHost,"@@:");add("setGestureHandler:",(IMP)LF27SetGestureHost,"v@:@");
    add("customView",(IMP)LF27CustomView,"@@:");
    overrideBase("clientIdentifier",(IMP)LF27ClientIdentifier);
    // Local element policy, not a forced system capability or global lockscreen hook.
    overrideBase("_canShowWhileLocked",(IMP)LF27CanShowLocked);
    overrideBase("shouldSuppressElementWhileOnCoversheet",(IMP)LF27SuppressCoversheet);
    if(protocolMethod(NSProtocolFromString(@"SBSystemApertureSuppressible"),cameraSelector,"B",{"@"}))
        add(cameraSelector,(IMP)LF27SuppressApp,"B@:@");
    if(method(gElementBase,sel_registerName("setSuppressed:"),"v",{"B"}))
        overrideBase("setSuppressed:",(IMP)LF27SetSuppressed);
    if(protocolMethod(NSProtocolFromString(@"SBSystemApertureLayoutCustomizing"),"isFixedInOrientation","B"))
        add("isFixedInOrientation",(IMP)LF27FixedOrientation,"B@:");
    add("systemApertureCustomLayout",(IMP)LF27CustomLayout,"q@:");
    overrideBase("systemApertureLayoutCustomizingOptions",(IMP)LF27LayoutOptions);
    add("inhibitSystemPanGesture",(IMP)LF27InhibitGesture,"B@:");add("inhibitSystemLongPressGesture",(IMP)LF27InhibitGesture,"B@:");
    overrideBase("setLayoutMode:reason:",(IMP)LF27SetLayoutMode);
    overrideBase("layoutHostContainerViewDidLayoutSubviews:",(IMP)LF27DidLayout);
    overrideBase("contentProviderWillTransitionToSize:inContainerView:transitionCoordinator:",(IMP)LF27WillTransition);
    overrideBase("preferredEdgeOutsetsForLayoutMode:suggestedOutsets:maximumOutsets:",(IMP)LF27Outsets);
    if(method(gElementBase,sel_registerName("isProvidedViewConcentric:inLayoutMode:"),"B",{"@","q"}))
        overrideBase("isProvidedViewConcentric:inLayoutMode:",(IMP)LF27Concentric);
    for(NSString *name in @[@"SAActivityBehavior",@"SBSystemApertureGestureCustomizing",@"SBSystemApertureContextProviding"]){
        Protocol *p=NSProtocolFromString(name);if(!p){ok=false;break;}class_addProtocol(cls,p);
    }
    if(!ok){objc_disposeClassPair(cls);return false;}
    objc_registerClassPair(cls);gElementClass=cls;return true;
}

@implementation LF27ElementState
- (void)requestExpanded:(BOOL)expanded {
    if(!self.element)return;
    if(!expanded)LF27AlertInvalidate(self,@"LF27 close requested");
    setInteger(self.element,"setPreferredLayoutMode:",expanded?3:2);
    id host=get(self.element,"layoutHost");
    set(host,"preferredLayoutModeDidInvalidateForLayoutSpecifier:",self.element);
    if(expanded){
        set(self.gestureHandler,"elementRequestsCancellingResizeGesture:",self.element);
    }else if(!self.manager.wasOn){[self.manager dropElement:@"LF27 dismissed while off"];}
}
- (void)alert {
    LF27AlertInvalidate(self,@"LF27 replace alert");
    id host=self.activityHost;
    if(object(host,"alertWithReason:implicitlyDismissable:","@",{"@","B"}))
        self.alertAssertion=((id(*)(id,SEL,id,bool))objc_msgSend)(host,sel_registerName("alertWithReason:implicitlyDismissable:"),@"LF27 system torch on",true);
    else if(object(host,"alertWithReason:","@",{"@"}))
        self.alertAssertion=((id(*)(id,SEL,id))objc_msgSend)(host,sel_registerName("alertWithReason:"),@"LF27 system torch on");
    id token=self.alertAssertion;
    if(!token)return; // No guessed replacement timer or forced host layout.
    if(object(token,"addInvalidationBlock:","v",{"@?"})){
        __weak LF27ElementState *weakSelf=self;__weak id weakToken=token;
        void (^block)(id,NSString *)=^(id assertion,NSString *reason){
            (void)assertion;(void)reason;id expected=weakToken;
            dispatch_async(dispatch_get_main_queue(),^{LF27ElementState *s=weakSelf;
                if(s && expected && s.alertAssertion==expected){s.alertAssertion=nil;[s requestExpanded:NO];}
            });
        };
        ((void(*)(id,SEL,id))objc_msgSend)(token,sel_registerName("addInvalidationBlock:"),block);
    }
    [self requestExpanded:YES];
}
- (void)tap:(UITapGestureRecognizer *)tap {
    if(tap.state==UIGestureRecognizerStateRecognized)[self requestExpanded:!self.panel.isExpanded];
}
- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)obj change:(NSDictionary *)change context:(void *)context {
    (void)change;
    if(context!=&gPanelKVO){[super observeValueForKeyPath:key ofObject:obj change:change context:context];return;}
    if(self.settingLayout)return;
    if([key isEqualToString:@"expanded"] && !self.panel.expanded && integer(self.element,"layoutMode")==3)
        [self requestExpanded:NO];
    id host=get(self.element,"layoutHost");
    set(host,"preferredEdgeOutsetsDidInvalidateForLayoutSpecifier:",self.element);
    [self.container setNeedsLayout];
}
- (void)layoutInContainer:(UIView *)container {
    self.container=container;
    BOOL expanded=integer(self.element,"layoutMode")==3;
    UIView *panel=self.panel.view;
    if(panel.superview!=container){[panel removeFromSuperview];[container addSubview:panel];}
    CGSize desired=self.panel.preferredContentSize;
    CGRect bounds=container.bounds;
    if(!std::isfinite(desired.width)||!std::isfinite(desired.height)||desired.width<=0||desired.height<=0||
       !std::isfinite(bounds.origin.x)||!std::isfinite(bounds.origin.y)||
       !std::isfinite(bounds.size.width)||!std::isfinite(bounds.size.height)||
       bounds.size.width<=0||bounds.size.height<=0){panel.hidden=YES;panel.userInteractionEnabled=NO;return;}
    BOOL displayAllowed=!container.window||container.window.screen==UIScreen.mainScreen;
    if(!displayAllowed){self.manager.presentationSuppressed=YES;[self.manager requestRefresh];}
    BOOL suppressed=LF27ElementSuppressed(self.element)||!displayAllowed;
    // Native host supplies safe geometry; no screen-sized touch catcher or hardcoded island frame.
    CGSize size=CGSizeMake(MIN(desired.width,CGRectGetWidth(bounds)),MIN(desired.height,CGRectGetHeight(bounds)));
    panel.frame=CGRectMake(CGRectGetMidX(bounds)-size.width/2,CGRectGetMidY(bounds)-size.height/2,size.width,size.height);
    panel.hidden=!expanded||!self.panel.isReady||suppressed;
    panel.userInteractionEnabled=expanded&&self.panel.isReady&&!suppressed;
    UIView *leading=get(self.element,"leadingView"),*trailing=get(self.element,"trailingView");
    leading.alpha=expanded?0:1;trailing.alpha=expanded?0:1;
    leading.userInteractionEnabled=!expanded;trailing.userInteractionEnabled=!expanded;
    if(expanded)[container bringSubviewToFront:panel];
    // Query real obstruction geometry in panel coordinates, never the complete island bounds.
    id provider=get(self.element,"viewProvider");
    id host=get(self.element,"layoutHost");
    const char *region="sensorRegionObstructingViewProvider:inContentView:";
    const char *alternate="sensorRegionInContentView:fromViewProvider:";
    if((!object(host,region,@encode(CGRect),{"@","@"})&&!object(host,alternate,@encode(CGRect),{"@","@"}))||
       !object(host,"viewProviderShouldMakeSensorShadowVisible:","B",{"@"})){
        id aperture=get(UIApplication.sharedApplication,"systemApertureControllerForMainDisplay");
        host=ivarObject(aperture,"_systemApertureViewController");
    }
    BOOL reverse=!object(host,region,@encode(CGRect),{"@","@"});
    if(reverse)region=alternate;
    BOOL query=object(host,region,@encode(CGRect),{"@","@"});
    BOOL visible=expanded&&query&&object(host,"viewProviderShouldMakeSensorShadowVisible:","B",{"@"})&&
        ((bool(*)(id,SEL,id))objc_msgSend)(host,sel_registerName("viewProviderShouldMakeSensorShadowVisible:"),provider);
    CGRect obstruction=CGRectZero;
    if(visible)obstruction=((CGRect(*)(id,SEL,id,id))objc_msgSend)(host,sel_registerName(region),reverse?panel:provider,reverse?provider:panel);
    if(visible&&(CGRectIsNull(obstruction)||CGRectIsInfinite(obstruction)||CGRectIsEmpty(obstruction)||
       !std::isfinite(obstruction.origin.x)||!std::isfinite(obstruction.origin.y)||
       !std::isfinite(obstruction.size.width)||!std::isfinite(obstruction.size.height)))visible=NO;
    [self.panel setSensorShadowApertureFrame:obstruction visible:visible];
    if(!self.panel.isReady){self.manager.presentationSuppressed=YES;[self.manager requestRefresh];}
    if(visible && object(host,"viewProviderSensorShadowOpacityFactor:","d",{"@"})){
        double factor=((double(*)(id,SEL,id))objc_msgSend)(host,sel_registerName("viewProviderSensorShadowOpacityFactor:"),provider);
        if(std::isfinite(factor))for(CALayer *layer in panel.layer.sublayers)
            if([layer isKindOfClass:NSClassFromString(@"CAPortalLayer")])layer.opacity=(float)fmax(0,fmin(1,factor));
    }
}
- (void)dealloc {
    if(_observesPanel){[_panel removeObserver:self forKeyPath:@"preferredContentSize" context:&gPanelKVO];[_panel removeObserver:self forKeyPath:@"expanded" context:&gPanelKVO];}
    invalidate(_alertAssertion,@"LF27 element released");
    [_panel.view removeFromSuperview];
}
@end

static id LF27CAProvider(NSBundle *bundle,NSString *name){
    Class cls=NSClassFromString(@"SBUISystemApertureCAPackageContentProvider");
    if(!method(cls,sel_registerName("initWithURL:"),"@",{"@"})||
       !method(cls,sel_registerName("setIntrinsicPackageSize:"),"v",{@encode(CGSize)})||
       !method(cls,sel_registerName("setState:animated:"),"B",{"@","B"})||
       !method(cls,sel_registerName("providedView"),"@",{}))return nil;
    NSURL *url=[bundle URLForResource:name withExtension:@"ca"];
    if(!url)return nil;
    id provider=[(id<LF27PrivateInitializers>)[cls alloc] initWithURL:url];
    if(!provider)return nil;
    // Original 110px canvas at the native package's 3x scale (reference 0x12ca0).
    ((void(*)(id,SEL,CGSize))objc_msgSend)(provider,sel_registerName("setIntrinsicPackageSize:"),CGSizeMake(110.0/3.0,110.0/3.0));
    if(![get(provider,"providedView") isKindOfClass:UIView.class])return nil;
    return provider;
}
static void LF27UpdateCA(id provider,NSString *state){
    if(object(provider,"setState:animated:","B",{"@","B"}))
        ((bool(*)(id,SEL,id,bool))objc_msgSend)(provider,sel_registerName("setState:animated:"),state,true);
}
static id LF27MainWindowScene(void){
    id scene=get(UIApplication.sharedApplication,"_windowScene");
    if(!object(scene,"isMainDisplayWindowScene","B")||!object(scene,"isExternalDisplayWindowScene","B"))return nil;
    return LF27Policy::mainDisplay(boolean(scene,"isMainDisplayWindowScene"),
        boolean(scene,"isExternalDisplayWindowScene"))?scene:nil;
}
static id LF27ApertureController(void){
    id scene=LF27MainWindowScene();if(!scene)return nil;
    id controller=get(UIApplication.sharedApplication,"systemApertureControllerForMainDisplay");
    id sceneController=get(scene,"systemApertureController");
    if(controller&&sceneController&&controller!=sceneController)return nil;
    if(!controller)controller=sceneController;
    // Query an existing main-display host only; never create a host/window or force support.
    return object(controller,"registerElement:","@",{"@"})?controller:nil;
}

@implementation LF27ActivityManager
- (instancetype)init {
    if((self=[super init])){
        LF27Policy::TorchState restored;
        if(LF27ReadSavedState(&restored))_lastOn.restore(restored);
        _width=_lastOn.value.width;_savedIntensity=_lastOn.value.intensity;
    }
    return self;
}
- (void)scheduleTorchStateSave {
    [self.persistenceTimer invalidate];
    NSTimeInterval delay=MAX(0.0,_lastOn.deadline-NSProcessInfo.processInfo.systemUptime);
    __weak LF27ActivityManager *weakSelf=self;
    NSTimer *timer=[NSTimer timerWithTimeInterval:delay repeats:NO block:^(NSTimer *fired){
        LF27ActivityManager *s=weakSelf;
        if(!s||s.persistenceTimer!=fired)return;
        if(s->_lastOn.due(NSProcessInfo.processInfo.systemUptime))[s flushTorchState];
        else [s scheduleTorchStateSave];
    }];
    timer.tolerance=LF27Policy::persistenceTolerance;
    self.persistenceTimer=timer;
    // Native 27 uses a scheduled, non-repeating timer (default run-loop mode).
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSDefaultRunLoopMode];
}
- (void)captureTorchState {
    LF27BackendStatus status={};double actual=0;
    BOOL ready=self.started&&!self.terminating&&self.writesEnabled&&LF27ActiveRegistration()&&
        self.state.panel.isReady&&!LF27ElementSuppressed(self.element)&&LF27ApertureController()&&
        self.state.container.window&&self.state.container.window.screen==UIScreen.mainScreen&&
        boolean(self.torch,"isAvailable")&&!boolean(self.torch,"isOverheated")&&
        LF27ReadBackendStatus(&status)&&(status.flags&LF27StatusBound)&&status.error==LF27ErrorNone&&
        [self readBrightness:&actual];
    if(_lastOn.observe({actual,self.width},ready,NSProcessInfo.processInfo.systemUptime)){
        self.savedIntensity=_lastOn.value.intensity;[self scheduleTorchStateSave];
    }
}
- (void)flushTorchState {
    [self.persistenceTimer invalidate];self.persistenceTimer=nil;
    if(!_lastOn.dirty)return;
    // Flush the last admitted observation, never an OFF/NaN/unready/requested brightness.
    if(LF27WriteSavedState(_lastOn.value))_lastOn.didSave();
    else NSLog(@"[LF27] Plugin last-on preferences sync failed; retained dirty snapshot");
}
- (void)policyEnvironmentChanged {
    if(!NSThread.isMainThread){__weak LF27ActivityManager *weakSelf=self;
        dispatch_async(dispatch_get_main_queue(),^{[weakSelf policyEnvironmentChanged];});return;}
    if(!self.started){[self start];return;}
    LF27BackendStatus status={};double actual=0;
    BOOL eligible=!self.terminating&&self.writesEnabled&&LF27ApertureController()&&
        boolean(self.torch,"isAvailable")&&!boolean(self.torch,"isOverheated")&&
        [self readBrightness:&actual]&&actual>0&&
        LF27ReadBackendStatus(&status)&&(status.flags&LF27StatusBound)&&status.error==LF27ErrorNone;
    if(_recovery.consume(self.presentationSuppressed,eligible))self.presentationSuppressed=NO;
    [self requestRefresh];
}
- (void)disableCoverage {
    if(!self.coveragePublished)return;
    self.coveragePublished=NO;
    BOOL published=LF27PublishBeamWidth(self.width,false);double actual=0;
    // Re-enter SBUI with a fresh observed level; never retain ISP this, or OFF -> ON.
    if(published&&!self.terminating&&self.started&&boolean(self.torch,"isAvailable")&&
       !boolean(self.torch,"isOverheated")&&[self readBrightness:&actual]&&actual>0)
        [self setBrightness:actual];
}
- (void)start {
    if(self.started||self.terminating)return;
    Class cls=NSClassFromString(@"SBUIFlashlightController");
    self.torch=get(cls,"sharedInstance");
    BOOL valid=object(self.torch,"level","Q") && object(self.torch,"isAvailable","B") &&
        object(self.torch,"isOverheated","B") && object(self.torch,"_setFlashlightLevel:","v",{"f"}) &&
        object(self.torch,"turnFlashlightOnForReason:","v",{"@"}) && object(self.torch,"turnFlashlightOffForReason:","v",{"@"}) &&
        object(self.torch,"addObserver:","v",{"@"}) && object(self.torch,"removeObserver:","v",{"@"});
    id hardware=ivarObject(self.torch,"_flashlight");
    valid=valid&&object(hardware,"flashlightLevel","f");
    if(!valid || !LF27ApertureController() || !LF27CreateElementClass()){
        if(++self.retries<=20){__weak LF27ActivityManager *weakSelf=self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC/2),dispatch_get_main_queue(),^{[weakSelf start];});
        }else NSLog(@"[LF27] Integration disabled: missing verified SBUI/SystemAperture ABI");
        return;
    }
    if(!LF27InstallHooks()){NSLog(@"[LF27] Integration disabled: verified interception unavailable");return;}
    self.started=YES;self.writesEnabled=YES;
    LF27TorchBridgeConfigureBrightness(LF27BrightnessSet,LF27BrightnessRead,(__bridge void *)self);
    set(self.torch,"addObserver:",self);
    self.observedFlashlight=hardware;
    @try{[hardware addObserver:self forKeyPath:@"flashlightLevel" options:0 context:&gHardwareKVO];self.observingHardware=YES;}
    @catch(NSException *exception){NSLog(@"[LF27] Hardware KVO unavailable: %@; setter and SBUI observer remain active",exception.name);}
    // LF27TorchBridge is the sole beam channel writer. Do not own/register another token here.
    if(!LF27PublishBeamWidth(self.width,false))self.writesEnabled=NO;
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),(__bridge const void *)self,LF27BackendChanged,CFSTR(LF27_STATUS_CHANNEL),nullptr,CFNotificationSuspensionBehaviorDeliverImmediately);
    [self refresh];
}
- (bool)readBrightness:(double *)value {
    if(!value||!NSThread.isMainThread)return false;
    // Fetch a fresh strong object each time. Never keep a mediaserver/ISP device pointer.
    id hw=ivarObject(self.torch,"_flashlight");
    if(!object(hw,"flashlightLevel","f"))return false;
    float actual=((float(*)(id,SEL))objc_msgSend)(hw,sel_registerName("flashlightLevel"));
    if(!std::isfinite(actual)||actual<0||actual>1)return false;
    *value=actual;return true;
}
- (bool)setBrightness:(double)value {
    if(!self.writesEnabled||!NSThread.isMainThread||!std::isfinite(value)||value<0||value>1 ||
       !object(self.torch,"_setFlashlightLevel:","v",{"f"})||
       (value>0&&(!boolean(self.torch,"isAvailable")||boolean(self.torch,"isOverheated"))))return false;
    // Deliberately no identical-value fast path: width needs a fresh real system torch call.
    ((void(*)(id,SEL,float))objc_msgSend)(self.torch,sel_registerName("_setFlashlightLevel:"),(float)value);
    return true; // Dispatch acceptance only, never an ISP/hardware-success claim.
}
- (void)requestRefresh {
    if(!NSThread.isMainThread){__weak LF27ActivityManager *weakSelf=self;dispatch_async(dispatch_get_main_queue(),^{[weakSelf requestRefresh];});return;}
    if(self.pendingRefresh||self.terminating)return;
    self.pendingRefresh=YES;__weak LF27ActivityManager *weakSelf=self;
    dispatch_async(dispatch_get_main_queue(),^{LF27ActivityManager *s=weakSelf;s.pendingRefresh=NO;[s refresh];});
}
- (void)flashlightLevelDidChange:(unsigned long long)level {(void)level;[self requestRefresh];}
- (void)flashlightAvailabilityDidChange:(bool)available {
    if(available)[self policyEnvironmentChanged];else [self requestRefresh];
}
- (void)flashlightOverheatedDidChange:(bool)overheated {
    if(!overheated)[self policyEnvironmentChanged];else [self requestRefresh];
}
- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)obj change:(NSDictionary *)change context:(void *)context {
    if(context==&gHardwareKVO){[self requestRefresh];return;}
    [super observeValueForKeyPath:key ofObject:obj change:change context:context];
}
- (void)refresh {
    if(!self.started||self.refreshing||self.terminating)return;
    self.refreshing=YES;
    double brightness=0;
    BOOL available=boolean(self.torch,"isAvailable")&&!boolean(self.torch,"isOverheated");
    BOOL readable=[self readBrightness:&brightness];
    unsigned long long level=((unsigned long long(*)(id,SEL))objc_msgSend)(self.torch,sel_registerName("level"));
    BOOL on=readable?brightness>0:level!=0;
    if(readable)LF27TorchBridgeBrightnessDidChange(brightness);
    BOOL rising=readable&&on&&!self.wasOn,falling=readable&&!on&&self.wasOn;
    if(readable)self.wasOn=on;
    if(rising){self.presentationSuppressed=NO;_recovery.newOnCycle();}
    if(on||falling)self.powerOnDeadline=0;
    if(falling)[self flushTorchState]; // OFF must never replace a legal last-on snapshot.
    LF27BackendStatus admission={};
    BOOL backendBound=LF27ReadBackendStatus(&admission)&&(admission.flags&LF27StatusBound)&&admission.error==LF27ErrorNone;
    BOOL recoveredBackend=backendBound&&!self.backendWasBound;self.backendWasBound=backendBound;
    BOOL displayReady=LF27ApertureController()!=nil;
    if(recoveredBackend&&self.presentationSuppressed)[self policyEnvironmentChanged];
    if(self.state && !self.state.panel.isReady)self.presentationSuppressed=YES;
    BOOL admitted=LF27Policy::canPresent(available,readable,self.writesEnabled,backendBound,self.presentationSuppressed)&&displayReady;
    if(!admitted&&self.element){
        self.presentationSuppressed=YES;
        [self dropElement:@"LF27 unavailable, backend/error, non-main host or rejected panel"];
    }
    if(!on)[self disableCoverage];
    BOOL newRegistration=NO;
    if(admitted && on && !self.element){
        LF27PanelController *panel=[[LF27PanelController alloc] initWithResourceBundle:self.bundle];
        [panel loadViewIfNeeded];
        id leading=panel.isReady?LF27CAProvider(self.bundle,@"Flashlight-Leading-D83"):nil;
        id trailing=leading?LF27CAProvider(self.bundle,@"Flashlight-Leading-Expanded-D83"):nil;
        Class cpClass=NSClassFromString(@"SBUISystemApertureContentProvider");
        if(panel.isReady && leading && trailing &&
           method(cpClass,sel_registerName("setLeadingContentViewProvider:"),"v",{"@"}) &&
           method(cpClass,sel_registerName("setTrailingContentViewProvider:"),"v",{"@"})){
            id cp=[[cpClass alloc] init];set(cp,"setLeadingContentViewProvider:",leading);set(cp,"setTrailingContentViewProvider:",trailing);
            set(cp,"setMinimalContentViewProvider:",leading);
            id element=[(id<LF27PrivateInitializers>)[gElementClass alloc] initWithIdentifier:@"com.ning.liquidflashlight27.activity" contentProvider:cp];
            LF27ElementState *state=[LF27ElementState new];state.element=element;state.manager=self;
            state.panel=panel;state.leading=leading;state.trailing=trailing;panel.delegate=self;
            objc_setAssociatedObject(element,&gStateKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            setInteger(element,"setMinimumSupportedLayoutMode:",1);setInteger(element,"setMaximumSupportedLayoutMode:",3);setInteger(element,"setPreferredLayoutMode:",2);
            [panel setExpanded:NO];
            [panel addObserver:state forKeyPath:@"preferredContentSize" options:0 context:&gPanelKVO];
            [panel addObserver:state forKeyPath:@"expanded" options:0 context:&gPanelKVO];state.observesPanel=YES;
            for(id p in @[leading,trailing]){
                UIView *view=get(p,"providedView");view.userInteractionEnabled=YES;
                [view addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:state action:@selector(tap:)]];
            }
            self.state=state;self.element=element;
            id host=LF27ApertureController();
            self.registration=((id(*)(id,SEL,id))objc_msgSend)(host,sel_registerName("registerElement:"),element);
            newRegistration=LF27ActiveRegistration();
            if(!newRegistration){self.presentationSuppressed=YES;[self dropElement:@"LF27 host rejected registration"];}
            else if(object(self.registration,"addInvalidationBlock:","v",{"@?"})){
                __weak LF27ActivityManager *weakSelf=self;__weak id weakRegistration=self.registration;
                void (^block)(id,NSString *)=^(id assertion,NSString *reason){
                    (void)assertion;(void)reason;id expected=weakRegistration;
                    dispatch_async(dispatch_get_main_queue(),^{LF27ActivityManager *s=weakSelf;
                        if(s && expected && s.registration==expected){s.presentationSuppressed=YES;[s dropElement:@"LF27 host invalidated activity"];}
                    });
                };
                ((void(*)(id,SEL,id))objc_msgSend)(self.registration,sel_registerName("addInvalidationBlock:"),block);
            }
        }else {
            self.presentationSuppressed=YES;
            NSLog(@"[LF27] Native panel/CA provider refused; preserving stock activity: %@",panel.failureReason);
        }
    }
    if(self.state){
        BOOL suppressed=LF27ElementSuppressed(self.element);
        [self.state.panel updateIntensity:brightness width:self.width on:on available:available&&readable&&backendBound&&!suppressed];
        NSString *caState=!available?@"unavailable":on?@"ON":@"OFF";
        LF27UpdateCA(self.state.leading,caState);LF27UpdateCA(self.state.trailing,caState);
        if(suppressed)[self disableCoverage];
        else if(on&&LF27ActiveRegistration()&&!self.coveragePublished){
            if(LF27PublishBeamWidth(self.width,true)){
                self.coveragePublished=YES;
                if(![self setBrightness:brightness]){self.writesEnabled=NO;[self dropElement:@"LF27 admitted setter rejected"];}
            }else {self.writesEnabled=NO;[self dropElement:@"LF27 admitted beam publish failed"];}
        }
        if((rising||newRegistration)&&!suppressed)[self.state alert];
        [self captureTorchState];
        if(!on && !self.state.panel.expanded)[self dropElement:@"LF27 torch off"];
    }
    [self suppressStockIfReplaced];self.refreshing=NO;
}
- (void)panelRequestedIntensity:(double)intensity width:(double)width {
    if(!self.started||self.terminating||!std::isfinite(intensity)||!std::isfinite(width)||
       intensity<0||intensity>1||width<0||width>1)return;
    if(intensity<=0){[self panelRequestedPower:NO];return;}
    if(!self.writesEnabled||!LF27ActiveRegistration()||!self.state.panel.isReady||
       LF27ElementSuppressed(self.element)||!LF27ApertureController()||
       !boolean(self.torch,"isAvailable")||boolean(self.torch,"isOverheated"))return;
    LF27BackendStatus status={};
    BOOL backendBound=LF27ReadBackendStatus(&status)&&(status.flags&LF27StatusBound)&&status.error==LF27ErrorNone;
    // This applies to intensity-only/same-width requests too, not just horizontal movement.
    if(!backendBound){self.presentationSuppressed=YES;[self dropElement:@"LF27 backend no longer admitted"];return;}
    // The frontend issues explicit power-ON before its first intensity request. Never re-ON here.
    if(!self.wasOn&&NSProcessInfo.processInfo.systemUptime>self.powerOnDeadline)return;
    [self captureTorchState];
    id alert=self.state.alertAssertion;
    if(object(alert,"resetAutomaticInvalidationTimer","v"))
        ((void(*)(id,SEL))objc_msgSend)(alert,sel_registerName("resetAutomaticInvalidationTimer"));
    if(!LF27PublishBeamWidth(width,true)){
        NSLog(@"[LF27] Beam notify failed; torch setter not issued");return;
    }
    self.coveragePublished=YES;
    // No equal-brightness shortcut: a width change must reach the verified FLOAT SBUI setter.
    if(!LF27SetTorchBrightness(intensity)){
        self.writesEnabled=NO;[self dropElement:@"LF27 continuous setter unavailable"];return;
    }
    self.width=width; // Admitted width, not an ISP acknowledgement. Brightness stays observed-only.
    [self requestRefresh];
}
- (void)panelRequestedPower:(BOOL)on {
    if(!self.started||self.terminating)return;
    if(!on){
        [self captureTorchState];[self flushTorchState];self.powerOnDeadline=0;
        if(LF27PublishBeamWidth(self.width,false))self.coveragePublished=NO;
        // A failing beam channel must NEVER block the user's safe native OFF command.
        set(self.torch,"turnFlashlightOffForReason:",@"LiquidFlashlight27 native panel");
        [self requestRefresh];return;
    }
    LF27BackendStatus status={};
    if(!self.writesEnabled||!LF27ActiveRegistration()||!self.state.panel.isReady||
       LF27ElementSuppressed(self.element)||!LF27ApertureController()||
       !boolean(self.torch,"isAvailable")||boolean(self.torch,"isOverheated")||
       !LF27ReadBackendStatus(&status)||!(status.flags&LF27StatusBound)||status.error!=LF27ErrorNone)return;
    if(!LF27PublishBeamWidth(self.width,true))return;
    self.coveragePublished=YES;self.powerOnDeadline=NSProcessInfo.processInfo.systemUptime+0.5;
    // Loading preferences never powers on; only this explicit user command restores intensity.
    set(self.torch,"turnFlashlightOnForReason:",@"LiquidFlashlight27 native panel");
    if(!LF27SetTorchBrightness(self.savedIntensity)){
        self.writesEnabled=NO;[self dropElement:@"LF27 power-on setter rejected"];
    }
    [self requestRefresh];
}
- (void)dropElement:(NSString *)reason {
    id old=self.registration;self.registration=nil;
    LF27ElementState *state=self.state;self.state=nil;
    state.settingLayout=YES;LF27AlertInvalidate(state,reason);
    [state.panel setExpanded:NO];[state.panel.view removeFromSuperview];state.panel.delegate=nil;
    invalidate(old,reason);self.element=nil;
    id stock=self.stockManager;
    if(old && stock && gOriginalStockLevel && object(self.torch,"level","Q")){
        unsigned long long level=((unsigned long long(*)(id,SEL))objc_msgSend)(self.torch,sel_registerName("level"));
        gOriginalStockLevel(stock,sel_registerName("flashlightLevelDidChange:"),level);
    }
    // Never cycle the light to make a new beam appear. Restore through a fresh setter.
    if(!self.terminating && self.started){
        double actual=0;
        if(LF27PublishBeamWidth(self.width,false)&&[self readBrightness:&actual]&&actual>0)
            [self setBrightness:actual];
    }
}
- (void)suppressStockIfReplaced {
    if(!LF27ActiveRegistration()||!self.state.panel.isReady)return;
    id token=ivarObject(self.stockManager,"_flashlightActivityAssertion");
    // Preserve native unavailable/overheat alert assertion and all system torch behavior.
    invalidate(token,@"LF27 verified custom activity owns presentation");
}
- (void)stop {
    if(self.terminating)return;
    // Capture while registration/panel and lifecycle admission are still intact.
    if(self.started)[self captureTorchState];
    [self flushTorchState]; // Synchronous: do not lose the pending debounce on exit.
    [self dropElement:@"LF27 SpringBoard lifecycle stop"];
    self.terminating=YES;self.started=NO;
    CFNotificationCenterRemoveObserver(CFNotificationCenterGetDarwinNotifyCenter(),(__bridge const void *)self,CFSTR(LF27_STATUS_CHANNEL),nullptr);
    set(self.torch,"removeObserver:",self);
    if(self.observingHardware){
        [self.observedFlashlight removeObserver:self forKeyPath:@"flashlightLevel" context:&gHardwareKVO];self.observingHardware=NO;
    }
    self.observedFlashlight=nil;
    LF27TorchBridgeConfigureBrightness(nullptr,nullptr,nullptr);
}
@end

static bool LF27BrightnessSet(double value,void *context){return [(__bridge LF27ActivityManager *)context setBrightness:value];}
static bool LF27BrightnessRead(double *value,void *context){return [(__bridge LF27ActivityManager *)context readBrightness:value];}
static void LF27HardwareSetter(id self,SEL cmd,float level){
    gOriginalSetLevel(self,cmd,level);
    // Do not turn requested brightness into an observed hardware value.
    dispatch_async(dispatch_get_main_queue(),^{if(self==gManager.torch)[gManager requestRefresh];});
}
static void LF27StockLevel(id self,SEL cmd,unsigned long long level){
    gOriginalStockLevel(self,cmd,level);
    dispatch_async(dispatch_get_main_queue(),^{gManager.stockManager=self;[gManager requestRefresh];});
}
static bool LF27InstallHooks(void){
    static bool tried=false,installed=false;
    if(tried)return installed;tried=true;
    Class torch=NSClassFromString(@"SBUIFlashlightController");
    Class stock=NSClassFromString(@"SBFlashlightActivityManager");
    SEL torchSEL=sel_registerName("_setFlashlightLevel:"),stockSEL=sel_registerName("flashlightLevelDidChange:");
    if(!method(torch,torchSEL,"v",{"f"})||!method(stock,stockSEL,"v",{"Q"}))return false;
    typedef void (*Hook)(Class,SEL,IMP,IMP *);
    Hook hook=(Hook)dlsym(RTLD_DEFAULT,"MSHookMessageEx");
    if(!hook)return false;
    // Neither an inherited method object nor a UIKit/global method is directly replaced.
    hook(torch,torchSEL,(IMP)LF27HardwareSetter,(IMP *)&gOriginalSetLevel);
    if(!gOriginalSetLevel)return false;
    hook(stock,stockSEL,(IMP)LF27StockLevel,(IMP *)&gOriginalStockLevel);
    installed=gOriginalStockLevel!=nullptr;return installed;
}
extern "C" void LF27InstallIntegration(NSBundle *resourceBundle){
    if(!resourceBundle)return;
    dispatch_async(dispatch_get_main_queue(),^{
        static dispatch_once_t once;dispatch_once(&once,^{
            if(![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"])return;
            gManager=[LF27ActivityManager new];gManager.bundle=resourceBundle;
            NSNotificationCenter *nc=NSNotificationCenter.defaultCenter;
            [nc addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){(void)n;[gManager start];}];
            [nc addObserverForName:UISceneDidActivateNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){(void)n;[gManager start];[gManager requestRefresh];}];
            [nc addObserverForName:UIApplicationWillTerminateNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){(void)n;[gManager stop];}];
            [gManager start];
        });
    });
}
