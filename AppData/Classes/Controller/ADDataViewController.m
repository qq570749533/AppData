//
//  ADDataViewController.m
//  AppData
//
//  Created by Fouad Raheb on 6/29/20.
//

#import "ADDataViewController.h"
#import "ADDataPresentationManager.h"
#import "ADExpandableSectionHeaderView.h"
#import "ADTitleSectionHeaderView.h"
#import "ADMainDataSource.h"
#import "ADMoreDataSource.h"
#import <objc/runtime.h>

#ifndef IS_IPAD
#define IS_IPAD (UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPad)
#endif

@interface ADDataViewController () <UIGestureRecognizerDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate>

@property (nonatomic, strong) ADDataPresentationManager *presentationManager;

@property (nonatomic, strong) UIVisualEffectView *contentView;

@property (nonatomic, strong) ADAppData *appData;

@property (nonatomic, strong) UIImageView *iconImageView;
@property (nonatomic, strong) UIButton *nameLabel;
@property (nonatomic, strong) UIButton *nameEditButton;
@property (nonatomic, strong) UIButton *identifierLabel;
@property (nonatomic, strong) UIButton *identifierCopyButton;
@property (nonatomic, strong) UILabel *versionLabel;
@property (nonatomic, strong) UIButton *appStoreButton;

@property (nonatomic, strong) ADMainDataSource *mainDataSource;
@property (nonatomic, strong) ADMoreDataSource *moreDataSource;

@property (nonatomic, assign) BOOL isCopyingIdentifier;
@property (nonatomic, assign) BOOL ad_userDismissed;

@property (nonatomic, strong) UIScreenEdgePanGestureRecognizer *screenEdgeGesture;
@property (nonatomic, weak) UIScrollView *desktopScrollView;

@end

static UIWindow *ADPanelWindow = nil;
// 去重:shouldActivate 与 activateShortcut 两个触发点都会请求呈现,
// 同一 bundle 在呈现待执行/面板已存在时只认第一次。
static NSString *ADPresentPendingBundleID = nil;
static BOOL ADPresentPending = NO;

@implementation ADDataViewController

#pragma mark - Icon Helpers

static inline SBIconImageView *ADGetIconImageViewFromIconView(SBIconView *iconView) {
    if (!iconView) return nil;

    SBIconImageView *iconImageView = nil;

    if ([iconView respondsToSelector:@selector(iconImageView)]) {
        iconImageView = [iconView performSelector:@selector(iconImageView)];
    } else if ([iconView respondsToSelector:@selector(_iconImageView)]) {
        iconImageView = [iconView _iconImageView];
    } else {
        Ivar ivar = class_getInstanceVariable(object_getClass(iconView), "_iconImageView");
        if (ivar) {
            iconImageView = object_getIvar(iconView, ivar);
        }
    }

    if (!iconImageView) {
        for (UIView *subview in iconView.subviews) {
            if ([subview isKindOfClass:NSClassFromString(@"SBIconImageView")]) {
                iconImageView = (SBIconImageView *)subview;
                break;
            }
        }
    }

    return iconImageView;
}

static inline CGFloat ADIconContinuousCornerRadiusForSide(CGFloat side) {
    // 58pt 图标用 13 左右会比较接近系统那种“微圆”
    return round(side * 0.224f);
}

static UIImage *ADRoundedSquareIconImage(UIImage *image) {
    if (!image) return nil;

    CGSize size = image.size;
    CGFloat side = MIN(size.width, size.height);
    CGRect cropRect = CGRectMake((size.width - side) * 0.5f,
                                 (size.height - side) * 0.5f,
                                 side,
                                 side);

    UIGraphicsBeginImageContextWithOptions(CGSizeMake(side, side), NO, image.scale);
    CGContextRef ctx = UIGraphicsGetCurrentContext();

    CGFloat radius = ADIconContinuousCornerRadiusForSide(side);
    UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, side, side)
                                                    cornerRadius:radius];
    [path addClip];

    [image drawAtPoint:CGPointMake(-cropRect.origin.x, -cropRect.origin.y)];

    UIImage *roundedImage = UIGraphicsGetImageFromCurrentImageContext();
    CGContextFlush(ctx);
    UIGraphicsEndImageContext();

    return roundedImage;
}

- (void)applyRoundedStyleToPreviewIconView {
    self.iconImageView.clipsToBounds = YES;
    self.iconImageView.layer.masksToBounds = YES;
    self.iconImageView.contentMode = UIViewContentModeScaleAspectFill;
    self.iconImageView.layer.cornerRadius = ADIconContinuousCornerRadiusForSide(58.0);

    if (@available(iOS 13.0, *)) {
        self.iconImageView.layer.cornerCurve = kCACornerCurveContinuous;
    }
}

- (instancetype)initWithAppData:(ADAppData *)data {
    if (self = [super init]) {
        ADDataPresentationConfiguration *config = [[ADDataPresentationConfiguration alloc] init];
        
        self.presentationManager = [[ADDataPresentationManager alloc] initWithConfiguration:config];
        
        self.transitioningDelegate = self.presentationManager;
        self.modalPresentationStyle = UIModalPresentationCustom;
        
        self.appData = data;

        self.mainDataSource = [[ADMainDataSource alloc] initWithAppData:self.appData dataViewController:self];
        self.moreDataSource = [[ADMoreDataSource alloc] initWithAppData:self.appData dataViewController:self];
        
        [self initializeViews];
        
        [self configureViewWithAppData];
    }
    return self;
}

#pragma mark - Used from Force Touch Menu

+ (void)presentControllerFromSBIconView:(SBIconView *)iconView fromContextMenu:(BOOL)contextMenu {
    [self presentControllerFromSBIconView:iconView bundleIdentifier:nil fromContextMenu:contextMenu];
}

