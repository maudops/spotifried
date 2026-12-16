// Plain C (no Objective-C), named .m only because the tweak's Makefile compiles .m, .x and .swift. The harness
// builds it as C: harness/style-engine/cparse_check.py. A port of harness/style-engine/sss/css.py, message for
// message, so the two can be diffed on every theme.
#include "sgcss.h"
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <ctype.h>

#define PUSH(arr, n, item) do { (arr) = realloc((arr), sizeof(*(arr)) * ((n) + 1)); (arr)[(n)++] = (item); } while (0)

static const char *const STATES[] = {"playing", "selected", "pressed", "featured", "root", NULL};
static const char *const SUPPORTS[] = {"glass", "backdrop", NULL};
static const char *const MEDIA[] = {"prefers-reduced-motion", "prefers-reduced-transparency", "prefers-contrast:more", "bold-text", NULL};
static const char *const PALETTE_ROLES[] = {"base", "surface", "surface-raised", "text-secondary", "destructive", "green", "text", NULL};

static char *dupn(const char *s, size_t n) {
    char *d = malloc(n + 1);
    memcpy(d, s, n);
    d[n] = 0;
    return d;
}
static char *dup(const char *s) { return dupn(s, strlen(s)); }

static int in_list(const char *const *list, const char *s) {
    if (!list) return 1;
    for (; *list; list++) if (!strcmp(*list, s)) return 1;
    return 0;
}

// Python's repr() of a plain string: single quotes unless it holds one
static char *repr(const char *s) {
    size_t n = strlen(s);
    char *out = malloc(n + 3);
    char q = strchr(s, '\'') && !strchr(s, '"') ? '"' : '\'';
    out[0] = q;
    memcpy(out + 1, s, n);
    out[n + 1] = q;
    out[n + 2] = 0;
    return out;
}

static int cmp_str(const void *a, const void *b) { return strcmp(*(char *const *)a, *(char *const *)b); }

// ", ".join(sorted(list))
static char *joined_sorted(const char *const *list) {
    int n = 0;
    while (list[n]) n++;
    const char **copy = malloc(sizeof(char *) * (n ? n : 1));
    memcpy(copy, list, sizeof(char *) * n);
    qsort(copy, n, sizeof(char *), cmp_str);
    size_t len = 1;
    for (int i = 0; i < n; i++) len += strlen(copy[i]) + 2;
    char *out = malloc(len);
    out[0] = 0;
    for (int i = 0; i < n; i++) {
        if (i) strcat(out, ", ");
        strcat(out, copy[i]);
    }
    free(copy);
    return out;
}

// Tokens

typedef struct {
    sgcss_token *toks;
    int n, i;
    sgcss_sheet *sheet;
    const char *const *names;
    const char *const *screens;
    int order;
} parser;

static void problem(sgcss_sheet *sheet, int line, int col, int warning, const char *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    char buf[1024];
    vsnprintf(buf, sizeof buf, fmt, ap);
    va_end(ap);
    sgcss_problem p = {line, col, warning, dup(buf)};
    PUSH(sheet->problems, sheet->nproblems, p);
}

static int is_ident_start(char c) { return isalpha((unsigned char)c) || c == '_'; }
static int is_ident_char(char c) { return isalnum((unsigned char)c) || c == '_' || c == '-'; }

