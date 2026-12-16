// Selector matching for the style engine, in plain C (docs/style-engine-plan.md, "Matching"). A port of
// harness/style-engine/sss/match.py: a view's registry names come from its class and accessibility id (cached
// per pair) and, for `within` matchers, its ancestors; rules are bucketed by the name or [id=] their last compound
// needs; a candidate is tested right to left. Views are reached through callbacks, so the same code runs on UIKit
// views in the tweak and on recorded trees in harness/style-engine/cmatch_check.py.
#ifndef SGMATCH_H
#define SGMATCH_H
#include "sgcss.h"
#include <stdint.h>

typedef enum { SGM_ID, SGM_ID_PREFIX, SGM_ID_SUFFIX, SGM_CLASS, SGM_CLASS_PREFIX, SGM_CLASS_CONTAINS } sgm_kind;

typedef struct {
    int element;
    sgm_kind kind;
    const char *value;
    int within;        // an element the view must be under, or -1
} sg_matcher;

enum { SGM_PLAYING = 1, SGM_SELECTED = 2, SGM_PRESSED = 4, SGM_FEATURED = 8 };

typedef struct {
    const char *(*cls)(void *view);
    const char *(*ident)(void *view);     // NULL when the view has none
    void *(*parent)(void *view);          // NULL at the window
    unsigned (*states)(void *view);       // SGM_ bits
} sgm_views;

typedef struct { uint64_t w[2]; } sgm_names;   // a bit per registry element (up to 128)

typedef struct {
    int rule, selector;                   // indexes into the sheet's rules and that rule's selectors
} sgm_hit;

typedef struct sgm_engine sgm_engine;

// The registry compiled in (sgregistry.inc), and an index of `sheet`'s rules (kept, not copied: free it after).
sgm_engine *sgm_new(const sgcss_sheet *sheet, const sgm_views *views);
void sgm_free(sgm_engine *engine);
const char *const *sgm_element_names(void);
const char *const *sgm_screen_names(void);
// The SGM_ states registry element `name` can take, or 0 (also for a name the registry lacks).
unsigned sgm_element_states(const char *name);
// The view controller classes that scope screen `name` (NULL-terminated; empty means everywhere), or NULL when the
// registry has no such screen.
const char *const *sgm_screen_controllers(const char *name);

sgm_names sgm_names_of(sgm_engine *engine, void *view);
// The rule/selector pairs that match `view`, in cascade order (specificity, then source order); returns how many,
// writing up to `max` into `out`.
int sgm_match(sgm_engine *engine, void *view, sgm_hit *out, int max);
// Counters for the harness and HomePerf: name lookups that missed the cache, selector tests made.
void sgm_counters(sgm_engine *engine, long *lookups, long *tests);

#endif
