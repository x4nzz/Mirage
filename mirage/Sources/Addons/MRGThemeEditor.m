// Add-on "Theme editor" (Look): makes a theme in the app, in the same shape the catalog ships — a name, an accent,
// a glass tint, the background and two type colors, and the dynamic-colors flag — previews it on the page, applies
// it through the theme engine's own validation (so a theme made here can be no looser than a fetched one), and
// exports it as the JSON the catalog wants. The draft stays between visits, so a half-finished look survives
// closing Settings.
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import "MRGAddon.h"
#import "MRGAddons.h"
#import "MRGPrefs.h"
#import "Addons/MRGThemes.h"
#import "MRGSafe.h"
#import "MRGDJLog.h"

static NSString *const kAddon = @"theme-editor";
static NSString *const kDraftKey = @"mirage.theme-editor.draft";

static NSString *hexOf(NSInteger rgb) { return [NSString stringWithFormat:@"#%06lX", (long)(rgb & 0xFFFFFF)]; }

static NSInteger rgbOfText(NSString *text) {
    if (![text isKindOfClass:NSString.class]) return -1;
    NSString *t = [text hasPrefix:@"#"] ? [text substringFromIndex:1] : text;
    NSScanner *s = [NSScanner scannerWithString:t];
    unsigned int v = 0;
    if (t.length != 6 || ![s scanHexInt:&v] || !s.isAtEnd) return -1;
    return (NSInteger)v;
}

static NSDictionary *defaultDraft(void) {
    return @{@"id": @"mine", @"name": @"Mine",
             @"accent": @"#7C8CFF", @"glassTint": @"#16182A",
             @"background": @"#0B0B10", @"text": @"#F4F5FF", @"secondary": @"#9AA0C3",
             @"dynamicColors": @YES};
}

static NSMutableDictionary *draft(void) {
    id stored = [NSUserDefaults.standardUserDefaults dictionaryForKey:kDraftKey];
    NSMutableDictionary *d = [defaultDraft() mutableCopy];
    if ([stored isKindOfClass:NSDictionary.class]) {
        for (id key in stored) {
            id value = stored[key];
            if (!d[key] || ![value isKindOfClass:NSString.class]) continue;
            if ([key isEqual:@"dynamicColors"]) continue;
            d[key] = value;
        }
        if ([stored[@"dynamicColors"] isKindOfClass:NSNumber.class]) d[@"dynamicColors"] = stored[@"dynamicColors"];
    }
    return d;
}

static void setDraft(NSString *key, id value) {
    NSMutableDictionary *d = draft();
    if (value) d[key] = value; else [d removeObjectForKey:key];
    [NSUserDefaults.standardUserDefaults setObject:[d copy] forKey:kDraftKey];
}

// The theme the engine will validate: the same keys a catalog entry has, nothing else.
static NSDictionary *themeFromDraft(void) {
    NSMutableDictionary *d = draft();
    NSString *name = [d[@"name"] isKindOfClass:NSString.class] ? d[@"name"] : @"Mine";
    if (!name.length) name = @"Mine";
    if (name.length > 40) name = [name substringToIndex:40];
    NSMutableString *slug = [NSMutableString string];
    NSCharacterSet *ok = [NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyz0123456789"];
    for (NSString *part in [name.lowercaseString componentsSeparatedByCharactersInSet:[ok invertedSet]]) {
        if (!part.length) continue;
        if (slug.length) [slug appendString:@"-"];
        [slug appendString:part];
    }
    if (!slug.length) slug = [@"mine" mutableCopy];
    NSString *ident = [@"made-" stringByAppendingString:[slug substringToIndex:MIN(slug.length, (NSUInteger)30)]];
    NSDictionary *colors = @{@"background": d[@"background"] ?: @"#0B0B10",
                             @"text": d[@"text"] ?: @"#F4F5FF",
                             @"secondary": d[@"secondary"] ?: @"#9AA0C3"};
    return @{@"id": ident, @"name": name,
             @"description": @"Made in Mirage's theme editor.",
             @"accent": d[@"accent"] ?: @"#7C8CFF",
             @"glassTint": d[@"glassTint"] ?: @"#16182A",
             @"background": d[@"background"] ?: @"#0B0B10",
             @"colors": colors,
             @"dynamicColors": [d[@"dynamicColors"] isKindOfClass:NSNumber.class] ? d[@"dynamicColors"] : @YES};
}

#pragma mark - the preview

@interface MRGThemeSwatch : UIView
@property (nonatomic, copy) NSDictionary *draft;
@end

@implementation MRGThemeSwatch {
    CAGradientLayer *_gradient;
    UILabel *_title, *_sub, *_pill;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.clipsToBounds = YES;
    self.layer.cornerRadius = 12;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.layer.borderWidth = 1;
    self.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.12].CGColor;
    _gradient = [CAGradientLayer layer];
    _gradient.startPoint = CGPointMake(0, 0);
    _gradient.endPoint = CGPointMake(1, 1);
    [self.layer addSublayer:_gradient];
    _title = [UILabel new];
    _title.font = [UIFont systemFontOfSize:19 weight:UIFontWeightBold];
    _sub = [UILabel new];
    _sub.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    _pill = [UILabel new];
    _pill.font = [UIFont systemFontOfSize:11 weight:UIFontWeightHeavy];
    _pill.textAlignment = NSTextAlignmentCenter;
    _pill.text = @"ON";
    _pill.layer.cornerRadius = 11;
    _pill.layer.cornerCurve = kCACornerCurveContinuous;
    _pill.clipsToBounds = YES;
    for (UILabel *l in @[_title, _sub, _pill]) [self addSubview:l];
    return self;
}

