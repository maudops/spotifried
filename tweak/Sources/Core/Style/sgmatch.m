// Plain C, named .m for the Makefile (see sgcss.m). A port of harness/style-engine/sss/match.py.
#include "sgmatch.h"
#include <stdlib.h>
#include <string.h>

#include "sgregistry.inc"

#define PUSH(arr, n, cap, item) do { if ((n) == (cap)) { (cap) = (cap) ? (cap) * 2 : 8; (arr) = realloc((arr), sizeof(*(arr)) * (cap)); } (arr)[(n)++] = (item); } while (0)

const char *const *sgm_element_names(void) { return SG_ELEMENT_NAMES; }
const char *const *sgm_screen_names(void) { return SG_SCREEN_NAMES; }
unsigned sgm_element_states(const char *name) {
    for (int i = 0; SG_ELEMENT_NAMES[i]; i++) if (!strcmp(SG_ELEMENT_NAMES[i], name)) return SG_ELEMENT_STATES[i];
    return 0;
}
const char *const *sgm_screen_controllers(const char *name) {
    for (int i = 0; SG_SCREEN_NAMES[i]; i++) if (!strcmp(SG_SCREEN_NAMES[i], name)) return SG_SCREEN_CONTROLLERS[i];
    return NULL;
}

static void set_bit(sgm_names *n, int i) { n->w[i >> 6] |= 1ULL << (i & 63); }
static int has_bit(const sgm_names *n, int i) { return (int)((n->w[i >> 6] >> (i & 63)) & 1); }
static int any_bit(const sgm_names *n) { return n->w[0] || n->w[1]; }

static uint64_t fnv(const char *s, uint64_t h) {
    for (; s && *s; s++) h = (h ^ (unsigned char)*s) * 1099511628211ULL;
    return h;
}

// What a (class, id) pair always answers to, and its `within` matchers still to check against the ancestors
typedef struct {
    char *cls, *ident;          // ident NULL for none
    int used;
    sgm_names plain;
    int *scoped;                // indexes into SG_MATCHERS
    int nscoped;
} cache_entry;

typedef struct {
    char *key;
    int *items;                 // selector refs: rule << 16 | selector
    int n, cap;
} id_bucket;

struct sgm_engine {
    const sgcss_sheet *sheet;
    sgm_views views;
    cache_entry *cache;
    int cache_cap, cache_used;
    int *by_name[SG_ELEMENT_COUNT];
    int by_name_n[SG_ELEMENT_COUNT], by_name_cap[SG_ELEMENT_COUNT];
    id_bucket *by_id;
    int by_id_cap, by_id_used;
    int *rest;
    int rest_n, rest_cap;
    int **compound_element;     // [rule << 16 | selector] -> element index per compound, -1 for none/unknown
    long lookups, tests;
    // Names worked out during the match that runs now (sgm_match): every selector with an ancestor part asks for the same
    // few ancestors again, and the tree does not change under it.
    struct { void *view; sgm_names names; } memo[64];
    int memo_n, matching;
};

static int test_value(sgm_kind kind, const char *value, const char *cls, const char *ident) {
    switch (kind) {
        case SGM_ID: return ident && !strcmp(ident, value);
        case SGM_ID_PREFIX: return ident && !strncmp(ident, value, strlen(value));
        case SGM_ID_SUFFIX: {
            if (!ident) return 0;
            size_t a = strlen(ident), b = strlen(value);
            return a >= b && !strcmp(ident + a - b, value);
        }
        case SGM_CLASS: return !strcmp(cls, value);
        case SGM_CLASS_PREFIX: return !strncmp(cls, value, strlen(value));
        case SGM_CLASS_CONTAINS: return strstr(cls, value) != NULL;
    }
    return 0;
}

