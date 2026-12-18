#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

// The square MediaPlayer cover and the wide parked presentation share the
// same drawing code. Pixels are opaque BGRA, with the first row at the top.
enum { MPBands = 40, MPWidth = 768, MPHeight = 432 };
typedef struct { float band[MPBands]; } MPLevels;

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
