//
//  ADHelper.m
//  AppData
//
//  Created by Fouad Raheb on 6/29/20.
//

#import "ADHelper.h"
#import <dlfcn.h>

#if __has_include(<rootless.h>)
#import <rootless.h>
#endif

@interface ADHelper ()
@property (nonatomic, strong) NSBundle *resoucesBundle;

+ (void)ad_notificationFeedback:(UINotificationFeedbackType)type;
@end

@implementation ADHelper

static NSString *ADCompatiblePath(NSString *rootRelativePath) {
#if __has_include(<rootless.h>)
    return JBROOT_PATH_NSSTRING(rootRelativePath);
#else
    NSString *rootfulPath = rootRelativePath;
    NSString *rootlessPath = [@"/var/jb" stringByAppendingString:rootRelativePath];

    Dl_info info = {0};
    if (dladdr((const void *)&ADCompatiblePath, &info) && info.dli_fname) {
        NSString *imagePath = [NSString stringWithUTF8String:info.dli_fname];

        NSArray<NSString *> *markers = @[
            @"/Library/MobileSubstrate/",
            @"/usr/lib/TweakInject/",
            @"/Library/Application Support/"
        ];

        for (NSString *marker in markers) {
            NSRange range = [imagePath rangeOfString:marker];
            if (range.location != NSNotFound) {
                NSString *jbRoot = [imagePath substringToIndex:range.location];
                if (jbRoot.length > 0) {
                    return [jbRoot stringByAppendingString:rootRelativePath];
                }
                break;
            }
        }
    }

    if ([[NSFileManager defaultManager] fileExistsAtPath:rootlessPath]) {
        return rootlessPath;
    }

    return rootfulPath;
#endif
}

+ (instancetype)sharedInstance {
    static dispatch_once_t p = 0;
    __strong static ADHelper *_sharedInstance = nil;
    dispatch_once(&p, ^{
        _sharedInstance = [[self alloc] init];
        // Create resources bundle
        _sharedInstance.resoucesBundle = [NSBundle bundleWithPath:ADCompatiblePath(@"/Library/Application Support/AppData/Resources.bundle")];
    });
    return _sharedInstance;
}

#pragma mark - Resources

+ (UIImage *)imageNamed:(NSString *)imageName {
    return [UIImage imageNamed:imageName inBundle:ADHelper.sharedInstance.resoucesBundle];
}

#pragma mark - Helpers

+ (void)openDirectoryAtURL:(NSURL *)url fromController:(UIViewController *)controller {
    NSString *path = [url.path stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
    if ([[UIApplication sharedApplication] canOpenURL:[NSURL URLWithString:@"filza://"]]) {
        NSURL *filzaURL = [NSURL URLWithString:[@"filza://view" stringByAppendingString:path]];
        [[UIApplication sharedApplication] openURL:filzaURL options:@{} completionHandler:nil];
    } else if ([[UIApplication sharedApplication] canOpenURL:[NSURL URLWithString:@"ifile://"]]) {
        NSURL *ifileURL = [NSURL URLWithString:[@"ifile://file://" stringByAppendingString:path]];
        [[UIApplication sharedApplication] openURL:ifileURL options:@{} completionHandler:nil];
    } else {
        UIAlertController *alertController = [UIAlertController alertControllerWithTitle:@"AppData" message:@"Install Filza app to open the selected directory" preferredStyle:UIAlertControllerStyleAlert];
        [alertController addAction:[UIAlertAction actionWithTitle:@"Okay" style:UIAlertActionStyleDefault handler:nil]];
        [controller presentViewController:alertController animated:YES completion:nil];
    }
}

+ (SBSApplicationShortcutItem *)applicationShortcutItem {
    SBSApplicationShortcutItem *shortcutItem = [[NSClassFromString(@"SBSApplicationShortcutItem") alloc] init];
    shortcutItem.localizedTitle = @"AppData";
    shortcutItem.type = kSBApplicationShortcutItemType;
    
    NSString *iconName = @"AppDataIcon12";
    if (@available(iOS 13, *)) {
        iconName = ([UITraitCollection currentTraitCollection].userInterfaceStyle == UIUserInterfaceStyleDark) ? @"AppDataIconWhite" : @"AppDataIcon";
    }
    static NSMutableDictionary<NSString *, NSData *> *imageDataCache = nil;
    NSData *imageData = nil;
    @synchronized ([ADHelper class]) {
        if (!imageDataCache) imageDataCache = [NSMutableDictionary new];
        imageData = imageDataCache[iconName];
        if (!imageData) {
            imageData = UIImagePNGRepresentation([[self imageNamed:iconName] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]);
            if (imageData) imageDataCache[iconName] = imageData;
        }
    }
    if (imageData) {
        SBSApplicationShortcutCustomImageIcon *iconImage = [[NSClassFromString(@"SBSApplicationShortcutCustomImageIcon") alloc] initWithImagePNGData:imageData];
        [shortcutItem setIcon:iconImage];
    }
    return shortcutItem;
}

#pragma mark - Haptics

+ (void)ad_selectionFeedback {
    static UISelectionFeedbackGenerator *generator = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        generator = [[UISelectionFeedbackGenerator alloc] init];
    });
    [generator selectionChanged];
    [generator prepare];
}

+ (void)ad_successFeedback {
    [self ad_notificationFeedback:UINotificationFeedbackTypeSuccess];
}

+ (void)ad_errorFeedback {
    [self ad_notificationFeedback:UINotificationFeedbackTypeError];
}

+ (void)ad_notificationFeedback:(UINotificationFeedbackType)type {
    static UINotificationFeedbackGenerator *generator = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        generator = [[UINotificationFeedbackGenerator alloc] init];
    });
    [generator notificationOccurred:type];
    [generator prepare];
}

+ (void)ad_mediumImpactFeedback {
    static UIImpactFeedbackGenerator *generator = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        generator = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
    });
    [generator impactOccurred];
    [generator prepare];
}

@end