// The length of the match of each token pattern at s (0: no match), in sss/css.py's order
static size_t match_comment(const char *s, const char *end) {
    if (end - s < 2 || s[0] != '/' || s[1] != '*') return 0;
    for (const char *p = s + 2; p + 1 < end; p++) if (p[0] == '*' && p[1] == '/') return p + 2 - s;
    return 0;
}
static size_t match_string(const char *s, const char *end) {
    if (*s != '"' && *s != '\'') return 0;
    char q = *s;
    for (const char *p = s + 1; p < end; p++) {
        if (*p == '\n') return 0;
        if (*p == '\\') {
            if (p + 1 >= end || p[1] == '\n') return 0;   // \. does not cross a line in the Python pattern either
            p++;
            continue;
        }
        if (*p == q) return p + 1 - s;
    }
    return 0;
}
static size_t match_hash(const char *s, const char *end) {
    if (*s != '#') return 0;
    const char *p = s + 1;
    while (p < end && (isalnum((unsigned char)*p) || *p == '_' || *p == '.' || *p == '-')) p++;
    return p - s > 1 ? (size_t)(p - s) : 0;
}
static size_t match_number(const char *s, const char *end) {
    const char *p = s;
    if (p < end && (*p == '+' || *p == '-')) p++;
    const char *digits = p;
    while (p < end && isdigit((unsigned char)*p)) p++;
    int before = (int)(p - digits);
    if (p < end && *p == '.') {
        const char *frac = p + 1;
        const char *q = frac;
        while (q < end && isdigit((unsigned char)*q)) q++;
        if (before || q > frac) p = q;
    }
    if (!before && !(p > digits && digits[0] == '.')) return 0;
    if (p == digits) return 0;
    if (p < end && *p == '%') p++;
    else while (p < end && isalpha((unsigned char)*p)) p++;
    return p - s;
}
static size_t match_at(const char *s, const char *end) {
    if (*s != '@') return 0;
    const char *p = s + 1;
    while (p < end && (isalpha((unsigned char)*p) || *p == '-')) p++;
    return p - s > 1 ? (size_t)(p - s) : 0;
}
static size_t match_ident(const char *s, const char *end) {
    const char *p = s;
    if (p < end && *p == '-') p++;
    if (p < end && *p == '-') p++;
    if (p >= end || !is_ident_start(*p)) return 0;
    p++;
    while (p < end && is_ident_char(*p)) p++;
    return p - s;
}
static size_t match_op(const char *s, const char *end) {
    if (end - s >= 2 && s[1] == '=' && (s[0] == '^' || s[0] == '$' || s[0] == '*')) return 2;
    return strchr("{}():;,>[]=!*/", *s) && *s ? 1 : 0;
}

static void advance_pos(const char *s, size_t n, int *line, int *col) {
    for (size_t k = 0; k < n; k++) {
        if (s[k] == '\n') { (*line)++; *col = 1; }
        else if (((unsigned char)s[k] & 0xC0) != 0x80) (*col)++;   // characters, as Python counts them
    }
}

static void tokenize(parser *ps, const char *src, size_t len) {
    const char *s = src, *end = src + len;
    int line = 1, col = 1;
    while (s < end) {
        size_t n;
        sgcss_kind kind = SGCSS_OP;
        int keep = 1;
        if (isspace((unsigned char)*s)) {
            n = 0;
            while (s + n < end && isspace((unsigned char)s[n])) n++;
            keep = 0;
        } else if ((n = match_comment(s, end))) keep = 0;
        else if ((n = match_string(s, end))) kind = SGCSS_STRING;
        else if ((n = match_hash(s, end))) kind = SGCSS_HASH;
        else if ((n = match_number(s, end))) kind = SGCSS_NUMBER;
        else if ((n = match_at(s, end))) kind = SGCSS_AT;
        else if ((n = match_ident(s, end))) kind = SGCSS_IDENT;
        else if ((n = match_op(s, end))) kind = SGCSS_OP;
        else {
            char ch[2] = {*s, 0};
            char *r = repr(ch);
            problem(ps->sheet, line, col, 0, "unexpected character %s", r);
            free(r);
            n = 1;
            keep = 0;
        }
        if (keep) {
            sgcss_token t = {kind, dupn(s, n), line, col};
            PUSH(ps->toks, ps->n, t);
        }
        advance_pos(s, n, &line, &col);
        s += n;
    }
    // the prototype's crude check, kept so both report the same
    int opens = 0, closes = 0;
    for (const char *p = src; p + 1 < end; p++) {
        if (p[0] == '/' && p[1] == '*') { opens++; p++; }
    }
    for (const char *p = src; p + 1 < end; p++) {
        if (p[0] == '*' && p[1] == '/') { closes++; p++; }
    }
    if (opens > closes) problem(ps->sheet, line, col, 0, "comment not closed");
    sgcss_token eof = {SGCSS_EOF, dup(""), line, col};
    PUSH(ps->toks, ps->n, eof);
}

// Parser

static sgcss_token *peek_at(parser *ps, int k) { int i = ps->i + k; return &ps->toks[i < ps->n ? i : ps->n - 1]; }
static sgcss_token *peek(parser *ps) { return peek_at(ps, 0); }
static sgcss_token *next_tok(parser *ps) {
    sgcss_token *t = &ps->toks[ps->i];
    if (ps->i < ps->n - 1) ps->i++;
    return t;
}
static int is(sgcss_token *t, const char *text) { return !strcmp(t->text, text); }

