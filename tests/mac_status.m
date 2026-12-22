// clang -fobjc-arc -framework AppKit -framework MediaPlayer -framework ImageIO -framework CoreGraphics tests/mac_status.m -o /tmp/check-status
#import "../portable/status.m"
#import "../portable/media.m"
#include <assert.h>

static NSString *received;
static int calls;
static void record(const char *action) {
    received = @(action);
    calls++;
}

static void checkTransport(void) {
    MPStatusController *fixture = [MPStatusController new];
    fixture.action = record;
    fixture.notch = [MPNotch new];
    fixture.logo = [[NSImage alloc] initWithContentsOfFile:@"helpers/micro-pandora.png"];
    assert(fixture.logo);
    [fixture buildTransport];
    [fixture updateTransport];
    assert(fixture.transport.isHidden && !fixture.playButton.isEnabled && !fixture.skipButton.isEnabled);
    fixture.notch.active = YES;
    fixture.notch.playing = YES;
    fixture.canSkip = YES;
    [fixture updateTransport];
    assert(!fixture.transport.isHidden && fixture.playButton.isEnabled && fixture.skipButton.isEnabled);
    assert([fixture.playButton.toolTip isEqual:@"Pause"] && fixture.playButton.image && fixture.skipButton.image);
    assert([fixture.coverButton.accessibilityLabel isEqual:@"Open Micro-Pandora mini player"]);
    assert([fixture.skipButton.accessibilityLabel isEqual:@"Skip forward"]);
    NSView *host = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 88, 24)];
    [host addSubview:fixture.transport];
    [NSLayoutConstraint activateConstraints:@[
        [fixture.transport.centerXAnchor constraintEqualToAnchor:host.centerXAnchor],
        [fixture.transport.centerYAnchor constraintEqualToAnchor:host.centerYAnchor]
    ]];
    [host layoutSubtreeIfNeeded];
    CGFloat priorRight = 0;
    for (NSButton *target in @[fixture.coverButton, fixture.playButton, fixture.skipButton]) {
        NSRect bounds = [target convertRect:target.bounds toView:host];
        assert(NSWidth(bounds) >= 20 && NSHeight(bounds) >= 20);
        assert(NSMinX(bounds) >= priorRight && NSMaxX(bounds) <= NSWidth(host.bounds));
        assert([host hitTest:NSMakePoint(NSMidX(bounds), NSMidY(bounds))] == target);
        priorRight = NSMaxX(bounds);
    }
    NSImage *other = [[NSImage alloc] initWithSize:NSMakeSize(24, 24)];
    fixture.notch.art = other;
    [fixture updateTransport];
    assert(fixture.coverButton.image == other);
    calls = 0;
    [fixture.coverButton performClick:nil];
    assert(calls == 1 && [received isEqual:@"mini"]);
    [fixture.playButton performClick:nil];
    assert(calls == 2 && [received isEqual:@"toggle"]);
    [fixture.skipButton performClick:nil];
    assert(calls == 3 && [received isEqual:@"next"]);
    fixture.notch.playing = NO;
    fixture.canSkip = NO;
    [fixture updateTransport];
    assert([fixture.playButton.toolTip isEqual:@"Play"] && !fixture.skipButton.isEnabled);
    [fixture skipTransport:nil];
    assert(calls == 3);
    [fixture.playButton performClick:nil];
    assert(calls == 4 && [received isEqual:@"toggle"]);
    fixture.notch.active = NO;
    [fixture updateTransport];
    assert(fixture.transport.isHidden && !fixture.playButton.isEnabled);
    [fixture toggleTransport:nil];
    assert(calls == 4);
    puts("Mac menu-bar artwork, play/pause and bounded skip fixture passed");
}

