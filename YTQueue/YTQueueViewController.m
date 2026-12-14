#import "YTQueueViewController.h"
#import "YTQueueManager.h"
#import "YTQueueSheet.h"

static CGFloat const kVideoRowHeight = 88.0;
static CGFloat const kThumbWidth = 128.0;
static CGFloat const kThumbHeight = 72.0;

typedef NS_ENUM(NSInteger, YTQueueSection) {
    YTQueueSectionItems = 0,
    YTQueueSectionSettings,
    YTQueueSectionCount
};

// A vertical ⋯ like YouTube's, drawn from the horizontal symbol (iOS 13 has no vertical one).
static UIImage *YTQueueVerticalEllipsis(void) {
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightBold];
    UIImage *dots = [UIImage systemImageNamed:@"ellipsis" withConfiguration:config];
    if (!dots) return nil;
    CGSize size = CGSizeMake(dots.size.height, dots.size.width);
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size];
    UIImage *rotated = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextRef cg = context.CGContext;
        CGContextTranslateCTM(cg, size.width / 2.0, size.height / 2.0);
        CGContextRotateCTM(cg, M_PI_2);
        [dots drawInRect:CGRectMake(-dots.size.width / 2.0, -dots.size.height / 2.0, dots.size.width, dots.size.height)];
    }];
    return [rotated imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

#pragma mark - Video row

@interface YTQueueVideoCell : UITableViewCell
@property (nonatomic, copy) NSString *videoId;
@property (nonatomic, strong) UILabel *indexLabel;
@property (nonatomic, strong) UIImageView *thumbView;
@property (nonatomic, strong) UILabel *badgeLabel;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *channelLabel;
@property (nonatomic, strong) UIButton *moreButton;
@end

@implementation YTQueueVideoCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        self.backgroundColor = [UIColor clearColor];
        UIView *selected = [[UIView alloc] init];
        selected.backgroundColor = [UIColor tertiarySystemFillColor];
        self.selectedBackgroundView = selected;

        _indexLabel = [[UILabel alloc] init];
        _indexLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightMedium];
        _indexLabel.textColor = [UIColor secondaryLabelColor];
        _indexLabel.textAlignment = NSTextAlignmentCenter;
        [self.contentView addSubview:_indexLabel];

        _thumbView = [[UIImageView alloc] init];
        _thumbView.contentMode = UIViewContentModeScaleAspectFill;
        _thumbView.clipsToBounds = YES;
        _thumbView.layer.cornerRadius = 8.0;
        _thumbView.backgroundColor = [UIColor tertiarySystemFillColor];
        [self.contentView addSubview:_thumbView];

        _badgeLabel = [[UILabel alloc] init];
        _badgeLabel.text = @"UP NEXT";
        _badgeLabel.font = [UIFont systemFontOfSize:10 weight:UIFontWeightBold];
        _badgeLabel.textColor = [UIColor whiteColor];
        _badgeLabel.textAlignment = NSTextAlignmentCenter;
        _badgeLabel.backgroundColor = [UIColor colorWithWhite:0 alpha:0.78];
        _badgeLabel.layer.cornerRadius = 4.0;
        _badgeLabel.layer.masksToBounds = YES;
        [_thumbView addSubview:_badgeLabel];

        _titleLabel = [[UILabel alloc] init];
        _titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
        _titleLabel.textColor = [UIColor labelColor];
        _titleLabel.numberOfLines = 2;
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_titleLabel];

        _channelLabel = [[UILabel alloc] init];
        _channelLabel.font = [UIFont systemFontOfSize:13];
        _channelLabel.textColor = [UIColor secondaryLabelColor];
        _channelLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_channelLabel];

        _moreButton = [UIButton buttonWithType:UIButtonTypeSystem];
        [_moreButton setImage:YTQueueVerticalEllipsis() forState:UIControlStateNormal];
        _moreButton.tintColor = [UIColor labelColor];
        _moreButton.accessibilityLabel = @"More options";
        [self.contentView addSubview:_moreButton];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.contentView.bounds;
    CGFloat height = CGRectGetHeight(bounds);
    CGFloat width = CGRectGetWidth(bounds);

    _indexLabel.frame = CGRectMake(2, 0, 26, height);
    _thumbView.frame = CGRectMake(30, (height - kThumbHeight) / 2.0, kThumbWidth, kThumbHeight);

    CGSize badge = [_badgeLabel sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)];
    _badgeLabel.frame = CGRectMake(kThumbWidth - badge.width - 12 - 4, kThumbHeight - 18 - 4, badge.width + 12, 18);

    BOOL showMore = !self.editing;
    _moreButton.hidden = !showMore;
    _moreButton.frame = CGRectMake(width - 40, (height - 44) / 2.0, 36, 44);

    CGFloat textX = CGRectGetMaxX(_thumbView.frame) + 12;
    CGFloat textRight = showMore ? CGRectGetMinX(_moreButton.frame) : width - 12;
    CGFloat textWidth = MAX(0, textRight - textX);

    CGSize titleSize = [_titleLabel sizeThatFits:CGSizeMake(textWidth, CGFLOAT_MAX)];
    CGFloat titleHeight = MIN(titleSize.height, ceil(_titleLabel.font.lineHeight * 2));
    CGFloat channelHeight = _channelLabel.text.length > 0 ? ceil(_channelLabel.font.lineHeight) : 0;
    CGFloat gap = channelHeight > 0 ? 4 : 0;
    CGFloat top = CGRectGetMinY(_thumbView.frame) + 2;
    CGFloat blockHeight = titleHeight + gap + channelHeight;
    if (blockHeight < kThumbHeight - 4) top = (height - blockHeight) / 2.0 - 6;
    top = MAX(top, CGRectGetMinY(_thumbView.frame));

    _titleLabel.frame = CGRectMake(textX, top, textWidth, titleHeight);
    _channelLabel.frame = CGRectMake(textX, CGRectGetMaxY(_titleLabel.frame) + gap, textWidth, channelHeight);
}

