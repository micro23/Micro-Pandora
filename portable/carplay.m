#import <CarPlay/CarPlay.h>
#import <UIKit/UIKit.h>
#import <string.h>

// Qt and the scene delegate run on the main thread. MediaPlayer metadata and
// remote transport commands are shared with the phone in media.m.
typedef void (*CarPlayActionHandler)(const char *, const char *);
static CarPlayActionHandler actionHandler;
static CPInterfaceController *interfaceController;
static CPTabBarTemplate *tabs;
static CPListTemplate *stationsTemplate;
static CPListTemplate *lyricsTemplate;
static CPListTemplate *visualizersTemplate;
static NSArray<NSDictionary *> *stations = @[];
static NSDictionary *playback = @{};
static NSUInteger firstStation;
static BOOL openingPlayer;

static void sendAction(NSString *action, NSString *value) {
    if (actionHandler) actionHandler(action.UTF8String, (value ?: @"").UTF8String);
}

static UIImage *symbol(NSString *name) {
    return [UIImage systemImageNamed:name];
}

static CPListItem *actionItem(NSString *title, NSString *detail, NSString *icon,
                              dispatch_block_t action) {
    CPListItem *item = [[CPListItem alloc] initWithText:title detailText:detail image:symbol(icon)];
    item.handler = ^(id<CPSelectableListItem> selected, dispatch_block_t completion) {
        action();
        completion();
    };
    return item;
}

static CPListItem *label(NSString *title, NSString *detail) {
    CPListItem *row = [[CPListItem alloc] initWithText:title detailText:detail];
    row.enabled = NO;
    return row;
}

static void showPlayer(void) {
    CPInterfaceController *controller = interfaceController;
    if (!controller || openingPlayer || controller.topTemplate == CPNowPlayingTemplate.sharedTemplate) return;
    openingPlayer = YES;
    [controller pushTemplate:CPNowPlayingTemplate.sharedTemplate animated:YES
                  completion:^(BOOL success, NSError *error) {
        if (controller == interfaceController) openingPlayer = NO;
    }];
}

// Only the current CarPlay page owns list items. Repeated status updates can
// replace those items while a download is in flight, so keep weak subscribers.
static NSCache<NSString *, UIImage *> *stationImages;
static NSMutableDictionary<NSString *, NSHashTable<CPListItem *> *> *waiting;
static NSURLSession *artSession;

static void stationImage(CPListItem *item, NSString *address) {
    if (!address.length) return;
    NSURL *url = [NSURL URLWithString:address];
    if (![url.scheme isEqualToString:@"https"] ||
        !([url.host hasSuffix:@".p-cdn.com"] || [url.host hasSuffix:@".p-cdn.us"] ||
          [url.host hasSuffix:@".pandora.com"])) return;
    if (!artSession) {
        NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
        config.HTTPMaximumConnectionsPerHost = 2;
        config.timeoutIntervalForRequest = 8;
        config.HTTPShouldSetCookies = NO;
        artSession = [NSURLSession sessionWithConfiguration:config];
        stationImages = [NSCache new];
        stationImages.countLimit = 64;
        waiting = [NSMutableDictionary dictionary];
    }
    UIImage *cached = [stationImages objectForKey:address];
    if (cached) {
        [item setImage:cached];
        return;
    }
    if (waiting[address]) {
        [waiting[address] addObject:item];
        return;
    }
    NSHashTable *rows = [NSHashTable weakObjectsHashTable];
    waiting[address] = rows;
    [rows addObject:item];
    CGSize limit = CPListItem.maximumImageSize;
    [[artSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        UIImage *source = !error && data.length && data.length <= 1048576 ? [UIImage imageWithData:data] : nil;
        UIImage *image = nil;
        if (source && !source.images.count && limit.width > 0 && limit.height > 0) {
            UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:limit];
            image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
                [source drawInRect:(CGRect){CGPointZero, limit}];
            }];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (waiting[address] != rows) return;
            [waiting removeObjectForKey:address];
            if (!image) return;
            [stationImages setObject:image forKey:address];
            for (CPListItem *row in rows) [row setImage:image];
        });
    }] resume];
}

