#import <Foundation/Foundation.h>
#import <MediaPlayer/MediaPlayer.h>
#import <TargetConditionals.h>
#if TARGET_OS_IOS
#import <AVFAudio/AVFAudio.h>
#import <Network/Network.h>
#import <UIKit/UIKit.h>
#import <string.h>
static nw_path_monitor_t monitor;
typedef UIImage PlayerCover;
#elif TARGET_OS_OSX
#import <AppKit/AppKit.h>
typedef NSImage PlayerCover;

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

#if TARGET_OS_IOS
// MediaPlayer also serves vehicles and lock screens that have no app scene.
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

static void observeAudioSession(CommandHandler handler) {
    AVAudioSession *audio = AVAudioSession.sharedInstance;
    [audio setCategory:AVAudioSessionCategoryPlayback mode:AVAudioSessionModeDefault options:0 error:NULL];
    NSNotificationCenter *events = NSNotificationCenter.defaultCenter;
    [events addObserverForName:AVAudioSessionInterruptionNotification object:audio
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *event) {
        NSDictionary *info = event.userInfo;
        if ([info[AVAudioSessionInterruptionTypeKey] unsignedIntegerValue] == AVAudioSessionInterruptionTypeBegan) {
            handler("interrupt");
        } else {
            NSUInteger options = [info[AVAudioSessionInterruptionOptionKey] unsignedIntegerValue];
            BOOL resume = (options & AVAudioSessionInterruptionOptionShouldResume) != 0;
            handler(resume ? "interrupt-resume" : "interrupt-end");
        }
    }];
    [events addObserverForName:AVAudioSessionRouteChangeNotification object:audio
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *event) {
        if ([event.userInfo[AVAudioSessionRouteChangeReasonKey] unsignedIntegerValue]
            != AVAudioSessionRouteChangeReasonOldDeviceUnavailable) return;
        // Never continue through the handset speaker when leaving the car or
        // unplugging headphones. Ignore handoffs to another external output.
        for (AVAudioSessionPortDescription *port in audio.currentRoute.outputs) {
            if ([port.portType isEqual:AVAudioSessionPortBuiltInSpeaker] ||
                [port.portType isEqual:AVAudioSessionPortBuiltInReceiver]) {
                handler("pause");
                break;
            }
        }
    }];
}
#endif

void registerCommands(CommandHandler handler) {
    MPRemoteCommandCenter *center = MPRemoteCommandCenter.sharedCommandCenter;
    connectCommand(center.playCommand, "resume", handler);
    connectCommand(center.pauseCommand, "pause", handler);
    connectCommand(center.togglePlayPauseCommand, "toggle", handler);
    connectCommand(center.nextTrackCommand, "next", handler);
    connectCommand(center.stopCommand, "stop", handler);
    center.previousTrackCommand.enabled = NO;
#if TARGET_OS_IOS
    connectRating(center.likeCommand, @"Thumbs up", "like", handler);
    connectRating(center.dislikeCommand, @"Thumbs down", "dislike", handler);
    connectRating(center.bookmarkCommand, @"Pin station", "addPin", handler);
    observeAudioSession(handler);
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
static MPMediaItemArtwork *coverForURL(NSString *source) {
    static NSString *lastSource;
    static MPMediaItemArtwork *artwork;
    if ([source isEqualToString:lastSource]) return artwork;
    lastSource = [source copy];
    NSURL *url = [NSURL URLWithString:source];
    PlayerCover *image = url.isFileURL ? [[PlayerCover alloc] initWithContentsOfFile:url.path] : nil;
    artwork = image ? [[MPMediaItemArtwork alloc] initWithBoundsSize:image.size
        requestHandler:^PlayerCover *(CGSize size) {
            return image;
        }] : nil;
    return artwork;
}

// Only change this application's Now Playing session. The global menu bar
// preference and other media players remain untouched.
static BOOL islandVisible;
static NSDictionary *currentTrack;
static BOOL currentPlaying;
static BOOL published;

static void publishMacTrack(void) {
    MPNowPlayingInfoCenter *info = MPNowPlayingInfoCenter.defaultCenter;
    if (islandVisible || !currentTrack) {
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

void setIslandVisible(BOOL visible, BOOL active) {
    islandVisible = visible;
    if (!active) currentTrack = nil;
    publishMacTrack();
}

void updateNowPlaying(const char *title, const char *artist, const char *album, const char *artURL,
                      double duration, double elapsed, bool playing, bool canSkip) {
    MPRemoteCommandCenter.sharedCommandCenter.nextTrackCommand.enabled = canSkip;
    if (!title[0]) {
        coverForURL(@"");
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
    MPMediaItemArtwork *art = coverForURL([NSString stringWithUTF8String:artURL]);
    if (art) metadata[MPMediaItemPropertyArtwork] = art;
    currentTrack = metadata;
    currentPlaying = playing;
    publishMacTrack();
}
#elif TARGET_OS_IOS

static UIColor *themeColor(NSNumber *rgb) {
    unsigned int value = rgb.unsignedIntValue;
    return [UIColor colorWithRed:((value >> 16) & 255) / 255.0 green:((value >> 8) & 255) / 255.0
                            blue:(value & 255) / 255.0 alpha:1];
}

// The system owns Now Playing's layout. Share one opaque square artwork
// render with CarPlay's adaptive media header, including when art is missing.
UIImage *microPandoraCover(NSDictionary *state) {
    static UIImage *image;
    static NSArray *key;
    NSString *source = state[@"artUrl"] ?: @"";
    NSDictionary *theme = state[@"theme"] ?: @{};
    BOOL frame = [state[@"frame"] boolValue];
    NSArray *nextKey = @[source, theme, @(frame)];
    if ([key isEqual:nextKey]) return image;
    key = nextKey;
    NSURL *url = source.length ? [NSURL URLWithString:source] : nil;
    UIImage *cover = url.isFileURL ? [UIImage imageWithContentsOfFile:url.path] : nil;
    if (cover && !frame) return image = cover;
    UIColor *base = themeColor(theme[@"background"] ?: @0x1a1b26);
    UIColor *accent = themeColor(theme[@"accent"] ?: @0x7aa2f7);
    UIGraphicsImageRendererFormat *format = UIGraphicsImageRendererFormat.preferredFormat;
    format.opaque = YES;
    format.scale = 1;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(768, 768) format:format];
    image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextRef ctx = context.CGContext;
        NSArray *colors = @[(__bridge id)accent.CGColor, (__bridge id)base.CGColor, (__bridge id)accent.CGColor];
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)colors, NULL);
        CGContextDrawLinearGradient(ctx, gradient, CGPointZero, CGPointMake(620, 850), 0);
        CGGradientRelease(gradient);
        CGColorSpaceRelease(space);
        if (cover) {
            CGRect rect = CGRectMake(28, 28, 712, 712);
            UIBezierPath *mask = [UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:40];
            [mask addClip];
            CGFloat scale = MIN(712 / cover.size.width, 712 / cover.size.height);
            CGSize size = CGSizeMake(cover.size.width * scale, cover.size.height * scale);
            [cover drawInRect:CGRectMake(384 - size.width / 2, 384 - size.height / 2, size.width, size.height)];
        } else {
            UIImage *wave = [UIImage systemImageNamed:@"waveform.circle.fill"];
            [[wave imageWithTintColor:accent renderingMode:UIImageRenderingModeAlwaysOriginal]
                drawInRect:CGRectMake(164, 164, 440, 440)];
        }
    }];
    return image;
}

