// Theme packages and live reloading (docs/style-engine-plan.md, phase 7).
//
// A .spotifriedtheme is one JSON file: {"spotifriedThemePackage": 1, "name": "...", "files": {"styles.css": "<text>",
// "assets/f.ttf": {"base64": "..."}}}. Opening one from Files (or AirDrop) installs it into Themes/current, replacing
// what is there (the user's own user.css lives outside and stays), and reloads. Exporting writes the current folder
// the same way. The folder is watched: a file added, replaced or removed (the Files app, style.put from the computer)
// reloads within half a second, with no tap. A development URL, when set, is fetched every 2 s while the app is in
// front and installed when it changes. Main thread.
#import <UIKit/UIKit.h>

#define SGKeyStyleDevURL @"spotifyglass.style.devURL"

// Installs a package's files into Themes/current and reloads. NO with the reason when it is not a package or a path
// would leave the folder.
BOOL SGStyleInstallPackage(NSData *package, NSString **error);
// The same without the reload, for before anything has read the theme. `digest` goes in SGKeyStyleBundled: the build's
// package the installed theme came from, so a later build knows its own theme changed.
BOOL SGStyleWritePackage(NSData *package, NSString **error);
#define SGKeyStyleBundled @"spotifyglass.style.bundled"
NSString *SGStyleDigest(NSData *package);
// The current theme folder as a package, written to a temporary .spotifriedtheme file; nil when it is empty.
NSURL *SGStyleExportPackage(NSString *name);
// Starts the folder watcher, the development URL's polling and the "open in" route. Once, at launch.
void SGStyleStartLive(void);
