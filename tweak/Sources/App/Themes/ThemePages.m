// A theme's own page, the gallery of themes, and the card at the top of the mod's settings (Themes.h).
#import "Core/SGCore.h"
#import "Core/SGThemeOptions.h"
#import "Core/Style/SGStyle.h"
#import "Settings/SGPage.h"
#import "Settings/SGPageStyle.h"
#import "Themes.h"

static UIViewController *ownerOf(UIView *view) {
    for (UIResponder *r = view; r; r = r.nextResponder) if ([r isKindOfClass:UIViewController.class]) return (UIViewController *)r;
    return SGTopController();
}

static NSString *cased(SGTTheme *theme, NSString *text) {
    return theme.look == SGTLookAmp ? text.localizedUppercaseString : theme.look == SGTLookTerminal ? text.localizedLowercaseString : text;
}

// Amp '97's grooved bar with a name in it.
static void drawBar(CGRect r, NSString *name, CGFloat size, uint32_t ink) {
    UIFont *font = SGTFont(SGTLookAmp, size, 0);
    NSDictionary *style = @{NSFontAttributeName: font, NSKernAttributeName: @2, NSForegroundColorAttributeName: SGTColour(ink, 1)};
    CGSize text = [name sizeWithAttributes:style];
    CGFloat from = round(CGRectGetMidX(r) - text.width / 2);
    SGTFill(r, [UIColor colorWithWhite:0 alpha:0.4]);
    UIColor *brass = SGTColour(0xB8A868, 1);
    for (int i = 0; i < 3; i++) {
        CGFloat y = round(CGRectGetMidY(r)) - 4 + i * 4;
        SGTFill(CGRectMake(r.origin.x + 6, y, MAX(0, from - 8 - r.origin.x - 6), 1), brass);
        CGFloat end = from + text.width + 6;
        SGTFill(CGRectMake(end, y, MAX(0, CGRectGetMaxX(r) - 6 - end), 1), brass);
    }
    [name drawAtPoint:CGPointMake(from, round(CGRectGetMidY(r) - text.height / 2)) withAttributes:style];
}

#pragma mark - text

// A few lines of grey under a page's panels.
@interface SGTNote : UIView
@property (nonatomic, copy) NSAttributedString *text;
@end
@implementation SGTNote
- (instancetype)initWithTheme:(SGTTheme *)theme text:(NSString *)text {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.lineSpacing = 3;
    NSString *shown = theme.look == SGTLookTerminal ? [@"# " stringByAppendingString:cased(theme, text)] : cased(theme, text);
    _text = [[NSAttributedString alloc] initWithString:shown attributes:@{NSFontAttributeName: SGTFont(theme.look, theme.look == SGTLookAmp ? 11 : 13, UIFontWeightRegular),
        NSForegroundColorAttributeName: theme.look == SGTLookAmp ? [UIColor colorWithWhite:0.72 alpha:1] : SGTColour(SGTColoursOf(theme).dim, 1), NSParagraphStyleAttributeName: style}];
    self.opaque = NO;
    self.contentMode = UIViewContentModeRedraw;
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = text;
    return self;
}
- (CGFloat)heightForWidth:(CGFloat)width {
    return ceil([_text boundingRectWithSize:CGSizeMake(width, CGFLOAT_MAX) options:NSStringDrawingUsesLineFragmentOrigin context:nil].size.height) + 2;
}
- (void)drawRect:(CGRect)rect {
    [_text drawWithRect:self.bounds options:NSStringDrawingUsesLineFragmentOrigin context:nil];
}
@end

#pragma mark - a panel of options

@interface SGTPanel : UIView
@end

@implementation SGTPanel {
    SGTTheme *_theme;
    NSString *_title;
    NSArray<SGTOption *> *_options;
    UIView *_body;   // in place of options: the preview
    BOOL _bare;      // the preview alone, without a heading
    NSArray<NSArray<UIView *> *> *_controls;
    NSMutableArray<NSValue *> *_rows;
}

