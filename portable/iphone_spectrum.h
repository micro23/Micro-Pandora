#import <Foundation/Foundation.h>

// An independent, read-only view of the encoded track. Never inserted into
// AVAudioPlayer's signal path and never called on its render thread.
@interface RadioSpectrum : NSObject
- (instancetype)initWithData:(NSData *)data;
- (BOOL)readAtTime:(NSTimeInterval)time bands:(uint8_t *)bands;
@end
