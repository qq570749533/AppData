#import "Classes/Controller/ADDataViewController.h"

// 声明 iOS 15/16 渲染相关的结构体和接口
struct SBIconImageInfo {
    CGSize size;
    CGFloat scale;
    CGFloat continuousCornerRadius;
};

// 修复重复声明：只声明 SBLeafIcon 继承自 Headers.h 中的 SBIcon
@interface SBLeafIcon : SBIcon
@end


#pragma mark - Custom Icon Cache

static NSSet<NSString *> *ADCustomIconBundleIDsCache = nil;
static NSCache<NSString *, UIImage *> *ADCustomIconRenderedCache = nil;

static void ADInvalidateCustomIconCache(void) {
    @synchronized ([NSObject class]) {
        ADCustomIconBundleIDsCache = nil;
        [ADCustomIconRenderedCache removeAllObjects];
    }
}

static NSSet<NSString *> *ADCustomIconBundleIDs(void) {
    @synchronized ([NSObject class]) {
        if (!ADCustomIconBundleIDsCache) {
            NSMutableSet<NSString *> *ids = [NSMutableSet set];
            NSArray<NSString *> *files = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:@"/var/mobile/Library/Preferences/AppDataIcons" error:nil];
            for (NSString *file in files) {
                if ([file hasSuffix:@".png"]) {
                    [ids addObject:[file stringByDeletingPathExtension]];
                }
            }
            ADCustomIconBundleIDsCache = [ids copy];
        }
        return ADCustomIconBundleIDsCache;
    }
}

static UIImage *ADCustomIconImage(NSString *bundleID, struct SBIconImageInfo info, BOOL masked) {
    if (!bundleID || ![ADCustomIconBundleIDs() containsObject:bundleID]) {
        return nil;
    }
    NSString *key = [NSString stringWithFormat:@"%@|%.1fx%.1f|%.2f|%.2f|%d", bundleID, info.size.width, info.size.height, info.scale, info.continuousCornerRadius, masked];
    @synchronized ([NSObject class]) {
        if (!ADCustomIconRenderedCache) {
            ADCustomIconRenderedCache = [NSCache new];
            ADCustomIconRenderedCache.countLimit = 64;
        }
        UIImage *cached = [ADCustomIconRenderedCache objectForKey:key];
        if (cached) return cached;
    }
    NSString *customIconPath = [NSString stringWithFormat:@"/var/mobile/Library/Preferences/AppDataIcons/%@.png", bundleID];
    UIImage *customImage = [UIImage imageWithContentsOfFile:customIconPath];
    if (!customImage) return nil;
    UIGraphicsBeginImageContextWithOptions(info.size, NO, info.scale);
    if (masked) {
        UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, info.size.width, info.size.height) cornerRadius:info.continuousCornerRadius];
        [path addClip];
    }
    [customImage drawInRect:CGRectMake(0, 0, info.size.width, info.size.height)];
    UIImage *finalIcon = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (finalIcon) {
        @synchronized ([NSObject class]) {
            [ADCustomIconRenderedCache setObject:finalIcon forKey:key];
        }
    }
    return finalIcon;
}

static NSString *ADBundleIDForIcon(id icon) {
    if ([icon respondsToSelector:@selector(applicationBundleIdentifier)]) {
        return [icon performSelector:@selector(applicationBundleIdentifier)];
    } else if ([icon respondsToSelector:@selector(applicationBundleID)]) {
        return [icon performSelector:@selector(applicationBundleID)];
    }
    return nil;
}

%group SHARED_HOOKS

#pragma mark - Custom App Icon Name

%hook SBApplication

- (NSString *)displayName {
    NSString *customAppName = [ADSettings customAppNameForBundleIdentifier:self.bundleIdentifier];
    return customAppName ? : %orig;
}

%end


#pragma mark - Custom Icon Replacement (SBLeafIcon)

%hook SBLeafIcon

// 1. 恢复了原本正确的重绘逻辑（带有 UIGraphicsBeginImageContextWithOptions），这保证了修改后图标能【立即生效】
- (UIImage *)generateIconImageWithInfo:(struct SBIconImageInfo)info {
    if (ADCustomIconBundleIDs().count == 0) return %orig;
    UIImage *customIcon = ADCustomIconImage(ADBundleIDForIcon(self), info, YES);
    return customIcon ?: %orig;
}

// 2. 终极修复：拦截 iOS 14+ 动画引擎请求的“无遮罩”纯净图标，这保证了打开/退出软件时【不再闪回原版图标】
- (UIImage *)unmaskedIconImageWithInfo:(struct SBIconImageInfo)info {
    if (ADCustomIconBundleIDs().count == 0) return %orig;
    UIImage *customIcon = ADCustomIconImage(ADBundleIDForIcon(self), info, NO);
    return customIcon ?: %orig;
}

%end

%end // 结束 SHARED_HOOKS


#pragma mark - ForceTouch Menu

%group IOS13_AND_NEWER_HOOKS

%hook SBIconView

