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
        NSMutableSet *styles = [NSMutableSet set];
        for (int i=0; i<8; ++i) @autoreleasepool {
            NSDictionary *state = @{@"title":@"After the Rain", @"artist":@"Juniper Arcade",
                @"album":@"Night Routes", @"stationName":@"Midnight Drive Radio", @"artUrl":album,
                @"art":@{@"style":@(i), @"display":@(i), @"backdrop":backdrop, @"secondary":@0xffc243},
                @"theme":@{@"accent":@0x6299ff, @"background":@0x0b0e29}};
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
            stage = [[MPStage alloc] initWithState:state square:NO];
            NSMutableData *image = [NSMutableData dataWithLength:MPWidth*MPHeight*4];
            MPLevels levels = {0};
            NSCAssert([stage render:image.mutableBytes stride:MPWidth*4 seconds:0 levels:&levels], @"silent");
            NSData *silent = image.copy;
            for (int b=0;b<MPBands;b++) levels.band[b] = .8;
            [stage render:image.mutableBytes stride:MPWidth*4 seconds:0 levels:&levels];
            NSCAssert([silent isEqual:image] == (i==3), @"effect must respond to audio unless off");
            [styles addObject:image.copy];
            if (i != 0 && i != 7) continue;
            NSURL *path;
            @autoreleasepool {
                MPVisualMovie *movie = [[MPVisualMovie alloc] initWithState:state];
                path = movie.url;
                NSCAssert([movie encode:i == 7 ? audio : nil], @"encoding failed");
                AVAsset *asset = [AVURLAsset URLAssetWithURL:movie.url options:nil];
                NSCAssert(asset.playable && [asset tracksWithMediaType:AVMediaTypeVideo].count == 1, @"video");
                NSCAssert([asset tracksWithMediaType:AVMediaTypeAudio].count == (i==7), @"audio");
                if (i==7) {
                    NSURL *input = [NSURL fileURLWithPath:@(argv[1])];
                    double reference = CMTimeGetSeconds([AVURLAsset URLAssetWithURL:input options:nil].duration);
                    NSCAssert(fabs(CMTimeGetSeconds(asset.duration) - reference) < .14, @"lost sync");
                }
                if (album.length)
                    [NSFileManager.defaultManager copyItemAtURL:path toURL:[NSURL fileURLWithPath:
                        i==7 ? @"Prism.mp4" : @"Spectrum.mp4"] error:NULL];
            }
            NSCAssert(![NSFileManager.defaultManager fileExistsAtPath:path.path], @"leaked artwork");
        }
        NSCAssert(styles.count == 8, @"styles should be distinct");
        puts("7 audio-reactive styles, Off, square loop, video + audio, duration and cleanup passed");
    }
}
