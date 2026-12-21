#import <AppKit/AppKit.h>
#import "notch.h"
#import "apple_artwork.h"

typedef void (*StatusAction)(const char *);

@interface MPStatusController : NSObject
@property NSStatusItem *item;
@property NSImage *logo;
@property MPNotch *notch;
@property StatusAction action;
@property (strong) id fullscreenShortcut;
@end

@implementation MPStatusController
- (void)refresh {
    [self.notch layout];
    // Keep one entry point when playback stops or the camera screen goes away.
    self.item.visible = !self.notch.panel.visible;
}

- (void)geometryChanged:(NSNotification *)note {
    [self refresh];
    if (self.action) self.action("reposition-mini");
}

- (void)menuAction:(NSMenuItem *)sender { self.action([sender.representedObject UTF8String]); }

- (void)clicked:(NSView *)sender {
    [self clicked:sender event:NSApp.currentEvent];
}

- (void)clicked:(NSView *)sender event:(NSEvent *)event {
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
    button.image = logo;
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
    CGFloat inset = screen.safeAreaInsets.top;
    if (inset <= 0) inset = MAX(NSStatusBar.systemStatusBar.thickness,
                                NSMaxY(screen.frame) - NSMaxY(screen.visibleFrame));
    // Let AppKit align the fractional camera inset to the usable screen edge.
    NSPoint topLeft = NSMakePoint(NSMidX(screen.frame) - NSWidth(window.frame) / 2,
                                  NSMaxY(screen.frame) - inset);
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

void updateNotch(const char *url, bool active, bool playing) {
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
