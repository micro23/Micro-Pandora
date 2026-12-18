#import <UIKit/UIKit.h>

UIColor *MPCarColor(NSNumber *rgb);
UIImage *MPStationArt(NSDictionary *station, NSDictionary *palette, CGSize size, CGFloat scale, BOOL card);
UIImage *MPControlIcon(NSString *symbol, NSDictionary *state, CGSize size, CGFloat scale, BOOL primary, BOOL active);
UIImage *MPEffectPreview(NSInteger mode, NSDictionary *state, CGSize size, CGFloat scale, BOOL selected);
void MPReleaseStationImages(void);
