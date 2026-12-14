#import "YTQueueManager.h"
#import "YTQueueViewController.h"
#import <objc/message.h>

NSString *const YTQueueDidChangeNotification = @"YTQueueDidChangeNotification";
NSString *const YTQueueItemVideoIdKey = @"id";
NSString *const YTQueueItemTitleKey = @"title";
NSString *const YTQueueItemAuthorKey = @"author";

static NSString *const kItemsKey = @"YTQueue_items";
static NSString *const kAutoPlayKey = @"YTQueue_autoPlay";
static NSString *const kAddCopiedKey = @"YTQueue_addCopiedLinks";
static NSString *const kShakeKey = @"YTQueue_shakeToOpen";
static NSString *const kQueueBarKey = @"YTQueue_showQueueBar";
static NSString *const kWatchPanelKey = @"YTQueue_showWatchPanel";
static NSString *const kPlayerButtonKey = @"YTQueue_showPlayerButton";

@interface YTQueueToastEvent : NSObject
+ (instancetype)eventWithMessage:(NSString *)message firstResponder:(id)firstResponder;
- (void)send;
@end

@interface YTQueueUIUtils : NSObject
+ (UIViewController *)topViewControllerForPresenting;
@end

#ifndef YTQ_VERSION
#define YTQ_VERSION "?"
#endif

@implementation YTQueueManager {
    NSMutableArray<NSDictionary *> *_items;
    NSTimeInterval _pendingSince;
    NSUInteger _pendingAttempts;
    BOOL _pendingLastInApp;
    NSCache<NSString *, UIImage *> *_thumbnails;
    NSMutableDictionary<NSString *, NSMutableArray *> *_thumbnailWaiters;
    NSMutableSet<NSString *> *_detailsRequested;
    NSMutableArray<NSString *> *_debugLog;
}

+ (instancetype)sharedManager {
    static YTQueueManager *manager;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        manager = [[self alloc] init];
    });
    return manager;
}

- (instancetype)init {
    if ((self = [super init])) {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        [defaults registerDefaults:@{kAutoPlayKey: @YES, kAddCopiedKey: @YES, kShakeKey: @YES, kQueueBarKey: @YES, kWatchPanelKey: @YES, kPlayerButtonKey: @YES}];

        _items = [NSMutableArray array];
        _thumbnails = [[NSCache alloc] init];
        _thumbnails.countLimit = 120;
        _thumbnailWaiters = [NSMutableDictionary dictionary];
        _detailsRequested = [NSMutableSet set];
        NSArray *saved = [defaults arrayForKey:kItemsKey];
        for (id item in saved) {
            if ([item isKindOfClass:[NSDictionary class]] && [item[YTQueueItemVideoIdKey] isKindOfClass:[NSString class]]) {
                [_items addObject:item];
            }
        }
    }
    return self;
}

#pragma mark - Settings

- (BOOL)autoPlayEnabled { return [[NSUserDefaults standardUserDefaults] boolForKey:kAutoPlayKey]; }
- (void)setAutoPlayEnabled:(BOOL)enabled { [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:kAutoPlayKey]; [self notify]; }

- (BOOL)addCopiedLinksEnabled { return [[NSUserDefaults standardUserDefaults] boolForKey:kAddCopiedKey]; }
- (void)setAddCopiedLinksEnabled:(BOOL)enabled { [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:kAddCopiedKey]; [self notify]; }

- (BOOL)shakeToOpenEnabled { return [[NSUserDefaults standardUserDefaults] boolForKey:kShakeKey]; }
- (void)setShakeToOpenEnabled:(BOOL)enabled { [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:kShakeKey]; [self notify]; }

- (BOOL)showQueueBarEnabled { return [[NSUserDefaults standardUserDefaults] boolForKey:kQueueBarKey]; }
- (void)setShowQueueBarEnabled:(BOOL)enabled { [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:kQueueBarKey]; [self notify]; }
- (BOOL)showPlayerButtonEnabled { return [[NSUserDefaults standardUserDefaults] boolForKey:kPlayerButtonKey]; }
- (void)setShowPlayerButtonEnabled:(BOOL)enabled { [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:kPlayerButtonKey]; [self notify]; }
- (BOOL)showWatchPanelEnabled { return [[NSUserDefaults standardUserDefaults] boolForKey:kWatchPanelKey]; }
- (void)setShowWatchPanelEnabled:(BOOL)enabled { [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:kWatchPanelKey]; [self notify]; }

