//
//  ADAppearance.m
//  AppData
//
//  Created by Fouad Raheb on 3/29/21.
//

#import "ADAppearance.h"

@interface ADAppearance ()
- (UIColor *)tableCellChevronTintColor;
@end

@implementation ADAppearance

+ (instancetype)sharedInstance {
    static dispatch_once_t p = 0;
    __strong static ADAppearance *_sharedInstance = nil;
    dispatch_once(&p, ^{
        _sharedInstance = [[self alloc] init];
    });
    return _sharedInstance;
}

// 面板外观固定跟随系统
- (BOOL)isDarkStyle {
    if (@available(iOS 13.0, *)) {
        return [UITraitCollection currentTraitCollection].userInterfaceStyle == UIUserInterfaceStyleDark;
    }
    return YES;
}

#pragma mark - Colors

- (UIBlurEffectStyle)blurEffectStyle {
    if (self.isDarkStyle) {
        return UIBlurEffectStyleDark;
    } else {
        if (@available(iOS 13.0, *)) {
            return UIBlurEffectStyleSystemThinMaterialLight;
        } else {
            return UIBlurEffectStyleLight;
        }
    }
}

- (UIColor *)primaryTextColor {
    return self.isDarkStyle ? [UIColor whiteColor] : [UIColor blackColor];
}

- (UIColor *)secondaryTextColor {
    return self.isDarkStyle
    ? [UIColor colorWithRed:0.922 green:0.922 blue:0.961 alpha:0.6]
    : [UIColor colorWithRed:0.235294 green:0.235294 blue:0.262745 alpha:0.75];
}

- (UIColor *)actionsBarIconTintColor {
    return self.isDarkStyle
    ? [UIColor colorWithRed:0.557 green:0.557 blue:0.577 alpha:1.0]
    : [UIColor colorWithRed:0.235294 green:0.235294 blue:0.262745 alpha:0.70];
}

- (UIColor *)tableSeparatorColor {
    return [UIColor colorWithRed:0.329 green:0.329 blue:0.345 alpha:0.6];
}

- (UIColor *)tableHeaderTextColor {
    return self.isDarkStyle
    ? [UIColor colorWithRed:0.557 green:0.557 blue:0.577 alpha:1.0]
    : [UIColor colorWithRed:0.39 green:0.39 blue:0.39 alpha:1.0];
}

- (UIView *)tableCellSelectedBackgroundView {
    UIView *backgroundView = [[UIView alloc] init];
    backgroundView.backgroundColor = self.isDarkStyle ? [[UIColor grayColor] colorWithAlphaComponent:0.15] : [[UIColor grayColor] colorWithAlphaComponent:0.35];
    return backgroundView;
}

- (UIColor *)tableCellChevronTintColor {
    return self.isDarkStyle
    ? [UIColor colorWithRed:0.66 green:0.66 blue:0.66 alpha:0.5]
    : [[UIColor grayColor] colorWithAlphaComponent:0.6];
}

- (UIImage *)tableCellChevronImage {
    BOOL isRTL = ([UIApplication sharedApplication].userInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft);
    static UIImage *ltrChevronImage = nil;
    static UIImage *rtlChevronImage = nil;
    UIImage *image = isRTL ? rtlChevronImage : ltrChevronImage;
    if (!image) {
        image = [[ADHelper imageNamed:(isRTL ? @"ChevronLeft" : @"ChevronRight")] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        if (isRTL) {
            rtlChevronImage = image;
        } else {
            ltrChevronImage = image;
        }
    }
    return image;
}

- (UIImageView *)tableCellChevronImageView {
    UIImageView *imageView = [[UIImageView alloc] initWithImage:[self tableCellChevronImage]];
    imageView.frame = CGRectMake(0, 0, 10.5, 13.36);
    imageView.tintColor = [self tableCellChevronTintColor];
    return imageView;
}

- (UIActivityIndicatorView *)activityIndicatorView {
    UIActivityIndicatorView *activityIndicatorView = nil;
    if (@available(iOS 13.0, *)) {
        activityIndicatorView = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    } else {
        activityIndicatorView = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhite];
    }
    activityIndicatorView.color = [self secondaryTextColor];
    return activityIndicatorView;
}

#pragma mark - Styles Helpers

+ (void)applyStylesToCell:(UITableViewCell *)cell {
    cell.textLabel.textColor = [ADAppearance.sharedInstance primaryTextColor];
    cell.detailTextLabel.textColor = [ADAppearance.sharedInstance secondaryTextColor];
    
    // 复用 cell 时只更新箭头颜色，不再重建 accessoryView（重建发生在 cell 创建时）
    if ([cell.accessoryView isKindOfClass:UIImageView.class]) {
        cell.accessoryView.tintColor = [ADAppearance.sharedInstance tableCellChevronTintColor];
    }
    
    if (cell.selectionStyle != UITableViewCellSelectionStyleNone) {
        cell.selectedBackgroundView = [ADAppearance.sharedInstance tableCellSelectedBackgroundView];
    }
}

@end
