%{
/* csv.l - tokenizer for CSV in the style of RFC 4180.
 *
 * Tokens:  FIELD (unquoted), QUOTED (quoted; "" stands for one quote),
 *          COMMA, NEWLINE.
 * Checks:  stray quotes, text after a closing quote, and records whose
 *          field count differs from the first record.
 *
 * Build:   flex csv.l && gcc lex.yy.c -o csvlex
 * Run:     ./csvlex < data.csv
 */
#include <stdio.h>

static int commas = 0;        /* commas seen in the current record      */
static int has_content = 0;   /* current record has at least one token  */
static int record_line = 0;   /* line where the current record starts   */
static int expected = 0;      /* field count of the first record        */
static int records = 0;
static int errors = 0;

static void touch(void) {
    if (!has_content) {
        has_content = 1;
        record_line = yylineno;
    }
}

static void end_record(void) {
    if (has_content) {
        int n = commas + 1;
        records++;
        if (expected == 0) {
            expected = n;
        } else if (n != expected) {
            errors++;
            fprintf(stderr, "line %d: record has %d fields, expected %d\n",
                    record_line, n, expected);
        }
    }
    commas = 0;
    has_content = 0;
}

/* Print a quoted field's value: drop the outer quotes and turn each
 * doubled quote back into a single quote. */
static void print_unquoted(const char *s, int len) {
    for (int i = 1; i < len - 1; i++) {
        putchar(s[i]);
        if (s[i] == '"') i++;   /* skip the second quote of a "" pair */
    }
}
%}

%option noyywrap yylineno nounput noinput

%%
\"([^\"]|\"\")*\"[^,\"\r\n]+   {
        touch();
        errors++;
        fprintf(stderr, "line %d: text after closing quote: %s\n",
                yylineno, yytext);
    }
\"([^\"]|\"\")*\"              {
        touch();
        printf("QUOTED  ");
        print_unquoted(yytext, yyleng);
        printf("\n");
    }
[^,\"\r\n]+                    { touch(); printf("FIELD   %s\n", yytext); }
,                              { touch(); commas++; printf("COMMA\n"); }
\r?\n                          { end_record(); printf("NEWLINE\n"); }
\r                             {
        errors++;
        fprintf(stderr, "line %d: stray carriage return\n", yylineno);
    }
\"                             {
        touch();
        errors++;
        fprintf(stderr, "line %d: unterminated or stray quote\n", yylineno);
    }
%%

int main(void) {
    yylex();
    end_record();   /* flush a last record that has no trailing newline */
    fprintf(stderr, "records=%d errors=%d\n", records, errors);
    return errors ? 1 : 0;
}
