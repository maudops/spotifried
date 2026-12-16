#import "SGFlex.h"
#import "Core/SGLog.h"
#import "SGStyle.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <mach/mach_time.h>

// Where it runs. A part moves by its slot: its ancestor that is a direct child of the content row, the nearest view
// holding every part (a tile's artwork is an Encore.ImageView inside an anonymous 36 pt box, and the box moves;
// trees, 2026-11-26). The content row is given a subclass of its own class at runtime (the way KVO and
// Redesigned/Kit/SGRRegrid.m do it) whose layoutSubviews runs Spotify's pass and then this one, so the frames are
// written after every Auto Layout solve and hold until the next. Nothing is rebuilt; parts never leave the element.

static char kContainerKey, kItemKey, kRowKey, kWantedKey, kWantedRowKey, kFillKey, kOverlayKey, kAlphaKey;
static NSUInteger sg_containers;
static unsigned long sg_passes;
static uint64_t sg_ticks;

BOOL SGFlexAnyContainer(void) { return sg_containers > 0; }

void SGFlexCost(unsigned long *passes, double *seconds) {
    static mach_timebase_info_data_t base;
    if (!base.denom) mach_timebase_info(&base);
    if (passes) *passes = sg_passes;
    if (seconds) *seconds = (double)sg_ticks * base.numer / base.denom / 1e9;
}

UIView *SGFlexContainerAbove(UIView *view) {
    int depth = 0;
    for (UIView *v = view.superview; v && depth < 14; v = v.superview, depth++) {
        if (objc_getAssociatedObject(v, &kContainerKey)) return v;
    }
    return nil;
}

static void flexLayout(UIView *row);
static void adopt(UIView *view);

#pragma mark - The content row's subclass

// The class the view had before adopt(): the superclass of our SGFlex_ class, wherever that sits in the chain. KVO
// may subclass an adopted view again (NSKVONotifying_SGFlex_X, seen on the phone 2026-11-28); taking the plain
// superclass of the view's class would then find SGFlex_X itself and call this pass forever.
static Class originalClass(id self) {
    for (Class c = object_getClass(self); c; c = class_getSuperclass(c)) {
        if (strncmp(class_getName(c), "SGFlex_", 7) == 0) return class_getSuperclass(c);
    }
    return class_getSuperclass(object_getClass(self));
}

static Class shownClass(id self, SEL _cmd) {
    return originalClass(self);
}

// A part's wanted frame (in its row's coordinates), put back after its superview's own pass: the views below the row
// lay out after it and each reapplies Spotify's solve to its children (0.89.0: the tile's title went back to 0 wide).
static void reapplyParts(UIView *view) {
    for (UIView *sub in view.subviews) {
        // a label inside a label (SPTEncoreLabel's own UILabel) fills its parent
        if (objc_getAssociatedObject(sub, &kFillKey)) continue;   // held by its transform
        NSValue *wanted = objc_getAssociatedObject(sub, &kWantedKey);
        UIView *row = objc_getAssociatedObject(sub, &kWantedRowKey);
        if (!wanted || !row) continue;
        CGRect frame = [row convertRect:wanted.CGRectValue toView:view];
        if (!CGRectEqualToRect(sub.frame, frame)) sub.frame = frame;
    }
}

static void flexLayoutSubviews(UIView *self, SEL _cmd) {
    Class original = originalClass(self);
    void (*super_)(id, SEL) = (void (*)(id, SEL))class_getMethodImplementation(original, _cmd);
    super_(self, _cmd);
    flexLayout(self);
    reapplyParts(self);
}

