#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

// Posted on the main thread whenever the queue or a setting changes.
extern NSString *const YTQueueDidChangeNotification;

// Each queue item is a dictionary with these keys.
extern NSString *const YTQueueItemVideoIdKey; // NSString, 11 characters
extern NSString *const YTQueueItemTitleKey;   // NSString, may be missing until the title is fetched
extern NSString *const YTQueueItemAuthorKey;  // NSString, the channel name, may be missing until it is fetched

@interface YTQueueManager : NSObject

+ (instancetype)sharedManager;

@property (nonatomic, copy, readonly) NSArray<NSDictionary *> *items;
@property (nonatomic, readonly) NSUInteger count;

// Settings (saved in NSUserDefaults)
@property (nonatomic, assign) BOOL autoPlayEnabled;       // play the next queued video when one ends (default YES)
@property (nonatomic, assign) BOOL addCopiedLinksEnabled; // copying a video link inside YouTube adds it (default YES)
@property (nonatomic, assign) BOOL shakeToOpenEnabled;    // shaking the phone opens the queue (default YES)
@property (nonatomic, assign) BOOL showQueueBarEnabled;   // queue bar above the tab bar and mini player (default YES)
@property (nonatomic, assign) BOOL showPlayerButtonEnabled; // queue button on the player, also in full screen (default YES)
@property (nonatomic, assign) BOOL showWatchPanelEnabled; // queue panel right under the player on the watch page (default YES)

// Set by the tweak: returns @{id, title} for the video in the main player, or nil.
@property (nonatomic, copy, nullable) NSDictionary * _Nullable (^currentVideoProvider)(void);

// Returns NO when the id is invalid or already queued.
- (BOOL)addVideoId:(NSString *)videoId title:(nullable NSString *)title;
- (void)removeItemAtIndex:(NSUInteger)index;
// Removes the video at this place in the queue and opens it.
- (void)playItemAtIndex:(NSUInteger)index;
- (void)moveItemFromIndex:(NSUInteger)fromIndex toIndex:(NSUInteger)toIndex;
- (void)clear;
// Puts the queued videos in a random order.
- (void)shuffle;
// Looks up the title and channel name of a queued video that lacks them (once per launch).
- (void)fetchDetailsIfNeededForVideoId:(NSString *)videoId;
// Video thumbnails from YouTube's image server, kept in memory. The completion runs on the main thread.
- (nullable UIImage *)cachedThumbnailForVideoId:(NSString *)videoId;
- (void)loadThumbnailForVideoId:(NSString *)videoId completion:(nullable void (^)(UIImage * _Nullable image))completion;
- (nullable NSDictionary *)popNextItem;
- (BOOL)containsVideoId:(NSString *)videoId;

// Opens the first queued video. It stays in the queue until the player shows it playing
// (confirmPlaybackOfVideoId:), so a video that fails to open isn't lost. Returns NO when empty.
- (BOOL)playNext;
// Same, choosing how to open it first: YouTube's in-app navigation (works on the end screen and with
// the screen off) or a vnd.youtube link. If the video doesn't start, the other way is tried.
- (BOOL)playNextPreferringInApp:(BOOL)inApp;
// Opens the pending video again right away, in the app (used when YouTube started another video).
- (void)retryPendingNow;

// The video YTQueue asked the player to open and hasn't seen playing yet.
@property (nonatomic, copy, readonly, nullable) NSString *pendingVideoId;
// Called by the tweak when the main player plays a video: drops it from the queue if YTQueue opened it.
- (void)confirmPlaybackOfVideoId:(NSString *)videoId;
// Called a few times a second: tries again, in a second way, if the pending video didn't open.
- (void)checkPendingPlayback;

// Set by the tweak: opens a video inside the app without a link, which also works while the
// app plays in the background. Returns NO when it couldn't.
@property (nonatomic, copy, nullable) BOOL (^inAppPlayHandler)(NSString *videoId);

// A short in-memory log of what happens around the end of a video (last 120 lines), so it can be
// copied from Settings when something doesn't work as expected.
- (void)logEvent:(NSString *)event;
- (NSString *)debugLogText;

// Opens a video in the YouTube app's own player.
- (void)playVideoId:(NSString *)videoId;

// Shows a short YouTube toast (falls back to nothing if YouTube's toast class is missing).
- (void)showToast:(NSString *)message;

// Opens the queue. The tweak sets sheetPresenter to slide the queue panel up under the video;
// when it returns NO, the queue opens as a sheet over whatever is on screen.
@property (nonatomic, copy, nullable) BOOL (^sheetPresenter)(void);
- (void)presentQueue;
// Loads the thumbnails of the first queued videos ahead of time.
- (void)prefetchThumbnails;

// The view controller on top, to present from.
+ (nullable UIViewController *)topViewController;

// Extracts an 11-character video id from a YouTube link (youtu.be, watch?v=, shorts, live, embed).
+ (nullable NSString *)videoIdFromString:(nullable NSString *)string;

@end

NS_ASSUME_NONNULL_END
