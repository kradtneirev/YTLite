#import "YTQueueSheet.h"
#import "YTQueueViewController.h"
#import "YTQueueManager.h"

static CGFloat const kGrabberStrip = 14.0;

@interface YTQueueSheet () <UIGestureRecognizerDelegate>
@end

@implementation YTQueueSheet {
    UIView *_grabber;
    UIView *_content;
    UINavigationController *_nav;
    YTQueueViewController *_queueController;
    __weak UIView *_host;
    __weak UIViewController *_parent;
    CGRect _targetFrame;
    BOOL _hiding;
    UIPanGestureRecognizer *_pan;
}

static YTQueueSheet *ytq_sharedSheet;

+ (instancetype)sharedSheet {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        ytq_sharedSheet = [[self alloc] initWithFrame:CGRectZero];
    });
    return ytq_sharedSheet;
}

+ (instancetype)existingSheet {
    return ytq_sharedSheet;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = [UIColor systemBackgroundColor];
        self.layer.cornerRadius = 14.0;
        self.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
        self.layer.shadowColor = [UIColor blackColor].CGColor;
        self.layer.shadowOpacity = 0.25;
        self.layer.shadowRadius = 10.0;
        self.layer.shadowOffset = CGSizeMake(0, -2);

        _content = [[UIView alloc] init];
        _content.layer.cornerRadius = 14.0;
        _content.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
        _content.clipsToBounds = YES;
        _content.backgroundColor = [UIColor systemBackgroundColor];
        [self addSubview:_content];

        _grabber = [[UIView alloc] init];
        _grabber.backgroundColor = [UIColor tertiaryLabelColor];
        _grabber.layer.cornerRadius = 2.5;
        [_content addSubview:_grabber];

        _queueController = [[YTQueueViewController alloc] init];
        _nav = [[UINavigationController alloc] initWithRootViewController:_queueController];
        _nav.view.backgroundColor = [UIColor systemBackgroundColor];
        [_content addSubview:_nav.view];
        // Build the list now, so the first open doesn't wait for it.
        [_queueController loadViewIfNeeded];

        _pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
        _pan.delegate = self;
        [self addGestureRecognizer:_pan];

        self.hidden = YES;
    }
    return self;
}

- (UINavigationController *)navigationController {
    return _nav;
}

- (UIView *)hostView {
    return _host;
}

- (BOOL)showing {
    return !_hiding && !self.hidden && self.superview != nil;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _content.frame = self.bounds;
    CGFloat width = CGRectGetWidth(self.bounds);
    _grabber.frame = CGRectMake((width - 36) / 2.0, 6, 36, 5);
    _nav.view.frame = CGRectMake(0, kGrabberStrip, width, MAX(0, CGRectGetHeight(self.bounds) - kGrabberStrip));
    self.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:self.bounds cornerRadius:14.0].CGPath;
}

- (CGRect)frameInHost:(UIView *)host {
    CGRect frame = self.frameProvider ? self.frameProvider(host) : CGRectNull;
    if (CGRectIsNull(frame)) return CGRectNull;
    return CGRectIntegral(frame);
}

// Where the panel starts and ends when it slides: just below the host's bottom edge.
- (CGRect)offscreenFrameFor:(CGRect)frame host:(UIView *)host {
    frame.origin.y = CGRectGetHeight(host.bounds) + 12.0;
    return frame;
}

#pragma mark Showing and hiding

- (void)showInView:(UIView *)host parentViewController:(UIViewController *)parent {
    if (!host) return;
    CGRect target = [self frameInHost:host];
    if (CGRectIsNull(target)) return;

    if (self.showing && _host == host) {
        [self relayout];
        return;
    }

    [self.layer removeAllAnimations];
    [self detach];

    _host = host;
    _parent = parent;
    _hiding = NO;
    _targetFrame = target;

    if (parent) [parent addChildViewController:_nav];
    [host addSubview:self];
    if (parent) [_nav didMoveToParentViewController:parent];

    if (_nav.viewControllers.count > 1) [_nav popToRootViewControllerAnimated:NO];
    [_queueController.tableView setContentOffset:CGPointMake(0, -_queueController.tableView.adjustedContentInset.top) animated:NO];

    self.hidden = NO;
    self.frame = [self offscreenFrameFor:target host:host];
    [self layoutIfNeeded];

    [UIView animateWithDuration:0.42 delay:0 usingSpringWithDamping:0.9 initialSpringVelocity:0.4
                        options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
                     animations:^{
        self.frame = target;
        [self layoutIfNeeded];
    } completion:nil];
}

