/*
 * rflex.c - tokenizer driven by a lex rule file (.rf)
 *
 * Usage: rflex <rules.rf> <input-file>
 *
 * Rule file format (one rule per line; blank lines and lines starting
 * with // are ignored):
 *
 *     rule NAME = "pattern";   emit a token of type NAME
 *     skip NAME = "pattern";   match and discard (whitespace, comments)
 *
 * Patterns are POSIX extended regular expressions. A pattern must match
 * the entire lexeme, so ^ and $ are not needed. Patterns cannot contain
 * a double quote and have no escape syntax; inside [...] a backslash is
 * a literal character, so use [[:space:]] rather than \t.
 *
 * At each position every rule is tried against candidate lexemes. The
 * longest match wins; on a tie the rule listed first wins. Empty matches
 * are never accepted, so a rule cannot cause an infinite loop.
 *
 * Build (POSIX systems, including Linux and macOS):
 *     gcc -std=c11 -D_POSIX_C_SOURCE=200809L -Wall -Wextra -o rflex rflex.c
 */
#include <ctype.h>
#include <regex.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define MAX_RULES 64
#define MAX_NAME  32
#define MAX_PAT   256
#define MAX_LINE  1024

typedef struct {
    char name[MAX_NAME];
    char pattern[MAX_PAT];
    regex_t re;
    int skip;
} rule_t;

typedef struct {
    rule_t rules[MAX_RULES];
    int count;
} ruleset_t;

static int rule_error(const char *path, int line, const char *msg) {
    fprintf(stderr, "rflex: %s:%d: %s\n", path, line, msg);
    return -1;
}

static void skip_ws(const char **p) {
    while (isspace((unsigned char)**p)) (*p)++;
}

static void free_rules(ruleset_t *rs) {
    for (int i = 0; i < rs->count; i++) regfree(&rs->rules[i].re);
    rs->count = 0;
}

/* Parse one non-blank, non-comment line into a rule and add it to rs. */
static int parse_line(const char *path, int lineno, const char *p, ruleset_t *rs) {
    rule_t r;
    size_t n = 0;
    int rc;

    memset(&r, 0, sizeof r);

    if (strncmp(p, "rule", 4) == 0 && isspace((unsigned char)p[4])) {
        r.skip = 0;
        p += 4;
    } else if (strncmp(p, "skip", 4) == 0 && isspace((unsigned char)p[4])) {
        r.skip = 1;
        p += 4;
    } else {
        return rule_error(path, lineno, "expected 'rule' or 'skip'");
    }

    skip_ws(&p);
    while ((isalnum((unsigned char)*p) || *p == '_') && n < MAX_NAME - 1)
        r.name[n++] = *p++;
    r.name[n] = '\0';
    if (n == 0 || isalnum((unsigned char)*p) || *p == '_')
        return rule_error(path, lineno, "bad rule name (letters, digits, _; max 31 chars)");

    skip_ws(&p);
    if (*p != '=')
        return rule_error(path, lineno, "expected '=' after rule name");
    p++;

    skip_ws(&p);
    if (*p != '"')
        return rule_error(path, lineno, "expected '\"' to start the pattern");
    p++;

    n = 0;
    while (*p && *p != '"' && *p != '\r' && *p != '\n' && n < MAX_PAT - 1)
        r.pattern[n++] = *p++;
    r.pattern[n] = '\0';
    if (*p != '"')
        return rule_error(path, lineno, "unterminated pattern (or longer than 255 chars)");
    p++;

    skip_ws(&p);
    if (*p != ';')
        return rule_error(path, lineno, "expected ';' after the pattern");
    if (n == 0)
        return rule_error(path, lineno, "empty pattern");
    if (rs->count >= MAX_RULES)
        return rule_error(path, lineno, "too many rules");

    rc = regcomp(&r.re, r.pattern, REG_EXTENDED);
    if (rc != 0) {
        char msg[128];
        regerror(rc, &r.re, msg, sizeof msg);
        return rule_error(path, lineno, msg);
    }

    rs->rules[rs->count++] = r;
    return 0;
}