#pragma mark - Queue

- (NSArray<NSDictionary *> *)items {
    @synchronized (self) { return [_items copy]; }
}

- (NSUInteger)count {
    @synchronized (self) { return _items.count; }
}

- (BOOL)containsVideoId:(NSString *)videoId {
    @synchronized (self) {
        for (NSDictionary *item in _items) {
            if ([item[YTQueueItemVideoIdKey] isEqualToString:videoId]) return YES;
        }
        return NO;
    }
}

- (BOOL)addVideoId:(NSString *)videoId title:(NSString *)title {
    if (videoId.length != 11 || [self containsVideoId:videoId]) return NO;

    NSMutableDictionary *item = [NSMutableDictionary dictionaryWithObject:videoId forKey:YTQueueItemVideoIdKey];
    if (title.length > 0) item[YTQueueItemTitleKey] = title;

    @synchronized (self) { [_items addObject:item]; }
    [self save];

    // The title from YouTube's menu is kept; the lookup also brings the channel name.
    [self fetchDetailsIfNeededForVideoId:videoId];
    [self loadThumbnailForVideoId:videoId completion:nil];
    return YES;
}

- (void)removeItemAtIndex:(NSUInteger)index {
    @synchronized (self) {
        if (index >= _items.count) return;
        [_items removeObjectAtIndex:index];
    }
    [self save];
}

- (void)moveItemFromIndex:(NSUInteger)fromIndex toIndex:(NSUInteger)toIndex {
    @synchronized (self) {
        if (fromIndex >= _items.count || toIndex >= _items.count || fromIndex == toIndex) return;
        NSDictionary *item = _items[fromIndex];
        [_items removeObjectAtIndex:fromIndex];
        [_items insertObject:item atIndex:toIndex];
    }
    [self save];
}

- (void)clear {
    @synchronized (self) { [_items removeAllObjects]; }
    [self save];
}

- (void)shuffle {
    @synchronized (self) {
        for (NSUInteger i = _items.count; i > 1; i--) {
            [_items exchangeObjectAtIndex:i - 1 withObjectAtIndex:arc4random_uniform((uint32_t)i)];
        }
    }
    [self save];
}

- (NSDictionary *)popNextItem {
    NSDictionary *item;
    @synchronized (self) {
        if (_items.count == 0) return nil;
        item = _items.firstObject;
        [_items removeObjectAtIndex:0];
    }
    [self save];
    return item;
}

- (void)setTitle:(NSString *)title author:(NSString *)author forVideoId:(NSString *)videoId {
    BOOL changed = NO;
    @synchronized (self) {
        for (NSUInteger i = 0; i < _items.count; i++) {
            if ([_items[i][YTQueueItemVideoIdKey] isEqualToString:videoId]) {
                NSMutableDictionary *item = [_items[i] mutableCopy];
                if (title.length > 0 && [item[YTQueueItemTitleKey] length] == 0) item[YTQueueItemTitleKey] = title;
                if (author.length > 0) item[YTQueueItemAuthorKey] = author;
                if (![item isEqualToDictionary:_items[i]]) {
                    _items[i] = item;
                    changed = YES;
                }
            }
        }
    }
    if (changed) [self save];
}

- (void)fetchDetailsIfNeededForVideoId:(NSString *)videoId {
    if (videoId.length != 11) return;
    @synchronized (self) {
        for (NSDictionary *item in _items) {
            if ([item[YTQueueItemVideoIdKey] isEqualToString:videoId] &&
                [item[YTQueueItemTitleKey] length] > 0 && [item[YTQueueItemAuthorKey] length] > 0) return;
        }
        if ([_detailsRequested containsObject:videoId]) return;
        [_detailsRequested addObject:videoId];
    }
    [self fetchTitleForVideoId:videoId];
}

