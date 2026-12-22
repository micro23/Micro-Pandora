#import <Foundation/Foundation.h>
#import <MediaPlayer/MediaPlayer.h>
#import "apple_artwork.h"
#if TARGET_OS_IOS
#import <Network/Network.h>
#import <UIKit/UIKit.h>
#import "visualizer.h"
#import <string.h>
static nw_path_monitor_t monitor;
#elif TARGET_OS_OSX
#import <AppKit/AppKit.h>

bool playerDisplaysHaveSeparateSpaces(void) {
    return NSScreen.screensHaveSeparateSpaces;
}

void presentPlayerApp(void) {
    // A Qt window is still "visible" while AppKit has the application hidden.
    if (NSApp.hidden) [NSApp unhide:nil];
    if (!NSApp.active) [NSApp activate];
}
#endif

typedef void (*CommandHandler)(const char *);

static void connectCommand(MPRemoteCommand *command, const char *name, CommandHandler handler) {
    [command addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
        handler(name);
        return MPRemoteCommandHandlerStatusSuccess;
    }];
}

static void connectRating(MPFeedbackCommand *command, NSString *title, const char *rating, CommandHandler handler) {
    command.localizedTitle = title;
    command.enabled = NO;
    [command addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
        MPFeedbackCommandEvent *feedback = (MPFeedbackCommandEvent *)event;
        if (feedback.isNegative && ![(MPFeedbackCommand *)event.command isActive])
            return MPRemoteCommandHandlerStatusNoActionableNowPlayingItem;
        if (event.command == MPRemoteCommandCenter.sharedCommandCenter.bookmarkCommand)
            handler(feedback.isNegative ? "removePin" : "addPin");
        else handler(feedback.isNegative ? "unrate" : rating);
        return MPRemoteCommandHandlerStatusSuccess;
    }];
}

void registerCommands(CommandHandler handler) {
    MPRemoteCommandCenter *center = MPRemoteCommandCenter.sharedCommandCenter;
    connectCommand(center.playCommand, "resume", handler);
    connectCommand(center.pauseCommand, "pause", handler);
    connectCommand(center.togglePlayPauseCommand, "toggle", handler);
    connectCommand(center.nextTrackCommand, "next", handler);
    connectCommand(center.stopCommand, "stop", handler);
    center.previousTrackCommand.enabled = NO;
    connectRating(center.likeCommand, @"Thumbs up", "like", handler);
    connectRating(center.dislikeCommand, @"Thumbs down", "dislike", handler);
#if TARGET_OS_IOS
    connectRating(center.bookmarkCommand, @"Pin station", "addPin", handler);
    monitor = nw_path_monitor_create();
    nw_path_monitor_set_queue(monitor, dispatch_get_main_queue());
    nw_path_monitor_set_update_handler(monitor, ^(nw_path_t path) {
        // A path that requires a connection can be brought up by a request.
        handler(nw_path_get_status(path) == nw_path_status_unsatisfied ? "network-lost" : "network-ready");
    });
    nw_path_monitor_start(monitor);
#endif
}

#if TARGET_OS_OSX
static NSString *macCoverSource;
static MPMediaItemArtwork *macCover;

// The custom notch is a second view of this player. Its visibility must
// never relinquish the system session that receives media keys.
static NSDictionary *currentTrack;
static BOOL currentPlaying;
static BOOL published;

static void publishMacTrack(void) {
    MPNowPlayingInfoCenter *info = MPNowPlayingInfoCenter.defaultCenter;
    if (!currentTrack) {
        if (published) {
            info.nowPlayingInfo = nil;
            info.playbackState = MPNowPlayingPlaybackStateStopped;
            published = NO;
        }
        return;
    }
    info.nowPlayingInfo = currentTrack;
    info.playbackState = currentPlaying ? MPNowPlayingPlaybackStatePlaying : MPNowPlayingPlaybackStatePaused;
    published = YES;
}

