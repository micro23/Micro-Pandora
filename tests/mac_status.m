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
        removeStatusItem();
        puts("Menu bar routing passed");
    }
}
