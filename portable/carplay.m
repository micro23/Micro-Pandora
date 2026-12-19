#import <CarPlay/CarPlay.h>
#import <UIKit/UIKit.h>
#import <string.h>

// Qt and the scene delegate run on the main thread. MediaPlayer metadata and
// remote transport commands are shared with the phone in media.m.
typedef void (*CarPlayActionHandler)(const char *, const char *);
static CarPlayActionHandler actionHandler;
static CPInterfaceController *interfaceController;
static CPTabBarTemplate *tabs;
static CPListTemplate *playerTemplate;
static CPListTemplate *stationsTemplate;
static CPListTemplate *lyricsTemplate;
static CPListTemplate *visualizersTemplate;
static NSArray<NSDictionary *> *stations = @[];
static NSDictionary *playback = @{};
static NSUInteger firstStation;
static NSUInteger firstEffect;
static BOOL navigating;

static void sendAction(NSString *action, NSString *value) {
    if (actionHandler) actionHandler(action.UTF8String, (value ?: @"").UTF8String);
}

static UIImage *symbol(NSString *name) {
    return [UIImage systemImageNamed:name];
}

static CPListItem *actionItem(NSString *title, NSString *detail, NSString *icon,
                              dispatch_block_t action) {
    CPListItem *item = [[CPListItem alloc] initWithText:title detailText:detail image:icon ? symbol(icon) : nil];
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

// The app's Player is a first-class tab. The system Now Playing view is still
// available for playback progress and via CarPlay's mini-player.
static void showPage(CPTemplate *page) {
    CPInterfaceController *controller = interfaceController;
    if (!controller || !page || navigating || controller.topTemplate == page) return;
    navigating = YES;
    void (^finished)(BOOL, NSError *) = ^(BOOL success, NSError *error) {
        if (controller == interfaceController) navigating = NO;
    };
    void (^selectPage)(BOOL, NSError *) = ^(BOOL success, NSError *error) {
        if (controller != interfaceController) return;
        if (success && [tabs.templates containsObject:page]) [tabs selectTemplate:page];
        else if (success && controller.rootTemplate != page) {
            [controller pushTemplate:page animated:YES completion:finished];
            return;
        }
        finished(success, error);
    };
    if (controller.topTemplate != controller.rootTemplate)
        [controller popToRootTemplateAnimated:YES completion:selectPage];
    else selectPage(YES, nil);
}

static CPListItem *emptyLibrary(void) {
    if (!playback.count || [playback[@"loading"] boolValue]) return label(@"Loading stations…", nil);
    if (![playback[@"connected"] boolValue]) return label(@"Sign in to Pandora", @"Open Micro-Pandora on your iPhone.");
    return label(@"No stations yet", @"Add a station on your iPhone.");
}

// Only the current CarPlay page owns list items. Repeated status updates can
// replace those items while a download is in flight, so keep weak subscribers.
static NSCache<NSString *, UIImage *> *stationImages;
static NSCache<NSString *, UIImage *> *localStationImages;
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

static BOOL setCachedStationImage(CPListItem *item, id value) {
    if (![value isKindOfClass:NSString.class] || ![value length]) return NO;
    NSURL *url = [NSURL URLWithString:value];
    if (!url.isFileURL || ![url.pathExtension isEqualToString:@"station-image"]) return NO;
    NSURL *resolved = url.URLByResolvingSymlinksInPath;
    NSString *imagePath = resolved.path;
    if (![resolved.URLByDeletingLastPathComponent.lastPathComponent isEqualToString:@"station-art"] ||
        ![resolved.pathExtension isEqualToString:@"station-image"]) return NO;
    BOOL allowed = NO;
    for (NSNumber *directory in @[@(NSCachesDirectory), @(NSApplicationSupportDirectory)]) {
        NSURL *root = [[[NSFileManager defaultManager] URLsForDirectory:directory.unsignedIntegerValue
                                                           inDomains:NSUserDomainMask] firstObject];
        NSString *rootPath = root.URLByResolvingSymlinksInPath.path;
        if (rootPath.length && [imagePath hasPrefix:[rootPath stringByAppendingString:@"/"]]) {
            allowed = YES;
            break;
        }
    }
    if (!allowed) return NO;
    if (!localStationImages) {
        localStationImages = [NSCache new];
        localStationImages.countLimit = 64;
    }
    UIImage *cached = [localStationImages objectForKey:imagePath];
    if (cached) {
        [item setImage:cached];
        return YES;
    }
    NSNumber *bytes = nil;
    if (![resolved getResourceValue:&bytes forKey:NSURLFileSizeKey error:NULL] ||
        !bytes.unsignedIntegerValue || bytes.unsignedIntegerValue > 1048576) return NO;
    CGSize limit = CPListItem.maximumImageSize;
    if (limit.width <= 0 || limit.height <= 0) return NO;
    __weak CPListItem *row = item;
    NSCache *cache = localStationImages;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        UIImage *source = [UIImage imageWithContentsOfFile:imagePath];
        if (!source || source.images.count || source.size.width > 8192 || source.size.height > 8192) return;
        UIImage *image = [source imageByPreparingThumbnailOfSize:limit];
        if (!image) return;
        [cache setObject:image forKey:imagePath];
        dispatch_async(dispatch_get_main_queue(), ^{ [row setImage:image]; });
    });
    return YES;
}