static void err(parser *ps, sgcss_token *t, const char *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    char buf[1024];
    vsnprintf(buf, sizeof buf, fmt, ap);
    va_end(ap);
    problem(ps->sheet, t->line, t->col, 0, "%s", buf);
}

static void skip_block(parser *ps) {
    int depth = 0;
    while (peek(ps)->kind != SGCSS_EOF) {
        sgcss_token *t = next_tok(ps);
        if (is(t, "{")) depth++;
        else if (is(t, "}")) {
            depth--;
            if (depth <= 0) return;
        }
    }
}

static void skip_to(parser *ps, const char *a, const char *b) {
    while (peek(ps)->kind != SGCSS_EOF && !is(peek(ps), a) && !(b && is(peek(ps), b))) {
        if (is(peek(ps), "{")) {
            skip_block(ps);
            return;
        }
        next_tok(ps);
    }
}

static sgcss_token copy_token(sgcss_token *t) {
    sgcss_token c = {t->kind, dup(t->text), t->line, t->col};
    return c;
}

static void decls(parser *ps, sgcss_decl **out, int *nout) {
    while (1) {
        sgcss_token *t = peek(ps);
        if (t->kind == SGCSS_EOF) {
            err(ps, t, "block not closed: a } is missing");
            return;
        }
        if (is(t, "}")) {
            next_tok(ps);
            return;
        }
        if (is(t, ";")) {
            next_tok(ps);
            continue;
        }
        if (t->kind != SGCSS_IDENT) {
            char *r = repr(t->text);
            err(ps, t, "expected a property name, found %s", r);
            free(r);
            skip_to(ps, ";", "}");
            continue;
        }
        next_tok(ps);
        if (!is(peek(ps), ":")) {
            err(ps, t, "%s: a : is missing after the property", t->text);
            skip_to(ps, ";", "}");
            continue;
        }
        next_tok(ps);
        sgcss_decl d = {dup(t->text), NULL, 0, t->line, t->col};
        int depth = 0;
        while (peek(ps)->kind != SGCSS_EOF) {
            sgcss_token *p = peek(ps);
            if (depth == 0 && (is(p, ";") || is(p, "}"))) break;
            if (is(p, "(")) depth++;
            else if (is(p, ")")) depth--;
            sgcss_token c = copy_token(next_tok(ps));
            PUSH(d.value, d.nvalue, c);
        }
        if (d.nvalue > 1 && !strcmp(d.value[d.nvalue - 1].text, "important") && !strcmp(d.value[d.nvalue - 2].text, "!")) {
            problem(ps->sheet, d.value[d.nvalue - 2].line, d.value[d.nvalue - 2].col, 1,
                    "!important is not supported: a later or more specific rule wins");
            free(d.value[d.nvalue - 1].text);
            free(d.value[d.nvalue - 2].text);
            d.nvalue -= 2;
        }
        if (!d.nvalue) {
            err(ps, t, "%s: no value", t->text);
            free(d.prop);
            free(d.value);
            continue;
        }
        PUSH(*out, *nout, d);
    }
}

static void free_decl(sgcss_decl *d);

