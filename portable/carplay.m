#import <CarPlay/CarPlay.h>
#import <UIKit/UIKit.h>
#import <string.h>
#import "carvideo.h"
#import "carstyle.h"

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
static CPListTemplate *pinEditor;
static CPListTemplate *stationOptions, *cardSizes;
static CPSearchTemplate *searchTemplate;
static BOOL phoneLayout;
static CPListTemplate *stylesTemplate;
static MPCarVideoState videoState;
static NSUInteger styleOffset;
static BOOL returnToNowPlaying;
static __weak CPListItem *styleProgress, *playerProgress;
static NSArray<NSDictionary *> *stations = @[];
static NSDictionary *playback = @{};
static BOOL navigating;
static CPSessionConfiguration *session;
typedef NS_ENUM(NSUInteger, StationFilter) { AllStations, PinnedStations, RecentStations, EditPins, StationListCount };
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

// The modern layout goes from Stations to Player and back, like the phone.
// Earlier versions keep the tab bar and the single-tab vehicle fallback.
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
    // Keep the custom player immediately behind the large cover.
    if (phoneLayout && controller.topTemplate == playerTemplate && page == CPNowPlayingTemplate.sharedTemplate)
        [controller pushTemplate:page animated:YES completion:finished];
    else if (controller.topTemplate != controller.rootTemplate)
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

static CPListItem *stationRow(NSDictionary *station, BOOL edit) {
    NSString *path = station[@"path"];
    BOOL pinned = [station[@"pinned"] boolValue];
    BOOL current = !edit && [path isEqualToString:playback[@"stationPath"]];
    NSString *status = edit ? (pinned ? @"Tap to unpin" : @"Tap to pin") : nil;
    if (current) {
        status = [playback[@"reconnecting"] boolValue] ? @"Waiting for service…"
            : [playback[@"starting"] boolValue] ? @"Starting playback…"
            : [playback[@"playing"] boolValue] ? @"Playing" : [playback[@"track"] length] ? @"Paused" : @"Stopped";
    }
    CPListItem *item = actionItem(station[@"name"], status, @"music.note.radio", ^{
        sendAction(edit ? (pinned ? @"unpinStation" : @"pinStation") : @"play", path);
    });
    item.enabled = !edit || [playback[@"canEditPins"] boolValue];
    item.userInfo = path;
    UIImage *art = MPStationArt(station, playback[@"stationPalette"], CPListItem.maximumImageSize,
                                interfaceController.carTraitCollection.displayScale, NO);
    if (art) [item setImage:art];
    else stationImage(item, station[@"thumbnail"]);
    if (pinned || edit) [item setAccessoryImage:symbol(pinned ? @"pin.fill" : @"pin")];
    item.playingIndicatorLocation = CPListItemPlayingIndicatorLocationTrailing;
    item.playing = current && [playback[@"playing"] boolValue];
    return item;
}

static CPListItem *stationItem(NSDictionary *station) { return stationRow(station, NO); }

static CPListImageRowItem *cardRow(NSArray<NSDictionary *> *rows) API_AVAILABLE(ios(26.0)) {
    NSMutableArray *cards = [NSMutableArray array];
    NSDictionary *palette = playback[@"stationPalette"];
    CGSize size = CPListImageRowItemCardElement.maximumImageSize;
    // Scale the photo itself to the car's larger landscape thumbnail
    // layout. CarPlay owns the outer safe area and number of columns.
    BOOL compact = [playback[@"cardSize"] isEqual:@"Compact"];
    if (@available(iOS 27.0, *)) {
        if (!compact)
            size = [CPThumbnailImage maximumImageSizeForAspectRatio:[playback[@"cardSize"] isEqual:@"Square"] ? 1 : 1.2];
    }
    CGFloat scale = interfaceController.carTraitCollection.displayScale;
    for (NSDictionary *station in rows) {
        NSString *name = station[@"name"];
        BOOL radio = [station[@"radio"] boolValue] && name.length > 6;
        BOOL pinned = [station[@"pinned"] boolValue];
        UIImage *cover = MPStationArt(station,palette,size,scale,YES) ?: symbol(@"music.note.radio");
        NSString *title = radio ? [name substringToIndex:name.length - 6] : name;
        CPListImageRowItemCardElement *card = nil;
        UIColor *color = MPCarColor(palette[@"card"] ?: @0x202331);
        if (@available(iOS 27.0, *)) {
            if (!compact) card = [[CPListImageRowItemCardElement alloc]
                initWithThumbnail:[[CPThumbnailImage alloc] initWithImage:cover] title:title
                subtitle:radio ? @"RADIO" : nil tintColor:color];
        }
        if (!card) card = [[CPListImageRowItemCardElement alloc]
            initWithImage:cover showsImageFullHeight:NO title:title subtitle:radio ? @"RADIO" : nil tintColor:color];
        if (@available(iOS 26.4, *)) {
            card.accessibilityLabel = pinned ? [name stringByAppendingString:@", pinned"] : name;
            if ([playback[@"track"] length] && [station[@"path"] isEqual:playback[@"stationPath"]]) {
                card.tintColor = MPCarColor(palette[@"selected"] ?: @0x344265);
                card.subtitle = [playback[@"starting"] boolValue] ? @"Starting playback…"
                    : [playback[@"playing"] boolValue] ? @"Playing" : @"Paused";
            }
        }
        [cards addObject:card];
    }
    CPListImageRowItem *row = [[CPListImageRowItem alloc] initWithText:nil cardElements:cards allowsMultipleLines:YES];
    // Keep the path associated with the displayed image across late cache
    // updates, pin changes and station reordering.
    NSArray *paths = [rows valueForKey:@"path"];
    row.listImageRowHandler = ^(CPListImageRowItem *sender, NSInteger index, dispatch_block_t done) {
        if (index >= 0 && index < paths.count) sendAction(@"play",paths[index]);
        done();
    };
    return row;
}