- (UIImage *)cachedThumbnailForVideoId:(NSString *)videoId {
    return videoId.length > 0 ? [_thumbnails objectForKey:videoId] : nil;
}

- (void)loadThumbnailForVideoId:(NSString *)videoId completion:(void (^)(UIImage *image))completion {
    if (videoId.length != 11) { if (completion) completion(nil); return; }
    UIImage *cached = [_thumbnails objectForKey:videoId];
    if (cached) { if (completion) completion(cached); return; }

    @synchronized (_thumbnailWaiters) {
        NSMutableArray *waiters = _thumbnailWaiters[videoId];
        if (waiters) {
            if (completion) [waiters addObject:[completion copy]];
            return;
        }
        waiters = [NSMutableArray array];
        if (completion) [waiters addObject:[completion copy]];
        _thumbnailWaiters[videoId] = waiters;
    }

    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"https://i.ytimg.com/vi/%@/mqdefault.jpg", videoId]];
    NSCache *cache = _thumbnails;
    NSMutableDictionary *allWaiters = _thumbnailWaiters;
    [[[NSURLSession sharedSession] dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        UIImage *image = data.length > 0 && !error ? [UIImage imageWithData:data scale:2.0] : nil;
        if (image) {
            // Decode now, on this background queue, so scrolling the list never waits for a JPEG.
            UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
            format.scale = image.scale;
            format.opaque = YES;
            UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:image.size format:format];
            UIImage *source = image;
            image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
                [source drawInRect:CGRectMake(0, 0, source.size.width, source.size.height)];
            }];
        }
        if (image) [cache setObject:image forKey:videoId];
        NSArray *waiters;
        @synchronized (allWaiters) {
            waiters = [allWaiters[videoId] copy];
            [allWaiters removeObjectForKey:videoId];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            for (void (^waiter)(UIImage *) in waiters) waiter(image);
        });
    }] resume];
}

- (void)save {
    [[NSUserDefaults standardUserDefaults] setObject:self.items forKey:kItemsKey];
    [self notify];
}

- (void)notify {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:YTQueueDidChangeNotification object:self];
    });
}

// Looks up the title with YouTube's public oEmbed endpoint, so links added from the clipboard get a readable name.
- (void)fetchTitleForVideoId:(NSString *)videoId {
    NSString *watchURL = [NSString stringWithFormat:@"https://www.youtube.com/watch?v=%@", videoId];
    NSURLComponents *components = [NSURLComponents componentsWithString:@"https://www.youtube.com/oembed"];
    components.queryItems = @[[NSURLQueryItem queryItemWithName:@"format" value:@"json"],
                              [NSURLQueryItem queryItemWithName:@"url" value:watchURL]];
    if (!components.URL) return;

    __weak typeof(self) weakSelf = self;
    [[[NSURLSession sharedSession] dataTaskWithURL:components.URL completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (!data || error) return;
        id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if (![json isKindOfClass:[NSDictionary class]]) return;
        NSString *title = json[@"title"];
        NSString *author = json[@"author_name"];
        if (![title isKindOfClass:[NSString class]]) title = nil;
        if (![author isKindOfClass:[NSString class]]) author = nil;
        if (title.length > 0 || author.length > 0) {
            [weakSelf setTitle:title author:author forVideoId:videoId];
        }
    }] resume];
}

#pragma mark - Playback and UI

- (void)playItemAtIndex:(NSUInteger)index {
    @synchronized (self) {
        if (index >= _items.count) return;
        if (index > 0) {
            NSDictionary *item = _items[index];
            [_items removeObjectAtIndex:index];
            [_items insertObject:item atIndex:0];
        }
    }
    [self save];
    [self playNext];
}

- (BOOL)playNext {
    return [self playNextPreferringInApp:NO];
}

- (BOOL)playNextPreferringInApp:(BOOL)inApp {
    NSDictionary *next;
    @synchronized (self) { next = _items.firstObject; }
    NSString *videoId = next[YTQueueItemVideoIdKey];
    if (videoId.length != 11) return NO;

    _pendingVideoId = [videoId copy];
    _pendingSince = [NSDate timeIntervalSinceReferenceDate];
    _pendingAttempts = 1;
    _pendingLastInApp = [self openVideoId:videoId preferInApp:inApp];
    [self logEvent:[NSString stringWithFormat:@"playNext %@ via %@", videoId, _pendingLastInApp ? @"in-app" : @"link"]];
    return YES;
}