- (void)setEditing:(BOOL)editing animated:(BOOL)animated {
    [super setEditing:editing animated:animated];
    [self setNeedsLayout];
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.videoId = nil;
    self.thumbView.image = nil;
}

@end

#pragma mark - Settings row and empty state

@interface YTQueueCardCell : UITableViewCell
@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UIImageView *chevronView;
@property (nonatomic, assign) BOOL centered;
@property (nonatomic, assign) BOOL hidesChevron;
@end

@implementation YTQueueCardCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        self.backgroundColor = [UIColor clearColor];
        self.selectionStyle = UITableViewCellSelectionStyleNone;

        _card = [[UIView alloc] init];
        _card.backgroundColor = [UIColor secondarySystemBackgroundColor];
        _card.layer.cornerRadius = 12.0;
        [self.contentView addSubview:_card];

        _iconView = [[UIImageView alloc] init];
        _iconView.contentMode = UIViewContentModeCenter;
        _iconView.tintColor = [UIColor labelColor];
        [_card addSubview:_iconView];

        _titleLabel = [[UILabel alloc] init];
        _titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
        _titleLabel.textColor = [UIColor labelColor];
        _titleLabel.numberOfLines = 0;
        [_card addSubview:_titleLabel];

        _subtitleLabel = [[UILabel alloc] init];
        _subtitleLabel.font = [UIFont systemFontOfSize:13];
        _subtitleLabel.textColor = [UIColor secondaryLabelColor];
        _subtitleLabel.numberOfLines = 0;
        [_card addSubview:_subtitleLabel];

        UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightSemibold];
        _chevronView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right" withConfiguration:config]];
        _chevronView.tintColor = [UIColor tertiaryLabelColor];
        _chevronView.contentMode = UIViewContentModeCenter;
        [_card addSubview:_chevronView];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.contentView.bounds;
    _card.frame = CGRectInset(bounds, 12, 6);
    CGFloat width = CGRectGetWidth(_card.bounds);
    CGFloat height = CGRectGetHeight(_card.bounds);

    if (_centered) {
        _chevronView.hidden = YES;
        _iconView.frame = CGRectMake(0, 18, width, 40);
        CGFloat textWidth = width - 32;
        _titleLabel.textAlignment = NSTextAlignmentCenter;
        _subtitleLabel.textAlignment = NSTextAlignmentCenter;
        CGSize t = [_titleLabel sizeThatFits:CGSizeMake(textWidth, CGFLOAT_MAX)];
        _titleLabel.frame = CGRectMake(16, CGRectGetMaxY(_iconView.frame) + 8, textWidth, t.height);
        CGSize s = [_subtitleLabel sizeThatFits:CGSizeMake(textWidth, CGFLOAT_MAX)];
        _subtitleLabel.frame = CGRectMake(16, CGRectGetMaxY(_titleLabel.frame) + 4, textWidth, s.height);
        return;
    }

    _chevronView.hidden = _hidesChevron;
    _titleLabel.textAlignment = NSTextAlignmentNatural;
    _subtitleLabel.textAlignment = NSTextAlignmentNatural;
    _iconView.frame = CGRectMake(12, (height - 36) / 2.0, 36, 36);
    _chevronView.frame = CGRectMake(width - 32, 0, 20, height);
    CGFloat textX = CGRectGetMaxX(_iconView.frame) + 10;
    CGFloat textWidth = MAX(0, CGRectGetMinX(_chevronView.frame) - 8 - textX);
    CGFloat titleHeight = ceil(_titleLabel.font.lineHeight);
    CGFloat subtitleHeight = _subtitleLabel.text.length > 0 ? ceil(_subtitleLabel.font.lineHeight) : 0;
    CGFloat top = (height - titleHeight - subtitleHeight - (subtitleHeight > 0 ? 2 : 0)) / 2.0;
    _titleLabel.frame = CGRectMake(textX, top, textWidth, titleHeight);
    _subtitleLabel.frame = CGRectMake(textX, CGRectGetMaxY(_titleLabel.frame) + 2, textWidth, subtitleHeight);
}

- (void)setHighlighted:(BOOL)highlighted animated:(BOOL)animated {
    [super setHighlighted:highlighted animated:animated];
    if (_centered) return;
    _card.backgroundColor = highlighted ? [UIColor tertiarySystemFillColor] : [UIColor secondarySystemBackgroundColor];
}

@end

#pragma mark - Header (count, Play, Shuffle, Clear)