+ (void)presentControllerFromSBIconView:(SBIconView *)iconView bundleIdentifier:(NSString *)bundleIdentifier fromContextMenu:(BOOL)contextMenu {
    if (!iconView) {
        [self showAlertWithTitle:@"AppData" message:[NSString stringWithFormat:@"Could not fetch app data.\n\nError: Empty icon view."]];
        return;
    }
    
    // Find Icon Image View (iOS 15/16+ 兼容)
    SBIconImageView *_iconImageView = nil;
    if ([iconView respondsToSelector:@selector(iconImageView)]) {
        _iconImageView = [iconView performSelector:@selector(iconImageView)];
    } else if ([iconView respondsToSelector:@selector(_iconImageView)]) {
        _iconImageView = [iconView _iconImageView];
    } else {
        _iconImageView = object_getIvar(iconView, class_getInstanceVariable(object_getClass(iconView), "_iconImageView"));
    }
    
    if (!_iconImageView) {
        for (UIView *subview in iconView.subviews) {
            if ([subview isKindOfClass:NSClassFromString(@"SBIconImageView")]) {
                _iconImageView = (SBIconImageView *)subview;
                break;
            }
        }
    }
    
    if (!_iconImageView) {
        [self showAlertWithTitle:@"AppData" message:[NSString stringWithFormat:@"Could not fetch app data.\n\nError: could not find icon image view."]];
        return;
    }
    [self presentControllerFromSBIconImageView:_iconImageView iconView:iconView bundleIdentifier:bundleIdentifier fromContextMenu:contextMenu];
}

#pragma mark - Used from Swipe Up

+ (void)presentControllerFromSBIconImageView:(SBIconImageView *)iconImageView fromContextMenu:(BOOL)contextMenu {
    SBIconView *iconView = (SBIconView *)[iconImageView superview];
    if (![iconView respondsToSelector:@selector(icon)]) {
        iconView = (SBIconView *)[iconView superview];
    }
    [self presentControllerFromSBIconImageView:iconImageView iconView:iconView bundleIdentifier:nil fromContextMenu:contextMenu];
}

#pragma mark - Internal

+ (void)presentControllerFromSBIconImageView:(SBIconImageView *)iconImageView iconView:(SBIconView *)iconView bundleIdentifier:(NSString *)preferredBundleIdentifier fromContextMenu:(BOOL)contextMenu {
    // 文件夹内图标的祖先是文件夹控制器，长按菜单收起时它在呈现/收起链上，
    // 从它 present 会静默失败。统一改走 keyWindow 顶层控制器（见下方呈现重试）。
    UIViewController *rootController = [self ad_topmostViewControllerForIconView:iconView];
    
    // iOS 15+ 兼容新的 BundleID 提取逻辑
    if ([iconView respondsToSelector:@selector(icon)] && [iconImageView respondsToSelector:@selector(contentsImage)]) {
        SBIcon *icon = iconView.icon;
        NSString *bundleID = preferredBundleIdentifier.length ? preferredBundleIdentifier : nil;
        if (!bundleID && [icon respondsToSelector:@selector(applicationBundleIdentifier)]) {
            bundleID = [icon performSelector:@selector(applicationBundleIdentifier)];
        }
        if (!bundleID && [icon respondsToSelector:@selector(applicationBundleID)]) {
            bundleID = [icon performSelector:@selector(applicationBundleID)];
        }
        
        if (!bundleID) {
            [self showAlertFromViewController:rootController
                                        title:@"AppData"
                                      message:@"Could not fetch bundle ID."
                                  cancelTitle:@"Okay"];
            return;
        }
        
        // 去重:同一应用的呈现已排队或面板窗口已存在时,第二次触发直接忽略。
        if ((ADPresentPending || ADPanelWindow)
            && [ADPresentPendingBundleID isEqualToString:bundleID]) {
            return;
        }
        ADPresentPending = YES;
        ADPresentPendingBundleID = [bundleID copy];

        ADAppData *appData = [ADAppData appDataForBundleIdentifier:bundleID iconImage:iconImageView.contentsImage];
        if (appData) {
            appData.iconView = iconView;
            
            [ADHelper ad_selectionFeedback];
            ADDataViewController *dataViewController = [[ADDataViewController alloc] initWithAppData:appData];
            
            // ================= 新增：拦截桌面滑动 =================
            UIView *superview = iconView.superview;
            while (superview) {
                if ([superview isKindOfClass:NSClassFromString(@"SBIconScrollView")] || [superview isKindOfClass:[UIScrollView class]]) {
                    UIScrollView *scrollView = (UIScrollView *)superview;
                    dataViewController.desktopScrollView = scrollView;
                    // 禁用再启用 pan 手势，强制打断当前的手指滑动事件追踪
                    scrollView.panGestureRecognizer.enabled = NO;
                    scrollView.panGestureRecognizer.enabled = YES;
                    scrollView.scrollEnabled = NO; // 临时禁用滚动
                    break;
                }
                superview = superview.superview;
            }
            // ====================================================

            if (IS_IPAD) {
                dataViewController.contentView.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner | kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner;
                dataViewController.presentationManager.configuration.fadeAnimationAlpha = 0;
                dataViewController.presentationManager.configuration.fadeAnimation = YES;
                dataViewController.presentationManager.configuration.customFrameHandler = ^CGRect(UIView *containerView) {
                    CGSize size = CGSizeMake(containerView.frame.size.width * 0.5, containerView.frame.size.height * 0.5);
                    return CGRectMake(containerView.frame.size.width/2 - size.width/2,
                                      containerView.frame.size.height/2 - size.height/2,
                                      size.width, size.height);
                };
            } else {
                dataViewController.dockDismissed = [self.class dismissFloatingDockIfNeededWithCompletion:nil];
            }
            // 长按菜单来源先等菜单收起再呈现（桌面/文件夹内一致）。
            // 关键：必须在延迟前同步捕获图标所在 windowScene。非编辑状态下
            // 点菜单项后文件夹会关闭，延迟后 iconView.window 已为 nil，
            // 届时再取场景只能靠 connectedScenes 猜，猜到非前台场景时
            // 独立窗口建在看不见的场景里，表现为偶尔打不开；编辑状态
            // 文件夹不关闭、图标还在窗口里，所以能打开。
            UIWindowScene *capturedScene = iconView.window.windowScene;
            // 文件夹内非编辑状态选菜单项后文件夹会关闭(系统军刀优雅关闭
            // 手势也会关),关闭动画期间呈现会被系统收掉;编辑状态文件夹
            // 不关所以能打开。文件夹内等关闭动画结束再呈现。
            BOOL inFolder = NO;
            for (UIView *ancestor = iconView.superview; ancestor; ancestor = ancestor.superview) {
                NSString *name = NSStringFromClass([ancestor class]);
                if ([name containsString:@"FolderContainer"]
                    || ([name containsString:@"FolderView"] && ![name containsString:@"Root"])) {
                    inFolder = YES;
                    break;
                }
            }
            NSTimeInterval initialDelay = contextMenu ? (inFolder ? 0.85 : 0.4) : 0;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(initialDelay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                ADPresentPending = NO;
                [self ad_presentDataViewController:dataViewController iconView:iconView scene:capturedScene attempt:0];
            });
        } else {
            ADPresentPending = NO;
            ADPresentPendingBundleID = nil;
        }
    } else {
        [self showAlertFromViewController:rootController
                                    title:@"AppData"
                                  message:[NSString stringWithFormat:@"Could not fetch app data.\n\n%@ is not a valid icon class.", [iconView class]]
                              cancelTitle:@"Okay"];
    }
}


