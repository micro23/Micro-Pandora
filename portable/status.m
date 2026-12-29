#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import "notch.h"
#import "apple_artwork.h"

typedef void (*StatusAction)(const char *);

static const CGFloat MPIdleStatusWidth = 26;
static const CGFloat MPTransportStatusWidth = 88;

@interface MPTransportPill : NSView
@end
@implementation MPTransportPill
- (void)drawRect:(NSRect)dirtyRect {
    // Semantic ink works against both the light desktop and dark menu bars.
    [[NSColor.labelColor colorWithAlphaComponent:0.13] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:NSHeight(self.bounds)/2
                                   yRadius:NSHeight(self.bounds)/2] fill];
}
- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    self.needsDisplay = YES;
}
@end

@interface MPStatusController : NSObject
@property NSStatusItem *item;
@property NSImage *logo;
@property MPNotch *notch;
@property StatusAction action;
@property (strong) id fullscreenShortcut;
@property MPTransportPill *transport;
@property NSButton *coverButton;
@property NSButton *playButton;
@property NSButton *skipButton;
@property BOOL canSkip;
@end

@implementation MPStatusController
- (NSImage *)symbol:(NSString *)name label:(NSString *)label {
    NSImageSymbolConfiguration *config = [NSImageSymbolConfiguration configurationWithPointSize:11
                                                               weight:NSFontWeightSemibold];
    return [[NSImage imageWithSystemSymbolName:name accessibilityDescription:label]
            imageWithSymbolConfiguration:config];
}

- (NSButton *)control:(SEL)selector width:(CGFloat)width buttonClass:(Class)buttonClass {
    NSButton *button = [buttonClass buttonWithImage:[NSImage new] target:self action:selector];
    button.bordered = NO;
    button.imagePosition = NSImageOnly;
    button.imageScaling = NSImageScaleProportionallyDown;
    button.contentTintColor = NSColor.labelColor;
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [[button.widthAnchor constraintEqualToConstant:width] setActive:YES];
    [[button.heightAnchor constraintEqualToConstant:20] setActive:YES];
    return button;
}

- (void)buildTransport {
    self.transport = [MPTransportPill new];
    self.transport.translatesAutoresizingMaskIntoConstraints = NO;
    self.coverButton = [self control:@selector(openTransport:) width:20 buttonClass:MPMiniCoverButton.class];
    self.coverButton.wantsLayer = YES;
    self.coverButton.layer.cornerRadius = 4;
    self.coverButton.layer.masksToBounds = YES;
    self.coverButton.imageScaling = NSImageScaleProportionallyUpOrDown;
    self.coverButton.toolTip = @"Open Micro-Pandora mini player";
    [self.coverButton setAccessibilityLabel:self.coverButton.toolTip];
    self.playButton = [self control:@selector(toggleTransport:) width:22 buttonClass:NSButton.class];
    self.skipButton = [self control:@selector(skipTransport:) width:22 buttonClass:NSButton.class];
    self.skipButton.toolTip = @"Skip forward";
    self.skipButton.image = [self symbol:@"forward.end.fill" label:self.skipButton.toolTip];
    [self.skipButton setAccessibilityLabel:self.skipButton.toolTip];
    NSStackView *row = [NSStackView stackViewWithViews:@[self.coverButton, self.playButton, self.skipButton]];
    row.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    row.spacing = 4;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [self.transport addSubview:row];
    [NSLayoutConstraint activateConstraints:@[
        [self.transport.widthAnchor constraintEqualToConstant:84],
        [self.transport.heightAnchor constraintEqualToConstant:23],
        [row.centerXAnchor constraintEqualToAnchor:self.transport.centerXAnchor],
        [row.centerYAnchor constraintEqualToAnchor:self.transport.centerYAnchor]
    ]];
}

- (void)updateTransport {
    BOOL active = self.notch.active;
    self.transport.hidden = !active;
    self.playButton.enabled = active;
    self.skipButton.enabled = active && self.canSkip;
    NSString *skip = self.canSkip ? @"Skip forward" : @"Skip unavailable for this stream";
    if (![self.skipButton.toolTip isEqualToString:skip]) {
        self.skipButton.toolTip = skip;
        [self.skipButton setAccessibilityLabel:skip];
    }
    NSString *label = self.notch.playing ? @"Pause" : @"Play";
    if (![self.playButton.toolTip isEqualToString:label]) {
        self.playButton.toolTip = label;
        self.playButton.image = [self symbol:self.notch.playing ? @"pause.fill" : @"play.fill" label:label];
        [self.playButton setAccessibilityLabel:label];
    }
    self.coverButton.image = self.notch.art ?: self.logo;
}

