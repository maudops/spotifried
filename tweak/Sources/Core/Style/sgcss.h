// The style engine's CSS subset, parsed in plain C so the same file runs in the tweak and on a PC, where
// harness/style-engine/cparse_check.py holds it to the Python prototype (sss/css.py) on every theme. The grammar
// is docs/style-engine-plan.md, "The CSS subset". Problems follow CSS: a bad declaration is dropped, a bad
// selector drops its rule, the rest of the sheet stands.
#ifndef SGCSS_H
#define SGCSS_H
#include <stddef.h>

typedef enum { SGCSS_EOF, SGCSS_IDENT, SGCSS_STRING, SGCSS_HASH, SGCSS_NUMBER, SGCSS_AT, SGCSS_OP } sgcss_kind;

typedef struct {
    sgcss_kind kind;
    char *text;
    int line, col;
} sgcss_token;

typedef struct {
    char *name;      // "id" or "class"
    char *op;        // = ^= $= *=
    char *value;
} sgcss_attr;

typedef struct {
    char *name;      // a registry name, or NULL for * and bare attributes/states
    sgcss_attr *attrs;
    int nattrs;
    char **states;
    int nstates;
} sgcss_compound;

typedef struct {
    sgcss_compound *compounds;   // right to left matching reads these from the end
    char *combinators;           // combinators[i] joins compounds[i] and compounds[i + 1]: ' ' or '>'
    int ncompounds;
    char *text;
    int line, col;
    int spec[3];                 // ids, attributes and states, names
} sgcss_selector;

typedef struct {
    char *prop;
    sgcss_token *value;
    int nvalue;
    int line, col;
} sgcss_decl;

typedef struct {
    sgcss_selector *selectors;
    int nselectors;
    sgcss_decl *decls;
    int ndecls;
    char **screens;
    int nscreens;
    char **conditions;           // "glass", "ios(26)", "media:prefers-reduced-motion"
    int nconditions;
    int order;
} sgcss_rule;

typedef struct {
    int line, col;
    int warning;                 // 0 error, 1 warning
    char *message;
} sgcss_problem;

typedef struct {
    char *path;
    int line;
} sgcss_import;

typedef struct {
    sgcss_rule *rules;
    int nrules;
    sgcss_decl *variables;       // later ones win
    int nvariables;
    sgcss_decl *palette;
    int npalette;
    sgcss_decl *fonts;           // pairs: font-family, src
    int nfonts;
    sgcss_import *imports;
    int nimports;
    sgcss_problem *problems;
    int nproblems;
} sgcss_sheet;

// `names` and `screens` are NULL-terminated lists; NULL skips that check.
sgcss_sheet *sgcss_parse(const char *source, size_t length, const char *const *names, const char *const *screens);
void sgcss_free(sgcss_sheet *sheet);
// Moves `from`'s rules (renumbered after `into`'s), variables, palette and fonts onto the end of `into`, then
// frees `from`. Problems and imports are not moved: report them per file before absorbing.
void sgcss_absorb(sgcss_sheet *into, sgcss_sheet *from);
int sgcss_errors(const sgcss_sheet *sheet);

#endif