- (instancetype)initWithTheme:(SGTTheme *)theme title:(NSString *)title options:(NSArray<SGTOption *> *)options body:(UIView *)body {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _theme = theme;
    _title = title;
    _options = options ?: @[];
    _body = body;
    _bare = body && theme.look == SGTLookApple;
    self.opaque = NO;
    self.contentMode = UIViewContentModeRedraw;
    if (body) [self addSubview:body];
    NSMutableArray *all = [NSMutableArray array];
    for (SGTOption *option in _options) {
        NSArray *controls = [self controlsFor:option];
        for (UIView *control in controls) [self addSubview:control];
        [all addObject:controls];
    }
    _controls = all;
    [self showValues];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(changed) name:SGTOptionChanged object:nil];
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (NSArray<UIView *> *)controlsFor:(SGTOption *)option {
    SGTTheme *theme = _theme;
    if (option.kind == SGTSwitch) {
        if (theme.look == SGTLookAmp || theme.look == SGTLookTerminal) {
            SGTKey *key = [[SGTKey alloc] initWithFace:SGTFaceToggle theme:theme text:option.title];
            key.onTap = ^{ SGTSetValue(theme, option, !SGTValue(theme, option)); };
            return @[key];
        }
        UISwitch *toggle = [UISwitch new];
        toggle.onTintColor = SGTColour(SGTColoursOf(theme).accent, 1);
        toggle.accessibilityLabel = option.title;
        // white on white would hide the knob
        if (SGTColoursOf(theme).accent == 0xFFFFFF) toggle.onTintColor = SGTColour(0x1ED760, 1);
        [toggle addAction:[UIAction actionWithHandler:^(UIAction *action) { SGTSetValue(theme, option, ((UISwitch *)action.sender).on); }] forControlEvents:UIControlEventValueChanged];
        return @[toggle];
    }
    if (option.kind == SGTSlider) {
        UISlider *slider = [UISlider new];
        slider.maximumValue = 100;
        slider.continuous = NO;
        slider.minimumTrackTintColor = UIColor.whiteColor;
        slider.maximumTrackTintColor = [UIColor colorWithWhite:1 alpha:0.2];
        slider.accessibilityLabel = option.title;
        [slider addAction:[UIAction actionWithHandler:^(UIAction *action) { SGTSetValue(theme, option, lroundf(((UISlider *)action.sender).value)); }] forControlEvents:UIControlEventValueChanged];
        return @[slider];
    }
    NSMutableArray *keys = [NSMutableArray array];
    [option.choices enumerateObjectsUsingBlock:^(NSString *choice, NSUInteger i, BOOL *stop) {
        BOOL swatch = option.kind == SGTSwatches;
        SGTKey *key = [[SGTKey alloc] initWithFace:swatch ? SGTFaceSwatch : SGTFaceKey theme:theme text:choice];
        key.accessibilityLabel = swatch ? [NSString stringWithFormat:@"%@ %lu", option.title, (unsigned long)i + 1] : [NSString stringWithFormat:@"%@, %@", option.title, choice];
        key.onTap = ^{ SGTSetValue(theme, option, (NSInteger)i); };
        [keys addObject:key];
    }];
    return keys;
}

- (void)showValues {
    [_options enumerateObjectsUsingBlock:^(SGTOption *option, NSUInteger i, BOOL *stop) {
        NSInteger value = SGTValue(self->_theme, option);
        NSArray<UIView *> *controls = self->_controls[i];
        if (option.kind == SGTSlider) [(UISlider *)controls[0] setValue:value animated:YES];
        else if (option.kind == SGTSwitch) {
            if ([controls[0] isKindOfClass:UISwitch.class] && SGTColoursOf(self->_theme).accent != 0xFFFFFF) ((UISwitch *)controls[0]).onTintColor = SGTColour(SGTColoursOf(self->_theme).accent, 1);
            if ([controls[0] isKindOfClass:SGTKey.class]) ((SGTKey *)controls[0]).on = value != 0;
            else if (((UISwitch *)controls[0]).on != (value != 0)) [(UISwitch *)controls[0] setOn:value != 0 animated:YES];
        } else [controls enumerateObjectsUsingBlock:^(UIView *key, NSUInteger k, BOOL *stop) { ((SGTKey *)key).on = (NSInteger)k == value; }];
    }];
}

