// Copyright (c) Ning. Native UIKit/SpringBoardFoundation spring engine reuse.
// iOS 27.3 callsites: ElementView _setupBeamState: / setBeamState: / _applyBeamState;
// ElementViewController _animateTracked:completion:; Settings setDefaultValues.
// Uses SBFFluidBehaviorSettings (conforming to UIViewSpringAnimationBehaviorDescribing),
// with UIViewSpringAnimationBehavior as secondary fallback.
#import "LF27NativeAnimator.h"
#import "LF27Math.hpp"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#include <string>

@interface NSObject (LF27VectorInitializerABI)
- (instancetype)initWithLength:(NSUInteger)length;
- (instancetype)_initWithLength:(NSUInteger)length __attribute__((objc_method_family(init)));
@end

static const char *LF27Type(const char *p);
static std::string LF27NormType(const char *p);
static bool LF27MatchType(const char *actual, const char *expected);
static NSMethodSignature *LF27Signature(id target, NSString *name, const char *ret, NSArray<NSString *> *args);
static NSInvocation *LF27Invocation(id target, NSString *name, NSMethodSignature *sig);

static const char *LF27Type(const char *p) {
    while (p && *p && strchr("rnNoORV", *p)) ++p;
    return p ? p : "";
}

static std::string LF27NormType(const char *p) {
    p = LF27Type(p);
    std::string out;
    while (*p) {
        if (*p == '{') {
            out.push_back('{');
            ++p;
            while (*p && *p != '=' && *p != '}') ++p;
            if (*p == '=') { out.push_back('='); ++p; }
        } else if (*p == '"') {
            ++p;
            while (*p && *p != '"') ++p;
            if (*p == '"') ++p;
        } else {
            out.push_back(*p++);
        }
    }
    return out;
}

static bool LF27MatchType(const char *actual, const char *expected) {
    actual = LF27Type(actual);
    // Keep synthetic wildcard tokens ("*", "v@", "@?", "N") intact before qualifier stripping.
    if (!strcmp(expected, "*")) return true;
    if (!strcmp(expected, "v@")) return actual[0] == 'v' || (actual[0] == '@' && actual[1] != '?');
    if (!strcmp(expected, "@?")) return actual[0] == '@';
    if (!strcmp(expected, "@")) return actual[0] == '@' && actual[1] != '?';
    if (!strcmp(expected, "B")) return !strcmp(actual, "B") || !strcmp(actual, "c");
    if (!strcmp(expected, "N")) return !strcmp(actual, "Q") || !strcmp(actual, "I");
    expected = LF27Type(expected);
    if (expected[0] == '{' && actual[0] == '{') return LF27NormType(actual) == LF27NormType(expected);
    return !strcmp(actual, expected);
}

static NSMethodSignature *LF27Signature(id target, NSString *name, const char *ret, NSArray<NSString *> *args) {
    if (!target) return nil;
    SEL sel = NSSelectorFromString(name);
    Method method = class_getInstanceMethod(object_getClass(target), sel);
    if (!method) return nil;
    NSMethodSignature *s = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (!s || s.numberOfArguments != args.count + 2) return nil;
    if (!LF27MatchType(s.methodReturnType, ret)) return nil;
    for (NSUInteger i = 0; i < args.count; ++i)
        if (!LF27MatchType([s getArgumentTypeAtIndex:i + 2], args[i].UTF8String)) return nil;
    return s;
}

static NSInvocation *LF27Invocation(id target, NSString *name, NSMethodSignature *sig) {
    NSInvocation *i = [NSInvocation invocationWithMethodSignature:sig];
    i.target = target;
    i.selector = NSSelectorFromString(name);
    return i;
}

@implementation LF27NativeAnimator {
    id _vector, _behavior, _transformer;
    void (^_presentationCallback)(void);
    NSMethodSignature *_mutateSignature, *_presentationSignature, *_animateSignature;
    NSString *_animateSelector;
    BOOL _ready;
    NSError *_failureReason;
}

- (BOOL)isReady { return _ready; }
- (NSError *)failureReason { return _failureReason; }

- (BOOL)fail:(NSString *)reason {
    _ready = NO;
    if (!_failureReason) {
        _failureReason = [NSError errorWithDomain:@"LF27NativeAnimator" code:1 userInfo:@{NSLocalizedDescriptionKey: reason}];
        void (^failure)(NSError *) = self.failureOccurred;
        if (failure) failure(_failureReason);
    }
    return NO;
}

- (void)applyOptionalDoubleSetting:(NSString *)name value:(double)value {
    NSMethodSignature *s = LF27Signature(_behavior, name, "v", @[@"d"]);
    if (!s) return;
    NSInvocation *call = LF27Invocation(_behavior, name, s);
    [call setArgument:&value atIndex:2];
    [call invoke];
}

