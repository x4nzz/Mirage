// Lyrics nudge (0.6.9): a song's synced lines are rarely timed for this pressing — a live take, a long intro, a
// remaster with a beat of silence — so this keeps a per-song shift and applies it wherever Mirage draws the lines
// itself (Pop-up lyrics on Home, Lyrics backdrop on the player). Vitrine's own lyrics view is not touched.
// A shift is signed: positive means the lines move LATER (the highlight waits), negative means they move earlier.
// Nothing is fetched: the shift is a number on this phone, keyed by the song's URI.
#import <Foundation/Foundation.h>

extern NSString *const MRGLyricsNudgeChangedNotification;   // main queue, after a song's shift changes or is cleared

BOOL MRGLyricsNudgeInstalled(void);
// The shift for the playing song, in milliseconds, already zeroed when the add-on is off or nothing is playing.
NSInteger MRGLyricsNudgeMS(void);
// A song's shift: positive moves the lines later. 0 when none is kept.
NSInteger MRGLyricsNudgeForURI(NSString *uri);
void MRGLyricsNudgeSet(NSString *uri, NSInteger ms, NSString *title, NSString *artist);
void MRGLyricsNudgeBump(NSString *uri, NSInteger deltaMS, NSString *title, NSString *artist);
void MRGLyricsNudgeForget(NSString *uri);
void MRGLyricsNudgeForgetAll(void);
// [{uri, ms, title, artist}], the newest first.
NSArray<NSDictionary *> *MRGLyricsNudgeSongs(void);
// "+0.25 s later" / "−0.25 s earlier" / "On time".
NSString *MRGLyricsNudgeText(NSInteger ms);