- (void)changed {
    [self showValues];
    [self setNeedsDisplay];
}

- (UIFont *)rowFont {
    switch (_theme.look) {
        case SGTLookAmp: return SGTFont(SGTLookAmp, 13, 0);
        case SGTLookTerminal: return SGTFont(SGTLookTerminal, 15, UIFontWeightRegular);
        case SGTLookLucid: return SGTFont(SGTLookLucid, 18, UIFontWeightBold);
        default: return SGTFont(_theme.look, 17, UIFontWeightRegular);
    }
}

- (NSString *)nameOf:(NSUInteger)i {
    NSString *name = cased(_theme, _options[i].title);
    if (_theme.look != SGTLookTerminal) return name;
    return [i + 1 == _options.count ? @"└ " : @"├ " stringByAppendingString:name];
}

// Everything above the rows: a window's bar, or the heading over a card.
- (CGFloat)head {
    if (_bare) return 0;
    switch (_theme.look) {
        case SGTLookAmp: return 38;
        case SGTLookTerminal: return 30;
        case SGTLookLucid: return 44;
        default: return 42;
    }
}

- (CGFloat)rowSide {
    switch (_theme.look) {
        case SGTLookAmp: return 18;
        case SGTLookApple: return 16;
        case SGTLookLucid: return 18;
        default: return 0;
    }
}

- (CGFloat)layOut:(CGFloat)width place:(BOOL)place {
    CGFloat y = [self head], side = [self rowSide], inner = width - 2 * side, gap = _theme.look == SGTLookAmp ? 4 : 8;
    if (_body) {
        CGFloat edge = _theme.look == SGTLookAmp ? 8 : 0, tall = _body.bounds.size.height;
        if (place) _body.frame = CGRectMake(edge, y, width - 2 * edge, tall);
        return y + tall + edge;
    }
    if (place) _rows = [NSMutableArray array];
    CGFloat base = _theme.look == SGTLookAmp ? 40 : _theme.look == SGTLookTerminal ? 34 : _theme.look == SGTLookLucid ? 54 : 52;
    if (_theme.look == SGTLookAmp) y += 2;
    for (NSUInteger i = 0; i < _options.count; i++) {
        NSArray<UIView *> *controls = _controls[i];
        CGFloat wide = 0, tall = 0;
        for (UIView *control in controls) {
            CGSize size = [control isKindOfClass:SGTKey.class] ? ((SGTKey *)control).wanted : [control isKindOfClass:UISlider.class] ? CGSizeMake(inner, 34) : control.intrinsicContentSize;
            if (place) control.bounds = CGRectMake(0, 0, size.width, size.height);
            wide += size.width + (control == controls.firstObject ? 0 : gap);
            tall = MAX(tall, size.height);
        }
        CGFloat name = ceil([[self nameOf:i] sizeWithAttributes:@{NSFontAttributeName: [self rowFont]}].width);
        BOOL under = name + 12 + wide > inner;   // the choices go under the name, sharing the row's width
        CGFloat height = MAX(base, _options[i].note ? base + 10 : base) + (under ? tall + 12 : 0);
        if (place) {
            CGFloat x = side + (under ? 0 : inner - wide), middle = under ? y + base + tall / 2 : y + height / 2;
            CGFloat each = under ? floor((inner - gap * (controls.count - 1)) / controls.count) : 0;
            for (UIView *control in controls) {
                CGSize size = control.bounds.size;
                if (under) size.width = each;
                control.frame = CGRectMake(round(x), round(middle - size.height / 2), size.width, size.height);
                x += size.width + gap;
            }
            [_rows addObject:[NSValue valueWithCGRect:CGRectMake(side, y, under ? inner : inner - wide - 12, under ? base : height)]];
        }
        y += height;
    }
    if (_theme.look == SGTLookAmp) y += 2 + 8;
    return y;
}