@interface YTQueueHeaderView : UIView
@property (nonatomic, strong) UILabel *countLabel;
@property (nonatomic, copy) NSArray<UIButton *> *buttons;
@end

@implementation YTQueueHeaderView

// Laid out from the header's real width each time, so nothing is cut off however wide the panel is.
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = CGRectGetWidth(self.bounds);
    CGFloat inset = 16.0;
    _countLabel.frame = CGRectMake(inset, 4, MAX(0, width - inset * 2), 20);

    NSMutableArray<UIButton *> *visible = [NSMutableArray array];
    CGFloat natural = 0;
    for (UIButton *button in _buttons) {
        if (button.hidden) continue;
        [visible addObject:button];
        natural += ceil([button sizeThatFits:CGSizeMake(CGFLOAT_MAX, 36)].width) + 28;
    }
    if (visible.count == 0) return;
    CGFloat spacing = 8.0;
    CGFloat available = MAX(0, width - inset * 2 - spacing * (visible.count - 1));
    CGFloat scale = natural > available ? available / natural : 1.0;
    CGFloat x = inset;
    for (UIButton *button in visible) {
        CGFloat buttonWidth = floor((ceil([button sizeThatFits:CGSizeMake(CGFLOAT_MAX, 36)].width) + 28) * scale);
        button.frame = CGRectMake(x, 34, buttonWidth, 36);
        x += buttonWidth + spacing;
    }
}

@end

#pragma mark - Queue screen

@interface YTQueueViewController () <UITableViewDragDelegate, UITableViewDropDelegate>
@end

@implementation YTQueueViewController {
    YTQueueHeaderView *_header;
    UILabel *_countLabel;
    UIButton *_playButton;
    UIButton *_shuffleButton;
    UIButton *_clearButton;
    BOOL _reloadPending;
    NSArray<NSDictionary *> *_items;
}

- (instancetype)init {
    return [super initWithStyle:UITableViewStylePlain];
}

- (void)viewDidLoad {
    [super viewDidLoad];

    self.title = @"Queue";
    self.navigationItem.leftBarButtonItem = self.editButtonItem;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:self action:@selector(close)];
    self.navigationItem.backBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Queue" style:UIBarButtonItemStylePlain target:nil action:nil];

    UITableView *table = self.tableView;
    table.backgroundColor = [UIColor systemBackgroundColor];
    table.separatorStyle = UITableViewCellSeparatorStyleNone;
    table.rowHeight = kVideoRowHeight;
    table.allowsSelectionDuringEditing = NO;
    table.dragDelegate = self;
    table.dropDelegate = self;
    table.dragInteractionEnabled = YES;
    if ([table respondsToSelector:NSSelectorFromString(@"setSectionHeaderTopPadding:")]) {
        [table setValue:@0 forKey:@"sectionHeaderTopPadding"];
    }

    [self buildHeader];
    [self refreshHeader];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(queueDidChange:) name:YTQueueDidChangeNotification object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (BOOL)inQueuePanel {
    return self.navigationController && self.navigationController == [YTQueueSheet sharedSheet].navigationController;
}

- (void)close {
    [self leaveKeepingPanel:NO then:nil];
}

// Closes the queue, then runs `block`. The panel under the video can stay open, like YouTube's.
- (void)leaveKeepingPanel:(BOOL)keep then:(void (^)(void))block {
    if ([self inQueuePanel]) {
        YTQueueSheet *sheet = [YTQueueSheet sharedSheet];
        if (keep && sheet.staysOpenWhilePlaying) {
            if (block) block();
        } else {
            [sheet hideAnimated:YES completion:block];
        }
        return;
    }
    [self dismissViewControllerAnimated:YES completion:block];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat width = CGRectGetWidth(self.tableView.bounds);
    if (_header && width > 0 && fabs(CGRectGetWidth(_header.frame) - width) > 0.5) {
        CGRect frame = _header.frame;
        frame.size.width = width;
        _header.frame = frame;
        self.tableView.tableHeaderView = _header;
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadNow];
}

- (NSArray<NSDictionary *> *)items {
    if (!_items) _items = [YTQueueManager sharedManager].items;
    return _items;
}

- (void)reloadNow {
    _items = [YTQueueManager sharedManager].items;
    [self refreshHeader];
    [self.tableView reloadData];
}

static NSArray<NSString *> *YTQueueIds(NSArray<NSDictionary *> *items) {
    NSMutableArray *ids = [NSMutableArray arrayWithCapacity:items.count];
    for (NSDictionary *item in items) [ids addObject:item[YTQueueItemVideoIdKey] ?: @""];
    return ids;
}

