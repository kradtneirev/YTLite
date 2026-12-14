#import "YTQueuePanel.h"
#import "YTQueueManager.h"

static CGFloat const kOuterMarginX = 12.0;
static CGFloat const kOuterMarginTop = 8.0;
static CGFloat const kOuterMarginBottom = 4.0;
static CGFloat const kHeaderHeight = 56.0;
static CGFloat const kRowHeight = 48.0;
static NSUInteger const kMaxRows = 5;

@interface YTQueuePanelRow : UIControl
@property (nonatomic, assign) NSUInteger index;
@property (nonatomic, strong) UILabel *numberLabel;
@property (nonatomic, copy) NSString *videoId;
@property (nonatomic, strong) UIImageView *thumbView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UIButton *removeButton;
@end

@implementation YTQueuePanelRow

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _numberLabel = [[UILabel alloc] init];
        _numberLabel.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightSemibold];
        _numberLabel.textColor = [UIColor secondaryLabelColor];
        _numberLabel.textAlignment = NSTextAlignmentCenter;
        [self addSubview:_numberLabel];

        _thumbView = [[UIImageView alloc] init];
        _thumbView.contentMode = UIViewContentModeScaleAspectFill;
        _thumbView.clipsToBounds = YES;
        _thumbView.layer.cornerRadius = 4.0;
        _thumbView.backgroundColor = [UIColor tertiarySystemFillColor];
        _thumbView.userInteractionEnabled = NO;
        [self addSubview:_thumbView];

        _titleLabel = [[UILabel alloc] init];
        _titleLabel.font = [UIFont systemFontOfSize:14];
        _titleLabel.textColor = [UIColor labelColor];
        _titleLabel.numberOfLines = 2;
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_titleLabel];

        UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold];
        _removeButton = [UIButton buttonWithType:UIButtonTypeSystem];
        [_removeButton setImage:[UIImage systemImageNamed:@"xmark" withConfiguration:config] forState:UIControlStateNormal];
        _removeButton.tintColor = [UIColor secondaryLabelColor];
        _removeButton.accessibilityLabel = @"Remove from queue";
        [self addSubview:_removeButton];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = CGRectGetWidth(self.bounds);
    CGFloat height = CGRectGetHeight(self.bounds);
    _numberLabel.frame = CGRectMake(4, 0, 28, height);
    _thumbView.frame = CGRectMake(CGRectGetMaxX(_numberLabel.frame), (height - 36) / 2.0, 64, 36);
    _removeButton.frame = CGRectMake(width - 44, (height - 44) / 2.0, 44, 44);
    CGFloat textX = CGRectGetMaxX(_thumbView.frame) + 10;
    _titleLabel.frame = CGRectMake(textX, 2, MAX(0, CGRectGetMinX(_removeButton.frame) - textX), height - 4);
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.backgroundColor = highlighted ? [UIColor tertiarySystemFillColor] : [UIColor clearColor];
}

@end

@implementation YTQueuePanel {
    UIView *_card;
    UIControl *_header;
    UIImageView *_icon;
    UILabel *_titleLabel;
    UILabel *_subtitleLabel;
    UIButton *_nextButton;
    UIImageView *_chevron;
    NSMutableArray<YTQueuePanelRow *> *_rows;
    UIButton *_manageButton;
    NSUInteger _visibleRows;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = [UIColor clearColor];
        self.clipsToBounds = YES;
        _rows = [NSMutableArray array];

        _card = [[UIView alloc] init];
        _card.backgroundColor = [UIColor secondarySystemBackgroundColor];
        _card.layer.cornerRadius = 12.0;
        _card.layer.masksToBounds = YES;
        [self addSubview:_card];

        _header = [[UIControl alloc] init];
        _header.accessibilityLabel = @"Queue";
        [_header addTarget:self action:@selector(toggleExpanded) forControlEvents:UIControlEventTouchUpInside];
        [_card addSubview:_header];

        UIImageSymbolConfiguration *iconConfig = [UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightSemibold];
        _icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"list.bullet" withConfiguration:iconConfig]];
        _icon.tintColor = [UIColor labelColor];
        _icon.contentMode = UIViewContentModeCenter;
        _icon.userInteractionEnabled = NO;
        [_header addSubview:_icon];

        _titleLabel = [[UILabel alloc] init];
        _titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        _titleLabel.textColor = [UIColor labelColor];
        _titleLabel.userInteractionEnabled = NO;
        [_header addSubview:_titleLabel];

        _subtitleLabel = [[UILabel alloc] init];
        _subtitleLabel.font = [UIFont systemFontOfSize:13];
        _subtitleLabel.textColor = [UIColor secondaryLabelColor];
        _subtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _subtitleLabel.userInteractionEnabled = NO;
        [_header addSubview:_subtitleLabel];

        UIImageSymbolConfiguration *buttonConfig = [UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightSemibold];
        _nextButton = [UIButton buttonWithType:UIButtonTypeSystem];
        [_nextButton setImage:[UIImage systemImageNamed:@"forward.end.fill" withConfiguration:buttonConfig] forState:UIControlStateNormal];
        _nextButton.tintColor = [UIColor labelColor];
        _nextButton.accessibilityLabel = @"Play next video in queue";
        [_nextButton addTarget:self action:@selector(didTapNext) forControlEvents:UIControlEventTouchUpInside];
        [_header addSubview:_nextButton];

        UIImageSymbolConfiguration *chevronConfig = [UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold];
        _chevron = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.down" withConfiguration:chevronConfig]];
        _chevron.tintColor = [UIColor secondaryLabelColor];
        _chevron.contentMode = UIViewContentModeCenter;
        _chevron.userInteractionEnabled = NO;
        [_header addSubview:_chevron];

        _manageButton = [UIButton buttonWithType:UIButtonTypeSystem];
        [_manageButton setTitle:@"Edit queue" forState:UIControlStateNormal];
        _manageButton.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
        [_manageButton addTarget:self action:@selector(didTapManage) forControlEvents:UIControlEventTouchUpInside];
        [_card addSubview:_manageButton];

        [self reloadFromQueue];
    }
    return self;
}

