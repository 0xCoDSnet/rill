# Rill v1 Tree-Walking Evaluator: Statements, Scopes, Functions, Control Flow
# Value: 16 bytes in %rax (tag: 0=INT,1=STR,2=LIST,3=NONE), %rdx (payload)
# EnvBinding (32B): { name(0), tag(8), payload(16), next(24) }
# FnDef (24B):      { name(0), node(8), next(16) }

.section .rodata
msg_rt_var: .asciz "runtime error: undefined variable"

.section .bss
.align 8
.globl g_env
g_env:        .quad 0
.globl g_global_env
g_global_env: .quad 0
.globl g_fns
g_fns:        .quad 0
.globl g_ret_flag
g_ret_flag:   .quad 0
.globl g_ret_tag
g_ret_tag:    .quad 0
.globl g_ret_val
g_ret_val:    .quad 0
g_in_fn:      .quad 0

.section .text

.globl env_define
env_define:
    pushq %rbp; movq %rsp, %rbp; pushq %r12; pushq %r13; pushq %r14; subq $8, %rsp
    movq %rdi, %r12; movq %rsi, %r13; movq %rdx, %r14
    movq $32, %rdi; call mem_alloc
    movq %r12, (%rax); movq %r13, 8(%rax); movq %r14, 16(%rax)
    movq g_env(%rip), %rcx; movq %rcx, 24(%rax); movq %rax, g_env(%rip)
    cmpq $0, g_in_fn(%rip); jne .Led_done
    movq %rax, g_global_env(%rip)
.Led_done:
    addq $8, %rsp; popq %r14; popq %r13; popq %r12; popq %rbp; ret

.globl env_set
env_set:
    pushq %rbp; movq %rsp, %rbp; pushq %r12; pushq %r13; pushq %r14; pushq %r15
    movq %rdi, %r12; movq %rsi, %r13; movq %rdx, %r14; movq g_env(%rip), %r15
.Les_loop:
    testq %r15, %r15; jz .Les_err
    movq %r12, %rdi; movq (%r15), %rsi; call str_obj_eq
    testq %rax, %rax; jnz .Les_hit
    movq 24(%r15), %r15; jmp .Les_loop
.Les_hit:
    movq %r13, 8(%r15); movq %r14, 16(%r15)
    popq %r15; popq %r14; popq %r13; popq %r12; popq %rbp; ret
.Les_err:
    leaq msg_rt_var(%rip), %rdi; call die_msg

.globl env_get
env_get:
    pushq %rbp; movq %rsp, %rbp; pushq %r12; pushq %r13
    movq %rdi, %r12; movq g_env(%rip), %r13
.Leg_loop:
    testq %r13, %r13; jz .Les_err
    movq %r12, %rdi; movq (%r13), %rsi; call str_obj_eq
    testq %rax, %rax; jnz .Leg_hit
    movq 24(%r13), %r13; jmp .Leg_loop
.Leg_hit:
    movq 8(%r13), %rax; movq 16(%r13), %rdx
    popq %r13; popq %r12; popq %rbp; ret

.globl val_is_truthy
val_is_truthy:
    cmpq $0, %rdi; je .Lvt_int
    cmpq $1, %rdi; je .Lvt_len
    cmpq $2, %rdi; je .Lvt_len
    xorq %rax, %rax; ret
.Lvt_int:
    xorq %rax, %rax; testq %rsi, %rsi; setnz %al; ret
.Lvt_len:
    xorq %rax, %rax; cmpq $0, (%rsi); setnz %al; ret

.globl eval_program
eval_program:
    pushq %rbp; movq %rsp, %rbp; pushq %r12; pushq %r13
    movq %rdi, %r12
    movq $0, g_env(%rip); movq $0, g_global_env(%rip)
    movq $0, g_fns(%rip); movq $0, g_ret_flag(%rip); movq $0, g_in_fn(%rip)

    movq 24(%r12), %r13
.Lep1:
    testq %r13, %r13; jz .Lep2_s
    cmpq $5, (%r13); jne .Lep1_n
    movq $24, %rdi; call mem_alloc
    movq 24(%r13), %rcx; movq %rcx, (%rax); movq %r13, 8(%rax)
    movq g_fns(%rip), %rcx; movq %rcx, 16(%rax); movq %rax, g_fns(%rip)
.Lep1_n:
    movq 56(%r13), %r13; jmp .Lep1

.Lep2_s:
    movq 24(%r12), %r13
.Lep2:
    testq %r13, %r13; jz .Lep_done
    movq %r13, %rdi; call eval_stmt
    cmpq $0, g_ret_flag(%rip); jne .Lep_done
    movq 56(%r13), %r13; jmp .Lep2
.Lep_done:
    popq %r13; popq %r12; popq %rbp; ret

.globl eval_block
eval_block:
    pushq %rbp; movq %rsp, %rbp; pushq %r12; pushq %r13
    movq g_env(%rip), %r12; movq 24(%rdi), %r13
