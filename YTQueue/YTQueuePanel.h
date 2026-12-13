#import <UIKit/UIKit.h>

// YTQueue's panel on the watch page, right under the player. Collapsed it shows how many videos
// are queued and the next one; tapped, it opens to list them. Tapping a video plays it.
@interface YTQueuePanel : UIView
@property (nonatomic, assign, readonly) BOOL expanded;
// Called when the panel's height changes (opened, closed, or the queue changed size).
@property (nonatomic, copy) void (^heightDidChange)(void);
- (CGFloat)preferredHeight;
- (void)reloadFromQueue;
@end
