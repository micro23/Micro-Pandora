#import "iphone_spectrum.h"
#import <Accelerate/Accelerate.h>
#import <AudioToolbox/AudioToolbox.h>

enum { LogWindow = 11, Window = 1 << LogWindow, Bands = 56 };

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
    FFTSetup _fft;
    float _hann[Window], _samples[Window * 2];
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
    if (_fft) vDSP_destroy_fftsetup(_fft);
    _reader = NULL;
    _file = NULL;
    _fft = NULL;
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
    _fft = vDSP_create_fftsetup(LogWindow, kFFTRadix2);
    vDSP_hann_window(_hann, Window, vDSP_HANN_DENORM);
    return _fft != NULL;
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

    // Pack both channels into one complex FFT as in helpers/spectrum-feed.
    // A mono downmix would erase opposite-phase stereo content.
    float real[Window], imag[Window], power[Window];
    DSPSplitComplex split = { real, imag };
    vDSP_vmul(_samples, _channels, _hann, 1, real, 1, Window);
    vDSP_vmul(_samples + _channels - 1, _channels, _hann, 1, imag, 1, Window);
    vDSP_fft_zip(_fft, &split, 1, LogWindow, FFT_FORWARD);
    vDSP_zvmags(&split, 1, power, 1, Window);
    double low = 30;
    for (int band = 0; band < Bands; ++band) {
        double high = 30 * pow(14000.0 / 30, (band + 1.0) / Bands);
        int first = (int)ceil(low * Window / _rate);
        int end = (int)ceil(high * Window / _rate);
        if (first == end) {
            first = (int)round(sqrt(low * high) * Window / _rate);
            end = first + 1;
        }
        float peak = 0;
        for (int k = MAX(1, first); k < MIN(Window / 2, end); ++k)
            peak = fmaxf(peak, fmaxf(power[k], power[Window - k]));
        _computed[band] = (uint8_t)lroundf(100 * fminf(1, cbrtf(sqrtf(peak) * (4.0 / (Window * M_SQRT2)))));
        low = high;
    }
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
