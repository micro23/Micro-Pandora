#import <Foundation/Foundation.h>
#import <MediaPlayer/MediaPlayer.h>
#import <TargetConditionals.h>
#if TARGET_OS_IOS
#import <AVFAudio/AVFAudio.h>
#elif TARGET_OS_OSX
#import <AppKit/AppKit.h>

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

void registerCommands(CommandHandler handler) {
    MPRemoteCommandCenter *center = MPRemoteCommandCenter.sharedCommandCenter;
    connectCommand(center.playCommand, "resume", handler);
    connectCommand(center.pauseCommand, "pause", handler);
    connectCommand(center.togglePlayPauseCommand, "toggle", handler);
    connectCommand(center.nextTrackCommand, "next", handler);
    connectCommand(center.stopCommand, "stop", handler);
    center.previousTrackCommand.enabled = NO;
#if TARGET_OS_IOS
    [AVAudioSession.sharedInstance setCategory:AVAudioSessionCategoryPlayback error:nil];
#endif
}

void updateNowPlaying(const char *title, const char *artist, const char *album,
                      double duration, double elapsed, bool playing, bool canSkip) {
    MPNowPlayingInfoCenter *info = MPNowPlayingInfoCenter.defaultCenter;
    MPRemoteCommandCenter.sharedCommandCenter.nextTrackCommand.enabled = canSkip;
    if (!title[0]) {
        info.nowPlayingInfo = nil;
        return;
    }
    info.nowPlayingInfo = @{
        MPMediaItemPropertyTitle: [NSString stringWithUTF8String:title],
        MPMediaItemPropertyArtist: [NSString stringWithUTF8String:artist],
        MPMediaItemPropertyAlbumTitle: [NSString stringWithUTF8String:album],
        MPMediaItemPropertyPlaybackDuration: @(duration),
        MPNowPlayingInfoPropertyElapsedPlaybackTime: @(elapsed),
        MPNowPlayingInfoPropertyPlaybackRate: @(playing ? 1.0 : 0.0)
    };
#if TARGET_OS_OSX
    info.playbackState = playing ? MPNowPlayingPlaybackStatePlaying : MPNowPlayingPlaybackStatePaused;
#endif
}
