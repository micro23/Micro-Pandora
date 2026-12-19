#import "visualizer.h"
#import <CoreText/CoreText.h>
#import <ImageIO/ImageIO.h>
#import <math.h>

typedef struct { CGFloat r, g, b; } Tone;

static Tone rgb(NSNumber *n) {
    unsigned v = n.unsignedIntValue;
    return (Tone){(v >> 16 & 255) / 255., (v >> 8 & 255) / 255., (v & 255) / 255.};
}

static Tone mix(Tone a, Tone b, CGFloat t) {
    return (Tone){a.r + (b.r-a.r)*t, a.g + (b.g-a.g)*t, a.b + (b.b-a.b)*t};
}

static void ink(CGContextRef c, Tone t, CGFloat alpha) {
    CGContextSetRGBFillColor(c, t.r, t.g, t.b, alpha);
    CGContextSetRGBStrokeColor(c, t.r, t.g, t.b, alpha);
}

static void roundRect(CGContextRef c, CGRect rect, CGFloat radius) {
    CGPathRef p = CGPathCreateWithRoundedRect(rect, radius, radius, NULL);
    CGContextAddPath(c, p);
    CGPathRelease(p);
}

static CGImageRef photo(NSString *address) {
    NSURL *url = address.length ? [NSURL URLWithString:address] : nil;
    if (!url.isFileURL) return nil;
    CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL);
    if (!source) return nil;
    CGImageRef image = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)@{
        (id)kCGImageSourceCreateThumbnailFromImageAlways: @YES, (id)kCGImageSourceThumbnailMaxPixelSize: @1024,
        (id)kCGImageSourceCreateThumbnailWithTransform: @YES
    });
    CFRelease(source);
    return image;
}

static void drawPhoto(CGContextRef c, CGImageRef image, CGRect rect, BOOL crop) {
    CGFloat w = CGImageGetWidth(image), h = CGImageGetHeight(image);
    CGFloat scale = crop ? MAX(rect.size.width/w, rect.size.height/h) : MIN(rect.size.width/w, rect.size.height/h);
    CGContextDrawImage(c, CGRectMake(CGRectGetMidX(rect) - w*scale/2, CGRectGetMidY(rect) - h*scale/2,
                                    w*scale, h*scale), image);
}

static void caption(CGContextRef c, NSString *text, CGRect box, CGFloat size, BOOL bold) {
    if (!text.length) return;
    CTFontRef font = CTFontCreateUIFontForLanguage(bold ? kCTFontUIFontEmphasizedSystem : kCTFontUIFontSystem,
                                                  size, NULL);
    NSDictionary *attributes = @{(id)kCTFontAttributeName:(__bridge id)font,
        (id)kCTForegroundColorFromContextAttributeName:@YES};
    NSAttributedString *string = [[NSAttributedString alloc] initWithString:text attributes:attributes];
    CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)string);
    if (CTLineGetTypographicBounds(line, NULL, NULL, NULL) > box.size.width) {
        NSAttributedString *dots = [[NSAttributedString alloc] initWithString:@"…" attributes:attributes];
        CTLineRef token = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)dots);
        CTLineRef shorter = CTLineCreateTruncatedLine(line, box.size.width, kCTLineTruncationEnd, token);
        CFRelease(token);
        if (shorter) { CFRelease(line); line = shorter; }
    }
    CGContextSetTextPosition(c, box.origin.x + CTLineGetPenOffsetForFlush(line, .5, box.size.width), box.origin.y);
    CTLineDraw(line, c);
    CFRelease(line);
    CFRelease(font);
}

