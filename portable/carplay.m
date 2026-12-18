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
static CPListTemplate *pinnedTemplate;
static CPListTemplate *recentTemplate;
static NSArray<NSDictionary *> *stations = @[];
static NSDictionary *playback = @{};
static BOOL navigating;
static CPSessionConfiguration *session;
typedef NS_ENUM(NSUInteger, StationFilter) { AllStations, PinnedStations, RecentStations, StationListCount };
static NSUInteger stationOffsets[StationListCount];
extern UIImage *microPandoraCover(NSDictionary *state);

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
    if (![playback[@"connected"] boolValue]) return label(@"Sign in to Pandora", @"Set up Micro-Pandora while parked.");
    return label(@"No stations yet", @"Add a station while parked.");
}

// Several pages can use the same image. Keep weak subscribers because a
// status update can replace any of the rows during a download.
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

static BOOL setCachedStationImage(CPListItem *item, id value) {
    if (![value isKindOfClass:NSString.class] || ![value length]) return NO;
    NSURL *url = [NSURL URLWithString:value];
    if (!url.isFileURL || ![url.pathExtension isEqualToString:@"station-image"]) return NO;
    NSString *imagePath = url.URLByResolvingSymlinksInPath.path;
    // Qt's AppLocalDataLocation is Application Support on iOS. Old installs
    // used Caches. Permit only the station-art directory and SHA-256 names.
    NSString *directory = imagePath.stringByDeletingLastPathComponent;
    if (![directory.lastPathComponent isEqual:@"station-art"] ||
        ![imagePath.lastPathComponent isEqual:url.lastPathComponent]) return NO;
    NSString *hash = url.lastPathComponent.stringByDeletingPathExtension;
    NSCharacterSet *hex = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"];
    if (hash.length != 64 || [hash rangeOfCharacterFromSet:hex.invertedSet].location != NSNotFound) return NO;
    BOOL allowed = NO;
    for (NSNumber *location in @[@(NSApplicationSupportDirectory), @(NSCachesDirectory)]) {
        NSURL *root = [[NSFileManager.defaultManager URLsForDirectory:location.integerValue
                                                            inDomains:NSUserDomainMask] firstObject];
        NSString *rootPath = root.URLByResolvingSymlinksInPath.path;
        if (rootPath.length && [directory hasPrefix:[rootPath stringByAppendingString:@"/"]]) allowed = YES;
    }
    if (!allowed) return NO;
    NSNumber *bytes = nil;
    if (![url getResourceValue:&bytes forKey:NSURLFileSizeKey error:NULL] ||
        !bytes.unsignedIntegerValue || bytes.unsignedIntegerValue > 1048576) return NO;
    UIImage *source = [UIImage imageWithContentsOfFile:imagePath];
    CGSize limit = CPListItem.maximumImageSize;
    if (!source || source.images.count || source.size.width > 8192 || source.size.height > 8192 ||
        limit.width <= 0 || limit.height <= 0) return NO;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:limit];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [source drawInRect:(CGRect){CGPointZero, limit}];
    }];
    [item setImage:image];
    return YES;
}

