// Hide clutter: the parts of Spotify's screens the redesign leaves out, each with a switch that is on until it is
// switched off (owner's list, 2026-12-10). Read at launch. Home's and Search's go out of the feed before Spotify
// lays anything out (Shared/AdBlock/AdNetwork.x); the rest is hidden where its screen is redesigned.
#import <UIKit/UIKit.h>

#define SGDeclutterHomePodcasts   @"home-podcasts"
#define SGDeclutterHomeNewRelease @"home-new-release"
#define SGDeclutterSearchOther    @"search-not-music"
#define SGDeclutterSearchWrapped  @"search-wrapped"
#define SGDeclutterSearchPromos   @"search-promos"
#define SGDeclutterPlaylistVideo  @"playlist-video"
#define SGDeclutterReactions      @"playlist-reactions"
#define SGDeclutterAddedBy        @"playlist-added-by"
#define SGDeclutterLibraryDJ      @"library-dj"
#define SGDeclutterArtistPick     @"artist-pick"
#define SGDeclutterArtistLists    @"artist-playlists"
#define SGDeclutterArtistAbout    @"artist-about"
#define SGDeclutterArtistRelated  @"artist-related"
#define SGDeclutterArtistAppears  @"artist-appears-on"
#define SGDeclutterMenuJam        @"menu-jam"
#define SGDeclutterMenuConcerts   @"menu-concerts"
#define SGDeclutterMenuCode       @"menu-code"
#define SGDeclutterMenuSleep      @"menu-sleep"
#define SGDeclutterMenuCredits    @"menu-credits"
#define SGDeclutterMenuTaste      @"menu-taste"
#define SGDeclutterDrawerAccount  @"drawer-add-account"
#define SGDeclutterDrawerUpdates  @"drawer-updates"
#define SGDeclutterDrawerActivity @"drawer-activity"
#define SGDeclutterDrawerMessages @"drawer-messages"

// Whether `part` is left out: the redesign on and its switch not off.
BOOL SGDeclutter(NSString *part);

BOOL SGDeclutterIsSearchFeed(NSString *path);
// The feed of `path` without its clutter, or nil when nothing goes.
NSData *SGDeclutterFeed(NSString *path, NSData *body);

UIViewController *SGDeclutterPage(void);