// Shows a change of the queue with animation: rows slide to their new places, removed rows fade
// out, added rows fade in, and the numbers change in place. Falls back to a plain reload otherwise.
- (void)applyQueueChange {
    NSArray<NSDictionary *> *oldItems = _items ?: @[];
    NSArray<NSDictionary *> *newItems = [YTQueueManager sharedManager].items;
    NSArray<NSString *> *oldIds = YTQueueIds(oldItems);
    NSArray<NSString *> *newIds = YTQueueIds(newItems);

    if (oldIds.count == 0 || newIds.count == 0) {
        [self reloadNow];
        return;
    }

    if ([oldIds isEqualToArray:newIds]) {
        _items = newItems;
        [self refreshHeader];
        [self refreshVisibleRowsAnimated:YES];
        return;
    }

    NSSet *oldSet = [NSSet setWithArray:oldIds];
    NSSet *newSet = [NSSet setWithArray:newIds];
    if (oldSet.count != oldIds.count || newSet.count != newIds.count) {
        [self reloadNow];
        return;
    }

    NSMutableArray<NSIndexPath *> *deleted = [NSMutableArray array];
    NSMutableArray<NSIndexPath *> *inserted = [NSMutableArray array];
    NSMutableArray<NSArray<NSIndexPath *> *> *moved = [NSMutableArray array];
    // Rows only shifted up or down by a removal or an addition aren't moves; only a new order is.
    NSMutableArray *oldCommon = [NSMutableArray array];
    for (NSString *videoId in oldIds) if ([newSet containsObject:videoId]) [oldCommon addObject:videoId];
    NSMutableArray *newCommon = [NSMutableArray array];
    for (NSString *videoId in newIds) if ([oldSet containsObject:videoId]) [newCommon addObject:videoId];
    BOOL reordered = ![oldCommon isEqualToArray:newCommon];

    for (NSUInteger i = 0; i < oldIds.count; i++) {
        NSUInteger j = [newIds indexOfObject:oldIds[i]];
        if (j == NSNotFound) [deleted addObject:[NSIndexPath indexPathForRow:i inSection:YTQueueSectionItems]];
        else if (reordered && i != j) [moved addObject:@[[NSIndexPath indexPathForRow:i inSection:YTQueueSectionItems], [NSIndexPath indexPathForRow:j inSection:YTQueueSectionItems]]];
    }
    for (NSUInteger j = 0; j < newIds.count; j++) {
        if (![oldSet containsObject:newIds[j]]) [inserted addObject:[NSIndexPath indexPathForRow:j inSection:YTQueueSectionItems]];
    }

    _items = newItems;
    [self refreshHeader];
    @try {
        [self.tableView performBatchUpdates:^{
            if (deleted.count) [self.tableView deleteRowsAtIndexPaths:deleted withRowAnimation:UITableViewRowAnimationFade];
            if (inserted.count) [self.tableView insertRowsAtIndexPaths:inserted withRowAnimation:UITableViewRowAnimationFade];
            for (NSArray<NSIndexPath *> *move in moved) [self.tableView moveRowAtIndexPath:move[0] toIndexPath:move[1]];
        } completion:^(BOOL finished) {
            [self refreshVisibleRowsAnimated:YES];
        }];
    } @catch (NSException *exception) {
        [self.tableView reloadData];
    }
}

- (void)queueDidChange:(NSNotification *)notification {
    // Reloading in the middle of a drag would drop the row the finger is holding.
    if (self.tableView.hasActiveDrag || self.tableView.hasActiveDrop) {
        _reloadPending = YES;
        return;
    }
    // Nothing to redraw while the queue is closed; it reloads when it opens.
    if (!self.view.window) {
        _items = nil;
        return;
    }
    [self applyQueueChange];
}

- (void)reloadIfPending {
    if (!_reloadPending) return;
    _reloadPending = NO;
    [self applyQueueChange];
}

#pragma mark Header

- (UIButton *)pillButtonWithTitle:(NSString *)title symbol:(NSString *)symbol primary:(BOOL)primary action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightBold];
    [button setImage:[UIImage systemImageNamed:symbol withConfiguration:config] forState:UIControlStateNormal];
    [button setTitle:[@" " stringByAppendingString:title] forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    button.layer.cornerRadius = 18.0;
    button.layer.masksToBounds = YES;
    if (primary) {
        button.backgroundColor = [UIColor labelColor];
        button.tintColor = [UIColor systemBackgroundColor];
    } else {
        button.backgroundColor = [UIColor tertiarySystemFillColor];
        button.tintColor = [UIColor labelColor];
    }
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)buildHeader {
    _header = [[YTQueueHeaderView alloc] initWithFrame:CGRectMake(0, 0, MAX(CGRectGetWidth(self.view.bounds), 320.0), 82)];

    _countLabel = [[UILabel alloc] init];
    _countLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    _countLabel.textColor = [UIColor secondaryLabelColor];
    _countLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [_header addSubview:_countLabel];
    _header.countLabel = _countLabel;

    _playButton = [self pillButtonWithTitle:@"Play" symbol:@"play.fill" primary:YES action:@selector(didTapPlay)];
    _shuffleButton = [self pillButtonWithTitle:@"Shuffle" symbol:@"shuffle" primary:NO action:@selector(didTapShuffle)];
    _clearButton = [self pillButtonWithTitle:@"Clear" symbol:@"trash" primary:NO action:@selector(confirmClear)];
    _clearButton.tintColor = [UIColor systemRedColor];
    _clearButton.accessibilityLabel = @"Clear queue";
    for (UIButton *button in @[_playButton, _shuffleButton, _clearButton]) [_header addSubview:button];
    _header.buttons = @[_playButton, _shuffleButton, _clearButton];

    self.tableView.tableHeaderView = _header;
}