.Leb_loop:
    testq %r13, %r13; jz .Leb_done
    movq %r13, %rdi; call eval_stmt
    cmpq $0, g_ret_flag(%rip); jne .Leb_done
    movq 56(%r13), %r13; jmp .Leb_loop
.Leb_done:
    movq %r12, g_env(%rip)
    popq %r13; popq %r12; popq %rbp; ret

eval_stmt:
    pushq %rbp; movq %rsp, %rbp; pushq %r12; subq $8, %rsp
    movq %rdi, %r12; movq (%r12), %rax
    cmpq $1, %rax;  je .Lst_let
    cmpq $2, %rax;  je .Lst_assign
    cmpq $3, %rax;  je .Lst_if
    cmpq $4, %rax;  je .Lst_while
    cmpq $5, %rax;  je .Lst_done
    cmpq $6, %rax;  je .Lst_ret
    cmpq $7, %rax;  je .Lst_expr
    cmpq $8, %rax;  je .Lst_cmd
    cmpq $11, %rax; je .Lst_blk
    jmp .Lst_done
.Lst_let:
    movq 32(%r12), %rdi; call eval_expr
    movq 24(%r12), %rdi; movq %rax, %rsi; call env_define; jmp .Lst_done
.Lst_assign:
    movq 32(%r12), %rdi; call eval_expr
    movq 24(%r12), %rdi; movq %rax, %rsi; call env_set; jmp .Lst_done
.Lst_if:
    movq 24(%r12), %rdi; call eval_expr
    movq %rax, %rdi; movq %rdx, %rsi; call val_is_truthy
    testq %rax, %rax; jz .Lst_else
    movq 32(%r12), %rdi; call eval_block; jmp .Lst_done
.Lst_else:
    movq 40(%r12), %rdi; testq %rdi, %rdi; jz .Lst_done
    call eval_block; jmp .Lst_done
.Lst_while:
    movq 24(%r12), %rdi; call eval_expr
    movq %rax, %rdi; movq %rdx, %rsi; call val_is_truthy
    testq %rax, %rax; jz .Lst_done
    movq 32(%r12), %rdi; call eval_block
    cmpq $0, g_ret_flag(%rip); jne .Lst_done
    jmp .Lst_while
.Lst_ret:
    movq 24(%r12), %rdi; testq %rdi, %rdi; jz .Lst_ret0
    call eval_expr
    movq %rax, g_ret_tag(%rip); movq %rdx, g_ret_val(%rip)
    movq $1, g_ret_flag(%rip); jmp .Lst_done
.Lst_ret0:
    movq $0, g_ret_tag(%rip); movq $0, g_ret_val(%rip)
    movq $1, g_ret_flag(%rip); jmp .Lst_done
.Lst_expr:
    movq 24(%r12), %rdi; call eval_expr; jmp .Lst_done
.Lst_cmd:
    movq %r12, %rdi; call exec_cmd_stmt; jmp .Lst_done
.Lst_blk:
    movq %r12, %rdi; call eval_block
.Lst_done:
    addq $8, %rsp; popq %r12; popq %rbp; ret

.globl eval_user_fn
eval_user_fn:
    pushq %rbp; movq %rsp, %rbp
    pushq %r12; pushq %r13; pushq %r14; pushq %r15; pushq %rbx; subq $24, %rsp
    movq %rdi, %r12; movq 32(%r12), %r13; movq %rsi, %r14
    movq g_global_env(%rip), %r15
.Luf_arg:
    testq %r13, %r13; jz .Luf_run
    movq %r14, %rdi; call eval_expr
    movq %rax, %rbx; movq %rdx, 16(%rsp)
    movq $32, %rdi; call mem_alloc
    movq 24(%r13), %rcx; movq %rcx, (%rax)
    movq %rbx, 8(%rax); movq 16(%rsp), %rcx; movq %rcx, 16(%rax)
    movq %r15, 24(%rax); movq %rax, %r15
    movq 56(%r13), %r13; movq 56(%r14), %r14; jmp .Luf_arg
.Luf_run:
    movq g_env(%rip), %rax; movq %rax, (%rsp)
    movq g_in_fn(%rip), %rax; movq %rax, 8(%rsp)
    movq %r15, g_env(%rip); incq g_in_fn(%rip)
    movq 48(%r12), %rdi; call eval_block
    movq (%rsp), %rax; movq %rax, g_env(%rip)
    movq 8(%rsp), %rax; movq %rax, g_in_fn(%rip)
    cmpq $0, g_ret_flag(%rip); je .Luf_noret
    movq $0, g_ret_flag(%rip)
    movq g_ret_tag(%rip), %rax; movq g_ret_val(%rip), %rdx; jmp .Luf_done
.Luf_noret:
    movq $3, %rax; xorq %rdx, %rdx
.Luf_done:
    addq $24, %rsp; popq %rbx; popq %r15; popq %r14; popq %r13; popq %r12; popq %rbp; ret

.section .note.GNU-stack,"",@progbits