void updateNowPlaying(const char *title, const char *artist, const char *album, const char *artURL,
                      double duration, double elapsed, bool playing, bool canSkip,
                      bool canRate, bool loved, bool thumbedDown) {
    MPRemoteCommandCenter *commands = MPRemoteCommandCenter.sharedCommandCenter;
    BOOL active = title[0] != '\0';
    commands.playCommand.enabled = commands.pauseCommand.enabled = active;
    commands.togglePlayPauseCommand.enabled = commands.stopCommand.enabled = active;
    commands.nextTrackCommand.enabled = active && canSkip;
    commands.likeCommand.enabled = commands.dislikeCommand.enabled = title[0] && canRate;
    commands.likeCommand.active = title[0] && canRate && loved;
    commands.dislikeCommand.active = title[0] && canRate && thumbedDown;
    if (!title[0]) {
        macCoverSource = nil;
        macCover = nil;
        currentTrack = nil;
        publishMacTrack();
        return;
    }
    NSMutableDictionary *metadata = [@{
        MPMediaItemPropertyTitle: [NSString stringWithUTF8String:title],
        MPMediaItemPropertyPlaybackDuration: @(duration),
        MPNowPlayingInfoPropertyElapsedPlaybackTime: @(elapsed),
        MPNowPlayingInfoPropertyPlaybackRate: @(playing ? 1.0 : 0.0)
    } mutableCopy];
    if (artist[0]) metadata[MPMediaItemPropertyArtist] = [NSString stringWithUTF8String:artist];
    if (album[0]) metadata[MPMediaItemPropertyAlbumTitle] = [NSString stringWithUTF8String:album];
    NSString *source = [NSString stringWithUTF8String:artURL];
    BOOL changed = ![source isEqual:macCoverSource];
    if (changed) {
        macCoverSource = source;
        macCover = nil;
    }
    if (macCover) metadata[MPMediaItemPropertyArtwork] = macCover;
    currentTrack = metadata;
    currentPlaying = playing;
    publishMacTrack();
    if (changed && source.length) MPRequestMacArtwork(source, ^(NSImage *image) {
        if (![macCoverSource isEqual:source]) return;
        if (!image) {
            macCoverSource = nil;
            return;
        }
        macCover = [[MPMediaItemArtwork alloc] initWithBoundsSize:image.size
            requestHandler:^NSImage *(CGSize size) { return image; }];
        if (!currentTrack) return;
        // A pause or skip may have arrived while the bitmap was decoding.
        NSMutableDictionary *latest = currentTrack.mutableCopy;
        latest[MPMediaItemPropertyArtwork] = macCover;
        currentTrack = latest;
        publishMacTrack();
    });
}
#elif TARGET_OS_IOS

// Never update metadata on a display or audio tick. MediaPlayer requests
// a loop only for surfaces that can animate it. Every other surface uses
// the exact first frame and the shared player clock.
static MPMediaItemArtwork *phoneCover;
static NSArray *coverKey;
static BOOL videoPresentation, carPlayArtworkPolicy;
static NSDictionary *lastPhoneState;
static NSData *artworkSpectrum;
static NSMutableDictionary<NSString *,MPMediaItemAnimatedArtwork *> *animations API_AVAILABLE(ios(26.0));

static NSArray *keyForCover(NSDictionary *state) {
    return @[state[@"artUrl"] ?: @"", state[@"theme"] ?: @{}, state[@"art"] ?: @{}, @([state[@"frame"] boolValue])];
}

// CarPlay may request the same cover as the Lock Screen. Keep a small,
// thread-safe cache shared by the main queue and the artwork worker.
UIImage *microPandoraCover(NSDictionary *state) {
    static NSCache *images;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        images = [NSCache new];
        images.countLimit = 3;
    });
    NSArray *key = keyForCover(state);
    UIImage *image = [images objectForKey:key];
    if (image) return image;
    if (![state[@"frame"] boolValue]) {
        CGImageRef bitmap = MPCopyArtwork(state[@"artUrl"]) ?: MPCopyArtwork(state[@"art"][@"fallback"]);
        if (bitmap) {
            image = [UIImage imageWithCGImage:bitmap];
            CGImageRelease(bitmap);
        }
        // Missing cover art is not a request to synthesize visualizer art.
        if (!image) return [UIImage systemImageNamed:@"music.note"];
    }
    if (!image) {
        MPStage *stage = [[MPStage alloc] initWithState:state square:YES];
        CGImageRef bitmap = [stage copyCover];
        image = bitmap ? [UIImage imageWithCGImage:bitmap] : [UIImage systemImageNamed:@"waveform.circle.fill"];
        if (bitmap) CGImageRelease(bitmap);
    }
    image = [image imageByPreparingForDisplay] ?: image;
    if (image) [images setObject:image forKey:key];
    return image;
}

static void publishPhoneState(NSDictionary *state);