#pragma mark - Presentation Helpers

+ (UIViewController *)ad_topmostViewControllerForIconView:(SBIconView *)iconView {
    UIWindow *window = iconView.window;
    if (!window) {
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if (![scene isKindOfClass:[UIWindowScene class]]) continue;
            for (UIWindow *candidate in ((UIWindowScene *)scene).windows) {
                if (candidate.isKeyWindow) { window = candidate; break; }
            }
            if (window) break;
        }
    }
    if (!window) window = [UIApplication sharedApplication].keyWindow;
    UIViewController *top = window.rootViewController;
    while (top.presentedViewController && !top.presentedViewController.isBeingDismissed) {
        top = top.presentedViewController;
    }
    return top;
}

+ (void)ad_teardownPanelWindow {
    UIWindow *window = ADPanelWindow;
    ADPanelWindow = nil;
    window.hidden = YES;
    window.rootViewController = nil;
}

// 文件夹内图标的祖先/呈现上下文是文件夹控制器，面板从它呈现会被
// 裁在文件夹视图内（或被文件夹背景盖住），表现为点了无法展开；
// 上一版改走顶层控制器仍会沿 presented 链落回文件夹控制器。
// 改在独立全屏窗口里呈现，彻底绕开桌面/文件夹的控制器层级，
// 桌面与文件夹内走同一条路径。
+ (void)ad_presentDataViewController:(ADDataViewController *)dataViewController iconView:(SBIconView *)iconView scene:(UIWindowScene *)capturedScene attempt:(NSUInteger)attempt {
    if (dataViewController.presentingViewController) return;
    [self ad_teardownPanelWindow];

    // 优先用延迟前捕获的场景；兜底时只选前台活跃场景，
    // 不再随便拿 connectedScenes 的第一个（可能是锁屏等非前台场景）。
    UIWindowScene *scene = capturedScene ?: iconView.window.windowScene;
    if (!scene) {
        for (UIScene *candidate in [UIApplication sharedApplication].connectedScenes) {
            if ([candidate isKindOfClass:[UIWindowScene class]]
                && candidate.activationState == UISceneActivationStateForegroundActive) {
                scene = (UIWindowScene *)candidate;
                break;
            }
        }
    }
    if (!scene) {
        for (UIScene *candidate in [UIApplication sharedApplication].connectedScenes) {
            if ([candidate isKindOfClass:[UIWindowScene class]]) {
                scene = (UIWindowScene *)candidate;
                break;
            }
        }
    }
    UIWindow *window = scene ? [[UIWindow alloc] initWithWindowScene:scene]
                             : [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    window.frame = [UIScreen mainScreen].bounds;
    window.windowLevel = UIWindowLevelAlert + 1;
    window.backgroundColor = [UIColor clearColor];

    UIViewController *container = [UIViewController new];
    container.view.backgroundColor = [UIColor clearColor];
    container.definesPresentationContext = YES;
    window.rootViewController = container;
    ADPanelWindow = window;
    [window makeKeyAndVisible];

    dispatch_async(dispatch_get_main_queue(), ^{
        if (ADPanelWindow != window) return;
        [container presentViewController:dataViewController animated:YES completion:^{
            if (dataViewController.presentingViewController) {
                // 看门狗:文件夹关闭动画可能把刚呈现的面板收掉(presenting
                // 变 nil)或藏掉窗口。旧版 presenting 为 nil 时直接放弃,
                // 表现为文件夹内非编辑状态点了没反应。现只要不是用户主动
                // 关闭,就拆窗重呈,最多 5 次。
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.7 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    if (dataViewController.ad_userDismissed) return;
                    if (ADPanelWindow == window
                        && dataViewController.presentingViewController
                        && dataViewController.view.window == window
                        && !window.hidden) return;
                    if (attempt >= 5) {
                        if (ADPanelWindow == window) [self ad_teardownPanelWindow];
                        ADPresentPendingBundleID = nil;
                        if (dataViewController.desktopScrollView) {
                            dataViewController.desktopScrollView.scrollEnabled = YES;
                        }
                        return;
                    }
                    if (ADPanelWindow == window) [self ad_teardownPanelWindow];
                    if (dataViewController.presentingViewController) {
                        [dataViewController dismissViewControllerAnimated:NO completion:^{
                            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                                [self ad_presentDataViewController:dataViewController iconView:iconView scene:scene attempt:attempt + 1];
                            });
                        }];
                    } else {
                        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                            [self ad_presentDataViewController:dataViewController iconView:iconView scene:scene attempt:attempt + 1];
                        });
                    }
                });
                return;
            }
            // 呈现被吞（多为菜单收起动画未完）时有限重试，
            // 最后仍失败才拆窗并恢复桌面滚动，避免透明窗口挡触摸。
            if (attempt < 5) {
                if (ADPanelWindow == window) [self ad_teardownPanelWindow];
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    [self ad_presentDataViewController:dataViewController iconView:iconView scene:scene attempt:attempt + 1];
                });
            } else {
                if (ADPanelWindow == window) [self ad_teardownPanelWindow];
                if (dataViewController.desktopScrollView) {
                    dataViewController.desktopScrollView.scrollEnabled = YES;
                }
            }
        }];
    });
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor clearColor];
    
    UITapGestureRecognizer *tapGesture = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismiss)];
    tapGesture.delegate = self;
    tapGesture.cancelsTouchesInView = NO;
    [self.view addGestureRecognizer:tapGesture];
    
    UISwipeGestureRecognizer *swipeUpDownGesture = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(dismiss)];
    swipeUpDownGesture.delegate = self;
    [swipeUpDownGesture setDirection:UISwipeGestureRecognizerDirectionDown | UISwipeGestureRecognizerDirectionUp];
    [self.view addGestureRecognizer:swipeUpDownGesture];
    
    self.screenEdgeGesture = [[UIScreenEdgePanGestureRecognizer alloc] initWithTarget:self action:@selector(screenEdgeSwiped:)];
    if (self.view.semanticContentAttribute == UISemanticContentAttributeForceRightToLeft) {
        self.screenEdgeGesture.edges = UIRectEdgeRight;
    } else {
        self.screenEdgeGesture.edges = UIRectEdgeLeft;
    }
    
    [self applyAppearanceStyles];
}