// One compound into *comp, its text into *text; 0 on a problem
static int compound(parser *ps, sgcss_compound *comp, char **text) {
    sgcss_token *t = peek(ps);
    memset(comp, 0, sizeof *comp);
    char buf[2048] = "";
    if (t->kind == SGCSS_IDENT) {
        next_tok(ps);
        if (ps->names && !in_list(ps->names, t->text)) {
            const char *close = NULL;
            for (const char *const *n = ps->names; *n; n++) if (!strcasecmp(*n, t->text)) { close = *n; break; }
            char hint[300] = "";
            if (close) snprintf(hint, sizeof hint, " (did you mean %s?)", close);
            char *r = repr(t->text);
            err(ps, t, "unknown element %s%s; elements are the registry's names, or [id=...]/[class=...]", r, hint);
            free(r);
            return 0;
        }
        comp->name = dup(t->text);
        snprintf(buf, sizeof buf, "%s", t->text);
    } else if (is(t, "*")) {
        next_tok(ps);
        strcpy(buf, "*");
    } else if (t->kind == SGCSS_HASH) {
        err(ps, t, "ids are matched as [id=\"%s\"]: Spotify's ids have dots in them", t->text + 1);
        return 0;
    }
    while (1) {
        t = peek(ps);
        if (is(t, "[")) {
            next_tok(ps);
            sgcss_token *n = next_tok(ps), *op = next_tok(ps), *v = next_tok(ps), *close = next_tok(ps);
            int ok_name = !strcmp(n->text, "id") || !strcmp(n->text, "class");
            int ok_op = is(op, "=") || is(op, "^=") || is(op, "$=") || is(op, "*=");
            if (!ok_name || !ok_op || v->kind != SGCSS_STRING || !is(close, "]")) {
                err(ps, n, "attribute selectors are [id op \"value\"] or [class op \"value\"], op one of = ^= $= *=");
                return 0;
            }
            sgcss_attr a = {dup(n->text), dup(op->text), dupn(v->text + 1, strlen(v->text) - 2)};
            PUSH(comp->attrs, comp->nattrs, a);
            size_t l = strlen(buf);
            snprintf(buf + l, sizeof buf - l, "[%s%s%s]", n->text, op->text, v->text);
            continue;
        }
        if (is(t, ":")) {
            next_tok(ps);
            sgcss_token *s = next_tok(ps);
            if (!in_list(STATES, s->text)) {
                err(ps, s, "unknown state :%s; states: :playing, :selected, :pressed, :featured, :root", s->text);
                return 0;
            }
            if (!strcmp(s->text, "root") && (comp->name || comp->nattrs)) {
                err(ps, s, ":root stands alone");
                return 0;
            }
            char *st = dup(s->text);
            PUSH(comp->states, comp->nstates, st);
            size_t l = strlen(buf);
            snprintf(buf + l, sizeof buf - l, ":%s", s->text);
            continue;
        }
        break;
    }
    if (!buf[0]) {
        char *r = repr(t->text);
        err(ps, t, "expected a selector, found %s", r);
        free(r);
        return 0;
    }
    *text = dup(buf);
    return 1;
}

static void free_compound(sgcss_compound *c) {
    free(c->name);
    for (int i = 0; i < c->nattrs; i++) { free(c->attrs[i].name); free(c->attrs[i].op); free(c->attrs[i].value); }
    free(c->attrs);
    for (int i = 0; i < c->nstates; i++) free(c->states[i]);
    free(c->states);
}

static void free_selector(sgcss_selector *s) {
    for (int i = 0; i < s->ncompounds; i++) free_compound(&s->compounds[i]);
    free(s->compounds);
    free(s->combinators);
    free(s->text);
}

static int selector(parser *ps, sgcss_selector *sel) {
    sgcss_token *first = peek(ps);
    memset(sel, 0, sizeof *sel);
    sel->line = first->line;
    sel->col = first->col;
    char buf[4096] = "";
    while (1) {
        sgcss_compound comp;
        char *text = NULL;
        if (!compound(ps, &comp, &text)) {
            free_compound(&comp);
            free_selector(sel);
            return 0;
        }
        PUSH(sel->compounds, sel->ncompounds, comp);
        size_t l = strlen(buf);
        snprintf(buf + l, sizeof buf - l, "%s%s", l ? " " : "", text);
        free(text);
        sgcss_token *t = peek(ps);
        if (is(t, ">")) {
            next_tok(ps);
            char c = '>';
            int nc = sel->ncompounds - 1;
            PUSH(sel->combinators, nc, c);
            l = strlen(buf);
            snprintf(buf + l, sizeof buf - l, " >");
            continue;
        }
        if (is(t, "{") || is(t, ",")) break;
        if (t->kind == SGCSS_EOF) {
            err(ps, t, "selector not finished");
            free_selector(sel);
            return 0;
        }
        char c = ' ';
        int nc = sel->ncompounds - 1;
        PUSH(sel->combinators, nc, c);
    }
    sel->text = dup(buf);
    for (int i = 0; i < sel->ncompounds; i++) {
        sgcss_compound *c = &sel->compounds[i];
        for (int k = 0; k < c->nattrs; k++) {
            if (!strcmp(c->attrs[k].name, "id")) sel->spec[0]++;
            else sel->spec[1]++;
        }
        sel->spec[1] += c->nstates;
        if (c->name) sel->spec[2]++;
    }
    if (sel->ncompounds > 1 && sel->compounds[0].nstates == 1 && !sel->compounds[0].name && !sel->compounds[0].nattrs &&
        !strcmp(sel->compounds[0].states[0], "root")) {
        err(ps, first, ":root stands alone");
    }
    return 1;
}

