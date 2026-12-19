#import "visualizer.h"
#import <Accelerate/Accelerate.h>
#import <AVFoundation/AVFoundation.h>

// Use a bounded, single-track working directory, never the music library,
// the shared widget store or the persistent cover cache.
static NSURL *scratchFolder(void) {
    static NSURL *folder;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURL *root = [NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES];
        folder = [root URLByAppendingPathComponent:@"MicroPandora-visuals" isDirectory:YES];
        NSFileManager *fm = NSFileManager.defaultManager;
        [fm removeItemAtURL:folder error:NULL];
        NSMutableDictionary *attributes = [@{NSFilePosixPermissions:@0700} mutableCopy];
#if TARGET_OS_IOS
        attributes[NSFileProtectionKey] = NSFileProtectionCompleteUntilFirstUserAuthentication;
#endif
        [fm createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:attributes error:NULL];
        [folder setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:NULL];
    });
    return folder;
}

static NSURL *scratchFile(NSString *ext) {
    return [[scratchFolder() URLByAppendingPathComponent:NSUUID.UUID.UUIDString] URLByAppendingPathExtension:ext];
}

enum { FFTSize = 2048, FrameRate = 30 };

// Read only a frame at a time and retain the envelope, never uncompressed
// songs. Log-spaced bands with a quick attack and a softer decay.
static NSData *analyze(NSURL *url, MPVisualMovie *job) {
    AVAudioFile *file = [[AVAudioFile alloc] initForReading:url error:NULL];
    double rate = file.processingFormat.sampleRate;
    if (!file || rate < 8000 || rate > 96000 || file.length <= 0 || file.length > rate*600) return nil;
    AVAudioPCMBuffer *pcm = [[AVAudioPCMBuffer alloc] initWithPCMFormat:file.processingFormat
                                                        frameCapacity:ceil(rate/FrameRate)];
    FFTSetup plan = vDSP_create_fftsetup(11, FFT_RADIX2);
    if (!plan) return nil;
    float input[FFTSize], window[FFTSize], real[FFTSize/2], imag[FFTSize/2], power[FFTSize/2];
    DSPSplitComplex split = {real,imag};
    int edges[MPBands+1];
    for (int i=0;i<=MPBands;i++)
        edges[i] = MIN(FFTSize/2-1, MAX(1, ceil(30*pow(14000./30, i/(double)MPBands)*FFTSize/rate)));
    NSMutableData *frames = [NSMutableData data];
    MPLevels levels = {0};
    for (int i=0; !job.cancelled; i++) {
        AVAudioFrameCount count = (AVAudioFrameCount)(llround((i+1)*rate/FrameRate) - llround(i*rate/FrameRate));
        if (![file readIntoBuffer:pcm frameCount:count error:NULL] || !pcm.frameLength) break;
        int n = MIN(FFTSize,pcm.frameLength);
        memset(input,0,sizeof input);
        vDSP_hann_window(window,n,vDSP_HANN_NORM);
        // Combine magnitudes, not samples. Opposite-phase stereo material
        // would otherwise make a loud passage look like silence.
        for (int channel=0;channel<MIN(2,pcm.format.channelCount);channel++) {
            vDSP_vmul(pcm.floatChannelData[channel],1,window,1,input,1,n);
            vDSP_ctoz((DSPComplex *)input,2,&split,1,FFTSize/2);
            vDSP_fft_zrip(plan,&split,1,11,FFT_FORWARD);
            float other[FFTSize/2];
            vDSP_zvmags(&split,1,channel ? other : power,1,FFTSize/2);
            if (channel) vDSP_vmax(power,1,other,1,power,1,FFTSize/2);
        }
        for (int j=0;j<MPBands;j++) {
            float peak = 0;
            vDSP_maxv(power+edges[j],1,&peak,MAX(1,edges[j+1]-edges[j]));
            float db = 10*log10f(1e-12f+peak/(float)(n*n));
            float value = fminf(1, fmaxf(0, (db+74+j*.27f)/64));
            levels.band[j] += (value-levels.band[j])*(value>levels.band[j] ? .76f : .21f);
        }
        [frames appendBytes:&levels length:sizeof levels];
    }
    vDSP_destroy_fftsetup(plan);
    return frames;
}

