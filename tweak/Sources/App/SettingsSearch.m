// Search across every page of Spotifried settings. The index is the pages themselves: each page row's page is built
// and its rows read, three pages deep, with the way there. Results are those rows, not copies, so a switch, slider or
// menu found works where it is found and a page row opens its page; rows a page hides in its present state stay hidden.
// A page that is not a list of rows (the tab editor, Arrange Home) is found by its own row.
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "SettingsSearch.h"

@interface SGSearchHit : NSObject
@property (nonatomic, strong) SGModRow *row;
@property (nonatomic, copy) NSString *place;   // the pages on the way to it, "Appearance" or "Lyrics › Sources"
@end

@implementation SGSearchHit
@end

static void indexRows(NSArray<SGModSection *> *sections, NSString *place, NSUInteger depth, NSMutableArray<SGSearchHit *> *into) {
    for (SGModSection *section in sections) {
        for (SGModRow *row in section.rows) {
            if (!row.title.length) continue;
            SGSearchHit *hit = [SGSearchHit new];
            hit.row = row;
            hit.place = place;
            [into addObject:hit];
            if (!row.page || depth >= 3) continue;
            UIViewController *page = row.page();
            if (![page isKindOfClass:SGModPage.class]) continue;
            NSString *title = page.title.length ? page.title : row.title;
            indexRows(((SGModPage *)page).sections, place.length ? [NSString stringWithFormat:@"%@ › %@", place, title] : title, depth + 1, into);
        }
    }
}

static BOOL matches(SGModRow *row, NSString *query) {
    return [row.title localizedStandardContainsString:query] || [row.subtitle localizedStandardContainsString:query];
}

// A search bar whose prompt is in the pages' own font. The field itself keeps iOS's: given any other, iOS makes it
// 62 pt tall (tree of 2026-12-10).
static UISearchBar *searchBar(void) {
    UISearchBar *bar = [UISearchBar new];
    bar.searchBarStyle = UISearchBarStyleMinimal;
    bar.overrideUserInterfaceStyle = SGPagesLight() ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark;
    bar.searchTextField.attributedPlaceholder = [[NSAttributedString alloc] initWithString:@"Search settings"
        attributes:@{NSFontAttributeName: [SGSubtitleFont() fontWithSize:17]}];
    return bar;
}

@interface SGSettingsSearchPage : SGModPage <UISearchBarDelegate>
@end

@implementation SGSettingsSearchPage {
    NSArray<SGModSection *> *(^_root)(void);
    NSArray<SGSearchHit *> *_index;
    UISearchBar *_field;
    BOOL _focused;
}

- (instancetype)initWithRoot:(NSArray<SGModSection *> *(^)(void))root {
    if (!(self = [super initWithTitle:@"Search" intro:nil sections:@[] footer:nil])) return nil;
    _root = [root copy];
    _field = searchBar();
    _field.delegate = self;
    [_field sizeToFit];
    self.header = _field;
    return self;
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_focused) return;
    _focused = YES;
    [_field becomeFirstResponder];
}

// Built on the first letter: building every page costs a moment, and most visits to settings never search.
- (NSArray<SGSearchHit *> *)index {
    if (!_index) {
        NSMutableArray<SGSearchHit *> *hits = [NSMutableArray array];
        indexRows(_root(), @"", 0, hits);
        _index = hits;
    }
    return _index;
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)text {
    NSString *query = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (!query.length) {
        [self showSections:@[]];
        return;
    }
    // One section per place, in the order the pages come.
    NSMutableArray<NSString *> *places = [NSMutableArray array];
    NSMutableDictionary<NSString *, NSMutableArray<SGModRow *> *> *rows = [NSMutableDictionary dictionary];
    for (SGSearchHit *hit in self.index) {
        if (!matches(hit.row, query)) continue;
        NSString *place = hit.place.length ? hit.place : @"Spotifried";
        if (!rows[place]) {
            rows[place] = [NSMutableArray array];
            [places addObject:place];
        }
        [rows[place] addObject:hit.row];
    }
    NSMutableArray<SGModSection *> *sections = [NSMutableArray array];
    for (NSString *place in places) [sections addObject:SGSection(place, rows[place])];
    if (!sections.count) [sections addObject:SGSection(nil, @[SGStatRow(@"No settings match", ^NSString *{ return @""; })])];
    [self showSections:sections];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
    [_field resignFirstResponder];
}

@end

#pragma mark - the root's field

// The root's search field only opens the search page, where the typing happens, so a find there pushes and pops on
// the settings stack like any page.
@interface SGSearchOpener : NSObject <UISearchBarDelegate>
@property (nonatomic, copy) NSArray<SGModSection *> *(^root)(void);
@end

@implementation SGSearchOpener

- (BOOL)searchBarShouldBeginEditing:(UISearchBar *)searchBar {
    UIViewController *owner = nil;
    for (UIResponder *r = searchBar; r && !owner; r = r.nextResponder) {
        if ([r isKindOfClass:UIViewController.class]) owner = (UIViewController *)r;
    }
    SGShowPage(owner, [[SGSettingsSearchPage alloc] initWithRoot:self.root]);
    return NO;
}

@end

UIView *SGSettingsSearchField(NSArray<SGModSection *> *(^root)(void)) {
    UISearchBar *field = searchBar();
    SGSearchOpener *opener = [SGSearchOpener new];
    opener.root = root;
    field.delegate = opener;
    static char kOpenerKey;
    objc_setAssociatedObject(field, &kOpenerKey, opener, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [field sizeToFit];
    return field;
}