static void refreshStations(void) {
    if (!stationsTemplate) return;
    NSMutableArray<CPListItem *> *items = [NSMutableArray array];
    NSString *track = playback[@"title"];
    NSString *artist = playback[@"artist"];
    NSString *detail = track.length ? track : @"Nothing playing";
    if (track.length && artist.length) detail = [NSString stringWithFormat:@"%@ — %@", track, artist];
    if ([playback[@"reconnecting"] boolValue]) detail = @"Waiting for service…";
    [items addObject:actionItem(@"Now Playing", detail, @"waveform", ^{ showPlayer(); })];

    // Stay within the car's row limit without discarding the tail of the library.
    NSUInteger limit = CPListTemplate.maximumItemCount;
    NSUInteger pageSize = limit > 3 && stations.count >= limit ? limit - 3 : MAX(2UL, limit) - 1;
    if (firstStation >= stations.count) firstStation = 0;
    if (firstStation) {
        [items addObject:actionItem(@"Previous stations", nil, @"chevron.up", ^{
            firstStation = firstStation > pageSize ? firstStation - pageSize : 0;
            refreshStations();
        })];
    }
    NSUInteger last = MIN(stations.count, firstStation + pageSize);
    for (NSUInteger index = firstStation; index < last; ++index) {
        NSDictionary *station = stations[index];
        NSString *path = station[@"path"];
        BOOL current = [path isEqualToString:playback[@"stationPath"]];
        NSString *status = nil;
        if (current) {
            status = [playback[@"reconnecting"] boolValue] ? @"Waiting for service…"
                : [playback[@"playing"] boolValue] ? @"Playing" : [playback[@"track"] length] ? @"Paused" : @"Stopped";
        }
        CPListItem *item = actionItem(station[@"name"], status, @"music.note.radio", ^{
            sendAction(@"play", path);
            if ([playback[@"autoHide"] boolValue]) showPlayer();
        });
        stationImage(item, station[@"thumbnail"]);
        item.playingIndicatorLocation = CPListItemPlayingIndicatorLocationTrailing;
        item.playing = current && [playback[@"playing"] boolValue];
        [items addObject:item];
    }
    if (last < stations.count) {
        [items addObject:actionItem(@"More stations", nil, @"chevron.down", ^{
            firstStation = last;
            refreshStations();
        })];
    }
    if (!stations.count) {
        [items addObject:label(@"No stations available", [playback[@"connected"] boolValue]
            ? @"Add a station on your iPhone." : @"Sign in to Pandora on your iPhone.")];
    }
    [stationsTemplate updateSections:@[[[CPListSection alloc] initWithItems:items]]];
}

static void refreshLyrics(void) {
    NSMutableArray<CPListItem *> *items = [NSMutableArray array];
    if ([playback[@"title"] length]) [items addObject:label(playback[@"title"], playback[@"artist"])];
    for (NSString *line in playback[@"lines"]) {
        if (items.count >= CPListTemplate.maximumItemCount) break;
        [items addObject:label(line, nil)];
    }
    if (![playback[@"lines"] count]) {
        NSString *message = ![playback[@"lyricsEnabled"] boolValue] ? @"Turn on lyrics on your iPhone."
            : ![playback[@"track"] length] ? @"Choose a station to start listening."
            : [playback[@"lyricState"] isEqual:@"loading"] ? @"Loading lyrics…"
            : @"Synced lyrics are unavailable for this track.";
        [items addObject:label(message, nil)];
    }
    [lyricsTemplate updateSections:@[[[CPListSection alloc] initWithItems:items]]];
}

static void refreshVisualizers(void) {
    if (!visualizersTemplate) return;
    NSMutableArray<CPListItem *> *items = [NSMutableArray array];
    for (NSString *mode in playback[@"modes"]) {
        BOOL selected = [mode isEqual:playback[@"mode"]];
        BOOL random = [mode isEqual:@"Random"];
        NSString *detail = selected ? @"Selected on iPhone" : nil;
        if (random) detail = selected
            ? [NSString stringWithFormat:@"%@ · Every 30 seconds", playback[@"effect"]]
            : @"Shuffle every 30 seconds";
        CPListItem *row = actionItem(mode, detail, selected ? @"checkmark.circle.fill"
            : random ? @"shuffle" : [mode isEqual:@"Off"] ? @"circle.slash" : @"waveform", ^{
            sendAction(@"visualizer", mode);
        });
        if (random) [items insertObject:row atIndex:0];
        else [items addObject:row];
    }
    if (items.count > CPListTemplate.maximumItemCount)
        [items removeObjectsInRange:NSMakeRange(CPListTemplate.maximumItemCount,
                                               items.count - CPListTemplate.maximumItemCount)];
    [visualizersTemplate updateSections:@[[[CPListSection alloc] initWithItems:items]]];
}

static CPNowPlayingImageButton *trackButton(NSString *icon, NSString *action,
                                            NSString *permission, NSString *selection) {
    NSString *track = playback[@"track"];
    CPNowPlayingImageButton *button = [[CPNowPlayingImageButton alloc] initWithImage:symbol(icon)
        handler:^(__kindof CPNowPlayingButton *sender) { sendAction(action, track); }];
    button.enabled = [playback[permission] boolValue];
    button.selected = selection && [playback[selection] boolValue];
    return button;
}

