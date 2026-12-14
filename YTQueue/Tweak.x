// YTQueue: a video queue for the YouTube app.
// Builds as its own tweak, so it can be injected next to YouTube Plus (YTLite) or on its own.

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "YTQueueManager.h"
#import "YTQueueBar.h"
#import "YTQueuePanel.h"
#import "YTQueueSheet.h"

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
- (CGFloat)currentVideoMediaTime;
- (CGFloat)currentVideoTotalMediaTime;
@end

// YouTube's own in-app navigation (resolved at runtime): opens a watch page without a link.
@interface NSObject (YTQueueCommands)
+ (id)watchNavigationEndpointWithVideoID:(NSString *)videoID;
+ (id)eventWithCommand:(id)command fromView:(UIView *)view entry:(id)entry sendClick:(BOOL)sendClick firstResponder:(id)firstResponder;
- (void)send;
@end

@interface YTPivotBarView : UIView
@end

@interface YTNGWatchMiniBarView : UIView
@end

@interface YTWatchMiniBarView : UIView
@end

@interface YTWatchView : UIView
@end

@interface YTMainAppControlsOverlayView : UIView
@property (nonatomic, strong) UIButton *ytq_queueButton;
- (BOOL)isOverlayVisible;
@end

#pragma mark - Helpers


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

