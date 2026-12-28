<p align="center">
  <img src="assets/banner.jpg" alt="Rill — x86_64 · zero-libc · self-hosting" width="100%" />
</p>

# Rill

A small, self-hosting scripting and systems language for Linux x86_64 with zero libc dependencies.

- **23 KB bootstrap interpreter** (`bin/rill`, 23,688 bytes): hand-written pure Linux x86_64 GNU assembly (`src/*.s`, direct `syscall` interface, static ELF, `-nostdlib`).
- **Self-hosting native compiler** (`compiler.rill`, 6,243 lines of Rill): compiles Rill source to x86_64 assembly and links standalone zero-libc static ELF binaries via `as` + `ld`.
- **Bit-identical triple bootstrap**: `rillc_v1`, `rillc_v2`, and `rillc_v3` converge to the exact same 216,704-byte static ELF binary.
- **Injection-safe OS commands & pipelines**: `$ cmd $var | cmd2` executes via direct `fork` + `pipe` + `execve` (never `/bin/sh -c`), passing `$var` as a single `argv` entry with fail-fast exit propagation.

![Rill Syntax Preview](assets/syntax-preview.svg)

## Quick Start

**Requirements:** Linux x86_64 with GNU `binutils` (`as`, `ld`).

```bash
# 1. Build the 23 KB zero-libc bootstrap interpreter from x86_64 assembly
./scripts/build.sh

# 2. Static-check a script (zero execution, zero file writes)
./bin/rill check examples/factorial_list.rill

# 3. Run scripts with the bootstrap interpreter
./bin/rill run examples/hello_pipe.rill
./bin/rill run examples/factorial_list.rill

# 4. Self-host: triple-stage fixed-point bootstrap
./bin/rill run compiler.rill compiler.rill bin/rillc_v1
./bin/rillc_v1 compiler.rill bin/rillc_v2
./bin/rillc_v2 compiler.rill bin/rillc_v3

# Verify bit-identical convergence across all three stages
sha256sum bin/rillc_v1 bin/rillc_v2 bin/rillc_v3
```

Expected fixed-point output:

```text
bfd46bf13f845e979273fa7183f70deb4907ff0a7da6e57b5e52962dff352c35  bin/rillc_v1
bfd46bf13f845e979273fa7183f70deb4907ff0a7da6e57b5e52962dff352c35  bin/rillc_v2
bfd46bf13f845e979273fa7183f70deb4907ff0a7da6e57b5e52962dff352c35  bin/rillc_v3
```

To compile any standalone `.rill` program to a native static ELF binary:

```bash
./bin/rillc_v2 examples/fib35.rill /tmp/fib35
/tmp/fib35
```

## Benchmarks (Speed, Peak RAM & Binary Size)

Measured on Linux x86_64 across all 6 runners (`scripts/eval_bench.py`, median of 3 runs for runtime; `/usr/bin/time -f "%M"` per-process Peak RSS in KiB; `stat -c %s` for ELF size).

### 3-Axis Comparison

| Benchmark | Metric | Rill (Baseline -> Opt) | C (`gcc -O0`) | C (`gcc -O2`) | C++ (`g++ -O2`) | Python 3 | Bash |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| **`01_fib36`** | Time | `268.3` -> **`89.7 ms`** | `136.6 ms` | `35.5 ms` | `35.6 ms` | `3,157.0 ms` | `>2000 ms` (T/O) |
| | Peak RSS | **`392 KiB`** | `1,764 KiB` | `1,828 KiB` | `3,876 KiB` | `9,944 KiB` | — |
| | Binary | **`10,736 B`** | `12,608 B` | `12,608 B` | `12,928 B` | N/A | N/A |
| **`02_sieve`** | Time | `13.9` -> **`5.6 ms`** | `4.2 ms` | `3.6 ms` | `4.3 ms` | `63.3 ms` | `>2000 ms` (T/O) |
| | Peak RSS | **`3,584 KiB`** | `3,236 KiB` | `3,172 KiB` | `5,324 KiB` | `11,352 KiB` | — |
| | Binary | **`10,976 B`** | `12,680 B` | `12,680 B` | `13,288 B` | N/A | N/A |
| **`03_quicksort`** | Time | `7.2` -> **`3.4 ms`** | `4.3 ms` | `3.2 ms` | `4.3 ms` | `69.2 ms` | `>2000 ms` (T/O) |
| | Peak RSS | **`392 KiB`** | `1,956 KiB` | `1,908 KiB` | `4,128 KiB` | `10,480 KiB` | — |
| | Binary | **`11,416 B`** | `12,720 B` | `12,720 B` | `13,424 B` | N/A | N/A |
| **`04_knapsack_dp`** | Time | `2.7` -> **`0.9 ms`** | `1.5 ms` | `1.1 ms` | `2.3 ms` | `37.6 ms` | `998.1 ms` |
| | Peak RSS | **`392 KiB`** | `1,764 KiB` | `1,764 KiB` | `4,104 KiB` | `10,072 KiB` | `3,728 KiB` |
| | Binary | **`11,080 B`** | `12,688 B` | `12,688 B` | `13,288 B` | N/A | N/A |
| **`05_collatz_max`** | Time | `110.0` -> **`32.2 ms`** | `54.0 ms` | `18.7 ms` | `20.6 ms` | `1,174.2 ms` | `>2000 ms` (T/O) |
| | Peak RSS | **`392 KiB`** | `1,828 KiB` | `1,760 KiB` | `3,864 KiB` | `10,008 KiB` | — |
| | Binary | **`10,744 B`** | `12,584 B` | `12,584 B` | `12,904 B` | N/A | N/A |

