// Add-on "Share card" (Now Playing): a button on the cover's top-left corner makes a picture of what is playing —
// the cover in glass, the title and artist, the song's position, and Mirage's wordmark — and hands it to the share
// sheet as an image (Messages, Instagram, AirDrop, Save Image). The card is drawn here, not a screenshot, so it
// looks the same on every screen and carries none of Spotify's own chrome.
// 1080×1350 (4:5, what a feed wants). The accent is the cover's own vibrant color (MRGPalette, the same one Dynamic
// colors and Pop-up lyrics use). Nothing leaves the phone until the share sheet is used, and no key is involved.
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import "MRGAddon.h"
#import "MRGAddons.h"
#import "MRGPrefs.h"
#import "MRGPlayer.h"
#import "MRGNowKit.h"
#import "Addons/MRGPalette.h"
#import "MRGDJLog.h"

static NSString *const kAddon = @"share-card";
static char kButtonKey;

static BOOL showsButton(void) { return MRGAddonFlag(kAddon, @"button", YES); }
static BOOL showsMark(void) { return MRGAddonFlag(kAddon, @"mark", YES); }
static BOOL fullCard(void) { return MRGAddonInteger(kAddon, @"detail", 1) == 1; }   // 0 minimal, 1 full

#pragma mark - the card

static void drawCentered(NSString *text, UIFont *font, UIColor *color, CGRect box, NSMutableParagraphStyle *para) {
    if (!text.length) return;
    NSMutableParagraphStyle *p = para ?: [NSMutableParagraphStyle new];
    p.alignment = NSTextAlignmentCenter;
    p.lineBreakMode = NSLineBreakByTruncatingTail;
    [text drawWithRect:box options:NSStringDrawingUsesLineFragmentOrigin
            attributes:@{NSFontAttributeName: font, NSForegroundColorAttributeName: color, NSParagraphStyleAttributeName: p} context:nil];
}

