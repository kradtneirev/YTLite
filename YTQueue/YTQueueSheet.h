#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

// The queue as a panel that slides up from the bottom of the screen to just under the playing
// video, like YouTube's own queue. The video stays visible and usable above it. The panel and its
// list are built once and reused, so opening it is instant.
@interface YTQueueSheet : UIView

+ (instancetype)sharedSheet;
// The panel if it was built already, without building it.
+ (nullable instancetype)existingSheet;

@property (nonatomic, readonly) BOOL showing;
// YES when the panel sits under the playing video, so it can stay open while a queued video starts.
@property (nonatomic, assign) BOOL staysOpenWhilePlaying;
@property (nonatomic, strong, readonly) UINavigationController *navigationController;
// The view the panel sits in (the watch page, or the app's main view).
@property (nonatomic, weak, readonly, nullable) UIView *hostView;

// Returns the panel's frame in the host view, or CGRectNull when the panel should close
// (for example, the player was shrunk to the mini player).
@property (nonatomic, copy, nullable) CGRect (^frameProvider)(UIView *host);

- (void)showInView:(UIView *)host parentViewController:(nullable UIViewController *)parent;
- (void)hideAnimated:(BOOL)animated completion:(nullable void (^)(void))completion;
// Moves the panel to where frameProvider says, or closes it.
- (void)relayout;

@end

NS_ASSUME_NONNULL_END