- (void)refreshHeader {
    NSUInteger count = self.items.count;
    if (count == 0) {
        _countLabel.text = @"No videos";
    } else {
        _countLabel.text = count == 1 ? @"1 video · Hold a video to move it" : [NSString stringWithFormat:@"%lu videos · Hold a video to move it", (unsigned long)count];
    }
    BOOL hasItems = count > 0;
    _playButton.hidden = !hasItems;
    _shuffleButton.hidden = count < 2;
    _clearButton.hidden = !hasItems;
    [_header setNeedsLayout];

    CGFloat height = hasItems ? 82 : 32;
    CGFloat width = CGRectGetWidth(self.tableView.bounds);
    if (CGRectGetHeight(_header.frame) != height || (width > 0 && CGRectGetWidth(_header.frame) != width)) {
        CGRect frame = _header.frame;
        frame.size.height = height;
        if (width > 0) frame.size.width = width;
        _header.frame = frame;
        self.tableView.tableHeaderView = _header;
    }
    self.editButtonItem.enabled = hasItems;
    if (!hasItems && self.editing) [self setEditing:NO animated:YES];
}

- (void)didTapPlay {
    YTQueueManager *manager = [YTQueueManager sharedManager];
    if (manager.count == 0) return;
    [self leaveKeepingPanel:YES then:^{
        [manager playNext];
    }];
}

- (void)didTapShuffle {
    [[YTQueueManager sharedManager] shuffle];
}

#pragma mark Table data

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return YTQueueSectionCount;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == YTQueueSectionItems) return MAX(self.items.count, (NSUInteger)1);
    return 1; // Settings
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == YTQueueSectionSettings) return 76;
    return self.items.count == 0 ? 156 : kVideoRowHeight;
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    return section == YTQueueSectionSettings ? 12 : CGFLOAT_MIN;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    if (section != YTQueueSectionSettings) return nil;
    UIView *view = [[UIView alloc] init];
    view.backgroundColor = [UIColor systemBackgroundColor];
    UIView *line = [[UIView alloc] initWithFrame:CGRectMake(16, 5, CGRectGetWidth(tableView.bounds) - 32, 1.0 / UIScreen.mainScreen.scale)];
    line.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    line.backgroundColor = [UIColor separatorColor];
    [view addSubview:line];
    return view;
}

- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section {
    return section == YTQueueSectionSettings ? 24 : CGFLOAT_MIN;
}

- (UIView *)tableView:(UITableView *)tableView viewForFooterInSection:(NSInteger)section {
    return [[UIView alloc] init];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == YTQueueSectionSettings) {
        YTQueueCardCell *cell = [tableView dequeueReusableCellWithIdentifier:@"YTQueueSettingsRow"];
        if (!cell) cell = [[YTQueueCardCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"YTQueueSettingsRow"];
        UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightMedium];
        cell.iconView.image = [UIImage systemImageNamed:@"gearshape" withConfiguration:config] ?: [UIImage systemImageNamed:@"gear" withConfiguration:config];
        cell.titleLabel.text = @"Settings";
        cell.subtitleLabel.text = @"Autoplay, buttons, adding videos";
        cell.accessibilityTraits = UIAccessibilityTraitButton;
        return cell;
    }

    if (self.items.count == 0) {
        YTQueueCardCell *cell = [tableView dequeueReusableCellWithIdentifier:@"YTQueueEmptyRow"];
        if (!cell) cell = [[YTQueueCardCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"YTQueueEmptyRow"];
        cell.centered = YES;
        cell.card.backgroundColor = [UIColor clearColor];
        UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:32 weight:UIImageSymbolWeightRegular];
        cell.iconView.image = [UIImage systemImageNamed:@"list.bullet.rectangle" withConfiguration:config];
        cell.iconView.tintColor = [UIColor secondaryLabelColor];
        cell.titleLabel.text = @"Your queue is empty";
        cell.subtitleLabel.text = @"Tap ⋯ on a video, or press and hold it, then tap Add to YTQueue.";
        return cell;
    }

    YTQueueVideoCell *cell = [tableView dequeueReusableCellWithIdentifier:@"YTQueueVideoRow"];
    if (!cell) {
        cell = [[YTQueueVideoCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"YTQueueVideoRow"];
        [cell.moreButton addTarget:self action:@selector(didTapMore:) forControlEvents:UIControlEventTouchUpInside];
    }

    [self configureVideoCell:cell row:indexPath.row];
    return cell;
}

