# Rill v1 Static Checker (zero execution, zero file I/O)
# Verifies undeclared vars (incl. $var in commands), unknown fns, and arity

.section .rodata
bi_print:       .ascii "print"
bi_len:         .ascii "len"
bi_read_file:   .ascii "read_file"
bi_write_file:  .ascii "write_file"
bi_byte_at:     .ascii "byte_at"
bi_chr:         .ascii "chr"
bi_to_str:      .ascii "to_str"
bi_slice:       .ascii "slice"
bi_list_push:   .ascii "list_push"
bi_list_set:    .ascii "list_set"
bi_argv:        .ascii "argv"
.align 8
bi_table:
    .quad bi_print,      5,  1
    .quad bi_len,        3,  1
    .quad bi_read_file,  9,  1
    .quad bi_write_file, 10, 2
    .quad bi_byte_at,    7,  2
    .quad bi_chr,        3,  1
    .quad bi_to_str,     6,  1
    .quad bi_slice,      5,  3
    .quad bi_list_push,  9,  2
    .quad bi_list_set,   8,  3
    .quad bi_argv,       4,  1
    .quad 0,             0,  0
msg_undecl:     .asciz "undeclared variable"
msg_unk_fn:     .asciz "unknown function"
msg_arity:      .asciz "wrong argument count"

.section .bss
.align 8
chk_fns:  .quad 0
chk_vars: .quad 0

.section .text

chk_add_fn:
    pushq %rbp; movq %rsp, %rbp; pushq %r12; pushq %r13
    movq %rdi, %r12; movq %rsi, %r13
    movq $24, %rdi; call mem_alloc
    movq %r12, (%rax); movq %r13, 8(%rax)
    movq chk_fns(%rip), %rcx; movq %rcx, 16(%rax); movq %rax, chk_fns(%rip)
    popq %r13; popq %r12; popq %rbp; ret

chk_find_fn:
    pushq %rbp; movq %rsp, %rbp; pushq %r12; pushq %r13
    movq %rdi, %r12; movq chk_fns(%rip), %r13
.Lff_loop:
    testq %r13, %r13; jz .Lff_none
    movq %r12, %rdi; movq (%r13), %rsi; call str_obj_eq
    testq %rax, %rax; jnz .Lff_hit
    movq 16(%r13), %r13; jmp .Lff_loop
.Lff_hit:  movq %r13, %rax; jmp .Lff_ret
.Lff_none: xorq %rax, %rax
.Lff_ret:  popq %r13; popq %r12; popq %rbp; ret

chk_add_var:
    pushq %rbp; movq %rsp, %rbp; pushq %r12; subq $8, %rsp
    movq %rdi, %r12; movq $16, %rdi; call mem_alloc
    movq %r12, (%rax)
    movq chk_vars(%rip), %rcx; movq %rcx, 8(%rax); movq %rax, chk_vars(%rip)
    addq $8, %rsp; popq %r12; popq %rbp; ret

chk_has_var:
    pushq %rbp; movq %rsp, %rbp; pushq %r12; pushq %r13
    movq %rdi, %r12; movq chk_vars(%rip), %r13
.Lhv_loop:
    testq %r13, %r13; jz .Lhv_no
    movq %r12, %rdi; movq (%r13), %rsi; call str_obj_eq
    testq %rax, %rax; jnz .Lhv_yes
    movq 8(%r13), %r13; jmp .Lhv_loop
.Lhv_yes: movq $1, %rax; jmp .Lhv_ret
.Lhv_no:  xorq %rax, %rax
.Lhv_ret: popq %r13; popq %r12; popq %rbp; ret

.globl check_program
check_program:
    pushq %rbp; movq %rsp, %rbp; pushq %r12; pushq %r13
    movq %rdi, %r12
    movq $0, chk_fns(%rip); movq $0, chk_vars(%rip)

    leaq bi_table(%rip), %r13
.Lbi_reg:
    cmpq $0, (%r13); je .Lp1_start
    movq (%r13), %rdi; movq 8(%r13), %rsi; call str_new
    movq %rax, %rdi; movq 16(%r13), %rsi; call chk_add_fn
    addq $24, %r13; jmp .Lbi_reg

.Lp1_start:
    movq 24(%r12), %r13
.Lp1_loop:
    testq %r13, %r13; jz .Lp2_start
    cmpq $5, (%r13); jne .Lp1_next
    movq 24(%r13), %rdi; movq 40(%r13), %rsi; call chk_add_fn
.Lp1_next:
    movq 56(%r13), %r13; jmp .Lp1_loop

.Lp2_start:
    movq 24(%r12), %r13
.Lp2_loop:
    testq %r13, %r13; jz .Lp2_done
    movq %r13, %rdi; call chk_stmt
    movq 56(%r13), %r13; jmp .Lp2_loop
.Lp2_done:
    popq %r13; popq %r12; popq %rbp; ret

chk_block:
    pushq %rbp; movq %rsp, %rbp; pushq %r12; pushq %r13
    movq chk_vars(%rip), %r12; movq 24(%rdi), %r13
.Lcb_loop:
    testq %r13, %r13; jz .Lcb_done
    movq %r13, %rdi; call chk_stmt
    movq 56(%r13), %r13; jmp .Lcb_loop
.Lcb_done:
    movq %r12, chk_vars(%rip)
    popq %r13; popq %r12; popq %rbp; ret

