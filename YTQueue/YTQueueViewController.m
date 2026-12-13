#import "YTQueueViewController.h"
#import "YTQueueManager.h"

typedef NS_ENUM(NSInteger, YTQueueSection) {
    YTQueueSectionItems = 0,
    YTQueueSectionAdd,
    YTQueueSectionSettings,
    YTQueueSectionClear,
    YTQueueSectionCount
};

typedef NS_ENUM(NSInteger, YTQueueAddRow) {
    YTQueueAddRowCurrent = 0,
    YTQueueAddRowClipboard,
    YTQueueAddRowCount
};

typedef NS_ENUM(NSInteger, YTQueueSettingRow) {
    YTQueueSettingRowAutoPlay = 0,
    YTQueueSettingRowCopiedLinks,
    YTQueueSettingRowShake,
    YTQueueSettingRowQueueBar,
    YTQueueSettingRowWatchPanel,
    YTQueueSettingRowPlayerButton,
    YTQueueSettingRowCount
};

static NSString *const kCellId = @"YTQueueCell";

@implementation YTQueueViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];

    self.title = @"Queue";
    self.navigationItem.leftBarButtonItem = self.editButtonItem;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(close)];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(queueDidChange:) name:YTQueueDidChangeNotification object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)close {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)queueDidChange:(NSNotification *)notification {
    [self.tableView reloadData];
}

- (NSArray<NSDictionary *> *)items {
    return [YTQueueManager sharedManager].items;
}

#pragma mark - Table data

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return YTQueueSectionCount;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case YTQueueSectionItems: return MAX(self.items.count, (NSUInteger)1);
        case YTQueueSectionAdd: return YTQueueAddRowCount;
        case YTQueueSectionSettings: return YTQueueSettingRowCount;
        case YTQueueSectionClear: return 1;
        default: return 0;
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    switch (section) {
        case YTQueueSectionItems: return self.items.count > 0 ? [NSString stringWithFormat:@"Up next (%lu)", (unsigned long)self.items.count] : @"Up next";
        case YTQueueSectionAdd: return @"Add to queue";
        case YTQueueSectionSettings: return @"Settings";
        default: return nil;
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    switch (section) {
        case YTQueueSectionItems: return self.items.count > 0 ? @"Tap a video to play it now. Tap Edit to reorder, or swipe left to remove." : nil;
        case YTQueueSectionAdd: return @"On any video, tap ⋯ or press and hold it, then tap Add to YTQueue. Copying a video's link also adds it.";
        case YTQueueSectionSettings: return @"When a video ends, the first video in the queue plays next instead of YouTube's autoplay pick.";
        default: return nil;
    }
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:kCellId];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:kCellId];

    cell.accessoryView = nil;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    cell.textLabel.textColor = [UIColor labelColor];
    cell.textLabel.textAlignment = NSTextAlignmentNatural;
    cell.textLabel.numberOfLines = 2;
    cell.detailTextLabel.text = nil;
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    cell.imageView.image = nil;

    YTQueueManager *manager = [YTQueueManager sharedManager];

    switch (indexPath.section) {
        case YTQueueSectionItems: {
            NSArray *items = self.items;
            if (items.count == 0) {
                cell.textLabel.text = @"The queue is empty";
                cell.textLabel.textColor = [UIColor secondaryLabelColor];
                cell.selectionStyle = UITableViewCellSelectionStyleNone;
            } else {
                NSDictionary *item = items[indexPath.row];
                NSString *title = item[YTQueueItemTitleKey];
                cell.textLabel.text = [NSString stringWithFormat:@"%ld. %@", (long)indexPath.row + 1, title.length > 0 ? title : @"Loading title…"];
                cell.detailTextLabel.text = item[YTQueueItemVideoIdKey];
            }
            break;
        }

        case YTQueueSectionAdd: {
            cell.textLabel.textColor = self.view.tintColor;
            if (indexPath.row == YTQueueAddRowCurrent) {
                cell.textLabel.text = @"Add the video that's playing";
                cell.imageView.image = [UIImage systemImageNamed:@"play.rectangle"];
            } else {
                cell.textLabel.text = @"Add a copied link";
                cell.imageView.image = [UIImage systemImageNamed:@"doc.on.clipboard"];
            }
            break;
        }

        case YTQueueSectionSettings: {
            UISwitch *toggle = [[UISwitch alloc] init];
            toggle.tag = indexPath.row;
            [toggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = toggle;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;

            switch (indexPath.row) {
                case YTQueueSettingRowAutoPlay:
                    cell.textLabel.text = @"Play the queue when a video ends";
                    toggle.on = manager.autoPlayEnabled;
                    break;
                case YTQueueSettingRowCopiedLinks:
                    cell.textLabel.text = @"Copying a video link adds it";
                    toggle.on = manager.addCopiedLinksEnabled;
                    break;
                case YTQueueSettingRowShake:
                    cell.textLabel.text = @"Shake to open the queue";
                    toggle.on = manager.shakeToOpenEnabled;
                    break;
                case YTQueueSettingRowQueueBar:
                    cell.textLabel.text = @"Show the queue bar at the bottom";
                    toggle.on = manager.showQueueBarEnabled;
                    break;
                case YTQueueSettingRowWatchPanel:
                    cell.textLabel.text = @"Show the queue under the video";
                    toggle.on = manager.showWatchPanelEnabled;
                    break;
                case YTQueueSettingRowPlayerButton:
                    cell.textLabel.text = @"Queue button on the player";
                    toggle.on = manager.showPlayerButtonEnabled;
                    break;
            }
            break;
        }

        case YTQueueSectionClear: {
            cell.textLabel.text = @"Clear queue";
            cell.textLabel.textAlignment = NSTextAlignmentCenter;
            BOOL empty = self.items.count == 0;
            cell.textLabel.textColor = empty ? [UIColor tertiaryLabelColor] : [UIColor systemRedColor];
            cell.selectionStyle = empty ? UITableViewCellSelectionStyleNone : UITableViewCellSelectionStyleDefault;
            break;
        }
    }

    return cell;
}