static UIImage *renderCard(NSDictionary *now, UIImage *art, NSInteger accentRGB, double position, double duration) {
    CGSize size = CGSizeMake(1080, 1350);
    UIColor *accent = MRGColorFromRGB(accentRGB);
    NSString *title = now[@"title"] ?: @"";
    NSString *artist = now[@"artist"] ?: @"";

    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat preferredFormat];
    fmt.scale = 1.0;
    fmt.opaque = YES;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:fmt];
    UIImage *card = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGContextRef cg = ctx.CGContext;
        // Ground: the cover itself, huge, with the life taken out of it, then a dark wash so the art carries the card.
        if (art) {
            CGFloat scale = MAX(size.width / art.size.width, size.height / art.size.height);
            CGSize drawn = CGSizeMake(art.size.width * scale, art.size.height * scale);
            [art drawInRect:CGRectMake((size.width - drawn.width) / 2, (size.height - drawn.height) / 2, drawn.width, drawn.height)];
        } else {
            [MRGColorFromRGB(0x101014) setFill];
            UIRectFill(CGRectMake(0, 0, size.width, size.height));
        }
        [[UIColor colorWithWhite:0 alpha:0.62] setFill];
        UIRectFill(CGRectMake(0, 0, size.width, size.height));

        // A soft bloom in the accent behind the art, and a fade to black at the foot for the type.
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGFloat comps[] = {0, 0, 0, 0.0, 0, 0, 0, 0.85};
        CGGradientRef bottom = CGGradientCreateWithColorComponents(space, comps, NULL, 2);
        CGContextDrawLinearGradient(cg, bottom, CGPointMake(0, size.height * 0.52), CGPointMake(0, size.height), 0);
        CGGradientRelease(bottom);
        CGColorSpaceRelease(space);

        // The cover: 720 square, rounded, lifted off the ground by a real shadow.
        CGFloat artSide = 720, artX = (size.width - artSide) / 2, artY = 150;
        CGRect artRect = CGRectMake(artX, artY, artSide, artSide);
        UIBezierPath *clip = [UIBezierPath bezierPathWithRoundedRect:artRect cornerRadius:24];
        CGContextSaveGState(cg);
        CGContextSetShadowWithColor(cg, CGSizeMake(0, 26), 46, [UIColor colorWithWhite:0 alpha:0.55].CGColor);
        [[UIColor colorWithWhite:1 alpha:0.001] setFill];
        [clip fill];
        CGContextRestoreGState(cg);
        CGContextSaveGState(cg);
        [clip addClip];
        if (art) {
            CGFloat scale = MAX(artSide / art.size.width, artSide / art.size.height);
            CGSize drawn = CGSizeMake(art.size.width * scale, art.size.height * scale);
            [art drawInRect:CGRectMake(artX + (artSide - drawn.width) / 2, artY + (artSide - drawn.height) / 2, drawn.width, drawn.height)];
        } else {
            [MRGColorFromRGB(accentRGB) setFill];
            UIRectFill(artRect);
        }
        CGContextRestoreGState(cg);

        // Type, centred under the art.
        CGFloat y = artY + artSide + 62;
        drawCentered(title, [UIFont systemFontOfSize:56 weight:UIFontWeightBold], UIColor.whiteColor,
                     CGRectMake(90, y, size.width - 180, 68), nil);
        y += 74;
        drawCentered(artist, [UIFont systemFontOfSize:34 weight:UIFontWeightMedium], [UIColor colorWithWhite:1 alpha:0.72],
                     CGRectMake(90, y, size.width - 180, 44), nil);

        if (fullCard() && duration > 0) {
            y += 74;
            CGFloat barW = 560, barX = (size.width - barW) / 2, barH = 6;
            CGFloat frac = MAX(0, MIN(1, position / duration));
            [[UIColor colorWithWhite:1 alpha:0.22] setFill];
            [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(barX, y, barW, barH) cornerRadius:3] fill];
            [accent setFill];
            [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(barX, y, MAX(6, barW * frac), barH) cornerRadius:3] fill];
            NSDateComponentsFormatter *f = [NSDateComponentsFormatter new];
            f.allowedUnits = NSCalendarUnitMinute | NSCalendarUnitSecond;
            f.zeroFormattingBehavior = NSDateComponentsFormatterZeroFormattingBehaviorPad;
            NSString *elapsed = [f stringFromTimeInterval:position] ?: @"0:00";
            NSString *left = [f stringFromTimeInterval:MAX(0, duration - position)] ?: @"0:00";
            [elapsed drawInRect:CGRectMake(barX, y + 16, 120, 28)
                    withAttributes:@{NSFontAttributeName: [UIFont monospacedDigitSystemFontOfSize:22 weight:UIFontWeightMedium],
                                     NSForegroundColorAttributeName: [UIColor colorWithWhite:1 alpha:0.62]}];
            NSMutableParagraphStyle *pr = [NSMutableParagraphStyle new];
            pr.alignment = NSTextAlignmentRight;
            [([@"-" stringByAppendingString:left]) drawInRect:CGRectMake(barX + barW - 120, y + 16, 120, 28)
                    withAttributes:@{NSFontAttributeName: [UIFont monospacedDigitSystemFontOfSize:22 weight:UIFontWeightMedium],
                                     NSForegroundColorAttributeName: [UIColor colorWithWhite:1 alpha:0.62], NSParagraphStyleAttributeName: pr}];
        }

        // The wordmark: Mirage's own, small and letterspaced at the foot, with the date opposite.
        if (showsMark()) {
            NSMutableParagraphStyle *p = [NSMutableParagraphStyle new];
            p.alignment = NSTextAlignmentCenter;
            NSDictionary *mark = @{NSFontAttributeName: [UIFont systemFontOfSize:20 weight:UIFontWeightHeavy],
                                   NSForegroundColorAttributeName: [UIColor colorWithWhite:1 alpha:0.55],
                                   NSKernAttributeName: @6.0, NSParagraphStyleAttributeName: p};
            [@"MIRAGE" drawInRect:CGRectMake(0, size.height - 96, size.width, 30) withAttributes:mark];
            // the diamond, in the accent: the same mark the shop cards carry
            UIBezierPath *d = [UIBezierPath bezierPath];
            CGFloat cx = size.width / 2, cy = size.height - 42, r = 7;
            [d moveToPoint:CGPointMake(cx, cy - r)];
            [d addLineToPoint:CGPointMake(cx + r, cy)];
            [d addLineToPoint:CGPointMake(cx, cy + r)];
            [d addLineToPoint:CGPointMake(cx - r, cy)];
            [d closePath];
            [accent setFill];
            [d fill];
        }
    }];
    return card;
}

#pragma mark - the button

@interface MRGShareButton : UIButton
@end

