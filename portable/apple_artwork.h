#pragma once
#import <Foundation/Foundation.h>
#import <ImageIO/ImageIO.h>
#import <TargetConditionals.h>

// Never fetch a network URL from the system artwork callback. Decode a
// bounded, correctly oriented bitmap from the player's local cache.
static inline CGImageRef MPCopyArtwork(NSString *address) {
    NSURL *url = address.length ? [NSURL URLWithString:address] : nil;
    if (!url.isFileURL) return NULL;
    CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL);
    if (!source) return NULL;
    CGImageRef image = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)@{
        (id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
        (id)kCGImageSourceThumbnailMaxPixelSize: @1024,
        (id)kCGImageSourceCreateThumbnailWithTransform: @YES,
        (id)kCGImageSourceShouldCacheImmediately: @YES
    });
    CFRelease(source);
    return image;
}

#if TARGET_OS_OSX
@class NSImage;
typedef void (^MPArtworkHandler)(NSImage *);
void MPRequestMacArtwork(NSString *source, MPArtworkHandler handler);
#endif