static CPListItem *stationItem(NSDictionary *station) {
    NSString *path = station[@"path"];
    BOOL current = [path isEqualToString:playback[@"stationPath"]];
    NSString *status = [station[@"pinned"] boolValue] ? @"Pinned" : nil;
    if (current) {
        status = [playback[@"reconnecting"] boolValue] ? @"Waiting for service…"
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

static NSArray<NSDictionary *> *filteredStations(StationFilter filter) {
    if (filter == AllStations) return stations;
    NSMutableArray *matches = [NSMutableArray array];
    for (NSDictionary *row in stations) {
        if (filter == PinnedStations ? [row[@"pinned"] boolValue]
            : row[@"recent"] && [row[@"recent"] integerValue] >= 0) [matches addObject:row];
    }
    if (filter == RecentStations)
        [matches sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            return [a[@"recent"] compare:b[@"recent"]];
        }];
    return matches;
}

// Recent ranks come from successful playback on the phone. Never retarget a
// button to a different station when the library order changes.
static NSDictionary *lastStation(NSString *excluding) {
    NSDictionary *best = nil;
    for (NSDictionary *item in stations) {
        NSNumber *rank = item[@"recent"];
        if (!rank || rank.integerValue < 0 || [item[@"path"] isEqual:excluding]) continue;
        if (!best || [rank compare:best[@"recent"]] == NSOrderedAscending) best = item;
    }
    return best;
}

static void setRows(CPListTemplate *page, NSArray<CPListItem *> *rows) {
    NSUInteger limit = CPListTemplate.maximumItemCount;
    if (rows.count > limit) rows = [rows subarrayWithRange:NSMakeRange(0, limit)];
    [page updateSections:@[[[CPListSection alloc] initWithItems:rows]]];
}

static void refreshStationList(StationFilter filter) {
    if (!stationsTemplate) return;
    CPListTemplate *page = filter == AllStations ? stationsTemplate
        : filter == PinnedStations ? pinnedTemplate : recentTemplate;
    NSArray *library = filteredStations(filter);
    if (filter == AllStations) {
        NSMutableArray *links = [NSMutableArray array];
        if (stations.count && ![tabs.templates containsObject:pinnedTemplate])
            [links addObject:[[CPBarButton alloc] initWithTitle:@"Pinned" handler:^(CPBarButton *button) {
                showPage(pinnedTemplate);
            }]];
        if (stations.count && ![tabs.templates containsObject:recentTemplate])
            [links addObject:[[CPBarButton alloc] initWithTitle:@"Recent" handler:^(CPBarButton *button) {
                showPage(recentTemplate);
            }]];
        page.leadingNavigationBarButtons = links;
    }
    NSMutableArray *tools = [NSMutableArray array];
    NSMutableArray<CPListItem *> *items = [NSMutableArray array];
    // Stay within the car's row limit without discarding the tail of the library.
    NSUInteger limit = CPListTemplate.maximumItemCount;
    NSUInteger pageSize = library.count > limit && limit > 2 ? limit - 2 : MAX(1UL, limit);
    if (stationOffsets[filter] >= library.count || library.count <= limit) stationOffsets[filter] = 0;
    NSUInteger firstStation = stationOffsets[filter];
    if (firstStation) {
        dispatch_block_t previous = ^{
            stationOffsets[filter] = firstStation > pageSize ? firstStation - pageSize : 0;
            refreshStationList(filter);
        };
        if (limit > 2) [items addObject:actionItem(@"Previous stations", nil, @"chevron.up", previous)];
        else [tools addObject:[[CPBarButton alloc] initWithImage:symbol(@"chevron.up")
            handler:^(CPBarButton *button) { previous(); }]];
    }
    NSUInteger last = MIN(library.count, firstStation + pageSize);
    for (NSUInteger index = firstStation; index < last; ++index)
        [items addObject:stationItem(library[index])];
    if (last < library.count) {
        dispatch_block_t more = ^{
            stationOffsets[filter] = last;
            refreshStationList(filter);
        };
        if (limit > 2) [items addObject:actionItem(@"More stations", nil, @"chevron.down", more)];
        else [tools addObject:[[CPBarButton alloc] initWithImage:symbol(@"chevron.down")
            handler:^(CPBarButton *button) { more(); }]];
    }
    if (tools.count < 2 && [playback[@"connected"] boolValue] && ![playback[@"loading"] boolValue])
        [tools addObject:[[CPBarButton alloc] initWithImage:symbol(@"arrow.clockwise")
            handler:^(CPBarButton *button) { sendAction(@"refresh", nil); }]];
    page.trailingNavigationBarButtons = tools;
    if (!stations.count) [items addObject:emptyLibrary()];
    else if (!library.count)
        [items addObject:actionItem(filter == PinnedStations ? @"No pinned stations" : @"No recent stations",
            @"Show all stations", @"music.note.list", ^{ showPage(stationsTemplate); })];
    setRows(page, items);
}

static void refreshStations(void) {
    refreshStationList(AllStations);
    refreshStationList(PinnedStations);
    refreshStationList(RecentStations);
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
    BOOL needsLibrary = ![tabs.templates containsObject:stationsTemplate];
    playerTemplate.leadingNavigationBarButtons = needsLibrary && hasTrack
        ? @[[[CPBarButton alloc] initWithTitle:@"Stations" handler:^(CPBarButton *button) {
            showPage(stationsTemplate);
        }]] : @[];
    if (hasTrack) {
        BOOL waiting = [playback[@"reconnecting"] boolValue];
        BOOL pause = [playback[@"playing"] boolValue] || waiting;
        BOOL loved = [playback[@"loved"] boolValue];
        BOOL banned = [playback[@"thumbedDown"] boolValue];
        NSString *title = [playback[@"title"] length] ? playback[@"title"] : station;
        NSString *artist = playback[@"artist"];
        NSString *album = playback[@"album"];
        UIImage *cover = microPandoraCover(playback);
        NSMutableArray<CPButton *> *buttons = [NSMutableArray array];
        addControl(buttons, rows, pause ? @"Pause" : @"Play", pause ? @"pause.fill" : @"play.fill", @"toggle", @"canToggle");
        addControl(buttons, rows, @"Next", @"forward.end.fill", @"next", @"canSkip");
        addControl(buttons, rows, loved ? @"Undo thumbs up" : @"Thumbs up",
                   loved ? @"hand.thumbsup.fill" : @"hand.thumbsup", @"love", @"canRate");
        addControl(buttons, rows, banned ? @"Undo thumbs down" : @"Thumbs down",
                   banned ? @"hand.thumbsdown.fill" : @"hand.thumbsdown", @"ban", @"canRate");
        addControl(buttons, rows, @"Snooze", @"moon.zzz.fill", @"snooze", @"canSnooze");
        if (@available(iOS 26.4, *)) {
            NSString *context = waiting ? @"Waiting for service…" : album.length ? album : station;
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
            CPListItem *song = actionItem(title, waiting ? @"Waiting for service…" : artist, nil, ^{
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
        NSString *track = playback[@"track"];
        [rows addObject:actionItem(@"Stop playback", station, @"stop.fill", ^{ sendAction(@"stop", track); })];
    } else {
        if (@available(iOS 26.4, *)) playerTemplate.listHeader = nil;
        if (!stations.count) [rows addObject:emptyLibrary()];
        else {
            [rows addObject:actionItem(@"Choose a station", @"View all stations", @"music.note.list", ^{
                showPage(stationsTemplate);
            })];
            NSDictionary *recent = lastStation(nil);
            if (recent) {
                [rows addObject:actionItem(@"Resume station", recent[@"name"], @"play.circle.fill", ^{
                    sendAction(@"play", recent[@"path"]);
                })];
            }
            for (NSDictionary *item in stations) {
                if (rows.count >= 5) break;
                if (item != recent) [rows addObject:stationItem(item)];
            }
        }
    }
    setRows(playerTemplate, rows);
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
    CPNowPlayingTemplate *now = CPNowPlayingTemplate.sharedTemplate;
    now.albumArtistButtonEnabled = [playback[@"track"] length] > 0;
    now.upNextTitle = @"Stations";
    now.upNextButtonEnabled = stations.count > 0;
    NSString *path = playback[@"stationPath"];
    BOOL pinned = [playback[@"pinned"] boolValue];
    CPNowPlayingImageButton *pin = [[CPNowPlayingImageButton alloc] initWithImage:symbol(@"pin.fill")
        handler:^(__kindof CPNowPlayingButton *sender) { sendAction(pinned ? @"removePin" : @"addPin", path); }];
    pin.enabled = [playback[@"canPin"] boolValue];
    pin.selected = pinned;
    NSMutableArray *buttons = [@[
        trackButton(@"hand.thumbsdown.fill", @"ban", @"canRate", @"thumbedDown"),
        trackButton(@"moon.zzz.fill", @"snooze", @"canSnooze", nil),
        trackButton(@"hand.thumbsup.fill", @"love", @"canRate", @"loved"),
        pin
    ] mutableCopy];
    NSString *previous = lastStation(path)[@"path"];
    if (previous.length && [playback[@"track"] length]) {
        UIImage *image = symbol(@"arrow.uturn.backward.circle.fill");
        image.accessibilityLabel = @"Previous station";
        [buttons addObject:[[CPNowPlayingImageButton alloc] initWithImage:image
            handler:^(__kindof CPNowPlayingButton *sender) { sendAction(@"play", previous); }]];
    }
    [now updateNowPlayingButtons:buttons];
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
    // A newly cached cover should never move a driver to another page.
    if (![[stations valueForKey:@"path"] isEqual:[value valueForKey:@"path"]])
        memset(stationOffsets, 0, sizeof stationOffsets);
    else {
        if (![[stations valueForKey:@"pinned"] isEqual:[value valueForKey:@"pinned"]])
            stationOffsets[PinnedStations] = 0;
        if (![[stations valueForKey:@"recent"] isEqual:[value valueForKey:@"recent"]])
            stationOffsets[RecentStations] = 0;
    }
    stations = value;
    refreshStations();
    refreshButtons();
    if (![playback[@"track"] length]) refreshPlayer();
}

static BOOL changed(NSDictionary *previous, NSArray<NSString *> *keys) {
    for (NSString *key in keys)
        if (playback[key] != previous[key] && ![playback[key] isEqual:previous[key]]) return YES;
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
    CPTemplate *visible = interfaceController.topTemplate;
    if (tabs && visible == tabs) visible = tabs.selectedTemplate;
    if (previous[@"completedStationPicks"] && changed(previous, @[@"completedStationPicks"])
        && (visible == stationsTemplate || visible == pinnedTemplate || visible == recentTemplate))
        showPage(playerTemplate);
    BOOL stationChanged = changed(previous, @[@"connected", @"loading", @"track", @"stationPath", @"playing", @"reconnecting"]);
    if (stationChanged) refreshStations();
    if (stationChanged || changed(previous, @[@"title", @"artist", @"album", @"stationName", @"artUrl",
        @"duration", @"canToggle", @"canSkip", @"canRate", @"canSnooze", @"loved", @"thumbedDown",
        @"pinned", @"canPin", @"theme", @"frame"])) refreshPlayer();
    if (changed(previous, @[@"track", @"canRate", @"loved", @"thumbedDown", @"canSnooze",
                            @"canPin", @"pinned", @"stationPath"]))
        refreshButtons();
}

@interface MicroPandoraCarPlaySceneDelegate : UIResponder <CPTemplateApplicationSceneDelegate, CPNowPlayingTemplateObserver, CPSessionConfigurationDelegate>
@end

static CPListTemplate *makePage(NSString *title, NSString *icon) {
    CPListTemplate *page = [[CPListTemplate alloc] initWithTitle:title sections:@[]];
    page.tabTitle = title;
    page.tabImage = symbol(icon);
    return page;
}

@implementation MicroPandoraCarPlaySceneDelegate
- (void)sessionConfiguration:(CPSessionConfiguration *)configuration
    limitedUserInterfacesChanged:(CPLimitableUserInterface)limits {
    if (session != configuration || !interfaceController) return;
    memset(stationOffsets, 0, sizeof stationOffsets);
    refreshStations();
    refreshPlayer();
}

- (void)nowPlayingTemplateUpNextButtonTapped:(CPNowPlayingTemplate *)nowPlayingTemplate {
    showPage(stationsTemplate);
}

- (void)nowPlayingTemplateAlbumArtistButtonTapped:(CPNowPlayingTemplate *)nowPlayingTemplate {
    showPage(playerTemplate);
}

- (void)templateApplicationScene:(CPTemplateApplicationScene *)scene
         didConnectInterfaceController:(CPInterfaceController *)controller {
    interfaceController = controller;
    navigating = NO;
    memset(stationOffsets, 0, sizeof stationOffsets);
    session = [[CPSessionConfiguration alloc] initWithDelegate:self];
    [CPNowPlayingTemplate.sharedTemplate addObserver:self];
    playerTemplate = makePage(@"Player", @"play.circle.fill");
    stationsTemplate = makePage(@"Stations", @"music.note.list");
    pinnedTemplate = makePage(@"Pinned", @"pin.fill");
    recentTemplate = makePage(@"Recent", @"clock.arrow.circlepath");
    NSArray *pages = @[playerTemplate, stationsTemplate, pinnedTemplate, recentTemplate];
    NSUInteger count = MIN(pages.count, CPTabBarTemplate.maximumTabCount);
    tabs = count > 1 ? [[CPTabBarTemplate alloc] initWithTemplates:[pages subarrayWithRange:NSMakeRange(0, count)]] : nil;
    refreshPlayer();
    refreshStations();
    refreshButtons();
    CPTemplate *root = tabs ? (CPTemplate *)tabs : playerTemplate;
    __weak CPInterfaceController *connectedController = controller;
    // The first playback snapshot can select Stations, so wait for the tab bar.
    [controller setRootTemplate:root animated:NO completion:^(BOOL success, NSError *error) {
        if (!connectedController || connectedController != interfaceController) return;
        if (success) sendAction(@"connected", nil);
        else if (tabs) {
            // Use the same single-page hierarchy as a one-tab vehicle.
            tabs = nil;
            refreshPlayer();
            refreshStations();
            [connectedController setRootTemplate:playerTemplate animated:NO completion:^(BOOL installed, NSError *reason) {
                if (installed && connectedController && connectedController == interfaceController)
                    sendAction(@"connected", nil);
            }];
        }
    }];
}

- (void)templateApplicationScene:(CPTemplateApplicationScene *)scene
       didDisconnectInterfaceController:(CPInterfaceController *)controller {
    [CPNowPlayingTemplate.sharedTemplate removeObserver:self];
    if (interfaceController != controller) return;
    [artSession invalidateAndCancel];
    artSession = nil;
    waiting = nil;
    stationImages = nil;
    session = nil;
    interfaceController = nil;
    tabs = nil;
    playerTemplate = stationsTemplate = pinnedTemplate = recentTemplate = nil;
    [CPNowPlayingTemplate.sharedTemplate updateNowPlayingButtons:@[]];
    CPNowPlayingTemplate.sharedTemplate.upNextButtonEnabled = NO;
    CPNowPlayingTemplate.sharedTemplate.albumArtistButtonEnabled = NO;
    stations = @[];
    playback = @{};
    memset(stationOffsets, 0, sizeof stationOffsets);
    navigating = NO;
    sendAction(@"disconnected", nil);
}
@end
