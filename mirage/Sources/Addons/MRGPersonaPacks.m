// Add-on "Persona packs" (AI DJ): five more hosts for the DJ to be — a late-night FM voice, a deadpan critic, a club
// MC, a film-nerd friend and a radio veteran. Each is a persona in the DJ's own shape (name, blurb, voice
// instructions, how much it talks, words per line), appended after the built-in seven, so a choice already made keeps
// its index. The page picks one, says what it sounds like, and speaks a sample in the current voice settings.
// Nothing here changes how picks are chosen; a persona only sets how the DJ talks.
#import <UIKit/UIKit.h>
#import "MRGAddon.h"
#import "MRGAddons.h"
#import "MRGPrefs.h"
#import "MRGDJ.h"
#import "MRGVoice.h"
#import "MRGSafe.h"
#import "MRGDJLog.h"

static NSString *const kAddon = @"persona-packs";

static NSString *const kFallbackSample = @"Coming up on the show: something with a little dust on it, and one that shouldn't work but does.";

static NSArray<NSArray *> *packPersonas(void) {
    return @[
        @[@"Late-night FM", @"Low voice, long pauses, the graveyard slot.",
          @"a late-night FM host in the graveyard slot: low, slow, close to the microphone, comfortable with silence, a little wry. Short plain sentences, no hype, no emojis, never cheerful for the sake of it.", @(MRGDJTalkFew), @22],
        @[@"Deadpan critic", @"Dry, exact, allergic to hype.",
          @"a deadpan music critic: dry, exact and unimpressed, one precise observation per line, never hype, never a compliment without a reason, quietly funny. No emojis, no exclamation marks, no slang.", @(MRGDJTalkFew), @20],
        @[@"Club MC", @"Short bars over the intro, all momentum.",
          @"a club MC calling the room: short, rhythmic, confident, all momentum, names the song and the feeling and moves on. No emojis, no hashtags, nothing corny, never shouts in capitals.", @(MRGDJTalkEvery), @14],
        @[@"Film-nerd friend", @"Scores, scenes, the song that made the trailer.",
          @"a film-nerd friend who hears songs as scenes: talks about mood, framing and the imaginary shot each track belongs to, in feelings not invented facts. Warm, quick, a little obsessive.", @(MRGDJTalkFew), @28],
        @[@"Radio veteran", @"Forty years on air; knows when to say nothing.",
          @"a radio veteran of forty years: warm, unhurried, economical, a story in one sentence and never two, respects the song more than the mic. No hype, no slang overload, no emojis.", @(MRGDJTalkFew), @20],
    ];
}

// One line each, so a sample sounds like the host it belongs to.
static NSString *sampleFor(NSString *name) {
    NSDictionary *samples = @{
        @"Late-night FM": @"It's late, the city's quiet, and this one sounds better with the lights off.",
        @"Deadpan critic": @"This next one is better than it has any right to be. That's the whole review.",
        @"Club MC": @"Hands up — this is the one you came for.",
        @"Film-nerd friend": @"Picture a long drive, one streetlight at a time. This is that scene.",
        @"Radio veteran": @"Forty years, and I still don't know what to say after this one. So I won't.",
    };
    NSString *line = samples[name];
    return line.length ? line : kFallbackSample;
}

#pragma mark - the page

@interface MRGPersonaPage : UITableViewController
@end

@implementation MRGPersonaPage {
    BOOL _previewing;
}

- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Persona packs";
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.tableView.backgroundColor = UIColor.blackColor;
    self.tableView.tintColor = MRGAccent();
    self.tableView.tableHeaderView = MRGAddonBatteryHeader(kAddon, self.view.bounds.size.width);
}

- (void)dealloc {
    // Only the preview this page started, never a line the DJ is saying on its own.
    if (_previewing) [[MRGVoiceSpeaker shared] stop];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return 2; }

- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s {
    return s == 0 ? (NSInteger)MRGDJPersonaNames().count : 1;
}

- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s {
    return s == 0 ? @"Who the DJ is" : @"Hear it";
}

- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    if (s == 0) return @"The seven built-in hosts come first, then this pack's five. The DJ's voice, speed and warmth stay as you set them in AI DJ → Voice; this only changes what it says.";
    return @"Uses the current voice settings. A sample is spoken only when you ask for one.";
}

- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    return MRGSafeCell(ip, ^UITableViewCell *{
        if (ip.section == 1) {
            UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
            NSArray<NSString *> *names = MRGDJPersonaNames();
            NSInteger picked = MRGDJPersona();
            c.textLabel.text = @"Hear the host you picked";
            c.textLabel.textColor = MRGAccent();
            c.imageView.image = [UIImage systemImageNamed:@"waveform"];
            c.imageView.tintColor = MRGAccent();
            c.detailTextLabel.text = picked < (NSInteger)names.count ? names[picked] : @"Classic";
            c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
            return c;
        }
        NSArray<NSString *> *names = MRGDJPersonaNames();
        NSArray<NSString *> *blurbs = MRGDJPersonaBlurbs();
        UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        c.textLabel.text = ip.row < (NSInteger)names.count ? names[ip.row] : @"—";
        c.textLabel.textColor = UIColor.whiteColor;
        c.detailTextLabel.text = ip.row < (NSInteger)blurbs.count ? blurbs[ip.row] : nil;
        c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
        BOOL picked = ip.row == MRGDJPersona();
        c.accessoryType = picked ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
        c.tintColor = MRGAccent();
        // The pack's five, after the built-in seven: a dot so the page says where the pack begins.
        if (ip.row >= 7) {
            UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 8, 8)];
            dot.backgroundColor = MRGAccent();
            dot.layer.cornerRadius = 4;
            c.accessoryView = picked ? nil : dot;
            if (picked) c.accessoryType = UITableViewCellAccessoryCheckmark;
        }
        return c;
    });
}

- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    if (ip.section == 0) {
        MRGDJSetPersona(ip.row);
        [t reloadData];
        MRGDJLog(@"persona: %@", MRGDJPersonaNames()[ip.row]);
        return;
    }
    NSArray<NSString *> *names = MRGDJPersonaNames();
    NSInteger picked = MRGDJPersona();
    if (picked >= (NSInteger)names.count) return;
    [[UIImpactFeedbackGenerator new] impactOccurred];
    _previewing = YES;
    __weak typeof(self) weak = self;
    [[MRGVoiceSpeaker shared] speak:sampleFor(names[picked]) engine:-1 voice:nil started:nil finished:^{
        weak->_previewing = NO;
    }];
}
@end

#pragma mark - the add-on

@interface MRGPersonaPacksAddon : NSObject <MRGAddon>
@end
@implementation MRGPersonaPacksAddon
- (NSString *)addonID { return kAddon; }
- (NSString *)addonName { return @"Persona packs"; }
- (NSString *)addonCategory { return @"AI DJ"; }
- (NSString *)addonVersion { return @"1.0"; }
- (NSString *)addonDescription { return @"Five more hosts for the DJ: late-night FM, a critic, a club MC and two more."; }
- (NSInteger)addonBatteryImpact { return 0; }
- (NSString *)addonBatteryNote { return @"Low: nothing runs until the DJ talks or you ask to hear one."; }
- (UIViewController *)addonSettingsController { return [MRGPersonaPage new]; }
- (NSArray<MRGAddonSetting *> *)addonSettings { return @[]; }
- (void)addonDidEnable { MRGDJSetPackPersonas(packPersonas()); }
- (void)addonDidDisable { MRGDJSetPackPersonas(nil); }   // the seven are back; a pack choice falls to Classic
- (NSString *)addonSummary {
    NSInteger picked = MRGDJPersona();
    NSArray<NSString *> *names = MRGDJPersonaNames();
    return picked < (NSInteger)names.count ? names[picked] : @"—";
}
@end

__attribute__((constructor)) static void MRGPersonaPacksInit(void) {
    MRGAddonRegister([MRGPersonaPacksAddon new]);
    // Before the DJ can read the list, and only when the add-on is on, so the indices the seven have stay theirs.
    if (MRGAddonInstalled(kAddon)) MRGDJSetPackPersonas(packPersonas());
}
