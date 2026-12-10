%{
/* expr.y - parser for the expression grammar from the Syntax Analysis
 * chapter:
 *
 *     E -> E + T | T
 *     T -> T * F | F
 *     F -> ( E ) | id | num
 *
 * Bison accepts this left-recursive grammar as written (it is LALR(1)),
 * so no left-recursion removal is needed. Each line is one expression,
 * and the parser prints its value. A syntax error is reported and the
 * parser skips to the end of the line (panic mode, via the error token).
 *
 * Build:  bison -d -y expr.y && flex expr.l && gcc lex.yy.c y.tab.c -o expr
 */
#include <stdio.h>
#include <stdlib.h>

int yylex(void);
void yyerror(const char *msg);
%}

%union {
    int num;
}

%token <num> NUM
%token ID
%token PLUS TIMES LPAREN RPAREN

%type <num> E T F

%%

input
    : /* empty */
    | input line
    ;

line
    : E '\n'                 { printf("= %d\n", $1); }
    | error '\n'             { yyerrok; }
    ;

E
    : E PLUS T               { $$ = $1 + $3; }
    | T                      { $$ = $1; }
    ;

T
    : T TIMES F              { $$ = $1 * $3; }
    | F                      { $$ = $1; }
    ;

F
    : LPAREN E RPAREN        { $$ = $2; }
    | NUM                    { $$ = $1; }
    | ID                     { $$ = 0; }   /* identifiers parse but have no value yet */
    ;

%%

void yyerror(const char *msg) {
    fprintf(stderr, "invalid expression (%s)\n", msg);
}

int main(void) {
    return yyparse();
}
