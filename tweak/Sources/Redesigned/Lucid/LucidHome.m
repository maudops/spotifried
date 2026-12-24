// Home under its top, in Lucid. The feed is some thirty shelves: the ones a person comes for are shown, and the rest stand
// behind "View more" at the end (the owner's ask, 2026-12-21). A section says what it is only once its cell is built, its
// heading being in it, so each is laid out unseen until it is known and the list closes up over the ones left out
// (SGRRegridLeave). What is left out is not built again, which is most of the page.
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Core/SGThemeOptions.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRRegrid.h"
#import "SGRLucid.h"
#import "LucidPages.h"
#import "LucidTabs.h"

static const NSInteger kFar = 18;       // a section past it is not looked at until asked for
static const CGFloat kFoot = 74;

typedef NS_ENUM(NSInteger, SGRLucidSays) { SGRLucidSaysShown = 1, SGRLucidSaysMore, SGRLucidSaysNever, SGRLucidSaysLate };   // Late: one to show, known only with the whole page open

static NSMutableDictionary<id, NSNumber *> *sg_says;   // by the section's own name in the list's data, for this launch
static NSMutableDictionary<id, NSNumber *> *sg_talls;   // how tall each has been measured
static const CGFloat kGuess = 188, kHeading = 38;
static NSArray *sg_ids;
static BOOL sg_all;
static __weak UICollectionView *sg_page;

SGRLucidRowsLook SGRLucidRows(void) { return (SGRLucidRowsLook)MAX(0, MIN(2, SGThemeChoice(@"lucid.rows", 0))); }

static BOOL wanted(NSString *heading) {
    static NSArray<NSString *> *names;
    if (!names) names = @[@"made for ", @"recents", @"recently played", @"jump back in", @"new releases", @"your top mixes", @"your playlists"];
    NSString *said = heading.lowercaseString;
    if ([said hasPrefix:@"made for us"] || [said hasPrefix:@"made for you two"]) return NO;
    for (NSString *name in names) if ([said hasPrefix:name]) return YES;
    return NO;
}

// A browse page's shelves are of the same class, in a list of another.
SGRLucidRowsLook SGRLucidRowsOf(UIView *view) {
    static Class home;
    if (!home) home = SGClassNamed(@"_TtC16Home_CarouselKit29TouchCancellingCollectionView");
    UIView *outer = nil;
    for (UIView *v = view; v; v = v.superview) if ([v isKindOfClass:UICollectionView.class]) outer = v;
    return !outer || [outer isKindOfClass:home] ? SGRLucidRows() : SGRLucidRowsCards;
}

CGSize SGRLucidShelfCardSize(UIView *shelf, NSString *heading) {
    NSString *said = heading.lowercaseString;
    switch (SGRLucidRowsOf(shelf)) {
        case SGRLucidRowsStrips: return CGSizeMake(284, 96);
        case SGRLucidRowsCards: return CGSizeMake(SGRLucidShelfWidth, SGRLucidShelfHeight);
        default: break;
    }
    CGFloat side = [said hasPrefix:@"made for "] ? 240 : [said hasPrefix:@"new releases"] || [said hasPrefix:@"your top mixes"] ? 196 : 150;
    return CGSizeMake(side - SGRLucidShelfGap, side);   // the tile goes over the gap
}

// The sections by their names in the data, which stay theirs when the feed comes again in another order.
static void readIds(UICollectionView *page) {
    id data = page.dataSource;
    SEL held = NSSelectorFromString(@"_diffableDataSourceImpl");
    id impl = [data respondsToSelector:held] ? ((id (*)(id, SEL))[data methodForSelector:held])(data, held) : nil;
    @try {
        id now = [impl respondsToSelector:@selector(snapshot)] ? [impl snapshot] : nil;
        NSArray *ids = [now valueForKey:@"sectionIdentifiers"];
        if ([ids isKindOfClass:NSArray.class]) sg_ids = [ids copy];
    } @catch (NSException *e) {
        SGLog(@"lucid home: no section names (%@)", e.reason);
        sg_ids = nil;
    }
}

static id idOf(NSInteger section) { return section >= 0 && section < (NSInteger)sg_ids.count ? sg_ids[(NSUInteger)section] : nil; }

static NSInteger judge(NSInteger section) {
    if (section == 0) readIds(sg_page);
    if (section < 2) return 0;
    id name = idOf(section);
    if (!name) return 0;
    NSInteger says = sg_says[name].integerValue;
    if (says == SGRLucidSaysNever) return 1;
    if (says == SGRLucidSaysShown) return 0;
    if (says == SGRLucidSaysLate && !sg_all) return 0;
    if (sg_all) return 3;   // under what was there: the page does not move from where it was pressed
    return says == SGRLucidSaysMore || section > kFar ? 1 : 2;
}