- (CGFloat)heightForWidth:(CGFloat)width {
    return [self layOut:width place:NO];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [self layOut:self.bounds.size.width place:YES];
}

- (void)drawRect:(CGRect)dirty {
    CGRect r = self.bounds;
    SGTColours c = SGTColoursOf(_theme);
    SGTLook look = _theme.look;
    CGFloat head = [self head];
    CGRect card = CGRectMake(0, head, r.size.width, r.size.height - head);
    if (look == SGTLookAmp) {
        SGTFill(r, SGTColour(c.panel, 1));
        SGTBevel(r, NO);
        drawBar(CGRectMake(8, 8, r.size.width - 16, 24), _title.localizedUppercaseString, 12, 0xE6E6F0);
        if (!_body) SGTDisplay(CGRectMake(8, head, r.size.width - 16, r.size.height - head - 8));
    } else if (look == SGTLookTerminal) {
        SGTDraw([@"$ ls " stringByAppendingString:_title.localizedLowercaseString], CGRectMake(0, 4, r.size.width, 22), SGTFont(look, 15, UIFontWeightBold), SGTColour(c.accent, 1), NSTextAlignmentLeft);
    } else {
        CGFloat size = look == SGTLookLucid ? 25 : look == SGTLookApple ? 22 : 18;
        if (!_bare) SGTDraw(_title, CGRectMake(look == SGTLookSpotify ? 0 : 4, 0, r.size.width - 8, head - 8), SGTFont(look, size, look == SGTLookSpotify ? UIFontWeightBold : UIFontWeightHeavy), UIColor.whiteColor, NSTextAlignmentLeft);
        if (!_body && look == SGTLookApple) SGTRoundFill(card, 22, SGTColour(c.panel, 1));
        if (!_body && look == SGTLookLucid) {
            SGTRoundFill(card, 26, [UIColor colorWithWhite:1 alpha:0.08]);
            [[UIColor colorWithWhite:1 alpha:0.22] setStroke];
            [[UIBezierPath bezierPathWithRoundedRect:CGRectInset(card, 0.5, 0.5) cornerRadius:25.5] stroke];
        }
    }
    UIColor *ink = SGTColour(c.ink, 1);
    for (NSUInteger i = 0; i < _rows.count && i < _options.count; i++) {
        CGRect row = _rows[i].CGRectValue;
        NSString *note = _options[i].note;
        CGRect name = row;
        if (note) {
            name.size.height = round(row.size.height / 2) + 4;
            SGTDraw(cased(_theme, note), CGRectMake(row.origin.x, CGRectGetMaxY(name) - 6, row.size.width, 18), SGTFont(look, 13, UIFontWeightRegular), SGTColour(c.dim, 1), NSTextAlignmentLeft);
        }
        SGTDraw([self nameOf:i], name, [self rowFont], ink, NSTextAlignmentLeft);
        if (look == SGTLookApple && i) SGTFill(CGRectMake(row.origin.x, row.origin.y, r.size.width - 2 * row.origin.x, 0.5), [UIColor colorWithWhite:1 alpha:0.1]);
    }
}

@end

#pragma mark - pages of panels

// A page of the mod's whose whole content is a column of views, as the table's header, so it scrolls, pushes and clears
// the bars as every other page does.
@interface SGTColumn : SGPage
@property (nonatomic) CGFloat side, gap;
- (NSArray<UIView *> *)column;
- (void)rebuild;
@end

