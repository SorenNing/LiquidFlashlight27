// Native UIKit engine reuse. Apple callsites: ElementView _setupBeamState: /
// setBeamState: / _applyBeamState; ElementViewController _animateTracked:completion:.
// Method encodings verify call ABI, not the implementation's block semantics.
// The native 27.3 blocks at 0x22a4def58 / 0x22a4df44c write two doubles to x1;
// the transformer callback at 0x22a4def6c is void(void). Clang owns block
// layout/copy/dispose and arm64e authentication; never manufacture a block header.
#import "LF27NativeAnimator.h"
#import "LF27Math.hpp"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
@interface NSObject (LF27VectorInitializerABI)
- (instancetype)initWithLength:(NSUInteger)length;
- (instancetype)_initWithLength:(NSUInteger)length __attribute__((objc_method_family(init)));
@end
static const char *LF27Type(const char *p) { while(*p&&strchr("rnNoORV",*p))++p;return p; }
static NSMethodSignature *LF27Signature(id target,NSString *name,const char *ret,NSArray<NSString *> *args) {
    SEL sel=NSSelectorFromString(name);
    // Refuse forwarding/proxy signatures: inspect the actual method or metaclass method.
    Method method=class_getInstanceMethod(object_getClass(target),sel);
    if(!method)return nil;
    NSMethodSignature *s=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if(!s||s.numberOfArguments!=args.count+2)return nil;
    auto match=[](const char *a,const char*b)->bool {
        a=LF27Type(a);
        if(!strcmp(b,"@"))return a[0]=='@' && a[1]!='?';
        if(!strcmp(b,"B"))return !strcmp(a,"B")||!strcmp(a,"c");
        // All accepted integer widths have matching argument storage below.
        if(!strcmp(b,"N"))return !strcmp(a,"Q")||!strcmp(a,"I");
        return !strcmp(a,b);
    };
    if(!match(s.methodReturnType,ret))return nil;
    for(NSUInteger i=0;i<args.count;++i)if(!match([s getArgumentTypeAtIndex:i+2],args[i].UTF8String))return nil;
    return s;
}
static NSInvocation *LF27Invocation(id target,NSString *name,NSMethodSignature *sig) {
    NSInvocation *i=[NSInvocation invocationWithMethodSignature:sig];i.target=target;i.selector=NSSelectorFromString(name);return i;
}
@implementation LF27NativeAnimator {
    id _vector,_behavior,_transformer;
    void (^_presentationCallback)(void);
    NSMethodSignature *_mutateSignature,*_presentationSignature,*_animateSignature;
    BOOL _ready;NSError *_failureReason;
}
- (BOOL)isReady {return _ready;}
- (NSError *)failureReason {return _failureReason;}
- (BOOL)fail:(NSString *)reason {
    _ready=NO;
    if(!_failureReason){
        _failureReason=[NSError errorWithDomain:@"LF27NativeAnimator" code:1 userInfo:@{NSLocalizedDescriptionKey:reason}];
        void (^failure)(NSError *)=self.failureOccurred;
        if(failure)failure(_failureReason);
    }
    return NO;
}
- (BOOL)doubleSetting:(NSString *)name value:(double)value {
    NSMethodSignature *s=LF27Signature(_behavior,name,"v",@[@"d"]);
    if(!s)return [self fail:[@"Unverified spring setter ABI: " stringByAppendingString:name]];
    NSInvocation *call=LF27Invocation(_behavior,name,s);[call setArgument:&value atIndex:2];[call invoke];return YES;
}
- (instancetype)initWithWidth:(double)width intensity:(double)intensity {
    if(!(self=[super init]))return nil;
    if(!NSThread.isMainThread){[self fail:@"Native animator must initialize on main thread"];return self;}
    @try {
        Class vectorClass=NSClassFromString(@"UIViewVectorAnimatableProperty");
        Class behaviorClass=NSClassFromString(@"UIViewSpringAnimationBehavior");
        if(!vectorClass||!behaviorClass){[self fail:@"Native UIKit vector/spring classes absent (no fallback)"];return self;}
        id allocated=[vectorClass alloc];
        NSString *initializer=@"initWithLength:";
        NSMethodSignature *s=LF27Signature(allocated,initializer,"@",@[@(@encode(NSUInteger))]);
        if(!s){initializer=@"_initWithLength:";s=LF27Signature(allocated,initializer,"@",@[@(@encode(NSUInteger))]);}
        if(!s){[self fail:@"Native vector length initializer ABI unavailable"];return self;}
        // Direct init-family sends preserve ARC ownership; only after ABI checks above.
        _vector=[initializer isEqualToString:@"initWithLength:"]?[allocated initWithLength:2]:[allocated _initWithLength:2];
        NSInvocation *call=nil;
        if(!_vector){[self fail:@"Native vector initializer returned nil"];return self;}
        LF27::Settings st;
        NSString *behaviorFactory=@"behaviorWithDampingRatio:response:";
        s=LF27Signature(behaviorClass,behaviorFactory,"@",@[@"d",@"d"]);
        if(!s){[self fail:@"Unverified native spring factory ABI"];return self;}
        call=LF27Invocation(behaviorClass,behaviorFactory,s);
        double damping=st.dampingRatio,response=st.response;
        [call setArgument:&damping atIndex:2];[call setArgument:&response atIndex:3];[call invoke];
        __unsafe_unretained id behavior=nil;[call getReturnValue:&behavior];_behavior=behavior;
        if(!_behavior){[self fail:@"Native spring factory returned nil"];return self;}
        NSArray *selectors=@[@"setDampingRatio:",@"setResponse:",@"setRetargetImpulse:",@"setTrackingDampingRatio:",@"setTrackingResponse:",@"setTrackingRetargetImpulse:",@"setInertialProjectionDeceleration:"];
        double values[]={st.dampingRatio,st.response,st.retargetImpulse,st.trackingDampingRatio,st.trackingResponse,st.trackingRetargetImpulse,st.inertialProjectionDeceleration};
        for(NSUInteger n=0;n<selectors.count;++n)if(![self doubleSetting:selectors[n] value:values[n]])return self;
        NSString *frameSetter=@"setFrameRateRange:highFrameRateReason:";
        s=LF27Signature(_behavior,frameSetter,"v",@[@"{CAFrameRateRange=fff}",@"N"]);
        if(!s){[self fail:@"Unverified spring frame-rate-range ABI"];return self;}
        call=LF27Invocation(_behavior,frameSetter,s);
        CAFrameRateRange range=CAFrameRateRangeMake(st.minimumFrameRate,st.maximumFrameRate,st.preferredFrameRate);
        NSUInteger wideReason=st.highFrameRateReason;unsigned int narrowReason=st.highFrameRateReason;
        [call setArgument:&range atIndex:2];
        if(!strcmp(LF27Type([s getArgumentTypeAtIndex:3]),"I"))[call setArgument:&narrowReason atIndex:3];
        else [call setArgument:&wideReason atIndex:3];
        [call invoke];
        _mutateSignature=LF27Signature(_vector,@"_mutateValue:","v",@[@"@?"]);
        _presentationSignature=LF27Signature(_vector,@"_presentationValue","^d",@[]);
        _animateSignature=LF27Signature(UIView.class,@"_animateUsingSpringBehavior:tracking:animations:completion:","v",@[@"@",@"B",@"@?",@"@?"]);
        NSString *factory=@"_createTransformerWithInputAnimatableProperties:presentationValueChangedCallback:";
        s=LF27Signature(UIView.class,factory,"@",@[@"@",@"@?"]);
        if(!_mutateSignature||!_presentationSignature||!_animateSignature||!s){[self fail:@"Native vector/presentation/transformer/spring ABI mismatch"];return self;}
        _ready=YES;
        if(![self setWidth:width intensity:intensity tracking:NO animated:NO])return self;
        double initialWidth=0,initialIntensity=0;
        if(![self getPresentationWidth:&initialWidth intensity:&initialIntensity])return self;
        if(std::fabs(initialWidth-width)>1e-9 || std::fabs(initialIntensity-intensity)>1e-9){
            [self fail:@"Native vector did not preserve the initial two-double value"];return self;
        }
        __weak LF27NativeAnimator *weakSelf=self;
        _presentationCallback=[^{
            LF27NativeAnimator *strong=weakSelf;if(!strong)return;
            double w=0,i=0;
            if([strong getPresentationWidth:&w intensity:&i]&&strong.presentationChanged)strong.presentationChanged(w,i);
        } copy];
        call=LF27Invocation(UIView.class,factory,s);NSArray *inputs=@[_vector];
        void (^callback)(void)=_presentationCallback;
        [call setArgument:&inputs atIndex:2];[call setArgument:&callback atIndex:3];[call invoke];
        // Objective-C type encodings do not express ownership. This non-init/copy/new
        // factory is +0; retain its non-nil object result and the copied callback.
        __unsafe_unretained id transformer=nil;[call getReturnValue:&transformer];_transformer=transformer;
        if(!_transformer){[self fail:@"Native transformer factory returned nil (no fallback)"];return self;}
    } @catch(NSException *e){[self fail:[@"Native animator setup exception: " stringByAppendingString:e.reason?:e.name]];}
    return self;
}
- (BOOL)getPresentationWidth:(double *)width intensity:(double *)intensity {
    if(!_ready||!NSThread.isMainThread)return NO;
    if(!width||!intensity)return [self fail:@"Null native presentation output pointer"];
    @try {
        NSInvocation *call=LF27Invocation(_vector,@"_presentationValue",_presentationSignature);[call invoke];
        const double *values=nullptr;[call getReturnValue:&values];
        if(!values||!std::isfinite(values[0])||!std::isfinite(values[1]))return [self fail:@"Invalid native vector presentation"];
        *width=values[0];*intensity=values[1];return YES;
    } @catch(NSException *e){return [self fail:e.reason?:e.name];}
}
- (BOOL)setWidth:(double)width intensity:(double)intensity tracking:(BOOL)tracking animated:(BOOL)animated {
    if(!_ready||!NSThread.isMainThread)return NO;
    if(!std::isfinite(width)||!std::isfinite(intensity))return [self fail:@"Non-finite native animation target"];
    @try {
        __block BOOL mutationApplied=NO;
        void (^mutation)(double *)=[^(double *values){
            if(!values)return;
            values[0]=width;values[1]=intensity;mutationApplied=YES;
        } copy];
        void (^animation)(void)=[^{
            NSInvocation *call=LF27Invocation(self->_vector,@"_mutateValue:",self->_mutateSignature);
            void (^mutableArgument)(double *)=mutation;
            [call setArgument:&mutableArgument atIndex:2];[call invoke];
        } copy];
        if(animated){
            NSInvocation *call=LF27Invocation(UIView.class,@"_animateUsingSpringBehavior:tracking:animations:completion:",_animateSignature);
            id behavior=_behavior;void (^completion)(BOOL)=nil;
            [call setArgument:&behavior atIndex:2];[call setArgument:&tracking atIndex:3];
            [call setArgument:&animation atIndex:4];[call setArgument:&completion atIndex:5];[call invoke];
        }else [UIView performWithoutAnimation:animation];
        if(!mutationApplied)return [self fail:@"Native spring/vector did not execute the mutation synchronously"];
        return _ready;
    } @catch(NSException *e){return [self fail:[@"Native animation rejected: " stringByAppendingString:e.reason?:e.name]];}
}
@end
