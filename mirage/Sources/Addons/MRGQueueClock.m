// Add-on "Queue clock" (Now Playing): a small glass pill on the cover's top-right corner saying what is left of the
// queue — how many songs and about how long ("12 · ≈41m"). It reads Spotify's own queue (MRGFetchQueue: no network)
// and the lengths Mirage has already seen the player report, so a song it has never played is counted at the median
// length it does know, and the estimate says ≈ while any of them is a guess.
// Tap it for the breakdown: songs left, minutes left, the next three, and how many lengths are known. Nothing runs
// on a timer: one read when the song changes (at most one every 15 s), and the pill is placed by the Now Playing kit
// like Up Next's row (cover's bottom).
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <math.h>
#import <objc/runtime.h>
#import "MRGAddon.h"
#import "MRGAddons.h"
#import "MRGPrefs.h"
#import "MRGPlayer.h"
#import "MRGNowKit.h"
#import "MRGDJLog.h"

static NSString *const kAddon = @"queue-clock";
static char kChipKey;

static NSMutableDictionary<NSString *, NSNumber *> *sLengths;   // uri -> seconds, from the player itself
static NSArray<NSDictionary *> *sUpNext;                        // the last queue read (provider "queue" + context)
static CFTimeInterval sLastFetch;

#pragma mark - lengths

static NSMutableDictionary<NSString *, NSNumber *> *lengths(void) {
    if (sLengths) return sLengths;
    id stored = [NSUserDefaults.standardUserDefaults dictionaryForKey:MRGAddonSettingKey(kAddon, @"lengths")];
    sLengths = [NSMutableDictionary dictionary];
    if ([stored isKindOfClass:NSDictionary.class]) {
        for (NSString *uri in stored) {
            NSNumber *v = stored[uri];
            if ([uri isKindOfClass:NSString.class] && [v isKindOfClass:NSNumber.class] && v.doubleValue > 20) sLengths[uri] = v;
        }
    }
    return sLengths;
}

static void saveLengths(void) {
    NSDictionary *d = lengths();
    // A few hundred songs is plenty for a queue of thirty; past that, start over rather than grow without end.
    if (d.count > 800) { [lengths() removeAllObjects]; d = lengths(); }
    [NSUserDefaults.standardUserDefaults setObject:d forKey:MRGAddonSettingKey(kAddon, @"lengths")];
}

// The player's own duration for the song that is on: the only lengths Mirage can get without the Web API
// (which answers 404 to this token), so every length here was really played at some point.
static void rememberNow(void) {
    NSDictionary *now = MRGNowPlaying();
    NSString *uri = now[@"uri"];
    if (![uri hasPrefix:@"spotify:track:"]) return;
    double pos = 0, dur = 0;
    if (!MRGPlayerProgress(&pos, &dur) || dur < 20) return;
    if (fabs(lengths()[uri].doubleValue - dur) < 1) return;
    lengths()[uri] = @(dur);
    saveLengths();
}

static double medianLength(void) {
    NSArray *all = [lengths() allValues];
    if (!all.count) return 210;   // about three and a half minutes: the stand-in until a few songs are known
    NSArray *sorted = [all sortedArrayUsingSelector:@selector(compare:)];
    return [sorted[sorted.count / 2] doubleValue];
}

#pragma mark - the estimate

typedef struct {
    NSUInteger songs;
    NSUInteger known;
    double seconds;      // known lengths plus the median for the rest
    BOOL guessed;
} MRGQueueEstimate;

static MRGQueueEstimate estimateFor(NSArray<NSDictionary *> *upNext) {
    MRGQueueEstimate e = {0, 0, 0, NO};
    double fallback = medianLength();
    for (NSDictionary *t in upNext) {
        NSString *uri = t[@"uri"];
        if (![uri hasPrefix:@"spotify:track:"] || [t[@"ad"] boolValue]) continue;
        e.songs++;
        NSNumber *len = lengths()[uri];
        if (len) { e.known++; e.seconds += len.doubleValue; }
        else { e.seconds += fallback; e.guessed = YES; }
    }
    return e;
}