chk_stmt:
    pushq %rbp; movq %rsp, %rbp; pushq %r12; pushq %r13; pushq %r14; subq $8, %rsp
    movq %rdi, %r12; movq (%r12), %rax
    cmpq $1, %rax;  je .Lcs_let
    cmpq $2, %rax;  je .Lcs_assign
    cmpq $3, %rax;  je .Lcs_if
    cmpq $4, %rax;  je .Lcs_while
    cmpq $5, %rax;  je .Lcs_fn
    cmpq $6, %rax;  je .Lcs_ret
    cmpq $7, %rax;  je .Lcs_expr
    cmpq $8, %rax;  je .Lcs_cmd
    cmpq $11, %rax; je .Lcs_block
    jmp .Lcs_done

.Lcs_let:
    movq 32(%r12), %rdi; call chk_expr
    movq 24(%r12), %rdi; call chk_add_var; jmp .Lcs_done
.Lcs_assign:
    movq 24(%r12), %rdi; call chk_has_var
    testq %rax, %rax; jz .Ldie_undecl_r12
    movq 32(%r12), %rdi; call chk_expr; jmp .Lcs_done
.Lcs_if:
    movq 24(%r12), %rdi; call chk_expr
    movq 32(%r12), %rdi; call chk_block
    movq 40(%r12), %rdi; testq %rdi, %rdi; jz .Lcs_done
    call chk_block; jmp .Lcs_done
.Lcs_while:
    movq 24(%r12), %rdi; call chk_expr
    movq 32(%r12), %rdi; call chk_block; jmp .Lcs_done
.Lcs_fn:
    movq chk_vars(%rip), %r13; movq 32(%r12), %r14
.Lcs_fnp:
    testq %r14, %r14; jz .Lcs_fnb
    movq 24(%r14), %rdi; call chk_add_var
    movq 56(%r14), %r14; jmp .Lcs_fnp
.Lcs_fnb:
    movq 48(%r12), %rdi; call chk_block
    movq %r13, chk_vars(%rip); jmp .Lcs_done
.Lcs_ret:
    movq 24(%r12), %rdi; testq %rdi, %rdi; jz .Lcs_done
    call chk_expr; jmp .Lcs_done
.Lcs_expr:
    movq 24(%r12), %rdi; call chk_expr; jmp .Lcs_done
.Lcs_cmd:
    movq 24(%r12), %r13
.Lcs_cs:
    testq %r13, %r13; jz .Lcs_done
    movq 24(%r13), %r14
.Lcs_ca:
    testq %r14, %r14; jz .Lcs_csn
    cmpq $1, 24(%r14); jne .Lcs_can
    movq 32(%r14), %rdi; call chk_has_var
    testq %rax, %rax; jnz .Lcs_can
    movq 8(%r14), %rdi; movq 16(%r14), %rsi; leaq msg_undecl(%rip), %rdx; call die_loc
.Lcs_can:
    movq 56(%r14), %r14; jmp .Lcs_ca
.Lcs_csn:
    movq 56(%r13), %r13; jmp .Lcs_cs
.Lcs_block:
    movq %r12, %rdi; call chk_block; jmp .Lcs_done
.Ldie_undecl_r12:
    movq 8(%r12), %rdi; movq 16(%r12), %rsi; leaq msg_undecl(%rip), %rdx; call die_loc
.Lcs_done:
    addq $8, %rsp; popq %r14; popq %r13; popq %r12; popq %rbp; ret

chk_expr:
    pushq %rbp; movq %rsp, %rbp; pushq %r12; pushq %r13
    movq %rdi, %r12; movq (%r12), %rax
    cmpq $20, %rax; je .Lce_done
    cmpq $21, %rax; je .Lce_done
    cmpq $22, %rax; je .Lce_var
    cmpq $23, %rax; je .Lce_list
    cmpq $24, %rax; je .Lce_idx
    cmpq $25, %rax; je .Lce_call
    cmpq $26, %rax; je .Lce_neg
    cmpq $27, %rax; je .Lce_bin
    jmp .Lce_done
.Lce_var:
    movq 24(%r12), %rdi; call chk_has_var
    testq %rax, %rax; jnz .Lce_done
    leaq msg_undecl(%rip), %rdx; jmp .Lce_die
.Lce_list:
    movq 24(%r12), %r13
.Lce_ll:
    testq %r13, %r13; jz .Lce_done
    movq %r13, %rdi; call chk_expr
    movq 56(%r13), %r13; jmp .Lce_ll
.Lce_idx:
    movq 24(%r12), %rdi; call chk_expr
    movq 32(%r12), %rdi; call chk_expr; jmp .Lce_done
.Lce_call:
    movq 24(%r12), %rdi; call chk_find_fn
    testq %rax, %rax; jz .Lce_unk
    movq 8(%rax), %rcx; cmpq 40(%r12), %rcx; jne .Lce_arity
    movq 32(%r12), %r13
.Lce_al:
    testq %r13, %r13; jz .Lce_done
    movq %r13, %rdi; call chk_expr
    movq 56(%r13), %r13; jmp .Lce_al
.Lce_unk:   leaq msg_unk_fn(%rip), %rdx; jmp .Lce_die
.Lce_arity: leaq msg_arity(%rip), %rdx
.Lce_die:
    movq 8(%r12), %rdi; movq 16(%r12), %rsi; call die_loc
.Lce_neg:
    movq 24(%r12), %rdi; call chk_expr; jmp .Lce_done
.Lce_bin:
    movq 32(%r12), %rdi; call chk_expr
    movq 40(%r12), %rdi; call chk_expr
.Lce_done:
    popq %r13; popq %r12; popq %rbp; ret

.section .note.GNU-stack,"",@progbits
