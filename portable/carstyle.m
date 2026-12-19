#import "carstyle.h"
#import "visualizer.h"
#import <ImageIO/ImageIO.h>

UIColor *MPCarColor(NSNumber *rgb) {
    unsigned value = rgb.unsignedIntValue;
    return [UIColor colorWithRed:((value >> 16) & 255) / 255.0 green:((value >> 8) & 255) / 255.0
                            blue:(value & 255) / 255.0 alpha:1];
}

// CarPlay and the phone use the same persistent station cache. Decode only
// to the target display size, then retain a bounded set of finished tiles.
static NSCache *tiles;
static NSCache *effects;
void MPReleaseStationImages(void) { tiles = nil; effects = nil; }

static UIImage *photo(id value, CGFloat pixels) {
    if (![value isKindOfClass:NSString.class] || ![value length]) return nil;
    NSURL *url = [NSURL URLWithString:value];
    if (!url.isFileURL || ![url.pathExtension isEqualToString:@"station-image"]) return nil;
    NSString *imagePath = url.URLByResolvingSymlinksInPath.path;
    // Qt's AppLocalDataLocation is Application Support on iOS. Old installs
    // used Caches. Permit only the station-art directory and SHA-256 names.
    NSString *directory = imagePath.stringByDeletingLastPathComponent;
    if (![directory.lastPathComponent isEqual:@"station-art"] ||
        ![imagePath.lastPathComponent isEqual:url.lastPathComponent]) return nil;
    NSString *hash = url.lastPathComponent.stringByDeletingPathExtension;
    NSCharacterSet *hex = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"];
    if (hash.length != 64 || [hash rangeOfCharacterFromSet:hex.invertedSet].location != NSNotFound) return nil;
    BOOL allowed = NO;
    for (NSNumber *location in @[@(NSApplicationSupportDirectory), @(NSCachesDirectory)]) {
        NSURL *root = [[NSFileManager.defaultManager URLsForDirectory:location.integerValue
                                                            inDomains:NSUserDomainMask] firstObject];
        NSString *rootPath = root.URLByResolvingSymlinksInPath.path;
        if (rootPath.length && [directory hasPrefix:[rootPath stringByAppendingString:@"/"]]) allowed = YES;
    }
    if (!allowed) return nil;
    NSNumber *bytes = nil;
    if (![url getResourceValue:&bytes forKey:NSURLFileSizeKey error:NULL] ||
        !bytes.unsignedIntegerValue || bytes.unsignedIntegerValue > 1048576) return nil;
    CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL);
    if (!source) return nil;
    CGImageRef scaled = CGImageSourceGetCount(source) == 1
        ? CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)@{
            (id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
            (id)kCGImageSourceCreateThumbnailWithTransform:@YES,
            (id)kCGImageSourceThumbnailMaxPixelSize:@(pixels)
        }) : NULL;
    CFRelease(source);
    if (!scaled) return nil;
    UIImage *image = [UIImage imageWithCGImage:scaled];
    CGImageRelease(scaled);
    return image;
}

static UIGraphicsImageRenderer *canvas(CGSize size, CGFloat scale) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = MIN(3, MAX(scale, 1));
    format.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
    return [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
}

static void glyph(NSString *name, CGRect bounds, UIColor *color) {
    UIImageSymbolConfiguration *configuration = [UIImageSymbolConfiguration
        configurationWithPointSize:bounds.size.height weight:UIImageSymbolWeightSemibold];
    UIImage *symbol = [[UIImage systemImageNamed:name withConfiguration:configuration]
        imageWithTintColor:color renderingMode:UIImageRenderingModeAlwaysOriginal];
    if (!symbol.size.height || !symbol.size.width) return;
    CGFloat ratio = MIN(bounds.size.width / symbol.size.width, bounds.size.height / symbol.size.height);
    CGFloat w = symbol.size.width * ratio, h = symbol.size.height * ratio;
    [symbol drawInRect:CGRectMake(CGRectGetMidX(bounds)-w/2, CGRectGetMidY(bounds)-h/2,w,h)];
}