- (CGFloat)preferredHeight {
    CGFloat card = kHeaderHeight;
    if (_expanded) card += _visibleRows * kRowHeight + 44.0;
    return kOuterMarginTop + card + kOuterMarginBottom;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = CGRectGetWidth(self.bounds);
    CGFloat cardWidth = MAX(0, width - kOuterMarginX * 2);
    CGFloat cardHeight = [self preferredHeight] - kOuterMarginTop - kOuterMarginBottom;
    _card.frame = CGRectMake(kOuterMarginX, kOuterMarginTop, cardWidth, cardHeight);

    _header.frame = CGRectMake(0, 0, cardWidth, kHeaderHeight);
    _icon.frame = CGRectMake(8, (kHeaderHeight - 36) / 2.0, 36, 36);
    _chevron.frame = CGRectMake(cardWidth - 32, 0, 24, kHeaderHeight);
    _nextButton.frame = CGRectMake(CGRectGetMinX(_chevron.frame) - 44, (kHeaderHeight - 44) / 2.0, 44, 44);
    CGFloat textX = CGRectGetMaxX(_icon.frame) + 6;
    CGFloat textWidth = MAX(0, CGRectGetMinX(_nextButton.frame) - textX - 4);
    _titleLabel.frame = CGRectMake(textX, kHeaderHeight / 2.0 - 19, textWidth, 19);
    _subtitleLabel.frame = CGRectMake(textX, kHeaderHeight / 2.0 + 1, textWidth, 17);

    CGFloat y = kHeaderHeight;
    for (NSUInteger i = 0; i < _rows.count; i++) {
        YTQueuePanelRow *row = _rows[i];
        row.hidden = !_expanded || i >= _visibleRows;
        row.frame = CGRectMake(0, y, cardWidth, kRowHeight);
        if (!row.hidden) y += kRowHeight;
    }
    _manageButton.hidden = !_expanded;
    _manageButton.frame = CGRectMake(0, y, cardWidth, 44);
}

- (void)reloadFromQueue {
    NSArray<NSDictionary *> *items = [YTQueueManager sharedManager].items;
    NSUInteger count = items.count;
    CGFloat oldHeight = [self preferredHeight];

    _titleLabel.text = count == 1 ? @"Queue · 1 video" : [NSString stringWithFormat:@"Queue · %lu videos", (unsigned long)count];
    NSString *nextTitle = items.firstObject[YTQueueItemTitleKey];
    _subtitleLabel.text = nextTitle.length > 0 ? [NSString stringWithFormat:@"Next: %@", nextTitle] : (count > 0 ? @"Next: loading title…" : @"");

    _visibleRows = _expanded ? MIN(count, kMaxRows) : 0;
    while (_rows.count < _visibleRows) {
        YTQueuePanelRow *row = [[YTQueuePanelRow alloc] init];
        [row addTarget:self action:@selector(didTapRow:) forControlEvents:UIControlEventTouchUpInside];
        [row.removeButton addTarget:self action:@selector(didTapRemove:) forControlEvents:UIControlEventTouchUpInside];
        [_card addSubview:row];
        [_rows addObject:row];
    }
    for (NSUInteger i = 0; i < _visibleRows; i++) {
        YTQueuePanelRow *row = _rows[i];
        row.index = i;
        row.removeButton.tag = (NSInteger)i;
        row.numberLabel.text = [NSString stringWithFormat:@"%lu", (unsigned long)(i + 1)];
        NSString *title = items[i][YTQueueItemTitleKey];
        row.titleLabel.text = title.length > 0 ? title : items[i][YTQueueItemVideoIdKey];

        NSString *videoId = items[i][YTQueueItemVideoIdKey];
        if (![row.videoId isEqualToString:videoId]) {
            row.videoId = videoId;
            YTQueueManager *manager = [YTQueueManager sharedManager];
            row.thumbView.image = [manager cachedThumbnailForVideoId:videoId];
            if (!row.thumbView.image) {
                __weak YTQueuePanelRow *weakRow = row;
                [manager loadThumbnailForVideoId:videoId completion:^(UIImage *image) {
                    if (image && [weakRow.videoId isEqualToString:videoId]) weakRow.thumbView.image = image;
                }];
            }
        }
    }
    NSString *manageTitle = count > kMaxRows ? [NSString stringWithFormat:@"See all %lu videos", (unsigned long)count] : @"Edit queue";
    [_manageButton setTitle:manageTitle forState:UIControlStateNormal];

    _chevron.image = [UIImage systemImageNamed:@"chevron.up"
                             withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold]];
    [self setNeedsLayout];
    if ([self preferredHeight] != oldHeight && self.heightDidChange) self.heightDidChange();
}

- (void)toggleExpanded {
    // The queue opens as its own panel that slides up under the video, like YouTube's.
    [[YTQueueManager sharedManager] presentQueue];
}

- (void)didTapNext {
    [[YTQueueManager sharedManager] playNext];
}

- (void)didTapRow:(YTQueuePanelRow *)row {
    [[YTQueueManager sharedManager] playItemAtIndex:row.index];
}

- (void)didTapRemove:(UIButton *)button {
    [[YTQueueManager sharedManager] removeItemAtIndex:(NSUInteger)button.tag];
}

- (void)didTapManage {
    [[YTQueueManager sharedManager] presentQueue];
}

@end