static CGFloat tall(NSInteger section) {
    id name = idOf(section);
    NSNumber *known = name ? sg_talls[name] : nil;
    return known ? known.doubleValue : section < 2 ? -1 : kGuess;
}

// A shelf built again asks for the height of Spotify's cards before it has ours, a few frames later: what is known stands,
// unless another height is still asked for once that is over.
static BOOL measured(NSInteger section, CGFloat height) {
    static NSMutableDictionary<id, NSNumber *> *asked, *since;
    id name = idOf(section);
    if (!name) return NO;
    if (!asked) asked = [NSMutableDictionary dictionary], since = [NSMutableDictionary dictionary];
    if (!sg_talls) sg_talls = [NSMutableDictionary dictionary];
    NSNumber *known = sg_talls[name];
    asked[name] = @(height);
    if (known && fabs(known.doubleValue - height) < 0.5) return NO;
    CFTimeInterval now = CACurrentMediaTime();
    if (!known) since[name] = @(now);
    if (!known || section == 0 || now - since[name].doubleValue < 0.5) {
        sg_talls[name] = @(height);
        return YES;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (fabs(asked[name].doubleValue - sg_talls[name].doubleValue) < 0.5) return;
        SGTrace(@"lucid", @"home: a shelf of %.0f is %.0f now", sg_talls[name].doubleValue, asked[name].doubleValue);
        sg_talls[name] = asked[name];
        if (sg_page) SGRRegridJudge(sg_page);
    });
    return NO;
}

static void say(NSInteger section, SGRLucidSays says, NSString *why) {
    id name = idOf(section);
    if (says == SGRLucidSaysShown && sg_all) says = SGRLucidSaysLate;   // it stays where it is being looked at
    if (section < 2 || !name || sg_says[name].integerValue == says || (says == SGRLucidSaysLate && sg_says[name].integerValue == SGRLucidSaysShown)) return;
    if (!sg_says) sg_says = [NSMutableDictionary dictionary];
    sg_says[name] = @(says);
    SGTrace(@"lucid", @"home: section %ld, %@, %@", (long)section, why, says == SGRLucidSaysShown ? @"shown" : says == SGRLucidSaysLate ? @"shown, from the next time" : says == SGRLucidSaysMore ? @"behind View more" : @"left out");
    static BOOL asked;
    if (asked) return;
    asked = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        asked = NO;
        if (sg_page) SGRRegridJudge(sg_page);
    });
}

static NSInteger sectionOf(UIView *view) {
    UIView *cell = view;
    while (cell && !([cell isKindOfClass:UICollectionViewCell.class] && cell.superview == sg_page)) cell = cell.superview;
    NSIndexPath *path = cell ? [sg_page indexPathForCell:(UICollectionViewCell *)cell] : nil;
    return path ? path.section : -1;
}

static void named(NSInteger section, NSString *heading) {
    // the names are English: in another language the first shelves stand for them
    BOOL english = [NSBundle.mainBundle.preferredLocalizations.firstObject hasPrefix:@"en"];
    say(section, (english ? wanted(heading) && section <= kFar : section < 7) ? SGRLucidSaysShown : SGRLucidSaysMore, heading);
}

void SGRLucidHomeShelf(UICollectionView *shelf, NSString *heading) {
    if (!sg_page || shelf == sg_page) return;
    NSInteger section = sectionOf(shelf);
    if (section < 0) return;
    named(section, heading);
    // its height follows from its cards and needs no waiting for them; what it asks for in the end stands over this
    static NSMutableSet *done;
    static NSInteger look = -1;
    if (!done || look != SGRLucidRows()) done = [NSMutableSet set], look = SGRLucidRows();
    id name = idOf(section);
    if (!name || [done containsObject:name]) return;
    [done addObject:name];
    CGFloat height = kHeading + SGRLucidShelfCardSize(shelf, heading).height;
    if (fabs(sg_talls[name].doubleValue - height) < 0.5) return;
    if (!sg_talls) sg_talls = [NSMutableDictionary dictionary];
    sg_talls[name] = @(height);
    dispatch_async(dispatch_get_main_queue(), ^{ if (sg_page) SGRRegridJudge(sg_page); });
}

// A shelf the feed came again for keeps its heading and is not laid out: it is asked, a few times, before it is given up.
static void ask(id name, NSUInteger at) {
    static const double kWaits[] = {0.05, 0.25, 0.6, 1.2, 2};
    if (at >= 5) {
        NSUInteger section = [sg_ids indexOfObject:name];
        if (section != NSNotFound) say((NSInteger)section, SGRLucidSaysMore, @"no heading");
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kWaits[at] * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (sg_says[name]) return;
        NSUInteger section = [sg_ids indexOfObject:name];
        if (section == NSNotFound) return;
        UICollectionViewCell *cell = [sg_page cellForItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:(NSInteger)section]];
        NSString *heading = cell ? SGRHomeShelfHeading(cell) : nil;
        if (heading) named((NSInteger)section, heading);
        else ask(name, at + 1);
    });
}

