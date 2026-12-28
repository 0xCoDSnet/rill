# Rill v1 Statement, Block, Function & Command Parser
# AST Node (64 bytes): kind(0), line(8), col(16), a(24), b(32), c(40), d(48), next(56)

.section .rodata
msg_syn: .asciz "syntax error"

.section .bss
.align 8
p_toks: .quad 0
p_cnt:  .quad 0
p_idx:  .quad 0

.section .text

.globl p_cur
p_cur:
    movq p_idx(%rip), %rax; shlq $5, %rax; addq p_toks(%rip), %rax; ret

.globl p_peek_kind
p_peek_kind:
    call p_cur; movq (%rax), %rax; ret

.globl p_peek_kind_at
p_peek_kind_at:
    addq p_idx(%rip), %rdi
    movq p_cnt(%rip), %rcx; decq %rcx
    cmpq %rcx, %rdi; jbe .Lpk_ok
    movq %rcx, %rdi
.Lpk_ok:
    shlq $5, %rdi; addq p_toks(%rip), %rdi; movq (%rdi), %rax; ret

.globl p_advance
p_advance:
    call p_cur
    movq p_idx(%rip), %rcx; incq %rcx
    cmpq p_cnt(%rip), %rcx; jae .Ladv_done
    movq %rcx, p_idx(%rip)
.Ladv_done:
    ret

.globl p_die_cur
p_die_cur:
    call p_cur; movq 8(%rax), %rdi; movq 16(%rax), %rsi
    leaq msg_syn(%rip), %rdx; call die_loc

.globl p_expect
p_expect:
    pushq %rbp; movq %rsp, %rbp; pushq %rbx; subq $8, %rsp
    movq %rdi, %rbx; call p_cur
    cmpq %rbx, (%rax); jne p_die_cur
    call p_advance
    addq $8, %rsp; popq %rbx; popq %rbp; ret

p_skip_sep:
    call p_peek_kind
    cmpq $1, %rax; je .Lsk_adv
    cmpq $18, %rax; je .Lsk_adv
    ret
.Lsk_adv:
    call p_advance; jmp p_skip_sep

# ast_new(kind=%rdi, line=%rsi, col=%rdx) -> %rax (Node*)
.globl ast_new
ast_new:
    pushq %rbp; movq %rsp, %rbp
    pushq %r12; pushq %r13; pushq %r14; pushq %rbx
    movq %rdi, %r12; movq %rsi, %r13; movq %rdx, %r14
    movq $64, %rdi; call mem_alloc; movq %rax, %rbx
    movq %rbx, %rdi; movq $64, %rsi; call mem_zero
    movq %r12, (%rbx); movq %r13, 8(%rbx); movq %r14, 16(%rbx)
    movq %rbx, %rax
    popq %rbx; popq %r14; popq %r13; popq %r12; popq %rbp; ret

# parse_stmt_list(stop_kind=%rdi) -> %rax (head Node*)
parse_stmt_list:
    pushq %rbp; movq %rsp, %rbp
    pushq %r12; pushq %r13; pushq %r14; pushq %r15
    movq %rdi, %r15             # stop_kind (0=EOF, 14=RBRACE)
    xorq %r12, %r12; xorq %r13, %r13
.Lsl_loop:
    call p_skip_sep
    call p_peek_kind
    cmpq %r15, %rax; je .Lsl_done
    testq %rax, %rax; jz p_die_cur
    call parse_stmt; movq %rax, %r14
    testq %r12, %r12; jnz .Lsl_app
    movq %r14, %r12; jmp .Lsl_tail
.Lsl_app:
    movq %r14, 56(%r13)
.Lsl_tail:
    movq %r14, %r13
    call p_peek_kind
    cmpq %r15, %rax; je .Lsl_done
    cmpq $1, %rax; je .Lsl_loop
    cmpq $18, %rax; je .Lsl_loop
    call p_die_cur
.Lsl_done:
    movq %r12, %rax
    popq %r15; popq %r14; popq %r13; popq %r12; popq %rbp; ret

# parse_program(toks=%rdi, cnt=%rsi) -> %rax (STMT_BLOCK)
.globl parse_program
parse_program:
    pushq %rbp; movq %rsp, %rbp; pushq %r12; subq $8, %rsp
    movq %rdi, p_toks(%rip); movq %rsi, p_cnt(%rip); movq $0, p_idx(%rip)
    xorq %rdi, %rdi; call parse_stmt_list; movq %rax, %r12
    movq $11, %rdi; movq $1, %rsi; movq $1, %rdx; call ast_new
    movq %r12, 24(%rax)
    addq $8, %rsp; popq %r12; popq %rbp; ret