static void adopt(UIView *row) {
    if (!row) return;
    Class cls = object_getClass(row);
    NSString *name = NSStringFromClass(cls);
    if ([name hasPrefix:@"SGFlex_"]) return;
    for (Class c = cls; c; c = class_getSuperclass(c)) if (strncmp(class_getName(c), "SGFlex_", 7) == 0) return;   // under KVO's class
    // a view KVO already subclassed is left alone: swapping its class under KVO breaks the observers' bookkeeping
    if ([name hasPrefix:@"NSKVONotifying_"]) {
        static BOOL logged;
        if (!logged) SGLog(@"flex: %@ is observed (KVO); its parts keep Spotify's layout", name);
        logged = YES;
        return;
    }
    NSString *subName = [@"SGFlex_" stringByAppendingString:name];
    Class sub = NSClassFromString(subName);
    if (!sub) {
        sub = objc_allocateClassPair(cls, subName.UTF8String, 0);
        if (!sub) {
            SGLog(@"flex: cannot subclass %@", name);
            return;
        }
        class_addMethod(sub, @selector(layoutSubviews), (IMP)flexLayoutSubviews, "v@:");
        class_addMethod(sub, @selector(class), (IMP)shownClass, "#@:");
        objc_registerClassPair(sub);
    }
    object_setClass(row, sub);
}

#pragma mark - Parts, slots and the pass

static void collectParts(UIView *view, NSMutableArray<UIView *> *parts, int depth) {
    if (depth > 12) return;
    for (UIView *sub in view.subviews) {
        if (objc_getAssociatedObject(sub, &kItemKey)) [parts addObject:sub];
        collectParts(sub, parts, depth + 1);
    }
}

static UIView *commonAncestor(NSArray<UIView *> *views, UIView *limit) {
    UIView *row = views.firstObject.superview;
    for (UIView *v in views) {
        while (row && row != limit && ![v isDescendantOfView:row]) row = row.superview;
    }
    return row;
}

static UIView *slotOf(UIView *part, UIView *row) {
    UIView *v = part;
    while (v && v.superview != row) v = v.superview;
    return v;
}

static CGFloat num(NSDictionary *d, NSString *k, CGFloat fallback) {
    NSNumber *n = d[k];
    return n ? n.doubleValue : fallback;
}