static void items(parser *ps, char **screens, int nscreens, char **conds, int nconds, int top);

static void rule(parser *ps, char **screens, int nscreens, char **conds, int nconds) {
    sgcss_rule r;
    memset(&r, 0, sizeof r);
    int bad = 0;
    while (1) {
        sgcss_selector sel;
        if (!selector(ps, &sel)) {
            bad = 1;
            skip_to(ps, ",", "{");
        } else {
            PUSH(r.selectors, r.nselectors, sel);
        }
        if (is(peek(ps), ",")) {
            next_tok(ps);
            continue;
        }
        break;
    }
    if (!is(peek(ps), "{")) {
        err(ps, peek(ps), "a rule needs { after its selector");
        skip_to(ps, "}", NULL);
        if (is(peek(ps), "}")) next_tok(ps);
        for (int i = 0; i < r.nselectors; i++) free_selector(&r.selectors[i]);
        free(r.selectors);
        return;
    }
    next_tok(ps);
    sgcss_decl *ds = NULL;
    int nd = 0;
    decls(ps, &ds, &nd);
    if (bad && !r.nselectors) {
        for (int i = 0; i < nd; i++) free_decl(&ds[i]);
        free(ds);
        return;
    }
    int is_root = r.nselectors == 1 && !strcmp(r.selectors[0].text, ":root");
    for (int i = 0; i < nd; i++) {
        if (!strncmp(ds[i].prop, "--", 2)) {
            if (!is_root) problem(ps->sheet, ds[i].line, ds[i].col, 1, "variables are declared in :root { }");
            PUSH(ps->sheet->variables, ps->sheet->nvariables, ds[i]);
        } else {
            PUSH(r.decls, r.ndecls, ds[i]);
        }
    }
    free(ds);
    for (int i = 0; i < nscreens; i++) { char *s = dup(screens[i]); PUSH(r.screens, r.nscreens, s); }
    for (int i = 0; i < nconds; i++) { char *s = dup(conds[i]); PUSH(r.conditions, r.nconditions, s); }
    r.order = ++ps->order;
    PUSH(ps->sheet->rules, ps->sheet->nrules, r);
}

static void block_after(parser *ps, char **screens, int nscreens, char **conds, int nconds) {
    next_tok(ps);
    items(ps, screens, nscreens, conds, nconds, 0);
    if (is(peek(ps), "}")) next_tok(ps);
}

