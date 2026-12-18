#import "carplay.m"
UIImage *microPandoraCover(NSDictionary *state) {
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
    NSCAssert([lastAction isEqual:@"connected"], @"cold start");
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
                       "\"elapsed\":4,\"playing\":true,\"canSkip\":true,\"canToggle\":true,\"canRate\":true,"
                       "\"canPin\":true,\"canSnooze\":true,\"completedStationPicks\":1}");
    if (legacy) {
        NSCAssert(find(playerTemplate, @"Song") && !playerTemplate.listHeader, @"song row");
    } else {
        NSCAssert(playerTemplate.listHeader.adaptiveBackgroundStyle &&
                      [playerTemplate.listHeader.thumbnail.image.name isEqual:@"/test.png"],
                  @"header");
        NSCAssert(playerTemplate.listHeader.buttons.count == MIN(5UL, buttonLimit), @"button count");
    }
    NSArray *names = @[ @"Pause", @"Next", @"Thumbs up", @"Thumbs down", @"Snooze" ],
            *actions = @[ @"toggle", @"next", @"love", @"ban", @"snooze" ];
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
    tapButton(CPNowPlayingTemplate.sharedTemplate.buttons[4]);
    NSCAssert([lastAction isEqual:@"play"] && [lastValue isEqual:@"ST:33"], @"prior station");
    NSCAssert(CPNowPlayingTemplate.sharedTemplate.upNextButtonEnabled &&
                  [CPNowPlayingTemplate.sharedTemplate.upNextTitle isEqual:@"Stations"],
              @"station chooser");
    [delegate nowPlayingTemplateUpNextButtonTapped:CPNowPlayingTemplate.sharedTemplate];
    NSCAssert(tabs ? tabs.selectedTemplate == stationsTemplate : controller.topTemplate == stationsTemplate,
              @"system to stations");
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
                  [lastAction isEqual:@"disconnected"] &&
                  !CPNowPlayingTemplate.sharedTemplate.upNextButtonEnabled,
              @"Teardown");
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
    }
    return 0;
}