- (void)screenEdgeSwiped:(UIScreenEdgePanGestureRecognizer *)screenGesture {
    [self switchTableViews];
}

- (void)dismiss {
    self.ad_userDismissed = YES;
    ADPresentPendingBundleID = nil;
    [self dismissAppDataControllerAnimated:YES completion:nil];
}

- (void)dismissAppDataControllerAnimated:(BOOL)animated completion:(void(^)(void))completion {
    // 恢复逻辑已经转移到下方生命周期中，这里只需负责关闭 Controller
    [self dismissViewControllerAnimated:animated completion:completion];
}

// ================= 核心修复：利用生命周期自动恢复防滑与 Dock =================
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    
    // isBeingDismissed 判断确保：只有在面板真正被关闭时才恢复。
    // 如果是从面板弹出相册选取图片，不触发恢复。
    if (self.isBeingDismissed) {
        if (self.dockDismissed) {
            self.dockDismissed = NO;
            [self.class presentFloatingDockIfNeeded];
        }
        
        if (self.desktopScrollView) {
            self.desktopScrollView.scrollEnabled = YES;
        }
    }
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    // 面板真正关闭后拆掉独立窗口；从面板弹出相册/提示框时
    // isBeingDismissed 为 NO，不拆。
    if (self.isBeingDismissed) {
        [self.class ad_teardownPanelWindow];
    }
}

- (void)dealloc {
    // 兜底保障：当应用进入后台 SpringBoard 直接回收内存强制销毁时，强制恢复桌面滑动
    if (_desktopScrollView) {
        _desktopScrollView.scrollEnabled = YES;
    }
}
// =======================================================================

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return UIInterfaceOrientationMaskPortrait;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch {
    UIView *touchedView = touch.view;
    
    if ([touchedView isKindOfClass:NSClassFromString(@"UITableViewCellContentView")]) {
        return NO;
    }
    
    if ([touchedView isKindOfClass:[UIButton class]] || [touchedView isDescendantOfView:self.contentView]) {
        return NO;
    }
    
    return YES;
}

- (void)configureViewWithAppData {
    // 初始化时，如果本地有自定义图标，则读取显示，否则显示原始图标
    NSString *bundleID = self.appData.bundleIdentifier;
    NSString *customPath = [NSString stringWithFormat:@"/var/mobile/Library/Preferences/AppDataIcons/%@.png", bundleID];
    if ([[NSFileManager defaultManager] fileExistsAtPath:customPath]) {
        self.iconImageView.image = [UIImage imageWithContentsOfFile:customPath];
    } else {
        self.iconImageView.image = self.appData.iconImage;
    }

    [self applyRoundedStyleToPreviewIconView];
    
    self.appStoreButton.hidden = ![self.appData hasAppStoreApp];
    
    if ([self.appData isApplication]) {
        NSString *customIconName = self.appData.customIconName;
        [self.nameLabel setTitle:customIconName ?: self.appData.name forState:UIControlStateNormal];
        [self.identifierLabel setTitle:self.appData.bundleIdentifier forState:UIControlStateNormal];
        if (self.appData.diskUsage > 0 && self.appData.diskUsageString) {
            self.versionLabel.text = [self.appData.version stringByAppendingFormat:@"  —  %@", self.appData.diskUsageString];
        } else {
            self.versionLabel.text = self.appData.version;
        }
    } else {
        [self.nameLabel setTitle:@"Not an Application" forState:UIControlStateNormal];
        [self.nameLabel setEnabled:NO];
        
        [self.identifierLabel setTitle:@"No Bundle Identifier" forState:UIControlStateNormal];
        [self.identifierLabel setEnabled:NO];
        
        [self.versionLabel setText:@"—"];
        
        self.identifierCopyButton.hidden = YES;
        self.nameEditButton.hidden = YES;
    }
}