- (void)setDraft:(NSDictionary *)draft {
    _draft = [draft copy];
    NSInteger bg = rgbOfText(draft[@"background"]), glass = rgbOfText(draft[@"glassTint"]);
    NSInteger accent = rgbOfText(draft[@"accent"]), text = rgbOfText(draft[@"text"]);
    NSInteger secondary = rgbOfText(draft[@"secondary"]);
    if (bg < 0) bg = 0x0B0B10;
    if (glass < 0) glass = 0x16182A;
    if (accent < 0) accent = 0x7C8CFF;
    if (text < 0) text = 0xF4F5FF;
    if (secondary < 0) secondary = 0x9AA0C3;
    self.backgroundColor = MRGColorFromRGB(bg);
    _gradient.colors = @[(id)[MRGColorFromRGB(accent) colorWithAlphaComponent:0.55].CGColor,
                         (id)[MRGColorFromRGB(glass) colorWithAlphaComponent:0.0].CGColor,
                         (id)[MRGColorFromRGB(bg) colorWithAlphaComponent:1.0].CGColor];
    _gradient.locations = @[@0, @0.55, @1];
    _title.textColor = MRGColorFromRGB(text);
    _sub.textColor = MRGColorFromRGB(secondary);
    _pill.backgroundColor = MRGColorFromRGB(accent);
    _pill.textColor = MRGOnAccent();
    _title.text = draft[@"name"] ?: @"Mine";
    _sub.text = [NSString stringWithFormat:@"%@ · glass %@", draft[@"accent"] ?: @"", draft[@"glassTint"] ?: @""];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _gradient.frame = self.bounds;
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    _title.frame = CGRectMake(16, h * 0.30, w - 32, 24);
    _sub.frame = CGRectMake(16, h * 0.30 + 25, w - 32, 16);
    _pill.frame = CGRectMake(16, h - 36, 56, 22);
}
@end

// A row that shows a color: its name, its hex, and the color itself as a dot.
static UITableViewCell *colorCell(NSString *title, NSInteger rgb) {
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    c.textLabel.text = title;
    c.textLabel.textColor = UIColor.whiteColor;
    c.detailTextLabel.text = hexOf(rgb);
    c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 26, 26)];
    dot.backgroundColor = MRGColorFromRGB(rgb);
    dot.layer.cornerRadius = 13;
    dot.layer.borderWidth = 1;
    dot.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.25].CGColor;
    c.accessoryView = dot;
    return c;
}

#pragma mark - the page

@interface MRGThemeEditorPage : UITableViewController
@end

@implementation MRGThemeEditorPage {
    MRGThemeSwatch *_swatch;
    NSString *_note;
}

- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Theme editor";
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.tableView.backgroundColor = UIColor.blackColor;
    self.tableView.tintColor = MRGAccent();
    self.tableView.tableHeaderView = MRGAddonBatteryHeader(kAddon, self.view.bounds.size.width);
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return 4; }

- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s {
    if (s == 0) return 3;   // name, accent, glass
    if (s == 1) return 4;   // background, text, secondary, dynamic colors
    if (s == 2) return 1;   // preview
    return 4;               // apply, apply with background, share, remove
}

- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s {
    return @[@"The theme", @"Background and type", @"Preview", @"Use it"][s];
}

- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    if (s == 0) return @"The accent is what Mirage and Vitrine tint buttons, toggles and the glass with; the glass tint is the color behind them.";
    if (s == 1) return @"Background is the wash behind every page, made as a picture the way the catalog's themes are. Dynamic colors may take the accent when the songs ask for it.";
    if (s == 3) return _note ?: @"Applying keeps the theme until you remove it, here or in the shop. The JSON is the catalog's own shape, ready to share or add to addons/themes/catalog.json.";
    return nil;
}

- (CGFloat)tableView:(UITableView *)t heightForRowAtIndexPath:(NSIndexPath *)ip {
    return ip.section == 2 ? 118 : 48;
}

- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    return MRGSafeCell(ip, ^UITableViewCell *{
        NSDictionary *d = draft();
        if (ip.section == 2) {
            UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
            c.selectionStyle = UITableViewCellSelectionStyleNone;
            c.backgroundColor = UIColor.clearColor;
            self->_swatch = [[MRGThemeSwatch alloc] initWithFrame:CGRectMake(20, 0, t.bounds.size.width - 40, 108)];
            self->_swatch.autoresizingMask = UIViewAutoresizingFlexibleWidth;
            self->_swatch.draft = d;
            [c.contentView addSubview:self->_swatch];
            return c;
        }
        if (ip.section == 0) {
            if (ip.row == 0) {
                UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
                c.textLabel.text = @"Name";
                c.textLabel.textColor = UIColor.whiteColor;
                c.detailTextLabel.text = d[@"name"];
                c.detailTextLabel.textColor = MRGAccent();
                c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
                return c;
            }
            return colorCell(ip.row == 1 ? @"Accent" : @"Glass tint", rgbOfText(ip.row == 1 ? d[@"accent"] : d[@"glassTint"]));
        }
        if (ip.section == 1) {
            if (ip.row == 3) {
                UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
                c.textLabel.text = @"Let the songs tint the accent";
                c.textLabel.textColor = UIColor.whiteColor;
                UISwitch *sw = [UISwitch new];
                sw.on = [d[@"dynamicColors"] boolValue];
                sw.onTintColor = MRGAccent();
                [sw addTarget:self action:@selector(dynamicChanged:) forControlEvents:UIControlEventValueChanged];
                c.accessoryView = sw;
                c.selectionStyle = UITableViewCellSelectionStyleNone;
                return c;
            }
            NSArray *keys = @[@"background", @"text", @"secondary"];
            NSArray *titles = @[@"Background", @"Text", @"Secondary text"];
            return colorCell(titles[ip.row], rgbOfText(d[keys[ip.row]]));
        }
        UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        NSArray *titles = @[@"Apply", @"Apply and keep the background", @"Share the theme JSON", @"Remove the applied theme"];
        NSArray *symbols = @[@"checkmark.circle.fill", @"photo.fill", @"square.and.arrow.up", @"xmark.circle"];
        c.textLabel.text = titles[ip.row];
        c.imageView.image = [UIImage systemImageNamed:symbols[ip.row]];
        BOOL destructive = ip.row == 3;
        c.textLabel.textColor = destructive ? UIColor.systemRedColor : MRGAccent();
        c.imageView.tintColor = c.textLabel.textColor;
        c.detailTextLabel.text = ip.row == 1 ? @"Uses the background color as the page wash" : nil;
        c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
        return c;
    });
}

- (void)dynamicChanged:(UISwitch *)sw { setDraft(@"dynamicColors", @(sw.on)); [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:2] withRowAnimation:UITableViewRowAnimationNone]; }

- (void)say:(NSString *)note {
    _note = note;
    [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:3] withRowAnimation:UITableViewRowAnimationNone];
}

