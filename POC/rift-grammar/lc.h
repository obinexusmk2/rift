/* lc.h - shared types for the list-comprehension language (lc).
 * Included by both the Bison grammar (lc.y) and the flex scanner (lc.l). */
#ifndef LC_H
#define LC_H

/* Integer expression: literal, variable, or binary + - * */
typedef struct Expr {
    enum { EX_NUM, EX_VAR, EX_BIN } kind;
    int num;
    char *name;
    char op;
    struct Expr *l, *r;
    struct Expr *next;      /* chain for a literal list's items */
} Expr;

/* One clause of a comprehension: a generator (x <- xs) or a guard (a > b) */
typedef struct Clause {
    enum { CL_GEN, CL_GUARD } kind;
    char *var;              /* generator: bound variable */
    char *list;             /* generator: list being iterated */
    Expr *l, *r;            /* guard: operands */
    char cmp;               /* guard: '>' or '<' */
    struct Clause *next;
} Clause;

/* Right-hand side of a list definition: literal items or a comprehension */
typedef struct ListNode {
    int is_comp;
    Expr *items;            /* literal list */
    Expr *result;           /* comprehension: element expression */
    Clause *clauses;        /* comprehension: clauses */
} ListNode;

#endif
