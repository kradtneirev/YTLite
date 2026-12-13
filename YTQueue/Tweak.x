// YTQueue: a video queue for the YouTube app.
// Builds as its own tweak, so it can be injected next to YouTube Plus (YTLite) or on its own.

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "YTQueueManager.h"
#import "YTQueueBar.h"

#pragma mark - YouTube classes used here (declared only, resolved at runtime)

@interface YTSingleVideoTime : NSObject
@property (nonatomic, assign, readonly) CGFloat time;
@end

@interface YTSingleVideo : NSObject
- (NSInteger)videoType; // 0 = regular video, others are ads and interstitials
@end

@interface YTSingleVideoController : NSObject
@property (nonatomic, assign, readonly) CGFloat totalMediaTime;
- (YTSingleVideo *)singleVideo;
@end

@interface YTIVideoDetails : NSObject
@property (nonatomic, copy, readwrite) NSString *title;
- (BOOL)isLive;
- (BOOL)isLiveContent;
@end

@interface YTIPlayerResponse : NSObject
@property (nonatomic, assign, readonly) YTIVideoDetails *videoDetails;
@end

@interface YTPlayerResponse : NSObject
@property (nonatomic, assign, readonly) YTIPlayerResponse *playerData;
@end

@interface YTPlayerViewController : UIViewController
@property (nonatomic, assign, readonly) YTPlayerResponse *playerResponse;
@property (nonatomic, readonly) NSString *contentVideoID;
- (BOOL)isPlayingAd;
- (BOOL)isInlinePlaybackActive;
@end

@interface YTPivotBarView : UIView
@end

@interface YTNGWatchMiniBarView : UIView
@end

@interface YTWatchMiniBarView : UIView
@end

@interface YTRightNavigationButtons : UIView
@property (nonatomic, strong) UIButton *ytq_queueButton;
@end

#pragma mark - Helpers

static NSInteger const kYTQueueButtonTag = 0x59545155; // "YTQU"

static __weak YTPlayerViewController *ytq_mainPlayer;
static NSString *ytq_armedVideoId;    // video that has played far enough from its end to count as "watched to the end"
static NSString *ytq_finishedVideoId; // video we already moved on from
static NSString *ytq_lastCopiedVideoId;
static NSTimeInterval ytq_lastCopiedTime;

static NSString *ytq_contentVideoId(YTPlayerViewController *player) {
    if (![player respondsToSelector:@selector(contentVideoID)]) return nil;
    NSString *videoId = player.contentVideoID;
    return [videoId isKindOfClass:[NSString class]] ? videoId : nil;
}

static YTIVideoDetails *ytq_videoDetails(YTPlayerViewController *player) {
    if (![player respondsToSelector:@selector(playerResponse)]) return nil;
    YTPlayerResponse *response = player.playerResponse;
    if (![response respondsToSelector:@selector(playerData)]) return nil;
    YTIPlayerResponse *data = response.playerData;
    if (![data respondsToSelector:@selector(videoDetails)]) return nil;
    return data.videoDetails;
}

// The full watch page player, not a muted feed preview or the Shorts player.
static BOOL ytq_isMainWatchPlayer(YTPlayerViewController *player) {
    if (!player || !player.isViewLoaded) return NO;

    Class watchViewClass = NSClassFromString(@"YTWatchView");
    if (watchViewClass && ![player.view.superview isKindOfClass:watchViewClass]) return NO;

    Class shortsClass = NSClassFromString(@"YTShortsPlayerViewController");
    if (shortsClass && [player.parentViewController isKindOfClass:shortsClass]) return NO;

    if ([player respondsToSelector:@selector(isInlinePlaybackActive)] && [player isInlinePlaybackActive]) return NO;

    return YES;
}

static BOOL ytq_isAdOrLive(YTPlayerViewController *player, YTSingleVideoController *video) {
    if ([player respondsToSelector:@selector(isPlayingAd)] && [player isPlayingAd]) return YES;

    if ([video respondsToSelector:@selector(singleVideo)]) {
        YTSingleVideo *single = [video singleVideo];
        if ([single respondsToSelector:@selector(videoType)] && [single videoType] != 0) return YES;
    }

    YTIVideoDetails *details = ytq_videoDetails(player);
    if ([details respondsToSelector:@selector(isLive)] && [details isLive]) return YES;

    return NO;
}