- (void)initializeViews {
    self.contentView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:[ADAppearance.sharedInstance blurEffectStyle]]];
    self.contentView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.contentView.translatesAutoresizingMaskIntoConstraints = NO;
    self.contentView.clipsToBounds = YES;
    self.contentView.layer.cornerRadius = 15;
    self.contentView.layer.maskedCorners = kCALayerMaxXMinYCorner | kCALayerMinXMinYCorner;
    [self.view addSubview:self.contentView];
    [self.contentView.topAnchor constraintEqualToAnchor:self.view.topAnchor].active = YES;
    [self.contentView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor].active = YES;
    [self.contentView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor].active = YES;
    [self.contentView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor].active = YES;
    
    UIView *containerView = [UIView new];
    containerView.backgroundColor = [UIColor clearColor];
    containerView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView.contentView addSubview:containerView];
    [containerView.topAnchor constraintEqualToAnchor:self.contentView.topAnchor].active = YES;
    [containerView.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor].active = YES;
    [containerView.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor].active = YES;
    [containerView.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor].active = YES;

    [self addSubviewsToContainer:containerView];
}

- (void)addSubviewsToContainer:(UIView *)containerView {
    self.appStoreButton = [UIButton buttonWithType:UIButtonTypeCustom];
    [self.appStoreButton setImage:[[ADHelper imageNamed:@"AppStoreButton"] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate] forState:UIControlStateNormal];
    [self.appStoreButton addTarget:self action:@selector(didTapAppStoreButton:) forControlEvents:UIControlEventTouchUpInside];
    self.appStoreButton.translatesAutoresizingMaskIntoConstraints = NO;
    [containerView addSubview:self.appStoreButton];
    [self.appStoreButton.topAnchor constraintEqualToAnchor:containerView.topAnchor constant:9].active = YES;
    [self.appStoreButton.trailingAnchor constraintEqualToAnchor:containerView.trailingAnchor constant:-9].active = YES;
    [self.appStoreButton setContentEdgeInsets:UIEdgeInsetsMake(6, 6, 6, 6)];
    [self.appStoreButton.heightAnchor constraintEqualToConstant:30].active = YES;
    [self.appStoreButton.widthAnchor constraintEqualToConstant:30].active = YES;
    
    self.iconImageView = [[UIImageView alloc] init];
    self.iconImageView.userInteractionEnabled = NO;
    [self.iconImageView setTranslatesAutoresizingMaskIntoConstraints:NO];
    [containerView addSubview:self.iconImageView];
    [self.iconImageView.leadingAnchor constraintEqualToAnchor:containerView.leadingAnchor constant:15].active = YES;
    [self.iconImageView.topAnchor constraintEqualToAnchor:containerView.topAnchor constant:15].active = YES;
    [self.iconImageView.widthAnchor constraintEqualToConstant:58].active = YES;
    [self.iconImageView.heightAnchor constraintEqualToConstant:58].active = YES;
    [self applyRoundedStyleToPreviewIconView];

    UIButton *iconButton = [UIButton buttonWithType:UIButtonTypeCustom];
    iconButton.translatesAutoresizingMaskIntoConstraints = NO;
    iconButton.backgroundColor = [UIColor clearColor];
    [iconButton addTarget:self action:@selector(didTapIconImageView:) forControlEvents:UIControlEventTouchUpInside];
    [containerView addSubview:iconButton];
    [iconButton.leadingAnchor constraintEqualToAnchor:self.iconImageView.leadingAnchor].active = YES;
    [iconButton.topAnchor constraintEqualToAnchor:self.iconImageView.topAnchor].active = YES;
    [iconButton.widthAnchor constraintEqualToAnchor:self.iconImageView.widthAnchor].active = YES;
    [iconButton.heightAnchor constraintEqualToAnchor:self.iconImageView.heightAnchor].active = YES;
    
    self.nameLabel = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.nameLabel addTarget:self action:@selector(didTapNameButton:) forControlEvents:UIControlEventTouchUpInside];
    self.nameLabel.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    self.nameLabel.titleLabel.font = [UIFont systemFontOfSize:17];
    
    [self.nameLabel setTitle:@"-" forState:UIControlStateNormal];
    self.nameLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [containerView addSubview:self.nameLabel];
    [self.nameLabel.topAnchor constraintEqualToAnchor:containerView.topAnchor constant:15].active = YES;
    [self.nameLabel.leadingAnchor constraintEqualToAnchor:self.iconImageView.trailingAnchor constant:11].active = YES;
    [self.nameLabel.heightAnchor constraintEqualToConstant:22].active = YES;
    [self.nameLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.appStoreButton.leadingAnchor constant:-(22 + 11)].active = YES;
    
    UIImage *nameEditImage = nil;
    if (@available(iOS 13.0, *)) {
        UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithWeight:UIImageSymbolWeightBold];
        nameEditImage = [[UIImage systemImageNamed:@"square.and.pencil" withConfiguration:config] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    } else {
        nameEditImage = [[ADHelper imageNamed:@"EditIconButton"] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    }
    self.nameEditButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.nameEditButton setImage:nameEditImage forState:UIControlStateNormal];
    [self.nameEditButton addTarget:self action:@selector(didTapNameButton:) forControlEvents:UIControlEventTouchUpInside];
    [self.nameEditButton setTranslatesAutoresizingMaskIntoConstraints:NO];
    [containerView addSubview:self.nameEditButton];
    [self.nameEditButton setContentEdgeInsets:UIEdgeInsetsMake(4.75, 4.75, 4.75, 4.75)];
    [self.nameEditButton.heightAnchor constraintEqualToConstant:22].active = YES;
    [self.nameEditButton.widthAnchor constraintEqualToConstant:22].active = YES;
    [self.nameEditButton.centerYAnchor constraintEqualToAnchor:self.nameLabel.centerYAnchor].active = YES;
    [self.nameEditButton.leadingAnchor constraintEqualToAnchor:self.nameLabel.trailingAnchor constant:2].active = YES;
    
    self.identifierLabel = [UIButton buttonWithType:UIButtonTypeCustom];
    [self.identifierLabel addTarget:self action:@selector(didTapIdentifierButton:) forControlEvents:UIControlEventTouchUpInside];
    self.identifierLabel.titleLabel.font = [UIFont systemFontOfSize:14];
    [self.identifierLabel setTitle:@"-" forState:UIControlStateNormal];
    self.identifierLabel.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    self.identifierLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [containerView addSubview:self.identifierLabel];
    [self.identifierLabel.topAnchor constraintEqualToAnchor:self.nameLabel.bottomAnchor constant:2].active = YES;
    [self.identifierLabel.leadingAnchor constraintEqualToAnchor:self.iconImageView.trailingAnchor constant:11].active = YES;
    [self.identifierLabel.heightAnchor constraintEqualToConstant:20.16].active = YES;
    [self.identifierLabel.trailingAnchor constraintLessThanOrEqualToAnchor:containerView.trailingAnchor constant:-(22 + 11)].active = YES;

    UIImage *clipboardImage = nil;
    if (@available(iOS 13.0, *)) {
        UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithWeight:UIImageSymbolWeightBold];
        clipboardImage = [[UIImage systemImageNamed:@"doc.on.clipboard" withConfiguration:config] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    } else {
        clipboardImage = [[ADHelper imageNamed:@"ClipboardButton"] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    }
    self.identifierCopyButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.identifierCopyButton setImage:clipboardImage forState:UIControlStateNormal];
    [self.identifierCopyButton addTarget:self action:@selector(didTapIdentifierButton:) forControlEvents:UIControlEventTouchUpInside];
    [self.identifierCopyButton setTranslatesAutoresizingMaskIntoConstraints:NO];
    [containerView addSubview:self.identifierCopyButton];
    [self.identifierCopyButton setContentEdgeInsets:UIEdgeInsetsMake(5, 5, 5, 5)];
    [self.identifierCopyButton.heightAnchor constraintEqualToConstant:22].active = YES;
    [self.identifierCopyButton.widthAnchor constraintEqualToConstant:22].active = YES;
    [self.identifierCopyButton.centerYAnchor constraintEqualToAnchor:self.identifierLabel.centerYAnchor].active = YES;
    [self.identifierCopyButton.leadingAnchor constraintEqualToAnchor:self.identifierLabel.trailingAnchor constant:1].active = YES;
    
    self.versionLabel = [[UILabel alloc] init];
    self.versionLabel.font = [UIFont systemFontOfSize:13];
    self.versionLabel.text = @"-";
    self.versionLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [containerView addSubview:self.versionLabel];
    [self.versionLabel.topAnchor constraintEqualToAnchor:self.identifierLabel.bottomAnchor].active = YES;
    [self.versionLabel.leadingAnchor constraintEqualToAnchor:self.iconImageView.trailingAnchor constant:11].active = YES;
    [self.versionLabel.trailingAnchor constraintEqualToAnchor:containerView.trailingAnchor constant:-11].active = YES;
    [self.versionLabel.heightAnchor constraintEqualToConstant:20.16].active = YES;
    
    // Create Table View
    self.tableView = [self createTableViewWithDataSource:self.mainDataSource];
    [self.tableView registerClass:ADTitleSectionHeaderView.class forHeaderFooterViewReuseIdentifier:ADTitleSectionHeaderView.reuseIdentifier];
    [containerView addSubview:self.tableView];
    
    self.moreTableView = [self createTableViewWithDataSource:self.moreDataSource];
    [self.moreTableView registerClass:ADExpandableSectionHeaderView.class forHeaderFooterViewReuseIdentifier:ADExpandableSectionHeaderView.reuseIdentifier];
    [self.moreTableView registerClass:ADTitleSectionHeaderView.class forHeaderFooterViewReuseIdentifier:ADTitleSectionHeaderView.reuseIdentifier];
    self.moreTableView.hidden = YES;
    [containerView addSubview:self.moreTableView];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self layoutTableViews];
}