static UIColor *contrast(UIColor *color) {
    CGFloat r,g,b;
    [color getRed:&r green:&g blue:&b alpha:NULL];
    return .2126*r+.7152*g+.0722*b > .54 ? MPCarColor(@0x10121d) : UIColor.whiteColor;
}

UIImage *MPStationArt(NSDictionary *station, NSDictionary *palette, CGSize size, CGFloat scale, BOOL card) {
    NSString *url = station[@"cachedThumbnail"];
    if (!card && !url.length) return nil;
    if (size.width <= 0 || size.height <= 0) return nil;
    BOOL pinned = [station[@"pinned"] boolValue];
    NSString *name = station[@"name"] ?: @"";
    NSString *initial = name.length ? [name substringWithRange:[name rangeOfComposedCharacterSequenceAtIndex:0]].uppercaseString : @"♪";
    NSNumber *accent = palette[@"pin"] ?: @0x7aa2f7;
    NSNumber *surface = palette[@"card"] ?: @0x202331;
    NSArray *key = @[url ?: @"", @(size.width), @(size.height), @(scale), @(card), @(pinned), accent, surface, initial];
    if (!tiles) {
        tiles = [NSCache new];
        tiles.totalCostLimit = 20 * 1024 * 1024;
        tiles.countLimit = 120;
    }
    UIImage *cached = [tiles objectForKey:key];
    if (cached) return cached;
    UIImage *source = photo(url, MAX(size.width, size.height) * MAX(scale,1));
    if (!source && !card) return nil;
    CGFloat w = size.width, h = size.height, side = MIN(w,h);
    CGRect bounds = {CGPointZero, size};
    UIColor *tone = MPCarColor(accent);
    UIImage *result = [canvas(size,scale) imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [[UIBezierPath bezierPathWithRoundedRect:bounds cornerRadius:side * .065] addClip];
        [MPCarColor(surface) setFill];
        UIRectFill(bounds);
        if (source) {
            CGFloat factor = MAX(w/source.size.width, h/source.size.height);
            CGFloat width = source.size.width * factor, height = source.size.height * factor;
            // Preserve the top of portrait photos when the landscape card
            // has to crop. CarPlay puts the title over the bottom edge.
            [source drawInRect:CGRectMake((w-width)/2, card && w > h ? 0 : (h-height)/2, width, height)];
            if (card && w > 1.01*h) {
                CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
                CGFloat colors[] = {.035,.04,.065,0, .035,.04,.065,.60};
                CGGradientRef shade = CGGradientCreateWithColorComponents(space, colors, NULL, 2);
                CGContextDrawLinearGradient(context.CGContext,shade,CGPointMake(0,h*.66),CGPointMake(0,h),0);
                CGGradientRelease(shade);
                CGColorSpaceRelease(space);
            }
        } else {
            [[tone colorWithAlphaComponent:.15] setFill];
            UIRectFillUsingBlendMode(bounds, kCGBlendModeNormal);
            NSDictionary *attributes = @{NSFontAttributeName:[UIFont boldSystemFontOfSize:side*.46],
                                         NSForegroundColorAttributeName:tone};
            CGSize text = [initial sizeWithAttributes:attributes];
            [initial drawAtPoint:CGPointMake((w-text.width)/2,(h-text.height)/2) withAttributes:attributes];
        }
        if (card && pinned) {
            CGFloat diameter = side * .24;
            CGRect badge = CGRectMake(w-diameter-side*.047,side*.047,diameter,diameter);
            [tone setFill];
            [[UIBezierPath bezierPathWithOvalInRect:badge] fill];
            glyph(@"pin.fill", CGRectInset(badge, diameter*.22, diameter*.22), contrast(tone));
        }
    }];
    if (source || !url.length) [tiles setObject:result forKey:key cost:CGImageGetBytesPerRow(result.CGImage)*CGImageGetHeight(result.CGImage)];
    return result;
}