- (void)retryPendingNow {
    if (!_pendingVideoId || _pendingAttempts >= 4) return;
    _pendingAttempts++;
    _pendingSince = [NSDate timeIntervalSinceReferenceDate];
    _pendingLastInApp = [self openVideoId:_pendingVideoId preferInApp:YES];
    [self logEvent:[NSString stringWithFormat:@"retry %@ now via %@", _pendingVideoId, _pendingLastInApp ? @"in-app" : @"link"]];
}

- (void)confirmPlaybackOfVideoId:(NSString *)videoId {
    if (!_pendingVideoId || ![videoId isEqualToString:_pendingVideoId]) return;
    [self logEvent:[NSString stringWithFormat:@"started %@", videoId]];
    _pendingVideoId = nil;
    BOOL removed = NO;
    @synchronized (self) {
        for (NSUInteger i = 0; i < _items.count; i++) {
            if ([_items[i][YTQueueItemVideoIdKey] isEqualToString:videoId]) {
                [_items removeObjectAtIndex:i];
                removed = YES;
                break;
            }
        }
    }
    if (removed) [self save];
}

- (void)checkPendingPlayback {
    if (!_pendingVideoId) return;
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (now - _pendingSince < 3.0) return;
    if (_pendingAttempts < 3) {
        // Didn't start: try the other way this time.
        _pendingAttempts++;
        _pendingSince = now;
        _pendingLastInApp = [self openVideoId:_pendingVideoId preferInApp:!_pendingLastInApp];
        [self logEvent:[NSString stringWithFormat:@"not started, retry %@ via %@", _pendingVideoId, _pendingLastInApp ? @"in-app" : @"link"]];
        return;
    }
    // Gave up: the video stays in the queue for next time.
    [self logEvent:[NSString stringWithFormat:@"gave up on %@", _pendingVideoId]];
    _pendingVideoId = nil;
}

// Returns YES when the video was opened with the in-app way, NO when with a link.
- (BOOL)openVideoId:(NSString *)videoId preferInApp:(BOOL)preferInApp {
    BOOL active = [UIApplication sharedApplication].applicationState == UIApplicationStateActive;
    // A link can't open while the app is in the background (screen off), so use the in-app way there.
    if ((preferInApp || !active) && self.inAppPlayHandler && self.inAppPlayHandler(videoId)) return YES;
    [self playVideoId:videoId];
    return NO;
}

- (void)playVideoId:(NSString *)videoId {
    if (videoId.length != 11) return;
    // Same in-app link YTLite uses to open a video in the regular player.
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"vnd.youtube://%@", videoId]];
    dispatch_async(dispatch_get_main_queue(), ^{
        UIApplication *app = [UIApplication sharedApplication];
        if ([app canOpenURL:url]) {
            [app openURL:url options:@{} completionHandler:nil];
        } else {
            NSURL *webURL = [NSURL URLWithString:[NSString stringWithFormat:@"https://www.youtube.com/watch?v=%@", videoId]];
            [app openURL:webURL options:@{} completionHandler:nil];
        }
    });
}

+ (UIViewController *)topViewController {
    Class utils = NSClassFromString(@"YTUIUtils");
    if ([utils respondsToSelector:@selector(topViewControllerForPresenting)]) {
        UIViewController *vc = [(Class)utils topViewControllerForPresenting];
        if (vc) return vc;
    }

    UIWindow *keyWindow = nil;
    for (UIWindow *window in [UIApplication sharedApplication].windows) {
        if (window.isKeyWindow) { keyWindow = window; break; }
    }
    UIViewController *vc = keyWindow.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    return vc;
}

- (void)showToast:(NSString *)message {
    dispatch_async(dispatch_get_main_queue(), ^{
        Class toastClass = NSClassFromString(@"YTToastResponderEvent");
        if (![toastClass respondsToSelector:@selector(eventWithMessage:firstResponder:)]) return;
        UIViewController *responder = [YTQueueManager topViewController];
        if (!responder) return;
        [[(Class)toastClass eventWithMessage:message firstResponder:responder] send];
    });
}