- (void)configureVideoCell:(YTQueueVideoCell *)cell row:(NSInteger)row {
    NSDictionary *item = self.items[row];
    NSString *videoId = item[YTQueueItemVideoIdKey];
    NSString *title = item[YTQueueItemTitleKey];
    NSString *author = item[YTQueueItemAuthorKey];

    YTQueueManager *manager = [YTQueueManager sharedManager];
    BOOL sameVideo = [cell.videoId isEqualToString:videoId];
    cell.videoId = videoId;
    cell.moreButton.tag = row;
    cell.indexLabel.text = [NSString stringWithFormat:@"%ld", (long)row + 1];
    cell.badgeLabel.hidden = NO;
    cell.badgeLabel.alpha = row == 0 ? 1.0 : 0.0;
    cell.titleLabel.text = title.length > 0 ? title : @"Loading title…";
    cell.titleLabel.textColor = title.length > 0 ? [UIColor labelColor] : [UIColor secondaryLabelColor];
    cell.channelLabel.text = author.length > 0 ? author : nil;
    cell.accessibilityLabel = [NSString stringWithFormat:@"%ld. %@%@", (long)row + 1, cell.titleLabel.text, author.length > 0 ? [@", " stringByAppendingString:author] : @""];
    [cell setNeedsLayout];

    if (title.length == 0 || author.length == 0) [manager fetchDetailsIfNeededForVideoId:videoId];

    UIImage *thumb = [manager cachedThumbnailForVideoId:videoId];
    if (thumb || !sameVideo) cell.thumbView.image = thumb;
    if (!thumb) {
        __weak YTQueueVideoCell *weakCell = cell;
        [manager loadThumbnailForVideoId:videoId completion:^(UIImage *image) {
            YTQueueVideoCell *strongCell = weakCell;
            if (image && [strongCell.videoId isEqualToString:videoId]) {
                strongCell.thumbView.alpha = 0;
                strongCell.thumbView.image = image;
                [UIView animateWithDuration:0.2 animations:^{ strongCell.thumbView.alpha = 1; }];
            }
        }];
    }
}

// Updates the number, the UP NEXT label and the text of the rows on screen, fading the change in.
- (void)refreshVisibleRowsAnimated:(BOOL)animated {
    for (UITableViewCell *visible in self.tableView.visibleCells) {
        if (![visible isKindOfClass:[YTQueueVideoCell class]]) continue;
        YTQueueVideoCell *cell = (YTQueueVideoCell *)visible;
        NSIndexPath *indexPath = [self.tableView indexPathForCell:cell];
        if (!indexPath || indexPath.section != YTQueueSectionItems || indexPath.row >= (NSInteger)self.items.count) continue;
        NSString *oldNumber = cell.indexLabel.text;
        CGFloat oldBadge = cell.badgeLabel.alpha;
        [self configureVideoCell:cell row:indexPath.row];
        if (!animated) continue;
        if (![oldNumber isEqualToString:cell.indexLabel.text]) {
            NSString *newNumber = cell.indexLabel.text;
            cell.indexLabel.text = oldNumber;
            [UIView transitionWithView:cell.indexLabel duration:0.25 options:UIViewAnimationOptionTransitionCrossDissolve animations:^{
                cell.indexLabel.text = newNumber;
            } completion:nil];
        }
        CGFloat newBadge = cell.badgeLabel.alpha;
        if (newBadge != oldBadge) {
            cell.badgeLabel.alpha = oldBadge;
            [UIView animateWithDuration:0.25 animations:^{ cell.badgeLabel.alpha = newBadge; }];
        }
    }
}

#pragma mark Actions

- (BOOL)tableView:(UITableView *)tableView shouldHighlightRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == YTQueueSectionSettings) return YES;
    return self.items.count > 0;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];

    if (indexPath.section == YTQueueSectionSettings) {
        [self.navigationController pushViewController:[[YTQueueSettingsViewController alloc] init] animated:YES];
        return;
    }

    if (indexPath.row >= (NSInteger)self.items.count) return;
    [self playIndex:indexPath.row];
}

- (void)playIndex:(NSUInteger)index {
    YTQueueManager *manager = [YTQueueManager sharedManager];
    [self leaveKeepingPanel:YES then:^{
        [manager playItemAtIndex:index];
    }];
}

- (void)confirmClear {
    YTQueueManager *manager = [YTQueueManager sharedManager];
    if (manager.count == 0) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Clear the queue?" message:@"All videos in the queue will be removed." preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Clear" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        [manager clear];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)didTapMore:(UIButton *)sender {
    NSUInteger index = sender.tag;
    NSArray *items = self.items;
    if (index >= items.count) return;
    NSString *title = items[index][YTQueueItemTitleKey];
    YTQueueManager *manager = [YTQueueManager sharedManager];

    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:title.length > 0 ? title : nil message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Play now" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [self playIndex:index];
    }]];
    if (index > 0) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"Move to top" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [manager moveItemFromIndex:index toIndex:0];
        }]];
    }
    if (index + 1 < items.count) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"Move to bottom" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [manager moveItemFromIndex:index toIndex:manager.count - 1];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"Remove from queue" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        [manager removeItemAtIndex:index];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = sender;
    sheet.popoverPresentationController.sourceRect = sender.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}

#pragma mark Editing

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
    return indexPath.section == YTQueueSectionItems && self.items.count > 0;
}

- (BOOL)tableView:(UITableView *)tableView canMoveRowAtIndexPath:(NSIndexPath *)indexPath {
    return indexPath.section == YTQueueSectionItems && self.items.count > 1;
}

- (NSIndexPath *)tableView:(UITableView *)tableView targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)sourceIndexPath toProposedIndexPath:(NSIndexPath *)proposedDestinationIndexPath {
    if (proposedDestinationIndexPath.section != YTQueueSectionItems) {
        return [NSIndexPath indexPathForRow:(NSInteger)self.items.count - 1 inSection:YTQueueSectionItems];
    }
    return proposedDestinationIndexPath;
}