static void at_rule(parser *ps, char **screens, int nscreens, char **conds, int nconds, int top) {
    sgcss_token *t = next_tok(ps);
    const char *name = t->text + 1;
    if (!strcmp(name, "import")) {
        sgcss_token *s = next_tok(ps);
        if (s->kind != SGCSS_STRING || !top) {
            err(ps, t, "@import takes a file of the theme, @import \"home.css\"; at the top level");
            skip_to(ps, ";", NULL);
        } else {
            char *path = dupn(s->text + 1, strlen(s->text) - 2);
            size_t pl = strlen(path);
            int dotdot = !strcmp(path, "..") || !strncmp(path, "../", 3) || strstr(path, "/../") ||
                         (pl >= 3 && !strcmp(path + pl - 3, "/.."));
            if (strstr(path, "://") || path[0] == '/' || dotdot) {
                err(ps, s, "@import reads files inside the theme only");
                free(path);
            } else if (pl < 4 || strcmp(path + pl - 4, ".css")) {
                err(ps, s, "@import takes a .css file");
                free(path);
            } else {
                sgcss_import im = {path, s->line};
                PUSH(ps->sheet->imports, ps->sheet->nimports, im);
            }
        }
        if (is(peek(ps), ";")) next_tok(ps);
        return;
    }
    if (!strcmp(name, "screen")) {
        char **names = NULL;
        int nnames = 0;
        while (peek(ps)->kind == SGCSS_IDENT) {
            sgcss_token *n = next_tok(ps);
            if (ps->screens && !in_list(ps->screens, n->text)) {
                char *r = repr(n->text), *all = joined_sorted(ps->screens);
                err(ps, n, "unknown screen %s; screens: %s", r, all);
                free(r);
                free(all);
            }
            char *d = dup(n->text);
            PUSH(names, nnames, d);
            if (is(peek(ps), ",")) next_tok(ps);
        }
        if (nscreens) err(ps, t, "@screen inside @screen");
        if (!is(peek(ps), "{") || !nnames) {
            err(ps, t, "@screen takes screen names and a block: @screen home, search { ... }");
            skip_to(ps, "}", NULL);
        } else {
            block_after(ps, names, nnames, conds, nconds);
        }
        for (int i = 0; i < nnames; i++) free(names[i]);
        free(names);
        return;
    }
    if (!strcmp(name, "supports") || !strcmp(name, "media")) {
        char fname[256] = "";
        int ok;
        if (!strcmp(name, "supports")) {
            sgcss_token *feat = next_tok(ps);
            ok = feat->kind == SGCSS_IDENT && in_list(SUPPORTS, feat->text);
            if (!strcmp(feat->text, "ios") && is(peek(ps), "(")) {
                next_tok(ps);
                sgcss_token *num = next_tok(ps);
                next_tok(ps);
                int digits = num->text[0] != 0;
                for (const char *p = num->text; *p; p++) if (!isdigit((unsigned char)*p)) digits = 0;
                ok = num->kind == SGCSS_NUMBER && digits;
                snprintf(fname, sizeof fname, "ios(%s)", num->text);
            } else {
                snprintf(fname, sizeof fname, "%s", feat->text);
            }
            if (!ok) err(ps, feat, "@supports takes glass, backdrop or ios(N)");
        } else {
            ok = is(peek(ps), "(");
            if (ok) {
                next_tok(ps);
                sgcss_token *feat = next_tok(ps);
                snprintf(fname, sizeof fname, "%s", feat->text);
                if (is(peek(ps), ":")) {
                    next_tok(ps);
                    size_t l = strlen(fname);
                    snprintf(fname + l, sizeof fname - l, ":%s", next_tok(ps)->text);
                }
                ok = in_list(MEDIA, fname) && is(peek(ps), ")");
                if (is(peek(ps), ")")) next_tok(ps);
            }
            if (!ok) err(ps, t, "@media takes (prefers-reduced-motion), (prefers-reduced-transparency), (prefers-contrast: more) or (bold-text)");
            char tmp[sizeof fname];
            snprintf(tmp, sizeof tmp, "%s", ok ? fname : "?");
            snprintf(fname, sizeof fname, "media:%.240s", tmp);
        }
        if (!is(peek(ps), "{")) {
            err(ps, t, "@%s needs a block", name);
            skip_to(ps, "}", NULL);
            return;
        }
        char **all = malloc(sizeof(char *) * (nconds + 1));
        if (nconds) memcpy(all, conds, sizeof(char *) * nconds);
        all[nconds] = fname;
        block_after(ps, screens, nscreens, all, nconds + 1);
        free(all);
        return;
    }
    if (!strcmp(name, "palette") || !strcmp(name, "font-face")) {
        if (!top) err(ps, t, "@%s goes at the top level", name);
        if (!is(peek(ps), "{")) {
            err(ps, t, "@%s needs a block", name);
            skip_to(ps, "}", NULL);
            return;
        }
        next_tok(ps);
        sgcss_decl *ds = NULL;
        int nd = 0;
        decls(ps, &ds, &nd);
        if (!strcmp(name, "palette")) {
            for (int i = 0; i < nd; i++) {
                if (!in_list(PALETTE_ROLES, ds[i].prop)) {
                    char *r = repr(ds[i].prop), *roles = joined_sorted(PALETTE_ROLES);
                    problem(ps->sheet, ds[i].line, ds[i].col, 0, "@palette has no role %s; roles: %s", r, roles);
                    free(r);
                    free(roles);
                    free_decl(&ds[i]);
                } else {
                    PUSH(ps->sheet->palette, ps->sheet->npalette, ds[i]);
                }
            }
        } else {
            int fam = -1, src = -1;
            for (int i = 0; i < nd; i++) {
                if (fam < 0 && !strcmp(ds[i].prop, "font-family")) fam = i;
                if (src < 0 && !strcmp(ds[i].prop, "src")) src = i;
            }
            if (fam < 0 || src < 0) {
                err(ps, t, "@font-face needs font-family and src: url(\"assets/...\")");
                for (int i = 0; i < nd; i++) free_decl(&ds[i]);
            } else {
                PUSH(ps->sheet->fonts, ps->sheet->nfonts, ds[fam]);
                PUSH(ps->sheet->fonts, ps->sheet->nfonts, ds[src]);
                for (int i = 0; i < nd; i++) if (i != fam && i != src) free_decl(&ds[i]);
            }
        }
        free(ds);
        return;
    }
    err(ps, t, "unknown at-rule @%s; the engine reads @import, @screen, @supports, @media, @palette, @font-face", name);
    skip_to(ps, ";", "}");
    if (is(peek(ps), ";")) next_tok(ps);
}