int main(int argc, char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        if (argc > 1 && strcmp(argv[1], "--transport-only") == 0) {
            // No status item, global Now Playing session, or notch is created.
            checkTransport();
            return 0;
        }
        [NSApp finishLaunching];
        installStatusItem(record, "helpers/micro-pandora.png");
        assert(player.item.visible);
        [player clicked:player.item.button event:nil];
        assert([received isEqual:@"mini"]);
        NSRect cover, meter;
        assert(!notchFrames(NSZeroRect, NSZeroRect, &cover, &meter));
        assert(notchFrames(NSMakeRect(0,1074.5,751,37.5), NSMakeRect(959,1074.5,751,37.5),
                           &cover, &meter));
        assert(NSEqualRects(cover, NSMakeRect(713,1074,38,38)));
        assert(NSEqualRects(meter, NSMakeRect(959,1074,26,38)));
        NSString *url = [NSURL fileURLWithPath:@"helpers/micro-pandora.png"].absoluteString;
        registerCommands(record);
        MPRemoteCommandCenter *commands = MPRemoteCommandCenter.sharedCommandCenter;
        MPNowPlayingInfoCenter *info = MPNowPlayingInfoCenter.defaultCenter;
        updateNowPlaying("Test track", "Artist", "", "", 180, 1, true, true, false, false, false);
        updateNotch(url.UTF8String, true, true, true);
        if (info.playbackState != MPNowPlayingPlaybackStatePlaying ||
            ![info.nowPlayingInfo[MPMediaItemPropertyTitle] isEqual:@"Test track"] ||
            !commands.pauseCommand.enabled || !commands.togglePlayPauseCommand.enabled ||
            !commands.nextTrackCommand.enabled) return 2;
        assert(player.notch.art == player.logo);
        assert(player.item.length == MPTransportStatusWidth && !player.transport.isHidden);
        assert(player.playButton.isEnabled && [player.playButton.toolTip isEqual:@"Pause"]);
        assert(player.skipButton.isEnabled);
        calls = 0;
        [player.playButton performClick:nil];
        assert(calls == 1 && [received isEqual:@"toggle"]);
        [player.skipButton performClick:nil];
        assert(calls == 2 && [received isEqual:@"next"]);
        __block NSImage *shared = nil;
        MPRequestMacArtwork(url, ^(NSImage *image) { shared = image; });
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:3];
        while (!shared && deadline.timeIntervalSinceNow > 0)
            [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        assert(shared && player.notch.art == shared && shared != player.logo && player.coverButton.image == shared);
        assert(MAX(shared.size.width, shared.size.height) <= 1024);
        assert(!MPCopyArtwork(@"https://example.invalid/remote.png"));
        if (player.notch.panel.visible) {
            NSPanel *panel = player.notch.panel;
            assert(!panel.ignoresMouseEvents && player.item.visible);
            NSView *view = panel.contentView;
            for (NSNumber *x in @[@10, @(NSWidth(view.bounds)-10)]) {
                NSView *hit = [view hitTest:NSMakePoint(x.doubleValue, 18)];
                assert([hit isKindOfClass:MPIslandButton.class]);
                calls = 0;
                [(NSButton *)hit performClick:nil];
                assert(calls == 1 && [received isEqual:@"mini"]);
                assert([hit acceptsFirstMouse:nil]);
            }
            int16_t pcm[] = {20000, -20000};
            notchAudio(pcm, sizeof(pcm));
            assert(player.notch.lastFrame > 0);
            updateNotch(url.UTF8String, true, false, false);
            assert(!player.notch.playing && player.notch.panel.visible);
        }
        updateNowPlaying("Test track", "Artist", "", "", 180, 3, false, false, false, false, false);
        if (info.playbackState != MPNowPlayingPlaybackStatePaused || !commands.playCommand.enabled ||
            !commands.togglePlayPauseCommand.enabled || commands.nextTrackCommand.enabled) return 3;
        updateNowPlaying("Next track", "Artist", "", "", 210, 0, true, true, false, false, false);
        if (info.playbackState != MPNowPlayingPlaybackStatePlaying || !commands.nextTrackCommand.enabled)
            return 4;
        // A late completion for a previous item must not restore its cover.
        NSString *other = [url stringByAppendingString:@"#another"];
        updateNotch(other.UTF8String, true, true, true);
        __block BOOL decoded = NO;
        MPRequestMacArtwork(other, ^(NSImage *image) { decoded = image != nil; });
        updateNotch("", false, false, false);
        deadline = [NSDate dateWithTimeIntervalSinceNow:3];
        while (!decoded && deadline.timeIntervalSinceNow > 0)
            [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        assert(decoded && player.notch.art == player.logo);
        assert(!player.notch.panel.visible && player.item.visible);
        assert(player.item.length == MPIdleStatusWidth && player.transport.isHidden);
        assert(!player.skipButton.isEnabled && !player.playButton.isEnabled);
        if (info.playbackState != MPNowPlayingPlaybackStatePlaying) return 5;
        updateNowPlaying("", "", "", "", 0, 0, false, false, false, false, false);
        if (info.nowPlayingInfo.count || info.playbackState != MPNowPlayingPlaybackStateStopped) return 6;
        puts("Mac media session survives notch visibility, pause, resume and track changes");
        removeStatusItem();
        puts("Menu bar routing passed");
    }
}