- (instancetype)initWithWidth:(double)width intensity:(double)intensity {
    if (!(self = [super init])) return nil;
    if (!NSThread.isMainThread) { [self fail:@"Native animator must initialize on main thread"]; return self; }
    @try {
        Class vectorClass = NSClassFromString(@"UIViewVectorAnimatableProperty");
        if (!vectorClass) { [self fail:@"UIViewVectorAnimatableProperty absent"]; return self; }
        id allocated = [vectorClass alloc];
        NSString *initializer = @"initWithLength:";
        NSMethodSignature *s = LF27Signature(allocated, initializer, "@", @[@(@encode(NSUInteger))]);
        if (!s) {
            initializer = @"_initWithLength:";
            s = LF27Signature(allocated, initializer, "@", @[@(@encode(NSUInteger))]);
        }
        if (!s) { [self fail:@"Native vector length initializer ABI unavailable"]; return self; }
        _vector = [initializer isEqualToString:@"initWithLength:"] ? [allocated initWithLength:2] : [allocated _initWithLength:2];
        if (!_vector) { [self fail:@"Native vector initializer returned nil"]; return self; }

        LF27::Settings st;
        // Native 27.3 Settings uses SBFFluidBehaviorSettings (conforming to
        // UIViewSpringAnimationBehaviorDescribing), which owns retargetImpulse,
        // tracking*, inertialProjectionDeceleration, and setFrameRateRange:highFrameRateReason:.
        Class fluidClass = NSClassFromString(@"SBFFluidBehaviorSettings");
        if (fluidClass) {
            id candidate = [[fluidClass alloc] init];
            if (candidate) {
                NSMethodSignature *defSig = LF27Signature(candidate, @"setDefaultValues", "v", @[]);
                if (defSig) [LF27Invocation(candidate, @"setDefaultValues", defSig) invoke];
                _behavior = candidate;
                NSArray *selectors = @[
                    @"setDampingRatio:", @"setResponse:", @"setRetargetImpulse:",
                    @"setTrackingDampingRatio:", @"setTrackingResponse:",
                    @"setTrackingRetargetImpulse:", @"setInertialProjectionDeceleration:",
                ];
                double values[] = {
                    st.dampingRatio, st.response, st.retargetImpulse,
                    st.trackingDampingRatio, st.trackingResponse,
                    st.trackingRetargetImpulse, st.inertialProjectionDeceleration,
                };
                for (NSUInteger n = 0; n < selectors.count; ++n)
                    [self applyOptionalDoubleSetting:selectors[n] value:values[n]];
                NSString *frameSetter = @"setFrameRateRange:highFrameRateReason:";
                NSMethodSignature *fs = LF27Signature(_behavior, frameSetter, "v", @[@"{CAFrameRateRange=fff}", @"N"]);
                if (fs) {
                    NSInvocation *fcall = LF27Invocation(_behavior, frameSetter, fs);
                    CAFrameRateRange range = CAFrameRateRangeMake(st.minimumFrameRate, st.maximumFrameRate, st.preferredFrameRate);
                    NSUInteger wideReason = st.highFrameRateReason;
                    unsigned int narrowReason = st.highFrameRateReason;
                    [fcall setArgument:&range atIndex:2];
                    if (!strcmp(LF27Type([fs getArgumentTypeAtIndex:3]), "I"))
                        [fcall setArgument:&narrowReason atIndex:3];
                    else
                        [fcall setArgument:&wideReason atIndex:3];
                    [fcall invoke];
                }
            }
        }
        if (!_behavior) {
            Class behaviorClass = NSClassFromString(@"UIViewSpringAnimationBehavior");
            NSString *behaviorFactory = @"behaviorWithDampingRatio:response:";
            s = behaviorClass ? LF27Signature(behaviorClass, behaviorFactory, "@", @[@"d", @"d"]) : nil;
            if (!s) { [self fail:@"Neither SBFFluidBehaviorSettings nor UIViewSpringAnimationBehavior available"]; return self; }
            NSInvocation *bcall = LF27Invocation(behaviorClass, behaviorFactory, s);
            double damping = st.dampingRatio, response = st.response;
            [bcall setArgument:&damping atIndex:2];
            [bcall setArgument:&response atIndex:3];
            [bcall invoke];
            __unsafe_unretained id behavior = nil;
            [bcall getReturnValue:&behavior];
            _behavior = behavior;
            if (!_behavior) { [self fail:@"Native spring factory returned nil"]; return self; }
        }

        _mutateSignature = LF27Signature(_vector, @"_mutateValue:", "v", @[@"@?"]);
        _presentationSignature = LF27Signature(_vector, @"_presentationValue", "^d", @[]);
        _animateSelector = @"_animateUsingSpringBehavior:tracking:animations:completion:";
        _animateSignature = LF27Signature(UIView.class, _animateSelector, "v", @[@"@", @"B", @"@?", @"@?"]);
        if (!_animateSignature && fluidClass && [_behavior isKindOfClass:fluidClass]) {
            _animateSelector = @"sb_animateWithSettings:interactive:animations:completion:";
            _animateSignature = LF27Signature(UIView.class, _animateSelector, "v", @[@"@", @"B", @"@?", @"@?"]);
        }
        NSString *factory = @"_createTransformerWithInputAnimatableProperties:presentationValueChangedCallback:";
        // Verified from iOS 27.3 ElementView (0x22a4deedc) and iOS 17 UIKitCore: returns void (also allow id).
        NSMethodSignature *txSig = LF27Signature(UIView.class, factory, "v@", @[@"@", @"@?"]);
        if (!_mutateSignature || !_presentationSignature || !_animateSignature || !txSig) {
            Method txM = class_getInstanceMethod(object_getClass(UIView.class), NSSelectorFromString(factory));
            NSString *txEnc = txM ? [NSString stringWithUTF8String:method_getTypeEncoding(txM) ?: ""] : @"missing";
            NSString *detail = [NSString stringWithFormat:@"Native animator ABI mismatch (mutate=%d pres=%d anim=%d tx=%d enc=%@)",
                _mutateSignature != nil, _presentationSignature != nil, _animateSignature != nil, txSig != nil, txEnc];
            [self fail:detail];
            return self;
        }
        _ready = YES;
        if (![self setWidth:width intensity:intensity tracking:NO animated:NO]) return self;
        double initialWidth = 0, initialIntensity = 0;
        if (![self getPresentationWidth:&initialWidth intensity:&initialIntensity]) return self;
        __weak LF27NativeAnimator *weakSelf = self;
        _presentationCallback = [^{
            LF27NativeAnimator *strong = weakSelf;
            if (!strong) return;
            double w = 0, i = 0;
            if ([strong getPresentationWidth:&w intensity:&i] && strong.presentationChanged)
                strong.presentationChanged(w, i);
        } copy];
        NSInvocation *tcall = LF27Invocation(UIView.class, factory, txSig);
        NSArray *inputs = @[_vector];
        void (^callback)(void) = _presentationCallback;
        [tcall setArgument:&inputs atIndex:2];
        [tcall setArgument:&callback atIndex:3];
        [tcall invoke];
        if (LF27Type(txSig.methodReturnType)[0] == '@') {
            __unsafe_unretained id transformer = nil;
            [tcall getReturnValue:&transformer];
            _transformer = transformer;
        }
    } @catch (NSException *e) {
        [self fail:[@"Native animator setup exception: " stringByAppendingString:e.reason ?: e.name]];
    }
    return self;
}

