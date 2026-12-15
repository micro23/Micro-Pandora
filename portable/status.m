#import <AppKit/AppKit.h>

// A single menu-bar item keeps the mini player and transport buttons together.
typedef void (*StatusAction)(const char *);

@interface MPStatusController : NSObject
@property NSStatusItem *item;
@property NSButton *toggle;
@property NSButton *skip;
@property NSImage *logo;
@property NSImage *wideLogo;
@property NSImageView *logoView;
@property NSTextField *trackLabel;
@property NSString *trackText;
@property StatusAction action;
@property BOOL background;
@property BOOL station;
@end

@implementation MPStatusController
- (NSButton *)control:(NSString *)symbol label:(NSString *)label x:(CGFloat)x selector:(SEL)action {
    NSImage *image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:label];
    NSButton *button = [NSButton buttonWithImage:image target:self action:action];
    button.bordered = NO;
    button.toolTip = label;
    button.frame = NSMakeRect(x, 0, 25, self.item.button.bounds.size.height);
    button.autoresizingMask = NSViewHeightSizable;
    [self.item.button addSubview:button];
    return button;
}

- (void)refresh {
    BOOL compact = self.station && (self.background || NSApp.hidden);
    CGFloat textStart = compact ? 78 : 26;
    CGFloat textWidth = 0;
    if (self.station && self.trackText.length) {
        NSDictionary *attributes = @{NSFontAttributeName: self.trackLabel.font};
        CGFloat measured = [self.trackText sizeWithAttributes:attributes].width;
        textWidth = MIN(250, ceil(measured) + 8);
    }
    self.item.length = textStart + textWidth;
    // NSStatusBarButton centers its image in the full item width. Once the
    // track label widens the item, that puts the logo on top of the text.
    // Keep the logo in a fixed leading slot while the label is visible.
    self.item.button.image = compact ? self.wideLogo : (textWidth ? nil : self.logo);
    self.logoView.hidden = compact || textWidth == 0;
    self.trackLabel.hidden = textWidth == 0;
    self.trackLabel.stringValue = self.trackText ?: @"";
    self.trackLabel.frame = NSMakeRect(textStart, 0, textWidth,
                                       self.item.button.bounds.size.height);
    self.toggle.hidden = self.skip.hidden = !compact;
}

- (void)visibilityChanged:(NSNotification *)note { [self refresh]; }
- (void)playPause:(id)sender { self.action("toggle"); }
- (void)next:(id)sender { self.action("next"); }
- (void)menuAction:(NSMenuItem *)sender { self.action([sender.representedObject UTF8String]); }

- (void)clicked:(NSStatusBarButton *)sender {
    NSEvent *event = NSApp.currentEvent;
    if (event.type == NSEventTypeRightMouseUp ||
        (event.modifierFlags & (NSEventModifierFlagShift | NSEventModifierFlagControl))) {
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
    } else {
        self.action(event.type == NSEventTypeOtherMouseUp ? "toggle" : "mini");
    }
}
@end

static MPStatusController *player;

void installStatusItem(StatusAction action, const char *iconPath) {
    player = [MPStatusController new];
    player.action = action;
    player.item = [NSStatusBar.systemStatusBar statusItemWithLength:26];
    player.item.autosaveName = @"Micro-Pandora";
    NSStatusBarButton *button = player.item.button;
    button.target = player;
    button.action = @selector(clicked:);
    [button sendActionOn:NSEventMaskLeftMouseUp | NSEventMaskRightMouseUp | NSEventMaskOtherMouseUp];
    [button setAccessibilityLabel:@"Micro-Pandora mini player"];
    NSImage *logo = [[NSImage alloc] initWithContentsOfFile:@(iconPath)];
    logo.size = NSMakeSize(17, 17);
    player.logo = logo;
    player.wideLogo = [NSImage imageWithSize:NSMakeSize(69, 17) flipped:NO drawingHandler:^BOOL(NSRect rect) {
        [logo drawAtPoint:NSZeroPoint fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1];
        return YES;
    }];
    player.logoView = [NSImageView new];
    player.logoView.image = logo;
    player.logoView.frame = NSMakeRect(4, 0, 17, 17);
    player.logoView.imageScaling = NSImageScaleProportionallyUpOrDown;
    player.logoView.hidden = YES;
    [player.item.button addSubview:player.logoView];
    player.trackLabel = [NSTextField labelWithString:@""];
    player.trackLabel.font = [NSFont systemFontOfSize:NSFont.systemFontSize];
    player.trackLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    player.trackLabel.cell.usesSingleLineMode = YES;
    player.trackLabel.hidden = YES;
    [player.item.button addSubview:player.trackLabel];
    player.toggle = [player control:@"play.fill" label:@"Play" x:26 selector:@selector(playPause:)];
    player.skip = [player control:@"forward.end.fill" label:@"Next" x:51 selector:@selector(next:)];
    for (NSString *name in @[NSApplicationDidHideNotification, NSApplicationDidUnhideNotification]) {
        [NSNotificationCenter.defaultCenter addObserver:player selector:@selector(visibilityChanged:)
                                                 name:name object:NSApp];
    }
    [player refresh];
}

void updateStatusItem(const char *title, bool station, bool playing, bool canSkip) {
    player.station = station;
    player.trackText = @(title);
    player.item.button.toolTip = player.trackText.length ? player.trackText : @"Micro-Pandora";
    player.item.button.accessibilityLabel = player.trackText.length
        ? player.trackText : @"Micro-Pandora mini player";
    NSString *label = playing ? @"Pause" : @"Play";
    player.toggle.toolTip = label;
    player.toggle.image = [NSImage imageWithSystemSymbolName:playing ? @"pause.fill" : @"play.fill"
                                   accessibilityDescription:label];
    player.skip.enabled = canSkip;
    [player refresh];
}

void statusBackground(bool background) {
    player.background = background;
    [player refresh];
}

void statusAnchor(int *x, int *y) {
    NSRect frame = player.item.button.window.frame;
    *x = (int)NSMidX(frame);
    *y = (int)(NSMaxY(NSScreen.screens.firstObject.frame) - NSMinY(frame));
}

void removeStatusItem(void) {
    [NSNotificationCenter.defaultCenter removeObserver:player];
    [NSStatusBar.systemStatusBar removeStatusItem:player.item];
    player = nil;
}
