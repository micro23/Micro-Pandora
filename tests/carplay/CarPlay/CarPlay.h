#import <UIKit/UIKit.h>
// macOS-only stand-ins for checking control flow and template limits.
static NSUInteger tabLimit = 4, rowLimit = 12, buttonLimit = 3;
static BOOL rejectTabs;
typedef NSUInteger CPLimitableUserInterface;
enum { CPLimitableUserInterfaceLists = 2 };
@protocol CPSessionConfigurationDelegate
@end
@interface CPSessionConfiguration : NSObject
@property CPLimitableUserInterface limitedUserInterfaces;
@end
@implementation CPSessionConfiguration
- (instancetype)initWithDelegate:(id)delegate {
    return [super init];
}
@end
enum {
    CPPlaybackActionPause,
    CPPlaybackActionPlay,
    CPPlaybackPresentationNone,
    CPListItemPlayingIndicatorLocationTrailing
};
@protocol CPTemplateApplicationSceneDelegate
@end
@protocol CPSelectableListItem
@end
typedef NSObject CPTemplateApplicationScene;
@interface CPTemplate : NSObject
@property(copy) NSString *tabTitle;
@property(strong) UIImage *tabImage;
@end
@implementation CPTemplate
@end
@interface CPListItem : NSObject <CPSelectableListItem>
@property(copy) NSString *text, *detail;
@property(strong) UIImage *image;
@property NSInteger playingIndicatorLocation;
@property BOOL enabled, playing;
@property(copy) void (^handler)(id<CPSelectableListItem>, dispatch_block_t);
@end
@implementation CPListItem
- (instancetype)initWithText:(NSString *)text detailText:(NSString *)detail image:(UIImage *)image {
    self = [super init];
    self.text = text;
    self.detail = detail;
    self.image = image;
    self.enabled = YES;
    return self;
}
- (instancetype)initWithText:(NSString *)text detailText:(NSString *)detail {
    return [self initWithText:text detailText:detail image:nil];
}
+ (CGSize)maximumImageSize {
    return CGSizeMake(64, 64);
}
@end
@interface CPListSection : NSObject
@property(copy) NSArray *rows;
@end
@implementation CPListSection
- (instancetype)initWithItems:(NSArray *)items {
    self = [super init];
    self.rows = items;
    return self;
}
@end
@interface CPButton : NSObject
@property(copy) NSString *title;
@property BOOL enabled, selected;
@property(copy) void (^handler)(CPButton *);
@end
@implementation CPButton
- (instancetype)initWithImage:(UIImage *)image handler:(void (^)(CPButton *))handler {
    self = [super init];
    self.handler = handler;
    self.enabled = YES;
    return self;
}
@end
typedef CPButton CPNowPlayingButton;
typedef CPButton CPNowPlayingImageButton;
@interface CPPlaybackConfiguration : NSObject
@end
@implementation CPPlaybackConfiguration
- (instancetype)initWithPreferredPresentation:(NSInteger)p
                               playbackAction:(NSInteger)a
                                  elapsedTime:(CMTime)t
                                     duration:(CMTime)d {
    return [super init];
}
@end
@interface CPThumbnailImage : NSObject
@property(strong) UIImage *image;
@end
@implementation CPThumbnailImage
- (instancetype)initWithImage:(UIImage *)image {
    self = [super init];
    self.image = image;
    return self;
}
@end
@interface CPListTemplateDetailsHeader : NSObject
@property BOOL adaptiveBackgroundStyle;
@property(strong) CPPlaybackConfiguration *playbackConfiguration;
@property(strong) CPThumbnailImage *thumbnail;
@property(copy) NSString *title, *subtitle;
@property(copy) NSArray *buttons;
@end
@implementation CPListTemplateDetailsHeader
+ (NSInteger)maximumActionButtonCount {
    return buttonLimit;
}
- (instancetype)initWithThumbnail:(CPThumbnailImage *)thumbnail
                            title:(NSString *)title
                         subtitle:(NSString *)subtitle
                     bodyVariants:(NSArray *)body
                    actionButtons:(NSArray *)buttons {
    self = [super init];
    self.thumbnail = thumbnail;
    self.title = title;
    self.subtitle = subtitle;
    self.buttons = buttons;
    return self;
}
@end
@protocol CPNowPlayingTemplateObserver
@end
@interface CPBarButton : NSObject
@property(copy) NSString *title;
@property BOOL enabled;
@property(copy) void (^handler)(CPBarButton *);
@end
@implementation CPBarButton
- (instancetype)initWithImage:(UIImage *)image handler:(void (^)(CPBarButton *))action {
    self = [super init];
    self.enabled = YES;
    self.handler = action;
    return self;
}
- (instancetype)initWithTitle:(NSString *)title handler:(void (^)(CPBarButton *))action {
    self = [super init];
    self.title = title;
    self.enabled = YES;
    self.handler = action;
    return self;
}
@end
@interface CPListTemplate : CPTemplate
@property(copy) NSArray *leadingNavigationBarButtons, *trailingNavigationBarButtons;
@property(strong) CPListTemplateDetailsHeader *listHeader;
@property(copy) NSArray<CPListItem *> *rows;
@end
@implementation CPListTemplate
+ (NSUInteger)maximumItemCount {
    return rowLimit;
}
- (instancetype)initWithTitle:(NSString *)title sections:(NSArray *)sections {
    return [super init];
}
- (void)updateSections:(NSArray<CPListSection *> *)sections {
    self.rows = sections[0].rows;
    NSCAssert(self.rows.count <= rowLimit, @"Over row limit");
}
@end
@interface CPTabBarTemplate : CPTemplate
@property(copy) NSArray *templates;
@property(strong) CPTemplate *selectedTemplate;
@end
@implementation CPTabBarTemplate
+ (NSUInteger)maximumTabCount {
    return tabLimit;
}
- (instancetype)initWithTemplates:(NSArray *)templates {
    self = [super init];
    self.templates = templates;
    self.selectedTemplate = templates.firstObject;
    NSCAssert(templates.count <= tabLimit, @"tab overflow");
    return self;
}
- (void)selectTemplate:(CPTemplate *)page {
    NSCAssert([self.templates containsObject:page], @"no such tab");
    self.selectedTemplate = page;
}
@end
@interface CPNowPlayingTemplate : CPTemplate
@property BOOL albumArtistButtonEnabled;
@property BOOL upNextButtonEnabled;
@property(copy) NSString *upNextTitle;
@property(copy) NSArray *buttons;
@end
@implementation CPNowPlayingTemplate
- (void)addObserver:(id)observer {
}
- (void)removeObserver:(id)observer {
}
+ (instancetype)sharedTemplate {
    static CPNowPlayingTemplate *instance;
    if (!instance)
        instance = [self new];
    return instance;
}
- (void)updateNowPlayingButtons:(NSArray *)buttons {
    self.buttons = buttons;
    NSCAssert(buttons.count <= 5, @"button overflow");
}
@end
@interface CPInterfaceController : NSObject
@property(strong) CPTemplate *rootTemplate, *topTemplate;
@end
@implementation CPInterfaceController
- (void)setRootTemplate:(CPTemplate *)t animated:(BOOL)a completion:(void (^)(BOOL, NSError *))done {
    if (rejectTabs && [t isKindOfClass:CPTabBarTemplate.class]) {
        done(NO, nil);
        return;
    }
    self.rootTemplate = t;
    self.topTemplate = t;
    if (done)
        done(YES, nil);
}
- (void)pushTemplate:(CPTemplate *)t animated:(BOOL)a completion:(void (^)(BOOL, NSError *))done {
    NSCAssert(![(CPTabBarTemplate *)self.rootTemplate isKindOfClass:CPTabBarTemplate.class] ||
                  ![((CPTabBarTemplate *)self.rootTemplate).templates containsObject:t],
              @"push duplicate");
    self.topTemplate = t;
    done(YES, nil);
}
- (void)popToRootTemplateAnimated:(BOOL)a completion:(void (^)(BOOL, NSError *))done {
    self.topTemplate = self.rootTemplate;
    done(YES, nil);
}
@end
