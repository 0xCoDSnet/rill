# Rill v1 Expression Evaluator (arithmetic, strings, lists, indexing, calls)

.section .rodata
msg_type_err: .asciz "runtime type error"
msg_div_zero: .asciz "division by zero"
msg_oob:      .asciz "list index out of bounds"
msg_unk_rt:   .asciz "unknown function"

.section .text

# eval_expr(node=%rdi) -> %rax (tag), %rdx (payload)
.globl eval_expr
eval_expr:
    pushq %rbp
    movq %rsp, %rbp
    pushq %r12
    pushq %r13
    pushq %r14
    pushq %r15
    pushq %rbx
    subq $8, %rsp

    movq %rdi, %r12
    movq (%r12), %rax
    cmpq $20, %rax; je .Lee_int
    cmpq $21, %rax; je .Lee_str
    cmpq $22, %rax; je .Lee_var
    cmpq $23, %rax; je .Lee_list
    cmpq $24, %rax; je .Lee_index
    cmpq $25, %rax; je .Lee_call
    cmpq $26, %rax; je .Lee_neg
    cmpq $27, %rax; je .Lee_binop
    jmp .Lrt_type_err

.Lee_int:
    xorq %rax, %rax             # VAL_INT
    movq 24(%r12), %rdx
    jmp .Lee_ret

.Lee_str:
    movq $1, %rax               # VAL_STR
    movq 24(%r12), %rdx
    jmp .Lee_ret

.Lee_var:
    movq 24(%r12), %rdi
    call env_get
    jmp .Lee_ret

.Lee_list:
    movq 32(%r12), %r13         # count
    movq $24, %rdi
    call mem_alloc
    movq %rax, %r14             # List* { len(0), cap(8), data(16) }
    movq %r13, (%r14)           # store len
    movq %r13, %rax
    cmpq $4, %rax
    jae .Llist_cap_ok
    movq $4, %rax
.Llist_cap_ok:
    movq %rax, 8(%r14)          # store cap = max(count, 4)
    movq %rax, %rdi
    shlq $4, %rdi               # cap * 16
    call mem_alloc
    movq %rax, 16(%r14)         # store data ptr
    movq 24(%r12), %r15         # elems head
    xorq %rbx, %rbx             # idx
.Llist_ev_loop:
    testq %r15, %r15
    jz .Llist_ev_done
    movq %r15, %rdi
    call eval_expr              # rax=tag, rdx=val
    movq %rbx, %rcx
    shlq $4, %rcx
    movq 16(%r14), %rsi
    movq %rax, (%rsi, %rcx)
    movq %rdx, 8(%rsi, %rcx)
    incq %rbx
    movq 56(%r15), %r15
    jmp .Llist_ev_loop
.Llist_ev_done:
    movq $2, %rax               # VAL_LIST
    movq %r14, %rdx
    jmp .Lee_ret

.Lee_index:
    movq 24(%r12), %rdi
    call eval_expr
    cmpq $2, %rax               # must be VAL_LIST
    jne .Lrt_type_err
    movq %rdx, %r13             # List*
    movq 32(%r12), %rdi
    call eval_expr
    cmpq $0, %rax               # must be VAL_INT
    jne .Lrt_type_err
    testq %rdx, %rdx
    js .Lrt_oob
    cmpq (%r13), %rdx
    jae .Lrt_oob
    shlq $4, %rdx
    movq 16(%r13), %rcx
    movq (%rcx, %rdx), %rax
    movq 8(%rcx, %rdx), %rdx
    jmp .Lee_ret

.Lee_call:
    movq 24(%r12), %rdi         # callee name
    movq 32(%r12), %rsi         # args head
    movq 40(%r12), %rdx         # arg count
    call try_eval_builtin
    cmpq $-1, %rax
    jne .Lee_ret

    # Look up user function in g_fns
    movq g_fns(%rip), %r13
.Lfn_find_loop:
    testq %r13, %r13
    jz .Lrt_unk_fn
    movq 24(%r12), %rdi
    movq (%r13), %rsi
    call str_obj_eq
    testq %rax, %rax
    jnz .Lfn_found
    movq 16(%r13), %r13
    jmp .Lfn_find_loop
.Lfn_found:
    movq 8(%r13), %rdi          # STMT_FN node
    movq 32(%r12), %rsi         # args head
    call eval_user_fn
    jmp .Lee_ret

.Lee_neg:
    movq 24(%r12), %rdi
    call eval_expr
    cmpq $0, %rax
    jne .Lrt_type_err
    negq %rdx
    jmp .Lee_ret

.Lee_binop:
    movq 32(%r12), %rdi         # lhs
    call eval_expr
    movq %rax, %r13             # l_tag
    movq %rdx, %r14             # l_val
    movq 40(%r12), %rdi         # rhs
    call eval_expr
    movq %rax, %r15             # r_tag
    movq %rdx, %rbx             # r_val

    movq 24(%r12), %rcx         # op tok kind
    cmpq $20, %rcx; je .Lb_plus
    cmpq $21, %rcx; je .Lb_minus
    cmpq $22, %rcx; je .Lb_star
    cmpq $23, %rcx; je .Lb_slash
    cmpq $24, %rcx; je .Lb_mod
    cmpq $25, %rcx; je .Lb_eqeq
    cmpq $26, %rcx; je .Lb_neq
    cmpq $27, %rcx; je .Lb_lt
    cmpq $28, %rcx; je .Lb_le
    cmpq $29, %rcx; je .Lb_gt
    cmpq $30, %rcx; je .Lb_ge
    jmp .Lrt_type_err