@interface MPVisualMovie ()
@property(atomic, readwrite) NSInteger progress;
@end

@implementation MPVisualMovie {
    NSDictionary *_state;
}

- (instancetype)initWithState:(NSDictionary *)state {
    if ((self = [super init])) {
        _state = state;
        _url = scratchFile(@"mp4");
    }
    return self;
}

- (void)dealloc {
    if (_url) [NSFileManager.defaultManager removeItemAtURL:_url error:NULL];
}

- (BOOL)encode:(NSData *)audio {
    NSURL *source = nil;
    if (audio) {
        if (audio.length < 12 || audio.length > 64*1024*1024) return NO;
        const char *head = audio.bytes;
        NSString *ext = !memcmp(head+4,"ftyp",4) ? @"m4a" : !memcmp(head,"RIFF",4) ? @"wav" : @"mp3";
        source = scratchFile(ext);
        NSDataWritingOptions options = NSDataWritingWithoutOverwriting;
#if TARGET_OS_IOS
        options |= NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication;
#endif
        if (![audio writeToURL:source options:options error:NULL]) {
            [NSFileManager.defaultManager removeItemAtURL:source error:NULL];
            return NO;
        }
    }
    BOOL ok = [self encodeSource:source];
    if (source) [NSFileManager.defaultManager removeItemAtURL:source error:NULL];
    if (!ok) [NSFileManager.defaultManager removeItemAtURL:_url error:NULL];
    return ok;
}