- (BOOL)getPresentationWidth:(double *)width intensity:(double *)intensity {
    if (!_ready || !NSThread.isMainThread) return NO;
    if (!width || !intensity) return [self fail:@"Null native presentation output pointer"];
    @try {
        NSInvocation *call = LF27Invocation(_vector, @"_presentationValue", _presentationSignature);
        [call invoke];
        const double *values = nullptr;
        [call getReturnValue:&values];
        if (!values || !std::isfinite(values[0]) || !std::isfinite(values[1]))
            return [self fail:@"Invalid native vector presentation"];
        *width = values[0];
        *intensity = values[1];
        return YES;
    } @catch (NSException *e) {
        return [self fail:e.reason ?: e.name];
    }
}

- (BOOL)setWidth:(double)width intensity:(double)intensity tracking:(BOOL)tracking animated:(BOOL)animated {
    if (!_ready || !NSThread.isMainThread) return NO;
    if (!std::isfinite(width) || !std::isfinite(intensity)) return [self fail:@"Non-finite native animation target"];
    @try {
        __block BOOL mutationApplied = NO;
        void (^mutation)(double *) = [^(double *values) {
            if (!values) return;
            values[0] = width;
            values[1] = intensity;
            mutationApplied = YES;
        } copy];
        void (^animation)(void) = [^{
            NSInvocation *call = LF27Invocation(self->_vector, @"_mutateValue:", self->_mutateSignature);
            void (^mutableArgument)(double *) = mutation;
            [call setArgument:&mutableArgument atIndex:2];
            [call invoke];
        } copy];
        if (animated) {
            NSInvocation *call = LF27Invocation(UIView.class, _animateSelector, _animateSignature);
            id behavior = _behavior;
            void (^completion)(BOOL) = nil;
            [call setArgument:&behavior atIndex:2];
            [call setArgument:&tracking atIndex:3];
            [call setArgument:&animation atIndex:4];
            [call setArgument:&completion atIndex:5];
            [call invoke];
        } else {
            [UIView performWithoutAnimation:animation];
        }
        if (!mutationApplied) return [self fail:@"Native spring/vector did not execute the mutation synchronously"];
        return _ready;
    } @catch (NSException *e) {
        return [self fail:[@"Native animation rejected: " stringByAppendingString:e.reason ?: e.name]];
    }
}

@end