- (void)askName {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Theme name" message:@"Up to 40 characters; the id is made from it." preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *f) { f.text = draft()[@"name"]; f.autocapitalizationType = UITextAutocapitalizationTypeWords; }];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSString *name = [a.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!name.length) return;
        setDraft(@"name", [name substringToIndex:MIN(name.length, (NSUInteger)40)]);
        [self.tableView reloadData];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)askColor:(NSString *)key title:(NSString *)title {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:@"A color as #RRGGBB." preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *f) {
        f.text = draft()[key];
        f.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
        f.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSInteger rgb = rgbOfText(a.textFields.firstObject.text);
        if (rgb < 0) { [self say:@"That wasn't a #RRGGBB color, so nothing changed."]; return; }
        setDraft(key, hexOf(rgb));
        [self say:nil];
        [self.tableView reloadData];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    if (ip.section == 0) {
        if (ip.row == 0) { [self askName]; return; }
        [self askColor:ip.row == 1 ? @"accent" : @"glassTint" title:ip.row == 1 ? @"Accent" : @"Glass tint"];
        return;
    }
    if (ip.section == 1) {
        if (ip.row == 3) return;
        NSArray *keys = @[@"background", @"text", @"secondary"];
        [self askColor:keys[ip.row] title:@[@"Background", @"Text", @"Secondary text"][ip.row]];
        return;
    }
    if (ip.section != 3) return;
    NSDictionary *theme = themeFromDraft();
    if (ip.row == 0 || ip.row == 1) {
        NSDictionary *checked = MRGThemeValidated(theme);
        if (!checked) { [self say:@"That theme didn't pass the engine's checks — a color is not #RRGGBB."]; return; }
        [[UIImpactFeedbackGenerator new] impactOccurred];
        BOOL ok = MRGThemeApply(checked, ip.row == 1);
        [self say:ok ? [NSString stringWithFormat:@"“%@” is on.", checked[@"name"]] : @"The engine refused it."];
        return;
    }
    if (ip.row == 2) {
        NSError *error = nil;
        NSData *data = [NSJSONSerialization dataWithJSONObject:theme options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys error:&error];
        if (!data) { [self say:@"Couldn't write the JSON."]; return; }
        NSString *safe = [theme[@"id"] stringByReplacingOccurrencesOfString:@"/" withString:@"-"];
        NSURL *file = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[safe stringByAppendingString:@".json"]]];
        if (![data writeToURL:file atomically:YES]) { [self say:@"Couldn't write the file."]; return; }
        UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[file] applicationActivities:nil];
        share.popoverPresentationController.sourceView = t;
        share.popoverPresentationController.sourceRect = [t rectForRowAtIndexPath:ip];
        [self presentViewController:share animated:YES completion:nil];
        [self say:@"The JSON is the catalog's shape: drop it into addons/themes/catalog.json to share it."];
        return;
    }
    MRGThemeRemoveApplied();
    [self say:@"The applied theme is off."];
}
@end

#pragma mark - the add-on

@interface MRGThemeEditorAddon : NSObject <MRGAddon>
@end
@implementation MRGThemeEditorAddon
- (NSString *)addonID { return kAddon; }
- (NSString *)addonName { return @"Theme editor"; }
- (NSString *)addonCategory { return @"Look"; }
- (NSString *)addonVersion { return @"1.0"; }
- (NSString *)addonDescription { return @"Make a theme in the app, preview it, apply it, export it."; }
- (NSInteger)addonBatteryImpact { return 0; }
- (NSString *)addonBatteryNote { return @"Low: the preview is drawn when the page is open."; }
- (UIViewController *)addonSettingsController { return [MRGThemeEditorPage new]; }
- (NSArray<MRGAddonSetting *> *)addonSettings { return @[]; }
- (void)addonDidEnable {}
- (void)addonDidDisable {}
- (NSString *)addonSummary {
    NSDictionary *applied = MRGAppliedTheme();
    if (!applied) return @"No theme applied";
    NSString *name = applied[@"name"] ?: @"theme";
    return [@"Editing · " stringByAppendingString:name];
}
@end

__attribute__((constructor)) static void MRGThemeEditorInit(void) {
    MRGAddonRegister([MRGThemeEditorAddon new]);
}