- (void)openTransport:(NSView *)sender { if (self.action && self.notch.active) self.action("mini"); }
- (void)toggleTransport:(id)sender { if (self.action && self.notch.active) self.action("toggle"); }
- (void)skipTransport:(id)sender { if (self.action && self.notch.active && self.canSkip) self.action("next"); }

- (void)refresh {
    [self.notch layout];
    // The menu-bar player remains available on every monitor and does not
    // replace macOS Now Playing or the app's separate camera-area surface.
    self.item.visible = YES;
    CGFloat width = self.notch.active ? MPTransportStatusWidth : MPIdleStatusWidth;
    if (self.item.length != width) self.item.length = width;
    NSStatusBarButton *button = self.item.button;
    NSImage *image = self.notch.active ? nil : self.logo;
    if (button.image != image) button.image = image;
    [button setAccessibilityElement:!self.notch.active];
    [self updateTransport];
}

- (void)geometryChanged:(NSNotification *)note {
    [self refresh];
    if (self.action) self.action("reposition-mini");
}

- (void)menuAction:(NSMenuItem *)sender { self.action([sender.representedObject UTF8String]); }

- (void)clicked:(NSView *)sender {
    [self clicked:sender event:NSApp.currentEvent];
}

- (void)showStatusMenu:(NSView *)sender {
    NSMenu *menu = [[NSMenu alloc] init];
    for (NSArray *entry in @[@[@"Open player", @"full"], @[@"Mini player", @"mini"],
                             @[@"Play / Pause", @"toggle"], @[@"Next", @"next"], @[@"Stop", @"stop"],
                             @[@"Preferences", @"settings"], @[@"Quit Micro-Pandora", @"quit"]]) {
        if ([entry[1] isEqual:@"quit"]) [menu addItem:NSMenuItem.separatorItem];
        NSMenuItem *item = [menu addItemWithTitle:entry[0] action:@selector(menuAction:) keyEquivalent:@""];
        item.representedObject = entry[1];
        item.target = self;
    }
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, 0) inView:sender];
}

- (void)clicked:(NSView *)sender event:(NSEvent *)event {
    if (event.type == NSEventTypeRightMouseUp ||
        (event.modifierFlags & (NSEventModifierFlagShift | NSEventModifierFlagControl))) {
        [self showStatusMenu:sender];
        return;
    }
    if (event.type == NSEventTypeOtherMouseUp) {
        self.action("toggle");
        return;
    }
    self.action("mini");
}
@end

static MPStatusController *player;

void installStatusItem(StatusAction action, const char *iconPath) {
    player = [MPStatusController new];
    player.notch = [MPNotch new];
    player.action = action;
    // AppKit handles the Hide menu equivalent before Qt, even when Hide
    // is unavailable in a fullscreen Space. Only handle this app's keys.
    player.fullscreenShortcut = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown
        handler:^NSEvent *(NSEvent *event) {
            NSEventModifierFlags modifiers = event.modifierFlags &
                (NSEventModifierFlagCommand | NSEventModifierFlagOption |
                 NSEventModifierFlagShift | NSEventModifierFlagControl | NSEventModifierFlagFunction);
            if (modifiers != NSEventModifierFlagCommand ||
                !(NSApp.keyWindow.styleMask & NSWindowStyleMaskFullScreen) ||
                ![event.charactersIgnoringModifiers.lowercaseString isEqualToString:@"h"]) return event;
            if (!event.isARepeat) action("hide");
            return nil;
        }];
    player.item = [NSStatusBar.systemStatusBar statusItemWithLength:MPIdleStatusWidth];
    player.item.autosaveName = @"Micro-Pandora";
    NSStatusBarButton *button = player.item.button;
    button.target = player;
    button.action = @selector(clicked:);
    [button sendActionOn:NSEventMaskLeftMouseUp | NSEventMaskRightMouseUp | NSEventMaskOtherMouseUp];
    [button setAccessibilityLabel:@"Micro-Pandora mini player"];
    NSImage *logo = [[NSImage alloc] initWithContentsOfFile:@(iconPath)];
    logo.size = NSMakeSize(17, 17);
    player.logo = logo;
    button.image = logo;
    [player buildTransport];
    [button addSubview:player.transport];
    [NSLayoutConstraint activateConstraints:@[
        [player.transport.centerXAnchor constraintEqualToAnchor:button.centerXAnchor],
        [player.transport.centerYAnchor constraintEqualToAnchor:button.centerYAnchor]
    ]];
    player.notch.target = player;
    [NSNotificationCenter.defaultCenter addObserver:player selector:@selector(geometryChanged:)
                                             name:NSApplicationDidChangeScreenParametersNotification object:NSApp];
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:player selector:@selector(geometryChanged:)
                                             name:NSWorkspaceActiveSpaceDidChangeNotification object:nil];
    [player refresh];
}

