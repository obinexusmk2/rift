%{
#include <stdio.h>
#include <stdlib.h>
#include "y.tab.h"
%}

%option noyywrap nounput noinput

%%
[0-9]+                    { yylval.num = atoi(yytext); return NUM; }
[A-Za-z_][A-Za-z0-9_]*    { return ID; }
"+"                       { return PLUS; }
"*"                       { return TIMES; }
"("                       { return LPAREN; }
")"                       { return RPAREN; }
\n                        { return '\n'; }
[ \t\r]+                  { /* skip blanks */ }
.                         { fprintf(stderr, "bad character '%s'\n", yytext); }
%%