- (void)hideAnimated:(BOOL)animated completion:(void (^)(void))completion {
    if (!self.superview || _hiding) {
        if (completion) completion();
        return;
    }
    _hiding = YES;
    if (_queueController.editing) [_queueController setEditing:NO animated:NO];
    UIView *host = _host;

    void (^finish)(void) = ^{
        self->_hiding = NO;
        [self detach];
        if (completion) completion();
    };

    if (!animated || !host) {
        finish();
        return;
    }
    [UIView animateWithDuration:0.25 delay:0 options:UIViewAnimationOptionCurveEaseIn | UIViewAnimationOptionBeginFromCurrentState animations:^{
        self.frame = [self offscreenFrameFor:self.frame host:host];
    } completion:^(BOOL finished) {
        finish();
    }];
}

- (void)detach {
    if (_nav.parentViewController) {
        [_nav willMoveToParentViewController:nil];
        [_nav removeFromParentViewController];
    }
    [self removeFromSuperview];
    self.hidden = YES;
    _host = nil;
    _parent = nil;
}

- (void)relayout {
    if (!self.showing) return;
    UIView *host = _host;
    if (!host.window) {
        [self hideAnimated:NO completion:nil];
        return;
    }
    CGRect target = [self frameInHost:host];
    if (CGRectIsNull(target)) {
        [self hideAnimated:YES completion:nil];
        return;
    }
    if (self.superview == host && host.subviews.lastObject != self) [host bringSubviewToFront:self];
    if (_pan.state == UIGestureRecognizerStateChanged || _pan.state == UIGestureRecognizerStateBegan) return;
    if (CGRectEqualToRect(target, _targetFrame) && CGRectEqualToRect(self.frame, target)) return;

    BOOL targetMoved = !CGRectEqualToRect(target, _targetFrame);
    BOOL sizeChanged = !CGSizeEqualToSize(target.size, _targetFrame.size);
    _targetFrame = target;
    if (self.layer.animationKeys.count > 0 && !sizeChanged) return; // still sliding in
    if (!targetMoved) {
        // Something else moved the panel; put it straight back, without animating, so it can't bounce.
        [UIView performWithoutAnimation:^{
            self.frame = target;
            [self layoutIfNeeded];
        }];
        return;
    }
    [UIView animateWithDuration:0.2 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{
        self.frame = target;
        [self layoutIfNeeded];
    } completion:nil];
}

#pragma mark Drag down to close

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gestureRecognizer {
    if (gestureRecognizer != _pan) return YES;
    CGPoint velocity = [_pan velocityInView:self];
    if (fabs(velocity.y) < fabs(velocity.x)) return NO;
    // Only the grabber and the title bar drag the panel; the list scrolls as usual.
    CGFloat dragZone = kGrabberStrip + CGRectGetMaxY(_nav.navigationBar.frame);
    return [_pan locationInView:self].y <= dragZone;
}

- (void)handlePan:(UIPanGestureRecognizer *)pan {
    CGFloat dy = MAX(0, [pan translationInView:self.superview].y);
    switch (pan.state) {
        case UIGestureRecognizerStateChanged: {
            CGRect frame = _targetFrame;
            frame.origin.y += dy;
            self.frame = frame;
            break;
        }
        case UIGestureRecognizerStateEnded:
        case UIGestureRecognizerStateCancelled: {
            CGFloat velocity = [pan velocityInView:self.superview].y;
            if (pan.state == UIGestureRecognizerStateEnded && (dy > 90.0 || velocity > 700.0)) {
                [self hideAnimated:YES completion:nil];
            } else {
                [UIView animateWithDuration:0.3 delay:0 usingSpringWithDamping:0.85 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{
                    self.frame = self->_targetFrame;
                } completion:nil];
            }
            break;
        }
        default:
            break;
    }
}

@end
