# Rill v1 Entry point (_start) and CLI dispatch (run / check / -c)

.section .rodata
str_run:
    .asciz "run"
str_check:
    .asciz "check"
str_dash_c:
    .asciz "-c"
msg_usage:
    .asciz "usage: rill run <file> | rill check <file> | rill -c <src>"

.section .bss
.align 8
.globl g_envp
g_envp:
    .quad 0
.globl g_script_argc
g_script_argc:
    .quad 0
.globl g_script_argv
g_script_argv:
    .quad 0

.section .text

.globl _start
_start:
    movq (%rsp), %r12           # argc
    leaq 8(%rsp), %r13          # argv
    leaq 16(%rsp, %r12, 8), %rax
    movq %rax, g_envp(%rip)     # envp = argv + argc + 1

    andq $-16, %rsp             # 16-byte stack alignment
    call mem_init

    cmpq $3, %r12
    jl .Lusage

    leaq -3(%r12), %rax
    movq %rax, g_script_argc(%rip)
    leaq 24(%r13), %rax
    movq %rax, g_script_argv(%rip)

    movq 8(%r13), %r14          # argv[1]
    movq 16(%r13), %r15         # argv[2]

    # Check "-c"
    movq %r14, %rdi
    call cstr_len
    movq %r14, %rdi
    movq %rax, %rsi
    leaq str_dash_c(%rip), %rdx
    movq $2, %rcx
    call str_eq
    testq %rax, %rax
    jnz .Lmode_c

    # Check "run"
    movq %r14, %rdi
    call cstr_len
    movq %r14, %rdi
    movq %rax, %rsi
    leaq str_run(%rip), %rdx
    movq $3, %rcx
    call str_eq
    testq %rax, %rax
    jnz .Lmode_run

    # Check "check"
    movq %r14, %rdi
    call cstr_len
    movq %r14, %rdi
    movq %rax, %rsi
    leaq str_check(%rip), %rdx
    movq $5, %rcx
    call str_eq
    testq %rax, %rax
    jnz .Lmode_check

.Lusage:
    leaq msg_usage(%rip), %rdi
    call die_msg

.Lmode_c:
    movq %r15, %rdi
    call cstr_len
    movq %r15, %rdi             # src_ptr
    movq %rax, %rsi             # src_len
    xorq %rbx, %rbx             # check_only = 0
    jmp .Lpipeline

.Lmode_run:
    xorq %rbx, %rbx             # check_only = 0
    jmp .Lload_file

.Lmode_check:
    movq $1, %rbx               # check_only = 1

.Lload_file:
    movq %r15, %rdi
    call read_file_cstr         # returns String* in %rax
    movq (%rax), %rsi           # src_len
    leaq 8(%rax), %rdi          # src_ptr

.Lpipeline:
    call lex_all                # rax = toks, rdx = count
    movq %rax, %rdi
    movq %rdx, %rsi
    call parse_program          # rax = prog_block
    movq %rax, %r12             # save prog_block

    movq %r12, %rdi
    call check_program

    testq %rbx, %rbx
    jnz .Lexit_ok

    movq %r12, %rdi
    call eval_program

.Lexit_ok:
    xorq %rdi, %rdi
    call sys_exit_group

.section .note.GNU-stack,"",@progbits