@implementation MRGShareButton {
    BOOL _working;   // a card is being drawn or shared already
}
+ (instancetype)make {
    MRGShareButton *b = [[MRGShareButton alloc] initWithFrame:CGRectMake(0, 0, 34, 34)];
    b.accessibilityIdentifier = @"Mirage.ShareCardButton";
    b.accessibilityLabel = @"Share a card for this song";
    UIImageSymbolConfiguration *c = [UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightSemibold];
    [b setImage:[UIImage systemImageNamed:@"square.and.arrow.up" withConfiguration:c] forState:UIControlStateNormal];
    b.tintColor = UIColor.whiteColor;
    b.backgroundColor = [UIColor colorWithWhite:0 alpha:0.34];
    b.layer.cornerRadius = 17;
    b.layer.cornerCurve = kCACornerCurveContinuous;
    b.layer.zPosition = 30;
    b.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    [b addTarget:b action:@selector(tapped) forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)tapped {
    if (_working) return;
    [[UIImpactFeedbackGenerator new] impactOccurred];
    NSDictionary *now = MRGNowPlaying();
    if (!now || [now[@"ad"] boolValue]) { [self tell:@"Nothing to share" body:@"A song has to be on the player."]; return; }
    _working = YES;
    double pos = 0, dur = 0;
    MRGPlayerProgress(&pos, &dur);
    MRGNowCurrentArtwork(^(UIImage *art, NSString *uri) {
        self->_working = NO;
        NSInteger accent = 0x1ED760;
        if (art) {
            NSInteger vivid = MRGPaletteAccent(MRGPaletteFromImage(art));
            if (vivid >= 0) accent = vivid;
        }
        UIImage *card = renderCard(now, art, accent, pos, dur);
        [self share:card title:now[@"title"] ?: @""];
    });
}

- (void)share:(UIImage *)card title:(NSString *)title {
    if (!card) { [self tell:@"Couldn't draw the card" body:@"Nothing was shared."]; return; }
    UIActivityViewController *a = [[UIActivityViewController alloc] initWithActivityItems:@[card] applicationActivities:nil];
    a.popoverPresentationController.sourceView = self;
    a.popoverPresentationController.sourceRect = self.bounds;
    UIViewController *host = self.window.rootViewController;
    while (host.presentedViewController) host = host.presentedViewController;
    [host presentViewController:a animated:YES completion:nil];
    MRGDJLog(@"share-card: card for %@", title);
}

- (void)tell:(NSString *)title body:(NSString *)body {
    UIViewController *host = self.window.rootViewController;
    while (host.presentedViewController) host = host.presentedViewController;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:body preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [host presentViewController:a animated:YES completion:nil];
}
@end

#pragma mark - placing

static void applyCover(UIView *tilt) {
    MRGShareButton *b = objc_getAssociatedObject(tilt, &kButtonKey);
    BOOL on = MRGAddonInstalled(kAddon) && showsButton();
    if (!on) { [b removeFromSuperview]; return; }
    UIView *cover = MRGNowCoverIn(tilt);
    if (!cover) return;
    if (!b) {
        b = [MRGShareButton make];
        objc_setAssociatedObject(tilt, &kButtonKey, b, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (b.superview != cover) [cover addSubview:b];
    else if (cover.subviews.lastObject != b) [cover bringSubviewToFront:b];
    // top-left of the cover: the corner opposite Queue clock's pill, and clear of the title row
    b.frame = CGRectMake(10, 10, 34, 34);
}

@interface MRGShareCardAddon : NSObject <MRGAddon>
@end
@implementation MRGShareCardAddon
- (NSString *)addonID { return kAddon; }
- (NSString *)addonName { return @"Share card"; }
- (NSString *)addonCategory { return @"Now Playing"; }
- (NSString *)addonVersion { return @"1.0"; }
- (NSString *)addonDescription { return @"A share button on the cover that makes a 1080×1350 card of the song."; }
- (NSInteger)addonBatteryImpact { return 0; }
- (NSString *)addonBatteryNote { return @"Low: the card is drawn only when you tap it."; }
- (NSArray<MRGAddonSetting *> *)addonSettings {
    MRGAddonSetting *button = [MRGAddonSetting toggle:@"button" title:@"Button on the cover" fallback:YES];
    button.footer = MRGNowKitRunning() ? @"The top-left corner of the cover, opposite Queue clock's pill." : @"Off on this Spotify build (see About).";
    MRGAddonSetting *detail = [MRGAddonSetting picker:@"detail" title:@"On the card" options:@[@"Just the song", @"Position too"] values:@[@0, @1] fallback:@1];
    MRGAddonSetting *mark = [MRGAddonSetting toggle:@"mark" title:@"Mirage wordmark" fallback:YES];
    return @[button, detail, mark];
}
- (void)addonDidEnable {}
- (void)addonDidDisable {}
- (NSString *)addonSummary { return showsButton() ? @"On the cover" : @"Hidden"; }
@end

__attribute__((constructor)) static void MRGShareCardInit(void) {
    MRGAddonRegister([MRGShareCardAddon new]);
    MRGNowAddCoverClient(^(UIView *tilt) { @try { applyCover(tilt); } @catch (NSException *e) { MRGDJLog(@"share-card: %@", e.reason); } });
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter addObserverForName:MRGSettingsChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
            @try { MRGNowRelayout(); } @catch (NSException *e) {}
        }];
    });
}
