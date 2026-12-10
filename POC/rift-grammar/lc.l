%{
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "lc.h"
#include "y.tab.h"
%}

%option noyywrap nounput noinput

%%
"//"[^\n]*                 { /* comment to end of line */ }
"<-"                      { return LARROW; }
[0-9]+                    { yylval.num = atoi(yytext); return NUM; }
[A-Za-z_][A-Za-z0-9_]*    { yylval.s = strdup(yytext); return ID; }
[-+*()\[\]|,;=<>]         { return yytext[0]; }
[ \t\r\n]+                { /* skip whitespace; statements end with ';' */ }
.                         { fprintf(stderr, "bad character '%s'\n", yytext); }
%%
