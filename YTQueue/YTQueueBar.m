#import "YTQueueBar.h"
#import "YTQueueManager.h"

@implementation YTQueueBar {
    UIVisualEffectView *_background;
    UIImageView *_icon;
    UILabel *_titleLabel;
    UILabel *_subtitleLabel;
    UIButton *_nextButton;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = [UIColor clearColor];
        self.layer.shadowColor = [UIColor blackColor].CGColor;
        self.layer.shadowOpacity = 0.25;
        self.layer.shadowRadius = 8.0;
        self.layer.shadowOffset = CGSizeMake(0, 2);
        self.accessibilityLabel = @"Queue";
        self.isAccessibilityElement = NO;

        _background = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThickMaterial]];
        _background.layer.cornerRadius = 14.0;
        _background.layer.masksToBounds = YES;
        [self addSubview:_background];

        UIImageSymbolConfiguration *iconConfig = [UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightSemibold];
        _icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"list.bullet" withConfiguration:iconConfig]];
        _icon.tintColor = [UIColor labelColor];
        _icon.contentMode = UIViewContentModeCenter;
        [_background.contentView addSubview:_icon];

        _titleLabel = [[UILabel alloc] init];
        _titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
        _titleLabel.textColor = [UIColor labelColor];
        [_background.contentView addSubview:_titleLabel];

        _subtitleLabel = [[UILabel alloc] init];
        _subtitleLabel.font = [UIFont systemFontOfSize:12.5];
        _subtitleLabel.textColor = [UIColor secondaryLabelColor];
        _subtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [_background.contentView addSubview:_subtitleLabel];

        UIImageSymbolConfiguration *buttonConfig = [UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightSemibold];
        _nextButton = [UIButton buttonWithType:UIButtonTypeSystem];
        [_nextButton setImage:[UIImage systemImageNamed:@"forward.end.fill" withConfiguration:buttonConfig] forState:UIControlStateNormal];
        _nextButton.tintColor = [UIColor labelColor];
        _nextButton.accessibilityLabel = @"Play next video in queue";
        [_nextButton addTarget:self action:@selector(didTapNext) forControlEvents:UIControlEventTouchUpInside];
        [_background.contentView addSubview:_nextButton];

        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(didTapBar)];
        [_background addGestureRecognizer:tap];

        [self reloadFromQueue];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];

    CGRect bounds = self.bounds;
    _background.frame = bounds;
    self.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:bounds cornerRadius:14.0].CGPath;

    CGFloat height = CGRectGetHeight(bounds);
    CGFloat width = CGRectGetWidth(bounds);
    _icon.frame = CGRectMake(8, (height - 36) / 2.0, 36, 36);
    _nextButton.frame = CGRectMake(width - 48, (height - 44) / 2.0, 44, 44);

    CGFloat textX = CGRectGetMaxX(_icon.frame) + 6;
    CGFloat textWidth = MAX(0, CGRectGetMinX(_nextButton.frame) - textX - 4);
    _titleLabel.frame = CGRectMake(textX, height / 2.0 - 18, textWidth, 18);
    _subtitleLabel.frame = CGRectMake(textX, height / 2.0 + 1, textWidth, 16);
}

- (void)reloadFromQueue {
    NSArray<NSDictionary *> *items = [YTQueueManager sharedManager].items;
    NSUInteger count = items.count;
    _titleLabel.text = count == 1 ? @"YTQueue · 1 video" : [NSString stringWithFormat:@"YTQueue · %lu videos", (unsigned long)count];

    NSString *nextTitle = items.firstObject[YTQueueItemTitleKey];
    _subtitleLabel.text = nextTitle.length > 0 ? [NSString stringWithFormat:@"Next: %@", nextTitle] : (count > 0 ? @"Next: loading title…" : @"");
}

- (void)didTapBar {
    [[YTQueueManager sharedManager] presentQueue];
}

- (void)didTapNext {
    [[YTQueueManager sharedManager] playNext];
}

@end