static void preparePhoneCover(NSDictionary *state) {
    NSArray *key = keyForCover(state);
    if ([coverKey isEqual:key]) return;
    coverKey = key;
    phoneCover = nil;
    if (@available(iOS 26.0, *)) animations = nil;
    if (![state[@"frame"] boolValue] && ![state[@"artUrl"] length] && ![state[@"art"][@"fallback"] length]) return;
    // Decode and frame off the transport queue. Cache thumbnail requests on
    // repeated wakes, and never let a late cover overwrite a skip or pause.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        UIImage *image = microPandoraCover(state);
        if (!image) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (coverKey != key || !lastPhoneState) return;
            NSCache *sizes = [NSCache new];
            sizes.countLimit = 3;
            phoneCover = [[MPMediaItemArtwork alloc] initWithBoundsSize:image.size
                requestHandler:^UIImage *(CGSize size) {
                    if (size.width <= 0 || size.height <= 0) return image;
                    NSValue *bounds = [NSValue valueWithCGSize:size];
                    UIImage *thumbnail = [sizes objectForKey:bounds];
                    if (!thumbnail) {
                        thumbnail = [image imageByPreparingThumbnailOfSize:size] ?: image;
                        [sizes setObject:thumbnail forKey:bounds];
                    }
                    return thumbnail;
                }];
            publishPhoneState(lastPhoneState);
        });
    });
}

static BOOL wantsArtwork(NSDictionary *state) {
    if (@available(iOS 26.0, *)) {
        if (carPlayArtworkPolicy || ![state[@"stream"] length] || ![state[@"track"] length] || ![state[@"frame"] boolValue]
            || [state[@"art"][@"style"] intValue] == 3 || NSProcessInfo.processInfo.lowPowerModeEnabled
            || UIAccessibilityIsReduceMotionEnabled()) return NO;
        NSArray *keys = MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys;
        return [keys containsObject:MPNowPlayingInfoProperty1x1AnimatedArtwork] ||
               [keys containsObject:MPNowPlayingInfoProperty3x4AnimatedArtwork];
    }
    return NO;
}

static MPMediaItemAnimatedArtwork *movingCover(NSString *key, NSDictionary *state) API_AVAILABLE(ios(26.0)) {
    if (animations[key]) return animations[key];
    if (!animations) animations = [NSMutableDictionary dictionary];
    static dispatch_queue_t queue;
    if (!queue) queue = dispatch_queue_create("art.loop", DISPATCH_QUEUE_SERIAL);
    NSMutableDictionary *variant = state.mutableCopy;
    variant[@"portrait"] = @([key isEqual:MPNowPlayingInfoProperty3x4AnimatedArtwork]);
    variant[@"spectrum"] = artworkSpectrum;
    __block MPVisualMovie *loop;
    __block UIImage *preview;
    animations[key] = [[MPMediaItemAnimatedArtwork alloc] initWithArtworkID:NSUUID.UUID.UUIDString
        previewImageRequestHandler:^(CGSize size, void (^completion)(UIImage *)) {
            dispatch_async(queue, ^{
                if (!preview) {
                    MPStage *stage = [[MPStage alloc] initWithState:variant square:YES];
                    CGImageRef frame = [stage copyCover];
                    if (frame) {
                        preview = [UIImage imageWithCGImage:frame];
                        CGImageRelease(frame);
                    }
                }
                completion(preview);
            });
        } videoAssetFileURLRequestHandler:^(CGSize size, void (^completion)(NSURL *)) {
            dispatch_async(queue, ^{
                if (!loop) {
                    MPVisualMovie *job = [[MPVisualMovie alloc] initWithState:variant];
                    if ([job encode:nil]) loop = job;
                }
                completion(loop.url);
            });
        }];
    return animations[key];
}