// 上滑应用图标打开 AppData 面板（桌面与文件夹内均可，不经长按菜单）
- (void)didMoveToWindow {
    %orig;
    if (!self.window) return;
    static const void *kADSwipeUpGestureKey = &kADSwipeUpGestureKey;
    if (objc_getAssociatedObject(self, kADSwipeUpGestureKey)) return;
    UISwipeGestureRecognizer *swipeUp = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(ad_swipeUpToOpenAppData:)];
    swipeUp.direction = UISwipeGestureRecognizerDirectionUp;
    swipeUp.numberOfTouchesRequired = 1;
    swipeUp.cancelsTouchesInView = YES;
    [self addGestureRecognizer:swipeUp];
    objc_setAssociatedObject(self, kADSwipeUpGestureKey, swipeUp, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

%new
- (void)ad_swipeUpToOpenAppData:(UISwipeGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateRecognized) return;
    if (![self ad_isSupportedIcon]) return;
    // 编辑/拖动状态不打开，避免与桌面编辑手势冲突
    SEL stateSelectors[] = { @selector(isEditing), @selector(editing), @selector(isGrabbed), @selector(grabbed) };
    for (NSUInteger i = 0; i < sizeof(stateSelectors) / sizeof(stateSelectors[0]); i++) {
        SEL sel = stateSelectors[i];
        if ([self respondsToSelector:sel] && ((BOOL (*)(id, SEL))objc_msgSend)(self, sel)) return;
    }
    if (!ADBundleIDForIcon(self.icon)) return;
    [ADDataViewController presentControllerFromSBIconView:self fromContextMenu:NO];
}

- (void)setApplicationShortcutItems:(NSArray *)items {
    if ([self ad_isSupportedIcon]) {
        NSMutableArray *newItems = [NSMutableArray arrayWithArray:items?:@[]];
        SBSApplicationShortcutItem *shortcutItem = [ADHelper applicationShortcutItem];
        if (shortcutItem) {
            [newItems insertObject:shortcutItem atIndex:0];
        }
        %orig(newItems);
    } else {
        %orig;
    }
}

+ (void)activateShortcut:(SBSApplicationShortcutItem *)item withBundleIdentifier:(NSString *)bundleID forIconView:(SBIconView *)iconView {
    if ([item.type isEqualToString:kSBApplicationShortcutItemType]) {
        [ADDataViewController presentControllerFromSBIconView:iconView fromContextMenu:YES];
    } else {
        %orig;
    }
}

%new
- (BOOL)ad_isSupportedIcon {
    if ([self respondsToSelector:@selector(icon)]) {
        return ![self.icon isKindOfClass:%c(SBFolderIcon)]
            && ![self.icon isKindOfClass:%c(SBWidgetIcon)];
    }
    return YES;
}

%end

%hook SBSApplicationShortcutItem

- (BOOL)sbh_isSystemShortcut {
    if ([self respondsToSelector:@selector(type)]
        && [self.type respondsToSelector:@selector(isEqualToString:)]
        && [self.type isEqualToString:kSBApplicationShortcutItemType]) {
        return YES;
    }
    return %orig;
}

- (NSUInteger)sbh_shortcutSection {
    if ([self respondsToSelector:@selector(type)]
        && [self.type respondsToSelector:@selector(isEqualToString:)]
        && [self.type isEqualToString:kSBApplicationShortcutItemType]) {
        return 2;
    }
    return %orig;
}

%end

%end // IOS13_AND_NEWER_HOOKS


%group IOS12_AND_OLDER_HOOKS

%hook SBUIAppIconForceTouchControllerDataProvider

- (id)applicationShortcutItems {
    NSMutableArray *newItems = [NSMutableArray arrayWithArray:%orig?:@[]];
    SBSApplicationShortcutItem *shortcutItem = [ADHelper applicationShortcutItem];
    if (shortcutItem) {
        [newItems insertObject:shortcutItem atIndex:0];
    }
    return newItems;
}

%end

%hook SBUIAppIconForceTouchController

- (void)appIconForceTouchShortcutViewController:(id)arg1 activateApplicationShortcutItem:(SBSApplicationShortcutItem *)item {
    if ([item.type isEqualToString:kSBApplicationShortcutItemType]) {
        [self dismissAnimated:YES withCompletionHandler:nil];
        SBUIAppIconForceTouchControllerDataProvider* _dataProvider = [self valueForKey:@"_dataProvider"];
        SBIconView *iconView = (SBIconView *)_dataProvider.gestureRecognizer.view;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 0.2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            [ADDataViewController presentControllerFromSBIconView:iconView fromContextMenu:YES];
        });
    } else {
        %orig;
    }
}

%end

%end // IOS12_AND_OLDER_HOOKS


%ctor {
    [[NSNotificationCenter defaultCenter] addObserverForName:@"AppDataCustomIconsChanged" object:nil queue:nil usingBlock:^(NSNotification *note) { ADInvalidateCustomIconCache(); }];
    %init(SHARED_HOOKS);
    if (@available(iOS 13, *)) {
        %init(IOS13_AND_NEWER_HOOKS);
    } else {
        %init(IOS12_AND_OLDER_HOOKS);
    }
}