- (void)tableView:(UITableView *)tableView moveRowAtIndexPath:(NSIndexPath *)sourceIndexPath toIndexPath:(NSIndexPath *)destinationIndexPath {
    // The table has already moved the row; keep our copy in the same order, so the change from the
    // queue only renumbers the rows (with a fade) instead of reloading the list.
    NSMutableArray *items = [self.items mutableCopy];
    if (sourceIndexPath.row < (NSInteger)items.count && destinationIndexPath.row < (NSInteger)items.count) {
        id item = items[sourceIndexPath.row];
        [items removeObjectAtIndex:sourceIndexPath.row];
        [items insertObject:item atIndex:destinationIndexPath.row];
        _items = items;
    }
    [[YTQueueManager sharedManager] moveItemFromIndex:sourceIndexPath.row toIndex:destinationIndexPath.row];
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (editingStyle == UITableViewCellEditingStyleDelete) {
        [[YTQueueManager sharedManager] removeItemAtIndex:indexPath.row];
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForDeleteConfirmationButtonForRowAtIndexPath:(NSIndexPath *)indexPath {
    return @"Remove";
}

- (UITableViewCellEditingStyle)tableView:(UITableView *)tableView editingStyleForRowAtIndexPath:(NSIndexPath *)indexPath {
    return [self tableView:tableView canEditRowAtIndexPath:indexPath] ? UITableViewCellEditingStyleDelete : UITableViewCellEditingStyleNone;
}

#pragma mark Hold and drag to reorder

- (NSArray<UIDragItem *> *)tableView:(UITableView *)tableView itemsForBeginningDragSession:(id<UIDragSession>)session atIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section != YTQueueSectionItems || self.items.count < 2) return @[];
    UIDragItem *item = [[UIDragItem alloc] initWithItemProvider:[[NSItemProvider alloc] init]];
    item.localObject = indexPath;
    return @[item];
}

- (BOOL)tableView:(UITableView *)tableView dragSessionAllowsMoveOperation:(id<UIDragSession>)session {
    return YES;
}

- (BOOL)tableView:(UITableView *)tableView dragSessionIsRestrictedToDraggingApplication:(id<UIDragSession>)session {
    return YES;
}

- (void)tableView:(UITableView *)tableView dragSessionDidEnd:(id<UIDragSession>)session {
    dispatch_async(dispatch_get_main_queue(), ^{ [self reloadIfPending]; });
}

- (BOOL)tableView:(UITableView *)tableView canHandleDropSession:(id<UIDropSession>)session {
    return session.localDragSession != nil;
}

- (UITableViewDropProposal *)tableView:(UITableView *)tableView dropSessionDidUpdate:(id<UIDropSession>)session withDestinationIndexPath:(NSIndexPath *)destinationIndexPath {
    if (!session.localDragSession || (destinationIndexPath && destinationIndexPath.section != YTQueueSectionItems)) {
        return [[UITableViewDropProposal alloc] initWithDropOperation:UIDropOperationForbidden];
    }
    return [[UITableViewDropProposal alloc] initWithDropOperation:UIDropOperationMove intent:UITableViewDropIntentInsertAtDestinationIndexPath];
}

- (void)tableView:(UITableView *)tableView performDropWithCoordinator:(id<UITableViewDropCoordinator>)coordinator {
    // Moves inside the list are handled by tableView:moveRowAtIndexPath:toIndexPath:.
}

- (void)tableView:(UITableView *)tableView dropSessionDidEnd:(id<UIDropSession>)session {
    dispatch_async(dispatch_get_main_queue(), ^{ [self reloadIfPending]; });
}

@end

#pragma mark - Settings screen

typedef NS_ENUM(NSInteger, YTQueueSettingsSection) {
    YTQueueSettingsSectionPlayback = 0,
    YTQueueSettingsSectionAdding,
    YTQueueSettingsSectionShowing,
    YTQueueSettingsSectionHelp,
    YTQueueSettingsSectionCount
};

typedef NS_ENUM(NSInteger, YTQueueSettingToggle) {
    YTQueueSettingToggleAutoPlay = 1,
    YTQueueSettingToggleCopiedLinks,
    YTQueueSettingToggleShake,
    YTQueueSettingToggleQueueBar,
    YTQueueSettingToggleWatchPanel,
    YTQueueSettingTogglePlayerButton,
};

@implementation YTQueueSettingsViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Settings";
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return YTQueueSettingsSectionCount;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case YTQueueSettingsSectionPlayback: return 1;
        case YTQueueSettingsSectionAdding: return 3;
        case YTQueueSettingsSectionShowing: return 4;
        case YTQueueSettingsSectionHelp: return 1;
        default: return 0;
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    switch (section) {
        case YTQueueSettingsSectionPlayback: return @"Playback";
        case YTQueueSettingsSectionAdding: return @"Adding videos";
        case YTQueueSettingsSectionShowing: return @"Queue on screen";
        case YTQueueSettingsSectionHelp: return @"Help";
        default: return nil;
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    switch (section) {
        case YTQueueSettingsSectionPlayback: return @"When a video ends, the first video in the queue plays next instead of YouTube's autoplay pick.";
        case YTQueueSettingsSectionAdding: return @"On any video, tap ⋯ or press and hold it, then tap Add to YTQueue.";
        case YTQueueSettingsSectionHelp: return @"If the queue doesn't play when a video ends, copy the log right after it happens and paste it in a message.";
        default: return nil;
    }
}

