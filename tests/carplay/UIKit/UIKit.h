#import <Foundation/Foundation.h>
#import <CoreMedia/CoreMedia.h>
typedef NSObject UIResponder;
typedef NSNumber UIColor;
@interface UITraitCollection : NSObject
@property CGFloat displayScale;
@end
@implementation UITraitCollection
@end
@interface UIImage : NSObject
@property(copy) NSString *name;
@property(copy) NSString *accessibilityLabel;
@property CGSize size;
@end
@implementation UIImage
+ (instancetype)imageNamed:(NSString *)name {
    NSCAssert(name.length > 0, @"image name");
    UIImage *i = [self new];
    i.name = name;
    return i;
}
+ (instancetype)systemImageNamed:(NSString *)name {
    return [self imageNamed:name];
}
+ (instancetype)imageWithContentsOfFile:(NSString *)name {
    return [self imageNamed:name];
}
- (instancetype)imageByPreparingThumbnailOfSize:(CGSize)size {
    return self;
}
@end
@interface UIImage (StationStub)
@property(readonly) NSArray *images;
+ (instancetype)imageWithData:(NSData *)data;
- (void)drawInRect:(CGRect)rect;
@end
typedef NSObject UIGraphicsImageRendererContext;
@interface UIGraphicsImageRenderer : NSObject
- (instancetype)initWithSize:(CGSize)size;
- (UIImage *)imageWithActions:(void (^)(UIGraphicsImageRendererContext *))actions;
@end
@implementation UIGraphicsImageRenderer
- (instancetype)initWithSize:(CGSize)size {
    return [super init];
}
- (UIImage *)imageWithActions:(void (^)(UIGraphicsImageRendererContext *))actions {
    return nil;
}
@end