static void publishPhoneState(NSDictionary *state) {
    MPRemoteCommandCenter *commands = MPRemoteCommandCenter.sharedCommandCenter;
    BOOL active = [state[@"track"] length] && [state[@"title"] length];
    // RadioPlayer alone owns the long-form playback session, including
    // route changes, interruptions and silent gaps between Pandora items.
    lastPhoneState = state;
    // Radio cannot replay the previous song. A system Previous Track button
    // must not switch stations; station selection remains separately labeled.
    commands.previousTrackCommand.enabled = NO;
    commands.nextTrackCommand.enabled = active && [state[@"canSkip"] boolValue];
    commands.likeCommand.enabled = commands.dislikeCommand.enabled = active && [state[@"canRate"] boolValue];
    commands.likeCommand.active = active && [state[@"loved"] boolValue];
    commands.dislikeCommand.active = active && [state[@"thumbedDown"] boolValue];
    commands.bookmarkCommand.enabled = active && [state[@"canPin"] boolValue];
    commands.bookmarkCommand.active = active && [state[@"pinned"] boolValue];
    MPNowPlayingInfoCenter *center = MPNowPlayingInfoCenter.defaultCenter;
    if (!active) {
        coverKey = nil;
        phoneCover = nil;
        if (@available(iOS 26.0, *)) animations = nil;
        center.nowPlayingInfo = nil;
        return;
    }

    double duration = MAX(0, [state[@"duration"] doubleValue]);
    double elapsed = MAX(0, [state[@"elapsed"] doubleValue]);
    NSMutableDictionary *metadata = [@{
        MPMediaItemPropertyTitle: state[@"title"],
        MPNowPlayingInfoPropertyIsLiveStream: @NO,
        MPNowPlayingInfoPropertyMediaType: @(videoPresentation ? MPNowPlayingInfoMediaTypeVideo : MPNowPlayingInfoMediaTypeAudio),
        MPNowPlayingInfoPropertyDefaultPlaybackRate: @1.0,
        MPNowPlayingInfoPropertyElapsedPlaybackTime: @(duration ? MIN(elapsed, duration) : elapsed),
        MPNowPlayingInfoPropertyPlaybackRate: @([state[@"playing"] boolValue] ? 1.0 : 0.0)
    } mutableCopy];
    if (duration) metadata[MPMediaItemPropertyPlaybackDuration] = @(duration);
    if ([state[@"artist"] length]) metadata[MPMediaItemPropertyArtist] = state[@"artist"];
    if ([state[@"album"] length]) metadata[MPMediaItemPropertyAlbumTitle] = state[@"album"];
    else if ([state[@"station"] length]) metadata[MPMediaItemPropertyAlbumTitle] = state[@"station"];
    if ([state[@"stationPath"] length]) metadata[MPNowPlayingInfoCollectionIdentifier] = state[@"stationPath"];
    if (carPlayArtworkPolicy) {
        NSMutableDictionary *album = state.mutableCopy;
        album[@"frame"] = @NO;
        preparePhoneCover(album);
    } else {
        preparePhoneCover(state);
    }
    if (phoneCover) metadata[MPMediaItemPropertyArtwork] = phoneCover;
    if (@available(iOS 26.0, *)) {
        if (phoneCover && !videoPresentation && artworkSpectrum && wantsArtwork(state)) {
            for (NSString *key in @[MPNowPlayingInfoProperty1x1AnimatedArtwork,MPNowPlayingInfoProperty3x4AnimatedArtwork])
                if ([MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys containsObject:key])
                    metadata[key] = movingCover(key,state);
        }
    }
    center.nowPlayingInfo = metadata;
}

static BOOL sameItem(NSDictionary *state) {
    return [lastPhoneState[@"stream"] isEqual:state[@"stream"]] &&
           [lastPhoneState[@"track"] isEqual:state[@"track"]];
}

bool updatePhoneNowPlaying(const char *json) {
    // Worker snapshots and QML appearance changes enter the same FIFO.
    // No Qt event is needed to update Now Playing while the phone is locked.
    @autoreleasepool {
        NSData *data = [NSData dataWithBytes:json length:strlen(json)];
        NSDictionary *state = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
        if (![state isKindOfClass:NSDictionary.class]) return false;
        BOOL capture = NSThread.isMainThread && (!sameItem(state) || !artworkSpectrum) && wantsArtwork(state);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!sameItem(state)) {
                artworkSpectrum = nil;
                if (@available(iOS 26.0, *)) animations = nil;
            }
            publishPhoneState(state);
        });
        return capture;
    }
}

// One four-second sample of the native spectrum per eligible song. The
// audio render path is independent of these optional display updates.
void updatePhoneSpectrum(const char *stream, const void *bytes, size_t count, double elapsed) {
    if (!bytes || !stream || count != MPArtworkFrames*MPBands || artworkSpectrum ||
        ![lastPhoneState[@"stream"] isEqual:@(stream)]) return;
    artworkSpectrum = [NSData dataWithBytes:bytes length:count];
    if (!videoPresentation && wantsArtwork(lastPhoneState)) {
        NSMutableDictionary *current = lastPhoneState.mutableCopy;
        current[@"elapsed"] = @(elapsed);
        publishPhoneState(current);
    }
}

// CarPlay Now Playing shares this metadata with the phone. While its scene
// is attached use static album art; the on-phone visualizer runs separately.
void setCarPlayArtworkPolicy(BOOL active) {
    if (carPlayArtworkPolicy == active) return;
    carPlayArtworkPolicy = active;
    if (lastPhoneState) publishPhoneState(lastPhoneState);
}

void setVideoPresentation(BOOL active, double seconds) {
    if (videoPresentation == active) return;
    videoPresentation = active;
    if (!lastPhoneState) return;
    NSMutableDictionary *current = lastPhoneState.mutableCopy;
    current[@"elapsed"] = @(seconds);
    publishPhoneState(current);
}
#endif