- (void)applyAppearanceStyles {
    // Apply blur effect to contentView
    self.contentView.effect = [UIBlurEffect effectWithStyle:[ADAppearance.sharedInstance blurEffectStyle]];

    // Apply text colors
    UIColor *primaryLabelColor = [ADAppearance.sharedInstance primaryTextColor];
    UIColor *secondaryLabelsColor = [ADAppearance.sharedInstance secondaryTextColor];

    [self.nameLabel setTitleColor:primaryLabelColor forState:UIControlStateNormal];
    [self.identifierLabel setTitleColor:secondaryLabelsColor forState:UIControlStateNormal];
    self.versionLabel.textColor = secondaryLabelsColor;
    [self.identifierCopyButton setTintColor:secondaryLabelsColor];
    [self.nameEditButton setTintColor:secondaryLabelsColor];
    [self.appStoreButton setTintColor:secondaryLabelsColor];
    
    self.tableView.separatorColor = [ADAppearance.sharedInstance tableSeparatorColor];
    self.moreTableView.separatorColor = [ADAppearance.sharedInstance tableSeparatorColor];
}

- (void)traitCollectionDidChange:(UITraitCollection *)collection {
    [super traitCollectionDidChange:collection];
    [self applyAppearanceStyles];
    [self.tableView reloadData];
    [self.moreTableView reloadData];
}

- (UITableView *)createTableViewWithDataSource:(id)dataSource {
    UITableView *tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleGrouped];
    tableView.showsVerticalScrollIndicator = NO;
    tableView.backgroundColor = [UIColor clearColor];
    tableView.delegate = dataSource;
    tableView.dataSource = dataSource;
    return tableView;
}