// The watch page player, also while the page is scrolled down to the videos below it
// (YouTube can move the player out of the watch view then).
static BOOL ytq_isWatchPlayer(YTPlayerViewController *player) {
    if (ytq_isMainWatchPlayer(player)) return YES;
    if (!player || player != ytq_mainPlayer || !player.isViewLoaded) return NO;
    if ([player respondsToSelector:@selector(isInlinePlaybackActive)] && [player isInlinePlaybackActive]) return NO;
    Class shortsClass = NSClassFromString(@"YTShortsPlayerViewController");
    if (shortsClass && [player.parentViewController isKindOfClass:shortsClass]) return NO;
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

static NSString *ytq_lastTickVideoId;      // video the main player showed on the last update
static CGFloat ytq_lastTickRemaining = 1e9; // seconds left in it then
static NSString *ytq_reachedEndVideoId;    // video seen at its very end (YouTube can report 0 again on its end screen)

// Called on every player time update, and twice a second from a timer as a backup (the app gets
// few updates in the background, and seeking straight to the end can skip the last ones).
// When the main video reaches its end and the queue has videos, the first queued video is opened.
static void ytq_handlePlayerTime(YTPlayerViewController *player, BOOL adOrLive, CGFloat now, CGFloat total) {
    if (!ytq_isWatchPlayer(player)) return;
    ytq_mainPlayer = player;

    YTQueueManager *manager = [YTQueueManager sharedManager];
    NSString *currentId = ytq_contentVideoId(player);
    if (currentId.length == 0) return;

    // The video YTQueue opened is playing: now it leaves the queue.
    if (manager.pendingVideoId && [currentId isEqualToString:manager.pendingVideoId]) {
        [manager confirmPlaybackOfVideoId:currentId];
        ytq_finishedVideoId = nil;
    }

    // A new video started and it's the first one in the queue (YouTube's own autoplay played it,
    // see the YTAutoplay hooks below): it leaves the queue now that it's playing.
    if (ytq_lastTickVideoId && ![ytq_lastTickVideoId isEqualToString:currentId] && !manager.pendingVideoId
        && [manager.items.firstObject[YTQueueItemVideoIdKey] isEqualToString:currentId]) {
        [manager removeItemAtIndex:0];
        ytq_finishedVideoId = nil;
        ytq_lastTickVideoId = currentId;
        ytq_lastTickRemaining = 1e9;
    }

    // A new video started right as the last one ended, and it isn't ours: YouTube's own autoplay
    // got there first (this happens in the background). Switch to the queue.
    if (ytq_lastTickVideoId && ![ytq_lastTickVideoId isEqualToString:currentId]) {
        NSString *previous = ytq_lastTickVideoId;
        BOOL previousEnded = (ytq_lastTickRemaining < 3.0 || [ytq_reachedEndVideoId isEqualToString:previous])
            && [ytq_armedVideoId isEqualToString:previous] && ![ytq_finishedVideoId isEqualToString:previous];
        ytq_reachedEndVideoId = nil;
        ytq_lastTickVideoId = currentId;
        ytq_lastTickRemaining = 1e9;
        if (previousEnded && manager.autoPlayEnabled && manager.count > 0 && !manager.pendingVideoId
            && ![manager containsVideoId:currentId]) {
            ytq_finishedVideoId = previous;
            [manager logEvent:[NSString stringWithFormat:@"YouTube started %@ after %@ ended", currentId, previous]];
            [manager playNextPreferringInApp:YES];
            return;
        }
        // We already asked for the queued video, but YouTube's "Play next" countdown started its own
        // pick first: switch to the queued one straight away.
        if ([ytq_finishedVideoId isEqualToString:previous] && manager.pendingVideoId
            && ![manager.pendingVideoId isEqualToString:currentId] && ![manager containsVideoId:currentId]) {
            [manager logEvent:[NSString stringWithFormat:@"YouTube started %@ instead of %@", currentId, manager.pendingVideoId]];
            [manager retryPendingNow];
            return;
        }
    }
    ytq_lastTickVideoId = currentId;

    if (adOrLive || total < 2.0 || now < 0) return;
    ytq_lastTickRemaining = total - now;

    // Arm once the video has played somewhere before its last few seconds, so a video that
    // opens right at its end (or a live stream sitting at its live edge) never triggers.
    if (now >= total - 1.5 && [ytq_armedVideoId isEqualToString:currentId]) ytq_reachedEndVideoId = currentId;
    if (now > 5.0 && now < total - 3.0 && [ytq_reachedEndVideoId isEqualToString:currentId]) ytq_reachedEndVideoId = nil; // really replaying

    if (now < total - 3.0) {
        ytq_armedVideoId = currentId;
        if ([ytq_finishedVideoId isEqualToString:currentId]) ytq_finishedVideoId = nil; // replayed
        return;
    }

    // Fire a moment before the end, so it runs before YouTube's own autoplay picks something else.
    if (now < total - 1.0) return;
    if (![ytq_armedVideoId isEqualToString:currentId]) return;
    if ([ytq_finishedVideoId isEqualToString:currentId]) return;
    if (!manager.autoPlayEnabled || manager.count == 0 || manager.pendingVideoId) return;
    ytq_finishedVideoId = currentId;

    // The video that just ended doesn't need to stay queued.
    while (manager.count > 0 && [manager.items.firstObject[YTQueueItemVideoIdKey] isEqualToString:currentId]) {
        [manager removeItemAtIndex:0];
    }
    // Open it with YouTube's own navigation: it works on the end screen (where a link can be
    // ignored) and replaces the "Play next" countdown at once, so no countdown is shown.
    [manager logEvent:[NSString stringWithFormat:@"end of %@ at %.1f/%.1f", currentId, now, total]];
    [manager playNextPreferringInApp:YES];
}

static void ytq_checkForVideoEnd(YTPlayerViewController *player, YTSingleVideoController *video, YTSingleVideoTime *time) {
    if (!ytq_isWatchPlayer(player)) return;
    ytq_handlePlayerTime(player, ytq_isAdOrLive(player, video), time.time, video.totalMediaTime);
}

static void ytq_pollMainPlayer(void) {
    YTQueueManager *manager = [YTQueueManager sharedManager];
    [manager checkPendingPlayback];

    YTPlayerViewController *player = ytq_mainPlayer;
    if (!ytq_isWatchPlayer(player)) return;
    if (![player respondsToSelector:@selector(currentVideoMediaTime)] || ![player respondsToSelector:@selector(currentVideoTotalMediaTime)]) return;
    if (manager.count == 0 && !manager.pendingVideoId) return;
    ytq_handlePlayerTime(player, ytq_isAdOrLive(player, nil), [player currentVideoMediaTime], [player currentVideoTotalMediaTime]);
}

// Opens a video with YouTube's own navigation, from the main player. Works with the screen off.
static BOOL ytq_openVideoInApp(NSString *videoId) {
    Class commandClass = NSClassFromString(@"YTICommand");
    Class eventClass = NSClassFromString(@"YTCommandResponderEvent");
    if (![commandClass respondsToSelector:@selector(watchNavigationEndpointWithVideoID:)]) return NO;
    if (![eventClass respondsToSelector:@selector(eventWithCommand:fromView:entry:sendClick:firstResponder:)]) return NO;

    YTPlayerViewController *player = ytq_mainPlayer;
    if (!player) return NO;
    // The event walks up YouTube's responder chain, so start it from something that is part of it.
    SEL parentResponder = NSSelectorFromString(@"parentResponder");
    id responder = nil;
    for (UIViewController *vc = player; vc && !responder; vc = vc.parentViewController) {
        if ([vc respondsToSelector:parentResponder]) responder = vc;
    }
    if (!responder) return NO;

    id command = [commandClass watchNavigationEndpointWithVideoID:videoId];
    if (!command) return NO;
    id event = [eventClass eventWithCommand:command fromView:(player.isViewLoaded ? player.view : nil) entry:nil sendClick:NO firstResponder:responder];
    if (![event respondsToSelector:@selector(send)]) return NO;
    @try {
        [event send];
    } @catch (NSException *exception) {
        return NO;
    }
    return YES;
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

    // No toast: the queue bar and the panel under the video already show the new count.
    [manager addVideoId:videoId title:nil];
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


#pragma mark - YouTube's own autoplay plays the queue

// The video YouTube's autoplay (and its "Play next" end screen countdown) should play next:
// the first queued video that isn't the one playing now. nil when the queue has nothing to give.
static id ytq_queuedAutoplayCommand(id original) {
    YTQueueManager *manager = [YTQueueManager sharedManager];
    if (!manager.autoPlayEnabled || manager.count == 0) return nil;

    Class commandClass = NSClassFromString(@"YTICommand");
    if (![commandClass respondsToSelector:@selector(watchNavigationEndpointWithVideoID:)]) return nil;
    // Only stand in for a real "next video" from YouTube, so turning YouTube's autoplay off still works.
    if (!original || ![original isKindOfClass:commandClass]) return nil;

    YTPlayerViewController *player = ytq_mainPlayer;
    NSString *currentId = player ? ytq_contentVideoId(player) : nil;
    for (NSDictionary *item in manager.items) {
        NSString *videoId = item[YTQueueItemVideoIdKey];
        if (videoId.length == 11 && ![videoId isEqualToString:currentId]) {
            return [commandClass watchNavigationEndpointWithVideoID:videoId];
        }
    }
    return nil;
}

%hook YTAutoplayAutonavController
- (id)nextEndpointForAutoplay {
    id original = %orig;
    return ytq_queuedAutoplayCommand(original) ?: original;
}
%end

%hook YTAutoplayController
- (id)autoplayEndpoint {
    id original = %orig;
    return ytq_queuedAutoplayCommand(original) ?: original;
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
// Videos listed under the player still do, and so do video lists shown on top of the player, like
// "More videos" in fullscreen: a list (collection or table view) is reached before the player's overlay.
static BOOL ytq_isInMainPlayer(UIView *view) {
    for (UIView *ancestor = view; ancestor; ancestor = ancestor.superview) {
        if ([ancestor isKindOfClass:[UICollectionView class]] || [ancestor isKindOfClass:[UITableView class]]) return NO;
        NSString *name = NSStringFromClass([ancestor class]);
        if ([name containsString:@"CollectionView"] || [name containsString:@"Engagement"]
            || [name containsString:@"RelatedVideos"] || [name containsString:@"Endscreen"]) return NO;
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
    if (!videoId) {
        UIView *touched = ytq_touchedView;
        NSMutableArray *names = [NSMutableArray array];
        for (UIView *ancestor = touched; ancestor && names.count < 8; ancestor = ancestor.superview) {
            [names addObject:NSStringFromClass([ancestor class])];
        }
        [[YTQueueManager sharedManager] logEvent:[NSString stringWithFormat:@"menu %@: no video found (%@)",
            NSStringFromClass([sheet class]), [names componentsJoinedByString:@" < "]]];
        return nil;
    }
    ytq_touchTime = 0;

    return [actionClass actionWithTitle:@"Add to YTQueue" iconImage:ytq_menuIcon() style:0 handler:^(YTActionSheetAction *action) {
        // No toast: the queue bar and the panel under the video already show the new count.
        [[YTQueueManager sharedManager] addVideoId:videoId title:nil];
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

// Another way to open the queue from anywhere.
- (void)motionEnded:(UIEventSubtype)motion withEvent:(UIEvent *)event {
    %orig;
    if (motion == UIEventSubtypeMotionShake && [YTQueueManager sharedManager].shakeToOpenEnabled) {
        [[YTQueueManager sharedManager] presentQueue];
    }
}
%end

#pragma mark - Queue button on the player (works in full screen too)

static NSInteger const kYTQueuePlayerButtonTag = 0x59545150; // "YTQP"
static void *kYTQueuePlayerButtonSpotKey = &kYTQueuePlayerButtonSpotKey; // per overlay: @[size, frame]

static BOOL ytq_isLiveView(UIView *view) {
    return view && !view.hidden && view.alpha > 0.05 && !CGRectIsEmpty(view.bounds);
}

// The controls in the player's top-right corner (autoplay switch, cast, captions, settings),
// as one rectangle in the overlay's coordinates. Titles and other labels are left out.
static CGRect ytq_topRightClusterFrame(UIView *overlay) {
    CGFloat width = CGRectGetWidth(overlay.bounds);
    CGRect cluster = CGRectNull;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithArray:overlay.subviews];
    NSUInteger budget = 400;
    while (queue.count > 0 && budget-- > 0) {
        UIView *view = queue.firstObject;
        [queue removeObjectAtIndex:0];
        if (!ytq_isLiveView(view) || view.tag == kYTQueuePlayerButtonTag) continue;
        if ([view isKindOfClass:[UILabel class]]) continue;
        CGRect frame = [view convertRect:view.bounds toView:overlay];
        BOOL controlSized = CGRectGetWidth(frame) <= 90.0 && CGRectGetHeight(frame) >= 16.0 && CGRectGetHeight(frame) <= 70.0;
        BOOL inCorner = CGRectGetMaxY(frame) < 110.0 && CGRectGetMinX(frame) > width * 0.45;
        if (controlSized && inCorner && ([view isKindOfClass:[UIControl class]] || view.subviews.count == 0 || [view isKindOfClass:[UIImageView class]])) {
            cluster = CGRectUnion(cluster, frame);
            if ([view isKindOfClass:[UIControl class]]) continue;
        }
        [queue addObjectsFromArray:view.subviews];
    }
    return cluster;
}

// The full-screen action bar (like, dislike, comments, save, share, …) as a rectangle in the
// overlay's coordinates, or CGRectNull when it isn't on screen.
static CGRect ytq_fullscreenActionBarFrame(UIView *overlay) {
    UIWindow *window = overlay.window;
    if (!window) return CGRectNull;
    UIView *root = overlay;
    for (int i = 0; i < 8 && root.superview && root.superview != window; i++) root = root.superview;

    CGRect bar = CGRectNull;
    CGFloat height = CGRectGetHeight(window.bounds);
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    NSUInteger budget = 1500;
    while (queue.count > 0 && budget-- > 0) {
        UIView *view = queue.firstObject;
        [queue removeObjectAtIndex:0];
        if (!ytq_isLiveView(view) || view.tag == kYTQueuePlayerButtonTag) continue;
        NSString *name = NSStringFromClass([view class]);
        if ([name containsString:@"FullscreenEngagementActionBar"] || [name containsString:@"FullscreenActions"]) {
            CGRect frame = [view convertRect:view.bounds toView:window];
            // Only the bar on the left (like, comments, share); YouTube's buttons on the right
            // (play next, cast to TV) can use the same classes.
            if (CGRectGetMinY(frame) > height * 0.6 && CGRectGetHeight(frame) < 120.0
                && CGRectGetMinX(frame) < CGRectGetWidth(window.bounds) * 0.4 && CGRectGetMaxX(frame) < CGRectGetWidth(window.bounds) * 0.6) {
                bar = CGRectUnion(bar, frame);
                continue;
            }
        }
        [queue addObjectsFromArray:view.subviews];
    }
    if (CGRectIsNull(bar)) return bar;
    return [window convertRect:bar toView:overlay];
}

static void *kYTQueuePlayerButtonReferenceKey = &kYTQueuePlayerButtonReferenceKey; // per overlay: weak box
static NSHashTable<UIView *> *ytq_overlaysWithButton;

@interface YTQueueWeakBox : NSObject
@property (nonatomic, weak) UIView *view;
@end
@implementation YTQueueWeakBox
@end

// The big play/pause button in the middle of the player: YouTube shows and hides it with the rest
// of the controls, in full screen too, so the queue button copies whether it is showing.
static UIView *ytq_centerPlayerControl(UIView *overlay) {
    CGRect bounds = overlay.bounds;
    CGPoint center = CGPointMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds));
    UIView *best = nil;
    CGFloat bestDistance = CGFLOAT_MAX;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithArray:overlay.subviews];
    NSUInteger budget = 400;
    while (queue.count > 0 && budget-- > 0) {
        UIView *view = queue.firstObject;
        [queue removeObjectAtIndex:0];
        if (view.tag == kYTQueuePlayerButtonTag) continue;
        if ([view isKindOfClass:[UIControl class]]) {
            CGRect frame = [view convertRect:view.bounds toView:overlay];
            CGFloat side = MAX(CGRectGetWidth(frame), CGRectGetHeight(frame));
            CGFloat distance = hypot(CGRectGetMidX(frame) - center.x, CGRectGetMidY(frame) - center.y);
            if (side >= 30.0 && side <= 140.0 && distance < MIN(CGRectGetWidth(bounds), CGRectGetHeight(bounds)) * 0.25 && distance < bestDistance) {
                best = view;
                bestDistance = distance;
            }
            continue;
        }
        [queue addObjectsFromArray:view.subviews];
    }
    return best;
}

// How visible a view is on screen, counting the alpha and hidden flag of each parent up to `top`.
static CGFloat ytq_visibleAlpha(UIView *view, UIView *top) {
    if (!view || !view.window) return 0;
    CGFloat alpha = 1.0;
    for (UIView *v = view; v; v = v.superview) {
        if (v.hidden) return 0;
        alpha *= v.alpha;
        if (v == top) break;
    }
    return alpha;
}

static BOOL ytq_controlsShowing(YTMainAppControlsOverlayView *overlay) {
    if ([overlay respondsToSelector:@selector(isOverlayVisible)] && ![overlay isOverlayVisible]) return NO;
    YTQueueWeakBox *box = objc_getAssociatedObject(overlay, kYTQueuePlayerButtonReferenceKey);
    UIView *reference = box.view;
    if (!reference || ![reference isDescendantOfView:overlay]) {
        reference = ytq_centerPlayerControl(overlay);
        if (!box) {
            box = [YTQueueWeakBox new];
            objc_setAssociatedObject(overlay, kYTQueuePlayerButtonReferenceKey, box, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        box.view = reference;
    }
    if (!reference) return YES; // nothing to copy: go by isOverlayVisible alone
    return ytq_visibleAlpha(reference, overlay) > 0.3;
}

static void ytq_syncPlayerQueueButtonVisibility(YTMainAppControlsOverlayView *overlay, BOOL animated) {
    UIButton *button = overlay.ytq_queueButton;
    if (!button || button.hidden || button.superview != overlay) return;
    CGFloat target = ytq_controlsShowing(overlay) ? 1.0 : 0.0;
    if (fabs(button.alpha - target) < 0.01) return;
    if (animated) [UIView animateWithDuration:0.15 animations:^{ button.alpha = target; }];
    else button.alpha = target;
}

static void ytq_layoutPlayerQueueButton(YTMainAppControlsOverlayView *overlay) {
    UIButton *button = overlay.ytq_queueButton;
    YTPlayerViewController *player = nil;
    @try { player = [overlay valueForKey:@"playerViewController"]; } @catch (NSException *e) {}
    BOOL wanted = [YTQueueManager sharedManager].showPlayerButtonEnabled
        && (!player || ytq_isMainWatchPlayer(player) || player == ytq_mainPlayer);

    if (!wanted || !overlay.window) {
        button.hidden = YES;
        return;
    }

    if (!button) {
        button = [UIButton buttonWithType:UIButtonTypeSystem];
        button.tag = kYTQueuePlayerButtonTag;
        UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightSemibold];
        [button setImage:[UIImage systemImageNamed:@"list.bullet" withConfiguration:config] forState:UIControlStateNormal];
        button.tintColor = [UIColor whiteColor];
        button.layer.cornerRadius = 22.0;
        button.accessibilityLabel = @"YTQueue";
        [button addTarget:[YTQueueManager sharedManager] action:@selector(presentQueue) forControlEvents:UIControlEventTouchUpInside];
        overlay.ytq_queueButton = button;
    }

    CGRect bounds = overlay.bounds;
    BOOL fullscreen = CGRectGetWidth(bounds) > CGRectGetHeight(bounds) && CGRectGetWidth(bounds) >= CGRectGetWidth(overlay.window.bounds) - 1.0;
    CGFloat size = 44.0;
    CGRect frame = CGRectNull;
    BOOL controlsShowing = ytq_controlsShowing(overlay);

    // Work the spot out once for each player size (portrait, full screen) while the controls show,
    // then keep it, so it doesn't move each time the controls come and go.
    NSArray<NSValue *> *saved = objc_getAssociatedObject(overlay, kYTQueuePlayerButtonSpotKey);
    if (saved.count == 2 && CGSizeEqualToSize(saved[0].CGSizeValue, bounds.size)) {
        frame = saved[1].CGRectValue;
    } else if (!controlsShowing && button.superview == overlay && !button.hidden) {
        frame = button.frame; // wait for the controls to show before working it out
    }
    BOOL computed = CGRectIsNull(frame);
    BOOL usedBar = NO;

    if (computed && fullscreen) {
        // Its own round button right after the action bar, in the empty space before "More videos".
        CGRect bar = ytq_fullscreenActionBarFrame(overlay);
        CGRect candidate = CGRectIsNull(bar) ? CGRectNull : CGRectMake(CGRectGetMaxX(bar) + 12.0, CGRectGetMidY(bar) - size / 2.0, size, size);
        // Outside the overlay a button shows but gets no taps, so only use the spot when it fits.
        if (!CGRectIsNull(bar) && CGRectContainsRect(bounds, candidate) && CGRectGetMaxX(candidate) < CGRectGetWidth(bounds) * 0.7) {
            frame = candidate;
            usedBar = YES;
        }
    }

    if (CGRectIsNull(frame)) {
        // Its own spot left of the top-right controls, with a gap so it doesn't touch them.
        CGRect cluster = ytq_topRightClusterFrame(overlay);
        if (!CGRectIsNull(cluster)) {
            frame = CGRectMake(CGRectGetMinX(cluster) - 16.0 - size, CGRectGetMidY(cluster) - size / 2.0, size, size);
        } else {
            frame = CGRectMake(CGRectGetWidth(bounds) - 220.0, 8.0, size, size);
        }
    }
    // In full screen, keep trying until the action bar is found, since it can lay out a bit later.
    if (computed && controlsShowing && (!fullscreen || usedBar)) {
        objc_setAssociatedObject(overlay, kYTQueuePlayerButtonSpotKey,
            @[[NSValue valueWithCGSize:bounds.size], [NSValue valueWithCGRect:frame]], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    BOOL round = fullscreen && CGRectGetMinY(frame) > CGRectGetHeight(bounds) * 0.5;
    button.backgroundColor = round ? [UIColor colorWithWhite:0.15 alpha:0.75] : [UIColor clearColor];
    button.layer.shadowColor = [UIColor blackColor].CGColor;
    button.layer.shadowOpacity = round ? 0.0 : 0.4;
    button.layer.shadowRadius = 2.0;
    button.layer.shadowOffset = CGSizeZero;

    if (button.superview != overlay) {
        [button removeFromSuperview];
        [overlay addSubview:button];
    }
    if (!CGRectEqualToRect(button.frame, frame)) button.frame = frame;
    button.hidden = NO;
    button.alpha = controlsShowing ? 1.0 : 0.0;
    [overlay bringSubviewToFront:button];
    if (!ytq_overlaysWithButton) ytq_overlaysWithButton = [NSHashTable weakObjectsHashTable];
    [ytq_overlaysWithButton addObject:overlay];
}

%hook YTMainAppControlsOverlayView
%property (nonatomic, strong) UIButton *ytq_queueButton;

- (void)layoutSubviews {
    %orig;
    ytq_layoutPlayerQueueButton(self);
}

- (void)setOverlayVisible:(BOOL)visible {
    %orig;
    ytq_syncPlayerQueueButtonVisibility(self, YES);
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

    // Newer YouTube versions shrink the player itself into a floating mini player in a corner.
    // Keep the bar above it so neither covers the other.
    YTPlayerViewController *player = ytq_mainPlayer;
    UIView *playerView = player.isViewLoaded ? player.view : nil;
    if (ytq_isShowing(playerView) && playerView.window == host.window) {
        CGRect playerFrame = [playerView convertRect:playerView.bounds toView:host];
        BOOL floating = CGRectGetWidth(playerFrame) < CGRectGetWidth(host.bounds) * 0.75
            && CGRectGetMaxY(playerFrame) > CGRectGetHeight(host.bounds) * 0.5;
        if (floating && CGRectGetMinY(playerFrame) - 8.0 < bottom) bottom = CGRectGetMinY(playerFrame) - 8.0;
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

#pragma mark - Queue panel under the player on the watch page

static __weak UIView *ytq_watchView;
static YTQueuePanel *ytq_watchPanel;
static void *kYTQueueShiftKey = &kYTQueueShiftKey; // per content view: @[base frame, frame we set]

static UIView *ytq_playerViewIn(UIView *watch) {
    YTPlayerViewController *player = ytq_mainPlayer;
    if (player.isViewLoaded && player.view.superview == watch) return player.view;
    for (UIView *view in watch.subviews) {
        if ([NSStringFromClass([view class]) containsString:@"PlayerView"]) return view;
    }
    return nil;
}

// Moves a view of the watch page down by `offset` (0 puts it back), remembering where YouTube put it.
// Returns YES when the view starts right at the bottom of the player.
static BOOL ytq_shiftContentView(UIView *view, CGFloat playerBottom, CGFloat offset) {
    NSArray<NSValue *> *saved = objc_getAssociatedObject(view, kYTQueueShiftKey);
    CGRect current = view.frame;
    CGRect base = current;
    BOOL ours = saved.count == 2 && CGRectEqualToRect(current, saved[1].CGRectValue);
    if (ours) base = saved[0].CGRectValue;

    if (fabs(CGRectGetMinY(base) - playerBottom) > 1.5 || CGRectGetHeight(base) <= offset + 100) {
        if (ours) view.frame = base;
        objc_setAssociatedObject(view, kYTQueueShiftKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return NO;
    }

    if (offset <= 0) {
        if (ours) view.frame = base;
        objc_setAssociatedObject(view, kYTQueueShiftKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return YES;
    }

    CGRect shifted = base;
    shifted.origin.y += offset;
    shifted.size.height -= offset;
    if (!CGRectEqualToRect(current, shifted)) view.frame = shifted;
    objc_setAssociatedObject(view, kYTQueueShiftKey, @[[NSValue valueWithCGRect:base], [NSValue valueWithCGRect:shifted]], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return YES;
}

static void ytq_layoutWatchPanelNow(UIView *watch);

static void ytq_layoutWatchPanel(UIView *watch) {
    static BOOL busy = NO;
    if (!watch || busy) return;
    busy = YES;
    ytq_layoutWatchPanelNow(watch);
    busy = NO;
}

static void *kYTQueueInsetKey = &kYTQueueInsetKey; // per scroll view: @[inset we added, top inset we set]
static __weak UIScrollView *ytq_insetScrollView;

// Gives a scroll view `extra` points of empty space at the top of its content (0 takes ours away),
// so its content starts below the panel instead of under it.
static void ytq_setExtraTopInset(UIScrollView *scrollView, CGFloat extra) {
    if (!scrollView) return;
    NSArray<NSNumber *> *saved = objc_getAssociatedObject(scrollView, kYTQueueInsetKey);
    UIEdgeInsets inset = scrollView.contentInset;
    CGFloat added = 0;
    // If YouTube changed the inset since we last set it, its new value is the base.
    if (saved.count == 2 && fabs(inset.top - saved[1].doubleValue) < 0.5) added = saved[0].doubleValue;
    CGFloat base = inset.top - added;
    if (fabs(added - extra) < 0.5) return;

    BOOL atTop = scrollView.contentOffset.y <= -inset.top + 1.0;
    inset.top = base + extra;
    scrollView.contentInset = inset;
    UIEdgeInsets indicators = scrollView.verticalScrollIndicatorInsets;
    indicators.top = MAX(0, indicators.top - added + extra);
    scrollView.verticalScrollIndicatorInsets = indicators;
    if (atTop) scrollView.contentOffset = CGPointMake(scrollView.contentOffset.x, -inset.top);

    if (extra > 0) objc_setAssociatedObject(scrollView, kYTQueueInsetKey, @[@(extra), @(inset.top)], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    else objc_setAssociatedObject(scrollView, kYTQueueInsetKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// Finds the watch page's main scroll view (video info, comments, related videos) under the player.
static UIScrollView *ytq_contentScrollView(UIView *watch, UIView *player, CGFloat playerBottom, UIView **topLevel) {
    UIScrollView *best = nil;
    CGFloat bestArea = 0;
    UIView *bestTop = nil;
    CGFloat watchWidth = CGRectGetWidth(watch.bounds);
    for (UIView *child in watch.subviews) {
        if (child == player || child == ytq_watchPanel || !ytq_isShowing(child)) continue;
        if (child == (UIView *)[YTQueueSheet existingSheet]) continue; // the queue panel's own list
        NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:child];
        NSMutableArray<NSNumber *> *depths = [NSMutableArray arrayWithObject:@0];
        NSUInteger budget = 300;
        while (queue.count > 0 && budget-- > 0) {
            UIView *view = queue.firstObject; [queue removeObjectAtIndex:0];
            NSInteger depth = depths.firstObject.integerValue; [depths removeObjectAtIndex:0];
            if (!ytq_isShowing(view)) continue;
            if ([view isKindOfClass:[UIScrollView class]]) {
                CGRect frame = [view convertRect:view.bounds toView:watch];
                UIScrollView *scrollView = (UIScrollView *)view;
                BOOL vertical = scrollView.contentSize.height > CGRectGetHeight(scrollView.bounds) * 0.5 || scrollView.alwaysBounceVertical;
                if (vertical && fabs(CGRectGetWidth(frame) - watchWidth) < 2.0
                    && CGRectGetMinY(frame) <= playerBottom + 2.0 && CGRectGetMaxY(frame) > playerBottom + 200.0) {
                    CGFloat area = CGRectGetWidth(frame) * CGRectGetHeight(frame);
                    if (area > bestArea) { bestArea = area; best = scrollView; bestTop = child; }
                }
                continue; // don't look inside scroll views (cells, carousels)
            }
            if (depth >= 6) continue;
            for (UIView *sub in view.subviews) { [queue addObject:sub]; [depths addObject:@(depth + 1)]; }
        }
    }
    if (topLevel) *topLevel = bestTop;
    return best;
}

static void ytq_layoutWatchPanelNow(UIView *watch) {
    YTQueueManager *manager = [YTQueueManager sharedManager];
    UIView *player = ytq_playerViewIn(watch);
    CGRect bounds = watch.bounds;
    CGRect playerFrame = player ? player.frame : CGRectZero;

    // Only in the normal portrait watch page: full-width player at the top with room under it.
    BOOL normal = player && ytq_isShowing(player) && watch.window
        && CGRectGetWidth(bounds) < CGRectGetHeight(bounds)
        && fabs(CGRectGetWidth(playerFrame) - CGRectGetWidth(bounds)) < 1.0
        && fabs(CGRectGetMinX(playerFrame)) < 1.0
        && CGRectGetMinY(playerFrame) > -1.0 && CGRectGetMinY(playerFrame) < 160.0
        && CGRectGetMaxY(playerFrame) + 200.0 < CGRectGetHeight(bounds);
    BOOL wanted = manager.showWatchPanelEnabled && manager.count > 0 && normal;

    if (wanted && !ytq_watchPanel) {
        ytq_watchPanel = [[YTQueuePanel alloc] initWithFrame:CGRectZero];
        ytq_watchPanel.heightDidChange = ^{
            UIView *current = ytq_watchView;
            [UIView animateWithDuration:0.2 animations:^{
                ytq_layoutWatchPanel(current);
            }];
        };
    }
    if (wanted) [ytq_watchPanel reloadFromQueue];
    CGFloat height = wanted ? [ytq_watchPanel preferredHeight] : 0.0;
    CGFloat playerBottom = CGRectGetMaxY(playerFrame);

    UIView *topShifted = nil;
    UIView *queueSheet = [YTQueueSheet existingSheet];
    for (UIView *view in watch.subviews) {
        // The queue panel also starts right under the player; it places itself, so leave it alone.
        if (view == player || view == ytq_watchPanel || (queueSheet && view == queueSheet)) continue;
        if (!player) {
            // Nothing to measure against: just put back anything we moved.
            NSArray<NSValue *> *saved = objc_getAssociatedObject(view, kYTQueueShiftKey);
            if (saved.count == 2 && CGRectEqualToRect(view.frame, saved[1].CGRectValue)) view.frame = saved[0].CGRectValue;
            objc_setAssociatedObject(view, kYTQueueShiftKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            continue;
        }
        if (ytq_shiftContentView(view, playerBottom, height) && !view.hidden) topShifted = view;
    }

    // When YouTube's content doesn't sit right under the player as its own view (it often starts
    // behind the player and scrolls under it), push the content down with the scroll view's inset.
    UIView *insetTop = nil;
    UIScrollView *scrollView = nil;
    if (player && !topShifted) scrollView = ytq_contentScrollView(watch, player, playerBottom, &insetTop);
    UIScrollView *previous = ytq_insetScrollView;
    if (previous && previous != scrollView) ytq_setExtraTopInset(previous, 0);
    if (scrollView) {
        ytq_setExtraTopInset(scrollView, height);
        ytq_insetScrollView = height > 0 ? scrollView : nil;
    } else {
        ytq_insetScrollView = nil;
    }

    if (!wanted) {
        ytq_watchPanel.hidden = YES;
        return;
    }

    UIView *below = topShifted ?: insetTop;
    if (ytq_watchPanel.superview != watch) [ytq_watchPanel removeFromSuperview];
    if (below) [watch insertSubview:ytq_watchPanel aboveSubview:below];
    else if (ytq_watchPanel.superview != watch) [watch insertSubview:ytq_watchPanel belowSubview:player];

    CGRect frame = CGRectMake(CGRectGetMinX(playerFrame), playerBottom, CGRectGetWidth(playerFrame), height);
    if (!CGRectEqualToRect(ytq_watchPanel.frame, frame)) ytq_watchPanel.frame = frame;
    ytq_watchPanel.hidden = NO;
}

%hook YTWatchView
- (void)layoutSubviews {
    %orig;
    ytq_watchView = self;
    ytq_layoutWatchPanel(self);
    YTQueueSheet *sheet = [YTQueueSheet existingSheet];
    if (sheet.showing && sheet.hostView == self) [sheet relayout];
}
%end

// ---------------------------------------------------------------------------------------------
// The queue panel: slides up from the bottom to just under the playing video, like YouTube's queue.

static UIViewController *ytq_viewControllerOf(UIView *view) {
    UIResponder *responder = view;
    while (responder) {
        if ([responder isKindOfClass:[UIViewController class]]) return (UIViewController *)responder;
        responder = responder.nextResponder;
    }
    return nil;
}

// Where the queue panel goes in `host`, or CGRectNull when it should close.
static CGRect ytq_queueSheetFrame(UIView *host) {
    if (!host.window || !ytq_isShowing(host)) return CGRectNull;
    CGRect bounds = host.bounds;
    CGFloat width = CGRectGetWidth(bounds);
    CGFloat height = CGRectGetHeight(bounds);
    UIEdgeInsets safe = host.safeAreaInsets;

    if (host == ytq_watchView) {
        UIView *player = ytq_playerViewIn(host);
        if (!player || !ytq_isShowing(player)) return CGRectNull;
        // The watch page shrinks into the mini player: close with it.
        CGRect inWindow = [host convertRect:bounds toView:nil];
        CGRect windowBounds = host.window.bounds;
        if (CGRectGetWidth(inWindow) < CGRectGetWidth(windowBounds) * 0.75 ||
            CGRectGetMinY(inWindow) > CGRectGetHeight(windowBounds) * 0.4) return CGRectNull;
        CGRect playerFrame = player.frame;
        if (CGRectGetWidth(playerFrame) < width * 0.75) return CGRectNull;

        if (width > height) {
            // Landscape and full screen: a side panel on the right, the video stays visible on the left.
            CGFloat panelWidth = MIN(420.0, floor(width * 0.45));
            return CGRectMake(width - panelWidth - safe.right, 8.0, panelWidth, height - 8.0);
        }
        CGFloat top = CGRectGetMaxY(playerFrame);
        if (top > height - 240.0) top = floor(height * 0.4); // tall full screen video
        return CGRectMake(0, top, width, height - top);
    }

    if (width > height) {
        CGFloat panelWidth = MIN(420.0, floor(width * 0.45));
        return CGRectMake(width - panelWidth - safe.right, 8.0, panelWidth, height - 8.0);
    }
    CGFloat top = MAX(safe.top + 56.0, floor(height * 0.3));
    return CGRectMake(0, top, width, height - top);
}

static BOOL ytq_presentQueueSheet(void) {
    YTQueueSheet *sheet = [YTQueueSheet sharedSheet];
    sheet.frameProvider = ^CGRect(UIView *host) { return ytq_queueSheetFrame(host); };

    UIView *host = nil;
    UIViewController *parent = nil;
    UIView *watch = ytq_watchView;
    if (watch && !CGRectIsNull(ytq_queueSheetFrame(watch))) {
        host = watch;
        parent = ytq_viewControllerOf(watch);
        sheet.staysOpenWhilePlaying = YES;
    } else {
        UIViewController *top = [YTQueueManager topViewController];
        if (!top || !top.isViewLoaded || !top.view.window) return NO;
        host = top.view;
        parent = top;
        sheet.staysOpenWhilePlaying = NO;
        if (CGRectIsNull(ytq_queueSheetFrame(host))) return NO;
    }
    [sheet showInView:host parentViewController:parent];
    return sheet.showing;
}

#pragma mark - End of video: seeking to the end and the "Play next" end screen

static NSTimeInterval ytq_lastAdvanceTime;

// Moves on to the first queued video now, if the queue has one to play. Returns YES when the
// queue takes over (or is already opening a video), so YouTube's own next step can be skipped.
static BOOL ytq_advanceQueueNow(YTPlayerViewController *player, NSString *reason) {
    YTQueueManager *manager = [YTQueueManager sharedManager];
    if (!manager.autoPlayEnabled) return NO;
    if (manager.pendingVideoId) {
        [manager logEvent:[NSString stringWithFormat:@"%@: already opening %@", reason, manager.pendingVideoId]];
        return YES;
    }
    if (manager.count == 0) return NO;

    NSString *currentId = player ? ytq_contentVideoId(player) : nil;
    NSUInteger playable = 0;
    for (NSDictionary *item in manager.items) {
        if (![item[YTQueueItemVideoIdKey] isEqualToString:currentId]) playable++;
    }
    if (playable == 0) return NO;

    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (now - ytq_lastAdvanceTime < 2.0) return YES; // the same end reported twice
    ytq_lastAdvanceTime = now;

    [manager logEvent:[NSString stringWithFormat:@"%@ (%@)", reason, currentId ?: @"?"]];
    if (currentId) ytq_finishedVideoId = currentId;
    while (manager.count > 0 && [manager.items.firstObject[YTQueueItemVideoIdKey] isEqualToString:currentId]) {
        [manager removeItemAtIndex:0];
    }
    return [manager playNextPreferringInApp:YES];
}

// A seek on the watch player to its last second, while the queue has videos: open the queue
// instead, before YouTube reaches its end screen. Returns YES when the seek should be skipped.
static BOOL ytq_handleSeek(id object, CGFloat time, NSString *method) {
    YTPlayerViewController *player = (YTPlayerViewController *)object;
    if (!ytq_isWatchPlayer(player)) return NO;
    YTQueueManager *manager = [YTQueueManager sharedManager];
    if (!manager.autoPlayEnabled || (manager.count == 0 && !manager.pendingVideoId)) return NO;
    if ([player respondsToSelector:@selector(isPlayingAd)] && [player isPlayingAd]) return NO;
    if (![player respondsToSelector:@selector(currentVideoTotalMediaTime)]) return NO;

    CGFloat total = [player currentVideoTotalMediaTime];
    [manager logEvent:[NSString stringWithFormat:@"%@ %.1f of %.1f", method, time, total]];
    if (total < 10.0 || time < total - 1.0) return NO;
    if (ytq_isAdOrLive(player, nil)) return NO;
    return ytq_advanceQueueNow(player, @"seek to end");
}

static NSMutableDictionary<NSString *, NSValue *> *ytq_originalIMPs;

static IMP ytq_originalIMP(Class cls, SEL selector) {
    return [ytq_originalIMPs[[NSString stringWithFormat:@"%@ %@", NSStringFromClass(cls), NSStringFromSelector(selector)]] pointerValue];
}

// Swaps in a replacement only when the method exists and its argument types are exactly the ones
// given (for example "d" or "di"), so a YouTube update that changes a method never gets called wrongly.
static BOOL ytq_swizzle(NSString *className, NSString *selectorName, const char *returnType, const char *argumentTypes, id block) {
    YTQueueManager *manager = [YTQueueManager sharedManager];
    Class cls = NSClassFromString(className);
    SEL selector = NSSelectorFromString(selectorName);
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    if (!method) {
        [manager logEvent:[NSString stringWithFormat:@"hook: %@ %@ not found", className, selectorName]];
        return NO;
    }

    char type[32] = {0};
    method_getReturnType(method, type, sizeof(type));
    BOOL matches = strcmp(type, returnType) == 0;
    unsigned int count = method_getNumberOfArguments(method);
    size_t expected = strlen(argumentTypes);
    if (count != expected + 2) matches = NO;
    NSMutableString *found = [NSMutableString stringWithUTF8String:type];
    for (unsigned int i = 2; i < count; i++) {
        method_getArgumentType(method, i, type, sizeof(type));
        [found appendFormat:@",%s", type];
        if (i - 2 < expected && !(strlen(type) == 1 && type[0] == argumentTypes[i - 2])) matches = NO;
    }
    if (!matches) {
        [manager logEvent:[NSString stringWithFormat:@"hook: %@ %@ skipped (%@)", className, selectorName, found]];
        return NO;
    }

    // Keep the class's own implementation (or its superclass's) to call through.
    IMP original = method_getImplementation(method);
    if (!ytq_originalIMPs) ytq_originalIMPs = [NSMutableDictionary dictionary];
    ytq_originalIMPs[[NSString stringWithFormat:@"%@ %@", className, selectorName]] = [NSValue valueWithPointer:(const void *)original];
    IMP replacement = imp_implementationWithBlock(block);
    if (!class_addMethod(cls, selector, replacement, method_getTypeEncoding(method))) {
        method_setImplementation(method, replacement);
    }
    [manager logEvent:[NSString stringWithFormat:@"hook: %@ %@ on", className, selectorName]];
    return YES;
}

static void ytq_installEndOfVideoHooks(void) {
    Class playerClass = NSClassFromString(@"YTPlayerViewController");

    // Seeking the timeline to the end.
    ytq_swizzle(@"YTPlayerViewController", @"seekToTime:", "v", "d", ^(id object, double time) {
        if (ytq_handleSeek(object, time, @"seekToTime")) return;
        ((void (*)(id, SEL, double))ytq_originalIMP(playerClass, @selector(seekToTime:)))(object, @selector(seekToTime:), time);
    });
    ytq_swizzle(@"YTPlayerViewController", @"scrubToTime:", "v", "d", ^(id object, double time) {
        if (ytq_handleSeek(object, time, @"scrubToTime")) return;
        ((void (*)(id, SEL, double))ytq_originalIMP(playerClass, @selector(scrubToTime:)))(object, @selector(scrubToTime:), time);
    });
    SEL seekSource = NSSelectorFromString(@"seekToTime:seekSource:");
    if (!ytq_swizzle(@"YTPlayerViewController", @"seekToTime:seekSource:", "v", "di", ^(id object, double time, int source) {
        if (ytq_handleSeek(object, time, @"seekToTime:seekSource")) return;
        ((void (*)(id, SEL, double, int))ytq_originalIMP(playerClass, seekSource))(object, seekSource, time, source);
    })) {
        ytq_swizzle(@"YTPlayerViewController", @"seekToTime:seekSource:", "v", "dq", ^(id object, double time, long long source) {
            if (ytq_handleSeek(object, time, @"seekToTime:seekSource")) return;
            ((void (*)(id, SEL, double, long long))ytq_originalIMP(playerClass, seekSource))(object, seekSource, time, source);
        });
    }
    SEL seekTolerance = NSSelectorFromString(@"seekToTime:toleranceBefore:toleranceAfter:seekSource:");
    if (!ytq_swizzle(@"YTPlayerViewController", @"seekToTime:toleranceBefore:toleranceAfter:seekSource:", "v", "dddi",
                     ^(id object, double time, double before, double after, int source) {
        if (ytq_handleSeek(object, time, @"seekToTime:tolerance")) return;
        ((void (*)(id, SEL, double, double, double, int))ytq_originalIMP(playerClass, seekTolerance))(object, seekTolerance, time, before, after, source);
    })) {
        ytq_swizzle(@"YTPlayerViewController", @"seekToTime:toleranceBefore:toleranceAfter:seekSource:", "v", "dddq",
                    ^(id object, double time, double before, double after, long long source) {
            if (ytq_handleSeek(object, time, @"seekToTime:tolerance")) return;
            ((void (*)(id, SEL, double, double, double, long long))ytq_originalIMP(playerClass, seekTolerance))(object, seekTolerance, time, before, after, source);
        });
    }

    // The "Play next" end screen: when the video finishes, YouTube starts its countdown here.
    // While the queue has videos, the countdown isn't started and the queue plays instead.
    Class endscreenClass = NSClassFromString(@"YTAutonavEndscreenController");
    ytq_swizzle(@"YTAutonavEndscreenController", @"videoDidFinish", "v", "", ^(id object) {
        YTPlayerViewController *player = ytq_mainPlayer;
        if (ytq_isWatchPlayer(player) && ytq_advanceQueueNow(player, @"end screen")) return;
        [[YTQueueManager sharedManager] logEvent:@"end screen: YouTube's countdown"];
        ((void (*)(id, SEL))ytq_originalIMP(endscreenClass, @selector(videoDidFinish)))(object, @selector(videoDidFinish));
    });

    // If YouTube's own next step still runs, have it pick the queued video.
    Class autonavClass = NSClassFromString(@"YTAutoplayAutonavController");
    ytq_swizzle(@"YTAutoplayAutonavController", @"autonavEndpoint", "@", "", ^id(id object) {
        id original = ((id (*)(id, SEL))ytq_originalIMP(autonavClass, @selector(autonavEndpoint)))(object, @selector(autonavEndpoint));
        return ytq_queuedAutoplayCommand(original) ?: original;
    });
    ytq_swizzle(@"YTAutoplayAutonavController", @"nextEndpointForAutonav", "@", "", ^id(id object) {
        id original = ((id (*)(id, SEL))ytq_originalIMP(autonavClass, @selector(nextEndpointForAutonav)))(object, @selector(nextEndpointForAutonav));
        return ytq_queuedAutoplayCommand(original) ?: original;
    });
}

%ctor {
    ytq_installEndOfVideoHooks();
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

    [YTQueueManager sharedManager].inAppPlayHandler = ^BOOL(NSString *videoId) {
        return ytq_openVideoInApp(videoId);
    };

    [YTQueueManager sharedManager].sheetPresenter = ^BOOL {
        return ytq_presentQueueSheet();
    };

    // Build the queue panel and load thumbnails shortly after launch, so the first open is instant.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [YTQueueSheet sharedSheet];
        [[YTQueueManager sharedManager] prefetchThumbnails];
    });

    // Backup end check, and retries for a queued video that didn't open.
    [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *timer) {
        ytq_pollMainPlayer();
    }];

    [[NSNotificationCenter defaultCenter] addObserverForName:YTQueueDidChangeNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
        ytq_layoutQueueBar();
        ytq_layoutWatchPanel(ytq_watchView);
    }];

    // The player's controls fade in and out without always telling the overlay, so the queue
    // button checks a few times a second whether the play/pause button is showing.
    [NSTimer scheduledTimerWithTimeInterval:0.15 repeats:YES block:^(NSTimer *timer) {
        for (UIView *overlay in ytq_overlaysWithButton.allObjects) {
            if (overlay.window) ytq_syncPlayerQueueButtonVisibility((YTMainAppControlsOverlayView *)overlay, YES);
        }
        // Follow the video when it moves, and close with it when it shrinks to the mini player.
        YTQueueSheet *sheet = [YTQueueSheet existingSheet];
        if (sheet.showing) [sheet relayout];
    }];

    // The mini player can open or close without the tab bar laying out again, so check now and then.
    [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *timer) {
        if ([YTQueueManager sharedManager].count > 0 || (ytq_queueBar && !ytq_queueBar.hidden)) ytq_layoutQueueBar();
        if ([YTQueueManager sharedManager].count > 0 || (ytq_watchPanel && !ytq_watchPanel.hidden)) ytq_layoutWatchPanel(ytq_watchView);
    }];

    [[NSNotificationCenter defaultCenter] addObserverForName:UIPasteboardChangedNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
        ytq_handlePasteboardChange();
    }];

    %init;
}