// "41m", "1h 12m", "38s"
static NSString *clockText(double seconds) {
    NSInteger total = (NSInteger)llround(seconds);
    if (total < 60) return [NSString stringWithFormat:@"%lds", (long)MAX(0, total)];
    NSInteger minutes = (total + 30) / 60;
    if (minutes < 60) return [NSString stringWithFormat:@"%ldm", (long)minutes];
    return [NSString stringWithFormat:@"%ldh %ldm", (long)(minutes / 60), (long)(minutes % 60)];
}

static NSString *pillText(MRGQueueEstimate e) {
    if (!e.songs) return nil;
    if (!e.known) return [NSString stringWithFormat:@"%lu", (unsigned long)e.songs];
    return [NSString stringWithFormat:@"%lu · %@%@", (unsigned long)e.songs, e.guessed ? @"≈" : @"", clockText(e.seconds)];
}

#pragma mark - the pill

@interface MRGQueueChip : UIView
- (void)refresh;
@end

@implementation MRGQueueChip {
    UIVisualEffectView *_glass;
    UILabel *_label;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.layer.zPosition = 30;
    _glass = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
    _glass.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    _glass.layer.cornerRadius = 13;
    _glass.layer.cornerCurve = kCACornerCurveContinuous;
    _glass.clipsToBounds = YES;
    _glass.userInteractionEnabled = NO;
    [self addSubview:_glass];
    _label = [UILabel new];
    _label.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightSemibold];
    _label.textColor = UIColor.whiteColor;
    _label.textAlignment = NSTextAlignmentCenter;
    [_glass.contentView addSubview:_label];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapped)];
    [self addGestureRecognizer:tap];
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _glass.frame = self.bounds;
    _label.frame = CGRectInset(self.bounds, 10, 0);
}

- (void)sizeToFit {
    [super sizeToFit];
    [_label sizeToFit];
    CGSize want = CGSizeMake(ceil(_label.bounds.size.width) + 20, 26);
    CGRect f = self.frame;
    f.size = want;
    self.frame = f;
}

- (void)refresh {
    rememberNow();
    MRGQueueEstimate e = estimateFor(sUpNext ?: @[]);
    NSString *text = pillText(e);
    self.hidden = text.length == 0;
    _label.text = text;
    [self sizeToFit];
    self.accessibilityLabel = e.songs ? [NSString stringWithFormat:@"Queue: %lu songs, about %@ left", (unsigned long)e.songs, clockText(e.seconds)] : @"Queue empty";
}

- (void)tapped {
    if (!sUpNext) {
        // A failed read must not send this straight back into another read.
        [self fetchNow:^(BOOL ok) {
            if (ok) [self tapped];
            else [self tell:@"Queue" body:@"Spotify didn't answer the queue read."];
        }];
        return;
    }
    MRGQueueEstimate e = estimateFor(sUpNext);
    if (!e.songs) {
        [self tell:@"Queue" body:@"Nothing queued after this song."];
        return;
    }
    NSMutableArray *lines = [NSMutableArray array];
    [lines addObject:[NSString stringWithFormat:@"%lu songs left", (unsigned long)e.songs]];
    [lines addObject:[NSString stringWithFormat:@"%@%@ left", e.guessed ? @"About " : @"", clockText(e.seconds)]];
    NSMutableArray *next = [NSMutableArray array];
    for (NSDictionary *t in sUpNext) {
        if (![t[@"uri"] hasPrefix:@"spotify:track:"] || [t[@"ad"] boolValue]) continue;
        NSString *title = t[@"title"] ?: @"Unknown song";
        NSString *artist = t[@"artist"];
        [next addObject:artist.length ? [NSString stringWithFormat:@"%@ — %@", title, artist] : title];
        if (next.count == 3) break;
    }
    if (next.count) [lines addObject:[@"Next: " stringByAppendingString:[next componentsJoinedByString:@", "]]];
    [lines addObject:[NSString stringWithFormat:@"%@ of %lu lengths known on this phone", @(e.known), (unsigned long)e.songs]];
    [[UIImpactFeedbackGenerator new] impactOccurred];
    [self tell:@"Queue clock" body:[lines componentsJoinedByString:@"\n"]];
}

- (void)tell:(NSString *)title body:(NSString *)body {
    UIViewController *host = self.window.rootViewController;
    while (host.presentedViewController) host = host.presentedViewController;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:body preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Done" style:UIAlertActionStyleDefault handler:nil]];
    [host presentViewController:a animated:YES completion:nil];
}