UIImage *MPEffectPreview(NSInteger mode, NSDictionary *state, CGSize size, CGFloat scale, BOOL selected) {
    if (size.width <= 0 || size.height <= 0) return [UIImage systemImageNamed:@"waveform"];
    if (!effects) {
        effects = [NSCache new];
        effects.countLimit = 16;
        effects.totalCostLimit = 8*1024*1024;
    }
    NSNumber *accent = state[@"theme"][@"accent"] ?: @0x7aa2f7;
    NSNumber *secondary = state[@"art"][@"secondary"] ?: @0xffacd4;
    NSArray *key = @[@(mode),accent,secondary,@(size.width),@(size.height),@(scale),@(selected)];
    UIImage *image = [effects objectForKey:key];
    if (image) return image;
    CGFloat w = size.width, h = size.height;
    image = [canvas(size,scale) imageWithActions:^(UIGraphicsImageRendererContext *renderer) {
        CGContextRef c = renderer.CGContext;
        CGRect bounds = {CGPointZero,size};
        [MPCarColor(@0x090b15) setFill];
        UIRectFill(bounds);
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        UIColor *tone = MPCarColor(accent);
        CGGradientRef light = CGGradientCreateWithColors(space, (__bridge CFArrayRef)@[
            (id)[tone colorWithAlphaComponent:.24].CGColor,
            (id)[MPCarColor(secondary) colorWithAlphaComponent:.04].CGColor], NULL);
        CGContextDrawLinearGradient(c,light,CGPointZero,CGPointMake(w,h),0);
        CGGradientRelease(light);
        CGColorSpaceRelease(space);
        // The system puts the card label along the bottom of a wide thumbnail.
        if (mode == 8) {
            glyph(@"shuffle",CGRectMake(w*.3,h*.16,w*.4,h*.44),tone);
        } else {
            CGContextSaveGState(c);
            CGContextTranslateCTM(c,0,h);
            CGContextScaleCTM(c,1,-1);
            MPDrawEffect(c,CGRectMake(w*.035,h*.36,w*.93,h*.52),mode,state);
            CGContextRestoreGState(c);
        }
        if (selected) {
            CGFloat d = h*.22;
            CGRect badge = CGRectMake(w-d-h*.06,h*.06,d,d);
            [tone setFill];
            [[UIBezierPath bezierPathWithOvalInRect:badge] fill];
            glyph(@"checkmark",CGRectInset(badge,d*.2,d*.2),contrast(tone));
        }
    }];
    [effects setObject:image forKey:key cost:CGImageGetBytesPerRow(image.CGImage)*CGImageGetHeight(image.CGImage)];
    return image;
}

UIImage *MPControlIcon(NSString *symbol, NSDictionary *state, CGSize size, CGFloat scale, BOOL primary, BOOL active) {
    CGFloat side = MIN(size.width,size.height);
    if (side <= 0) return [UIImage systemImageNamed:symbol];
    NSDictionary *palette = state[@"stationPalette"];
    UIColor *start = MPCarColor(state[@"art"][@"secondary"] ?: @0xd5bade);
    UIColor *end = MPCarColor(state[@"theme"][@"accent"] ?: @0x7aa2f7);
    UIColor *ink = MPCarColor(palette[@"text"] ?: @0xc0caf5);
    return [canvas(CGSizeMake(side,side),scale) imageWithActions:^(UIGraphicsImageRendererContext *renderer) {
        CGContextRef c = renderer.CGContext;
        CGFloat inset = primary ? 0 : side*.075;
        CGRect circle = CGRectInset(CGRectMake(0,0,side,side),inset,inset);
        CGContextAddEllipseInRect(c,circle);
        CGContextClip(c);
        if (primary) {
            CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
            CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)@[
                (id)start.CGColor,(id)end.CGColor], NULL);
            CGContextDrawLinearGradient(c,gradient,CGPointZero,CGPointMake(side,side*.35),
                                        kCGGradientDrawsAfterEndLocation);
            CGGradientRelease(gradient);
            CGColorSpaceRelease(space);
        } else {
            [MPCarColor(palette[active ? @"pin" : @"card"] ?: @0x202331) setFill];
            UIRectFill(circle);
        }
        UIColor *color = primary ? contrast(end) : active ? contrast(MPCarColor(palette[@"pin"])) : ink;
        glyph(symbol,CGRectInset(CGRectMake(0,0,side,side),side*.28,side*.28),color);
    }];
}