static CPListItem *stationItem(NSDictionary *station) {
    NSString *path = station[@"path"];
    BOOL current = [path isEqualToString:playback[@"stationPath"]];
    NSString *status = nil;
    if (current) {
        status = [playback[@"reconnecting"] boolValue] ? @"Waiting for service…"
            : [playback[@"starting"] boolValue] ? @"Starting playback…"
            : [playback[@"playing"] boolValue] ? @"Playing" : [playback[@"track"] length] ? @"Paused" : @"Stopped";
    }
    NSString *icon = [station[@"pinned"] boolValue] ? @"pin.fill" : @"music.note.radio";
    CPListItem *item = actionItem(station[@"name"], status, icon, ^{
        sendAction(@"play", path);
    });
    if (!setCachedStationImage(item, station[@"cachedThumbnail"]))
        stationImage(item, station[@"thumbnail"]);
    item.playingIndicatorLocation = CPListItemPlayingIndicatorLocationTrailing;
    item.playing = current && [playback[@"playing"] boolValue];
    return item;
}

static void refreshStations(void) {
    if (!stationsTemplate) return;
    NSMutableArray<CPListItem *> *items = [NSMutableArray array];
    // Stay within the car's row limit without discarding the tail of the library.
    NSUInteger limit = CPListTemplate.maximumItemCount;
    NSUInteger pageSize = stations.count > limit && limit > 2 ? limit - 2 : MAX(1UL, limit);
    if (firstStation >= stations.count) firstStation = 0;
    if (firstStation) {
        [items addObject:actionItem(@"Previous stations", nil, @"chevron.up", ^{
            firstStation = firstStation > pageSize ? firstStation - pageSize : 0;
            refreshStations();
        })];
    }
    NSUInteger last = MIN(stations.count, firstStation + pageSize);
    for (NSUInteger index = firstStation; index < last; ++index)
        [items addObject:stationItem(stations[index])];
    if (last < stations.count) {
        [items addObject:actionItem(@"More stations", nil, @"chevron.down", ^{
            firstStation = last;
            refreshStations();
        })];
    }
    if (!stations.count) [items addObject:emptyLibrary()];
    [stationsTemplate updateSections:@[[[CPListSection alloc] initWithItems:items]]];
}

static UIImage *playerCover(void) {
    static NSString *lastURL;
    static UIImage *cover;
    NSString *source = playback[@"artUrl"];
    if (![lastURL isEqualToString:source]) {
        lastURL = source;
        NSURL *url = source.length ? [NSURL URLWithString:source] : nil;
        cover = url.isFileURL ? [UIImage imageWithContentsOfFile:url.path] : nil;
    }
    return cover ?: [UIImage imageNamed:@"assets/micro-pandora.png"] ?: symbol(@"music.note");
}

// Keep the controls reachable as rows when an older system or a smaller
// header can't present all five actions.
static void addControl(NSMutableArray<CPButton *> *buttons, NSMutableArray<CPListItem *> *rows,
                       NSString *title, NSString *icon, NSString *action, NSString *permission) {
    NSString *track = playback[@"track"];
    BOOL enabled = [playback[permission] boolValue];
    if (@available(iOS 26.4, *)) {
        if (buttons.count < CPListTemplateDetailsHeader.maximumActionButtonCount) {
            CPButton *button = [[CPButton alloc] initWithImage:symbol(icon) handler:^(CPButton *sender) {
                sendAction(action, track);
            }];
            button.title = title;
            button.enabled = enabled;
            [buttons addObject:button];
            return;
        }
    }
    CPListItem *row = actionItem(title, nil, icon, ^{ sendAction(action, track); });
    row.enabled = enabled;
    [rows addObject:row];
}