// AVAssetReader and AVAssetWriter run on a background queue. The original
// audio player continues uninterrupted until the movie is actually ready.
- (BOOL)encodeSource:(NSURL *)source {
    MPStage *stage = [[MPStage alloc] initWithState:_state square:!source];
    NSData *envelope = source ? analyze(source,self) : nil;
    NSInteger count = source ? envelope.length/sizeof(MPLevels) : FrameRate*4;
    if (!stage || !count || self.cancelled) return NO;
    AVAssetWriter *writer = [[AVAssetWriter alloc] initWithURL:_url fileType:AVFileTypeMPEG4 error:NULL];
    NSInteger height = source ? MPHeight : [_state[@"portrait"] boolValue] ? MPPortrait : MPWidth;
    NSDictionary *settings = @{AVVideoCodecKey:AVVideoCodecTypeH264,
        AVVideoWidthKey:@(MPWidth), AVVideoHeightKey:@(height),
        AVVideoCompressionPropertiesKey:@{AVVideoAverageBitRateKey:@1600000,
            AVVideoMaxKeyFrameIntervalKey:@(FrameRate), AVVideoAllowFrameReorderingKey:@NO}};
    AVAssetWriterInput *video = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo
                                                                 outputSettings:settings];
    if (![writer canAddInput:video]) return NO;
    [writer addInput:video];
    AVAssetWriterInputPixelBufferAdaptor *adaptor = [AVAssetWriterInputPixelBufferAdaptor
        assetWriterInputPixelBufferAdaptorWithAssetWriterInput:video sourcePixelBufferAttributes:@{
            (id)kCVPixelBufferPixelFormatTypeKey:@(kCVPixelFormatType_32BGRA),
            (id)kCVPixelBufferWidthKey:@(MPWidth), (id)kCVPixelBufferHeightKey:@(height),
            (id)kCVPixelBufferIOSurfacePropertiesKey:@{}}];
    AVAssetReader *reader = nil;
    AVAssetReaderTrackOutput *samples = nil;
    AVAssetWriterInput *sound = nil;
    if (source) {
        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:source options:nil];
        dispatch_semaphore_t loaded = dispatch_semaphore_create(0);
        __block AVAssetTrack *track;
        [asset loadTracksWithMediaType:AVMediaTypeAudio completionHandler:^(NSArray *tracks, NSError *error) {
            track = tracks.firstObject;
            dispatch_semaphore_signal(loaded);
        }];
        if (dispatch_semaphore_wait(loaded,dispatch_time(DISPATCH_TIME_NOW,5*NSEC_PER_SEC)) || !track || self.cancelled) return NO;
        reader = [AVAssetReader assetReaderWithAsset:asset error:NULL];
        CMAudioFormatDescriptionRef format = (__bridge CMAudioFormatDescriptionRef)track.formatDescriptions.firstObject;
        BOOL passthrough = format && CMFormatDescriptionGetMediaSubType(format) == kAudioFormatMPEG4AAC;
        samples = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:track
            outputSettings:passthrough ? nil : @{AVFormatIDKey:@(kAudioFormatLinearPCM)}];
        if (![reader canAddOutput:samples]) return NO;
        [reader addOutput:samples];
        NSDictionary *aac = @{AVFormatIDKey:@(kAudioFormatMPEG4AAC), AVSampleRateKey:@44100,
                               AVNumberOfChannelsKey:@2, AVEncoderBitRateKey:@160000};
        sound = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeAudio
            outputSettings:passthrough ? nil : aac sourceFormatHint:passthrough ? format : NULL];
        if (![writer canAddInput:sound] || ![reader startReading]) return NO;
        [writer addInput:sound];
    }
    if (![writer startWriting]) return NO;
    [writer startSessionAtSourceTime:kCMTimeZero];
    dispatch_group_t work = dispatch_group_create();
    __block NSInteger index = 0;
    __block BOOL complete = !sound;
    if (sound) {
        dispatch_group_enter(work);
        [sound requestMediaDataWhenReadyOnQueue:dispatch_queue_create("audio.mux",NULL) usingBlock:^{
            while (sound.readyForMoreMediaData && !self.cancelled) {
                CMSampleBufferRef buf = [samples copyNextSampleBuffer];
                if (!buf) { complete = reader.status == AVAssetReaderStatusCompleted; break; }
                BOOL ok = [sound appendSampleBuffer:buf];
                CFRelease(buf);
                if (!ok) break;
            }
            if (reader.status == AVAssetReaderStatusCompleted) complete = YES;
            if (!complete && !self.cancelled && reader.status == AVAssetReaderStatusReading
                && writer.status == AVAssetWriterStatusWriting && !sound.readyForMoreMediaData) return;
            [sound markAsFinished];
            dispatch_group_leave(work);
        }];
    }
    dispatch_group_enter(work);
    [video requestMediaDataWhenReadyOnQueue:dispatch_queue_create("visualizer.frames",NULL) usingBlock:^{
        while (video.readyForMoreMediaData && !self.cancelled && index<count) {
            @autoreleasepool {
                CVPixelBufferRef frame = NULL;
                if (!adaptor.pixelBufferPool || CVPixelBufferPoolCreatePixelBuffer(NULL,adaptor.pixelBufferPool,&frame) != kCVReturnSuccess) break;
                BOOL ok = CVPixelBufferLockBaseAddress(frame,0) == kCVReturnSuccess;
                if (ok) {
                    const MPLevels *levels = source ? (const MPLevels *)envelope.bytes+index : NULL;
                    ok = [stage render:CVPixelBufferGetBaseAddress(frame) stride:CVPixelBufferGetBytesPerRow(frame)
                                seconds:index/(double)FrameRate levels:levels];
                    CVPixelBufferUnlockBaseAddress(frame,0);
                }
                if (ok) ok = [adaptor appendPixelBuffer:frame withPresentationTime:CMTimeMake(index,FrameRate)];
                CVPixelBufferRelease(frame);
                if (!ok) break;
                self.progress = (++index)*100/count;
            }
        }
        if (index<count && !self.cancelled && writer.status == AVAssetWriterStatusWriting && !video.readyForMoreMediaData) return;
        [video markAsFinished];
        dispatch_group_leave(work);
    }];
    NSInteger last = -1;
    int stalled = 0;
    while (dispatch_group_wait(work,dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC/4))) {
        NSInteger progress = self.progress;
        stalled = last == progress ? stalled + 1 : 0;
        last = progress;
        if (self.cancelled || stalled > 60 || writer.status != AVAssetWriterStatusWriting) {
            [reader cancelReading];
            [writer cancelWriting];
            return NO;
        }
    }
    if (!complete || index != count || self.cancelled) { [writer cancelWriting]; return NO; }
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [writer finishWritingWithCompletionHandler:^{ dispatch_semaphore_signal(done); }];
    if (dispatch_semaphore_wait(done,dispatch_time(DISPATCH_TIME_NOW,15*NSEC_PER_SEC))) return NO;
    return writer.status == AVAssetWriterStatusCompleted && !self.cancelled;
}
@end
