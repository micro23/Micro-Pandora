#import <AppKit/AppKit.h>
#import "notch.h"

// A single menu-bar item keeps the mini player and transport buttons together.
typedef void (*StatusAction)(const char *);

// AppKit lays out right-aligned menu items from the trailing edge. Reserve
// room beside the camera for the system media capsule and overflow control.
static CGFloat statusBudget(NSRect frame, NSRect screen, NSRect rightArea, CGFloat padding) {
    if (NSIsEmptyRect(frame) || NSIsEmptyRect(screen)) return 160;
    CGFloat edge = NSMinX(screen);
    if (!NSIsEmptyRect(rightArea) && NSMaxX(frame) > NSMinX(rightArea))
        edge = NSMinX(rightArea) + 88;
    return MAX(26, floor(NSMaxX(frame) - edge - padding - 6));
}

// Decorative views should forward clicks to the underlying status button.
@interface MPStatusArtwork : NSImageView
@end
@implementation MPStatusArtwork
- (NSView *)hitTest:(NSPoint)point { return nil; }
@end
@interface MPStatusTitle : NSTextField
@end
@implementation MPStatusTitle
- (NSView *)hitTest:(NSPoint)point { return nil; }
@end

@interface MPStatusController : NSObject
@property MPNotch *notch;
@property NSStatusItem *item;
@property NSButton *toggle;
@property NSButton *skip;
@property NSImageView *logoView;
@property NSTextField *trackLabel;
@property NSString *trackText;
@property NSString *song;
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
    NSStatusBarButton *button = self.item.button;
    NSWindow *window = button.window;
    NSScreen *screen = window.screen;
    CGFloat padding = MAX(0, NSWidth(window.frame) - NSWidth(button.bounds));
    CGFloat budget = statusBudget(window.frame, screen.frame, screen.auxiliaryTopRightArea, padding);
    BOOL controls = self.station && (self.background || NSApp.hidden) && budget >= 78;
    CGFloat textStart = controls ? 78 : 26;
    CGFloat textWidth = 0;
    NSString *text = self.trackText ?: @"";
    if (self.station && self.trackText.length && budget - textStart >= 60) {
        NSDictionary *attributes = @{NSFontAttributeName: self.trackLabel.font};
        CGFloat measured = [text sizeWithAttributes:attributes].width;
        if (self.song.length && measured + 8 > budget - textStart && budget - textStart < 140) {
            text = self.song;
            measured = [text sizeWithAttributes:attributes].width;
        }
        textWidth = MIN(MIN(250, ceil(measured) + 8), budget - textStart);
    }
    if (self.item.length != textStart + textWidth) self.item.length = textStart + textWidth;
    CGFloat height = NSHeight(button.bounds);
    self.logoView.frame = NSMakeRect(4, (height - 17) / 2, 17, 17);
    self.toggle.hidden = self.skip.hidden = !controls;
    self.trackLabel.hidden = textWidth == 0;
    self.trackLabel.stringValue = text;
    CGFloat line = ceil(self.trackLabel.intrinsicContentSize.height);
    self.trackLabel.frame = NSMakeRect(textStart, floor((height - line) / 2), textWidth, line);
}

- (void)geometryChanged:(NSNotification *)note {
    [self.notch layout];
    // Wait until the status window and its content have both resized.
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(refresh) object:nil];
    [self performSelector:@selector(refresh) withObject:nil afterDelay:0.2];
}

- (void)visibilityChanged:(NSNotification *)note { [self refresh]; }
- (void)playPause:(id)sender { self.action("toggle"); }
- (void)next:(id)sender { self.action("next"); }
- (void)menuAction:(NSMenuItem *)sender { self.action([sender.representedObject UTF8String]); }

- (void)clicked:(NSStatusBarButton *)sender {
    [self clicked:sender event:NSApp.currentEvent];
}

- (void)clicked:(NSStatusBarButton *)sender event:(NSEvent *)event {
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
        return;
    }
    if (event.type == NSEventTypeOtherMouseUp) {
        self.action("toggle");
        return;
    }
    // AppKit can deliver clicks on child controls to the status item itself.
    // Use the actual subview frames, including the full menu bar height.
    if (event && event.type != NSEventTypeKeyDown && event.type != NSEventTypeKeyUp) {
        NSPoint location = event.window == sender.window
            ? event.locationInWindow : sender.window.mouseLocationOutsideOfEventStream;
        CGFloat x = [sender convertPoint:location fromView:nil].x;
        for (NSButton *control in @[self.toggle, self.skip]) {
            if (control.hidden || x < NSMinX(control.frame) || x >= NSMaxX(control.frame)) continue;
            if (control.enabled) [control sendAction:control.action to:control.target];
            return;
        }
    }
    self.action("mini");
}
@end

static MPStatusController *player;

void installStatusItem(StatusAction action, const char *iconPath) {
    player = [MPStatusController new];
    player.notch = [MPNotch new];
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
    player.logoView = [MPStatusArtwork new];
    player.logoView.image = logo;
    player.logoView.frame = NSMakeRect(4, 0, 17, 17);
    player.logoView.imageScaling = NSImageScaleProportionallyUpOrDown;
    [player.item.button addSubview:player.logoView];
    player.trackLabel = [MPStatusTitle labelWithString:@""];
    player.trackLabel.font = [NSFont systemFontOfSize:NSFont.systemFontSize];
    player.trackLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
    player.trackLabel.cell.usesSingleLineMode = YES;
    player.trackLabel.hidden = YES;
    [player.item.button addSubview:player.trackLabel];
    player.toggle = [player control:@"play.fill" label:@"Play" x:26 selector:@selector(playPause:)];
    player.skip = [player control:@"forward.end.fill" label:@"Next" x:51 selector:@selector(next:)];
    for (NSString *name in @[NSApplicationDidHideNotification, NSApplicationDidUnhideNotification]) {
        [NSNotificationCenter.defaultCenter addObserver:player selector:@selector(visibilityChanged:)
                                                 name:name object:NSApp];
    }
    for (NSString *name in @[NSWindowDidMoveNotification, NSWindowDidResizeNotification,
                             NSWindowDidChangeScreenNotification]) {
        [NSNotificationCenter.defaultCenter addObserver:player selector:@selector(geometryChanged:)
                                                 name:name object:button.window];
    }
    [NSNotificationCenter.defaultCenter addObserver:player selector:@selector(geometryChanged:)
                                             name:NSApplicationDidChangeScreenParametersNotification object:NSApp];
    [player refresh];
}

void updateStatusItem(const char *title, const char *song, bool station, bool playing, bool canSkip) {
    player.station = station;
    player.trackText = @(title);
    player.song = @(song);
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
    [player.notch hide];
    [NSObject cancelPreviousPerformRequestsWithTarget:player];
    [NSNotificationCenter.defaultCenter removeObserver:player];
    [NSStatusBar.systemStatusBar removeStatusItem:player.item];
    player = nil;
}

void updateNotch(const char *url, bool active, bool playing) {
    MPNotch *n = player.notch;
    n.active = active;
    n.playing = playing;
    n.peak = 0;
    if (!active || !playing) [(MPNotchView *)n.panel.contentView reset];
    NSString *source = active ? @(url) : @"";
    if (![source isEqual:n.source]) {
        n.source = source;
        NSURL *file = [NSURL URLWithString:source];
        n.art = file.isFileURL ? [[NSImage alloc] initWithContentsOfFile:file.path] : nil;
    }
    if (!n.art) n.art = player.logoView.image;
    [n layout];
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