static cache_entry *lookup(sgm_engine *e, const char *cls, const char *ident) {
    if (e->cache_used * 2 >= e->cache_cap) {
        int old_cap = e->cache_cap;
        cache_entry *old = e->cache;
        e->cache_cap = old_cap ? old_cap * 2 : 1024;
        e->cache = calloc(e->cache_cap, sizeof(cache_entry));
        e->cache_used = 0;
        for (int i = 0; i < old_cap; i++) {
            if (!old[i].used) continue;
            uint64_t h = fnv(old[i].ident ? old[i].ident : "\x01", fnv(old[i].cls, 1469598103934665603ULL));
            int k = (int)(h % (uint64_t)e->cache_cap);
            while (e->cache[k].used) k = (k + 1) % e->cache_cap;
            e->cache[k] = old[i];
            e->cache_used++;
        }
        free(old);
    }
    uint64_t h = fnv(ident ? ident : "\x01", fnv(cls, 1469598103934665603ULL));
    int k = (int)(h % (uint64_t)e->cache_cap);
    while (e->cache[k].used) {
        cache_entry *c = &e->cache[k];
        if (!strcmp(c->cls, cls) && ((!c->ident && !ident) || (c->ident && ident && !strcmp(c->ident, ident)))) return c;
        k = (k + 1) % e->cache_cap;
    }
    e->lookups++;
    cache_entry *c = &e->cache[k];
    c->used = 1;
    c->cls = strdup(cls);
    c->ident = ident ? strdup(ident) : NULL;
    int cap = 0;
    for (int m = 0; m < SG_MATCHER_COUNT; m++) {
        const sg_matcher *mt = &SG_MATCHERS[m];
        if (!test_value(mt->kind, mt->value, cls, ident)) continue;
        if (mt->within < 0) set_bit(&c->plain, mt->element);
        else PUSH(c->scoped, c->nscoped, cap, m);
    }
    e->cache_used++;
    return c;
}

static sgm_names names_afresh(sgm_engine *e, void *view);

sgm_names sgm_names_of(sgm_engine *e, void *view) {
    if (!e->matching) return names_afresh(e, view);
    for (int i = 0; i < e->memo_n; i++) if (e->memo[i].view == view) return e->memo[i].names;
    sgm_names names = names_afresh(e, view);
    if (e->memo_n < 64) {
        e->memo[e->memo_n].view = view;
        e->memo[e->memo_n++].names = names;
    }
    return names;
}

static sgm_names names_afresh(sgm_engine *e, void *view) {
    const char *cls = e->views.cls(view);
    cache_entry *c = lookup(e, cls ? cls : "", e->views.ident(view));
    sgm_names names = c->plain;
    int nscoped = c->nscoped;
    int *scoped = nscoped ? memcpy(malloc(sizeof(int) * nscoped), c->scoped, sizeof(int) * nscoped) : NULL;
    // (copied: the walk below may grow the cache and move this entry)
    for (int i = 0; i < nscoped; i++) {
        const sg_matcher *mt = &SG_MATCHERS[scoped[i]];
        if (has_bit(&names, mt->element)) continue;
        for (void *a = e->views.parent(view); a; a = e->views.parent(a)) {
            sgm_names up = sgm_names_of(e, a);
            if (has_bit(&up, mt->within)) {
                set_bit(&names, mt->element);
                break;
            }
        }
    }
    free(scoped);
    return names;
}

static int element_index(const char *name) {
    for (int i = 0; SG_ELEMENT_NAMES[i]; i++) if (!strcmp(SG_ELEMENT_NAMES[i], name)) return i;
    return -1;
}

static id_bucket *id_slot(sgm_engine *e, const char *key, int create) {
    if (!e->by_id_cap) {
        if (!create) return NULL;
        e->by_id_cap = 256;
        e->by_id = calloc(e->by_id_cap, sizeof(id_bucket));
    }
    int k = (int)(fnv(key, 1469598103934665603ULL) % (uint64_t)e->by_id_cap);
    while (e->by_id[k].key) {
        if (!strcmp(e->by_id[k].key, key)) return &e->by_id[k];
        k = (k + 1) % e->by_id_cap;
    }
    // full (a theme naming more than 192 exact ids): the caller files the selector with the catch-alls instead
    if (!create || e->by_id_used >= e->by_id_cap * 3 / 4) return NULL;
    e->by_id_used++;
    e->by_id[k].key = strdup(key);
    return &e->by_id[k];
}

