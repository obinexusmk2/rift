# RIFT Lexing and Parsing Examples

Small, standalone programs from the RIFT project. Each one shows a step of
the front end of a compiler: a tokenizer driven by a rule file, a CSV
scanner built with flex, a Bison expression parser, and a small
list-comprehension language.

These examples are not yet connected to the `rift` command-line tool.

## Contents

| File | What it is |
|---|---|
| `rflex.c` | Tokenizer that reads its rules from a `.rf` rule file at run time |
| `lexer.rf` | Rule file for RIFT source: identifiers, numbers, operators, comments |
| `hello.rf` | Sample RIFT source for `lexer.rf` |
| `csv.l` | flex scanner for CSV, with field-count and quoting checks |
| `good.csv`, `bad.csv`, `bad2.csv` | CSV test files: valid, bad field count, unclosed quote |
| `expr.y`, `expr.l` | Bison grammar and flex scanner for arithmetic expressions |
| `lc.y`, `lc.l`, `lc.h` | Bison grammar, flex scanner and shared types for the list-comprehension language |
| `lc_test.rf`, `lc_err.rf` | List-comprehension programs: a valid one and one with errors |

## Requirements

Linux, or Windows with WSL (Ubuntu recommended). The generated code uses
POSIX `<regex.h>`, which Linux and macOS provide. It does not build with
MSVC.

```bash
sudo apt update
sudo apt install build-essential flex bison
```

## rflex: tokenizer driven by a rule file

```bash
gcc -std=c11 -D_POSIX_C_SOURCE=200809L -Wall -Wextra -o rflex rflex.c
./rflex lexer.rf hello.rf
```

Rule file format:

```
// comment
skip WHITESPACE = "[[:space:]]+";   match and discard
rule KEYWORD    = "let";            emit a token
rule IDENTIFIER = "[A-Za-z_][A-Za-z0-9_]*";
```

- Each pattern is a POSIX extended regular expression and must match the
  whole lexeme, so `^` and `$` are not needed.
- At each position the longest match wins. On a tie, the rule listed first
  wins. That's why `let` is a keyword and `letter` is an identifier.
- Patterns cannot contain `"`, and there are no escape sequences. Inside
  `[...]` a backslash is literal, so write `[[:space:]]`, not `\t`.

## csv.l: CSV scanner

```bash
flex csv.l && gcc lex.yy.c -o csvlex
./csvlex < good.csv
```

The scanner prints one token per line (`FIELD`, `QUOTED`, `COMMA`,
`NEWLINE`) and reports on stderr:

- records whose field count differs from the first record,
- text after a closing quote,
- unterminated or stray quotes and stray carriage returns.

The exit code is 0 for a clean file and 1 otherwise.

## expr.y and expr.l: expression evaluator

```bash
bison -d -y expr.y
flex expr.l
gcc lex.yy.c y.tab.c -o expr
./expr
```

Type an expression and press Enter, for example `2 + 3 * 4` gives `= 14`.
Grammar:

```
E -> E + T | T
T -> T * F | F
F -> ( E ) | id | num
```

Identifiers parse but evaluate to 0. A syntax error is reported on stderr,
and the parser resumes at the next line.

## lc: list-comprehension language

```bash
bison -d -y lc.y
flex lc.l
gcc -Wall -Wextra -o lc lex.yy.c y.tab.c
./lc < lc_test.rf
```

Example:

```
xs = [1, 2, 3, 4];
sq = [ x * x | x <- xs, x > 2 ];
pairs = [ x + y | x <- xs, y <- xs, x < y ];
```

Output:

```
xs = [1, 2, 3, 4]
sq = [9, 16]
pairs = [3, 4, 5, 5, 6, 7]
```

- `[ ... ]` is a literal list, or a comprehension when it contains `|`.
- `x <- xs` is a generator. Generators nest from left to right.
- `x > 2` and `x < y` are guards.
- Expressions use `+`, `-`, `*`, and parentheses, over integers.
- `//` starts a comment.
- Undefined names are reported, and the statement is skipped. A syntax
  error skips to the next `;`, so later statements still run.

## Known limits

- Integers only. No unary minus, no floats, no strings.
- `lc` evaluates each statement as it is parsed, so a list can only use lists
  defined earlier in the file.
- `rflex` tries every candidate length at each position. That's fine for
  small inputs, but it's slow on large files.
- `rflex` doesn't warn when a rule can never match, which flex does.
- `expr` and `lc` leak memory on exit. That's fine for short runs.
