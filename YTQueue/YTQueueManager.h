#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

// Posted on the main thread whenever the queue or a setting changes.
extern NSString *const YTQueueDidChangeNotification;

// Each queue item is a dictionary with these keys.
extern NSString *const YTQueueItemVideoIdKey; // NSString, 11 characters
extern NSString *const YTQueueItemTitleKey;   // NSString, may be missing until the title is fetched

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
- (nullable NSDictionary *)popNextItem;
- (BOOL)containsVideoId:(NSString *)videoId;

// Removes the first queued video and opens it. Returns NO when the queue is empty.
- (BOOL)playNext;

// Opens a video in the YouTube app's own player.
- (void)playVideoId:(NSString *)videoId;

// Shows a short YouTube toast (falls back to nothing if YouTube's toast class is missing).
- (void)showToast:(NSString *)message;

// Presents the queue screen over whatever is on screen.
- (void)presentQueue;

// Extracts an 11-character video id from a YouTube link (youtu.be, watch?v=, shorts, live, embed).
+ (nullable NSString *)videoIdFromString:(nullable NSString *)string;

@end

NS_ASSUME_NONNULL_END