sgm_engine *sgm_new(const sgcss_sheet *sheet, const sgm_views *views) {
    sgm_engine *e = calloc(1, sizeof(sgm_engine));
    e->sheet = sheet;
    e->views = *views;
    e->compound_element = calloc(sheet->nrules ? sheet->nrules : 1, sizeof(int *));
    for (int r = 0; r < sheet->nrules; r++) {
        const sgcss_rule *rule = &sheet->rules[r];
        int total = 0;
        for (int s = 0; s < rule->nselectors; s++) total += rule->selectors[s].ncompounds;
        e->compound_element[r] = malloc(sizeof(int) * (total ? total : 1));
        int at = 0;
        for (int s = 0; s < rule->nselectors; s++) {
            const sgcss_selector *sel = &rule->selectors[s];
            for (int c = 0; c < sel->ncompounds; c++) {
                e->compound_element[r][at++] = sel->compounds[c].name ? element_index(sel->compounds[c].name) : -1;
            }
            const sgcss_compound *last = &sel->compounds[sel->ncompounds - 1];
            int ref = r << 16 | s;
            const char *exact = NULL;
            for (int a = 0; a < last->nattrs; a++) {
                if (!strcmp(last->attrs[a].name, "id") && !strcmp(last->attrs[a].op, "=")) { exact = last->attrs[a].value; break; }
            }
            if (last->name) {
                int el = element_index(last->name);
                if (el >= 0) PUSH(e->by_name[el], e->by_name_n[el], e->by_name_cap[el], ref);
            } else if (exact && id_slot(e, exact, 1)) {
                id_bucket *b = id_slot(e, exact, 1);
                PUSH(b->items, b->n, b->cap, ref);
            } else {
                PUSH(e->rest, e->rest_n, e->rest_cap, ref);
            }
        }
    }
    return e;
}

// The element of compound `c` of selector `s` in rule `r`
static int compound_el(sgm_engine *e, int r, int s, int c) {
    const sgcss_rule *rule = &e->sheet->rules[r];
    int at = 0;
    for (int k = 0; k < s; k++) at += rule->selectors[k].ncompounds;
    return e->compound_element[r][at + c];
}

static int compound_matches(sgm_engine *e, const sgcss_compound *comp, int el, void *view, const sgm_names *names) {
    if (comp->name && (el < 0 || !has_bit(names, el))) return 0;
    // `*` and bare states reach only views the registry names, never Spotify's plumbing
    if (!comp->name && !comp->nattrs && !any_bit(names)) return 0;
    for (int a = 0; a < comp->nattrs; a++) {
        const sgcss_attr *at = &comp->attrs[a];
        int is_id = !strcmp(at->name, "id");
        const char *subject = is_id ? e->views.ident(view) : e->views.cls(view);
        if (!subject) return 0;
        sgm_kind kind;
        if (!strcmp(at->op, "=")) kind = is_id ? SGM_ID : SGM_CLASS;
        else if (!strcmp(at->op, "^=")) kind = is_id ? SGM_ID_PREFIX : SGM_CLASS_PREFIX;
        else if (!strcmp(at->op, "$=")) kind = SGM_ID_SUFFIX;
        else kind = SGM_CLASS_CONTAINS;
        int ok;
        if (kind == SGM_ID_SUFFIX && !is_id) {
            size_t x = strlen(subject), y = strlen(at->value);
            ok = x >= y && !strcmp(subject + x - y, at->value);
        } else if (kind == SGM_CLASS_CONTAINS) {
            ok = strstr(subject, at->value) != NULL;
        } else {
            ok = test_value(kind, at->value, subject, subject);
        }
        if (!ok) return 0;
    }
    if (comp->nstates) {
        unsigned have = e->views.states ? e->views.states(view) : 0;
        for (int s = 0; s < comp->nstates; s++) {
            const char *st = comp->states[s];
            unsigned bit = !strcmp(st, "playing") ? SGM_PLAYING : !strcmp(st, "selected") ? SGM_SELECTED : !strcmp(st, "pressed") ? SGM_PRESSED : !strcmp(st, "featured") ? SGM_FEATURED : 0;
            if (!bit || !(have & bit)) return 0;   // :root never matches a view
        }
    }
    return 1;
}