void updatePhoneNowPlaying(const char *json) {
    NSData *data = [NSData dataWithBytes:json length:strlen(json)];
    NSDictionary *state = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![state isKindOfClass:NSDictionary.class]) return;
    MPRemoteCommandCenter *commands = MPRemoteCommandCenter.sharedCommandCenter;
    BOOL active = [state[@"track"] length] && [state[@"title"] length];
    commands.nextTrackCommand.enabled = active && [state[@"canSkip"] boolValue];
    commands.likeCommand.enabled = commands.dislikeCommand.enabled = active && [state[@"canRate"] boolValue];
    commands.likeCommand.active = active && [state[@"loved"] boolValue];
    commands.dislikeCommand.active = active && [state[@"thumbedDown"] boolValue];
    commands.bookmarkCommand.enabled = active && [state[@"canPin"] boolValue];
    commands.bookmarkCommand.active = active && [state[@"pinned"] boolValue];
    MPNowPlayingInfoCenter *center = MPNowPlayingInfoCenter.defaultCenter;
    if (!active) {
        center.nowPlayingInfo = nil;
        return;
    }

    double duration = MAX(0, [state[@"duration"] doubleValue]);
    double elapsed = MAX(0, [state[@"elapsed"] doubleValue]);
    NSMutableDictionary *metadata = [@{
        MPMediaItemPropertyTitle: state[@"title"],
        MPNowPlayingInfoPropertyMediaType: @(MPNowPlayingInfoMediaTypeAudio),
        MPNowPlayingInfoPropertyDefaultPlaybackRate: @1.0,
        MPNowPlayingInfoPropertyElapsedPlaybackTime: @(duration ? MIN(elapsed, duration) : elapsed),
        MPNowPlayingInfoPropertyPlaybackRate: @([state[@"playing"] boolValue] ? 1.0 : 0.0)
    } mutableCopy];
    if (duration) metadata[MPMediaItemPropertyPlaybackDuration] = @(duration);
    if ([state[@"artist"] length]) metadata[MPMediaItemPropertyArtist] = state[@"artist"];
    if ([state[@"album"] length]) metadata[MPMediaItemPropertyAlbumTitle] = state[@"album"];
    else if ([state[@"station"] length]) metadata[MPMediaItemPropertyAlbumTitle] = state[@"station"];
    if ([state[@"stationPath"] length]) metadata[MPNowPlayingInfoCollectionIdentifier] = state[@"stationPath"];
    UIImage *image = microPandoraCover(state);
    metadata[MPMediaItemPropertyArtwork] = [[MPMediaItemArtwork alloc] initWithBoundsSize:image.size
        requestHandler:^UIImage *(CGSize size) {
            if (size.width <= 0 || size.height <= 0) return image;
            return [image imageByPreparingThumbnailOfSize:size] ?: image;
        }];
    center.nowPlayingInfo = metadata;
}
#endif
