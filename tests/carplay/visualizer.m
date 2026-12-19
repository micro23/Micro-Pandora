#import "visualizer.h"
#import <AVFoundation/AVFoundation.h>
#import <ImageIO/ImageIO.h>

int main(int argc, char *argv[]) {
    @autoreleasepool {
        NSCAssert(argc >= 2, @"Supply a short test tone");
        NSString *album = argc > 2 ? @(argv[2]) : @"";
        NSString *backdrop = argc > 3 ? @(argv[3]) : @"";
        NSData *audio = [NSData dataWithContentsOfFile:@(argv[1])];
        NSCAssert(audio.length, @"missing audio fixture");
        NSMutableData *bands = [NSMutableData dataWithLength:MPArtworkFrames*MPBands];
        memset((uint8_t *)bands.mutableBytes+MPBands*16,90,MPBands*40);
        MPLevels sample;
        NSCAssert(!MPArtworkLevels(audio,0,&sample), @"invalid envelope length");
        NSCAssert(MPArtworkLevels(bands,1,&sample) && fabs(sample.band[20]-.9)<.001, @"phone band values");
        NSCAssert(MPArtworkLevels(bands,4,&sample) && sample.band[20]==0, @"loop seam");
        NSMutableSet *styles = [NSMutableSet set];
        for (int i=0; i<8; ++i) @autoreleasepool {
            NSDictionary *state = @{@"title":@"After the Rain", @"artist":@"Juniper Arcade",
                @"album":@"Night Routes", @"stationName":@"Midnight Drive Radio", @"artUrl":album,
                @"art":@{@"style":@(i), @"display":@(i), @"backdrop":backdrop, @"secondary":@0xffc243},
                @"theme":@{@"accent":@0x6299ff, @"background":@0x0b0e29}, @"spectrum":bands};
            MPStage *stage = [[MPStage alloc] initWithState:state square:YES];
            CGImageRef cover = [stage copyCover];
            NSCAssert(cover && CGImageGetWidth(cover)==768, @"cover");
            if (album.length) {
                NSURL *url = [NSURL fileURLWithPath:[NSString stringWithFormat:@"cover-%d.png",i]];
                CGImageDestinationRef to = CGImageDestinationCreateWithURL((__bridge CFURLRef)url, CFSTR("public.png"),1,NULL);
                CGImageDestinationAddImage(to,cover,NULL);
                CGImageDestinationFinalize(to);
                CFRelease(to);
            }
            CGImageRelease(cover);
            NSMutableData *square = [NSMutableData dataWithLength:MPWidth*MPWidth*4];
            [stage render:square.mutableBytes stride:MPWidth*4 seconds:0 levels:NULL];
            NSData *first = square.copy;
            [stage render:square.mutableBytes stride:MPWidth*4 seconds:1 levels:NULL];
            NSCAssert([first isEqual:square] == (i==3), @"the effect responds to phone levels");
            NSCAssert(!memcmp(first.bytes,square.bytes,MPWidth*4*(MPWidth-120)), @"keep album still");
            [stage render:square.mutableBytes stride:MPWidth*4 seconds:4 levels:NULL];
            NSCAssert([first isEqual:square], @"four-second loop");
            stage = [[MPStage alloc] initWithState:state square:NO];
            NSMutableData *image = [NSMutableData dataWithLength:MPWidth*MPHeight*4];
            MPLevels levels = {0};
            NSCAssert([stage render:image.mutableBytes stride:MPWidth*4 seconds:0 levels:&levels], @"silent");
            NSData *silent = image.copy;
            for (int b=0;b<MPBands;b++) levels.band[b] = .8;
            [stage render:image.mutableBytes stride:MPWidth*4 seconds:0 levels:&levels];
            NSCAssert([silent isEqual:image] == (i==3), @"effect must respond to audio unless off");
            [styles addObject:image.copy];
            if (i != 0 && i != 1 && i != 7) continue;
            if (i == 1) {
                NSMutableDictionary *tall = state.mutableCopy;
                tall[@"portrait"] = @YES;
                state = tall;
                stage = [[MPStage alloc] initWithState:state square:YES];
                CGImageRef poster = [stage copyCover];
                NSCAssert(CGImageGetHeight(poster)==MPPortrait, @"portrait preview");
                CGImageRelease(poster);
            }
            NSURL *path;
            @autoreleasepool {
                MPVisualMovie *movie = [[MPVisualMovie alloc] initWithState:state];
                path = movie.url;
                NSCAssert([movie encode:i == 7 ? audio : nil], @"encoding failed");
                AVAsset *asset = [AVURLAsset URLAssetWithURL:movie.url options:nil];
                NSCAssert(asset.playable && [asset tracksWithMediaType:AVMediaTypeVideo].count == 1, @"video");
                AVAssetTrack *picture = [asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
                NSCAssert(picture.naturalSize.height == (i == 1 ? MPPortrait : i == 0 ? MPWidth : MPHeight), @"aspect ratio");
                NSCAssert(fabs(picture.nominalFrameRate - 30) < 1, @"smooth video");
                NSCAssert([asset tracksWithMediaType:AVMediaTypeAudio].count == (i==7), @"audio");
                if (i==7) {
                    NSURL *input = [NSURL fileURLWithPath:@(argv[1])];
                    double reference = CMTimeGetSeconds([AVURLAsset URLAssetWithURL:input options:nil].duration);
                    NSCAssert(fabs(CMTimeGetSeconds(asset.duration) - reference) < .14, @"lost sync");
                }
                if (album.length)
                    [NSFileManager.defaultManager copyItemAtURL:path toURL:[NSURL fileURLWithPath:
                        i==7 ? @"Prism.mp4" : i==1 ? @"Portrait.mp4" : @"Spectrum.mp4"] error:NULL];
            }
            NSCAssert(![NSFileManager.defaultManager fileExistsAtPath:path.path], @"leaked artwork");
        }
        NSCAssert(styles.count == 8, @"styles should be distinct");
        puts("7 audio-reactive styles, Off, square and portrait loops, 30 fps, video + audio, duration and cleanup passed");
    }
}
