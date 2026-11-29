// Arc Lock QA in the iOS Simulator: `-qa-reset onboarded|strict|fresh` starts the test copy from a known state,
// before anything reads it (a C constructor runs before main). Simulator only; never in an App Store build.
#import <Foundation/Foundation.h>
#include <TargetConditionals.h>

#if TARGET_OS_SIMULATOR
__attribute__((constructor)) static void ArcQAResetState(void) {
    NSArray<NSString *> *args = NSProcessInfo.processInfo.arguments;
    NSUInteger i = [args indexOfObject:@"-qa-reset"];
    if (i == NSNotFound || i + 1 >= args.count) return;
    NSString *mode = args[i + 1];
    NSUserDefaults *group = [[NSUserDefaults alloc] initWithSuiteName:@"group.io.github.weldingarc.arclock.qa"];
    for (NSString *key in [group persistentDomainForName:@"group.io.github.weldingarc.arclock.qa"].allKeys) {
        [group removeObjectForKey:key];
    }
    NSURL *dir = [NSFileManager.defaultManager containerURLForSecurityApplicationGroupIdentifier:@"group.io.github.weldingarc.arclock.qa"];
    NSURL *file = [dir URLByAppendingPathComponent:@"Library/Preferences/group.io.github.weldingarc.arclock.qa.plist"];
    if (file) [NSFileManager.defaultManager removeItemAtURL:file error:nil];
    if (![mode isEqualToString:@"fresh"]) {
        BOOL strict = [mode isEqualToString:@"strict"];
        NSDictionary *state = @{ @"onboarded": @YES, @"strictLock": @(strict), @"deletionProtection": @NO,
                                 @"headsUp": @NO, @"rules": @[], @"slots": @{}, @"strictUntil": @{} };
        NSData *json = [NSJSONSerialization dataWithJSONObject:state options:0 error:nil];
        [group setObject:json forKey:@"state.v1"];
    }
    [group synchronize];
}
#endif