static void flexLayout(UIView *row) {
    UIView *element = objc_getAssociatedObject(row, &kRowKey);
    NSDictionary *config = objc_getAssociatedObject(element, &kContainerKey);
    if (!element || !config) return;
    uint64_t start = mach_absolute_time();
    NSMutableArray<UIView *> *parts = [NSMutableArray array];
    collectParts(element, parts, 0);
    // a slot per part; a slot holding several parts takes the first part's properties
    NSMutableArray<UIView *> *slots = [NSMutableArray array];
    NSMutableArray<NSDictionary *> *items = [NSMutableArray array];
    NSMutableArray<UIView *> *absoluteParts = [NSMutableArray array];
    for (UIView *part in parts) {
        UIView *slot = slotOf(part, row);
        if (!slot || slot == row) continue;
        NSDictionary *item = objc_getAssociatedObject(part, &kItemKey);
        // position: absolute moves the part alone, never a slot it shares with parts in the flow (a tile's play
        // indicator sits inside its title's column: moving the slot carried the title off with it, 0.89.0)
        if ([item[@"position"] isEqualToString:@"absolute"]) {
            [absoluteParts addObject:part];
            continue;
        }
        NSUInteger at = [slots indexOfObjectIdenticalTo:slot];
        if (at == NSNotFound) {
            [slots addObject:slot];
            [items addObject:item ?: @{}];
        } else if (!items[at].count && item.count) {
            items[at] = item;
        }
    }
    if (!slots.count && !absoluteParts.count) return;
    BOOL column = [config[@"flex-direction"] isEqualToString:@"column"];
    NSString *align = config[@"align-items"] ?: @"stretch", *justify = config[@"justify-content"] ?: @"start";
    CGFloat gap = num(config, @"gap", 0);
    CGRect box = row.bounds;
    CGFloat mainSize = column ? box.size.height : box.size.width, crossSize = column ? box.size.width : box.size.height;

    // in-flow items in `order`, absolute ones apart
    NSMutableArray<NSNumber *> *flow = [NSMutableArray array];
    for (NSUInteger i = 0; i < slots.count; i++) [flow addObject:@(i)];
    [flow sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(NSNumber *a, NSNumber *b) {
        CGFloat oa = num(items[a.unsignedIntegerValue], @"order", 0), ob = num(items[b.unsignedIntegerValue], @"order", 0);
        return oa < ob ? NSOrderedAscending : oa > ob ? NSOrderedDescending : NSOrderedSame;
    }];

    // main sizes: Spotify's, grown by flex-grow into the free room
    NSUInteger n = flow.count;
    CGFloat mains[n], crosses[n], grow = 0, used = gap * (n ? n - 1 : 0);
    for (NSUInteger k = 0; k < n; k++) {
        UIView *slot = slots[flow[k].unsignedIntegerValue];
        NSDictionary *item = items[flow[k].unsignedIntegerValue];
        mains[k] = column ? slot.bounds.size.height : slot.bounds.size.width;
        crosses[k] = [align isEqualToString:@"stretch"] ? crossSize : (column ? slot.bounds.size.width : slot.bounds.size.height);
        // Spotify sized the slot for its own arrangement (a tile's title column is 0 wide once the artwork takes the
        // row, 0.89.0): a slot without an aspect-ratio is measured again across the row's cross size
        if (num(item, @"aspect-ratio", 0) <= 0) {
            // text is measured by its labels at the row's cross size: the slot's own Auto Layout content keeps
            // Spotify's solve (0 wide) whatever frame the slot is given, so asking the slot to fit gives that back
            CGFloat fitMain = 0;
            for (UIView *part in parts) {
                if (slotOf(part, row) != slot || ![part isKindOfClass:UILabel.class]) continue;
                CGSize fit = [part sizeThatFits:column ? CGSizeMake(crossSize, CGFLOAT_MAX) : CGSizeMake(CGFLOAT_MAX, crossSize)];
                fitMain = MAX(fitMain, column ? fit.height : fit.width);
            }
            if (fitMain > 0.5) mains[k] = fitMain;
            if (crosses[k] < 0.5) crosses[k] = crossSize;
        }
        grow += MAX(0, num(item, @"flex-grow", 0));
        used += mains[k];
    }
    CGFloat free = mainSize - used;
    for (NSUInteger k = 0; k < n; k++) {
        NSDictionary *item = items[flow[k].unsignedIntegerValue];
        CGFloat g = MAX(0, num(item, @"flex-grow", 0));
        if (grow > 0 && free > 0 && g > 0) mains[k] += free * g / grow;
        CGFloat ratio = num(item, @"aspect-ratio", 0);   // width / height
        if (ratio > 0) {
            // the cross size follows the main size, kept inside the row; if it would not fit, the main gives way
            CGFloat cross = column ? mains[k] * ratio : mains[k] / ratio;
            if (cross > crossSize) {
                cross = crossSize;
                mains[k] = column ? cross / ratio : cross * ratio;
            }
            crosses[k] = cross;
        }
    }
    used = gap * (n ? n - 1 : 0);
    for (NSUInteger k = 0; k < n; k++) used += mains[k];
    CGFloat leftover = MAX(0, mainSize - used), pos = 0, between = gap;
    if ([justify isEqualToString:@"center"]) pos = leftover / 2;
    else if ([justify isEqualToString:@"end"]) pos = leftover;
    else if ([justify isEqualToString:@"space-between"] && n > 1) between = gap + leftover / (n - 1);
    for (NSUInteger k = 0; k < n; k++) {
        UIView *slot = slots[flow[k].unsignedIntegerValue];
        CGFloat crossPos = 0;
        if ([align isEqualToString:@"center"]) crossPos = (crossSize - crosses[k]) / 2;
        else if ([align isEqualToString:@"end"]) crossPos = crossSize - crosses[k];
        CGRect frame = column ? CGRectMake(crossPos, pos, crosses[k], mains[k]) : CGRectMake(pos, crossPos, mains[k], crosses[k]);
        if (!CGRectEqualToRect(slot.frame, frame)) slot.frame = frame;
        pos += mains[k] + between;
    }
    // a part with properties of its own fills its slot (the tile's Encore.ImageView kept Spotify's 100 x 150 inside a
    // square box, 0.89.0)
    // Parts with properties of their own fill their slot (the tile's image in its box), also after the box's own pass.
    // Text is drawn by an overlay label of the engine's at its slot's place, Spotify's own faded to 0: a title sits in
    // Auto Layout stacks Spotify observes (KVO), which put every frame written there back (0.89.0, phone).
    for (UIView *part in parts) {
        NSDictionary *item = objc_getAssociatedObject(part, &kItemKey);
        UIView *slot = slotOf(part, row);
        if (!slot || slot == part || [item[@"position"] isEqualToString:@"absolute"]) continue;
        BOOL text = [part isKindOfClass:UILabel.class] || [NSStringFromClass(part.class) containsString:@"Label"];
        if (text) {
            // only the outermost text part of a slot (an SPTEncoreLabel, not its own UILabel)
            BOOL nested = NO;
            for (UIView *up = part.superview; up && up != slot; up = up.superview) {
                if ([parts indexOfObjectIdenticalTo:up] != NSNotFound) nested = YES;
            }
            if (nested) continue;
            UILabel *source = [part isKindOfClass:UILabel.class] ? (UILabel *)part : nil;
            if (!source) for (UIView *sub in part.subviews) if ([sub isKindOfClass:UILabel.class]) source = (UILabel *)sub;
            if (!source) continue;
            UILabel *overlay = objc_getAssociatedObject(part, &kOverlayKey);
            if (!overlay) {
                overlay = [UILabel new];
                overlay.isAccessibilityElement = NO;
                overlay.userInteractionEnabled = NO;
                objc_setAssociatedObject(part, &kOverlayKey, overlay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                objc_setAssociatedObject(part, &kAlphaKey, @(part.alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            if (overlay.superview != row) [row addSubview:overlay];
            if (![overlay.attributedText isEqualToAttributedString:source.attributedText]) overlay.attributedText = source.attributedText;
            overlay.numberOfLines = source.numberOfLines ?: 2;
            overlay.lineBreakMode = source.lineBreakMode;
            overlay.textAlignment = [align isEqualToString:@"center"] ? NSTextAlignmentCenter : [align isEqualToString:@"end"] ? NSTextAlignmentRight : NSTextAlignmentLeft;
            if (!CGRectEqualToRect(overlay.frame, slot.frame)) overlay.frame = slot.frame;
            if (part.alpha != 0) part.alpha = 0;
            continue;
        }
        if (!item.count) continue;
        // covers its slot by a transform, which Auto Layout never resets (its frame is put back by observed boxes):
        // scaled to fill (aspect fill) and centred on the slot
        CGSize own = part.bounds.size;
        if (own.width < 1 || own.height < 1 || !part.superview) continue;
        CGRect target = [slot convertRect:slot.bounds toView:part.superview];
        CGFloat scale = MAX(target.size.width / own.width, target.size.height / own.height);
        CGPoint center = part.center, want = CGPointMake(CGRectGetMidX(target), CGRectGetMidY(target));
        CGAffineTransform t = CGAffineTransformConcat(CGAffineTransformMakeScale(scale, scale), CGAffineTransformMakeTranslation(want.x - center.x, want.y - center.y));
        if (!CGAffineTransformEqualToTransform(part.transform, t)) part.transform = t;
        objc_setAssociatedObject(part, &kFillKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    // position: absolute, the part at its own size from the row's edges, written in its superview's coordinates
    for (UIView *part in absoluteParts) {
        NSDictionary *item = objc_getAssociatedObject(part, &kItemKey);
        CGSize size = part.bounds.size;
        CGFloat x = item[@"left"] ? num(item, @"left", 0) : item[@"right"] ? box.size.width - size.width - num(item, @"right", 0) : 0;
        CGFloat y = item[@"top"] ? num(item, @"top", 0) : item[@"bottom"] ? box.size.height - size.height - num(item, @"bottom", 0) : 0;
        CGRect inRow = CGRectMake(x, y, size.width, size.height);
        CGRect frame = part.superview ? [row convertRect:inRow toView:part.superview] : inRow;
        if (!CGRectEqualToRect(part.frame, frame)) part.frame = frame;
    }
    sg_passes++;
    sg_ticks += mach_absolute_time() - start;
}

#pragma mark - Setting

// Every registry-named view inside the element takes part, whenever it was styled: Spotify names a tile as it
// configures the cell, after its title was already in the window and styled (0.89.0: the title was left out).
static void markParts(UIView *view, int depth) {
    if (depth > 12) return;
    for (UIView *sub in view.subviews) {
        if (!objc_getAssociatedObject(sub, &kItemKey) && SGStyleIsNamed(sub)) objc_setAssociatedObject(sub, &kItemKey, @{}, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        markParts(sub, depth + 1);
    }
}

static void install(UIView *element) {
    markParts(element, 0);
    NSMutableArray<UIView *> *parts = [NSMutableArray array];
    collectParts(element, parts, 0);
    if (!parts.count) return;
    UIView *row = commonAncestor(parts, element);
    if (parts.count == 1) row = parts.firstObject.superview;
    if (!row || ![row isDescendantOfView:element]) return;
    if (objc_getAssociatedObject(row, &kRowKey) != element) objc_setAssociatedObject(row, &kRowKey, element, OBJC_ASSOCIATION_ASSIGN);
    adopt(row);
    static NSUInteger logged;
    if (logged++ < 3) {
        NSMutableArray *names = [NSMutableArray array];
        for (UIView *p in parts) [names addObject:p.accessibilityIdentifier.length ? p.accessibilityIdentifier : NSStringFromClass(p.class)];
        SGLog(@"flex: %@ lays out %lu parts in %@ (%@): %@", element.accessibilityIdentifier ?: NSStringFromClass(element.class), (unsigned long)parts.count,
              NSStringFromClass(object_getClass(row)), NSStringFromCGRect(row.bounds), [names componentsJoinedByString:@", "]);
    }
    [row setNeedsLayout];
}

void SGFlexSetContainer(UIView *element, NSDictionary *config) {
    BOOL had = objc_getAssociatedObject(element, &kContainerKey) != nil;
    BOOL wants = [config[@"display"] isEqualToString:@"flex"];
    if (!wants) {
        if (had) {
            objc_setAssociatedObject(element, &kContainerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            sg_containers--;
            // the overlays go and Spotify's text comes back; Spotify's next pass puts the slots back
            NSMutableArray<UIView *> *parts = [NSMutableArray array];
            collectParts(element, parts, 0);
            for (UIView *part in parts) {
                UILabel *overlay = objc_getAssociatedObject(part, &kOverlayKey);
                NSNumber *alpha = objc_getAssociatedObject(part, &kAlphaKey);
                [overlay removeFromSuperview];
                if (alpha) part.alpha = alpha.doubleValue;
                if (objc_getAssociatedObject(part, &kFillKey)) part.transform = CGAffineTransformIdentity;
                objc_setAssociatedObject(part, &kFillKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                objc_setAssociatedObject(part, &kOverlayKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                objc_setAssociatedObject(part, &kAlphaKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            [element setNeedsLayout];
        }
        return;
    }
    if (!had) sg_containers++;
    objc_setAssociatedObject(element, &kContainerKey, config, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    // the parts are styled as they enter the window, after their element: settle once they have
    dispatch_async(dispatch_get_main_queue(), ^{ install(element); });
}

void SGFlexSetItem(UIView *part, NSDictionary *config) {
    if ([objc_getAssociatedObject(part, &kItemKey) isEqual:config]) return;
    objc_setAssociatedObject(part, &kItemKey, config, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIView *element = SGFlexContainerAbove(part);
    if (element) dispatch_async(dispatch_get_main_queue(), ^{ install(element); });
}
