#import <UIKit/UIKit.h>

// The queue screen, laid out like YouTube's own queue: a thumbnail on the left, the title and
// channel on the right, and a Settings row at the bottom.
@interface YTQueueViewController : UITableViewController
@end

// The queue settings, opened from the Settings row at the bottom of the queue.
@interface YTQueueSettingsViewController : UITableViewController
@end
