#import "iphone_spectrum.h"
#import "apple_spectrum.h"
#import <AudioToolbox/AudioToolbox.h>

enum { Window = MPWindow, Bands = MPSpectrumBands };

static SInt64 dataSize(void *context) {
    return ((__bridge NSData *)context).length;
}

static OSStatus readData(void *context, SInt64 position, UInt32 count, void *buffer, UInt32 *actual) {
    NSData *data = (__bridge NSData *)context;
    *actual = 0;
    if (position < 0 || (uint64_t)position >= data.length) return noErr;
    *actual = (UInt32)MIN(count, data.length - position);
    memcpy(buffer, (const char *)data.bytes + position, *actual);
    return noErr;
}

@implementation RadioSpectrum {
    NSData *_data;
    AudioFileID _file;
    ExtAudioFileRef _reader;
    double _rate;
    UInt32 _channels;
    SInt64 _next;
    MPSpectrumPlan _plan;
    float _samples[Window * 2];
    uint8_t _bars[Bands], _computed[Bands];
    BOOL _pending, _ready;
    NSUInteger _failures;
    NSTimeInterval _retryAt;
}

- (instancetype)initWithData:(NSData *)data {
    if ((self = [super init])) _data = data;
    return self;
}

- (void)closeReader {
    if (_reader) ExtAudioFileDispose(_reader);
    if (_file) AudioFileClose(_file);
    MPDestroySpectrumPlan(&_plan);
    _reader = NULL;
    _file = NULL;
    _next = 0;
}

- (void)dealloc {
    [self closeReader];
}

- (BOOL)open {
    if (AudioFileOpenWithCallbacks((__bridge void *)_data, readData, NULL, dataSize, NULL, 0, &_file) ||
        ExtAudioFileWrapAudioFileID(_file, false, &_reader)) return NO;
    AudioStreamBasicDescription source;
    UInt32 size = sizeof(source);
    if (ExtAudioFileGetProperty(_reader, kExtAudioFileProperty_FileDataFormat, &size, &source)) return NO;
    _rate = source.mSampleRate;
    _channels = source.mChannelsPerFrame;
    if (!isfinite(_rate) || _rate <= 0 || !_channels || _channels > 2) return NO;
    AudioStreamBasicDescription pcm = {
        .mSampleRate = _rate, .mFormatID = kAudioFormatLinearPCM, .mFormatFlags = kAudioFormatFlagsNativeFloatPacked,
        .mBytesPerPacket = 4 * _channels, .mFramesPerPacket = 1, .mBytesPerFrame = 4 * _channels,
        .mChannelsPerFrame = _channels, .mBitsPerChannel = 32,
    };
    if (ExtAudioFileSetProperty(_reader, kExtAudioFileProperty_ClientDataFormat, sizeof(pcm), &pcm)) return NO;
    return MPCreateSpectrumPlan(&_plan, _rate);
}

- (BOOL)analyze:(NSTimeInterval)time {
    if (!_reader && ![self open]) return NO;
    // Slide a window over the displayed playback position. Decode only the
    // new frames, seeking after a long UI stall or return from lock screen.
    SInt64 start = MAX(0, llround(time * _rate) - Window / 2);
    SInt64 overlap = _next - start;
    if (overlap < 0 || overlap > Window) {
        if (ExtAudioFileSeek(_reader, start)) return NO;
        overlap = 0;
    }
    UInt32 frames = (UInt32)(Window - overlap);
    if (overlap) memmove(_samples, _samples + frames * _channels, overlap * _channels * sizeof(float));
    if (frames) {
        AudioBufferList list = { 1, {{ _channels, (UInt32)(frames * _channels * sizeof(float)),
                                      _samples + overlap * _channels }} };
        if (ExtAudioFileRead(_reader, &frames, &list)) return NO;
    }
    _next = start + overlap + frames;
    memset(_samples + (overlap + frames) * _channels, 0, (Window - overlap - frames) * _channels * sizeof(float));

    MPAnalyzeSpectrum(&_plan, _samples, _channels, _computed);
    return YES;
}

- (BOOL)readAtTime:(NSTimeInterval)time bands:(uint8_t *)bands {
    // Only one analysis in flight. A slow display drops frames without
    // stalling the player, queuing PCM, or invoking Python from an audio tap.
    if (!_pending && _failures < 3 && NSProcessInfo.processInfo.systemUptime >= _retryAt) {
        _pending = YES;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            BOOL ok = [self analyze:time];
            if (!ok) [self closeReader];
            dispatch_async(dispatch_get_main_queue(), ^{
                self->_pending = NO;
                self->_ready = ok;
                if (ok) {
                    self->_failures = 0;
                    memcpy(self->_bars, self->_computed, Bands);
                } else {
                    // An initial decoder/seek failure must not freeze the
                    // entire first song. Reopen at the next playback position
                    // with bounded retries, without touching AVAudioPlayer.
                    self->_failures++;
                    self->_retryAt = NSProcessInfo.processInfo.systemUptime + 0.1 * self->_failures;
                }
            });
        });
    }
    if (!_ready) return NO;
    memcpy(bands, _bars, Bands);
    _ready = NO;
    return YES;
}
@end
