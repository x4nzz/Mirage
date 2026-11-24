// Add-on "Rediscover" (Library): songs this phone heard you play more than once, and then left alone — the deep
// end of your own listening, not a recommendation. Everything comes from Mirage's play history (what it recorded
// here, plus an imported Spotify history); a song is listed only if it was really played, and only if it has not
// been played since the cutoff. Play all, Shuffle, or keep it as a playlist.
// The page says what the list is built from, so an empty history is never mistaken for an empty taste.
#import <UIKit/UIKit.h>
#import "MRGAddon.h"
#import "MRGAddons.h"
#import "MRGPrefs.h"
#import "MRGPlayer.h"
#import "MRGHistory.h"
#import "MRGPlaylists.h"
#import "MRGSafe.h"
#import "MRGDJLog.h"

static NSString *const kAddon = @"rediscover";

static NSString *monthsName(NSInteger index) {
    switch (index) {
        case 0: return @"3 months";
        case 1: return @"6 months";
        case 2: return @"a year";
        default: return @"2 years";
    }
}

static NSInteger monthsFor(NSInteger index) { return @[@3, @6, @12, @24][MAX(0, MIN(3, index))].integerValue; }
static NSInteger playsWanted(void) { return @[@2, @3, @5][MAX(0, MIN(2, MRGAddonInteger(kAddon, @"plays", 0)))].integerValue; }
static NSInteger monthsWanted(void) { return monthsFor(MRGAddonInteger(kAddon, @"months", 1)); }

// Songs played `playsWanted` times or more, last heard before the cutoff, most played first. The whole history
// index is read, so an imported export counts as much as the plays Mirage recorded here.
static NSArray<NSDictionary *> *leftBehind(void) {
    NSDate *cutoff = [NSDate dateWithTimeIntervalSinceNow:-(NSTimeInterval)monthsWanted() * 30 * 86400];
    return MRGHistoryTracksLeftBehind((NSUInteger)playsWanted(), cutoff, 60);
}

static void playList(NSArray<NSDictionary *> *list, void (^done)(NSString *note)) {
    if (!list.count) { done(@"Nothing to play"); return; }
    MRGPlayContextURI(list[0][@"uri"], nil, ^(BOOL ok, NSString *error) {
        if (!ok) { done(error ?: @"Spotify didn't start it"); return; }
        NSMutableArray *rest = [NSMutableArray array];
        for (NSUInteger i = 1; i < list.count; i++) [rest addObject:list[i][@"uri"]];
        if (!rest.count) { done(nil); return; }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            MRGQueueTracks(rest, ^(BOOL qok, NSString *qerr) {
                done(qok ? nil : [@"Playing, but Spotify wouldn't queue the rest: " stringByAppendingString:qerr ?: @"refused"]);
            });
        });
    });
}

#pragma mark - the page

@interface MRGRediscoverPage : UITableViewController
@end

@implementation MRGRediscoverPage {
    NSArray<NSDictionary *> *_rows;
    NSString *_note;
    id _observer;
}

- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Rediscover";
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.tableView.backgroundColor = UIColor.blackColor;
    self.tableView.tintColor = MRGAccent();
    self.tableView.tableHeaderView = MRGAddonBatteryHeader(kAddon, self.view.bounds.size.width);
    __weak typeof(self) weak = self;
    _observer = [NSNotificationCenter.defaultCenter addObserverForName:MRGHistoryChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) { [weak reload]; }];
    [self reload];
}

- (void)dealloc { if (_observer) [NSNotificationCenter.defaultCenter removeObserver:_observer]; }

- (void)reload {
    _rows = leftBehind();
    [self.tableView reloadData];
}

- (void)say:(NSString *)note {
    _note = note;
    [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:0] withRowAnimation:UITableViewRowAnimationNone];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return 3; }

- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s {
    if (s == 0) return 2;                                  // the two pickers
    if (s == 1) return 3;                                  // play all, shuffle, save
    return MAX(1, (NSInteger)_rows.count);
}

- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s {
    if (s == 1) return _rows.count ? [NSString stringWithFormat:@"%lu song%@", (unsigned long)_rows.count, _rows.count == 1 ? @"" : @"s"] : @"Nothing left behind";
    if (s == 2) return _rows.count ? @"Most played first" : nil;
    return nil;
}

- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    if (s == 0) return [NSString stringWithFormat:@"Songs you played %ld times or more and haven't played for %@. From Mirage's own history of this phone, plus any Spotify history you imported.",
                        (long)playsWanted(), monthsName(MRGAddonInteger(kAddon, @"months", 1))];
    if (s == 1) return _note;
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    return MRGSafeCell(ip, ^UITableViewCell *{
        UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
        if (ip.section == 0) {
            NSString *key = ip.row == 0 ? @"plays" : @"months";
            c.textLabel.text = ip.row == 0 ? @"Played at least" : @"Not played for";
            NSArray *items = ip.row == 0 ? @[@"Twice", @"3 times", @"5 times"] : @[@"3 months", @"6 months", @"A year", @"2 years"];
            UISegmentedControl *seg = [[UISegmentedControl alloc] initWithItems:items];
            NSInteger stored = MRGAddonInteger(kAddon, key, ip.row == 0 ? 0 : 1);
            seg.selectedSegmentIndex = MAX(0, MIN((NSInteger)items.count - 1, stored));
            seg.selectedSegmentTintColor = MRGAccent();
            [seg setTitleTextAttributes:@{NSForegroundColorAttributeName: MRGOnAccent()} forState:UIControlStateSelected];
            seg.tag = ip.row;
            seg.apportionsSegmentWidthsByContent = YES;
            [seg addTarget:self action:@selector(picked:) forControlEvents:UIControlEventValueChanged];
            seg.translatesAutoresizingMaskIntoConstraints = NO;
            [c.contentView addSubview:seg];
            [NSLayoutConstraint activateConstraints:@[
                [seg.leadingAnchor constraintEqualToAnchor:c.contentView.layoutMarginsGuide.leadingAnchor],
                [seg.trailingAnchor constraintEqualToAnchor:c.contentView.layoutMarginsGuide.trailingAnchor],
                [seg.topAnchor constraintEqualToAnchor:c.contentView.topAnchor constant:10],
                [seg.bottomAnchor constraintEqualToAnchor:c.contentView.bottomAnchor constant:-10],
            ]];
            c.selectionStyle = UITableViewCellSelectionStyleNone;
            return c;
        }
        if (ip.section == 1) {
            BOOL has = self->_rows.count > 0;
            c.textLabel.text = ip.row == 0 ? @"Play all" : ip.row == 1 ? @"Shuffle them" : @"Save as a playlist";
            c.imageView.image = [UIImage systemImageNamed:ip.row == 0 ? @"play.fill" : ip.row == 1 ? @"shuffle" : @"plus.rectangle.on.rectangle"];
            c.textLabel.textColor = has ? MRGAccent() : UIColor.secondaryLabelColor;
            c.imageView.tintColor = c.textLabel.textColor;
            c.detailTextLabel.text = ip.row == 2 ? @"Rediscovered" : nil;
            c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
            return c;
        }
        if (!self->_rows.count) {
            c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
            c.textLabel.text = @"Nothing yet";
            c.textLabel.textColor = UIColor.secondaryLabelColor;
            c.detailTextLabel.text = @"Mirage lists what it has seen you play; the list fills as the months do.";
            c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
            c.selectionStyle = UITableViewCellSelectionStyleNone;
            return c;
        }
        NSDictionary *row = self->_rows[ip.row];
        c.textLabel.text = [row[@"title"] length] ? row[@"title"] : @"Unknown song";
        NSString *artist = row[@"artist"] ?: @"";
        c.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %ld plays", artist, (long)[row[@"plays"] integerValue]];
        c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
        return c;
    });
}

- (CGFloat)tableView:(UITableView *)t heightForRowAtIndexPath:(NSIndexPath *)ip { return ip.section == 0 ? 56 : 48; }

- (void)picked:(UISegmentedControl *)seg {
    [NSUserDefaults.standardUserDefaults setInteger:seg.selectedSegmentIndex forKey:MRGAddonSettingKey(kAddon, seg.tag == 0 ? @"plays" : @"months")];
    [self reload];
}

- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    if (ip.section == 2) {
        if (!_rows.count) return;
        playList(@[_rows[ip.row]], ^(NSString *note) { [self say:note]; });
        return;
    }
    if (ip.section != 1 || !_rows.count) return;
    if (ip.row == 2) {
        NSString *name = [NSString stringWithFormat:@"Rediscovered · %@", monthsName(MRGAddonInteger(kAddon, @"months", 1))];
        NSMutableArray *uris = [NSMutableArray array];
        for (NSDictionary *row in _rows) [uris addObject:row[@"uri"]];
        [[UIImpactFeedbackGenerator new] impactOccurred];
        [self say:@"Saving…"];
        MRGPlaylistCreate(name, uris, ^(BOOL ok, NSString *uri, NSString *error) {
            [self say:ok ? [NSString stringWithFormat:@"Saved “%@” (%lu songs)", name, (unsigned long)uris.count] : [@"Spotify wouldn't save it: " stringByAppendingString:error ?: @"refused"]];
        });
        return;
    }
    NSArray *list = _rows;
    if (ip.row == 1) {
        NSMutableArray *shuffled = [_rows mutableCopy];
        for (NSInteger i = (NSInteger)shuffled.count - 1; i > 0; i--) [shuffled exchangeObjectAtIndex:i withObjectAtIndex:(NSUInteger)arc4random_uniform((uint32_t)i + 1)];
        list = shuffled;
    }
    [self say:nil];
    playList(list, ^(NSString *note) { [self say:note]; });
}
@end

#pragma mark - the add-on

@interface MRGRediscoverAddon : NSObject <MRGAddon>
@end
@implementation MRGRediscoverAddon
- (NSString *)addonID { return kAddon; }
- (NSString *)addonName { return @"Rediscover"; }
- (NSString *)addonCategory { return @"Library"; }
- (NSString *)addonVersion { return @"1.0"; }
- (NSString *)addonDescription { return @"Songs you loved and left alone, from your own history."; }
- (NSInteger)addonBatteryImpact { return 0; }
- (NSString *)addonBatteryNote { return @"Low: the list is built when you open the page."; }
- (UIViewController *)addonSettingsController { return [MRGRediscoverPage new]; }
- (NSArray<MRGAddonSetting *> *)addonSettings { return @[]; }
- (void)addonDidEnable {}
- (void)addonDidDisable {}
- (NSString *)addonSummary {
    NSInteger count = (NSInteger)leftBehind().count;
    return count ? [NSString stringWithFormat:@"%ld song%@", (long)count, count == 1 ? @"" : @"s"] : @"None yet";
}
@end

__attribute__((constructor)) static void MRGRediscoverInit(void) {
    MRGAddonRegister([MRGRediscoverAddon new]);
}