void placeMiniPlayer(void *view) {
    NSWindow *window = ((__bridge NSView *)view).window;
    if (!window) return;
    // The cover and meter have different widths. Anchor to the screen,
    // independent of playback, the menu item position and menu bar visibility.
    NSScreen *screen = NSScreen.mainScreen ?: NSScreen.screens.firstObject;
    for (NSScreen *candidate in NSScreen.screens) {
        if (candidate.safeAreaInsets.top > 0 && candidate.auxiliaryTopLeftArea.size.width > 0) {
            screen = candidate;
            break;
        }
    }
    if (!screen) return;
    CGFloat inset = screen.safeAreaInsets.top;
    if (inset <= 0) inset = MAX(NSStatusBar.systemStatusBar.thickness,
                                NSMaxY(screen.frame) - NSMaxY(screen.visibleFrame));
    // Let AppKit align the fractional camera inset to the usable screen edge.
    NSPoint topLeft = NSMakePoint(NSMidX(screen.frame) - NSWidth(window.frame) / 2,
                                  NSMaxY(screen.frame) - inset);
    NSRect area = screen.visibleFrame;
    topLeft.x = MAX(NSMinX(area), MIN(topLeft.x, NSMaxX(area) - NSWidth(window.frame)));
    topLeft.y = MIN(topLeft.y, NSMaxY(area));
    [window setFrameTopLeftPoint:topLeft];
}

void removeStatusItem(void) {
    if (player.fullscreenShortcut) [NSEvent removeMonitor:player.fullscreenShortcut];
    [player.notch hide];
    [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:player];
    [NSNotificationCenter.defaultCenter removeObserver:player];
    [NSStatusBar.systemStatusBar removeStatusItem:player.item];
    player = nil;
}

// The notch and Now Playing usually request the same image together.
// Queue one decode for both. All bookkeeping and AppKit work stays on main.
void MPRequestMacArtwork(NSString *source, MPArtworkHandler handler) {
    static NSMutableDictionary<NSString *, NSMutableArray *> *pending;
    static NSCache<NSString *, NSImage *> *images;
    static dispatch_queue_t worker;
    if (!worker) {
        pending = [NSMutableDictionary new];
        images = [NSCache new];
        images.countLimit = 3;
        worker = dispatch_queue_create("io.github.micro23.micro-pandora.covers",
            dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
    }
    NSImage *cached = [images objectForKey:source];
    if (cached) {
        handler(cached);
        return;
    }
    if (pending[source]) {
        [pending[source] addObject:[handler copy]];
        return;
    }
    pending[source] = [NSMutableArray arrayWithObject:[handler copy]];
    dispatch_async(worker, ^{
        CGImageRef bitmap = MPCopyArtwork(source);
        dispatch_async(dispatch_get_main_queue(), ^{
            NSImage *image = nil;
            if (bitmap) {
                image = [[NSImage alloc] initWithCGImage:bitmap size:NSZeroSize];
                CGImageRelease(bitmap);
                [images setObject:image forKey:source];
            }
            NSArray *callbacks = pending[source];
            [pending removeObjectForKey:source];
            for (MPArtworkHandler callback in callbacks) callback(image);
        });
    });
}

void updateNotch(const char *url, bool active, bool playing, bool canSkip) {
    player.canSkip = canSkip;
    MPNotch *n = player.notch;
    n.active = active;
    n.playing = playing;
    n.peak = 0;
    if (!active || !playing) [(MPNotchView *)n.panel.contentView reset];
    NSString *source = active ? @(url) : @"";
    if (![source isEqual:n.source]) {
        n.source = source;
        n.art = player.logo;
        if (source.length) MPRequestMacArtwork(source, ^(NSImage *image) {
            if (n != player.notch || ![source isEqual:n.source]) return;
            if (!image) {
                n.source = nil; // A later update can retry after a cache miss.
                return;
            }
            n.art = image;
            [player refresh];
        });
    }
    [player refresh];
}

// Consume decoded stereo PCM independently of the full player visualizer.
void notchAudio(const int16_t *samples, size_t bytes) {
    MPNotch *n = player.notch;
    if (!n.playing || !n.panel.visible || bytes < 4) return;
    double sum = 0;
    size_t count = bytes / sizeof(*samples);
    for (size_t i = 0; i < count; ++i) sum += (double)samples[i] * samples[i];
    n.peak = MAX(n.peak, sqrt(sum / count) / 32768.);
    double now = NSProcessInfo.processInfo.systemUptime;
    if (now - n.lastFrame < .05) return;
    n.lastFrame = now;
    [(MPNotchView *)n.panel.contentView pushLevel:MIN(1., sqrt(n.peak * 3.5))];
    n.peak = 0;
}