static void refreshPlayer(void) {
    if (!playerTemplate) return;
    NSMutableArray<CPListItem *> *rows = [NSMutableArray array];
    NSString *path = playback[@"stationPath"];
    NSString *station = playback[@"stationName"];
    BOOL hasTrack = [playback[@"track"] length] > 0;
    if (hasTrack) {
        BOOL waiting = [playback[@"reconnecting"] boolValue];
        BOOL starting = [playback[@"starting"] boolValue];
        BOOL pause = [playback[@"playing"] boolValue] || waiting || starting;
        BOOL loved = [playback[@"loved"] boolValue];
        BOOL banned = [playback[@"thumbedDown"] boolValue];
        NSString *title = [playback[@"title"] length] ? playback[@"title"] : station;
        NSString *artist = playback[@"artist"];
        NSString *album = playback[@"album"];
        UIImage *cover = playerCover();
        NSMutableArray<CPButton *> *buttons = [NSMutableArray array];
        addControl(buttons, rows, pause ? @"Pause" : @"Play", pause ? @"pause.fill" : @"play.fill", pause ? @"pause" : @"resume", @"canToggle");
        addControl(buttons, rows, @"Next", @"forward.end.fill", @"next", @"canSkip");
        addControl(buttons, rows, loved ? @"Undo thumbs up" : @"Thumbs up",
                   loved ? @"hand.thumbsup.fill" : @"hand.thumbsup", loved ? @"unlove" : @"love", @"canRate");
        addControl(buttons, rows, banned ? @"Undo thumbs down" : @"Thumbs down",
                   banned ? @"hand.thumbsdown.fill" : @"hand.thumbsdown", banned ? @"unban" : @"ban", @"canRate");
        addControl(buttons, rows, @"Snooze", @"moon.zzz.fill", @"snooze", @"canSnooze");
        if (@available(iOS 26.4, *)) {
            NSString *context = waiting ? @"Waiting for service…" : starting ? @"Starting playback…" : album;
            NSArray *body = context.length ? @[[[NSAttributedString alloc] initWithString:context]] : @[];
            CPListTemplateDetailsHeader *header = [[CPListTemplateDetailsHeader alloc]
                initWithThumbnail:[[CPThumbnailImage alloc] initWithImage:cover]
                title:title subtitle:artist bodyVariants:body actionButtons:buttons];
            header.adaptiveBackgroundStyle = YES;
            if (buttons.count) {
                header.playbackConfiguration = [[CPPlaybackConfiguration alloc]
                    initWithPreferredPresentation:CPPlaybackPresentationNone
                    playbackAction:pause ? CPPlaybackActionPause : CPPlaybackActionPlay
                    elapsedTime:CMTimeMakeWithSeconds([playback[@"elapsed"] doubleValue], 1000)
                    duration:CMTimeMakeWithSeconds([playback[@"duration"] doubleValue], 1000)];
            }
            playerTemplate.listHeader = header;
            [rows addObject:actionItem(@"Now Playing", station, @"waveform", ^{
                showPage(CPNowPlayingTemplate.sharedTemplate);
            })];
        } else {
            CPListItem *song = actionItem(title, waiting ? @"Waiting for service…" : starting ? @"Starting playback…" : artist, nil, ^{
                showPage(CPNowPlayingTemplate.sharedTemplate);
            });
            [song setImage:[cover imageByPreparingThumbnailOfSize:CPListItem.maximumImageSize]];
            [rows insertObject:song atIndex:0];
        }
        if ([playback[@"canPin"] boolValue]) {
            BOOL pinned = [playback[@"pinned"] boolValue];
            NSString *detail = station;
            if (@available(iOS 26.4, *)) detail = nil;
            [rows addObject:actionItem(pinned ? @"Unpin station" : @"Pin station", detail,
                                       pinned ? @"pin.slash" : @"pin", ^{ sendAction(@"pin", path); })];
        }
    } else {
        if (@available(iOS 26.4, *)) playerTemplate.listHeader = nil;
        if (!stations.count) [rows addObject:emptyLibrary()];
        else {
            [rows addObject:actionItem(@"Choose a station", @"View all stations", @"music.note.list", ^{
                showPage(stationsTemplate);
            })];
            // Offer the start of the user's own order, including pins, on a cold launch.
            for (NSUInteger i = 0; i < MIN(4UL, stations.count); i++)
                [rows addObject:stationItem(stations[i])];
        }
    }
    if (hasTrack && ![tabs.templates containsObject:stationsTemplate])
        [rows addObject:actionItem(@"Stations", nil, @"music.note.list", ^{ showPage(stationsTemplate); })];
    if (![tabs.templates containsObject:lyricsTemplate])
        [rows addObject:actionItem(@"Lyrics", nil, @"text.quote", ^{ showPage(lyricsTemplate); })];
    if (![tabs.templates containsObject:visualizersTemplate])
        [rows addObject:actionItem(@"iPhone visualizer", playback[@"mode"], @"waveform", ^{
            showPage(visualizersTemplate);
        })];
    [playerTemplate updateSections:@[[[CPListSection alloc] initWithItems:rows]]];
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
    // CarPlay is a native effect picker. Motion remains on the phone.
    NSDictionary *icons = @{@"Spectrum": @"waveform", @"Mirror": @"rectangle.split.2x1",
        @"Orbit": @"circle.dotted", @"Starling": @"bird.fill", @"Echo": @"water.waves",
        @"Nebula": @"sparkles", @"Prism": @"triangle", @"Off": @"circle.slash", @"Random": @"shuffle"};
    NSMutableArray *modes = [playback[@"modes"] mutableCopy];
    if ([modes containsObject:@"Random"]) {
        [modes removeObject:@"Random"];
        [modes insertObject:@"Random" atIndex:0];
    }
    // On displays with a short list limit, reserve one row to cycle through
    // every effect. A new shuffle choice must not move the current page.
    NSUInteger limit = MAX(1UL, CPListTemplate.maximumItemCount);
    NSUInteger size = modes.count > limit && limit > 1 ? limit - 1 : limit;
    if (firstEffect >= modes.count) firstEffect = 0;
    NSUInteger last = MIN(modes.count, firstEffect + size);
    NSMutableArray<CPListItem *> *items = [NSMutableArray array];
    for (NSUInteger i = firstEffect; i < last; i++) {
        NSString *mode = modes[i];
        BOOL selected = [mode isEqual:playback[@"mode"]];
        BOOL random = [mode isEqual:@"Random"];
        NSString *detail = selected ? @"Selected on iPhone" : nil;
        if (random) detail = selected
            ? [NSString stringWithFormat:@"%@ · Tap for next effect", playback[@"effect"]]
            : @"Shuffle every 30 seconds";
        CPListItem *row = actionItem(mode, detail, selected ? @"checkmark.circle.fill"
            : icons[mode] ?: @"waveform", ^{ sendAction(@"visualizer", mode); });
        [items addObject:row];
    }
    if (modes.count > limit && limit > 1) {
        [items addObject:actionItem(last < modes.count ? @"More effects" : @"First effects",
            playback[@"mode"], last < modes.count ? @"chevron.down" : @"chevron.up", ^{
                firstEffect = last < modes.count ? last : 0;
                refreshVisualizers();
            })];
    }
    if (!modes.count) [items addObject:label(@"Loading effects…", nil)];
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
    CPNowPlayingImageButton *library = [[CPNowPlayingImageButton alloc] initWithImage:symbol(@"music.note.list")
        handler:^(__kindof CPNowPlayingButton *sender) { showPage(stationsTemplate); }];
    CPNowPlayingImageButton *words = [[CPNowPlayingImageButton alloc] initWithImage:symbol(@"text.alignleft")
        handler:^(__kindof CPNowPlayingButton *sender) { showPage(lyricsTemplate); }];
    words.enabled = [playback[@"lyricsEnabled"] boolValue] && [playback[@"lines"] count] > 0;
    [CPNowPlayingTemplate.sharedTemplate updateNowPlayingButtons:@[
        trackButton(@"hand.thumbsdown.fill", [playback[@"thumbedDown"] boolValue] ? @"unban" : @"ban", @"canRate", @"thumbedDown"),
        trackButton(@"moon.zzz.fill", @"snooze", @"canSnooze", nil),
        trackButton(@"hand.thumbsup.fill", [playback[@"loved"] boolValue] ? @"unlove" : @"love", @"canRate", @"loved"),
        words, library
    ]];
}