// Called on every player time update. When the main video reaches its end and the queue has
// videos, the first queued video is opened. It fires half a second before the end so it runs
// before YouTube's own autoplay picks something else.
static void ytq_checkForVideoEnd(YTPlayerViewController *player, YTSingleVideoController *video, YTSingleVideoTime *time) {
    if (!ytq_isMainWatchPlayer(player)) return;
    ytq_mainPlayer = player;

    YTQueueManager *manager = [YTQueueManager sharedManager];
    if (!manager.autoPlayEnabled || manager.count == 0) return;
    if (ytq_isAdOrLive(player, video)) return;

    NSString *currentId = ytq_contentVideoId(player);
    CGFloat total = video.totalMediaTime;
    CGFloat now = time.time;
    if (currentId.length == 0 || total < 2.0) return;

    // Arm once the video has played somewhere before its last few seconds, so a video that
    // opens right at its end (or a live stream sitting at its live edge) never triggers.
    if (now < total - 3.0) {
        ytq_armedVideoId = currentId;
        if ([ytq_finishedVideoId isEqualToString:currentId]) ytq_finishedVideoId = nil; // replayed
        return;
    }

    if (now < total - 0.5) return;
    if (![ytq_armedVideoId isEqualToString:currentId]) return;
    if ([ytq_finishedVideoId isEqualToString:currentId]) return;
    ytq_finishedVideoId = currentId;

    NSDictionary *next = [manager popNextItem];
    while (next && [next[YTQueueItemVideoIdKey] isEqualToString:currentId]) next = [manager popNextItem];
    if (!next) return;

    NSString *title = next[YTQueueItemTitleKey];
    [manager showToast:title.length > 0 ? [NSString stringWithFormat:@"Up next from your queue: %@", title] : @"Playing the next video in your queue"];
    [manager playVideoId:next[YTQueueItemVideoIdKey]];
}

// Copying a video link anywhere in the app (⋯ > Share > Copy link) adds that video.
static void ytq_handlePasteboardChange(void) {
    YTQueueManager *manager = [YTQueueManager sharedManager];
    if (!manager.addCopiedLinksEnabled) return;

    UIPasteboard *pasteboard = [UIPasteboard generalPasteboard];
    NSString *text = pasteboard.hasStrings ? pasteboard.string : nil;
    if (text.length == 0 && pasteboard.hasURLs) text = pasteboard.URL.absoluteString;

    NSString *videoId = [YTQueueManager videoIdFromString:text];
    if (!videoId) return;

    // One copy can post several change events.
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if ([videoId isEqualToString:ytq_lastCopiedVideoId] && now - ytq_lastCopiedTime < 2.0) return;
    ytq_lastCopiedVideoId = videoId;
    ytq_lastCopiedTime = now;

    // Links of the video that's playing are copied by other features (YouTube Plus copies a
    // timestamped link on pause, for example), so those are left alone.
    YTPlayerViewController *player = ytq_mainPlayer;
    if (player && [ytq_contentVideoId(player) isEqualToString:videoId]) return;

    if ([manager addVideoId:videoId title:nil]) {
        [manager showToast:[NSString stringWithFormat:@"Added to queue (%lu)", (unsigned long)manager.count]];
    } else if ([manager containsVideoId:videoId]) {
        [manager showToast:@"Already in your queue"];
    }
}

#pragma mark - Hooks

%hook YTPlayerViewController
- (void)singleVideo:(YTSingleVideoController *)video currentVideoTimeDidChange:(YTSingleVideoTime *)time {
    %orig;
    ytq_checkForVideoEnd(self, video, time);
}

- (void)potentiallyMutatedSingleVideo:(YTSingleVideoController *)video currentVideoTimeDidChange:(YTSingleVideoTime *)time {
    %orig;
    ytq_checkForVideoEnd(self, video, time);
}
%end

// Queue button in the top bar, to the left of the cast, notification and search buttons.
// It goes in a parent view that covers its spot and is brought to the front, because a button
// that hangs outside YTRightNavigationButtons' own bounds shows but doesn't get taps.
static UIView *ytq_hostForRect(UIView *start, CGRect rectInStart) {
    UIView *host = start.superview;
    for (int i = 0; host && i < 5; i++) {
        CGRect rect = [start convertRect:rectInStart toView:host];
        if (CGRectContainsRect(host.bounds, rect) || !host.superview) return host;
        host = host.superview;
    }
    return start.superview;
}

%hook YTRightNavigationButtons
%property (nonatomic, strong) UIButton *ytq_queueButton;

