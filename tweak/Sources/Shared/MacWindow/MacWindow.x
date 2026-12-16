// On a Mac (PlayCover), shapes Spotify's window like the app it draws. PlayCover's resizable mode (App Settings
// `resolution` 6) gives the app a phone-sized screen (`windowWidth` x `windowHeight`, e.g. 393 x 852), but the Mac window
// opens at its old size with the app drawn in its top-left corner. macOS draws an iOS app on a Mac at 77%, and the scene
// carries a 668 x 414 minimum size of UIKit's (read with lldb, 2026-12-14), so the window could not be narrower than 515.
// Once the scene is active this clears that minimum and asks for a window of the app's size at 77% plus the title bar:
// 393 x 852 gave 303 x 684, which the app filled exactly (tried live through lldb first). Phones never run it.
#import "Core/SGCore.h"

static const CGFloat kMacScale = 0.77, kTitleBar = 28;

static void fit(UIWindowScene *scene) {
    if (@available(iOS 16.0, *)) {
        CGSize app = scene.coordinateSpace.bounds.size;
        if (app.width <= 0 || app.height <= app.width) {  // only a portrait, phone-shaped screen
            SGTrace(@"macwindow", @"left alone: app %.0f x %.0f", app.width, app.height);
            return;
        }
        scene.sizeRestrictions.minimumSize = CGSizeZero;
        CGSize size = CGSizeMake(round(app.width * kMacScale), round(app.height * kMacScale) + kTitleBar);
        // Keep the window's centre where it was when the system tells it (systemFrame is Mac-only, so asked by name).
        CGPoint origin = CGPointMake(100, 60);
        id frame = [scene.effectiveGeometry respondsToSelector:NSSelectorFromString(@"systemFrame")]
            ? [scene.effectiveGeometry valueForKey:@"systemFrame"] : nil;
        if ([frame isKindOfClass:NSValue.class]) {
            CGRect now = [frame CGRectValue];
            origin = CGPointMake(round(CGRectGetMidX(now) - size.width / 2), MAX(now.origin.y, 0));
        }
        UIWindowSceneGeometryPreferencesMac *prefs = [[UIWindowSceneGeometryPreferencesMac alloc]
            initWithSystemFrame:(CGRect){origin, size}];
        [scene requestGeometryUpdateWithPreferences:prefs errorHandler:^(NSError *error) {
            SGLog(@"mac window: %@", error.localizedDescription);
        }];
        SGLog(@"mac window: app %.0f x %.0f, window %.0f x %.0f", app.width, app.height, size.width, size.height);
    }
}

%ctor {
    if (!NSProcessInfo.processInfo.isiOSAppOnMac) return;
    __block BOOL done = NO;
    [NSNotificationCenter.defaultCenter addObserverForName:UISceneDidActivateNotification object:nil
                                                     queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        if (done || ![note.object isKindOfClass:UIWindowScene.class]) return;
        done = YES;
        UIWindowScene *scene = note.object;
        // PlayCover lifts the minimum when a window becomes key and UIKit sets it again: wait for both to settle.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            fit(scene);
        });
    }];
}