void registerCarPlayActionHandler(CarPlayActionHandler handler) {
    actionHandler = handler;
    if (interfaceController.rootTemplate) sendAction(@"connected", nil);
}

static id parsePayload(const char *json) {
    NSData *data = [NSData dataWithBytes:json length:strlen(json)];
    return [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
}

void updateCarPlayStations(const char *json) {
    if (!interfaceController) return;
    id value = parsePayload(json);
    if (![value isKindOfClass:NSArray.class]) return;
    if (![[stations valueForKey:@"path"] isEqual:[value valueForKey:@"path"]]) firstStation = 0;
    stations = value;
    refreshStations();
    if (![playback[@"track"] length]) refreshPlayer();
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
    if ([playback[@"connected"] boolValue] && ![playback[@"track"] length]
        && (![previous[@"connected"] boolValue] || [previous[@"track"] length]))
        showPage(stationsTemplate);
    // The shared player only signals a completed pick when auto-hide is on.
    // A new track, a resume, or attaching CarPlay must leave Stations alone.
    if (previous[@"completedStationPicks"] && changed(previous, @[@"completedStationPicks"])
        && (interfaceController.topTemplate == stationsTemplate
            || (interfaceController.topTemplate == tabs && tabs.selectedTemplate == stationsTemplate)))
        showPage(playerTemplate);
    BOOL stationChanged = changed(previous, @[@"connected", @"loading", @"track", @"stationPath", @"playing", @"starting", @"reconnecting"]);
    if (stationChanged) refreshStations();
    if (stationChanged || changed(previous, @[@"title", @"artist", @"album", @"stationName", @"artUrl",
        @"duration", @"canToggle", @"canSkip", @"canRate", @"canSnooze", @"loved", @"thumbedDown",
        @"pinned", @"canPin", @"mode"])) refreshPlayer();
    if (changed(previous, @[@"track", @"title", @"artist", @"lyricsEnabled", @"lyricState", @"lines"]))
        refreshLyrics();
    if (changed(previous, @[@"modes", @"mode", @"effect"])) refreshVisualizers();
    if (changed(previous, @[@"track", @"canRate", @"loved", @"thumbedDown", @"canSnooze", @"lyricsEnabled"])
        || ([previous[@"lines"] count] > 0) != ([playback[@"lines"] count] > 0))
        refreshButtons();
}

@interface MicroPandoraCarPlaySceneDelegate : UIResponder <CPTemplateApplicationSceneDelegate>
@end

static CPListTemplate *makePage(NSString *title, NSString *icon) {
    CPListTemplate *page = [[CPListTemplate alloc] initWithTitle:title sections:@[]];
    page.tabTitle = title;
    page.tabImage = symbol(icon);
    return page;
}

@implementation MicroPandoraCarPlaySceneDelegate
- (void)templateApplicationScene:(CPTemplateApplicationScene *)scene
         didConnectInterfaceController:(CPInterfaceController *)controller {
    interfaceController = controller;
    navigating = NO;
    firstEffect = 0;
    playerTemplate = makePage(@"Player", @"play.circle.fill");
    stationsTemplate = makePage(@"Stations", @"music.note.list");
    lyricsTemplate = makePage(@"Lyrics", @"text.quote");
    visualizersTemplate = makePage(@"iPhone visualizer", @"waveform");
    visualizersTemplate.tabTitle = @"Visualizers";
    NSArray *pages = @[playerTemplate, stationsTemplate, lyricsTemplate, visualizersTemplate];
    NSUInteger count = MIN(pages.count, CPTabBarTemplate.maximumTabCount);
    tabs = count > 1 ? [[CPTabBarTemplate alloc] initWithTemplates:[pages subarrayWithRange:NSMakeRange(0, count)]] : nil;
    refreshPlayer();
    refreshStations();
    refreshLyrics();
    refreshVisualizers();
    refreshButtons();
    CPTemplate *root = tabs ? (CPTemplate *)tabs : playerTemplate;
    // The first playback snapshot can select Stations, so wait for the tab bar.
    [controller setRootTemplate:root animated:NO completion:^(BOOL success, NSError *error) {
        if (success && controller == interfaceController) sendAction(@"connected", nil);
    }];
}

- (void)templateApplicationScene:(CPTemplateApplicationScene *)scene
       didDisconnectInterfaceController:(CPInterfaceController *)controller {
    if (interfaceController != controller) return;
    [artSession invalidateAndCancel];
    artSession = nil;
    waiting = nil;
    stationImages = nil;
    localStationImages = nil;
    interfaceController = nil;
    tabs = nil;
    playerTemplate = stationsTemplate = lyricsTemplate = visualizersTemplate = nil;
    [CPNowPlayingTemplate.sharedTemplate updateNowPlayingButtons:@[]];
    stations = @[];
    playback = @{};
    firstStation = 0;
    navigating = NO;
    sendAction(@"disconnected", nil);
}
@end