- (void)layoutSubviews {
    %orig;

    UIButton *queueButton = self.ytq_queueButton;
    if (!queueButton) {
        queueButton = [UIButton buttonWithType:UIButtonTypeSystem];
        queueButton.tag = kYTQueueButtonTag;
        UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightRegular];
        [queueButton setImage:[UIImage systemImageNamed:@"list.bullet" withConfiguration:config] forState:UIControlStateNormal];
        queueButton.tintColor = [UIColor labelColor];
        queueButton.accessibilityLabel = @"Queue";
        [queueButton addTarget:[YTQueueManager sharedManager] action:@selector(presentQueue) forControlEvents:UIControlEventTouchUpInside];
        self.ytq_queueButton = queueButton;
    }

    if (!self.superview || !self.window) {
        [queueButton removeFromSuperview];
        return;
    }

    CGFloat leftmost = CGRectGetWidth(self.bounds);
    for (UIView *subview in self.subviews) {
        if (subview == queueButton || subview.hidden || subview.alpha < 0.01 || CGRectIsEmpty(subview.frame)) continue;
        leftmost = MIN(leftmost, CGRectGetMinX(subview.frame));
    }

    CGFloat size = 40.0;
    CGRect frameInSelf = CGRectMake(leftmost - size, (CGRectGetHeight(self.bounds) - size) / 2.0, size, size);
    UIView *host = ytq_hostForRect(self, frameInSelf);
    if (!host) return;

    if (queueButton.superview != host) {
        [queueButton removeFromSuperview];
        [host addSubview:queueButton];
    }
    queueButton.frame = [self convertRect:frameInSelf toView:host];
    queueButton.hidden = self.hidden;
    queueButton.alpha = self.alpha;
    [host bringSubviewToFront:queueButton];
}

- (void)setHidden:(BOOL)hidden {
    %orig;
    self.ytq_queueButton.hidden = hidden;
}

- (void)setAlpha:(CGFloat)alpha {
    %orig;
    self.ytq_queueButton.alpha = alpha;
}

- (void)willMoveToSuperview:(UIView *)newSuperview {
    %orig;
    if (!newSuperview) [self.ytq_queueButton removeFromSuperview];
}
%end

#pragma mark - "Add to YTQueue" in a video's menu

// YouTube's video menu (⋯ or long-press on a video) doesn't say which video it belongs to in a way
// a tweak can read, so the video is found from where the user just touched: the nearest part of the
// screen around the touch that holds exactly one video thumbnail (i.ytimg.com/vi/<id>/...).

@interface YTQueueNodeProbe : NSObject
- (id)keepalive_node;
- (NSURL *)URL;
- (NSArray *)subnodes;
@end

@interface YTActionSheetAction : NSObject
+ (instancetype)actionWithTitle:(NSString *)title iconImage:(UIImage *)iconImage style:(NSInteger)style handler:(void (^)(YTActionSheetAction *))handler;
@end

static __weak UIView *ytq_touchedView;
static NSTimeInterval ytq_touchTime;
static void *kYTQueueSheetHandledKey = &kYTQueueSheetHandledKey;

static NSString *ytq_videoIdFromThumbnailURL(NSURL *url) {
    NSString *string = url.absoluteString;
    if (string.length == 0 || [string rangeOfString:@"ytimg.com"].location == NSNotFound) return nil;

    static NSRegularExpression *regex;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        regex = [NSRegularExpression regularExpressionWithPattern:@"/vi(?:_webp)?/([A-Za-z0-9_-]{11})/" options:0 error:nil];
    });
    NSTextCheckingResult *match = [regex firstMatchInString:string options:0 range:NSMakeRange(0, string.length)];
    return match ? [string substringWithRange:[match rangeAtIndex:1]] : nil;
}

static void ytq_collectFromNode(id node, NSMutableSet *ids, NSUInteger *budget);

static void ytq_collectFromView(UIView *view, NSMutableSet *ids, NSUInteger *budget) {
    if (!view || *budget == 0 || ids.count > 1) return;
    (*budget)--;

    id node = [view respondsToSelector:@selector(keepalive_node)] ? [(YTQueueNodeProbe *)view keepalive_node] : nil;
    if (node) {
        ytq_collectFromNode(node, ids, budget);
        return;
    }

    for (UIView *subview in view.subviews) {
        ytq_collectFromView(subview, ids, budget);
        if (ids.count > 1 || *budget == 0) return;
    }
}

