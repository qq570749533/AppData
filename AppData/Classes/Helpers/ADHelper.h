//
//  ADHelper.h
//  AppData
//
//  Created by Fouad Raheb on 6/29/20.
//

#import <Foundation/Foundation.h>

#define kSBApplicationShortcutItemType  @"com.fouadraheb.appdata"

@interface ADHelper : NSObject

+ (instancetype)sharedInstance;

+ (UIImage *)imageNamed:(NSString *)imageName;

+ (void)openDirectoryAtURL:(NSURL *)url fromController:(UIViewController *)controller;

+ (SBSApplicationShortcutItem *)applicationShortcutItem;

#pragma mark - Haptics（进程内复用同一 generator，避免每次点击新建）

+ (void)ad_selectionFeedback;
+ (void)ad_successFeedback;
+ (void)ad_errorFeedback;
+ (void)ad_mediumImpactFeedback;

@end