static void items(parser *ps, char **screens, int nscreens, char **conds, int nconds, int top) {
    while (1) {
        sgcss_token *t = peek(ps);
        if (t->kind == SGCSS_EOF) {
            if (!top) err(ps, t, "block not closed: a } is missing");
            return;
        }
        if (is(t, "}")) {
            if (top) {
                err(ps, t, "a } with no { before it");
                next_tok(ps);
                continue;
            }
            return;
        }
        if (t->kind == SGCSS_AT) at_rule(ps, screens, nscreens, conds, nconds, top);
        else rule(ps, screens, nscreens, conds, nconds);
    }
}

sgcss_sheet *sgcss_parse(const char *source, size_t length, const char *const *names, const char *const *screens) {
    parser ps;
    memset(&ps, 0, sizeof ps);
    ps.sheet = calloc(1, sizeof(sgcss_sheet));
    ps.names = names;
    ps.screens = screens;
    tokenize(&ps, source, length);
    items(&ps, NULL, 0, NULL, 0, 1);
    for (int i = 0; i < ps.n; i++) free(ps.toks[i].text);
    free(ps.toks);
    return ps.sheet;
}

int sgcss_errors(const sgcss_sheet *sheet) {
    int n = 0;
    for (int i = 0; i < sheet->nproblems; i++) if (!sheet->problems[i].warning) n++;
    return n;
}

static void free_decl(sgcss_decl *d) {
    free(d->prop);
    for (int i = 0; i < d->nvalue; i++) free(d->value[i].text);
    free(d->value);
}

void sgcss_free(sgcss_sheet *s) {
    if (!s) return;
    for (int i = 0; i < s->nrules; i++) {
        sgcss_rule *r = &s->rules[i];
        for (int k = 0; k < r->nselectors; k++) free_selector(&r->selectors[k]);
        free(r->selectors);
        for (int k = 0; k < r->ndecls; k++) free_decl(&r->decls[k]);
        free(r->decls);
        for (int k = 0; k < r->nscreens; k++) free(r->screens[k]);
        free(r->screens);
        for (int k = 0; k < r->nconditions; k++) free(r->conditions[k]);
        free(r->conditions);
    }
    free(s->rules);
    for (int i = 0; i < s->nvariables; i++) free_decl(&s->variables[i]);
    free(s->variables);
    for (int i = 0; i < s->npalette; i++) free_decl(&s->palette[i]);
    free(s->palette);
    for (int i = 0; i < s->nfonts; i++) free_decl(&s->fonts[i]);
    free(s->fonts);
    for (int i = 0; i < s->nimports; i++) free(s->imports[i].path);
    free(s->imports);
    for (int i = 0; i < s->nproblems; i++) free(s->problems[i].message);
    free(s->problems);
    free(s);
}

#define MOVE(field, nfield) do { \
    if (from->nfield) { \
        into->field = realloc(into->field, sizeof(*into->field) * (into->nfield + from->nfield)); \
        memcpy(into->field + into->nfield, from->field, sizeof(*from->field) * from->nfield); \
        into->nfield += from->nfield; \
    } \
    free(from->field); \
    from->field = NULL; \
    from->nfield = 0; \
} while (0)

void sgcss_absorb(sgcss_sheet *into, sgcss_sheet *from) {
    int base = 0;
    for (int i = 0; i < into->nrules; i++) if (into->rules[i].order > base) base = into->rules[i].order;
    for (int i = 0; i < from->nrules; i++) from->rules[i].order += base;
    MOVE(rules, nrules);
    MOVE(variables, nvariables);
    MOVE(palette, npalette);
    MOVE(fonts, nfonts);
    sgcss_free(from);
}

