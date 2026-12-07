#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import "../integration/LF27Integration.h"

static NSBundle *LF27FindResources(void) {
    Dl_info image = {};
    if (!dladdr((const void *)&LF27FindResources, &image) || !image.dli_fname) return nil;
    NSString *path = [NSString stringWithUTF8String:image.dli_fname];
    if (!path) return nil;
    // dylib is under <jbroot>/Library/MobileSubstrate/DynamicLibraries.
    NSString *library = [[[path stringByDeletingLastPathComponent]
                           stringByDeletingLastPathComponent] stringByDeletingLastPathComponent];
    NSString *resources = [library stringByAppendingPathComponent:@"Application Support/LiquidFlashlight27.bundle"];
    NSBundle *bundle = [NSBundle bundleWithPath:resources];
    if (![bundle URLForResource:@"Flashlight-Dynamic" withExtension:@"ca"]) return nil;
    return bundle;
}

__attribute__((constructor)) static void LF27Start(void) {
    @autoreleasepool {
        if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            NSBundle *bundle = LF27FindResources();
            if (!bundle) { NSLog(@"[LiquidFlashlight27] resource bundle missing; system flashlight left intact"); return; }
            LF27InstallIntegration(bundle);
        });
    }
}
