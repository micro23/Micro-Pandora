#import "carplay.m"
UIColor *MPCarColor(NSNumber *rgb) { return rgb; }
UIImage *MPStationArt(NSDictionary *station, NSDictionary *palette, CGSize size, CGFloat scale, BOOL card) {
    return card ? [UIImage imageNamed:station[@"name"]] : nil;
}
UIImage *MPControlIcon(NSString *symbol, NSDictionary *state, CGSize size, CGFloat scale, BOOL primary, BOOL active) {
    return [UIImage imageNamed:symbol];
}
UIImage *MPEffectPreview(NSInteger mode, NSDictionary *state, CGSize size, CGFloat scale, BOOL selected) {
    return [UIImage imageNamed:[@(mode) stringValue]];
}
void MPReleaseStationImages(void) {}
static BOOL albumArtworkPolicy;
void setCarPlayArtworkPolicy(BOOL active) { albumArtworkPolicy = active; }

UIImage *microPandoraCover(NSDictionary *state) {
    NSCAssert(![state[@"frame"] boolValue], @"regular CarPlay surfaces must show static album art");
    // Match media.m, which renders a placeholder until album art is ready.
    return [UIImage imageNamed:[NSURL URLWithString:state[@"artUrl"]].path ?: @"fallback"];
}
static NSString *lastAction, *lastValue;
static void feedback(const char *a, const char *v) {
    lastAction = @(a);
    lastValue = @(v);
}
static CPListItem *find(CPListTemplate *page, NSString *title) {
    for (CPListItem *row in page.rows)
        if ([row.text isEqual:title])
            return row;
    return nil;
}
static void tap(CPListItem *item) {
    NSCAssert(item.enabled && item.handler, @"unavailable row");
    __block int count = 0;
    item.handler(item, ^{
        ++count;
    });
    NSCAssert(count == 1, @"completion not called exactly once");
}
static void tapButton(CPButton *button) {
    NSCAssert(button.enabled && button.handler, @"button disabled");
    button.handler(button);
}
static void tapBar(CPBarButton *button) {
    NSCAssert(button.enabled && button.handler, @"bar button disabled");
    button.handler(button);
}
static CPTemplate *visiblePage(void) {
    return tabs && interfaceController.topTemplate == tabs ? tabs.selectedTemplate : interfaceController.topTemplate;
}
static void openLibrary(CPListTemplate *page) {
    showPage(stationsTemplate);
    if ([tabs.templates containsObject:page]) [tabs selectTemplate:page];
    else {
        for (CPBarButton *link in stationsTemplate.leadingNavigationBarButtons) {
            if ([link.title isEqual:page.tabTitle]) {
                tapBar(link);
                break;
            }
        }
    }
    NSCAssert(visiblePage() == page, @"missing station collection");
}
static void test(void) {
    MicroPandoraCarPlaySceneDelegate *delegate = [MicroPandoraCarPlaySceneDelegate new];
    CPInterfaceController *controller = [CPInterfaceController new];
    [delegate templateApplicationScene:nil didConnectInterfaceController:controller];
    NSCAssert(controller.rootTemplate, @"cold start missing root");
    if (rejectTabs)
        NSCAssert(!tabs && controller.rootTemplate == playerTemplate, @"fallback root");
    registerCarPlayActionHandler(feedback);
    NSCAssert([lastAction isEqual:@"connected"] && albumArtworkPolicy, @"cold start with static album artwork");
    NSCAssert(find(playerTemplate, @"Loading stations…"), @"initial view");
    updateCarPlayState("{\"connected\":false,\"loading\":false,\"track\":\"\"}");
    NSCAssert(find(playerTemplate, @"Sign in to Pandora"), @"signed out view");
    NSMutableArray *library = [NSMutableArray array];
    for (int i = 0; i < 35; i++)
        [library addObject:@{
            @"name" : [NSString stringWithFormat:@"Station %d", i],
            @"path" : [NSString stringWithFormat:@"ST:%d", i],
            @"pinned" : @(i == 0),
            @"recent" : @(i >= 32 ? 34 - i : -1)
        }];
    NSData *json = [NSJSONSerialization dataWithJSONObject:library options:0 error:NULL];
    updateCarPlayStations([[[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] UTF8String]);
    updateCarPlayState("{\"connected\":true,\"loading\":false,\"track\":\"\",\"completedStationPicks\":0}");
    tap(find(playerTemplate, @"Resume station"));
    NSCAssert([lastAction isEqual:@"play"] && [lastValue isEqual:@"ST:34"], @"last station");
    tap(find(playerTemplate, @"Choose a station"));
    NSCAssert(tabs ? tabs.selectedTemplate == stationsTemplate : controller.topTemplate == stationsTemplate,
              @"library navigation");
    NSArray *titles = @[@"Player", @"Stations", @"Pinned", @"Recent"];
    if (tabs) NSCAssert([[tabs.templates valueForKey:@"tabTitle"]
        isEqual:[titles subarrayWithRange:NSMakeRange(0, tabLimit)]], @"audio tabs");
    NSCAssert(stationsTemplate.leadingNavigationBarButtons.count == (tabs ? 4 - tabLimit : 2),
              @"show only missing tabs as links");
    openLibrary(pinnedTemplate);
    NSCAssert(pinnedTemplate.rows.count == 1 && find(pinnedTemplate, @"Station 0"), @"pins");
    tap(find(pinnedTemplate, @"Station 0"));
    NSCAssert([lastAction isEqual:@"play"] && [lastValue isEqual:@"ST:0"], @"play a pin");
    openLibrary(recentTemplate);
    NSCAssert(recentTemplate.rows.count == 3 &&
                  [recentTemplate.rows.firstObject.text isEqual:@"Station 34"],
              @"recents order");
    tap(find(recentTemplate, @"Station 33"));
    NSCAssert([lastAction isEqual:@"play"] && [lastValue isEqual:@"ST:33"], @"play a recent");
    showPage(stationsTemplate);
    tapBar(stationsTemplate.trailingNavigationBarButtons[0]);
    NSCAssert([lastAction isEqual:@"refresh"], @"refresh");
    NSMutableSet *seen = [NSMutableSet set];
    for (int page = 0; page < 40; page++) {
        for (CPListItem *r in stationsTemplate.rows)
            if ([r.text hasPrefix:@"Station "])
                [seen addObject:r.text];
        CPListItem *more = find(stationsTemplate, @"More stations");
        if (!more)
            break;
        tap(more);
        updateCarPlayStations([[[NSString alloc] initWithData:json
                                                     encoding:NSUTF8StringEncoding] UTF8String]);
    }
    NSCAssert(seen.count == 35, @"library page dropped stations");
    tap(find(stationsTemplate, @"Previous stations"));
    tap(find(stationsTemplate, @"More stations"));
    tap(find(stationsTemplate, @"Station 34"));
    NSCAssert([lastAction isEqual:@"play"] && [lastValue isEqual:@"ST:34"], @"station action");
    NSCAssert(tabs ? tabs.selectedTemplate == stationsTemplate : controller.topTemplate == stationsTemplate,
              @"keep stations until audio starts");
    updateCarPlayState("{\"connected\":true,\"loading\":false,\"track\":\"\",\"completedStationPicks\":0}");
    NSCAssert(tabs ? tabs.selectedTemplate == stationsTemplate : controller.topTemplate == stationsTemplate,
              @"no forced hide");
    updateCarPlayState("{\"connected\":true,\"loading\":false,\"track\":\"\",\"completedStationPicks\":1}");
    NSCAssert(tabs ? tabs.selectedTemplate == playerTemplate : controller.topTemplate == playerTemplate,
              @"return to player");
    updateCarPlayState("{\"connected\":true,\"track\":\"T\",\"artUrl\":\"file:///"
                       "test.png\",\"stationPath\":\"ST:34\",\"stationName\":\"Station "
                       "34\",\"title\":\"Song\",\"artist\":\"Artist\",\"album\":\"Record\",\"duration\":30,"
                       "\"frame\":true,\"elapsed\":4,\"playing\":true,\"canSkip\":true,\"canToggle\":true,\"canRate\":true,"
                       "\"canPin\":true,\"canSnooze\":true,\"completedStationPicks\":1}");
    if (legacy) {
        NSCAssert(find(playerTemplate, @"Song") && !playerTemplate.listHeader, @"song row");
    } else {
        NSCAssert(playerTemplate.listHeader.adaptiveBackgroundStyle &&
                      [playerTemplate.listHeader.thumbnail.image.name isEqual:@"/test.png"],
                  @"header");
        NSCAssert(playerTemplate.listHeader.buttons.count == MIN(5UL, buttonLimit), @"button count");
    }
    NSArray *names = @[ @"Thumbs down", @"Snooze", @"Pause", @"Skip forward", @"Thumbs up" ],
            *actions = @[ @"ban", @"snooze", @"toggle", @"next", @"love" ];
    for (int i = 0; i < 5; i++) {
        if (i < buttonLimit)
            tapButton(playerTemplate.listHeader.buttons[i]);
        else
            tap(find(playerTemplate, names[i]));
        NSCAssert([lastAction isEqual:actions[i]] && [lastValue isEqual:@"T"], @"wrong action");
    }
    tap(find(playerTemplate, @"Pin station"));
    NSCAssert([lastAction isEqual:@"pin"] && [lastValue isEqual:@"ST:34"], @"station pin");
    tap(find(playerTemplate, legacy ? @"Song" : @"Now Playing"));
    NSCAssert(controller.topTemplate == CPNowPlayingTemplate.sharedTemplate, @"system player");
    tapButton(CPNowPlayingTemplate.sharedTemplate.buttons[3]);
    NSCAssert([lastAction isEqual:@"addPin"] && [lastValue isEqual:@"ST:34"], @"Now Playing pin");
    [delegate nowPlayingTemplateAlbumArtistButtonTapped:CPNowPlayingTemplate.sharedTemplate];
    NSCAssert(tabs ? tabs.selectedTemplate == playerTemplate : controller.topTemplate == playerTemplate,
              @"details");
    tap(find(playerTemplate, @"Stop playback"));
    NSCAssert([lastAction isEqual:@"stop"] && [lastValue isEqual:@"T"], @"stop");
    showPage(CPNowPlayingTemplate.sharedTemplate);
    NSCAssert(CPNowPlayingTemplate.sharedTemplate.buttons.count == 4 &&
              !playerTemplate.trailingNavigationBarButtons.count,
              @"no Previous button on Pandora radio; station chooser is separate");
    NSCAssert(CPNowPlayingTemplate.sharedTemplate.upNextButtonEnabled &&
                  [CPNowPlayingTemplate.sharedTemplate.upNextTitle isEqual:@"Stations"],
              @"station chooser");
    [delegate nowPlayingTemplateUpNextButtonTapped:CPNowPlayingTemplate.sharedTemplate];
    NSCAssert(tabs ? tabs.selectedTemplate == stationsTemplate : controller.topTemplate == stationsTemplate,
              @"system to stations");
    updateCarPlayState("{\"connected\":true,\"track\":\"T\",\"stream\":\"stream1\",\"playing\":true,"
                       "\"completedStationPicks\":1,\"stationPath\":\"ST:34\",\"art\":{\"style\":0},"
                       "\"styles\":[{\"id\":0,\"name\":\"Spectrum\"},{\"id\":7,\"name\":\"Prism\"},{\"id\":3,\"name\":\"Off\"}]}");
    NSCAssert(!carVideoSource() && !find(playerTemplate,@"Prepare visualizer"), @"video unavailable");
    NSCAssert(CPNowPlayingTemplate.sharedTemplate.buttons.count == 5, @"five buttons");
    showPage(CPNowPlayingTemplate.sharedTemplate);
    tapButton(CPNowPlayingTemplate.sharedTemplate.buttons[4]);
    NSCAssert(visiblePage() == stylesTemplate, @"style picker");
    tap(find(stylesTemplate,@"Prism"));
    NSCAssert([lastAction isEqual:@"style"] && [lastValue isEqual:@"7"], @"style selection");
    NSCAssert(visiblePage() == CPNowPlayingTemplate.sharedTemplate, @"return to Now Playing");
    showPage(playerTemplate);
    tapBar(playerTemplate.trailingNavigationBarButtons.firstObject);
    NSCAssert(visiblePage() == stylesTemplate, @"visualizer remains in the player toolbar");
    showPage(playerTemplate);
    if (!legacy) {
        session.supportsVideoPlayback = YES;
        refreshPlayer();
        tap(find(playerTemplate,@"Prepare visualizer"));
        NSCAssert([lastAction isEqual:@"render"] && [lastValue isEqual:@"stream1"], @"render audio");
        carVideoChanged(MPVideoRendering);
        carVideoProgress(65);
        NSCAssert([find(playerTemplate,@"Preparing visualizer…").detail hasPrefix:@"65%"], @"progress");
        carVideoChanged(MPVideoReady);
        CPListItem *movie = find(playerTemplate,@"Play visualizer");
        NSCAssert([movie.playbackConfiguration presentation] == CPPlaybackPresentationVideo, @"parked presentation");
        tap(movie);
        NSCAssert([lastAction isEqual:@"watch"], @"handoff");
        carVideoChanged(MPVideoPlaying);
        tap(find(playerTemplate,@"Audio only"));
        NSCAssert([lastAction isEqual:@"audioOnly"], @"restore audio");
        carVideoChanged(MPVideoReady);
        CPListItem *oldMovie = find(playerTemplate,@"Play visualizer");
        NSMutableDictionary *newPreset = playback.mutableCopy;
        newPreset[@"art"] = @{@"style":@7};
        NSString *json = [[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:newPreset
            options:0 error:NULL] encoding:NSUTF8StringEncoding];
        updateCarPlayState(json.UTF8String);
        NSCAssert([lastAction isEqual:@"audioOnly"] && videoState == MPVideoIdle,
                  @"changing preset cancels the previous video");
        lastAction = @"test sentinel";
        tap(oldMovie);
        NSCAssert([lastAction isEqual:@"test sentinel"], @"stale Play row must not start a different preset");
        tap(find(playerTemplate,@"Prepare visualizer"));
        NSCAssert([lastAction isEqual:@"render"] && [carVideoSource()[@"art"][@"style"] isEqual:@7],
                  @"prepare the actual new preset for the same song");
        carVideoChanged(MPVideoIdle);
        rowLimit = 2;
        showStyles();
        tapBar(stylesTemplate.trailingNavigationBarButtons.lastObject);
        NSCAssert(find(stylesTemplate,@"Off"), @"last style");
        rowLimit = 12;
        session.supportsVideoPlayback = NO;
    }
    showPage(stationsTemplate);
    openLibrary(recentTemplate);
    tap(find(recentTemplate, @"Station 32"));
    updateCarPlayState("{\"connected\":true,\"track\":\"S\",\"completedStationPicks\":2}");
    NSCAssert(visiblePage() == playerTemplate, @"return from recent");
    openLibrary(pinnedTemplate);
    tap(find(pinnedTemplate, @"Station 0"));
    updateCarPlayState("{\"connected\":true,\"track\":\"P\",\"completedStationPicks\":3}");
    NSCAssert(visiblePage() == playerTemplate, @"return from pins");
    NSCAssert(find(stationsTemplate, @"Station 34"), @"all stations lost its page");
    rowLimit = 4;
    [delegate sessionConfiguration:session limitedUserInterfacesChanged:CPLimitableUserInterfaceLists];
    NSCAssert(find(stationsTemplate, @"Station 0") && find(stationsTemplate, @"More stations"),
              @"limited list reset");
    rowLimit = 2;
    [delegate sessionConfiguration:session limitedUserInterfacesChanged:CPLimitableUserInterfaceLists];
    openLibrary(recentTemplate);
    tapBar(recentTemplate.trailingNavigationBarButtons[0]);
    NSCAssert(find(recentTemplate, @"Station 32") && find(stationsTemplate, @"Station 0"),
              @"independent pagination on short displays");
    tapBar(recentTemplate.trailingNavigationBarButtons[0]);
    NSCAssert(find(recentTemplate, @"Station 34"), @"return to recent page one");
    rowLimit = 12;
    [delegate sessionConfiguration:session limitedUserInterfacesChanged:0];
    NSCAssert(recentTemplate.rows.count == 3 && find(stationsTemplate, @"Station 9"), @"restore lists");
    updateCarPlayStations("[{\"name\":\"Other\",\"path\":\"X\",\"recent\":-1,\"pinned\":false}]");
    tap(find(recentTemplate, @"No recent stations"));
    NSCAssert(visiblePage() == stationsTemplate, @"empty recent list");
    openLibrary(pinnedTemplate);
    tap(find(pinnedTemplate, @"No pinned stations"));
    NSCAssert(visiblePage() == stationsTemplate, @"empty pin list");
    updateCarPlayStations("[]");
    updateCarPlayState("{\"connected\":false,\"track\":\"\"}");
    NSCAssert(find(pinnedTemplate, @"Sign in to Pandora") && find(recentTemplate, @"Sign in to Pandora"),
              @"sign out cleared all stations");
    [delegate templateApplicationScene:nil didDisconnectInterfaceController:[CPInterfaceController new]];
    NSCAssert(interfaceController == controller, @"ignore stale disconnect");
    [delegate templateApplicationScene:nil didDisconnectInterfaceController:controller];
    NSCAssert(!interfaceController && !session && !playerTemplate && !pinnedTemplate && !recentTemplate &&
                  !stations.count && !playback.count &&
                  [lastAction isEqual:@"disconnected"] && !albumArtworkPolicy &&
                  !CPNowPlayingTemplate.sharedTemplate.upNextButtonEnabled,
              @"Teardown");
}
static void testPhoneLayout(void) {
    legacy = NO;
    rejectTabs = NO;
    searchSupported = YES;
    CPMaximumNumberOfGridImages = 4;
    rowLimit = 4;
    MicroPandoraCarPlaySceneDelegate *delegate = [MicroPandoraCarPlaySceneDelegate new];
    CPInterfaceController *controller = [CPInterfaceController new];
    [delegate templateApplicationScene:nil didConnectInterfaceController:controller];
    NSCAssert(!tabs && controller.rootTemplate == stationsTemplate, @"phone landing page");
    updateCarPlayState("{\"connected\":true,\"loading\":false,\"canEditPins\":true,\"track\":\"\","
                       "\"stationPalette\":{\"card\":7577},\"completedStationPicks\":0}");
    NSMutableArray *library = [NSMutableArray array];
    for (int i = 0; i < 35; ++i) [library addObject:@{
        @"name":i ? [NSString stringWithFormat:@"Channel %d",i] : @"Blue Café Radio",
        @"path":[NSString stringWithFormat:@"ST:%d",i], @"pinned":@(i == 0), @"radio":@(i == 0),
        @"recent":@(i == 22 ? 0 : -1)}];
    NSString *json = [[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:library options:0 error:NULL]
                                           encoding:NSUTF8StringEncoding];
    updateCarPlayStations(json.UTF8String);
    CPListImageRowItem *first = (id)stationsTemplate.rows.firstObject;
    CPListImageRowItemCardElement *card = first.elements.firstObject;
    NSCAssert([card.title isEqual:@"Blue Café"] && [card.subtitle isEqual:@"RADIO"] &&
              [card.tintColor isEqual:@7577] && [card.accessibilityLabel containsString:@"pinned"], @"phone label and tint");
    __block int completions = 0;
    int count = 0;
    for (int page = 0; page < 10; ++page) {
        for (CPListImageRowItem *row in stationsTemplate.rows) {
            if (![row isKindOfClass:CPListImageRowItem.class]) continue;
            for (int i = 0; i < row.elements.count; ++i) {
                row.listImageRowHandler(row,i,^{ ++completions; });
                NSString *path = [NSString stringWithFormat:@"ST:%d",count++];
                NSCAssert([lastValue isEqual:path] && [lastAction isEqual:@"play"], @"card path");
            }
        }
        CPListItem *more = find(stationsTemplate,@"More stations");
        if (!more) break;
        tap(more);
        updateCarPlayStations(json.UTF8String);
    }
    NSCAssert(count == 35 && completions == 35, @"complete card deck");
    tapBar(stationsTemplate.trailingNavigationBarButtons.lastObject);
    NSCAssert(visiblePage() == stationOptions, @"manage stations");
    tap(find(stationOptions,@"Card size"));
    tap(find(cardSizes,@"Square"));
    NSCAssert([lastAction isEqual:@"cardSize"] && [lastValue isEqual:@"Square"] &&
              visiblePage() == stationsTemplate, @"change card shape");
    tapBar(stationsTemplate.trailingNavigationBarButtons.lastObject);
    tap(find(stationOptions,@"Cards during playback"));
    NSCAssert([lastAction isEqual:@"keepCards"] && [lastValue isEqual:@"yes"], @"optional persistent cards");
    tapBar(stationsTemplate.trailingNavigationBarButtons.lastObject);
    tap(find(stationOptions,@"Edit pins"));
    NSCAssert(visiblePage() == pinEditor, @"edit pins");
    tap(find(pinEditor,@"Blue Café Radio"));
    NSCAssert([lastAction isEqual:@"unpinStation"] && [lastValue isEqual:@"ST:0"], @"unpin without play");
    tap(find(pinEditor,@"Channel 1"));
    NSCAssert([lastAction isEqual:@"pinStation"] && [lastValue isEqual:@"ST:1"], @"pin without play");
    showPage(stationsTemplate);
    tapBar(stationsTemplate.trailingNavigationBarButtons.firstObject);
    NSCAssert(visiblePage() == searchTemplate, @"search");
    __block CPListItem *result;
    [delegate searchTemplate:searchTemplate updatedSearchText:@" CAFE   blu " completionHandler:^(NSArray *items) {
        NSCAssert(items.count == 1, @"match any order");
        result = items.firstObject;
        ++completions;
    }];
    [delegate searchTemplate:searchTemplate selectedResult:result completionHandler:^{ ++completions; }];
    NSCAssert(completions == 37 && [lastAction isEqual:@"play"] && [lastValue isEqual:@"ST:0"], @"search selection");
    updateCarPlayState("{\"connected\":true,\"track\":\"T\",\"playing\":true,\"stationPath\":\"ST:0\","
                       "\"canToggle\":true,\"canRate\":true,\"canSnooze\":true,\"canSkip\":true,\"completedStationPicks\":1}");
    NSCAssert(visiblePage() == playerTemplate && stationsTemplate.listHeader.adaptiveBackgroundStyle, @"player and mini player");
    NSCAssert(playerTemplate.headerGridButtons.count == 5, @"complete transport strip");
    NSArray *actions = @[@"ban",@"snooze",@"toggle",@"next",@"love"];
    for (int i = 0; i < 5; ++i) {
        CPGridButton *button = playerTemplate.headerGridButtons[i];
        NSCAssert(button.enabled, @"active control");
        button.handler(button);
        NSCAssert([lastAction isEqual:actions[i]] && [lastValue isEqual:@"T"], @"iPhone control order");
    }
    updateCarPlayState("{\"connected\":true,\"track\":\"T\",\"playing\":true,\"stationPath\":\"ST:0\","
                       "\"canPin\":true,\"pinned\":true,\"art\":{\"style\":7},\"completedStationPicks\":1,"
                       "\"styles\":[{\"name\":\"Prism\",\"id\":7},{\"name\":\"Off\",\"id\":3},"
                       "{\"name\":\"Random\",\"id\":8},{\"name\":\"Echo\",\"id\":5}]}");
    NSArray *shortcuts = playerTemplate.listHeader.buttons;
    NSCAssert(shortcuts.count == 3 && !playerTemplate.listHeader.playbackConfiguration, @"secondary actions");
    NSCAssert(find(playerTemplate,@"Visualizer").playing && playerTemplate.rows.count == 2, @"compact playback indicator");
    CPListImageRowItem *picker = (id)playerTemplate.rows.lastObject;
    NSCAssert(picker.elements.count == 3 && [picker.elements[0].accessibilityLabel containsString:@"selected"],
              @"active effect and previewable styles");
    picker.listImageRowHandler(picker,2,^{ ++completions; });
    NSCAssert(completions == 38 && [lastAction isEqual:@"style"] && [lastValue isEqual:@"5"], @"direct style tap");
    tapButton(shortcuts[1]);
    NSCAssert([lastAction isEqual:@"removePin"] && [lastValue isEqual:@"ST:0"], @"explicit pin target");
    tapButton(shortcuts[2]);
    NSCAssert([lastAction isEqual:@"stop"] && [lastValue isEqual:@"T"], @"stop matching track");
    tapButton(shortcuts[0]);
    NSCAssert(visiblePage() == CPNowPlayingTemplate.sharedTemplate, @"large art");
    showPage(playerTemplate);
    session.limitedUserInterfaces = CPLimitableUserInterfaceLists;
    [delegate sessionConfiguration:session limitedUserInterfacesChanged:session.limitedUserInterfaces];
    NSCAssert(playerTemplate.rows.count == 1 && find(playerTemplate,@"Visualizer"), @"restricted selector");
    buttonLimit = 2;
    refreshPlayer();
    NSCAssert(find(playerTemplate,@"Stop playback") && find(playerTemplate,@"Unpin station"), @"short header fallback");
    buttonLimit = 3;
    controller.carTraitCollection = [UITraitCollection new];
    controller.carTraitCollection.displayScale = 2;
    refreshPlayer();
    NSCAssert(!playerTemplate.listHeader.buttons.count && playerTemplate.headerGridButtons.count == 5 &&
              find(playerTemplate,@"Unpin station"), @"avoid truncation on standard screen");
    tapBar(playerTemplate.leadingNavigationBarButtons.firstObject);
    NSCAssert(visiblePage() == CPNowPlayingTemplate.sharedTemplate, @"compact expand");
    showPage(playerTemplate);
    stripLimit = 4;
    session.limitedUserInterfaces = CPLimitableUserInterfaceKeyboard | CPLimitableUserInterfaceLists;
    showPage(searchTemplate);
    [delegate sessionConfiguration:session limitedUserInterfacesChanged:session.limitedUserInterfaces];
    NSCAssert(!searchAllowed() && visiblePage() == stationsTemplate && find(stationsTemplate,@"Blue Café Radio").playing,
              @"keyboard closes and compact rows remain usable");
    NSCAssert(!playerTemplate.headerGridButtons.count && playerTemplate.listHeader.buttons.count == buttonLimit,
              @"small car control fallback");
    [delegate templateApplicationScene:nil didDisconnectInterfaceController:controller];
    NSCAssert(!searchTemplate && !pinEditor && !stationOptions && !cardSizes && !phoneLayout, @"disconnect");
}

int main(void) {
    @autoreleasepool {
        for (int generation = 0; generation < 2; generation++) {
            legacy = generation == 0;
            for (tabLimit = 1; tabLimit <= 4; tabLimit++)
                for (buttonLimit = legacy ? 0 : 1; buttonLimit <= (legacy ? 0 : 5); buttonLimit++)
                    test();
        }
        rejectTabs = YES;
        tabLimit = 4;
        buttonLimit = 3;
        test();
        puts("Passed 24 CarPlay control layouts and rejected-tab fallback with 35 stations.");
        testPhoneLayout();
        puts("Passed station cards, pagination, pin editing, search, keyboard limits and phone control order.");
    }
    return 0;
}
