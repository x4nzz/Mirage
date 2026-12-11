// Now Playing kit: one set of hooks on Spotify's full screen player (9.1.90's NowPlaying_ModesImpl units, the
// background and scroll controllers, the lyrics preview and the cover's tilt view) that the Now Playing add-ons
// (Focus mode, Cover ring, Lyrics backdrop, Up Next) hang their work on, instead of each hooking the same classes.
// The hooks are one fragile group ("Now Playing kit"): held back on Spotify builds Mirage hasn't been checked on.
#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, MRGNowPart) {
    MRGNowHeader,       // ⌄ title ⋯ (and the DJ and Trash buttons Mirage puts there)
    MRGNowInfo,         // title, artist, like
    MRGNowDuration,     // the scrubber and its times
    MRGNowControls,     // shuffle, previous, play, next, repeat
    MRGNowFooter,       // Connect, share, queue
    MRGNowFloating,     // Spotify's floating extras
    MRGNowLyrics,       // the lyrics preview under the cover (a view, not a controller)
    MRGNowBackground,   // NPVBackgroundViewController
    MRGNowScroll,       // NPVScrollViewController (the cards under the player)
};

// Called on the main thread after Spotify lays a part out. `owner` is the unit's view controller, or the lyrics view.
typedef void (^MRGNowPartClient)(MRGNowPart part, id owner);
// Called after the player's cover (its tilt view, 200pt or more, inside the player's cover cell) lays out.
typedef void (^MRGNowCoverClient)(UIView *tilt);

void MRGNowAddPartClient(MRGNowPartClient client);
void MRGNowAddCoverClient(MRGNowCoverClient client);
BOOL MRGNowKitRunning(void);          // the hooks are in (Spotify had the classes, and the build is allowed)
void MRGNowRelayout(void);            // every client again, now, for what's on screen (after a setting changed)

// One layout for the controls that sit on the cover. An add-on offers its view; the kit puts it in the slot.
// A cover owner (Vinyl clears the corners, lyrics on the cover clear the corners and the foot) takes the slot
// back, on every cover, until it lets go. Several covers can offer the same slot: each keeps its own view.
typedef NS_ENUM(NSInteger, MRGNowSlot) {
    MRGNowSlotCoverTopLeft,
    MRGNowSlotCoverTopRight,
    MRGNowSlotCoverFoot,
};
// `cover` nil drops this view. The kit places it at the end of the cover pass, and again from MRGNowRefreshSlots.
void MRGNowOfferSlot(MRGNowSlot slot, NSString *owner, UIView *view, UIView *cover);
void MRGNowRefreshSlots(void);
BOOL MRGNowSlotOpen(MRGNowSlot slot);
// `corners` hides the two corner slots. `foot` hides the row along the bottom. Both can be set.
void MRGNowClaimCover(NSString *owner, BOOL corners, BOOL foot);
void MRGNowReleaseCover(NSString *owner);

UIStackView *MRGNowRowIn(UIView *root);     // a unit's row: a stack wider than 200pt holding 2 items or more
UIView *MRGNowCoverIn(UIView *tilt);        // the cover inside a tilt view: its biggest visible subview
UIImage *MRGNowCoverImage(UIView *tilt);    // the picture showing in it (an image view's, or a layer's contents)
CGFloat MRGNowCoverRadius(UIView *tilt);    // the corner radius the cover is drawn with (tilt view, cover or inside it)
// Clips the cover itself to that radius (on) or puts its own rounding back (off): for an add-on that unclips the tilt
// view (Vinyl's record overhangs it), so the cover's corners stay round with nothing light showing past them.
void MRGNowRoundCover(UIView *tilt, BOOL on);
// The playing song's cover picture: Vitrine's (when it is that song's), else its cover URL, cached. Main queue.
void MRGNowCurrentArtwork(void (^done)(UIImage *image, NSString *uri));
UIColor *MRGNowVividColor(UIImage *image);  // the image's vibrant (else dominant) color, lifted to read on black
BOOL MRGNowClassNamed(id obj, NSString *part);

// Hiding Spotify's own views, kept reversible: the view's alpha and touch handling are saved the first time.
BOOL MRGNowHide(UIView *view, NSString *owner);   // owner: who hid it ("focus"), so each add-on restores its own
void MRGNowRestoreAll(NSString *owner);