- (void)layoutTableViews {
    CGFloat y = self.iconImageView.frame.origin.y + self.iconImageView.frame.size.height + 15;
    CGRect frame = CGRectMake(0, y, self.tableView.superview.frame.size.width, self.tableView.superview.frame.size.height - y);
    self.tableView.frame = frame;
    self.moreTableView.frame = frame;
}

#pragma mark - Actions

- (void)didTapNameButton:(UIButton *)button {
    [ADHelper ad_selectionFeedback];
    [self showCustomIconNameInterface];
}

- (void)didTapIdentifierButton:(UIButton *)button {
    if (!self.isCopyingIdentifier) {
        self.isCopyingIdentifier = YES;
        
        NSString *currentTitle = self.identifierLabel.titleLabel.text;
        [[UIPasteboard generalPasteboard] setString:currentTitle ?: @""];
        
        [self.identifierLabel setTitle:@"Copied to clipboard" forState:UIControlStateNormal];
        
        [ADHelper ad_successFeedback];
        
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 0.7 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            [self.identifierLabel setTitle:currentTitle forState:UIControlStateNormal];
            self.isCopyingIdentifier = NO;
        });
    }
}

- (void)didTapAppStoreButton:(UIButton *)button {
    if (IS_IPAD) {
        [self dismissAppDataControllerAnimated:YES completion:^{
            [self.appData openInAppStore];
        }];
    } else {
        [self.appData openInAppStore];
    }
}

- (void)showCustomIconNameInterface {
    UIAlertController *alertController = [UIAlertController alertControllerWithTitle:@"修改名称" message:@"输入新的应用图标名称" preferredStyle:UIAlertControllerStyleAlert];
    [alertController addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:^(UIAlertAction * _Nonnull action) {
        if (self.dockDismissed && IS_IPAD) [self.class presentFloatingDockIfNeeded];
    }]];
    [alertController addAction:[UIAlertAction actionWithTitle:@"修改" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        [self.appData setCustomIconName:alertController.textFields.firstObject.text];
        [self.nameLabel setTitle:self.appData.name forState:UIControlStateNormal];
        if (self.dockDismissed && IS_IPAD) [self.class presentFloatingDockIfNeeded];
    }]];
    [alertController addAction:[UIAlertAction actionWithTitle:@"重置" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        [self.appData setCustomIconName:nil];
        [self.nameLabel setTitle:self.appData.name forState:UIControlStateNormal];
        if (self.dockDismissed && IS_IPAD) [self.class presentFloatingDockIfNeeded];
    }]];
    [alertController addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.clearButtonMode = UITextFieldViewModeAlways;
        textField.placeholder = @"应用名称";
        textField.text = self.nameLabel.titleLabel.text;
    }];
    if (IS_IPAD) {
        self.dockDismissed = [self.class dismissFloatingDockIfNeededWithCompletion:^{
            [self presentViewController:alertController animated:YES completion:nil];
        }];
        if (!self.dockDismissed) {
            [self presentViewController:alertController animated:YES completion:nil];
        }
    } else {
        [self presentViewController:alertController animated:YES completion:nil];
    }
}

- (void)switchTableViews {
    UITableView *activeTableView = self.tableView.hidden ? self.moreTableView : self.tableView;
    UITableView *inactiveTableView = self.tableView.hidden ? self.tableView : self.moreTableView;
    
    BOOL isPresenting = [activeTableView isEqual:self.tableView];
    
    CGRect activeInitialFrame = activeTableView.frame;
    CGRect activeEndFrame = CGRectMake(0 - activeTableView.frame.size.width, activeTableView.frame.origin.y, activeTableView.frame.size.width, activeTableView.frame.size.height);
    
    CGRect inactiveInitialFrame = CGRectMake(activeTableView.frame.size.width, activeTableView.frame.origin.y, activeTableView.frame.size.width, activeTableView.frame.size.height);
    CGRect inactiveEndFrame = activeTableView.frame;
    
    if (isPresenting) {
        [self.view addGestureRecognizer:self.screenEdgeGesture];
    } else {
        [self.view removeGestureRecognizer:self.screenEdgeGesture];
        CGRect tmp = activeEndFrame;
        activeEndFrame = inactiveInitialFrame;
        inactiveInitialFrame = tmp;
    }
    
    activeTableView.frame = activeInitialFrame;
    inactiveTableView.frame = inactiveInitialFrame;

    activeTableView.hidden = NO;
    inactiveTableView.hidden = NO;
    
    activeTableView.alpha = 1.0;
    inactiveTableView.alpha = 0.0;
    
    [UIView animateWithDuration:0.25 animations:^{
        activeTableView.frame = activeEndFrame;
        inactiveTableView.frame = inactiveEndFrame;
        
        activeTableView.alpha = 0.0;
        inactiveTableView.alpha = 1.0;
    } completion:^(BOOL finished) {
        activeTableView.hidden = YES;
    }];
}

#pragma mark - Dock Controller

+ (SBFloatingDockController *)floatingDockController {
    if (NSClassFromString(@"SBIconController") && [NSClassFromString(@"SBIconController") respondsToSelector:@selector(sharedInstance)]) {
        SBIconController *iconController = [NSClassFromString(@"SBIconController") sharedInstance];
        if ([iconController respondsToSelector:@selector(floatingDockController)]) {
            return [iconController floatingDockController];
        }
    }
    return nil;
}

+ (BOOL)dismissFloatingDockIfNeededWithCompletion:(void(^)(void))completion {
    SBFloatingDockController *dockController = [self floatingDockController];
    if ([dockController respondsToSelector:@selector(_dismissFloatingDockIfPresentedAnimated:completionHandler:)] &&
        [dockController respondsToSelector:@selector(isFloatingDockPresented)]) {
        if ([dockController isFloatingDockPresented]) {
            [dockController _dismissFloatingDockIfPresentedAnimated:YES completionHandler:completion];
            return YES;
        }
    }
    return NO;
}