static CGContextRef bitmap(void *data, size_t stride, size_t height) {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef c = CGBitmapContextCreate(data, MPWidth, height, 8, stride, space,
                                          kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(space);
    return c;
}

static const Tone white = {1,1,1};

@implementation MPStage {
    NSData *_base;
    Tone _left, _right;
    int _mode;
    BOOL _shuffle;
    NSData *_spectrum;
    size_t _height;
}

- (instancetype)initWithState:(NSDictionary *)state square:(BOOL)square {
    if (!(self = [super init])) return nil;
    NSDictionary *art = state[@"art"], *theme = state[@"theme"];
    Tone base = rgb(theme[@"background"] ?: @0x141724);
    _left = rgb(theme[@"accent"] ?: @0x7aa2f7);
    _right = rgb(art[@"secondary"] ?: @0xffacd4);
    _mode = [art[@"display"] intValue];
    _shuffle = [art[@"style"] intValue] == 8;
    _spectrum = square ? state[@"spectrum"] : nil;
    BOOL portrait = square && [state[@"portrait"] boolValue];
    _height = portrait ? MPPortrait : square ? MPWidth : MPHeight;
    NSMutableData *buffer = [NSMutableData dataWithLength:_height*MPWidth*4];
    CGContextRef c = bitmap(buffer.mutableBytes, MPWidth*4, _height);
    if (!c) return nil;
    CGRect bounds = CGRectMake(0, 0, MPWidth, _height);
    ink(c, base, 1);
    CGContextFillRect(c, bounds);
    CGImageRef wall = photo(art[@"backdrop"]);
    if (wall) {
        drawPhoto(c, wall, bounds, YES);
        CGImageRelease(wall);
    }
    CGFloat gradient[] = {_left.r,_left.g,_left.b,wall ? .14 : .58, base.r,base.g,base.b,.15,
                          _right.r,_right.g,_right.b,wall ? .12 : .55};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGGradientRef light = CGGradientCreateWithColorComponents(space, gradient, NULL, 3);
    CGContextDrawLinearGradient(c, light, CGPointMake(0, _height), CGPointMake(MPWidth,0), 0);
    CGGradientRelease(light);
    // Keep the lower third readable on white sleeves and in light mode.
    CGFloat shade[] = {.01,.015,.04,.78, .01,.015,.04,.57, .01,.015,.04,.08};
    CGFloat stops[] = {0, square ? .10 : .42, 1};
    CGGradientRef dark = CGGradientCreateWithColorComponents(space, shade, stops, 3);
    CGContextDrawLinearGradient(c, dark, CGPointZero, CGPointMake(0, _height), 0);
    CGGradientRelease(dark);
    CGColorSpaceRelease(space);

    // The car already masks the square. Fill its whole area and composite
    // the effect over the bottom edge instead of shrinking the entire sleeve.
    CGFloat side = square ? MPWidth : 288;
    CGRect frame = square ? CGRectMake(0,_height-side,side,side) : CGRectMake(20, 124, side, side);
    CGFloat radius = square ? 0 : 15;
    CGImageRef cover = photo(state[@"artUrl"]) ?: photo(art[@"fallback"]);
    CGContextSaveGState(c);
    CGContextSetShadow(c, CGSizeMake(0,-3), 18);
    ink(c, base, 1);
    roundRect(c, frame, radius);
    CGContextFillPath(c);
    CGContextRestoreGState(c);
    CGContextSaveGState(c);
    roundRect(c, frame, radius);
    CGContextClip(c);
    if (cover) {
        drawPhoto(c, cover, frame, NO);
        CGImageRelease(cover);
    } else {
        for (int i=-4;i<=4;i++) {
            CGFloat h = side * (.15 + .34*cos(i*1.7)*cos(i*1.7));
            ink(c, mix(_left,_right,(i+4)/8.), 1);
            roundRect(c, CGRectMake(CGRectGetMidX(frame) + side*(i*.075-.023), CGRectGetMidY(frame)-h*.5,
                                    side*.046, h), side*.023);
            CGContextFillPath(c);
        }
    }
    CGContextRestoreGState(c);
    if (square && !portrait && _mode != 3) {
        CGFloat fade[] = {.005,.008,.025,.88, .012,.018,.04,.63, .012,.018,.04,0};
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGGradientRef scrim = CGGradientCreateWithColorComponents(space, fade, NULL, 3);
        CGContextDrawLinearGradient(c, scrim, CGPointZero, CGPointMake(0,181), 0);
        CGGradientRelease(scrim);
        CGColorSpaceRelease(space);
    } else if (!square) {
        ink(c, white, .32);
        roundRect(c, frame, radius);
        CGContextStrokePath(c);
        // The landscape layout uses the width for the same metadata as the
        // phone. Keep the full bottom band free for the moving spectrum.
        CGContextSetShadow(c, CGSizeMake(0,-1), 4);
        ink(c, white, 1);
        caption(c, state[@"title"], CGRectMake(326,305,422,0), 30, YES);
        caption(c, state[@"artist"], CGRectMake(326,265,422,0), 23, NO);
        ink(c, white, .90);
        caption(c, state[@"album"], CGRectMake(326,234,422,0), 18, NO);
        ink(c, mix(_left,white,.66), 1);
        caption(c, state[@"stationName"], CGRectMake(326,187,422,0), 17, YES);
    }
    CGContextRelease(c);
    _base = buffer;
    return self;
}

- (CGImageRef)copyCover {
    if (_height == MPHeight) return NULL;
    NSMutableData *cover = [NSMutableData dataWithLength:_base.length];
    if (![self render:cover.mutableBytes stride:MPWidth*4 seconds:0 levels:NULL]) return NULL;
    CGContextRef c = bitmap(cover.mutableBytes, MPWidth*4, _height);
    CGImageRef image = CGBitmapContextCreateImage(c);
    CGContextRelease(c);
    return image;
}

static void line(CGContextRef c, double x, double y, double endX, double endY) {
    CGContextMoveToPoint(c, x, y);
    CGContextAddLineToPoint(c, endX, endY);
    CGContextStrokePath(c);
}

// Each byte is one 0–100 level from the phone. Crossfade the seam so
// the first frame also makes a clean preview for MediaPlayer.
BOOL MPArtworkLevels(NSData *spectrum, double seconds, MPLevels *levels) {
    if (spectrum.length != MPArtworkFrames*MPBands || !isfinite(seconds) || seconds < 0) return NO;
    const uint8_t *values = spectrum.bytes;
    double frame = fmod(seconds,4.) * MPArtworkFrames/4.;
    NSUInteger i = MIN(MPArtworkFrames-1,(NSUInteger)frame);
    double fraction = frame-i, seam = fmax(0,(frame-(MPArtworkFrames-6))/6);
    for (int j=0;j<MPBands;j++) {
        double a = values[i*MPBands+j], b = values[MIN(i+1, MPArtworkFrames-1)*MPBands+j];
        double level = a + fraction*(b-a);
        levels->band[j] = fmin(1.,(level + (values[j]-level)*seam)/100.);
    }
    return YES;
}

static void effect(CGContextRef c, int mode, Tone primary, Tone secondary, double time, const MPLevels *levels) {
    CGContextSetLineCap(c, kCGLineCapRound);
    double t = time * M_PI_2, energy = 0;
    float a[MPBands];
    for (int i=0; i<MPBands; i++) {
        a[i] = levels ? levels->band[i] : .43 + .24*sin(i*.64+t*2) + .17*cos(i*.27-t*3) + .12*sin(i*2.6+t);
        energy += a[i] / MPBands;
    }
    Tone left = mix(primary,white,.21), right = mix(secondary,white,.18);
    if (mode == 7) {
        // Prism, chromatic split and a pulse traveling along the incident beam.
        static const Tone rays[] = {{1,.22,.25},{1,.53,.15},{1,.9,.27},{.25,1,.56},{.2,.69,1},{.64,.37,1},{1,.3,.93}};
        double hit = 56+7*sin(t*2)+12*(a[3]-.5), spread = 12+42*energy;
        ink(c, white,.92);
        CGContextSetLineWidth(c, 2.6);
        line(c,32,36,386,hit);
        for (int i=0;i<7;i++) {
            double end = 57+(3-i)*spread/3;
            ink(c,rays[i],.19);
            CGContextSetLineWidth(c, 8+6*a[4*i]);
            line(c,386,hit,730,end);
            ink(c,rays[i],.94);
            CGContextSetLineWidth(c, 2+4*a[4*i]);
            line(c,386,hit,730,end);
        }
        CGPoint glass[] = {{327,10},{384,110},{441,10}};
        CGContextAddLines(c,glass,3);
        CGContextClosePath(c);
        ink(c, mix(left,white,.54),.17);
        CGContextSetRGBStrokeColor(c,.88,.94,1,.94);
        CGContextSetLineWidth(c,2);
        CGContextDrawPath(c,kCGPathFillStroke);
        ink(c,white,.48);
        line(c,345,11,384,110);
        line(c,345,11,411,60);
        ink(c,white,1);
        double s = 2+6*a[2];
        CGContextFillEllipseInRect(c,CGRectMake(386-s,hit-s,s*2,s*2));
    } else if (mode == 2) {
        CGContextSetLineWidth(c, 3.2);
        for (int i=0;i<MPBands*2;i++) {
            double rad = M_PI*i/MPBands+t, x = cos(rad), y = sin(rad);
            double r = 30+24*a[i%MPBands];
            ink(c,mix(left,right,.5+.5*x),1);
            line(c,384+26*x,59+26*y,384+x*r,59+y*r);
        }
    } else if (mode == 4) {
        for (int i=0;i<210;i++) {
            double x = 384+330*sin(i*7.31 + t), y = 59+sin(i*.97 + t*3)*(12+38*a[i%MPBands]);
            double r = .7+2.7*a[(i*11)%MPBands];
            ink(c,mix(left,right,(x-54)/660),.82);
            CGContextFillEllipseInRect(c,CGRectMake(x-r,y-r,2*r,2*r));
        }
    } else if (mode == 5 || mode == 6) {
        for (int j=0;j<10;j++) {
            ink(c,mix(left,right,j/9.),mode == 6 ? .15 : .4+.048*j);
            CGContextSetLineWidth(c,mode == 6 ? 10 : 2.4);
            for (int i=0;i<=180;i++) {
                double f = i/180., x = 43+682*f;
                double k = f*(MPBands-1);
                double band = a[(int)k] + (k-(int)k)*(a[MIN(MPBands-1,(int)k+1)]-a[(int)k]);
                double y = 58+sin(M_PI*f)*(sin(f*17+t*2+j*.36)*(8+29*band)+cos(f*7-t+j*.5)*14);
                if (i) CGContextAddLineToPoint(c,x,y);
                else CGContextMoveToPoint(c,x,y);
            }
            CGContextStrokePath(c);
        }
    } else {
        for (int i=0;i<MPBands;i++) {
            CGFloat x = 30+12.7*i, h = 5+88*a[i];
            Tone color = mix(left,right,i/(MPBands-1.));
            ink(c,color,.97);
            CGFloat y = mode == 1 ? 56-h*.5 : 14;
            roundRect(c,CGRectMake(x,y,8,h),MIN(4,h*.5));
            CGContextFillPath(c);
            ink(c,mix(color,white,.6),.91);
            CGContextFillRect(c,CGRectMake(x,y+h+5,8,2));
        }
    }
}

void MPDrawEffect(CGContextRef c, CGRect bounds, NSInteger mode, NSDictionary *state) {
    CGContextSaveGState(c);
    CGContextClipToRect(c,bounds);
    CGContextTranslateCTM(c,CGRectGetMidX(bounds),CGRectGetMidY(bounds));
    // Preserve circles and the prism's geometry, filling the shorter side.
    CGFloat scale = bounds.size.height/118.;
    CGFloat xScale = mode == 2 || mode == 7 ? scale : bounds.size.width/MPWidth;
    CGContextScaleCTM(c,xScale,scale);
    CGContextTranslateCTM(c,-MPWidth/2,-59);
    effect(c,(int)mode,rgb(state[@"theme"][@"accent"] ?: @0x7aa2f7),
           rgb(state[@"art"][@"secondary"] ?: @0xffacd4),0,NULL);
    CGContextRestoreGState(c);
}

- (BOOL)render:(void *)pixels stride:(size_t)stride seconds:(double)time levels:(const MPLevels *)levels {
    if (!pixels || stride < MPWidth*4) return NO;
    for (int y=0;y<_height;y++)
        memcpy((uint8_t *)pixels + y*stride, (const uint8_t *)_base.bytes + y*MPWidth*4, MPWidth*4);
    if (_mode == 3) return YES;
    CGContextRef c = bitmap(pixels, stride, _height);
    if (!c) return NO;
    int mode = _mode;
    if (_shuffle && time >= 30) {
        const int effects[] = {0,1,2,4,5,6,7};
        mode = effects[(_mode + 3*(int)(time/30)) % 7];
    }
    MPLevels sample;
    if (!levels && MPArtworkLevels(_spectrum,time,&sample)) levels = &sample;
    if (_height == MPPortrait) {
        CGContextTranslateCTM(c,0,128);
        CGFloat scale = mode == 2 || mode == 7 ? 1.8 : 1;
        CGContextTranslateCTM(c,MPWidth*(1-scale)/2,0);
        CGContextScaleCTM(c,scale,1.8);
        CGContextTranslateCTM(c,0,-59);
    }
    effect(c, mode, _left, _right, time, levels);
    CGContextRelease(c);
    return YES;
}
@end
