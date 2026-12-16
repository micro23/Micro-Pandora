// clang -fobjc-arc -framework AppKit tests/mac_status.m -o /tmp/check-status
#import "../portable/status.m"
#include <assert.h>

static NSString *received;
static int calls;
static void record(const char *action) {
    received = @(action);
    calls++;
}

static void clickAt(CGFloat x, NSString *expected) {
    NSStatusBarButton *button = player.item.button;
    NSPoint p = [button convertPoint:NSMakePoint(x, NSMidY(button.bounds)) toView:nil];
    NSEvent *event = [NSEvent mouseEventWithType:NSEventTypeLeftMouseUp location:p modifierFlags:0
                                     timestamp:0 windowNumber:button.window.windowNumber context:nil
                                   eventNumber:1 clickCount:1 pressure:0];
    calls = 0;
    [player clicked:button event:event];
    assert(calls == (expected ? 1 : 0));
    if (expected) assert([received isEqualToString:expected]);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [NSApp finishLaunching];
        installStatusItem(record, "helpers/micro-pandora.png");
        for (int playing = 0; playing <= 1; ++playing) {
            statusBackground(true);
            updateStatusItem("Artist — Title", "Title", true, playing, true);
            // Exercise both transport slots even on a crowded build machine.
            player.item.length = 180;
            player.skip.hidden = player.toggle.hidden = NO;
            clickAt(12, @"mini");
            clickAt(NSMidX(player.toggle.frame), @"toggle");
            clickAt(NSMidX(player.skip.frame), @"next");
            clickAt(90, @"mini");
            player.skip.enabled = NO;
            clickAt(NSMidX(player.skip.frame), nil);
            player.skip.hidden = player.toggle.hidden = YES;
            clickAt(40, @"mini");
        }
        NSRect cover, meter;
        assert(!notchFrames(NSZeroRect, NSZeroRect, &cover, &meter));
        assert(notchFrames(NSMakeRect(0,1074.5,751,37.5), NSMakeRect(959,1074.5,751,37.5),
                           &cover, &meter));
        assert(NSEqualRects(cover, NSMakeRect(713,1074,38,38)));
        assert(NSEqualRects(meter, NSMakeRect(959,1074,26,38)));
        NSString *url = [NSURL fileURLWithPath:@"helpers/micro-pandora.png"].absoluteString;
        updateNotch(url.UTF8String, true, true);
        assert(player.notch.art && player.notch.art != player.logoView.image);
        if (player.notch.panel.visible) {
            assert(player.notch.panel.ignoresMouseEvents);
            int16_t pcm[] = {20000, -20000};
            notchAudio(pcm, sizeof(pcm));
            assert(player.notch.lastFrame > 0);
            updateNotch(url.UTF8String, true, false);
            assert(!player.notch.playing && player.notch.panel.visible);
        }
        updateNotch("", false, false);
        assert(!player.notch.panel.visible);
        removeStatusItem();
        puts("Menu bar routing passed");
    }
}
