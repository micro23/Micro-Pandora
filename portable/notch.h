// Included by status.m. Coordinates are in AppKit screen points.
#import <AppKit/AppKit.h>

static BOOL notchFrames(NSRect left, NSRect right, NSRect *cover, NSRect *meter) {
    CGFloat h = ceil(MIN(NSHeight(left), NSHeight(right)));
    if (h < 26 || NSWidth(left) < h || NSWidth(right) < 26 ||
        NSMinX(right) <= NSMaxX(left)) return NO;
    *cover = NSMakeRect(NSMaxX(left) - h, NSMaxY(left) - h, h, h);
    *meter = NSMakeRect(NSMinX(right), NSMaxY(right) - h, 26, h);
    return YES;
}

// Nonactivating panels must accept the first click even with another app in front.
@interface MPIslandButton : NSButton
@end
@implementation MPIslandButton
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)rightMouseUp:(NSEvent *)event { [self sendAction:self.action to:self.target]; }
@end

// Artwork is navigation, not a transport surface. Use the real event
// received by the cover for context gestures, never NSApp.currentEvent.
@interface MPMiniCoverButton : MPIslandButton
@end
@implementation MPMiniCoverButton
- (void)mouseDown:(NSEvent *)event {
    if (event.modifierFlags & (NSEventModifierFlagShift | NSEventModifierFlagControl)) {
        [self sendAction:@selector(showStatusMenu:) to:self.target];
        return;
    }
    [super mouseDown:event];
}
- (void)rightMouseDown:(NSEvent *)event {}
- (void)rightMouseUp:(NSEvent *)event { [self sendAction:@selector(showStatusMenu:) to:self.target]; }
@end

@interface MPNotchView : NSView {
    CGFloat bars[5];
}
@property NSImage *art;

- (void)pushLevel:(CGFloat)level;
- (void)reset;
@end

@implementation MPNotchView
- (void)reset {
    memset(bars, 0, sizeof(bars));
    self.needsDisplay = YES;
}
- (void)pushLevel:(CGFloat)level {
    memmove(bars, bars + 1, sizeof(bars) - sizeof(*bars));
    bars[4] = level;
    self.needsDisplay = YES;
}
- (void)drawRect:(NSRect)dirty {
    NSRect r = self.bounds;
    CGFloat w = NSWidth(r), h = NSHeight(r);
    [NSColor.blackColor setFill];
    [[NSBezierPath bezierPathWithRoundedRect:r xRadius:9 yRadius:9] fill];
    NSRectFill(NSMakeRect(0, h / 2, w, h / 2));
    CGFloat size = MIN(24, h - 8);
    NSRect target = NSMakeRect((h-size)/2, (h-size)/2, size, size);
    [NSGraphicsContext saveGraphicsState];
    [[NSBezierPath bezierPathWithRoundedRect:target xRadius:5 yRadius:5] addClip];
    [self.art drawInRect:target];
    [NSGraphicsContext restoreGraphicsState];
    [[NSColor colorWithSRGBRed:1 green:.76 blue:.58 alpha:1] setFill];
    for (int i = 0; i < 5; ++i) {
        CGFloat height = 3 + bars[i] * (17 - 4 * abs(i - 2));
        NSRect bar = NSMakeRect(w - 23 + i * 4, (h-height)/2, 2.5, height);
        [[NSBezierPath bezierPathWithRoundedRect:bar xRadius:1.25 yRadius:1.25] fill];
    }
}
@end

static NSPanel *notchPanel(id target) {
    NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0,0,26,38)
        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
        backing:NSBackingStoreBuffered defer:NO];
    panel.opaque = NO;
    panel.backgroundColor = NSColor.clearColor;
    panel.hasShadow = NO;
    panel.canHide = NO;
    panel.hidesOnDeactivate = NO;
    panel.animationBehavior = NSWindowAnimationBehaviorNone;
    // The system bar can cover peers at NSMainMenuWindowLevel on a normal desktop.
    panel.level = NSStatusWindowLevel;
    panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
        NSWindowCollectionBehaviorStationary | NSWindowCollectionBehaviorIgnoresCycle |
        NSWindowCollectionBehaviorFullScreenAuxiliary;
    MPNotchView *view = [[MPNotchView alloc] initWithFrame:panel.contentView.bounds];
    panel.contentView = view;
    MPIslandButton *cover = [[MPMiniCoverButton alloc] initWithFrame:NSZeroRect];
    cover.accessibilityLabel = @"Album cover — Open mini player";
    cover.action = @selector(openTransport:);
    MPIslandButton *meter = [[MPIslandButton alloc] initWithFrame:NSZeroRect];
    meter.accessibilityLabel = @"Audio meter — Open mini player";
    meter.action = @selector(clicked:);
    for (MPIslandButton *button in @[cover, meter]) {
        button.bordered = NO;
        button.toolTip = button.accessibilityLabel;
        button.title = @"";
        button.target = target;
        [view addSubview:button];
    }
    return panel;
}

@interface MPNotch : NSObject
@property NSPanel *panel;
@property (weak) id target;
@property NSString *source;
@property NSImage *art;
@property BOOL active;
@property BOOL playing;
@property double lastFrame;
@property CGFloat peak;
@end

@implementation MPNotch
- (void)hide {
    [self.panel orderOut:nil];
}
- (void)layout {
    NSRect cover, meter;
    if (self.active) {
        for (NSScreen *screen in NSScreen.screens) {
            if (!notchFrames(screen.auxiliaryTopLeftArea, screen.auxiliaryTopRightArea,
                             &cover, &meter)) continue;
            // Join across the housing so its rounded corners do not leak wallpaper.
            if (!self.panel) self.panel = notchPanel(self.target);
            MPNotchView *view = (MPNotchView *)self.panel.contentView;
            view.art = self.art;
            view.needsDisplay = YES;
            NSRect frame = NSUnionRect(cover, meter);
            if (!NSEqualRects(self.panel.frame, frame))
                [self.panel setFrame:frame display:YES];
            view.subviews.firstObject.frame = [self.panel convertRectFromScreen:cover];
            view.subviews.lastObject.frame = [self.panel convertRectFromScreen:meter];
            if (!self.panel.visible) [self.panel orderFrontRegardless];
            return;
        }
    }
    [self hide];
}
@end