- (void)prefetchThumbnails {
    NSArray *items = self.items;
    for (NSUInteger i = 0; i < MIN(items.count, (NSUInteger)30); i++) {
        [self loadThumbnailForVideoId:items[i][YTQueueItemVideoIdKey] completion:nil];
    }
}

- (void)presentQueue {
    if ([NSThread isMainThread] && self.sheetPresenter && self.sheetPresenter()) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController *top = [YTQueueManager topViewController];
        if (!top) return;

        // Don't stack a second queue screen on top of an open one.
        UIViewController *check = top;
        while (check) {
            if ([check isKindOfClass:[UINavigationController class]] &&
                [((UINavigationController *)check).viewControllers.firstObject isKindOfClass:[YTQueueViewController class]]) return;
            check = check.presentingViewController;
        }

        YTQueueViewController *queueVC = [[YTQueueViewController alloc] init];
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:queueVC];
        nav.modalPresentationStyle = UIModalPresentationPageSheet;
        // Half-height sheet with a grabber on iOS 15 and later (looked up at runtime, since the tweak supports iOS 13).
        Class detentClass = NSClassFromString(@"UISheetPresentationControllerDetent");
        SEL sheetSelector = NSSelectorFromString(@"sheetPresentationController");
        if (detentClass && [nav respondsToSelector:sheetSelector]) {
            id sheet = ((id (*)(id, SEL))objc_msgSend)(nav, sheetSelector);
            id medium = ((id (*)(id, SEL))objc_msgSend)(detentClass, NSSelectorFromString(@"mediumDetent"));
            id large = ((id (*)(id, SEL))objc_msgSend)(detentClass, NSSelectorFromString(@"largeDetent"));
            if (sheet && medium && large) {
                [sheet setValue:@[medium, large] forKey:@"detents"];
                [sheet setValue:@YES forKey:@"prefersGrabberVisible"];
            }
        }
        [top presentViewController:nav animated:YES completion:nil];
    });
}

#pragma mark - Links

+ (NSString *)videoIdFromString:(NSString *)string {
    if (string.length == 0 || string.length > 2048) return nil;

    static NSRegularExpression *regex;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSString *pattern = @"(?:youtu\\.be/|youtube\\.com/(?:watch\\?(?:[^#\\s]*&)?v=|shorts/|live/|embed/|v/))([A-Za-z0-9_-]{11})(?![A-Za-z0-9_-])";
        regex = [NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionCaseInsensitive error:nil];
    });

    NSTextCheckingResult *match = [regex firstMatchInString:string options:0 range:NSMakeRange(0, string.length)];
    if (!match || match.numberOfRanges < 2) return nil;
    return [string substringWithRange:[match rangeAtIndex:1]];
}

#pragma mark - Debug log

- (void)logEvent:(NSString *)event {
    static NSDateFormatter *formatter;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        formatter = [[NSDateFormatter alloc] init];
        formatter.dateFormat = @"HH:mm:ss.S";
    });
    NSString *line = [NSString stringWithFormat:@"%@ %@", [formatter stringFromDate:[NSDate date]], event];
    @synchronized (self) {
        if (!_debugLog) _debugLog = [NSMutableArray array];
        [_debugLog addObject:line];
        if (_debugLog.count > 120) [_debugLog removeObjectsInRange:NSMakeRange(0, _debugLog.count - 120)];
    }
}

- (NSString *)debugLogText {
    NSArray<NSString *> *lines;
    @synchronized (self) { lines = [_debugLog copy] ?: @[]; }
    NSString *header = [NSString stringWithFormat:@"YTQueue %@ · queue %lu · pending %@ · autoplay %@",
                        @YTQ_VERSION, (unsigned long)self.count, _pendingVideoId ?: @"-", self.autoPlayEnabled ? @"on" : @"off"];
    return [[@[header] arrayByAddingObjectsFromArray:lines] componentsJoinedByString:@"\n"];
}

@end
