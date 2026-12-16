// clang -fobjc-arc -framework AppKit tests/mac_status.m -o /tmp/check-status
#import "../portable/status.m"
#include <assert.h>

static BOOL islandActive;
void setIslandVisible(BOOL visible, BOOL active) { islandActive = visible; }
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
        updateNotch(url.UTF8String, true, true);
        assert(player.notch.art && player.notch.art != player.logo);
        if (player.notch.panel.visible) {
            NSPanel *panel = player.notch.panel;
            assert(islandActive && !panel.ignoresMouseEvents && !player.item.visible);
            NSView *view = panel.contentView;
            for (NSNumber *x in @[@10, @(NSWidth(view.bounds)-10)]) {
                NSView *hit = [view hitTest:NSMakePoint(x.doubleValue, 18)];
                assert([hit isKindOfClass:MPIslandButton.class]);
                calls = 0;
                [(NSButton *)hit performClick:nil];
                assert(calls == 1 && [received isEqual:@"mini"]);
                int ax, ay;
                statusAnchor(&ax, &ay);
                assert(ax == (int)NSMidX(panel.frame));
                assert(ay == (int)(NSMaxY(NSScreen.screens.firstObject.frame) - NSMinY(panel.frame)));
            }
            int16_t pcm[] = {20000, -20000};
            notchAudio(pcm, sizeof(pcm));
            assert(player.notch.lastFrame > 0);
            updateNotch(url.UTF8String, true, false);
            assert(!player.notch.playing && player.notch.panel.visible);
        }
        updateNotch("", false, false);
        assert(!islandActive && !player.notch.panel.visible && player.item.visible);
        removeStatusItem();
        puts("Menu bar routing passed");
    }
}
