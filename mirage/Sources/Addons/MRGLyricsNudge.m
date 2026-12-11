// Add-on "Lyrics nudge" (Now Playing): a song's synced lines, moved a quarter second at a time to sit on the
// beat the file actually has. One shift per song, kept on this phone by URI. It is added to Vitrine's Delay
// (SGKaraokeSetExtraDelay), and Pop-up lyrics and Lyrics backdrop read that same clock. Its page lists the song
// that is on, an Earlier / Later pair and Reset, then every song it holds a shift for, swipe to forget.
// Positive moves the lines later: the highlight waits.
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <math.h>
#import "MRGAddon.h"
#import "MRGAddons.h"
#import "MRGPrefs.h"
#import "MRGPlayer.h"
#import "MRGNowKit.h"
#import "MRGLyricsNudge.h"
#import "MRGSafe.h"
#import "MRGDJLog.h"
#import <dlfcn.h>

static NSString *const kAddon = @"lyrics-nudge";
static NSString *const kSongs = @"songs";
static const NSInteger kStep = 250;     // a quarter second: enough to see, small enough to land
static const NSInteger kLimit = 5000;   // five seconds either way, then the lines aren't late, the source is wrong

NSString *const MRGLyricsNudgeChangedNotification = @"MRGLyricsNudgeChangedNotification";

static NSMutableDictionary<NSString *, NSDictionary *> *sSongs;
static NSString *sNowURI;
static NSInteger sNowMS;

BOOL MRGLyricsNudgeInstalled(void) { return MRGAddonInstalled(kAddon); }

static NSString *storeKey(void) { return MRGAddonSettingKey(kAddon, kSongs); }

static NSMutableDictionary<NSString *, NSDictionary *> *songs(void) {
    if (sSongs) return sSongs;
    sSongs = [NSMutableDictionary dictionary];
    id stored = [NSUserDefaults.standardUserDefaults dictionaryForKey:storeKey()];
    if ([stored isKindOfClass:NSDictionary.class]) {
        for (id key in stored) {
            NSDictionary *row = stored[key];
            if (![key isKindOfClass:NSString.class] || ![row isKindOfClass:NSDictionary.class]) continue;
            NSNumber *ms = row[@"ms"];
            if (![ms isKindOfClass:NSNumber.class] || ms.integerValue == 0) continue;
            sSongs[key] = row;
        }
    }
    return sSongs;
}

static void save(void) {
    [NSUserDefaults.standardUserDefaults setObject:[songs() copy] forKey:storeKey()];
}

static NSInteger shiftFor(NSString *uri) {
    if (![uri isKindOfClass:NSString.class]) return 0;
    NSNumber *ms = songs()[uri][@"ms"];
    return [ms isKindOfClass:NSNumber.class] ? ms.integerValue : 0;
}

static NSString *playingURI(void) {
    NSDictionary *now = MRGNowPlaying();
    NSString *uri = now[@"uri"];
    return [uri isKindOfClass:NSString.class] ? uri : nil;
}

NSInteger MRGLyricsNudgeForURI(NSString *uri) { return shiftFor(uri); }

void MRGLyricsNudgeSet(NSString *uri, NSInteger ms, NSString *title, NSString *artist) {
    if (![uri isKindOfClass:NSString.class] || !uri.length) return;
    ms = MAX(-kLimit, MIN(kLimit, ms));
    NSMutableDictionary *d = [songs() mutableCopy];
    if (!ms) [d removeObjectForKey:uri];
    else d[uri] = @{@"ms": @(ms),
                    @"title": title ?: @"",
                    @"artist": artist ?: @"",
                    @"at": [NSDate date]};
    sSongs = [d mutableCopy];
    save();
    if ([uri isEqual:sNowURI ?: @""]) sNowMS = ms;
    [NSNotificationCenter.defaultCenter postNotificationName:MRGLyricsNudgeChangedNotification object:nil];
    MRGDJLog(@"lyrics-nudge: %@ %@", uri, MRGLyricsNudgeText(ms));
}