static NSArray<NSDictionary *> *filteredStations(StationFilter filter) {
    if (filter == AllStations || filter == EditPins) return stations;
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

static void setRows(CPListTemplate *page, NSArray *rows) {
    NSUInteger limit = CPListTemplate.maximumItemCount;
    if (rows.count > limit) rows = [rows subarrayWithRange:NSMakeRange(0, limit)];
    [page updateSections:@[[[CPListSection alloc] initWithItems:rows]]];
}

static BOOL searchAllowed(void) {
    if (@available(iOS 27.0, *))
        return searchTemplate && !(session.limitedUserInterfaces & CPLimitableUserInterfaceKeyboard);
    return NO;
}

static void libraryPlayer(CPListTemplate *page) API_AVAILABLE(ios(26.4)) {
    NSString *track = playback[@"track"];
    if (!track.length || page == pinEditor) {
        page.listHeader = nil;
        return;
    }
    BOOL pause = [playback[@"playing"] boolValue] || [playback[@"reconnecting"] boolValue] || [playback[@"starting"] boolValue];
    CPButton *toggle = [[CPButton alloc] initWithImage:symbol(pause ? @"pause.fill" : @"play.fill")
        handler:^(CPButton *button) { sendAction(@"toggle",track); }];
    toggle.title = pause ? @"Pause" : @"Play";
    toggle.enabled = [playback[@"canToggle"] boolValue];
    CPButton *open = [[CPButton alloc] initWithImage:symbol(@"waveform")
        handler:^(CPButton *button) { showPage(playerTemplate); }];
    open.title = @"Player";
    CPButton *next = [[CPButton alloc] initWithImage:symbol(@"forward.end.fill")
        handler:^(CPButton *button) { sendAction(@"next",track); }];
    next.title = @"Skip";
    next.enabled = [playback[@"canSkip"] boolValue];
    NSInteger limit = CPListTemplateDetailsHeader.maximumActionButtonCount;
    NSArray *controls = limit >= 3 ? @[toggle,next,open] : limit == 2 ? @[toggle,open] : limit == 1 ? @[open] : @[];
    CPListTemplateDetailsHeader *header = [[CPListTemplateDetailsHeader alloc]
        initWithThumbnail:[[CPThumbnailImage alloc] initWithImage:microPandoraCover(playback)]
        title:playback[@"title"] subtitle:playback[@"artist"] bodyVariants:@[] actionButtons:controls];
    header.adaptiveBackgroundStyle = YES;
    if (controls.firstObject == toggle)
        header.playbackConfiguration = [[CPPlaybackConfiguration alloc]
            initWithPreferredPresentation:CPPlaybackPresentationNone
            playbackAction:pause ? CPPlaybackActionPause : CPPlaybackActionPlay
            elapsedTime:CMTimeMakeWithSeconds([playback[@"elapsed"] doubleValue],1000)
            duration:CMTimeMakeWithSeconds([playback[@"duration"] doubleValue],1000)];
    page.listHeader = header;
}

static void refreshStationList(StationFilter filter);

static void refreshStationOptions(void) {
    if (!stationOptions) return;
    NSMutableArray *rows = [NSMutableArray array];
    if ([playback[@"canEditPins"] boolValue]) {
        [rows addObject:actionItem(@"Edit pins",nil,@"pin",^{
            refreshStationList(EditPins);
            showPage(pinEditor);
        })];
    }
    if (@available(iOS 27.0, *)) {
        NSString *selected = playback[@"cardSize"] ?: @"Wide";
        [rows addObject:actionItem(@"Card size",selected,@"square.grid.2x2",^{
            NSMutableArray *choices = [NSMutableArray array];
            for (NSString *size in @[@"Wide",@"Square",@"Compact"]) {
                NSString *mark = [size isEqual:selected] ? @"checkmark.circle.fill" : @"circle";
                [choices addObject:actionItem(size,nil,mark,^{
                    sendAction(@"cardSize",size);
                    showPage(stationsTemplate);
                })];
            }
            setRows(cardSizes,choices);
            showPage(cardSizes);
        })];
    }
    BOOL keep = [playback[@"keepCards"] boolValue];
    [rows addObject:actionItem(@"Cards during playback",keep ? @"On" : @"Off",keep ? @"checkmark.circle.fill" : @"circle",^{
        sendAction(@"keepCards",keep ? @"no" : @"yes");
        showPage(stationsTemplate);
    })];
    [rows addObject:actionItem(@"Refresh stations",[NSString stringWithFormat:@"%lu stations",(unsigned long)stations.count],
        @"arrow.clockwise",^{ sendAction(@"refresh",nil); showPage(stationsTemplate); })];
    NSDictionary *last = lastStation(nil);
    if ([playback[@"track"] length]) {
        [rows addObject:actionItem(@"Player",playback[@"title"],@"play.circle",^{ showPage(playerTemplate); })];
    } else if (last) {
        [rows addObject:actionItem(@"Resume station",last[@"name"],@"play.circle",^{
            sendAction(@"play",last[@"path"]);
            showPage(stationsTemplate);
        })];
    }
    setRows(stationOptions,rows);
}

static void refreshStationList(StationFilter filter) {
    if (!stationsTemplate) return;
    CPListTemplate *page = filter == AllStations ? stationsTemplate
        : filter == PinnedStations ? pinnedTemplate : filter == EditPins ? pinEditor : recentTemplate;
    if (!page) return;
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
    NSMutableArray *items = [NSMutableArray array];
    // Stay within the car's row limit without discarding the tail of the library.
    NSUInteger limit = CPListTemplate.maximumItemCount;
    NSUInteger columns = 1;
    if (@available(iOS 26.0, *)) {
        if (phoneLayout && filter != EditPins && (![playback[@"track"] length] || [playback[@"keepCards"] boolValue]) &&
            !(session.limitedUserInterfaces & CPLimitableUserInterfaceLists))
            columns = MAX(1UL,MIN(48UL,CPMaximumNumberOfGridImages));
    }
    // Bound artwork per page even on receivers that report no row limit.
    NSUInteger capacity = MIN(limit,48UL / columns) * columns;
    NSUInteger pageSize = library.count > capacity && limit > 2 ? MIN((limit - 2),48UL / columns)*columns
                                                                : MAX(1UL,capacity);
    if (stationOffsets[filter] >= library.count || library.count <= capacity) stationOffsets[filter] = 0;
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
    for (NSUInteger index = firstStation; index < last; index += columns) {
        if (@available(iOS 26.0, *)) {
            if (columns > 1) {
                [items addObject:cardRow([library subarrayWithRange:NSMakeRange(index, MIN(columns,last-index))])];
                continue;
            }
        }
        [items addObject:stationRow(library[index],filter == EditPins)];
    }
    if (last < library.count) {
        dispatch_block_t more = ^{
            stationOffsets[filter] = last;
            refreshStationList(filter);
        };
        if (limit > 2) [items addObject:actionItem(@"More stations", nil, @"chevron.down", more)];
        else [tools addObject:[[CPBarButton alloc] initWithImage:symbol(@"chevron.down")
            handler:^(CPBarButton *button) { more(); }]];
    }
    if (tools.count < 2 && filter == AllStations && stations.count && searchAllowed())
        [tools addObject:[[CPBarButton alloc] initWithImage:symbol(@"magnifyingglass")
            handler:^(CPBarButton *button) { if (searchAllowed()) showPage(searchTemplate); }]];
    if (tools.count < 2 && phoneLayout && filter == AllStations && stations.count) {
        UIImage *manage = symbol(@"slider.horizontal.3");
        manage.accessibilityLabel = @"Manage stations";
        [tools addObject:[[CPBarButton alloc] initWithImage:manage handler:^(CPBarButton *button) {
            refreshStationOptions();
            showPage(stationOptions);
        }]];
    } else if (tools.count < 2 && [playback[@"connected"] boolValue] && ![playback[@"loading"] boolValue])
        [tools addObject:[[CPBarButton alloc] initWithImage:symbol(@"arrow.clockwise")
            handler:^(CPBarButton *button) { sendAction(@"refresh", nil); }]];
    page.trailingNavigationBarButtons = tools;
    if (!stations.count) [items addObject:emptyLibrary()];
    else if (!library.count)
        [items addObject:actionItem(filter == PinnedStations ? @"No pinned stations" : @"No recent stations",
            @"Show all stations", @"music.note.list", ^{ showPage(stationsTemplate); })];
    if (@available(iOS 26.4, *)) {
        if (phoneLayout) libraryPlayer(page);
    }
    setRows(page,items);
}

static void refreshStations(void) {
    refreshStationList(AllStations);
    refreshStationList(PinnedStations);
    refreshStationList(RecentStations);
    if (pinEditor && interfaceController.topTemplate == pinEditor) refreshStationList(EditPins);
    if (stationOptions && interfaceController.topTemplate == stationOptions) refreshStationOptions();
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

static void refreshPlayer(void);
static void refreshStyles(void);

static BOOL hasVideoHost(void) {
    if (@available(iOS 26.4, *)) return session.supportsVideoPlayback;
    return NO;
}

NSDictionary *carVideoSource(void) {
    if (!hasVideoHost() || ![playback[@"stream"] length] || ![playback[@"track"] length]
        || [playback[@"art"][@"style"] intValue] == 3) return nil;
    return playback;
}

void carVideoChanged(MPCarVideoState state) {
    videoState = state;
    refreshPlayer();
    refreshStyles();
}

static NSString *styleName(void) {
    for (NSDictionary *item in playback[@"styles"])
        if ([item[@"id"] isEqual:playback[@"art"][@"style"]]) return item[@"name"];
    return @"Visualizer";
}

static NSString *styleDetail(void) {
    if ([playback[@"art"][@"style"] intValue] == 3) return @"Off";
    NSString *surface = hasVideoHost() ? @"Parked video" :
        [playback[@"frame"] boolValue] ? @"Cover art" : @"iPhone";
    return [NSString stringWithFormat:@"%@ · %@",styleName(),surface];
}

void carVideoProgress(NSInteger percent) {
    NSString *status = [NSString stringWithFormat:@"%ld%% · Tap to cancel",(long)percent];
    [styleProgress setDetailText:status];
    [playerProgress setDetailText:status];
}

static CPListItem *videoControl(void) {
    NSString *stream = carVideoSource()[@"stream"];
    if (!stream.length) return nil;
    if (videoState == MPVideoPlaying || videoState == MPVideoRendering)
        return actionItem(videoState == MPVideoPlaying ? @"Audio only" : @"Preparing visualizer…",
            videoState == MPVideoPlaying ? @"Return to regular playback" : @"Tap to cancel", @"speaker.wave.2", ^{
                sendAction(@"audioOnly", stream);
            });
    BOOL ready = videoState == MPVideoReady;
    CPListItem *row = actionItem(ready ? @"Play visualizer" : @"Prepare visualizer",
        videoState == MPVideoFailed ? @"Try again" : [styleName() stringByAppendingString:@" · Video while parked"],
        ready ? @"play.rectangle.fill" : @"waveform", ^{
            if ([carVideoSource()[@"stream"] isEqual:stream]) {
                sendAction(ready ? @"watch" : @"render",stream);
                if (ready && ![playback[@"playing"] boolValue]) sendAction(@"resume",playback[@"track"]);
            }
        });
    row.enabled = ![playback[@"reconnecting"] boolValue];
    if (@available(iOS 26.4, *)) {
        if (ready) row.playbackConfiguration = [[CPPlaybackConfiguration alloc]
            initWithPreferredPresentation:CPPlaybackPresentationVideo playbackAction:CPPlaybackActionPlay
            elapsedTime:CMTimeMakeWithSeconds([playback[@"elapsed"] doubleValue],1000)
            duration:CMTimeMakeWithSeconds([playback[@"duration"] doubleValue],1000)];
    }
    return row;
}

// Page using the navigation bar so even a two-row display can reach Off.
static void refreshStyles(void) {
    if (!stylesTemplate) return;
    NSMutableArray<CPListItem *> *items = [NSMutableArray array];
    CPListItem *video = videoControl();
    styleProgress = videoState == MPVideoRendering ? video : nil;
    if (video) [items addObject:video];
    NSArray *icons = @[@"waveform", @"waveform.path", @"circle.dotted", @"power", @"sparkles",
                       @"water.waves", @"cloud.fill", @"triangle", @"shuffle"];
    for (NSDictionary *style in playback[@"styles"]) {
        NSNumber *number = style[@"id"];
        if (number.unsignedIntegerValue >= icons.count) continue;
        BOOL selected = [number isEqual:playback[@"art"][@"style"]];
        [items addObject:actionItem(style[@"name"], selected ? @"Selected" : nil,
            selected ? @"checkmark.circle.fill" : icons[number.unsignedIntegerValue], ^{
                sendAction(@"style",number.stringValue);
                showPage(returnToNowPlaying ? CPNowPlayingTemplate.sharedTemplate : playerTemplate);
            })];
    }
    NSUInteger size = MAX(1UL, CPListTemplate.maximumItemCount);
    if (styleOffset >= items.count) styleOffset = 0;
    NSMutableArray *links = [NSMutableArray array];
    if (styleOffset)
        [links addObject:[[CPBarButton alloc] initWithImage:symbol(@"chevron.up") handler:^(CPBarButton *button) {
            styleOffset -= MIN(styleOffset,size);
            refreshStyles();
        }]];
    if (styleOffset + size < items.count)
        [links addObject:[[CPBarButton alloc] initWithImage:symbol(@"chevron.down") handler:^(CPBarButton *button) {
            styleOffset += size;
            refreshStyles();
        }]];
    stylesTemplate.trailingNavigationBarButtons = links;
    setRows(stylesTemplate,[items subarrayWithRange:NSMakeRange(styleOffset, MIN(size,items.count-styleOffset))]);
}

static void showStyles(void) {
    returnToNowPlaying = interfaceController.topTemplate == CPNowPlayingTemplate.sharedTemplate;
    styleOffset = 0;
    refreshStyles();
    showPage(stylesTemplate);
}

static CPGridButton *transport(NSString *title, NSString *image, NSString *action,
                               NSString *permission, BOOL active) API_AVAILABLE(ios(26.0)) {
    NSString *track = playback[@"track"];
    UIImage *icon = MPControlIcon(image,playback,CPListTemplate.maximumGridButtonImageSize,
        interfaceController.carTraitCollection.displayScale,[action isEqual:@"toggle"],active);
    icon.accessibilityLabel = title;
    CPGridButton *button = [[CPGridButton alloc] initWithTitleVariants:@[title] image:icon
        handler:^(CPGridButton *sender) { sendAction(action,track); }];
    button.enabled = [playback[permission] boolValue];
    return button;
}

// Match Phone.qml's five-button strip as a unit. A partial strip would
// hide important controls, so use the details header and rows on small cars.
static BOOL phoneTransport(BOOL pause, BOOL loved, BOOL banned) {
    if (@available(iOS 26.4, *)) {
        if (phoneLayout && CPListTemplate.maximumHeaderGridButtonCount >= 5) {
            playerTemplate.headerGridButtons = @[
                transport(@"Thumbs down",banned ? @"hand.thumbsdown.fill" : @"hand.thumbsdown",@"ban",@"canRate",banned),
                transport(@"Snooze",@"moon.zzz.fill",@"snooze",@"canSnooze",NO),
                transport(pause ? @"Pause" : @"Play",pause ? @"pause.fill" : @"play.fill",@"toggle",@"canToggle",NO),
                transport(@"Skip",@"forward.end.fill",@"next",@"canSkip",NO),
                transport(@"Thumbs up",loved ? @"hand.thumbsup.fill" : @"hand.thumbsup",@"love",@"canRate",loved)
            ];
            return YES;
        }
        playerTemplate.headerGridButtons = nil;
    }
    return NO;
}

static CPButton *playerAction(NSString *title, NSString *icon, dispatch_block_t action) API_AVAILABLE(ios(26.4)) {
    CPButton *button = [[CPButton alloc] initWithImage:symbol(icon) handler:^(CPButton *sender) { action(); }];
    button.title = title;
    return button;
}

// Use actual effect artwork as the selector. The navigation button always
// provides the full list, including Random and Off, on restricted receivers.
static CPListImageRowItem *effectPicker(void) API_AVAILABLE(ios(27.0)) {
    if (session.limitedUserInterfaces & CPLimitableUserInterfaceLists || CPMaximumNumberOfGridImages < 2)
        return nil;
    NSMutableArray *cards = [NSMutableArray array], *ids = [NSMutableArray array];
    CGSize size = [CPThumbnailImage maximumImageSizeForAspectRatio:1.72];
    for (NSDictionary *style in playback[@"styles"]) {
        NSNumber *number = style[@"id"];
        if (!number || number.unsignedIntegerValue > 8 || number.integerValue == 3) continue;
        BOOL selected = [number isEqual:playback[@"art"][@"style"]];
        UIImage *image = MPEffectPreview(number.integerValue,playback,size,
            interfaceController.carTraitCollection.displayScale,selected);
        CPListImageRowItemCardElement *card = [[CPListImageRowItemCardElement alloc]
            initWithThumbnail:[[CPThumbnailImage alloc] initWithImage:image] title:style[@"name"]
            subtitle:nil tintColor:MPCarColor(playback[@"stationPalette"][selected ? @"selected" : @"card"] ?: @0x202331)];
        card.accessibilityLabel = selected ? [style[@"name"] stringByAppendingString:@", selected"] : style[@"name"];
        [cards addObject:card];
        [ids addObject:number.stringValue];
        if (cards.count >= CPMaximumNumberOfGridImages) break;
    }
    if (!cards.count) return nil;
    CPListImageRowItem *row = [[CPListImageRowItem alloc] initWithText:nil cardElements:cards allowsMultipleLines:YES];
    row.listImageRowHandler = ^(CPListImageRowItem *sender, NSInteger index, dispatch_block_t done) {
        if (index >= 0 && index < ids.count && ![ids[index] isEqual:[playback[@"art"][@"style"] stringValue]])
            sendAction(@"style",ids[index]);
        done();
    };
    return row;
}

static void refreshPlayer(void) {
    if (!playerTemplate) return;
    NSMutableArray *rows = [NSMutableArray array];
    NSString *path = playback[@"stationPath"];
    NSString *station = playback[@"stationName"];
    BOOL hasTrack = [playback[@"track"] length] > 0;
    BOOL needsLibrary = !phoneLayout && ![tabs.templates containsObject:stationsTemplate];
    playerTemplate.leadingNavigationBarButtons = needsLibrary && hasTrack
        ? @[[[CPBarButton alloc] initWithTitle:@"Stations" handler:^(CPBarButton *button) {
            showPage(stationsTemplate);
        }]] : @[];
    NSMutableArray *links = [NSMutableArray array];
    if (hasTrack) {
        NSDictionary *previous = lastStation(path);
        if (previous) {
            UIImage *back = symbol(@"arrow.uturn.backward.circle.fill");
            back.accessibilityLabel = [@"Previous station, " stringByAppendingString:previous[@"name"]];
            [links addObject:[[CPBarButton alloc] initWithImage:back handler:^(CPBarButton *button) {
                sendAction(@"play",previous[@"path"]);
            }]];
        }
        if ([playback[@"styles"] count])
            [links addObject:[[CPBarButton alloc] initWithTitle:styleName() handler:^(CPBarButton *button) {
                showStyles();
            }]];
        BOOL waiting = [playback[@"reconnecting"] boolValue];
        BOOL starting = [playback[@"starting"] boolValue];
        BOOL pause = [playback[@"playing"] boolValue] || waiting || starting;
        BOOL loved = [playback[@"loved"] boolValue];
        BOOL banned = [playback[@"thumbedDown"] boolValue];
        NSString *title = [playback[@"title"] length] ? playback[@"title"] : station;
        NSString *artist = playback[@"artist"];
        NSString *album = playback[@"album"];
        UIImage *cover = microPandoraCover(playback);
        NSMutableArray<CPButton *> *buttons = [NSMutableArray array];
        BOOL strip = phoneTransport(pause,loved,banned);
        if (!strip) {
            addControl(buttons, rows, pause ? @"Pause" : @"Play", pause ? @"pause.fill" : @"play.fill", @"toggle", @"canToggle");
            addControl(buttons, rows, @"Next", @"forward.end.fill", @"next", @"canSkip");
            addControl(buttons, rows, loved ? @"Undo thumbs up" : @"Thumbs up",
                       loved ? @"hand.thumbsup.fill" : @"hand.thumbsup", @"love", @"canRate");
            addControl(buttons, rows, banned ? @"Undo thumbs down" : @"Thumbs down",
                       banned ? @"hand.thumbsdown.fill" : @"hand.thumbsdown", @"ban", @"canRate");
            addControl(buttons, rows, @"Snooze", @"moon.zzz.fill", @"snooze", @"canSnooze");
        }
        CPListItem *song = nil;
        BOOL shortcuts = NO;
        NSString *track = playback[@"track"];
        BOOL pinned = [playback[@"pinned"] boolValue];
        BOOL canPin = [playback[@"canPin"] boolValue];
        if (@available(iOS 26.4, *)) {
            // On the 2x standard display, CarPlay puts actions on a line
            // of their own and clips their titles. Reserve the entire first
            // screen for the five transport controls on these receivers.
            CGFloat scale = interfaceController.carTraitCollection.displayScale;
            BOOL compact = strip && scale > 0 && scale <= 2;
            shortcuts = strip && !compact && CPListTemplateDetailsHeader.maximumActionButtonCount >= (canPin ? 3 : 2);
            if (compact) {
                UIImage *expand = symbol(@"arrow.up.left.and.arrow.down.right");
                expand.accessibilityLabel = @"Large Art";
                playerTemplate.leadingNavigationBarButtons = @[[[CPBarButton alloc] initWithImage:expand
                    handler:^(CPBarButton *button) { showPage(CPNowPlayingTemplate.sharedTemplate); }]];
            }
            if (shortcuts) {
                [buttons addObject:playerAction(@"Large Art",@"arrow.up.left.and.arrow.down.right",^{
                    showPage(CPNowPlayingTemplate.sharedTemplate);
                })];
                if (canPin) [buttons addObject:playerAction(pinned ? @"Unpin" : @"Pin",pinned ? @"pin.slash" : @"pin",^{
                    sendAction(pinned ? @"removePin" : @"addPin",path);
                })];
                [buttons addObject:playerAction(@"Stop",@"stop.fill",^{ sendAction(@"stop",track); })];
            }
            NSString *context = waiting ? @"Waiting for service…" : starting ? @"Starting playback…" : album.length && station.length
                ? [NSString stringWithFormat:@"%@ · %@",album,station] : album.length ? album : station;
            NSArray *body = context.length ? @[[[NSAttributedString alloc] initWithString:context]] : @[];
            CPListTemplateDetailsHeader *header = [[CPListTemplateDetailsHeader alloc]
                initWithThumbnail:[[CPThumbnailImage alloc] initWithImage:cover]
                title:title subtitle:artist bodyVariants:body actionButtons:buttons];
            header.adaptiveBackgroundStyle = YES;
            if (buttons.count && !shortcuts) {
                header.playbackConfiguration = [[CPPlaybackConfiguration alloc]
                    initWithPreferredPresentation:CPPlaybackPresentationNone
                    playbackAction:pause ? CPPlaybackActionPause : CPPlaybackActionPlay
                    elapsedTime:CMTimeMakeWithSeconds([playback[@"elapsed"] doubleValue], 1000)
                    duration:CMTimeMakeWithSeconds([playback[@"duration"] doubleValue], 1000)];
            }
            playerTemplate.listHeader = header;
            if (!shortcuts && !compact) {
                song = actionItem(@"Now Playing", station, @"waveform", ^{
                    showPage(CPNowPlayingTemplate.sharedTemplate);
                });
                [rows addObject:song];
            }
        } else {
            song = actionItem(title, waiting ? @"Waiting for service…" : starting ? @"Starting playback…" : artist, nil, ^{
                showPage(CPNowPlayingTemplate.sharedTemplate);
            });
            [song setImage:[cover imageByPreparingThumbnailOfSize:CPListItem.maximumImageSize]];
            [rows insertObject:song atIndex:0];
        }
        CPListItem *video = videoControl();
        playerProgress = videoState == MPVideoRendering ? video : nil;
        if (video) [rows insertObject:video atIndex:0];
        if (video && strip) song = video;
        else if ([playback[@"styles"] count]) {
            CPListItem *choose = actionItem(@"Visualizer",styleDetail(),@"waveform.path",^{ showStyles(); });
            [rows addObject:choose];
            if (!song) song = choose;
        }
        // Let CarPlay animate the system's playback indicator on the audio
        // display. The custom video surface is available only on eligible cars.
        song.playingIndicatorLocation = CPListItemPlayingIndicatorLocationTrailing;
        song.playing = [playback[@"playing"] boolValue];
        if (!shortcuts) {
            if (canPin) {
                NSString *detail = station;
                if (@available(iOS 26.4, *)) detail = nil;
                [rows addObject:actionItem(pinned ? @"Unpin station" : @"Pin station", detail,
                                           pinned ? @"pin.slash" : @"pin", ^{ sendAction(@"pin", path); })];
            }
            [rows addObject:actionItem(@"Stop playback", station, @"stop.fill", ^{ sendAction(@"stop", track); })];
        }
        if (@available(iOS 27.0, *)) {
            if (strip && rows.count < CPListTemplate.maximumItemCount) {
                CPListImageRowItem *picker = effectPicker();
                if (picker) [rows addObject:picker];
            }
        }
    } else {
        if (@available(iOS 26.4, *)) {
            playerTemplate.listHeader = nil;
            playerTemplate.headerGridButtons = nil;
        }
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
    playerTemplate.trailingNavigationBarButtons = links;
    setRows(playerTemplate, rows);
}

static CPNowPlayingImageButton *trackButton(NSString *icon, NSString *action,
                                            NSString *permission, NSString *selection) {
    NSString *track = playback[@"track"];
    UIImage *image = symbol(icon);
    image.accessibilityLabel = @{@"ban":@"Thumbs down", @"love":@"Thumbs up", @"snooze":@"Snooze song"}[action];
    CPNowPlayingImageButton *button = [[CPNowPlayingImageButton alloc] initWithImage:image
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
    UIImage *pinImage = symbol(@"pin.fill");
    pinImage.accessibilityLabel = pinned ? @"Unpin station" : @"Pin station";
    CPNowPlayingImageButton *pin = [[CPNowPlayingImageButton alloc] initWithImage:pinImage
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
    if ([playback[@"styles"] count] && [playback[@"track"] length]) {
        UIImage *image = symbol(@"waveform.path");
        image.accessibilityLabel = @"Visualizer";
        [buttons addObject:[[CPNowPlayingImageButton alloc] initWithImage:image
            handler:^(__kindof CPNowPlayingButton *sender) { showStyles(); }]];
    } else if (previous.length && [playback[@"track"] length]) {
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
    refreshPlayer();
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
    if (videoState != MPVideoIdle && (changed(previous, @[@"track", @"stream", @"theme", @"artUrl"])
        || ![previous[@"art"][@"style"] isEqual:playback[@"art"][@"style"]])) {
        sendAction(@"audioOnly",previous[@"stream"]);
        videoState = MPVideoIdle;
    }
    if ([playback[@"connected"] boolValue] && ![playback[@"track"] length]
        && (![previous[@"connected"] boolValue] || [previous[@"track"] length]))
        showPage(stationsTemplate);
    // The shared player only signals a completed pick when auto-hide is on.
    // A new track, a resume, or attaching CarPlay must leave Stations alone.
    CPTemplate *visible = interfaceController.topTemplate;
    if (tabs && visible == tabs) visible = tabs.selectedTemplate;
    BOOL stationChanged = changed(previous, @[@"connected", @"loading", @"track", @"stationPath", @"playing", @"starting", @"reconnecting"]);
    if (changed(previous, @[@"cardSize", @"keepCards"])) memset(stationOffsets,0,sizeof stationOffsets);
    if (stationChanged || changed(previous, @[@"stationPalette", @"canEditPins", @"cardSize", @"keepCards", @"artUrl", @"art", @"frame",
        @"title", @"artist", @"duration", @"canSkip", @"canToggle"])) refreshStations();
    if (stationChanged || changed(previous, @[@"title", @"artist", @"album", @"stationName", @"artUrl",
        @"duration", @"canToggle", @"canSkip", @"canRate", @"canSnooze", @"loved", @"thumbedDown",
        @"pinned", @"canPin", @"theme", @"frame", @"art", @"styles", @"stream"])) {
        refreshPlayer();
        refreshStyles();
    }
    if (changed(previous, @[@"track", @"canRate", @"loved", @"thumbedDown", @"canSnooze",
                            @"canPin", @"pinned", @"stationPath", @"styles"]))
        refreshButtons();
    // When reconnecting mid-song, push a complete header. Some receivers
    // ignore a grid attached during the page transition.
    if ((phoneLayout && !previous.count && [playback[@"track"] length]) ||
        (previous[@"completedStationPicks"] && changed(previous, @[@"completedStationPicks"])
        && (visible == stationsTemplate || visible == pinnedTemplate || visible == recentTemplate || visible == searchTemplate)))
        showPage(playerTemplate);
}

@interface MicroPandoraCarPlaySceneDelegate : UIResponder <CPTemplateApplicationSceneDelegate, CPNowPlayingTemplateObserver, CPSessionConfigurationDelegate, CPSearchTemplateDelegate>
@end

static CPListTemplate *makePage(NSString *title, NSString *icon) {
    CPListTemplate *page = [[CPListTemplate alloc] initWithTitle:title sections:@[]];
    page.tabTitle = title;
    page.tabImage = symbol(icon);
    return page;
}

@implementation MicroPandoraCarPlaySceneDelegate
- (void)searchTemplate:(CPSearchTemplate *)page updatedSearchText:(NSString *)query
      completionHandler:(void (^)(NSArray<CPListItem *> *))done {
    if (page != searchTemplate || !searchAllowed()) { done(@[]); return; }
    // Api.filterStations matches all terms in any order, ignoring accents.
    NSArray *terms = [query componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSMutableArray *result = [NSMutableArray array];
    for (NSDictionary *station in stations) {
        if (result.count >= CPListTemplate.maximumItemCount) break;
        BOOL match = YES;
        for (NSString *term in terms) {
            if (term.length && [station[@"name"] rangeOfString:term
                options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch].location == NSNotFound) {
                match = NO;
                break;
            }
        }
        if (match) {
            CPListItem *row = stationItem(station);
            row.handler = nil; // Selection is delivered to the search delegate.
            [result addObject:row];
        }
    }
    done(result);
}

- (void)searchTemplate:(CPSearchTemplate *)page selectedResult:(CPListItem *)row
      completionHandler:(dispatch_block_t)done {
    if (page == searchTemplate && searchAllowed() && [[stations valueForKey:@"path"] containsObject:row.userInfo]) {
        sendAction(@"play",row.userInfo);
        showPage(stationsTemplate);
    }
    done();
}

- (void)sessionConfiguration:(CPSessionConfiguration *)configuration
    limitedUserInterfacesChanged:(CPLimitableUserInterface)limits {
    if (session != configuration || !interfaceController) return;
    if ((limits & CPLimitableUserInterfaceKeyboard) && searchTemplate && interfaceController.topTemplate == searchTemplate)
        showPage(stationsTemplate);
    memset(stationOffsets, 0, sizeof stationOffsets);
    refreshStations();
    refreshPlayer();
    styleOffset = 0;
    refreshStyles();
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
    stylesTemplate = makePage(@"Visualizer", @"waveform");
    stationsTemplate = makePage(@"Stations", @"music.note.list");
    pinnedTemplate = makePage(@"Pinned", @"pin.fill");
    recentTemplate = makePage(@"Recent", @"clock.arrow.circlepath");
    if (@available(iOS 26.0, *)) {
        phoneLayout = CPMaximumNumberOfGridImages > 0;
        if (phoneLayout) {
            pinEditor = makePage(@"Edit pins", @"pin");
            stationOptions = makePage(@"Manage stations", @"slider.horizontal.3");
            cardSizes = makePage(@"Card size", @"square.grid.2x2");
        }
    }
    if (@available(iOS 27.0, *)) {
        searchTemplate = [CPSearchTemplate new];
        searchTemplate.delegate = self;
    }
    NSArray *pages = @[playerTemplate, stationsTemplate, pinnedTemplate, recentTemplate];
    NSUInteger count = MIN(pages.count, CPTabBarTemplate.maximumTabCount);
    tabs = !phoneLayout && count > 1 ? [[CPTabBarTemplate alloc] initWithTemplates:[pages subarrayWithRange:NSMakeRange(0, count)]] : nil;
    refreshPlayer();
    refreshStations();
    refreshButtons();
    CPTemplate *root = phoneLayout ? stationsTemplate : tabs ? (CPTemplate *)tabs : playerTemplate;
    __weak CPInterfaceController *connectedController = controller;
    // The first playback snapshot can select Stations, so wait for the tab bar.
    [controller setRootTemplate:root animated:NO completion:^(BOOL success, NSError *error) {
        if (!connectedController || connectedController != interfaceController) return;
        if (success) sendAction(@"connected", nil);
        else if (tabs || phoneLayout) {
            // Use the same single-page hierarchy as a one-tab vehicle.
            tabs = nil;
            phoneLayout = NO;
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
    if (interfaceController != controller) return;
    [CPNowPlayingTemplate.sharedTemplate removeObserver:self];
    [artSession invalidateAndCancel];
    artSession = nil;
    waiting = nil;
    stationImages = nil;
    MPReleaseStationImages();
    phoneLayout = NO;
    searchTemplate.delegate = nil;
    searchTemplate = nil;
    pinEditor = stationOptions = cardSizes = nil;
    session = nil;
    interfaceController = nil;
    tabs = nil;
    playerTemplate = stationsTemplate = pinnedTemplate = recentTemplate = stylesTemplate = nil;
    videoState = MPVideoIdle;
    styleOffset = 0;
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