- (void)fetchNow:(void (^)(BOOL ok))after {
    MRGFetchQueue(^(NSArray *queued, NSArray *upNext, NSString *error) {
        if (upNext) { sUpNext = upNext; sLastFetch = CACurrentMediaTime(); }
        if (after) after(upNext != nil); else { [self refresh]; MRGNowRefreshSlots(); }
    });
}
@end

#pragma mark - placing

static void fetchQueue(void (^done)(void)) {
    MRGFetchQueue(^(NSArray *queued, NSArray *upNext, NSString *error) {
        if (upNext) sUpNext = upNext;
        sLastFetch = CACurrentMediaTime();
        if (done) done();
        else MRGNowRefreshSlots();
    });
}

static void applyCover(UIView *tilt) {
    MRGQueueChip *chip = objc_getAssociatedObject(tilt, &kChipKey);
    BOOL on = MRGAddonInstalled(kAddon) && MRGAddonFlag(kAddon, @"pill", YES);
    if (!on) { MRGNowOfferSlot(MRGNowSlotCoverTopRight, kAddon, chip, nil); return; }
    UIView *cover = MRGNowCoverIn(tilt);
    if (!cover) return;
    if (!chip) {
        chip = [MRGQueueChip new];
        objc_setAssociatedObject(tilt, &kChipKey, chip, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [chip refresh];
    // The kit puts it in the top-right slot, clear of the foot row, and takes it off while the cover is owned.
    MRGNowOfferSlot(MRGNowSlotCoverTopRight, kAddon, chip, cover);
    // one read per song and at most every 15 s: the state's up-next list can lag a beat behind the queue
    if (!sUpNext || CACurrentMediaTime() - sLastFetch > 15) { sLastFetch = CACurrentMediaTime(); fetchQueue(^{ @try { [chip refresh]; MRGNowRefreshSlots(); } @catch (NSException *e) { MRGDJLog(@"caught %@: %@", e.name, e.reason); } }); }
}

@interface MRGQueueClockAddon : NSObject <MRGAddon>
@end
@implementation MRGQueueClockAddon
- (NSString *)addonID { return kAddon; }
- (NSString *)addonName { return @"Queue clock"; }
- (NSString *)addonCategory { return @"Now Playing"; }
- (NSString *)addonVersion { return @"1.0"; }
- (NSString *)addonDescription { return @"Songs and time left in the queue, on the cover; tap for what's next."; }
- (NSInteger)addonBatteryImpact { return 0; }
- (NSString *)addonBatteryNote { return @"Low: one queue read per song, at most one every 15 s."; }
- (NSArray<MRGAddonSetting *> *)addonSettings {
    MRGAddonSetting *pill = [MRGAddonSetting toggle:@"pill" title:@"Pill on the cover" fallback:YES];
    pill.footer = @"The top-right corner of the cover. A record sleeve or lyrics on the cover move it off. Off keeps the add-on and hides the pill. The lengths it learns stay on this phone.";
    return @[pill];
}
- (void)addonDidEnable { rememberNow(); fetchQueue(nil); }
- (void)addonDidDisable {}
- (NSString *)addonSummary {
    MRGQueueEstimate e = estimateFor(sUpNext ?: @[]);
    return e.songs ? pillText(e) : nil;
}
@end

__attribute__((constructor)) static void MRGQueueClockInit(void) {
    MRGAddonRegister([MRGQueueClockAddon new]);
    MRGNowAddCoverClient(^(UIView *tilt) { @try { applyCover(tilt); } @catch (NSException *e) { MRGDJLog(@"queue-clock: %@", e.reason); } });
    dispatch_async(dispatch_get_main_queue(), ^{
        NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
        [nc addObserverForName:MRGPlayerTrackChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
            if (!MRGAddonInstalled(kAddon)) return;
            rememberNow();
            // the state's future list settles a beat after the track changes
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                fetchQueue(^{ @try { MRGNowRelayout(); } @catch (NSException *e) { MRGDJLog(@"caught %@: %@", e.name, e.reason); } });
            });
        }];
        [nc addObserverForName:MRGSettingsChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
            @try { MRGNowRelayout(); } @catch (NSException *e) { MRGDJLog(@"caught %@: %@", e.name, e.reason); }
        }];
    });
}
