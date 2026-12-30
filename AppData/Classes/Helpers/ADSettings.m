//
//  ADSettings.m
//  AppData
//
//  Created by Fouad Raheb on 3/29/21.
//

#import "ADSettings.h"

@implementation ADSettings

+ (instancetype)sharedInstance {
    static dispatch_once_t p = 0;
    __strong static ADSettings *_sharedInstance = nil;
    dispatch_once(&p, ^{
        _sharedInstance = [[self alloc] init];
        [_sharedInstance initialize];
    });
    return _sharedInstance;
}

- (void)initialize {
    // Load tweak preferences
    self.userDefaults = [[NSUserDefaults alloc] initWithSuiteName:@"com.fouadraheb.appdata"];
}

#pragma mark - Custom App Names

static NSMutableDictionary<NSString *, NSString *> *ADCustomAppNamesCache = nil;

+ (NSMutableDictionary<NSString *, NSString *> *)customAppNamesCache {
    @synchronized ([ADSettings class]) {
        if (!ADCustomAppNamesCache) {
            NSDictionary *dictionary = [ADSettings.sharedInstance.userDefaults dictionaryForKey:kCustomAppNames];
            ADCustomAppNamesCache = dictionary ? [dictionary mutableCopy] : [NSMutableDictionary new];
        }
        return ADCustomAppNamesCache;
    }
}

+ (NSString *)customAppNameForBundleIdentifier:(NSString *)identifier {
    if (!identifier) return nil;
    @synchronized ([ADSettings class]) {
        return [self customAppNamesCache][identifier];
    }
}

+ (void)setCustomAppName:(NSString *)name forBundleIdentifier:(NSString *)bundleIdentifier {
    if (!bundleIdentifier) return;
    
    NSDictionary *snapshot = nil;
    @synchronized ([ADSettings class]) {
        NSMutableDictionary *mutableDictionary = [self customAppNamesCache];
        if (name) {
            [mutableDictionary setObject:name forKey:bundleIdentifier];
        } else {
            [mutableDictionary removeObjectForKey:bundleIdentifier];
        }
        snapshot = [mutableDictionary copy];
    }
    [ADSettings.sharedInstance.userDefaults setObject:snapshot forKey:kCustomAppNames];
}

@end
