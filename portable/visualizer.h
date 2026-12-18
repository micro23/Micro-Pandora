#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

// The square MediaPlayer cover and the wide parked presentation share the
// same drawing code. Pixels are opaque BGRA, with the first row at the top.
// Match spectrum_feed's 32 kHz, 1024-sample hop. Four seconds fit in 7 KB.
enum { MPBands = 56, MPArtworkFrames = 125, MPWidth = 768, MPHeight = 432, MPPortrait = 1024 };
typedef struct { float band[MPBands]; } MPLevels;

// Draw the same effect in a CarPlay picker tile and in both media formats.
void MPDrawEffect(CGContextRef context, CGRect bounds, NSInteger mode, NSDictionary *state);
BOOL MPArtworkLevels(NSData *spectrum, double seconds, MPLevels *levels);

@interface MPStage : NSObject
- (instancetype)initWithState:(NSDictionary *)state square:(BOOL)square;
- (CGImageRef)copyCover CF_RETURNS_RETAINED;
- (BOOL)render:(void *)pixels stride:(size_t)stride seconds:(double)time levels:(const MPLevels *)levels;
@end

// One job per track. The temporary media belongs to this instance and
// is discarded when the last consumer releases it.
@interface MPVisualMovie : NSObject
@property(atomic) BOOL cancelled;
@property(atomic, readonly) NSInteger progress;
@property(nonatomic, readonly) NSURL *url;
- (instancetype)initWithState:(NSDictionary *)state;
- (BOOL)encode:(NSData *)audio; // worker queue only, nil makes a silent artwork loop
@end
