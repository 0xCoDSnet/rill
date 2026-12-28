# Rill v1.1 Extended Built-in Functions:
# byte_at, chr, to_str, slice, list_push, list_set, argv

.section .rodata
s_byte_at:    .ascii "byte_at"
s_chr:        .ascii "chr"
s_to_str:     .ascii "to_str"
s_slice:      .ascii "slice"
s_list_push:  .ascii "list_push"
s_list_set:   .ascii "list_set"
s_argv:       .ascii "argv"
msg_ext_type: .asciz "builtin type error"
msg_ext_oob:  .asciz "builtin index out of bounds"

.section .text

# try_eval_builtin_ext(name=%rdi, args_head=%rsi) -> %rax (tag or -1), %rdx (val)
.globl try_eval_builtin_ext
try_eval_builtin_ext:
    pushq %rbp
    movq %rsp, %rbp
    pushq %r12
    pushq %r13
    pushq %r14
    pushq %r15
    pushq %rbx
    subq $24, %rsp

    movq %rdi, %r12             # name String*
    movq %rsi, %r13             # args_head

    # Check "byte_at"
    leaq 8(%r12), %rdi; movq (%r12), %rsi; leaq s_byte_at(%rip), %rdx; movq $7, %rcx
    call str_eq
    testq %rax, %rax
    jnz .Lext_byte_at

    # Check "chr"
    leaq 8(%r12), %rdi; movq (%r12), %rsi; leaq s_chr(%rip), %rdx; movq $3, %rcx
    call str_eq
    testq %rax, %rax
    jnz .Lext_chr

    # Check "to_str"
    leaq 8(%r12), %rdi; movq (%r12), %rsi; leaq s_to_str(%rip), %rdx; movq $6, %rcx
    call str_eq
    testq %rax, %rax
    jnz .Lext_to_str

    # Check "slice"
    leaq 8(%r12), %rdi; movq (%r12), %rsi; leaq s_slice(%rip), %rdx; movq $5, %rcx
    call str_eq
    testq %rax, %rax
    jnz .Lext_slice

    # Check "list_push"
    leaq 8(%r12), %rdi; movq (%r12), %rsi; leaq s_list_push(%rip), %rdx; movq $9, %rcx
    call str_eq
    testq %rax, %rax
    jnz .Lext_list_push

    # Check "list_set"
    leaq 8(%r12), %rdi; movq (%r12), %rsi; leaq s_list_set(%rip), %rdx; movq $8, %rcx
    call str_eq
    testq %rax, %rax
    jnz .Lext_list_set

    # Check "argv"
    leaq 8(%r12), %rdi; movq (%r12), %rsi; leaq s_argv(%rip), %rdx; movq $4, %rcx
    call str_eq
    testq %rax, %rax
    jnz .Lext_argv

    movq $-1, %rax
    xorq %rdx, %rdx
    jmp .Lext_ret

# byte_at(s, i) -> VAL_INT (unsigned byte)
.Lext_byte_at:
    movq %r13, %rdi
    call eval_expr
    cmpq $1, %rax               # VAL_STR
    jne .Lext_type_err
    movq %rdx, %r14             # s

    movq 56(%r13), %rdi
    call eval_expr
    cmpq $0, %rax               # VAL_INT
    jne .Lext_type_err
    testq %rdx, %rdx
    js .Lext_oob_err
    cmpq (%r14), %rdx
    jae .Lext_oob_err
    movzbq 8(%r14, %rdx), %rdx
    xorq %rax, %rax             # VAL_INT
    jmp .Lext_ret

# chr(n) -> VAL_STR (1-byte string)
.Lext_chr:
    movq %r13, %rdi
    call eval_expr
    cmpq $0, %rax               # VAL_INT
    jne .Lext_type_err
    movb %dl, (%rsp)
    movq %rsp, %rdi
    movq $1, %rsi
    call str_new
    movq %rax, %rdx
    movq $1, %rax               # VAL_STR
    jmp .Lext_ret

# to_str(x) -> VAL_STR
.Lext_to_str:
    movq %r13, %rdi
    call eval_expr
    cmpq $1, %rax               # VAL_STR
    je .Lext_ret
    cmpq $0, %rax               # VAL_INT
    jne .Lext_type_err
    movq %rdx, %rdi
    call i64_to_str
    movq %rax, %rdx
    movq $1, %rax               # VAL_STR
    jmp .Lext_ret

# slice(s, start, end) -> VAL_STR
.Lext_slice:
    movq %r13, %rdi
    call eval_expr
    cmpq $1, %rax               # VAL_STR
    jne .Lext_type_err
    movq %rdx, %r14             # s

    movq 56(%r13), %r15         # arg1 node
    movq %r15, %rdi
    call eval_expr
    cmpq $0, %rax               # VAL_INT
    jne .Lext_type_err
    movq %rdx, %rbx             # start

    movq 56(%r15), %rdi         # arg2 node
    call eval_expr
    cmpq $0, %rax               # VAL_INT
    jne .Lext_type_err          # %rdx = end

    movq (%r14), %rcx           # s->len
    testq %rbx, %rbx
    jns .Lsl_s_ge0
    xorq %rbx, %rbx