# parse_block() -> %rax (STMT_BLOCK)
parse_block:
    pushq %rbp; movq %rsp, %rbp; pushq %r12; pushq %r13
    movq $13, %rdi; call p_expect; movq %rax, %r12
    movq $14, %rdi; call parse_stmt_list; movq %rax, %r13
    movq $14, %rdi; call p_expect
    movq $11, %rdi; movq 8(%r12), %rsi; movq 16(%r12), %rdx; call ast_new
    movq %r13, 24(%rax)
    popq %r13; popq %r12; popq %rbp; ret

parse_stmt:
    call p_peek_kind
    cmpq $5, %rax;  je parse_let
    cmpq $6, %rax;  je parse_if
    cmpq $8, %rax;  je parse_while
    cmpq $9, %rax;  je parse_fn
    cmpq $10, %rax; je parse_return
    cmpq $31, %rax; je parse_cmd
    cmpq $4, %rax;  jne .Lstmt_expr
    movq $1, %rdi; call p_peek_kind_at
    cmpq $19, %rax; je parse_assign
.Lstmt_expr:
    pushq %rbp; movq %rsp, %rbp; pushq %r12; subq $8, %rsp
    call parse_expr; movq %rax, %r12
    movq $7, %rdi; movq 8(%r12), %rsi; movq 16(%r12), %rdx; call ast_new
    movq %r12, 24(%rax)
    addq $8, %rsp; popq %r12; popq %rbp; ret

parse_let:
    pushq %rbp; movq %rsp, %rbp; pushq %r12; pushq %r13; pushq %r14; subq $8, %rsp
    call p_advance
    movq $1, %r14               # STMT_LET
    jmp .Lpa_common
parse_assign:
    pushq %rbp; movq %rsp, %rbp; pushq %r12; pushq %r13; pushq %r14; subq $8, %rsp
    movq $2, %r14               # STMT_ASSIGN
.Lpa_common:
    movq $4, %rdi; call p_expect; movq %rax, %r12
    movq $19, %rdi; call p_expect
    call parse_expr; movq %rax, %r13
    movq %r14, %rdi; movq 8(%r12), %rsi; movq 16(%r12), %rdx; call ast_new
    movq 24(%r12), %rcx; movq %rcx, 24(%rax); movq %r13, 32(%rax)
    addq $8, %rsp; popq %r14; popq %r13; popq %r12; popq %rbp; ret

parse_if:
    pushq %rbp; movq %rsp, %rbp; pushq %r12; pushq %r13; pushq %r14; pushq %r15
    call p_advance; movq %rax, %r15
    call parse_expr; movq %rax, %r12
    call parse_block; movq %rax, %r13
    xorq %r14, %r14
    call p_peek_kind; cmpq $7, %rax; jne .Lif_mk
    call p_advance; call parse_block; movq %rax, %r14
.Lif_mk:
    movq $3, %rdi; movq 8(%r15), %rsi; movq 16(%r15), %rdx; call ast_new
    movq %r12, 24(%rax); movq %r13, 32(%rax); movq %r14, 40(%rax)
    popq %r15; popq %r14; popq %r13; popq %r12; popq %rbp; ret

parse_while:
    pushq %rbp; movq %rsp, %rbp; pushq %r12; pushq %r13; pushq %r14; subq $8, %rsp
    call p_advance; movq %rax, %r14
    call parse_expr; movq %rax, %r12
    call parse_block; movq %rax, %r13
    movq $4, %rdi; movq 8(%r14), %rsi; movq 16(%r14), %rdx; call ast_new
    movq %r12, 24(%rax); movq %r13, 32(%rax)
    addq $8, %rsp; popq %r14; popq %r13; popq %r12; popq %rbp; ret

parse_fn:
    pushq %rbp; movq %rsp, %rbp
    pushq %r12; pushq %r13; pushq %r14; pushq %r15; pushq %rbx; subq $8, %rsp
    call p_advance
    movq $4, %rdi; call p_expect; movq %rax, %r12
    movq $11, %rdi; call p_expect
    xorq %r13, %r13; xorq %r14, %r14; xorq %r15, %r15
    call p_peek_kind; cmpq $12, %rax; je .Lfn_pdone
