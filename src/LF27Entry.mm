// Copyright (c) Ning. Independent iOS 27.3 Dynamic Flashlight port for iOS 17.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import "../integration/LF27Integration.h"

static void LF27WriteEntryDiag(NSString *stage, NSString *dylibPath, NSString *bundlePath, NSString *error) {
    @try {
        NSMutableDictionary *d = [NSMutableDictionary dictionary];
        d[@"version"] = @"0.1.1";
        d[@"stage"] = stage ?: @"unknown";
        if (dylibPath) d[@"dylibPath"] = dylibPath;
        if (bundlePath) d[@"bundlePath"] = bundlePath;
        if (error) d[@"error"] = error;
        d[@"timestamp"] = @((long long)[[NSDate date] timeIntervalSince1970]);
        NSData *json = [NSJSONSerialization dataWithJSONObject:d options:NSJSONWritingPrettyPrinted error:nil];
        if (json) [json writeToFile:@"/var/mobile/Library/Caches/lf27-state.json" atomically:YES];
    } @catch (...) {}
}

static NSBundle *LF27TryBundlePath(NSString *candidate) {
    if (!candidate.length) return nil;
    NSBundle *bundle = [NSBundle bundleWithPath:candidate];
    if (bundle && [bundle URLForResource:@"Flashlight-Dynamic" withExtension:@"ca"]) return bundle;
    return nil;
}

static NSBundle *LF27FindResources(NSString **outDylibPath) {
    Dl_info image = {};
    if (!dladdr((const void *)&LF27FindResources, &image) || !image.dli_fname) return nil;
    NSString *rawPath = [NSString stringWithUTF8String:image.dli_fname];
    if (!rawPath.length) return nil;
    if (outDylibPath) *outDylibPath = rawPath;

    // Support both RootHide (<jbroot>/usr/lib/TweakInject/*.dylib) and
    // Rootless/Rootful (<prefix>/Library/MobileSubstrate/DynamicLibraries/*.dylib).
    NSString *resolvedPath = [rawPath stringByResolvingSymlinksInPath];
    NSMutableArray<NSString *> *bases = [NSMutableArray array];
    [bases addObject:rawPath];
    if (resolvedPath.length && ![resolvedPath isEqualToString:rawPath]) [bases addObject:resolvedPath];

    for (NSString *startPath in bases) {
        NSString *dir = [startPath stringByDeletingLastPathComponent];
        for (int depth = 0; depth < 6 && dir.length > 1; ++depth) {
            NSBundle *b = LF27TryBundlePath([dir stringByAppendingPathComponent:@"Library/Application Support/LiquidFlashlight27.bundle"]);
            if (b) return b;
            b = LF27TryBundlePath([dir stringByAppendingPathComponent:@"Application Support/LiquidFlashlight27.bundle"]);
            if (b) return b;
            NSString *parent = [dir stringByDeletingLastPathComponent];
            if ([parent isEqualToString:dir]) break;
            dir = parent;
        }
    }

    for (NSString *fallback in @[
        @"/var/jb/Library/Application Support/LiquidFlashlight27.bundle",
        @"/Library/Application Support/LiquidFlashlight27.bundle",
    ]) {
        NSBundle *b = LF27TryBundlePath(fallback);
        if (b) return b;
    }
    return nil;
}

__attribute__((constructor)) static void LF27Start(void) {
    @autoreleasepool {
        if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            NSString *dylibPath = nil;
            NSBundle *bundle = LF27FindResources(&dylibPath);
            if (!bundle) {
                LF27WriteEntryDiag(@"bundle-missing", dylibPath, nil, @"LiquidFlashlight27.bundle not found");
                NSLog(@"[LiquidFlashlight27] resource bundle missing (dylib=%@); system flashlight left intact", dylibPath);
                return;
            }
            LF27WriteEntryDiag(@"bundle-found", dylibPath, bundle.bundlePath, nil);
            LF27InstallIntegration(bundle);
        });
    }
}
