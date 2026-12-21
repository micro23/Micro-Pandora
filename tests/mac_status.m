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

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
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
        updateNotch(url.UTF8String, true, true);
        if (info.playbackState != MPNowPlayingPlaybackStatePlaying ||
            ![info.nowPlayingInfo[MPMediaItemPropertyTitle] isEqual:@"Test track"] ||
            !commands.pauseCommand.enabled || !commands.togglePlayPauseCommand.enabled ||
            !commands.nextTrackCommand.enabled) return 2;
        assert(player.notch.art == player.logo);
        __block NSImage *shared = nil;
        MPRequestMacArtwork(url, ^(NSImage *image) { shared = image; });
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:3];
        while (!shared && deadline.timeIntervalSinceNow > 0)
            [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        assert(shared && player.notch.art == shared && shared != player.logo);
        assert(MAX(shared.size.width, shared.size.height) <= 1024);
        assert(!MPCopyArtwork(@"https://example.invalid/remote.png"));
        if (player.notch.panel.visible) {
            NSPanel *panel = player.notch.panel;
            assert(!panel.ignoresMouseEvents && !player.item.visible);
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
            updateNotch(url.UTF8String, true, false);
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
        updateNotch(other.UTF8String, true, true);
        __block BOOL decoded = NO;
        MPRequestMacArtwork(other, ^(NSImage *image) { decoded = image != nil; });
        updateNotch("", false, false);
        deadline = [NSDate dateWithTimeIntervalSinceNow:3];
        while (!decoded && deadline.timeIntervalSinceNow > 0)
            [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        assert(decoded && player.notch.art == player.logo);
        assert(!player.notch.panel.visible && player.item.visible);
        if (info.playbackState != MPNowPlayingPlaybackStatePlaying) return 5;
        updateNowPlaying("", "", "", "", 0, 0, false, false, false, false, false);
        if (info.nowPlayingInfo.count || info.playbackState != MPNowPlayingPlaybackStateStopped) return 6;
        puts("Mac media session survives notch visibility, pause, resume and track changes");
        removeStatusItem();
        puts("Menu bar routing passed");
    }
}