@implementation SGTColumn {
    UIView *_holder;
    NSArray<UIView *> *_column;
}
- (instancetype)init {
    if (!(self = [super initWithStyle:UITableViewStylePlain])) return nil;
    _side = 16;
    _gap = 12;
    return self;
}
- (NSArray<UIView *> *)column { return @[]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    [self rebuild];
}
- (void)rebuild {
    if (!self.isViewLoaded) return;
    _holder = [UIView new];
    _column = [self column];
    for (UIView *view in _column) [_holder addSubview:view];
    [self placeColumn];
}
- (void)placeColumn {
    CGFloat width = self.tableView.bounds.size.width, inner = width - 2 * _side, y = 8;
    if (width < 100 || !_holder) return;
    for (UIView *view in _column) {
        CGFloat height = [view respondsToSelector:@selector(heightForWidth:)] ? [(SGTPanel *)view heightForWidth:inner] : view.bounds.size.height;
        view.frame = CGRectMake(_side, y, inner, height);
        y += height + _gap;
    }
    CGRect frame = CGRectMake(0, 0, width, y + 16);
    if (CGSizeEqualToSize(_holder.bounds.size, frame.size) && self.tableView.tableHeaderView == _holder) return;
    _holder.frame = frame;
    self.tableView.tableHeaderView = _holder;
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self placeColumn];
    SGInsetForBars(self.tableView);
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return 0;
}
@end

#pragma mark - a theme's page

@interface SGTBarTitle : UIView
@property (nonatomic, copy) NSString *name;
@end
@implementation SGTBarTitle
- (CGSize)intrinsicContentSize { return CGSizeMake(220, 32); }
- (void)drawRect:(CGRect)rect { drawBar(self.bounds, self.name.localizedUppercaseString, 14, 0xF7A21B); }
@end

@interface SGTThemePage : SGTColumn
@property (nonatomic, strong) SGTTheme *theme;
@end

@implementation SGTThemePage

- (instancetype)initWithTheme:(SGTTheme *)theme {
    if (!(self = [super init])) return nil;
    _theme = theme;
    self.title = theme.name;
    self.side = theme.look == SGTLookAmp ? 8 : theme.look == SGTLookTerminal ? 18 : 16;
    self.gap = theme.look == SGTLookAmp ? 10 : theme.look == SGTLookTerminal ? 12 : 18;
    if (theme.look == SGTLookAmp) {
        SGTBarTitle *bar = [[SGTBarTitle alloc] initWithFrame:CGRectMake(0, 0, 220, 32)];
        bar.name = theme.name;
        bar.opaque = NO;
        bar.isAccessibilityElement = YES;
        bar.accessibilityLabel = theme.name;
        bar.accessibilityTraits = UIAccessibilityTraitHeader;
        self.navigationItem.titleView = bar;
    } else if (theme.look == SGTLookTerminal) {
        UILabel *path = [UILabel new];
        path.attributedText = [[NSAttributedString alloc] initWithString:@"~/settings/terminal" attributes:@{NSFontAttributeName: SGTFont(SGTLookTerminal, 17, UIFontWeightBold), NSForegroundColorAttributeName: SGTColour(SGTColoursOf(theme).accent, 1)}];
        [path sizeToFit];
        path.accessibilityLabel = theme.name;
        path.accessibilityTraits = UIAccessibilityTraitHeader;
        self.navigationItem.titleView = path;
    }
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Reset" style:UIBarButtonItemStylePlain target:self action:@selector(reset)];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(paint) name:SGTOptionChanged object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(rebuild) name:SGStyleDidReloadNotification object:nil];
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)paint {
    if (!self.isViewLoaded) return;
    self.tableView.backgroundColor = SGTColour(SGTColoursOf(_theme).page, 1);
}

// The redesign sets a mod page's background view in SGPage's viewWillAppear (Home/PageBackgrounds.x): this one after it.
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.tableView.backgroundView = _theme.look == SGTLookLucid ? SGTLucidPage() : nil;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    [self paint];
}

- (NSArray<UIView *> *)column {
    NSMutableArray<UIView *> *column = [NSMutableArray array];
    UIView *preview = SGTPreview(_theme);
    if (preview) [column addObject:[[SGTPanel alloc] initWithTheme:_theme title:@"Preview" options:nil body:preview]];
    for (SGTGroup *group in _theme.groups) [column addObject:[[SGTPanel alloc] initWithTheme:_theme title:group.title options:group.options body:nil]];
    BOOL used = [_theme.name isEqualToString:SGThemeInstalled()];
    if (_theme.note) [column addObject:[[SGTNote alloc] initWithTheme:_theme text:used ? _theme.note : @"This theme is not on. What you pick here is kept for when it is."]];
    SGTKey *key = [[SGTKey alloc] initWithFace:SGTFaceKey theme:_theme text:used ? @"Restart Spotify" : @"Use this theme"];
    NSString *name = _theme.name;
    key.onTap = ^{ if (used) SGRestartSpotify(); else SGUseTheme(name); };
    key.bounds = CGRectMake(0, 0, 100, 44);
    [column addObject:key];
    return column;
}