.Lb_plus:
    cmpq $0, %r13
    jne .Lb_plus_str
    cmpq $0, %r15
    jne .Lrt_type_err
    xorq %rax, %rax
    leaq (%r14, %rbx), %rdx
    jmp .Lee_ret
.Lb_plus_str:
    cmpq $1, %r13
    jne .Lrt_type_err
    cmpq $1, %r15
    jne .Lrt_type_err
    movq %r14, %rdi
    movq %rbx, %rsi
    call str_concat
    movq %rax, %rdx
    movq $1, %rax               # VAL_STR
    jmp .Lee_ret

.Lb_minus:
    cmpq $0, %r13; jne .Lrt_type_err
    cmpq $0, %r15; jne .Lrt_type_err
    xorq %rax, %rax
    movq %r14, %rdx
    subq %rbx, %rdx
    jmp .Lee_ret

.Lb_star:
    cmpq $0, %r13; jne .Lrt_type_err
    cmpq $0, %r15; jne .Lrt_type_err
    xorq %rax, %rax
    movq %r14, %rdx
    imulq %rbx, %rdx
    jmp .Lee_ret

.Lb_slash:
    cmpq $0, %r13; jne .Lrt_type_err
    cmpq $0, %r15; jne .Lrt_type_err
    testq %rbx, %rbx
    jz .Lrt_div0
    movq %r14, %rax
    cqo
    idivq %rbx
    movq %rax, %rdx
    xorq %rax, %rax
    jmp .Lee_ret

.Lb_mod:
    cmpq $0, %r13; jne .Lrt_type_err
    cmpq $0, %r15; jne .Lrt_type_err
    testq %rbx, %rbx
    jz .Lrt_div0
    movq %r14, %rax
    cqo
    idivq %rbx
    xorq %rax, %rax             # remainder already in %rdx
    jmp .Lee_ret

.Lb_eqeq:
    cmpq %r15, %r13
    jne .Lb_cmp_false
    cmpq $0, %r13
    je .Lb_eq_int
    cmpq $1, %r13
    je .Lb_eq_str
    jmp .Lb_cmp_false
.Lb_eq_int:
    xorq %rdx, %rdx
    cmpq %rbx, %r14
    sete %dl
    xorq %rax, %rax
    jmp .Lee_ret
.Lb_eq_str:
    movq %r14, %rdi
    movq %rbx, %rsi
    call str_obj_eq
    movq %rax, %rdx
    xorq %rax, %rax
    jmp .Lee_ret

.Lb_neq:
    cmpq %r15, %r13
    jne .Lb_cmp_true
    cmpq $0, %r13
    je .Lb_neq_int
    cmpq $1, %r13
    je .Lb_neq_str
    jmp .Lb_cmp_true
.Lb_neq_int:
    xorq %rdx, %rdx
    cmpq %rbx, %r14
    setne %dl
    xorq %rax, %rax
    jmp .Lee_ret
.Lb_neq_str:
    movq %r14, %rdi
    movq %rbx, %rsi
    call str_obj_eq
    xorq $1, %rax
    movq %rax, %rdx
    xorq %rax, %rax
    jmp .Lee_ret

.Lb_lt:
    cmpq $0, %r13; jne .Lrt_type_err
    cmpq $0, %r15; jne .Lrt_type_err
    xorq %rdx, %rdx; cmpq %rbx, %r14; setl %dl; xorq %rax, %rax; jmp .Lee_ret
.Lb_le:
    cmpq $0, %r13; jne .Lrt_type_err
    cmpq $0, %r15; jne .Lrt_type_err
    xorq %rdx, %rdx; cmpq %rbx, %r14; setle %dl; xorq %rax, %rax; jmp .Lee_ret
.Lb_gt:
    cmpq $0, %r13; jne .Lrt_type_err
    cmpq $0, %r15; jne .Lrt_type_err
    xorq %rdx, %rdx; cmpq %rbx, %r14; setg %dl; xorq %rax, %rax; jmp .Lee_ret
.Lb_ge:
    cmpq $0, %r13; jne .Lrt_type_err
    cmpq $0, %r15; jne .Lrt_type_err
    xorq %rdx, %rdx; cmpq %rbx, %r14; setge %dl; xorq %rax, %rax; jmp .Lee_ret

.Lb_cmp_false:
    xorq %rax, %rax; xorq %rdx, %rdx; jmp .Lee_ret
.Lb_cmp_true:
    xorq %rax, %rax; movq $1, %rdx; jmp .Lee_ret

.Lrt_type_err:
    movq 8(%r12), %rdi; movq 16(%r12), %rsi
    leaq msg_type_err(%rip), %rdx; call die_loc
.Lrt_div0:
    movq 8(%r12), %rdi; movq 16(%r12), %rsi
    leaq msg_div_zero(%rip), %rdx; call die_loc
.Lrt_oob:
    movq 8(%r12), %rdi; movq 16(%r12), %rsi
    leaq msg_oob(%rip), %rdx; call die_loc
.Lrt_unk_fn:
    movq 8(%r12), %rdi; movq 16(%r12), %rsi
    leaq msg_unk_rt(%rip), %rdx; call die_loc

.Lee_ret:
    addq $8, %rsp
    popq %rbx
    popq %r15
    popq %r14
    popq %r13
    popq %r12
    popq %rbp
    ret

.section .note.GNU-stack,"",@progbits
