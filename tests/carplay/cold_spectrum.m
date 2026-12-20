#import "iphone_spectrum.h"
#import <Foundation/Foundation.h>
#include <assert.h>

@interface RadioSpectrum (Fixture)
- (BOOL)analyze:(NSTimeInterval)position;
@end

@interface InitiallyUnavailableSpectrum : RadioSpectrum
@property(nonatomic) BOOL attempted;
@end

@implementation InitiallyUnavailableSpectrum
- (BOOL)analyze:(NSTimeInterval)position {
    if (!self.attempted) {
        self.attempted = YES;
        return NO;
    }
    return [super analyze:position];
}
@end

@interface UnreadableSpectrum : RadioSpectrum
@property(atomic) NSUInteger attempts;
@end

@implementation UnreadableSpectrum
- (BOOL)analyze:(NSTimeInterval)position {
    (void)position;
    self.attempts++;
    return NO;
}
@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        assert(argc == 2);
        NSData *file = [NSData dataWithContentsOfFile:@(argv[1])];
        assert(file.length);
        RadioSpectrum *reader = [[InitiallyUnavailableSpectrum alloc] initWithData:file];
        UnreadableSpectrum *unreadable = [[UnreadableSpectrum alloc] initWithData:file];
        NSTimeInterval began = NSProcessInfo.processInfo.systemUptime;
        BOOL heard = NO;
        while (NSProcessInfo.processInfo.systemUptime - began < 0.95) {
            uint8_t levels[56] = {};
            NSTimeInterval position = 0.25 + NSProcessInfo.processInfo.systemUptime - began;
            if ([reader readAtTime:position bands:levels])
                for (int i = 0; i < 56; i++) heard |= levels[i] > 20;
            assert(![unreadable readAtTime:position bands:levels]);
            [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.015]];
        }
        assert(heard);
        assert(unreadable.attempts == 3);
        puts("Cold native spectrum recovered from first decode failure; unreadable data stayed bounded.");
    }
}