.Lfn_ploop:
    movq $4, %rdi; call p_expect; movq %rax, %rbx
    movq $22, %rdi; movq 8(%rbx), %rsi; movq 16(%rbx), %rdx; call ast_new
    movq 24(%rbx), %rcx; movq %rcx, 24(%rax)
    testq %r13, %r13; jnz .Lfn_papp
    movq %rax, %r13; jmp .Lfn_ptail
.Lfn_papp:
    movq %rax, 56(%r14)
.Lfn_ptail:
    movq %rax, %r14; incq %r15
    call p_peek_kind; cmpq $17, %rax; jne .Lfn_pdone
    call p_advance; jmp .Lfn_ploop
.Lfn_pdone:
    movq $12, %rdi; call p_expect
    call parse_block; movq %rax, %rbx
    movq $5, %rdi; movq 8(%r12), %rsi; movq 16(%r12), %rdx; call ast_new
    movq 24(%r12), %rcx; movq %rcx, 24(%rax)
    movq %r13, 32(%rax); movq %r15, 40(%rax); movq %rbx, 48(%rax)
    addq $8, %rsp; popq %rbx; popq %r15; popq %r14; popq %r13; popq %r12; popq %rbp; ret

parse_return:
    pushq %rbp; movq %rsp, %rbp; pushq %r12; pushq %r13
    call p_advance; movq %rax, %r12; xorq %r13, %r13
    call p_peek_kind
    testq %rax, %rax; jz .Lret_mk
    cmpq $1, %rax; je .Lret_mk
    cmpq $18, %rax; je .Lret_mk
    cmpq $14, %rax; je .Lret_mk
    call parse_expr; movq %rax, %r13
.Lret_mk:
    movq $6, %rdi; movq 8(%r12), %rsi; movq 16(%r12), %rdx; call ast_new
    movq %r13, 24(%rax)
    popq %r13; popq %r12; popq %rbp; ret

parse_cmd:
    pushq %rbp; movq %rsp, %rbp
    pushq %r12; pushq %r13; pushq %r14; pushq %r15; pushq %rbx; subq $40, %rsp
    call p_advance; movq %rax, (%rsp); movq $0, 8(%rsp)
    xorq %r12, %r12; xorq %r13, %r13
.Lcmd_sloop:
    xorq %r14, %r14; xorq %r15, %r15; xorq %rbx, %rbx
.Lcmd_aloop:
    call p_peek_kind
    cmpq $33, %rax; je .Lcmd_alit
    cmpq $34, %rax; je .Lcmd_alit
    cmpq $35, %rax; je .Lcmd_avar
    jmp .Lcmd_send
.Lcmd_alit: movq $0, 16(%rsp); jmp .Lcmd_amk
.Lcmd_avar: movq $1, 16(%rsp)
.Lcmd_amk:
    call p_advance; movq %rax, 24(%rsp)
    movq $10, %rdi; movq 8(%rax), %rsi; movq 16(%rax), %rdx; call ast_new
    movq 16(%rsp), %rcx; movq %rcx, 24(%rax)
    movq 24(%rsp), %rdx; movq 24(%rdx), %rdx; movq %rdx, 32(%rax)
    testq %r14, %r14; jnz .Lcmd_aapp
    movq %rax, %r14; jmp .Lcmd_atail
.Lcmd_aapp: movq %rax, 56(%r15)
.Lcmd_atail:
    movq %rax, %r15; incq %rbx; jmp .Lcmd_aloop
.Lcmd_send:
    testq %rbx, %rbx; jz p_die_cur
    movq $9, %rdi; movq 8(%r14), %rsi; movq 16(%r14), %rdx; call ast_new
    movq %r14, 24(%rax); movq %rbx, 32(%rax)
    testq %r12, %r12; jnz .Lcmd_sapp
    movq %rax, %r12; jmp .Lcmd_stail
.Lcmd_sapp: movq %rax, 56(%r13)
.Lcmd_stail:
    movq %rax, %r13; incq 8(%rsp)
    call p_peek_kind; cmpq $32, %rax; jne .Lcmd_fin
    call p_advance; jmp .Lcmd_sloop
.Lcmd_fin:
    movq (%rsp), %rcx
    movq $8, %rdi; movq 8(%rcx), %rsi; movq 16(%rcx), %rdx; call ast_new
    movq %r12, 24(%rax); movq 8(%rsp), %rcx; movq %rcx, 32(%rax)
    addq $40, %rsp; popq %rbx; popq %r15; popq %r14; popq %r13; popq %r12; popq %rbp; ret

.section .note.GNU-stack,"",@progbits