void MRGLyricsNudgeBump(NSString *uri, NSInteger deltaMS, NSString *title, NSString *artist) {
    NSInteger ms = shiftFor(uri) + deltaMS;
    // Snap to the step so a song never holds 0.13 s nobody asked for.
    ms = (NSInteger)(llround((double)ms / kStep) * kStep);
    MRGLyricsNudgeSet(uri, ms, title, artist);
}

void MRGLyricsNudgeForget(NSString *uri) { MRGLyricsNudgeSet(uri, 0, nil, nil); }

void MRGLyricsNudgeForgetAll(void) {
    sSongs = [NSMutableDictionary dictionary];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:storeKey()];
    sNowMS = 0;
    [NSNotificationCenter.defaultCenter postNotificationName:MRGLyricsNudgeChangedNotification object:nil];
    MRGDJLog(@"lyrics-nudge: all shifts forgotten");
}

NSArray<NSDictionary *> *MRGLyricsNudgeSongs(void) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *uri in songs()) {
        NSMutableDictionary *row = [songs()[uri] mutableCopy];
        row[@"uri"] = uri;
        [out addObject:row];
    }
    [out sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSDate *x = a[@"at"], *y = b[@"at"];
        if ([x isKindOfClass:NSDate.class] && [y isKindOfClass:NSDate.class]) return [y compare:x];
        return NSOrderedSame;
    }];
    return out;
}

NSString *MRGLyricsNudgeText(NSInteger ms) {
    if (!ms) return @"On time";
    double s = (double)ms / 1000.0;
    NSString *amount = [NSString stringWithFormat:@"%.2f s ", fabs(s)];
    return ms > 0 ? [amount stringByAppendingString:@"later"] : [amount stringByAppendingString:@"earlier"];
}

// The tick reads this at ten times a second, so the playing song's shift is kept rather than looked up each time.
static void syncNow(void) {
    NSString *uri = playingURI();
    if ([uri isEqualToString:sNowURI ?: @""]) return;
    sNowURI = [uri copy];
    sNowMS = shiftFor(uri);
}

NSInteger MRGLyricsNudgeMS(void) {
    if (!MRGLyricsNudgeInstalled()) return 0;
    // The lock screen reads the clock off the main thread. The playing song is synced on main.
    if (NSThread.isMainThread) syncNow();
    return sNowMS;
}

// Vitrine adds this to its Delay. Both tweaks are loaded before the main queue runs; a miss is tried again there.
static void attachLyricsClock(void) {
    void (*set)(NSInteger (*)(void)) = (void (*)(NSInteger (*)(void)))dlsym(RTLD_DEFAULT, "SGKaraokeSetExtraDelay");
    if (set) set(MRGLyricsNudgeMS);
}

#pragma mark - the page

@interface MRGLyricsNudgePage : UITableViewController
@end
@implementation MRGLyricsNudgePage {
    NSDictionary *_now;
    NSArray<NSDictionary *> *_rows;
    id _trackObserver, _changeObserver;
}

- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Lyrics nudge";
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.tableView.backgroundColor = UIColor.blackColor;
    self.tableView.tintColor = MRGAccent();
    self.tableView.tableHeaderView = MRGAddonBatteryHeader(kAddon, self.view.bounds.size.width);
    __weak typeof(self) weak = self;
    _trackObserver = [NSNotificationCenter.defaultCenter addObserverForName:MRGPlayerTrackChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) { [weak reload]; }];
    _changeObserver = [NSNotificationCenter.defaultCenter addObserverForName:MRGLyricsNudgeChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) { [weak reload]; }];
    [self reload];
}

- (void)dealloc {
    if (_trackObserver) [NSNotificationCenter.defaultCenter removeObserver:_trackObserver];
    if (_changeObserver) [NSNotificationCenter.defaultCenter removeObserver:_changeObserver];
}

- (void)reload {
    _now = MRGNowPlaying();
    _rows = MRGLyricsNudgeSongs();
    [self.tableView reloadData];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return 3; }

- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s {
    if (s == 0) return 4;                         // the song, later, earlier, reset
    if (s == 1) return MAX(1, (NSInteger)_rows.count) + (_rows.count ? 1 : 0);
    return 1;
}

- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s {
    if (s == 0) return @"This song";
    if (s == 1) return @"Shifted songs";
    return nil;
}

- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    if (s == 0) return @"One clock for this song: Pop-up lyrics, Lyrics backdrop, Vitrine's lyrics, the lock screen and the Live Activity. A quarter second a tap, five seconds at most. Positive shifts hold the lines back. The Lyrics page's Delay is added on top.";
    if (s == 1) return _rows.count ? @"Swiping a song to the left forgets its shift." : nil;
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    return MRGSafeCell(ip, ^UITableViewCell *{
        UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        NSString *uri = self->_now[@"uri"];
        BOOL song = [uri hasPrefix:@"spotify:track:"] && ![self->_now[@"ad"] boolValue];
        if (ip.section == 0) {
            if (ip.row == 0) {
                c.textLabel.text = song ? (self->_now[@"title"] ?: @"Unknown song") : @"Nothing playing";
                c.textLabel.textColor = song ? UIColor.whiteColor : UIColor.secondaryLabelColor;
                c.detailTextLabel.text = song ? [NSString stringWithFormat:@"%@ · %@", self->_now[@"artist"] ?: @"", MRGLyricsNudgeText(shiftFor(uri))] : @"A song has to be on the player.";
                c.detailTextLabel.textColor = song ? MRGAccent() : UIColor.secondaryLabelColor;
                c.selectionStyle = UITableViewCellSelectionStyleNone;
                return c;
            }
            BOOL later = ip.row == 1;
            c.textLabel.text = later ? @"Lines later" : @"Lines earlier";
            c.imageView.image = [UIImage systemImageNamed:later ? @"plus.circle.fill" : @"minus.circle.fill"];
            c.imageView.tintColor = song ? MRGAccent() : UIColor.tertiaryLabelColor;
            c.textLabel.textColor = song ? UIColor.whiteColor : UIColor.secondaryLabelColor;
            if (ip.row == 3) {
                c.textLabel.text = @"Reset this song";
                c.imageView.image = [UIImage systemImageNamed:@"arrow.counterclockwise.circle.fill"];
                c.imageView.tintColor = shiftFor(uri) ? UIColor.systemOrangeColor : UIColor.tertiaryLabelColor;
            }
            c.detailTextLabel.text = ip.row == 3 ? nil : @"0.25 s";
            c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
            c.selectionStyle = song ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
            return c;
        }
        if (ip.section == 1) {
            if (!self->_rows.count) {
                c.textLabel.text = @"None yet";
                c.detailTextLabel.text = @"A shift is kept only while it isn't zero.";
                c.textLabel.textColor = UIColor.secondaryLabelColor;
                c.selectionStyle = UITableViewCellSelectionStyleNone;
                return c;
            }
            if (ip.row == (NSInteger)self->_rows.count) {
                c.textLabel.text = @"Forget all of them";
                c.textLabel.textColor = UIColor.systemRedColor;
                c.imageView.image = [UIImage systemImageNamed:@"trash.fill"];
                c.imageView.tintColor = UIColor.systemRedColor;
                return c;
            }
            NSDictionary *row = self->_rows[ip.row];
            c.textLabel.text = [row[@"title"] length] ? row[@"title"] : @"Unknown song";
            NSString *artist = row[@"artist"] ?: @"";
            c.detailTextLabel.text = artist.length ? [NSString stringWithFormat:@"%@ · %@", artist, MRGLyricsNudgeText([row[@"ms"] integerValue])] : MRGLyricsNudgeText([row[@"ms"] integerValue]);
            c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
            c.selectionStyle = UITableViewCellSelectionStyleNone;
            return c;
        }
        c.textLabel.text = MRGLyricsNudgeInstalled() ? @"On" : @"Off — turn it on in the shop";
        c.textLabel.textColor = UIColor.secondaryLabelColor;
        c.detailTextLabel.text = @"On the same clock as Vitrine's lyrics.";
        c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
        c.selectionStyle = UITableViewCellSelectionStyleNone;
        return c;
    });
}

- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    NSString *uri = _now[@"uri"];
    if (![uri hasPrefix:@"spotify:track:"]) return;
    NSString *title = _now[@"title"], *artist = _now[@"artist"];
    if (ip.section == 0 && ip.row >= 1) {
        [[UIImpactFeedbackGenerator new] impactOccurred];
        if (ip.row == 3) MRGLyricsNudgeSet(uri, 0, title, artist);
        else MRGLyricsNudgeBump(uri, ip.row == 1 ? kStep : -kStep, title, artist);
        return;
    }
    if (ip.section == 1 && _rows.count && ip.row == (NSInteger)_rows.count) {
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Forget every shift?" message:@"Songs go back to their own timing." preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
        [a addAction:[UIAlertAction actionWithTitle:@"Forget" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) { MRGLyricsNudgeForgetAll(); }]];
        [self presentViewController:a animated:YES completion:nil];
    }
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)t trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)ip {
    if (ip.section != 1 || ip.row >= (NSInteger)_rows.count) return nil;
    NSDictionary *row = _rows[ip.row];
    UIContextualAction *forget = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:@"Forget" handler:^(UIContextualAction *a, UIView *v, void (^done)(BOOL)) {
        MRGLyricsNudgeForget(row[@"uri"]);
        done(YES);
    }];
    return [UISwipeActionsConfiguration configurationWithActions:@[forget]];
}
@end

#pragma mark - the add-on

@interface MRGLyricsNudgeAddon : NSObject <MRGAddon>
@end
@implementation MRGLyricsNudgeAddon
- (NSString *)addonID { return kAddon; }
- (NSString *)addonName { return @"Lyrics nudge"; }
- (NSString *)addonCategory { return @"Now Playing"; }
- (NSString *)addonVersion { return @"1.0"; }
- (NSString *)addonDescription { return @"Move a song's synced lines a quarter second at a time. The same shift reaches Vitrine's lyrics, the lock screen and the Live Activity."; }
- (NSInteger)addonBatteryImpact { return 0; }
- (NSString *)addonBatteryNote { return @"Low: one number per song, read where the lines already tick."; }
- (UIViewController *)addonSettingsController { return [MRGLyricsNudgePage new]; }
- (NSArray<MRGAddonSetting *> *)addonSettings { return @[]; }
- (void)addonDidEnable {
    sNowURI = nil;
    syncNow();
    [NSUserDefaults.standardUserDefaults setObject:[songs() copy] forKey:storeKey()];
}
- (void)addonDidDisable {
    sNowURI = nil;
    sNowMS = 0;
    [NSNotificationCenter.defaultCenter postNotificationName:MRGLyricsNudgeChangedNotification object:nil];
    // The lock screen rebuilds its artwork when the delay it last read changes, and it hears that from defaults.
    [NSUserDefaults.standardUserDefaults setObject:[songs() copy] forKey:storeKey()];
}
- (NSString *)addonSummary {
    NSUInteger count = MRGLyricsNudgeSongs().count;
    return count ? [NSString stringWithFormat:@"%lu song%@", (unsigned long)count, count == 1 ? @"" : @"s"] : @"None yet";
}
@end

__attribute__((constructor)) static void MRGLyricsNudgeInit(void) {
    MRGAddonRegister([MRGLyricsNudgeAddon new]);
    attachLyricsClock();
    dispatch_async(dispatch_get_main_queue(), ^{
        attachLyricsClock();
        NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
        [nc addObserverForName:MRGPlayerTrackChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
            if (!MRGLyricsNudgeInstalled()) return;
            sNowURI = nil;      // the new song's shift, before the next line is chosen
            syncNow();
            @try { MRGNowRelayout(); } @catch (NSException *e) { MRGDJLog(@"caught %@: %@", e.name, e.reason); }
        }];
        [nc addObserverForName:MRGSettingsChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
            if (!MRGLyricsNudgeInstalled()) return;
            sNowURI = nil;
            syncNow();
            @try { MRGNowRelayout(); } @catch (NSException *e) { MRGDJLog(@"caught %@: %@", e.name, e.reason); }
        }];
    });
}
