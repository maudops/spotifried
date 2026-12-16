#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRTerm.h"
#import "SGRKaraokeView.h"
#import "LyricsTerm.h"

static char kKaraokeKey;

%hook _TtC32Lyrics_FullscreenElementPageImpl10LyricsView
- (void)layoutSubviews {
    %orig;
    UIView *host = (UIView *)self;
    if (SGRTermTheme()) {   // the Terminal theme's lines (LyricsTerm.m), over Spotify's
        SGRTermLyricsView *term = objc_getAssociatedObject(host, &kKaraokeKey);
        if (!term) {
            term = [[SGRTermLyricsView alloc] initWithFrame:host.bounds];
            objc_setAssociatedObject(host, &kKaraokeKey, term, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (term.superview == host) [host bringSubviewToFront:term];
        else [host addSubview:term];
        term.frame = host.bounds;
        return;
    }
    SGRKaraokeView *view = objc_getAssociatedObject(host, &kKaraokeKey);
    if (!view) {
        SGLog(@"karaoke: page opened, playing %@", SGKaraokePlayingTrack());
        view = [[SGRKaraokeView alloc] initWithFrame:host.bounds];
        objc_setAssociatedObject(host, &kKaraokeKey, view, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (view.superview == host) [host bringSubviewToFront:view];
    else [host addSubview:view];
    view.frame = host.bounds;
    [view syncSiblings];
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    %init;
    SGRequireClasses(@[@"_TtC32Lyrics_FullscreenElementPageImpl10LyricsView"]);
}
