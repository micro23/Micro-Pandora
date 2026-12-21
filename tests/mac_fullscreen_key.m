// Test helper loaded only by portable/check.py. Deliver the menu equivalent
// to this process through AppKit, before Qt shortcut handling.
#import <AppKit/AppKit.h>

bool sendFullscreenHide(void *view) {
    NSWindow *window = ((__bridge NSView *)view).window;
    if (!window || window != NSApp.keyWindow || !(window.styleMask & NSWindowStyleMaskFullScreen))
        return false;
    for (int up = 0; up < 2; ++up) {
        NSEvent *event = [NSEvent keyEventWithType:up ? NSEventTypeKeyUp : NSEventTypeKeyDown
            location:NSZeroPoint modifierFlags:NSEventModifierFlagCommand
            timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:window.windowNumber
            context:nil characters:@"h" charactersIgnoringModifiers:@"h" isARepeat:NO keyCode:4];
        [NSApp sendEvent:event];
    }
    return true;
}