- (void)reset {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"Reset %@?", _theme.name]
        message:@"Every choice made for this theme goes back to how it came. Other themes keep theirs." preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Reset" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        SGResetThemeOptions(self.theme.name);
        [NSNotificationCenter.defaultCenter postNotificationName:SGTOptionChanged object:self.theme];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end

UIViewController *SGTPage(SGTTheme *theme) {
    if (theme.look == SGTLookPod) return SGTPodPage(theme);
    return [[SGTThemePage alloc] initWithTheme:theme];
}

#pragma mark - cards

// A theme's miniature with its name, a line about it, and two keys: side by side in the gallery, one over the other in
// the root's "Your theme".
@interface SGTCard : UIView
@property (nonatomic) BOOL ringed, root;
@end

@implementation SGTCard {
    UIView *_mini;
    NSString *_name, *_line;
    NSArray<SGTKey *> *_keys;
}
- (instancetype)initWithTheme:(SGTTheme *)theme name:(NSString *)name line:(NSString *)line keys:(NSArray<SGTKey *> *)keys {
    if (!(self = [super initWithFrame:CGRectMake(0, 0, 300, 174)])) return nil;
    _name = name;
    _line = line;
    _keys = keys;
    self.opaque = NO;
    self.contentMode = UIViewContentModeRedraw;
    _mini = theme ? SGTMiniature(theme) : nil;   // none: the card is its words
    if (_mini) [self addSubview:_mini];
    for (SGTKey *key in keys) [self addSubview:key];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat pad = (self.bounds.size.height - 150) / 2, W = self.bounds.size.width, x = (_mini ? pad + 104 + 14 : 20), foot = self.bounds.size.height - pad;
    _mini.frame = CGRectMake(pad, pad, 104, 150);
    CGFloat count = MAX(1, _keys.count), wide = self.root ? W - x - 14 : floor((W - x - 12 - 8 * (count - 1)) / count);
    [_keys enumerateObjectsUsingBlock:^(SGTKey *key, NSUInteger i, BOOL *stop) {
        key.frame = self.root ? CGRectMake(x, foot - 38 * (count - i) - 8 * (count - i - 1), wide, 38) : CGRectMake(x + i * (wide + 8), foot - 36, wide, 36);
    }];
}
- (void)drawRect:(CGRect)dirty {
    CGRect r = self.bounds;
    CGFloat pad = (r.size.height - 150) / 2, x = (_mini ? pad + 104 + 14 : 20), wide = r.size.width - x - 12;
    SGTRoundFill(r, 24, SGPagesLight() ? SGCardBackground() : SGTColour(self.root ? 0x23232A : 0x1C1C1E, 1));
    [[UIColor colorWithWhite:1 alpha:self.ringed ? 1 : 0.1] setStroke];
    UIBezierPath *edge = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(r, self.ringed ? 1 : 0.5, self.ringed ? 1 : 0.5) cornerRadius:23];
    edge.lineWidth = self.ringed ? 2 : 1;
    [edge stroke];
    UIColor *grey = SGTColour(0x98989F, 1);
    if (self.root) {
        SGTDraw(_line, CGRectMake(x, pad + 4, wide, 18), [UIFont systemFontOfSize:14], grey, NSTextAlignmentLeft);
        SGTDraw(_name, CGRectMake(x, pad + 23, wide, 32), [UIFont systemFontOfSize:25 weight:UIFontWeightBold], UIColor.whiteColor, NSTextAlignmentLeft);
        return;
    }
    SGTDraw(_name, CGRectMake(x, pad + 2, wide, 26), [UIFont systemFontOfSize:20 weight:UIFontWeightBold], UIColor.whiteColor, NSTextAlignmentLeft);
    [_line drawInRect:CGRectMake(x, pad + 31, wide, 62) withAttributes:@{NSFontAttributeName: [UIFont systemFontOfSize:14], NSForegroundColorAttributeName: grey}];
}
@end