- (UITableViewCell *)cellWithTitle:(NSString *)title symbol:(NSString *)symbol {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.textLabel.text = title;
    cell.textLabel.numberOfLines = 0;
    if (symbol) {
        cell.imageView.image = [UIImage systemImageNamed:symbol];
        cell.imageView.tintColor = [UIColor labelColor];
    }
    return cell;
}

- (UITableViewCell *)toggleCellWithTitle:(NSString *)title symbol:(NSString *)symbol tag:(YTQueueSettingToggle)tag on:(BOOL)on {
    UITableViewCell *cell = [self cellWithTitle:title symbol:symbol];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    UISwitch *toggle = [[UISwitch alloc] init];
    toggle.tag = tag;
    toggle.on = on;
    [toggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];
    cell.accessoryView = toggle;
    return cell;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    YTQueueManager *manager = [YTQueueManager sharedManager];

    switch (indexPath.section) {
        case YTQueueSettingsSectionPlayback:
            return [self toggleCellWithTitle:@"Play the queue when a video ends" symbol:@"play.circle" tag:YTQueueSettingToggleAutoPlay on:manager.autoPlayEnabled];

        case YTQueueSettingsSectionAdding: {
            if (indexPath.row == 2) {
                return [self toggleCellWithTitle:@"Copying a video link adds it" symbol:@"link" tag:YTQueueSettingToggleCopiedLinks on:manager.addCopiedLinksEnabled];
            }
            UITableViewCell *cell = [self cellWithTitle:indexPath.row == 0 ? @"Add the video that's playing" : @"Add a copied link"
                                                 symbol:indexPath.row == 0 ? @"plus.rectangle.on.rectangle" : @"doc.on.clipboard"];
            cell.textLabel.textColor = self.view.tintColor;
            cell.imageView.tintColor = self.view.tintColor;
            return cell;
        }

        case YTQueueSettingsSectionHelp: {
            UITableViewCell *cell = [self cellWithTitle:@"Copy playback log" symbol:@"doc.on.doc"];
            cell.textLabel.textColor = self.view.tintColor;
            cell.imageView.tintColor = self.view.tintColor;
            return cell;
        }

        default:
            switch (indexPath.row) {
                case 0: return [self toggleCellWithTitle:@"Queue under the video" symbol:@"rectangle.bottomhalf.inset.fill" tag:YTQueueSettingToggleWatchPanel on:manager.showWatchPanelEnabled];
                case 1: return [self toggleCellWithTitle:@"Queue button on the player" symbol:@"list.bullet" tag:YTQueueSettingTogglePlayerButton on:manager.showPlayerButtonEnabled];
                case 2: return [self toggleCellWithTitle:@"Queue bar at the bottom" symbol:@"rectangle.bottomthird.inset.fill" tag:YTQueueSettingToggleQueueBar on:manager.showQueueBarEnabled];
                default: return [self toggleCellWithTitle:@"Shake to open the queue" symbol:@"iphone.radiowaves.left.and.right" tag:YTQueueSettingToggleShake on:manager.shakeToOpenEnabled];
            }
    }
}

- (void)toggleChanged:(UISwitch *)toggle {
    YTQueueManager *manager = [YTQueueManager sharedManager];
    switch ((YTQueueSettingToggle)toggle.tag) {
        case YTQueueSettingToggleAutoPlay: manager.autoPlayEnabled = toggle.on; break;
        case YTQueueSettingToggleCopiedLinks: manager.addCopiedLinksEnabled = toggle.on; break;
        case YTQueueSettingToggleShake: manager.shakeToOpenEnabled = toggle.on; break;
        case YTQueueSettingToggleQueueBar: manager.showQueueBarEnabled = toggle.on; break;
        case YTQueueSettingToggleWatchPanel: manager.showWatchPanelEnabled = toggle.on; break;
        case YTQueueSettingTogglePlayerButton: manager.showPlayerButtonEnabled = toggle.on; break;
    }
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    YTQueueManager *manager = [YTQueueManager sharedManager];

    if (indexPath.section == YTQueueSettingsSectionHelp) {
        [UIPasteboard generalPasteboard].string = [manager debugLogText];
        [self showMessage:@"Playback log copied."];
        return;
    }

    if (indexPath.section == YTQueueSettingsSectionAdding && indexPath.row == 0) {
        NSDictionary *current = manager.currentVideoProvider ? manager.currentVideoProvider() : nil;
        NSString *videoId = current[YTQueueItemVideoIdKey];
        if (videoId.length == 0) {
            [self showMessage:@"No video is playing right now."];
        } else if (![manager addVideoId:videoId title:current[YTQueueItemTitleKey]]) {
            [self showMessage:@"That video is already in the queue."];
        } else {
            [self showMessage:@"Added to the queue."];
        }
    } else if (indexPath.section == YTQueueSettingsSectionAdding && indexPath.row == 1) {
        NSString *videoId = [YTQueueManager videoIdFromString:[UIPasteboard generalPasteboard].string];
        if (!videoId) {
            [self showMessage:@"The clipboard doesn't hold a YouTube video link."];
        } else if (![manager addVideoId:videoId title:nil]) {
            [self showMessage:@"That video is already in the queue."];
        } else {
            [self showMessage:@"Added to the queue."];
        }
    }
}

- (void)showMessage:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:nil message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