.Lsl_s_ge0:
    cmpq %rcx, %rbx
    jle .Lsl_s_ok
    movq %rcx, %rbx
.Lsl_s_ok:
    cmpq %rbx, %rdx
    jge .Lsl_e_ges
    movq %rbx, %rdx
.Lsl_e_ges:
    cmpq %rcx, %rdx
    jle .Lsl_e_ok
    movq %rcx, %rdx
.Lsl_e_ok:
    subq %rbx, %rdx             # end - start
    leaq 8(%r14, %rbx), %rdi    # s->data + start
    movq %rdx, %rsi
    call str_new
    movq %rax, %rdx
    movq $1, %rax               # VAL_STR
    jmp .Lext_ret

# list_push(xs, v) -> VAL_LIST (xs)
.Lext_list_push:
    movq %r13, %rdi
    call eval_expr
    cmpq $2, %rax               # VAL_LIST
    jne .Lext_type_err
    movq %rdx, %r14             # xs

    movq 56(%r13), %rdi
    call eval_expr
    movq %rax, %r15             # v.tag
    movq %rdx, %rbx             # v.val

    movq (%r14), %rax           # len
    movq 8(%r14), %rcx          # cap
    cmpq %rcx, %rax
    jb .Llp_store

    shlq $1, %rcx               # new_cap = cap * 2
    testq %rcx, %rcx
    jnz .Llp_cap_ok
    movq $8, %rcx
.Llp_cap_ok:
    movq %rcx, (%rsp)           # save new_cap
    movq %rcx, %rdi
    shlq $4, %rdi               # new_cap * 16
    call mem_alloc
    movq %rax, 8(%rsp)          # save new_buf
    movq %rax, %rdi             # dst
    movq 16(%r14), %rsi         # old data
    movq (%r14), %rdx
    shlq $4, %rdx               # len * 16
    call mem_cpy
    movq 8(%rsp), %rax
    movq %rax, 16(%r14)         # xs->data = new_buf
    movq (%rsp), %rcx
    movq %rcx, 8(%r14)          # xs->cap = new_cap

.Llp_store:
    movq (%r14), %rcx           # len
    movq %rcx, %rax
    shlq $4, %rax
    movq 16(%r14), %rsi         # data
    movq %r15, (%rsi, %rax)
    movq %rbx, 8(%rsi, %rax)
    incq %rcx
    movq %rcx, (%r14)
    movq $2, %rax               # VAL_LIST
    movq %r14, %rdx
    jmp .Lext_ret

# list_set(xs, i, v) -> VAL_NONE
.Lext_list_set:
    movq %r13, %rdi
    call eval_expr
    cmpq $2, %rax               # VAL_LIST
    jne .Lext_type_err
    movq %rdx, %r14             # xs

    movq 56(%r13), %r15         # arg1 node
    movq %r15, %rdi
    call eval_expr
    cmpq $0, %rax               # VAL_INT
    jne .Lext_type_err
    movq %rdx, %rbx             # idx

    movq 56(%r15), %rdi         # arg2 node
    call eval_expr              # rax=v.tag, rdx=v.val

    testq %rbx, %rbx
    js .Lext_oob_err
    cmpq (%r14), %rbx
    jae .Lext_oob_err
    shlq $4, %rbx
    movq 16(%r14), %rcx         # data
    movq %rax, (%rcx, %rbx)
    movq %rdx, 8(%rcx, %rbx)
    movq $3, %rax               # VAL_NONE
    xorq %rdx, %rdx
    jmp .Lext_ret

# argv(i) -> VAL_STR
.Lext_argv:
    movq %r13, %rdi
    call eval_expr
    cmpq $0, %rax               # VAL_INT
    jne .Lext_type_err
    testq %rdx, %rdx
    js .Lext_oob_err
    cmpq g_script_argc(%rip), %rdx
    jae .Lext_oob_err
    movq g_script_argv(%rip), %rax
    movq (%rax, %rdx, 8), %r14  # cstr
    movq %r14, %rdi
    call cstr_len
    movq %r14, %rdi
    movq %rax, %rsi
    call str_new
    movq %rax, %rdx
    movq $1, %rax               # VAL_STR
    jmp .Lext_ret

.Lext_type_err:
    leaq msg_ext_type(%rip), %rdi
    call die_msg
.Lext_oob_err:
    leaq msg_ext_oob(%rip), %rdi
    call die_msg

.Lext_ret:
    addq $24, %rsp
    popq %rbx
    popq %r15
    popq %r14
    popq %r13
    popq %r12
    popq %rbp
    ret

.section .note.GNU-stack,"",@progbits
