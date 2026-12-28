#import <UIKit/UIKit.h>

UIColor *SGGrey(void);
UIColor *SGGreen(void);
void SGStyleSwitch(UISwitch *toggle);   // onTintColor in the accent, readable with a light one
// The accent colour of Appearance, else Spotify's green, for a tick or a stroke.
UIColor *SGAccentMark(void);
// A foreground that reads on SGAccentMark, black or white by its brightness.
UIColor *SGOnAccent(void);
UIColor *SGRed(void);
BOOL SGPagesLight(void);   // a light theme's look: the mod's pages are light too
UIColor *SGPageBackground(void);
UIColor *SGCardBackground(void);
UIColor *SGHairlineColor(void);   // between the rows of a card
UIFont *SGTitleFont(void);
UIFont *SGSubtitleFont(void);
// The same faces at the size of the mod's own pages: a row's name, and the grey under it.
UIFont *SGRowFont(void);
UIFont *SGRowNoteFont(void);
// Takes the 13pt and 11pt fonts off Spotify's own settings list, once, so the pages match it.
void SGAdoptFonts(UIView *list, UIView *exclude);

UIImageView *SGSymbolView(NSString *name, CGFloat size, UIImageSymbolWeight weight, CGFloat box);
// A symbol on a rounded grey square, the leading icon of a row that opens a page.
UIImage *SGTileImage(NSString *symbol);
// The same on a square of a colour of its own, as iOS's Settings has them.
UIImage *SGColourTile(NSString *symbol, UIColor *color);
// A grey note in a wrapper view, for a table header or footer; SGFitNote sizes it to its text.
UIView *SGNote(NSString *text);
void SGFitNote(UITableView *table, UIView *wrapper, CGFloat top, CGFloat bottom);
// The now playing bar and the tab bar float over the content, so a page insets itself under them.
void SGInsetForBars(UITableView *table);
// A theme whose bar is not Spotify's says how tall it stands from the screen's foot (Lucid/LucidStage.x); 0 while it is away.
extern CGFloat (*SGOwnBarHeight)(void);

extern const CGFloat SGSectionHeaderHeight;
extern const CGFloat SGSectionGap;   // above a section with no header, so its card does not touch the one before
void SGFillCell(UITableViewCell *cell, NSString *title, NSString *subtitle, UIColor *color, NSString *symbolName);
UIView *SGSectionHeader(UITableView *table, NSString *title);
UIView *SGSectionFooter(UITableView *table, NSString *text);
CGFloat SGSectionFooterHeight(UITableView *table, NSString *text);
UITableViewCell *SGDequeueCell(UITableView *table, NSString *identifier);

void SGOpenURL(NSString *url);
extern NSString *const SGRepoURL;
// The controller on top of the key window, through whatever is presented over it.
UIViewController *SGTopController(void);

void SGPresentDark(UIViewController *vc);
