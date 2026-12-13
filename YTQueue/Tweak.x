// YTQueue: a video queue for the YouTube app.
// Builds as its own tweak, so it can be injected next to YouTube Plus (YTLite) or on its own.

#import <UIKit/UIKit.h>
#import "YTQueueManager.h"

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

@interface YTRightNavigationButtons : UIView
- (void)ytq_openQueue;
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
%hook YTRightNavigationButtons
- (void)layoutSubviews {
    %orig;

    UIButton *queueButton = (UIButton *)[self viewWithTag:kYTQueueButtonTag];
    if (!queueButton) {
        queueButton = [UIButton buttonWithType:UIButtonTypeSystem];
        queueButton.tag = kYTQueueButtonTag;
        UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightRegular];
        [queueButton setImage:[UIImage systemImageNamed:@"list.bullet" withConfiguration:config] forState:UIControlStateNormal];
        queueButton.tintColor = [UIColor labelColor];
        queueButton.accessibilityLabel = @"Queue";
        [queueButton addTarget:self action:@selector(ytq_openQueue) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:queueButton];
    }

    CGFloat leftmost = CGRectGetWidth(self.bounds);
    for (UIView *subview in self.subviews) {
        if (subview == queueButton || subview.hidden || subview.alpha < 0.01 || CGRectIsEmpty(subview.frame)) continue;
        leftmost = MIN(leftmost, CGRectGetMinX(subview.frame));
    }

    CGFloat size = 40.0;
    queueButton.frame = CGRectMake(leftmost - size, (CGRectGetHeight(self.bounds) - size) / 2.0, size, size);
}

// The button can sit just outside this view's bounds, so let it receive taps there.
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *queueButton = [self viewWithTag:kYTQueueButtonTag];
    if (queueButton && !queueButton.hidden && CGRectContainsPoint(queueButton.frame, point)) return YES;
    return %orig;
}

%new
- (void)ytq_openQueue {
    [[YTQueueManager sharedManager] presentQueue];
}
%end

// Backup way in, in case the top bar button isn't visible in a YouTube version.
%hook UIWindow
- (void)motionEnded:(UIEventSubtype)motion withEvent:(UIEvent *)event {
    %orig;
    if (motion == UIEventSubtypeMotionShake && [YTQueueManager sharedManager].shakeToOpenEnabled) {
        [[YTQueueManager sharedManager] presentQueue];
    }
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

    [[NSNotificationCenter defaultCenter] addObserverForName:UIPasteboardChangedNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
        ytq_handlePasteboardChange();
    }];

    %init;
}
