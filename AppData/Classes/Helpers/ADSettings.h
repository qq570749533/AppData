//
//  ADSettings.h
//  AppData
//

#import <Foundation/Foundation.h>
#import "ADAppearance.h"

#define kCustomAppNames                                     @"CustomAppNames"

@interface ADSettings : NSObject

@property (nonatomic, strong) NSUserDefaults *userDefaults;

+ (instancetype)sharedInstance;

#pragma mark - App Names
+ (NSString *)customAppNameForBundleIdentifier:(NSString *)identifier;
+ (void)setCustomAppName:(NSString *)name forBundleIdentifier:(NSString *)bundleIdentifier;

@end
