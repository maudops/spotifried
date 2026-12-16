// The flex pass (docs/style-engine-plan.md, "Free layout (phase 5b)"): an element that sets `display: flex` has its
// named parts rearranged inside it, after Spotify's own layout pass, by a subset of CSS flexbox. Spotify still fills
// every label and image; only where each part's slot sits changes. Main thread only.
#import <UIKit/UIKit.h>

// The element's container properties: display ("flex" or nil to stop), flex-direction (row | column), align-items
// (start | center | end | stretch), justify-content (start | center | end | space-between), gap (NSNumber, pt).
// nil removes it; Spotify's next pass puts the parts back.
void SGFlexSetContainer(UIView *element, NSDictionary *config);
// A part's own: flex-grow, aspect-ratio (width / height), order, and position: absolute with top, right, bottom,
// left (NSNumbers, pt). An empty dictionary makes a registry-named part take part with no properties of its own.
void SGFlexSetItem(UIView *part, NSDictionary *config);
// The nearest flex container above `view` (or nil), for marking parts as they are styled.
UIView *SGFlexContainerAbove(UIView *view);
// Whether any element is a flex container now (so the engine skips the walk up otherwise).
BOOL SGFlexAnyContainer(void);
// What the flex pass has cost since launch: passes run and the time in them (for HomePerf).
void SGFlexCost(unsigned long *passes, double *seconds);
