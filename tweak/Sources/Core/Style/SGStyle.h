// The style engine (docs/style-engine-plan.md). Phase 1 (0.84.0): one rule shape, `Name { background-color: #hex; }`,
// for the elements of a one-line registry, read from Documents/spoti.pw/Themes/current/styles.css.
#import <UIKit/UIKit.h>

// Posted on main after every reload, good or bad.
extern NSString *const SGStyleDidReloadNotification;

// Documents/spoti.pw/Themes/current, created at launch so it shows in the Files app under Spotify.
NSURL *SGStyleFolder(void);

// Reads and compiles the stylesheet off main, then swaps the new generation in on main and restyles what is on screen.
// A sheet with any problem is not swapped in: the last good generation stays (atomic). `done` runs on main.
void SGStyleReload(void (^done)(BOOL swapped));

// "1 rule", "No stylesheet", "2 problems, kept the last good sheet".
NSString *SGStyleStatus(void);
// The last reload's problems, "styles.css:3:20: ...", empty when it was clean.
NSArray<NSString *> *SGStyleProblems(void);

// Called by the hooks (Core/Style/SGStyleHooks.x) as a view enters a window or is given an identifier.
void SGStyleApply(UIView *view);
// Called by the CALayer guard: the colour to draw instead of `color`, or NULL to let it through.
CGColorRef SGStyleGuardedColor(CALayer *layer, CGColorRef color);
BOOL SGStyleGuarding(void);
// The colour to give one of Spotify's icons (SPTEncoreIconView, which draws its colour in: a tint never reaches it) when
// Spotify sets `color`: the sheet's, else Spotify's, which is kept to go back to. `active` is its colour while active.
UIColor *SGStyleIconColor(UIView *icon, UIColor *color, BOOL active);
// The colour Spotify gave a label the sheet recolours (a greyed row's says it is off); the label's own when it does not.
UIColor *SGStyleLabelOwnColor(UILabel *label);
// Whether `color` is one the sheet gives this layer and not the palette's base: an LCD's black, which the look must not
// clear as it clears a page's own black. The base itself is a page's, and goes as before. Main thread; NO elsewhere.
BOOL SGStyleOwnsColor(CALayer *layer, CGColorRef color);
// The same for a styled layer's border colour (prop "border-color"), and for its corner radius and border width
// ("border-radius", "border-width"): YES with *ours set when the engine's value must stay.
CGColorRef SGStyleGuardedLayerColor(CALayer *layer, NSString *prop, CGColorRef color);
BOOL SGStyleGuardedNumber(CALayer *layer, NSString *prop, CGFloat value, CGFloat *ours);
// Called by the UILabel hooks after Spotify sets a label's text, font or colour.
typedef NS_ENUM(NSInteger, SGLabelChange) { SGLabelChangedText, SGLabelChangedFont, SGLabelChangedColor };
void SGStyleLabelChanged(UILabel *label, SGLabelChange change);
// What styling has cost since launch: views styled (a match and apply) and the time in them, for HomePerf's `style`
// slot (Redesigned/Home/HomePerf.x). Main thread.
void SGStyleCost(unsigned long *views, double *seconds);
// Phase 3 states. A control or cell changed its highlight or selection (SGM_PRESSED / SGM_SELECTED from
// sgmatch.h); the hooks call it, it restyles inside `host` only when a rule names that state. Main thread.
void SGStyleStateChanged(UIView *host, unsigned state);
// The song changed: the :playing rules are worked out again (called from Shared/Player/StylePlaying.x). Main thread.
void SGStylePlayingChanged(void);
// A play indicator (Components.UI.PlayIndicator) came or went: its row or tile follows.
void SGStyleIndicatorChanged(UIView *indicator);
// The selected tab changed: TabBarItem:selected rules are worked out again (Core/Style/SGStyleHooks.x). Main thread.
void SGStyleTabChanged(void);
// The component a stylesheet picked for a registry element ("TabBar" -> "spotify"), or nil for the look's own. Read
// once at launch, synchronously (a component's %ctor asks); a change needs a restart.
NSString *SGStyleComponent(NSString *element);
// The stylesheet's @palette as of launch: role ("base", "surface", "surface-raised", "text-secondary", "destructive",
// "green", "text") -> 0xRRGGBB as NSNumber; empty without one. Read once, synchronously; a change needs a restart.
NSDictionary<NSString *, NSNumber *> *SGStylePalette(void);
// A launch-time property of a registry element ("HomeView", "background" -> @[@"song-cover"]), from rules naming the
// element alone; nil when the sheet does not set it (the look keeps its own setting). Read at launch.
NSArray<NSString *> *SGStyleLaunchValue(NSString *element, NSString *prop);
UIColor *SGStyleLaunchColor(NSString *element, NSString *prop);   // the same, as a colour; nil when it is none
// The theme folder's file for a url("assets/x.png") value; nil for anything outside the folder or missing.
NSURL *SGStyleAsset(NSArray<NSString *> *value);
// Whether the registry names `view` as any element (the flex pass's parts). Main thread.
BOOL SGStyleIsNamed(UIView *view);
// user.css (Documents/spoti.pw/user.css): the user's own settings as CSS, below the theme and below a setting changed
// later. Its launch-time values, a variable (of the theme's sheet, or of user.css), and its @palette.
NSURL *SGStyleUserCSS(void);
NSArray<NSString *> *SGStyleUserValue(NSString *element, NSString *prop);
NSArray<NSString *> *SGStyleVariable(NSString *name, BOOL user);
NSDictionary<NSString *, NSNumber *> *SGStyleUserPalette(void);
// Phase 8 components (Core/Style/SGComponents.m): the now playing bar styled (eq-bars, terminal-prompt), and what plays.
void SGComponentsStyleBar(UIView *bar, UIColor *colour);
void SGStyleNowPlaying(NSString *title, NSString *artist, BOOL playing);
// Where the song is, in seconds, for terminal-prompt's progress line; set once from Shared/Player/StylePlaying.m.
void SGComponentsSetClock(double (*position)(double *duration));
// The theme's look from theme.json ("light", "dark"), as of launch; nil without one.
NSString *SGStyleLook(void);

// A layout made this cell the featured (big) one: `:featured` matches in it. Main thread.
void SGStyleSetFeatured(UIView *cell, BOOL featured);

// The sound's levels for eq-bars, set once by the redesign's spectrum tap: listen(YES/NO) pairs, read fills `count`
// band levels in dB (low first) and answers a generation that changes with each new analysis.
void SGComponentsSetLevels(void (*listen)(BOOL), uint64_t (*read)(float *levels, int count), int bands);

// The eq-bars meter as a view that fills whatever frame it is given (the player window's LCD, Kit/SGRHeaderInfo.m).
UIView *SGComponentsMeter(UIColor *colour, NSUInteger bars);
// A scope's trace of eight band levels (0 to 1, low first) as of now, for a meter drawn as one.
UIBezierPath *SGComponentsScope(const float levels[8], CGSize size);

// An element's font and text-transform from the sheet's launch-time read (fallback when it sets none). Main thread.
UIFont *SGStyleLaunchFont(NSString *element, UIFont *fallback);
NSString *SGStyleLaunchTransform(NSString *element, NSString *text);