static int parse_rules(const char *path, ruleset_t *rs) {
    FILE *f = fopen(path, "r");
    char line[MAX_LINE];
    int lineno = 0;
    int rc = 0;

    if (!f) {
        fprintf(stderr, "rflex: cannot open rule file '%s'\n", path);
        return -1;
    }
    rs->count = 0;

    while (rc == 0 && fgets(line, sizeof line, f)) {
        const char *p = line;
        lineno++;

        if (strchr(line, '\n') == NULL && !feof(f)) {
            rc = rule_error(path, lineno, "line too long");
            break;
        }

        skip_ws(&p);
        if (*p == '\0' || (p[0] == '/' && p[1] == '/'))
            continue;

        rc = parse_line(path, lineno, p, rs);
    }

    fclose(f);
    if (rc != 0) free_rules(rs);
    return rc;
}

static char *read_file(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    long size;
    char *buf;

    if (!f) {
        fprintf(stderr, "rflex: cannot open input '%s'\n", path);
        return NULL;
    }
    if (fseek(f, 0, SEEK_END) != 0 || (size = ftell(f)) < 0 ||
        fseek(f, 0, SEEK_SET) != 0) {
        fprintf(stderr, "rflex: cannot read input '%s'\n", path);
        fclose(f);
        return NULL;
    }

    buf = malloc((size_t)size + 1);
    if (!buf) {
        fprintf(stderr, "rflex: out of memory\n");
        fclose(f);
        return NULL;
    }
    if (fread(buf, 1, (size_t)size, f) != (size_t)size) {
        fprintf(stderr, "rflex: cannot read input '%s'\n", path);
        free(buf);
        fclose(f);
        return NULL;
    }
    buf[size] = '\0';
    fclose(f);
    *out_len = (size_t)size;
    return buf;
}

/* True if the whole string s[0..len) matches the rule's pattern. */
static int full_match(const regex_t *re, const char *s, size_t len, char *buf) {
    regmatch_t m;

    memcpy(buf, s, len);
    buf[len] = '\0';
    if (regexec(re, buf, 1, &m, 0) != 0) return 0;
    /* POSIX regexec returns the leftmost-longest match; it covers the
     * whole candidate only if it starts at 0 and ends at len. */
    return m.rm_so == 0 && (size_t)m.rm_eo == len;
}

/* Find the longest lexeme starting at s; ties go to the earlier rule. */
static void longest_match(const ruleset_t *rs, const char *s, size_t rem,
                          char *buf, size_t *best_len, int *best_rule) {
    *best_len = 0;
    *best_rule = -1;

    for (int i = 0; i < rs->count; i++) {
        for (size_t len = rem; len > *best_len; len--) {
            if (full_match(&rs->rules[i].re, s, len, buf)) {
                *best_len = len;
                *best_rule = i;
                break;
            }
        }
    }
}

int main(int argc, char **argv) {
    static ruleset_t rs;   /* static: keeps the large struct off the stack */
    char *src, *buf;
    size_t n = 0, pos = 0, best_len = 0;
    int best_rule = -1, line = 1, col = 1, ret = 0;

    if (argc != 3) {
        fprintf(stderr, "usage: rflex <rules.rf> <input-file>\n");
        return 2;
    }

    if (parse_rules(argv[1], &rs) != 0)
        return 1;

    src = read_file(argv[2], &n);
    if (!src) {
        free_rules(&rs);
        return 1;
    }

    buf = malloc(n + 1);
    if (!buf) {
        fprintf(stderr, "rflex: out of memory\n");
        free(src);
        free_rules(&rs);
        return 1;
    }

    while (pos < n) {
        longest_match(&rs, src + pos, n - pos, buf, &best_len, &best_rule);

        if (best_rule < 0) {
            fprintf(stderr, "rflex: %s:%d:%d: no rule matches '%c'\n",
                    argv[2], line, col, src[pos]);
            ret = 1;
            break;
        }

        if (!rs.rules[best_rule].skip) {
            printf("%-12s %-16.*s %d:%d\n", rs.rules[best_rule].name,
                   (int)best_len, src + pos, line, col);
        }

        for (size_t i = 0; i < best_len; i++) {
            if (src[pos + i] == '\n') {
                line++;
                col = 1;
            } else {
                col++;
            }
        }
        pos += best_len;
    }

    free(buf);
    free(src);
    free_rules(&rs);
    return ret;
}