static int selector_matches(sgm_engine *e, int r, int s, void *view, const sgm_names *names) {
    const sgcss_selector *sel = &e->sheet->rules[r].selectors[s];
    int last = sel->ncompounds - 1;
    if (!compound_matches(e, &sel->compounds[last], compound_el(e, r, s, last), view, names)) return 0;
    void *cur = view;
    for (int k = last - 1; k >= 0; k--) {
        const sgcss_compound *comp = &sel->compounds[k];
        int el = compound_el(e, r, s, k);
        if (sel->combinators[k] == '>') {
            cur = e->views.parent(cur);
            if (!cur) return 0;
            sgm_names up = sgm_names_of(e, cur);
            if (!compound_matches(e, comp, el, cur, &up)) return 0;
        } else {
            void *a = e->views.parent(cur);
            while (a) {
                sgm_names up = sgm_names_of(e, a);
                if (compound_matches(e, comp, el, a, &up)) break;
                a = e->views.parent(a);
            }
            if (!a) return 0;
            cur = a;
        }
    }
    return 1;
}

static const sgcss_sheet *sort_sheet;
static int by_cascade(const void *pa, const void *pb) {
    const sgm_hit *a = pa, *b = pb;
    const int *x = sort_sheet->rules[a->rule].selectors[a->selector].spec;
    const int *y = sort_sheet->rules[b->rule].selectors[b->selector].spec;
    for (int i = 0; i < 3; i++) if (x[i] != y[i]) return x[i] - y[i];
    int ox = sort_sheet->rules[a->rule].order, oy = sort_sheet->rules[b->rule].order;
    if (ox != oy) return ox - oy;
    return a->selector - b->selector;
}

static void try_refs(sgm_engine *e, const int *refs, int n, void *view, const sgm_names *names, sgm_hit **hits, int *nhits, int *cap) {
    for (int i = 0; i < n; i++) {
        int r = refs[i] >> 16, s = refs[i] & 0xFFFF;
        e->tests++;
        if (selector_matches(e, r, s, view, names)) {
            sgm_hit h = {r, s};
            PUSH(*hits, *nhits, *cap, h);
        }
    }
}

int sgm_match(sgm_engine *e, void *view, sgm_hit *out, int max) {
    e->matching = 1;
    e->memo_n = 0;
    sgm_names names = sgm_names_of(e, view);
    sgm_hit *hits = NULL;
    int nhits = 0, cap = 0;
    for (int el = 0; el < SG_ELEMENT_COUNT; el++) {
        if (e->by_name_n[el] && has_bit(&names, el)) try_refs(e, e->by_name[el], e->by_name_n[el], view, &names, &hits, &nhits, &cap);
    }
    const char *ident = e->views.ident(view);
    if (ident) {
        id_bucket *b = id_slot(e, ident, 0);
        if (b) try_refs(e, b->items, b->n, view, &names, &hits, &nhits, &cap);
    }
    try_refs(e, e->rest, e->rest_n, view, &names, &hits, &nhits, &cap);
    e->matching = 0;
    sort_sheet = e->sheet;
    if (nhits > 1) qsort(hits, nhits, sizeof(sgm_hit), by_cascade);
    for (int i = 0; i < nhits && i < max; i++) out[i] = hits[i];
    free(hits);
    return nhits;
}

void sgm_counters(sgm_engine *e, long *lookups, long *tests) {
    if (lookups) *lookups = e->lookups;
    if (tests) *tests = e->tests;
}

void sgm_free(sgm_engine *e) {
    if (!e) return;
    for (int i = 0; i < e->cache_cap; i++) {
        if (!e->cache[i].used) continue;
        free(e->cache[i].cls);
        free(e->cache[i].ident);
        free(e->cache[i].scoped);
    }
    free(e->cache);
    for (int i = 0; i < SG_ELEMENT_COUNT; i++) free(e->by_name[i]);
    for (int i = 0; i < e->by_id_cap; i++) { free(e->by_id[i].key); free(e->by_id[i].items); }
    free(e->by_id);
    free(e->rest);
    for (int r = 0; r < e->sheet->nrules; r++) free(e->compound_element[r]);
    free(e->compound_element);
    free(e);
}