static void ytq_collectFromNode(id node, NSMutableSet *ids, NSUInteger *budget) {
    if (!node || *budget == 0 || ids.count > 1) return;
    (*budget)--;

    if ([node respondsToSelector:@selector(URL)]) {
        id url = [(YTQueueNodeProbe *)node URL];
        if ([url isKindOfClass:[NSURL class]]) {
            NSString *videoId = ytq_videoIdFromThumbnailURL(url);
            if (videoId) [ids addObject:videoId];
        }
    }

    if ([node respondsToSelector:@selector(subnodes)]) {
        NSArray *subnodes = [(YTQueueNodeProbe *)node subnodes];
        if ([subnodes isKindOfClass:[NSArray class]]) {
            for (id subnode in subnodes) {
                ytq_collectFromNode(subnode, ids, budget);
                if (ids.count > 1 || *budget == 0) return;
            }
        }
    }
}

// The watch page player has its own menus (quality, speed...), so touches on its controls don't count.
// Videos listed under the player still do.
static BOOL ytq_isInMainPlayer(UIView *view) {
    for (UIView *ancestor = view; ancestor; ancestor = ancestor.superview) {
        NSString *name = NSStringFromClass([ancestor class]);
        if ([name containsString:@"MainAppVideoPlayerOverlay"] ||
            [name containsString:@"MainAppControlsOverlay"]) return YES;
    }
    return NO;
}

static NSString *ytq_videoIdForRecentTouch(void) {
    UIView *touched = ytq_touchedView;
    if (!touched || [NSDate timeIntervalSinceReferenceDate] - ytq_touchTime > 4.0) return nil;
    if (ytq_isInMainPlayer(touched)) return nil;

    @try {
        UIView *ancestor = touched;
        for (int level = 0; ancestor && level < 14; level++, ancestor = ancestor.superview) {
            NSMutableSet *ids = [NSMutableSet set];
            NSUInteger budget = 600;
            ytq_collectFromView(ancestor, ids, &budget);
            if (ids.count == 1) return ids.anyObject;
            if (ids.count > 1) return nil; // reached a list of several videos: the touch wasn't on one video
        }
    } @catch (NSException *exception) {
        return nil;
    }
    return nil;
}