+ (void)presentFloatingDockIfNeeded {
    SBFloatingDockController *dockController = [self floatingDockController];
    if ([dockController respondsToSelector:@selector(_dismissFloatingDockIfPresentedAnimated:completionHandler:)] &&
        [dockController respondsToSelector:@selector(isFloatingDockPresented)]) {
        if (![dockController isFloatingDockPresented]) {
            [dockController _presentFloatingDockIfDismissedAnimated:YES completionHandler:^{}];
        }
    }
}

#pragma mark - Alert Helpers

+ (void)showAlertWithTitle:(NSString *)title message:(NSString *)message {
    [self showAlertFromViewController:nil title:title message:message cancelTitle:@"Okay"];
}

+ (void)showAlertFromViewController:(UIViewController *)viewController title:(NSString *)title message:(NSString *)message cancelTitle:(NSString *)cancelTitle {
    UIAlertController *alertController = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alertController addAction:[UIAlertAction actionWithTitle:cancelTitle style:UIAlertActionStyleCancel handler:nil]];
    [viewController ?: [UIApplication sharedApplication].keyWindow.rootViewController presentViewController:alertController animated:YES completion:nil];
}

#pragma mark - Custom Icon Replacement

- (void)didTapIconImageView:(id)sender {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"修改图标"
                                                                   message:@"选择要执行的操作"
                                                            preferredStyle:UIAlertControllerStyleAlert];

    [alert addAction:[UIAlertAction actionWithTitle:@"从相册选择"
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction * _Nonnull action) {
        [self performSelector:@selector(presentImagePickerForCustomIcon) withObject:nil afterDelay:0.05];
    }]];

    [alert addAction:[UIAlertAction actionWithTitle:@"恢复默认图标"
                                              style:UIAlertActionStyleDestructive
                                            handler:^(UIAlertAction * _Nonnull action) {
        [self resetCustomIcon];
    }]];

    [alert addAction:[UIAlertAction actionWithTitle:@"取消"
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];

    BOOL dismissed = [self.class dismissFloatingDockIfNeededWithCompletion:^{
        [self presentViewController:alert animated:YES completion:nil];
    }];
    self.dockDismissed = dismissed;

    if (!dismissed) {
        [self presentViewController:alert animated:YES completion:nil];
    }
}

- (void)presentImagePickerForCustomIcon {
    UIImagePickerController *picker = [[UIImagePickerController alloc] init];
    picker.delegate = self;
    picker.sourceType = UIImagePickerControllerSourceTypePhotoLibrary;
    picker.allowsEditing = YES;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary<NSString *,id> *)info {
    [picker dismissViewControllerAnimated:YES completion:nil];
    
    UIImage *image = info[UIImagePickerControllerEditedImage] ?: info[UIImagePickerControllerOriginalImage];
    if (image) {
        [self saveCustomIcon:image];
    }
    
    if (self.dockDismissed && IS_IPAD) {
        [self.class presentFloatingDockIfNeeded];
    }
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    [picker dismissViewControllerAnimated:YES completion:nil];
    
    if (self.dockDismissed && IS_IPAD) {
        [self.class presentFloatingDockIfNeeded];
    }
}

- (void)saveCustomIcon:(UIImage *)image {
    NSString *bundleID = self.appData.bundleIdentifier;
    if (!bundleID) return;

    NSString *dirPath = @"/var/mobile/Library/Preferences/AppDataIcons";
    if (![[NSFileManager defaultManager] fileExistsAtPath:dirPath]) {
        [[NSFileManager defaultManager] createDirectoryAtPath:dirPath
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:nil];
    }

    UIImage *finalImage = ADRoundedSquareIconImage(image);
    if (!finalImage) {
        finalImage = image;
    }
    
    NSString *path = [dirPath stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.png", bundleID]];
    [UIImagePNGRepresentation(finalImage) writeToFile:path atomically:YES];
    [[NSNotificationCenter defaultCenter] postNotificationName:@"AppDataCustomIconsChanged" object:nil];

    [self refreshSBIcon];
}

- (void)resetCustomIcon {
    NSString *bundleID = self.appData.bundleIdentifier;
    if (!bundleID) return;

    NSString *path = [NSString stringWithFormat:@"/var/mobile/Library/Preferences/AppDataIcons/%@.png", bundleID];
    if ([[NSFileManager defaultManager] fileExistsAtPath:path]) {
        [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:@"AppDataCustomIconsChanged" object:nil];

    [self refreshSBIcon];
    [self dismiss];
}

- (void)refreshSBIcon {
    NSString *bundleID = self.appData.bundleIdentifier;
    NSString *path = [NSString stringWithFormat:@"/var/mobile/Library/Preferences/AppDataIcons/%@.png", bundleID];
    
    // 1. 刷新当前 AppData 面板显示的图标
    if ([[NSFileManager defaultManager] fileExistsAtPath:path]) {
        self.iconImageView.image = [UIImage imageWithContentsOfFile:path];
    } else {
        self.iconImageView.image = self.appData.iconImage;
    }

    [self applyRoundedStyleToPreviewIconView];

    // 2. 优先刷新当前桌面 icon image view
    if (self.appData.iconView) {
        SBIconImageView *iconImageView = ADGetIconImageViewFromIconView(self.appData.iconView);
        if (iconImageView && [iconImageView respondsToSelector:@selector(appDataPreferencesChanged)]) {
            [iconImageView performSelector:@selector(appDataPreferencesChanged)];
        }
    }

    // 3. 兜底通知 SpringBoard icon model
    if (self.appData.iconView && [self.appData.iconView respondsToSelector:@selector(icon)]) {
        id sbIcon = [self.appData.iconView performSelector:@selector(icon)];
        if ([sbIcon respondsToSelector:@selector(iconImageDidUpdate:)]) {
            [sbIcon performSelector:@selector(iconImageDidUpdate:) withObject:nil];
        }
    }
}

@end
