# Rill v1 Language Specification

Rill is a practical scripting language implemented in pure Linux x86_64 Assembly (`GNU as` + `ld`, static ELF, zero libc, direct Linux `syscall` instructions).

## 1. CLI

- `rill run <file>` — Parse, statically check, and execute `<file>`.
- `rill check <file>` — Parse and statically check `<file>` ONLY (zero command execution, zero file writes). Exits `0` if valid; exits non-zero with `line:col` diagnostic on stderr if invalid.
- `rill -c "<src>"` — Parse, statically check, and execute inline source string `<src>`.

Exit status is `0` on success and non-zero on error.

## 2. Lexical Structure

- **Comments**: `#` to end of line (`\n` or EOF).
- **Identifiers**: `[A-Za-z_][A-Za-z0-9_]*`.
- **Integer literals**: signed 64-bit decimal integers (`int64`).
- **String literals**: double-quoted `"..."` supporting escape sequences `\n`, `\t`, `\"`, `\\`.
- **Statements**: separated by newlines (or `;` inside single-line blocks).

## 3. Types & Variables

- **Types**:
  - `int64`: 64-bit signed integer. Truthiness: `0` is false, non-zero is true.
  - `string`: length-prefixed byte sequence.
  - `list`: ordered sequence `[a, b, ...]`, indexed via `xs[i]` (0-based `int64` index).
- **Declaration**: `let x = expr` (declares `x` in current scope).
- **Reassignment**: `x = expr` (`x` must already be declared in scope).

## 4. Expressions & Operators

Precedence from highest to lowest:
1. Primary: literals, variables, `[a, b]`, `fn_call(args...)`, `(expr)`, `xs[i]`, unary `-expr`
2. Multiplicative: `*`, `/`, `%` (integer division/modulo)
3. Additive: `+`, `-` (`+` adds `int64` or concatenates two `string`s)
4. Comparisons: `==`, `!=`, `<`, `<=`, `>`, `>=` (evaluate to `int64` `1` for true, `0` for false)

## 5. Control Flow

- `if cond { ... }`
- `if cond { ... } else { ... }`
- `while cond { ... }`

## 6. Functions

```rill
fn name(a, b) {
    ...
    return expr
}
```

- Functions support recursion and have their own parameter/local scope.
- `return expr` returns a value to the caller (`return` without value returns `0`).

## 7. Built-in Functions

- `print(x)` — Writes the text representation of `x` (`int64` or `string`) followed by `\n` to stdout.
- `len(x)` — Returns `int64` byte length of a `string` or element count of a `list`.
- `read_file(path)` — Reads the entire file at `path` and returns its contents as a `string`.
- `write_file(path, content)` — Creates or truncates `path` and writes `content` (`string`) to it.

## 8. External Commands & Pipelines

```rill
$ cmd arg1 $var | cmd2 arg
```

- Command statements begin with `$` and run to the end of the line.
- Arguments are whitespace-separated tokens: bare words, double-quoted `"..."` strings (with `\n`, `\t`, `\"`, `\\` escapes), or `$var` variable interpolations.
- **No shell**: executed via direct `fork` + `execve` with `PATH` lookup (NEVER `/bin/sh -c`).
- **Injection-safe interpolation**: `$var` is expanded to the string value of `var` as a **single** `argv` entry — no word-splitting, no globbing, no shell metacharacter interpretation.
- **Pipelines**: `|` connects stdout of the left command to stdin of the right command using `pipe`, `dup2`, `fork`, `execve`, and `wait4`.
- **Fail-fast**: if any stage in a command or pipeline exits with a non-zero status (or fails to exec), Rill immediately aborts execution with a non-zero exit code; subsequent statements are not executed.

## 9. Static Checker (`rill check <file>`)

`rill check <file>` performs parsing and static validation only, with zero side effects (no external commands, no file I/O). It must exit non-zero and emit a `line:col` location on stderr for:
- Syntax errors
- Undeclared variables (including `$var` inside `$ ...` commands)
- Calls to unknown functions
- Function calls with wrong argument count (arity mismatch)

## 10. Non-Goals (v1)

- No garbage collector (arena allocation)
- No hash maps or closures
- No interactive REPL