**Toolchain binaries & self-compilation footprint:**

| Binary / Operation | Size | Peak RSS |
| :--- | ---: | ---: |
| `bin/rill` (assembly bootstrap interpreter) | `23,688 B` (23.1 KiB) | — |
| `bin/rillc_v2` (self-hosted native compiler) | `216,704 B` (211.6 KiB) | — |
| Self-compile (`bin/rillc_v2 compiler.rill <out>`) | `216,704 B` output | `36,908 KiB` (36.0 MiB) |

### Compiler Optimization Progression

Geometric mean speedup across the 5 main benchmarks (`01_fib36` through `05_collatz_max`):

| Stage | Speedup vs `gcc -O0` | Speedup vs Python 3 | Ratio vs `gcc -O2` |
| :--- | ---: | ---: | ---: |
| Baseline codegen (untyped stack-machine style) | `0.48x` | `9.5x` | `0.25x` |
| Stage 1 (type specialization & direct integer ops) | `0.74x` | — | — |
| Stage 2 (register/stack-frame & loop optimizations) | `1.05x` | — | — |
| Stage 3 (unboxed fast paths & peephole pass) | **`1.32x`** | **`26.3x`** | **`0.71x`** |
| Unseen holdout suite (`h1`–`h3`) | **`1.53x`** | — | — |

## Notes & Limitations

- **Bump-arena allocator (no GC / no `free`)**: Both `bin/rill` and compiled binaries reserve a 256 MiB anonymous `mmap` region at startup. Because Linux demand-pages anonymous memory, compute-bound workloads with minimal heap traffic (`01_fib36`, `03_quicksort`, `04_knapsack_dp`, `05_collatz_max`) stay at **392 KiB** Peak RSS (~4.5x lower than dynamically linked C and ~25x lower than Python 3). However, dead temporary lists and strings are never reclaimed until process exit: `02_sieve` reaches **3,584 KiB** Peak RSS (slightly above C's 3,172 KiB), self-compiling `compiler.rill` peaks at **36,908 KiB**, and any single run exceeding 256 MiB of cumulative allocations exits with out-of-memory.
- **Linux x86_64 only**: Relies directly on the Linux x86_64 `syscall` ABI and GNU `as`/`ld`. No macOS, Windows, or ARM64 backend.
- **Fixed compiler temp paths**: `compiler.rill` writes intermediate assembly and object files to `/tmp/rillc_tmp.s` and `/tmp/rillc_tmp.o`, so concurrent invocations of `rillc_v2` in the same `/tmp` namespace are not safe.
- **v1 language scope**: `int64`, `string`, and `list` only — no hash maps, floats, closures, or interactive REPL. See [docs/SPEC.md](docs/SPEC.md) for the full language specification.

## Editor Support

- **VS Code / TextMate**: A TextMate grammar is included at [editors/vscode/rill.tmLanguage.json](editors/vscode/rill.tmLanguage.json).
- **GitHub syntax highlighting**: `.gitattributes` temporarily maps `*.rill` to `linguist-language=Rust` for readable code rendering until Linguist adds native `.rill` support.

## Repository Layout

```text
.
├── assets/               # Syntax preview SVG for documentation
├── benchmarks/           # Cross-language benchmark suite (rill, c, cpp, py, bash)
├── bin/                  # Built interpreter (rill) and self-hosted compilers (rillc_v1..v3)
├── compiler.rill         # Self-hosting Rill -> x86_64 native compiler
├── docs/SPEC.md          <p align="center">
  <img src="assets/banner.jpg" alt="Rill — x86_64 · zero-libc · self-hosting" width="100%" />
</p>

# Rill v1 language specification
├── editors/vscode/       # TextMate grammar for .rill syntax highlighting
├── examples/             # Example Rill scripts (pipelines, recursion, lists)
├── scripts/              # Build, self-hosting, and benchmark evaluation scripts
├── src/                  # Pure Linux x86_64 assembly sources for bin/rill
└── tests/                # Architectural and language contract tests
```

## License

MIT (add a `LICENSE` file before publishing).