void SGRLucidHomeSection(UIView *cell, NSInteger section, BOOL shelf, BOOL dropped) {
    if (cell.superview != sg_page) return;
    if (dropped) { say(section, SGRLucidSaysNever, @"a kind Home goes without"); return; }
    if (!shelf) { say(section, SGRLucidSaysMore, @"no shelf"); return; }
    id name = idOf(section);
    if (!name || sg_says[name]) return;
    static NSMutableSet *asking;
    if (!asking) asking = [NSMutableSet set];
    if ([asking containsObject:name]) return;
    [asking addObject:name];
    ask(name, 0);
}

#pragma mark - View more

@interface SGRLucidMore : UIControl
@end
@implementation SGRLucidMore {
    UILabel *_word;
    UIImageView *_sign;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    _word = [UILabel new];
    _word.textColor = [UIColor colorWithWhite:1 alpha:0.72];
    _sign = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.down" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold]]];
    _sign.tintColor = _word.textColor;
    _sign.contentMode = UIViewContentModeCenter;
    [self addSubview:_word];
    [self addSubview:_sign];
    [self addTarget:self action:@selector(turn) forControlEvents:UIControlEventTouchUpInside];
    [self dress];
    return self;
}
- (void)dress {
    _word.font = SGRLucidTitleFont(20);
    _word.text = self.accessibilityLabel = sg_all ? @"View less" : @"View more";
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat wide = ceil([_word sizeThatFits:CGSizeMake(300, 60)].width), h = self.bounds.size.height;
    _word.frame = CGRectMake(0, 0, wide, h);
    _sign.bounds = CGRectMake(0, 0, 18, 18);
    _sign.center = CGPointMake(wide + 17, h / 2 + 1);
    _sign.transform = sg_all ? CGAffineTransformMakeRotation(M_PI) : CGAffineTransformIdentity;
}
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    [UIView animateWithDuration:highlighted ? 0.08 : 0.25 animations:^{ self.alpha = highlighted ? 0.5 : 1; }];
}
- (void)turn {
    UICollectionView *page = sg_page;
    if (!page) return;
    sg_all = !sg_all;
    if (sg_all) for (id name in sg_says.allKeys) if (sg_says[name].integerValue == SGRLucidSaysLate) sg_says[name] = @(SGRLucidSaysShown);
    SGTrace(@"lucid", @"home: %@", sg_all ? @"all of it" : @"the short one");
    [self dress];
    if (!sg_all) {   // back to where the short page ends, which is above
        SGRRegridJudge(page);
        [page layoutIfNeeded];
        CGFloat least = -page.adjustedContentInset.top, most = MAX(least, page.contentSize.height + page.adjustedContentInset.bottom - page.bounds.size.height);
        [page setContentOffset:CGPointMake(0, MIN(page.contentOffset.y, most)) animated:NO];
        CATransition *fade = [CATransition animation];
        fade.duration = 0.25;
        [page.layer addAnimation:fade forKey:@"less"];
        return;
    }
    CATransition *fade = [CATransition animation];
    fade.duration = 0.3;
    [page.layer addAnimation:fade forKey:@"more"];
    SGRRegridJudge(page);
}
@end

void SGRLucidHomePage(UICollectionView *page) {
    if (page != sg_page) {
        for (UIView *v = page.superview; v; v = v.superview) if ([v isKindOfClass:UICollectionView.class]) return;   // a shelf
        if (page.bounds.size.height < 400) return;
        sg_page = page;
        static id observer;
        if (!observer) observer = [NSNotificationCenter.defaultCenter addObserverForName:@"SGTOptionChanged" object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            static NSInteger was = -1;
            NSInteger now = SGRLucidRows();
            if (was == now || !sg_page) return;
            was = now;
            [sg_talls removeAllObjects];
            SGForEachView(sg_page, ^(UIView *v) { if ([v isKindOfClass:UICollectionView.class] || [v isKindOfClass:UICollectionViewCell.class]) [v setNeedsLayout]; });
        }];
    }
    SGRRegridLeave(page, ^NSInteger(NSInteger section) { return judge(section); }, ^CGFloat(NSInteger section) { return tall(section); }, ^BOOL(NSInteger section, CGFloat height) { return measured(section, height); }, kFoot);
    static char kMoreKey;
    SGRLucidMore *more = objc_getAssociatedObject(page, &kMoreKey);
    if (!more) {
        more = [SGRLucidMore new];
        objc_setAssociatedObject(page, &kMoreKey, more, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGFloat end = SGRRegridEnd(page, NULL);
    more.hidden = end < 600;
    if (more.superview != page) [page addSubview:more];
    CGRect frame = CGRectMake(SGRLucidPageIn, end + 18, 200, 48);
    if (!CGRectEqualToRect(more.frame, frame)) more.frame = frame;
}
