#import <UIKit/UIKit.h>

// The bar that sits above the tab bar (and above the mini player when one is open) while the
// queue has videos. Tapping it opens the queue; its button plays the next video right away.
@interface YTQueueBar : UIView
- (void)reloadFromQueue;
@end
