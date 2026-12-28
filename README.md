<p align="center">
  <img src="assets/banner.jpg" alt="Rill — x86_64 · zero-libc · self-hosting" width="100%" />
</p>

# Rill

A small, self-hosting scripting and systems language for Linux `x86_64` with zero `libc` dependencies.

- **23 KB bootstrap interpreter** (`bin/rill`, 23,688 B): pure Linux `x86_64` GNU assembly (`src/*.s`), direct `syscall` interface, static `-nostdlib` ELF.
- **Self-hosting native compiler** (`compiler.rill`): compiles `.rill` to `x86_64` assembly and links standalone zero-libc ELF binaries via `as` + `ld`.
- **Bit-identical triple bootstrap**: `rillc_v1`, `rillc_v2`, and `rillc_v3` converge to the exact same 216,704-byte static ELF (`sha256: bfd46bf1...`).
- **Safe commands & pipelines**: `$ cmd $var | cmd2` runs via direct `fork` + `pipe` + `execve` (never `/bin/sh -c`) with fail-fast exit checks.

![Rill Syntax Preview](assets/syntax-preview.svg)

## Benchmarks (Time / Peak RAM)

Median of 3 runs on Linux `x86_64` (`scripts/eval_bench.py`); per-process Peak RSS via `/usr/bin/time -f "%M"`. All outputs match `gcc -O2` identically.

| Task | **Rill** (`rillc`) | C (`gcc -O0`) | C (`gcc -O2`) | C++ (`g++ -O2`) | Python 3 | Bash |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| **`01_fib36`** | **`89.7 ms` / `392 KiB`** | `136.6 ms` / `1,764 KiB` | `35.5 ms` / `1,828 KiB` | `35.6 ms` / `3,876 KiB` | `3,157.0 ms` / `9,944 KiB` | `>2s` |
| **`02_sieve`** | **`5.6 ms` / `3,584 KiB`** | `4.2 ms` / `3,236 KiB` | `3.6 ms` / `3,172 KiB` | `4.3 ms` / `5,324 KiB` | `63.3 ms` / `11,352 KiB` | `>2s` |
| **`03_quicksort`** | **`3.4 ms` / `392 KiB`** | `4.3 ms` / `1,956 KiB` | `3.2 ms` / `1,908 KiB` | `4.3 ms` / `4,128 KiB` | `69.2 ms` / `10,480 KiB` | `>2s` |
| **`04_knapsack_dp`** | **`0.9 ms` / `392 KiB`** | `1.5 ms` / `1,764 KiB` | `1.1 ms` / `1,764 KiB` | `2.3 ms` / `4,104 KiB` | `37.6 ms` / `10,072 KiB` | `998.1 ms` / `3,728 KiB` |
| **`05_collatz_max`** | **`32.2 ms` / `392 KiB`** | `54.0 ms` / `1,828 KiB` | `18.7 ms` / `1,760 KiB` | `20.6 ms` / `3,864 KiB` | `1,174.2 ms` / `10,008 KiB` | `>2s` |

- **Summary (geomean across all 5 tasks)**: **`1.32x`** faster than `gcc -O0` (`1.53x` on 3 unseen holdout tasks), **`26.3x`** faster than Python 3, **`0.71x`** of `gcc -O2` (progressed from `0.48x -> 0.74x -> 1.05x -> 1.32x` vs `gcc -O0`).
- **Binary sizes**: compiled Rill benchmarks are **`10.7–11.4 KB`** (vs `12.6–13.4 KB` for C/C++), `bin/rill` is **`23.1 KB`**, `bin/rillc_v2` is **`211.6 KB`**.

## Quick Start

**Requirements:** Linux `x86_64` with GNU `as` and `ld`.

```bash
./scripts/build.sh                                # build 23 KB bin/rill
./bin/rill check examples/factorial_list.rill     # static check (no execution)
./bin/rill run examples/hello_pipe.rill           # run with interpreter

# Triple-stage self-hosting bootstrap
./bin/rill run compiler.rill compiler.rill bin/rillc_v1
./bin/rillc_v1 compiler.rill bin/rillc_v2
./bin/rillc_v2 compiler.rill bin/rillc_v3
sha256sum bin/rillc_v1 bin/rillc_v2 bin/rillc_v3  # bfd46bf1... (identical)

# Compile any .rill program to a standalone static ELF
./bin/rillc_v2 examples/fib35.rill /tmp/fib35 && /tmp/fib35
```

## Notes & Editor Support

- **Memory model**: 256 MiB demand-paged bump arena (no GC / no `free`). Compute-heavy programs stay at `392 KiB` Peak RSS, while heavy string-building workloads like self-compiling `compiler.rill` peak at `36.0 MiB`.
- **Platform & scope**: Linux `x86_64` only; `int64`, `string`, and `list` ([docs/SPEC.md](docs/SPEC.md)); `compiler.rill` uses fixed temp paths `/tmp/rillc_tmp.{s,o}` (non-concurrent).
- **Syntax highlighting**: TextMate grammar in [editors/vscode/rill.tmLanguage.json](editors/vscode/rill.tmLanguage.json); `.gitattributes` maps `*.rill` for GitHub display.

## License

[MIT](LICENSE)
