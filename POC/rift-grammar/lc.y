%{
/* lc.y - grammar and evaluator for the list-comprehension language (lc).
 *
 * A program is a sequence of statements, each ending in ';':
 *
 *     name = [ 1, 2, 3 ];                      literal list
 *     name = [ expr | clause, clause, ... ];   comprehension
 *
 * Clauses are generators (x <- list) or guards (expr > expr, expr < expr).
 * Each statement is evaluated when it is parsed and the result is printed.
 * Integers only; + - * and parentheses in expressions.
 *
 * Build: bison -d -y lc.y && flex lc.l && gcc lex.yy.c y.tab.c -o lc
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "lc.h"

int yylex(void);
void yyerror(const char *msg);

/* ---- AST builders ---- */

static Expr *ex_num(int v) {
    Expr *e = calloc(1, sizeof *e);
    e->kind = EX_NUM; e->num = v;
    return e;
}

static Expr *ex_var(char *name) {
    Expr *e = calloc(1, sizeof *e);
    e->kind = EX_VAR; e->name = name;
    return e;
}

static Expr *ex_bin(char op, Expr *l, Expr *r) {
    Expr *e = calloc(1, sizeof *e);
    e->kind = EX_BIN; e->op = op; e->l = l; e->r = r;
    return e;
}

static Expr *ex_append(Expr *head, Expr *x) {
    Expr *p = head;
    while (p->next) p = p->next;
    p->next = x;
    return head;
}

static Clause *cl_gen(char *var, char *list) {
    Clause *c = calloc(1, sizeof *c);
    c->kind = CL_GEN; c->var = var; c->list = list;
    return c;
}

static Clause *cl_guard(Expr *l, char cmp, Expr *r) {
    Clause *c = calloc(1, sizeof *c);
    c->kind = CL_GUARD; c->l = l; c->cmp = cmp; c->r = r;
    return c;
}

static Clause *cl_append(Clause *head, Clause *x) {
    Clause *p = head;
    while (p->next) p = p->next;
    p->next = x;
    return head;
}

static ListNode *ln_items(Expr *items) {
    ListNode *n = calloc(1, sizeof *n);
    n->is_comp = 0; n->items = items;
    return n;
}

static ListNode *ln_comp(Expr *result, Clause *clauses) {
    ListNode *n = calloc(1, sizeof *n);
    n->is_comp = 1; n->result = result; n->clauses = clauses;
    return n;
}

/* ---- environment: named lists, loop bindings, output buffer ---- */

typedef struct { char *name; int *vals; int n; } List;
static List lists[128];
static int nlists = 0;

typedef struct { char *name; int val; } Bind;
static Bind binds[64];
static int nbinds = 0;

static int *out = NULL;
static int nout = 0, cap = 0;

static List *find_list(const char *name) {
    for (int i = 0; i < nlists; i++)
        if (strcmp(lists[i].name, name) == 0) return &lists[i];
    return NULL;
}

static void push(int v) {
    if (nout == cap) {
        cap = cap ? cap * 2 : 16;
        out = realloc(out, cap * sizeof *out);
    }
    out[nout++] = v;
}

static int eval(Expr *e, int *ok) {
    switch (e->kind) {
    case EX_NUM:
        return e->num;
    case EX_VAR:
        for (int i = nbinds - 1; i >= 0; i--)
            if (strcmp(binds[i].name, e->name) == 0) return binds[i].val;
        fprintf(stderr, "error: undefined variable '%s'\n", e->name);
        *ok = 0;
        return 0;
    case EX_BIN: {
        int a = eval(e->l, ok);
        int b = eval(e->r, ok);
        switch (e->op) {
        case '+': return a + b;
        case '-': return a - b;
        default:  return a * b;
        }
    }
    }
    return 0;
}

/* Walk the clauses left to right; each generator is a nested loop. */
static void run(Clause *c, Expr *result, int *ok) {
    if (!c) {
        push(eval(result, ok));
        return;
    }
    if (c->kind == CL_GEN) {
        List *L = find_list(c->list);
        if (!L) {
            fprintf(stderr, "error: undefined list '%s'\n", c->list);
            *ok = 0;
            return;
        }
        for (int i = 0; i < L->n; i++) {
            binds[nbinds].name = c->var;
            binds[nbinds].val = L->vals[i];
            nbinds++;
            run(c->next, result, ok);
            nbinds--;
        }
    } else {
        int a = eval(c->l, ok);
        int b = eval(c->r, ok);
        int pass = (c->cmp == '>') ? (a > b) : (a < b);
        if (pass) run(c->next, result, ok);
    }
}

static void define_list(const char *name, ListNode *ln) {
    int ok = 1;
    nout = 0;
    nbinds = 0;

    if (!ln->is_comp) {
        for (Expr *e = ln->items; e; e = e->next)
            push(eval(e, &ok));
    } else {
        run(ln->clauses, ln->result, &ok);
    }

    if (!ok) {
        fprintf(stderr, "error: '%s' was not defined\n", name);
        return;
    }

    List *L = find_list(name);
    if (!L) {
        if (nlists == 128) {
            fprintf(stderr, "error: too many lists\n");
            return;
        }
        L = &lists[nlists++];
        L->name = strdup(name);
        L->vals = NULL;
        L->n = 0;
    }
    free(L->vals);
    L->vals = malloc((nout ? nout : 1) * sizeof(int));
    if (nout) memcpy(L->vals, out, nout * sizeof(int));
    L->n = nout;

    printf("%s = [", name);
    for (int i = 0; i < nout; i++)
        printf(i ? ", %d" : "%d", out[i]);
    printf("]\n");
}
%}

%union {
    int num;
    char *s;
    Expr *e;
    Clause *c;
    ListNode *ln;
}

%token <num> NUM
%token <s> ID
%token LARROW

%type <e> expr term factor exprlist
%type <c> clause clauses
%type <ln> listexpr

%%

program
    : /* empty */
    | program stmt
    ;

stmt
    : ID '=' listexpr ';'        { define_list($1, $3); }
    | error ';'                  { yyerrok; }
    ;

listexpr
    : '[' ']'                    { $$ = ln_items(NULL); }
    | '[' exprlist ']'           { $$ = ln_items($2); }
    | '[' expr '|' clauses ']'   { $$ = ln_comp($2, $4); }
    ;

exprlist
    : expr                       { $$ = $1; }
    | exprlist ',' expr          { $$ = ex_append($1, $3); }
    ;

clauses
    : clause                     { $$ = $1; }
    | clauses ',' clause         { $$ = cl_append($1, $3); }
    ;

clause
    : ID LARROW ID               { $$ = cl_gen($1, $3); }
    | expr '>' expr              { $$ = cl_guard($1, '>', $3); }
    | expr '<' expr              { $$ = cl_guard($1, '<', $3); }
    ;

expr
    : expr '+' term              { $$ = ex_bin('+', $1, $3); }
    | expr '-' term              { $$ = ex_bin('-', $1, $3); }
    | term                       { $$ = $1; }
    ;

term
    : term '*' factor            { $$ = ex_bin('*', $1, $3); }
    | factor                     { $$ = $1; }
    ;

factor
    : '(' expr ')'               { $$ = $2; }
    | NUM                        { $$ = ex_num($1); }
    | ID                         { $$ = ex_var($1); }
    ;

%%

void yyerror(const char *msg) {
    fprintf(stderr, "syntax error near the statement (%s)\n", msg);
}

int main(void) {
    return yyparse();
}
