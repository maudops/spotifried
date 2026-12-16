#import <UIKit/UIKit.h>
#import "Settings/SGModPage.h"

UIViewController *SGLicensesPage(void); // Licenses.m: the mod's license and the third-party ones it ships

extern NSString *const SGSigningHelpURL;
NSString *SGSigningAppIdentifier(void);      // App ID without the team prefix, nil if unreadable
BOOL SGSigningOpensFromLockScreen(void);     // YES when unreadable, so a build that works stays quiet
SGModRow *SGSigningWarningRow(void);          // nil while the signature is sound
void SGCheckSigningOnce(void);
#define SGKeyHideSigningWarning @"spotifyglass.hide.signingWarning"

void SGExportSettings(void);
void SGImportSettings(void);

// AppIcon.m: the row that opens the list of app icons, nil in a build without them (scripts/app-icons.sh).
SGModRow *SGAppIconRow(void);

UIViewController *SGAboutPage(void);   // the Mod page
UIViewController *SGDeviceLogsPage(void);
