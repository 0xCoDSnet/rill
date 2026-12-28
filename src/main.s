# Rill v1 — Minimal compiling x86_64 Linux assembly baseline (zero libc)
#
# Planned modular layout (each module <= 400 LOC):
#   src/main.s    - Entry point (_start), CLI argument dispatch (run/check/-c)
#   src/syscall.s - Raw Linux x86_64 syscall wrappers (read/write/open/close/fork/execve/pipe/dup2/wait4/exit)
#   src/mem.s     - Bump arena allocator via brk/mmap
#   src/str.s     - String/slice utilities, integer formatting & parsing
#   src/lexer.s   - Tokenizer with line:col tracking
#   src/parser.s  - Recursive-descent AST parser
#   src/checker.s - Static checker (syntax, scope, function/arity checks; zero side effects)
#   src/eval.s    - Tree-walking evaluator (int64, string, list, control flow, recursion, built-ins)
#   src/exec.s    - Direct fork/execve + PATH lookup + pipe/dup2/wait4 pipelines

.section .rodata
msg_not_impl:
    .ascii "not implemented\n"
.equ msg_not_impl_len, . - msg_not_impl

.section .text
.globl _start
_start:
    # write(2, msg_not_impl, msg_not_impl_len)
    movq $1, %rax
    movq $2, %rdi
    leaq msg_not_impl(%rip), %rsi
    movq $msg_not_impl_len, %rdx
    syscall

    # exit_group(1)
    movq $231, %rax
    movq $1, %rdi
    syscall

.section .note.GNU-stack,"",@progbits