static SGTKey *capsule(SGTFace face, NSString *text, NSString *spoken, void (^tap)(void)) {
    SGTKey *key = [[SGTKey alloc] initWithFace:face theme:nil text:text];
    key.accessibilityLabel = spoken;
    key.onTap = tap;
    return key;
}

#pragma mark - the gallery

@interface SGTGalleryPage : SGTColumn
@end

@implementation SGTGalleryPage
- (instancetype)init {
    if (!(self = [super init])) return nil;
    self.title = @"Themes";
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(rebuild) name:SGStyleDidReloadNotification object:nil];
    return self;
}
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}
- (NSArray<UIView *> *)column {
    NSMutableArray<UIView *> *cards = [NSMutableArray array];
    NSString *installed = SGThemeInstalled();
    for (SGTTheme *theme in SGTThemes()) {
        BOOL used = [theme.name isEqualToString:installed];
        SGTKey *use = capsule(used ? SGTFacePlain : SGTFaceFilled, used ? @"In use" : @"Use", [NSString stringWithFormat:used ? @"%@ is in use" : @"Use %@", theme.name], ^{ SGUseTheme(theme.name); });
        use.enabled = !used;
        NSMutableArray *keys = [NSMutableArray arrayWithObject:use];
        __weak SGTGalleryPage *weakSelf = self;
        if (theme.groups.count) [keys addObject:capsule(SGTFacePlain, @"Customize", [@"Customize " stringByAppendingString:theme.name], ^{
            SGTGalleryPage *page = weakSelf;
            if (page) SGShowPage(page, SGTPage(theme));
        })];
        SGTCard *card = [[SGTCard alloc] initWithTheme:theme name:theme.name line:theme.line keys:keys];
        card.ringed = used;
        [cards addObject:card];
    }
    return cards;
}
@end

UIViewController *SGTGallery(void) {
    return [SGTGalleryPage new];
}

#pragma mark - the root's header

@interface SGTRoot : UIView
@end

@implementation SGTRoot {
    UIView *_search;
    SGTCard *_card;
}
- (instancetype)initWithSearch:(UIView *)search {
    if (!(self = [super initWithFrame:CGRectMake(0, 0, 320, 56 + 182 + 6)])) return nil;
    _search = search;
    [self addSubview:search];
    [self show];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(show) name:SGStyleDidReloadNotification object:nil];
    return self;
}
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}
- (void)show {
    [_card removeFromSuperview];
    NSString *name = SGThemeInstalled() ?: @"No theme";
    SGTTheme *theme = SGTThemeNamed(name);
    __weak SGTRoot *weakSelf = self;
    NSMutableArray *keys = [NSMutableArray array];
    if (theme.groups.count) [keys addObject:capsule(SGTFaceFilled, @"Customize", [@"Customize " stringByAppendingString:name], ^{ SGShowPage(ownerOf(weakSelf), SGTPage(theme)); })];
    [keys addObject:capsule(theme.groups.count ? SGTFacePlain : SGTFaceFilled, @"Change theme", @"Change theme", ^{ SGShowPage(ownerOf(weakSelf), SGTGallery()); })];
    _card = [[SGTCard alloc] initWithTheme:theme name:name line:@"Your theme" keys:keys];
    _card.root = YES;
    [self addSubview:_card];
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width;
    _search.frame = CGRectMake(8, 0, W - 16, 56);
    _card.frame = CGRectMake(16, 60, W - 32, 182);
}
@end

UIView *SGTRootHeader(UIView *search) {
    return [[SGTRoot alloc] initWithSearch:search];
}
