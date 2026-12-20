#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, MPCarVideoState) {
    MPVideoIdle, MPVideoRendering, MPVideoReady, MPVideoPlaying, MPVideoFailed
};

// CarPlay and the audio engine both call these functions on the main thread.
NSDictionary *carVideoSource(void);
void carVideoChanged(MPCarVideoState state);
void carVideoProgress(NSInteger percent);
void prepareCarVideo(const void *bytes, size_t length);
double carVideoClock(double start, bool paused, double volume);
double stopCarVideo(void);
double currentCarVideoPosition(void);
void setVideoPresentation(BOOL active, double seconds);