#pragma mark - Actions

- (void)toggleChanged:(UISwitch *)toggle {
    YTQueueManager *manager = [YTQueueManager sharedManager];
    switch (toggle.tag) {
        case YTQueueSettingRowAutoPlay: manager.autoPlayEnabled = toggle.on; break;
        case YTQueueSettingRowCopiedLinks: manager.addCopiedLinksEnabled = toggle.on; break;
        case YTQueueSettingRowShake: manager.shakeToOpenEnabled = toggle.on; break;
        case YTQueueSettingRowQueueBar: manager.showQueueBarEnabled = toggle.on; break;
        case YTQueueSettingRowWatchPanel: manager.showWatchPanelEnabled = toggle.on; break;
        case YTQueueSettingRowPlayerButton: manager.showPlayerButtonEnabled = toggle.on; break;
    }
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    YTQueueManager *manager = [YTQueueManager sharedManager];

    switch (indexPath.section) {
        case YTQueueSectionItems: {
            NSArray *items = self.items;
            if (indexPath.row >= (NSInteger)items.count) return;
            NSString *videoId = items[indexPath.row][YTQueueItemVideoIdKey];
            [manager removeItemAtIndex:indexPath.row];
            [self dismissViewControllerAnimated:YES completion:^{
                [manager playVideoId:videoId];
            }];
            break;
        }

        case YTQueueSectionAdd: {
            if (indexPath.row == YTQueueAddRowCurrent) {
                NSDictionary *current = manager.currentVideoProvider ? manager.currentVideoProvider() : nil;
                NSString *videoId = current[YTQueueItemVideoIdKey];
                if (videoId.length == 0) {
                    [self showMessage:@"No video is playing right now."];
                } else if (![manager addVideoId:videoId title:current[YTQueueItemTitleKey]]) {
                    [self showMessage:@"That video is already in the queue."];
                }
            } else {
                NSString *videoId = [YTQueueManager videoIdFromString:[UIPasteboard generalPasteboard].string];
                if (!videoId) {
                    [self showMessage:@"The clipboard doesn't hold a YouTube video link."];
                } else if (![manager addVideoId:videoId title:nil]) {
                    [self showMessage:@"That video is already in the queue."];
                }
            }
            break;
        }

        case YTQueueSectionClear: {
            if (self.items.count == 0) return;
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Clear the queue?" message:nil preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
            [alert addAction:[UIAlertAction actionWithTitle:@"Clear" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
                [manager clear];
            }]];
            [self presentViewController:alert animated:YES completion:nil];
            break;
        }
    }
}

- (void)showMessage:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:nil message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - Editing

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
    return indexPath.section == YTQueueSectionItems && self.items.count > 0;
}

- (BOOL)tableView:(UITableView *)tableView canMoveRowAtIndexPath:(NSIndexPath *)indexPath {
    return indexPath.section == YTQueueSectionItems && self.items.count > 1;
}

- (NSIndexPath *)tableView:(UITableView *)tableView targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)sourceIndexPath toProposedIndexPath:(NSIndexPath *)proposedDestinationIndexPath {
    if (proposedDestinationIndexPath.section < YTQueueSectionItems) return [NSIndexPath indexPathForRow:0 inSection:YTQueueSectionItems];
    if (proposedDestinationIndexPath.section > YTQueueSectionItems) return [NSIndexPath indexPathForRow:(NSInteger)self.items.count - 1 inSection:YTQueueSectionItems];
    return proposedDestinationIndexPath;
}

- (void)tableView:(UITableView *)tableView moveRowAtIndexPath:(NSIndexPath *)sourceIndexPath toIndexPath:(NSIndexPath *)destinationIndexPath {
    [[YTQueueManager sharedManager] moveItemFromIndex:sourceIndexPath.row toIndex:destinationIndexPath.row];
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (editingStyle == UITableViewCellEditingStyleDelete) {
        [[YTQueueManager sharedManager] removeItemAtIndex:indexPath.row];
    }
}

- (UITableViewCellEditingStyle)tableView:(UITableView *)tableView editingStyleForRowAtIndexPath:(NSIndexPath *)indexPath {
    return [self tableView:tableView canEditRowAtIndexPath:indexPath] ? UITableViewCellEditingStyleDelete : UITableViewCellEditingStyleNone;
}

- (BOOL)tableView:(UITableView *)tableView shouldIndentWhileEditingRowAtIndexPath:(NSIndexPath *)indexPath {
    return indexPath.section == YTQueueSectionItems;
}

@end