static void refreshButtons(void) {
    CPNowPlayingImageButton *words = [[CPNowPlayingImageButton alloc] initWithImage:symbol(@"text.alignleft")
        handler:^(__kindof CPNowPlayingButton *sender) {
            // Lyrics is already in the root tab bar. Never push the same template twice.
            CPTabBarTemplate *root = tabs;
            [interfaceController popToRootTemplateAnimated:YES completion:^(BOOL success, NSError *error) {
                if (success && root == tabs) [root selectTemplate:lyricsTemplate];
            }];
        }];
    words.enabled = [playback[@"lyricsEnabled"] boolValue] && [playback[@"lines"] count] > 0;
    [CPNowPlayingTemplate.sharedTemplate updateNowPlayingButtons:@[
        trackButton(@"hand.thumbsdown.fill", @"ban", @"canRate", @"thumbedDown"),
        trackButton(@"moon.zzz.fill", @"snooze", @"canSnooze", nil),
        trackButton(@"hand.thumbsup.fill", @"love", @"canRate", @"loved"),
        words
    ]];
}

void registerCarPlayActionHandler(CarPlayActionHandler handler) {
    actionHandler = handler;
    if (interfaceController) sendAction(@"connected", nil);
}

static id parsePayload(const char *json) {
    NSData *data = [NSData dataWithBytes:json length:strlen(json)];
    return [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
}

void updateCarPlayStations(const char *json) {
    if (!interfaceController) return;
    id value = parsePayload(json);
    if (![value isKindOfClass:NSArray.class]) return;
    stations = value;
    firstStation = 0;
    refreshStations();
}

static BOOL changed(NSDictionary *previous, NSArray<NSString *> *keys) {
    for (NSString *key in keys)
        if (![playback[key] isEqual:previous[key]]) return YES;
    return NO;
}

void updateCarPlayState(const char *json) {
    if (!interfaceController) return;
    id value = parsePayload(json);
    if (![value isKindOfClass:NSDictionary.class]) return;
    NSDictionary *previous = playback;
    playback = value;
    if (changed(previous, @[@"connected", @"track", @"title", @"artist", @"stationPath", @"playing", @"reconnecting"]))
        refreshStations();
    if (changed(previous, @[@"track", @"title", @"artist", @"lyricsEnabled", @"lyricState", @"lines"]))
        refreshLyrics();
    if (changed(previous, @[@"modes", @"mode", @"effect"])) refreshVisualizers();
    if (changed(previous, @[@"track", @"canRate", @"loved", @"thumbedDown", @"canSnooze", @"lyricsEnabled"])
        || ([previous[@"lines"] count] > 0) != ([playback[@"lines"] count] > 0))
        refreshButtons();
}

@interface MicroPandoraCarPlaySceneDelegate : UIResponder <CPTemplateApplicationSceneDelegate>
@end

@implementation MicroPandoraCarPlaySceneDelegate
- (void)templateApplicationScene:(CPTemplateApplicationScene *)scene
         didConnectInterfaceController:(CPInterfaceController *)controller {
    interfaceController = controller;
    stationsTemplate = [[CPListTemplate alloc] initWithTitle:@"Stations" sections:@[]];
    stationsTemplate.tabTitle = @"Stations";
    stationsTemplate.tabImage = symbol(@"music.note.list");
    lyricsTemplate = [[CPListTemplate alloc] initWithTitle:@"Lyrics" sections:@[]];
    lyricsTemplate.tabTitle = @"Lyrics";
    lyricsTemplate.tabImage = symbol(@"text.quote");
    NSMutableArray *pages = [NSMutableArray arrayWithObjects:stationsTemplate, lyricsTemplate, nil];
    if (CPTabBarTemplate.maximumTabCount >= 3) {
        visualizersTemplate = [[CPListTemplate alloc] initWithTitle:@"iPhone visualizer" sections:@[]];
        visualizersTemplate.tabTitle = @"Visualizers";
        visualizersTemplate.tabImage = symbol(@"waveform");
        [pages addObject:visualizersTemplate];
    }
    tabs = [[CPTabBarTemplate alloc] initWithTemplates:pages];
    [controller setRootTemplate:tabs animated:NO completion:nil];
    refreshStations();
    refreshLyrics();
    refreshVisualizers();
    refreshButtons();
    sendAction(@"connected", nil);
}

- (void)templateApplicationScene:(CPTemplateApplicationScene *)scene
       didDisconnectInterfaceController:(CPInterfaceController *)controller {
    if (interfaceController != controller) return;
    [artSession invalidateAndCancel];
    artSession = nil;
    waiting = nil;
    stationImages = nil;
    interfaceController = nil;
    tabs = nil;
    stationsTemplate = lyricsTemplate = visualizersTemplate = nil;
    stations = @[];
    playback = @{};
    firstStation = 0;
    openingPlayer = NO;
    sendAction(@"disconnected", nil);
}
@end