static UIImage *ytq_menuIcon(void) {
    UIImage *icon = [UIImage imageNamed:@"yt_outline_list_add_24pt" inBundle:[NSBundle mainBundle] compatibleWithTraitCollection:nil];
    if (!icon) icon = [UIImage systemImageNamed:@"text.badge.plus"];
    return [icon imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

// Returns the "Add to YTQueue" action when the sheet being built belongs to a video the user just
// touched, and nil otherwise. Each touch is used for one sheet only.
static id ytq_queueActionForSheet(id sheet) {
    if (objc_getAssociatedObject(sheet, kYTQueueSheetHandledKey)) return nil;
    objc_setAssociatedObject(sheet, kYTQueueSheetHandledKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    Class actionClass = NSClassFromString(@"YTActionSheetAction");
    if (![actionClass respondsToSelector:@selector(actionWithTitle:iconImage:style:handler:)]) return nil;

    NSString *videoId = ytq_videoIdForRecentTouch();
    if (!videoId) return nil;
    ytq_touchTime = 0;

    return [actionClass actionWithTitle:@"Add to YTQueue" iconImage:ytq_menuIcon() style:0 handler:^(YTActionSheetAction *action) {
        YTQueueManager *manager = [YTQueueManager sharedManager];
        if ([manager addVideoId:videoId title:nil]) {
            [manager showToast:[NSString stringWithFormat:@"Added to YTQueue (%lu)", (unsigned long)manager.count]];
        } else {
            [manager showToast:@"Already in YTQueue"];
        }
    }];
}

%hook YTDefaultSheetController
- (void)addAction:(id)action {
    id queueAction = ytq_queueActionForSheet(self);
    if (queueAction) %orig(queueAction);
    %orig;
}
%end

%hook YTActionSheetController
- (void)addAction:(id)action {
    id queueAction = ytq_queueActionForSheet(self);
    if (queueAction) %orig(queueAction);
    %orig;
}
%end

%hook UIWindow
// Remembers where the user last put a finger down, for the menu above.
- (void)sendEvent:(UIEvent *)event {
    if (event.type == UIEventTypeTouches) {
        NSSet<UITouch *> *touches = [event allTouches];
        if (touches.count == 1) {
            UITouch *touch = touches.anyObject;
            if (touch.phase == UITouchPhaseBegan && touch.view) {
                ytq_touchedView = touch.view;
                ytq_touchTime = [NSDate timeIntervalSinceReferenceDate];
            }
        }
    }
    %orig;
}

// Backup way in, in case the top bar button isn't visible in a YouTube version.
- (void)motionEnded:(UIEventSubtype)motion withEvent:(UIEvent *)event {
    %orig;
    if (motion == UIEventSubtypeMotionShake && [YTQueueManager sharedManager].shakeToOpenEnabled) {
        [[YTQueueManager sharedManager] presentQueue];
    }
}
%end

#pragma mark - Queue bar at the bottom

static __weak UIView *ytq_pivotBar;
static __weak UIView *ytq_miniBar;
static YTQueueBar *ytq_queueBar;

static BOOL ytq_isShowing(UIView *view) {
    return view && view.window && !view.hidden && view.alpha > 0.05 && !CGRectIsEmpty(view.bounds);
}

// Places the queue bar just above the tab bar, or above the mini player when one is open.
// It sits right above the tab bar in the view order, so the watch page still covers it.
static void ytq_layoutQueueBar(void) {
    UIView *pivot = ytq_pivotBar;
    UIView *host = pivot.superview;
    YTQueueManager *manager = [YTQueueManager sharedManager];

    BOOL wanted = manager.showQueueBarEnabled && manager.count > 0;
    if (!wanted || !host || !ytq_isShowing(pivot)) {
        ytq_queueBar.hidden = YES;
        return;
    }

    if (!ytq_queueBar) ytq_queueBar = [[YTQueueBar alloc] initWithFrame:CGRectZero];
    if (ytq_queueBar.superview != host) {
        [ytq_queueBar removeFromSuperview];
        [host insertSubview:ytq_queueBar aboveSubview:pivot];
    }

    CGFloat bottom = CGRectGetMinY(pivot.frame);
    if (bottom >= CGRectGetHeight(host.bounds) - 1) { // tab bar slid off screen
        ytq_queueBar.hidden = YES;
        return;
    }

    UIView *mini = ytq_miniBar;
    if (ytq_isShowing(mini) && mini.window == host.window) {
        CGRect miniFrame = [mini convertRect:mini.bounds toView:host];
        if (CGRectGetMinY(miniFrame) < bottom && CGRectGetMaxY(miniFrame) <= bottom + 2 && CGRectGetHeight(miniFrame) < 200) {
            bottom = CGRectGetMinY(miniFrame);
        }
    }

    CGFloat height = 52.0;
    CGFloat margin = 8.0;
    CGRect frame = CGRectMake(margin, bottom - margin - height, CGRectGetWidth(host.bounds) - margin * 2, height);
    if (!CGRectEqualToRect(ytq_queueBar.frame, frame)) ytq_queueBar.frame = frame;
    [ytq_queueBar reloadFromQueue];
    ytq_queueBar.hidden = NO;
}

static void ytq_scheduleQueueBarLayout(void) {
    static BOOL scheduled = NO;
    if (scheduled) return;
    scheduled = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        scheduled = NO;
        ytq_layoutQueueBar();
    });
}

%hook YTPivotBarView
- (void)layoutSubviews {
    %orig;
    ytq_pivotBar = self;
    ytq_scheduleQueueBarLayout();
}
%end

%hook YTNGWatchMiniBarView
- (void)layoutSubviews {
    %orig;
    ytq_miniBar = self;
    ytq_scheduleQueueBarLayout();
}
%end

%hook YTWatchMiniBarView
- (void)layoutSubviews {
    %orig;
    ytq_miniBar = self;
    ytq_scheduleQueueBarLayout();
}
%end

%ctor {
    [YTQueueManager sharedManager].currentVideoProvider = ^NSDictionary *{
        YTPlayerViewController *player = ytq_mainPlayer;
        if (!ytq_isMainWatchPlayer(player)) return nil;

        NSString *videoId = ytq_contentVideoId(player);
        if (videoId.length == 0) return nil;

        NSMutableDictionary *info = [NSMutableDictionary dictionaryWithObject:videoId forKey:YTQueueItemVideoIdKey];
        YTIVideoDetails *details = ytq_videoDetails(player);
        NSString *title = [details respondsToSelector:@selector(title)] ? details.title : nil;
        if ([title isKindOfClass:[NSString class]] && title.length > 0) info[YTQueueItemTitleKey] = title;
        return info;
    };

    [[NSNotificationCenter defaultCenter] addObserverForName:YTQueueDidChangeNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
        ytq_layoutQueueBar();
    }];

    // The mini player can open or close without the tab bar laying out again, so check now and then.
    [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *timer) {
        if ([YTQueueManager sharedManager].count > 0 || (ytq_queueBar && !ytq_queueBar.hidden)) ytq_layoutQueueBar();
    }];

    [[NSNotificationCenter defaultCenter] addObserverForName:UIPasteboardChangedNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
        ytq_handlePasteboardChange();
    }];

    %init;
}
