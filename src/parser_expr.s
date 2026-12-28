# Rill v1 Expression Parser (precedence recursive descent)

.section .text

.globl parse_expr
parse_expr:
    jmp parse_cmp

# parse_cmp: == != < <= > >= (tokens 25..30)
parse_cmp:
    pushq %rbp
    movq %rsp, %rbp
    pushq %r12
    pushq %r13
    pushq %r14
    subq $8, %rsp

    call parse_add
    movq %rax, %r12
.Lcmp_loop:
    call p_peek_kind
    cmpq $25, %rax
    jb .Lcmp_done
    cmpq $30, %rax
    ja .Lcmp_done
    movq %rax, %r13             # op kind
    call p_advance
    call parse_add
    movq %rax, %r14             # rhs
    movq $27, %rdi              # EXPR_BINOP
    movq 8(%r12), %rsi
    movq 16(%r12), %rdx
    call ast_new
    movq %r13, 24(%rax)
    movq %r12, 32(%rax)
    movq %r14, 40(%rax)
    movq %rax, %r12
    jmp .Lcmp_loop
.Lcmp_done:
    movq %r12, %rax
    addq $8, %rsp
    popq %r14
    popq %r13
    popq %r12
    popq %rbp
    ret

# parse_add: + - (tokens 20..21)
parse_add:
    pushq %rbp
    movq %rsp, %rbp
    pushq %r12
    pushq %r13
    pushq %r14
    subq $8, %rsp

    call parse_mul
    movq %rax, %r12
.Ladd_loop:
    call p_peek_kind
    cmpq $20, %rax
    je .Ladd_op
    cmpq $21, %rax
    jne .Ladd_done
.Ladd_op:
    movq %rax, %r13
    call p_advance
    call parse_mul
    movq %rax, %r14
    movq $27, %rdi              # EXPR_BINOP
    movq 8(%r12), %rsi
    movq 16(%r12), %rdx
    call ast_new
    movq %r13, 24(%rax)
    movq %r12, 32(%rax)
    movq %r14, 40(%rax)
    movq %rax, %r12
    jmp .Ladd_loop
.Ladd_done:
    movq %r12, %rax
    addq $8, %rsp
    popq %r14
    popq %r13
    popq %r12
    popq %rbp
    ret

# parse_mul: * / % (tokens 22..24)
parse_mul:
    pushq %rbp
    movq %rsp, %rbp
    pushq %r12
    pushq %r13
    pushq %r14
    subq $8, %rsp

    call parse_unary
    movq %rax, %r12
.Lmul_loop:
    call p_peek_kind
    cmpq $22, %rax
    jb .Lmul_done
    cmpq $24, %rax
    ja .Lmul_done
    movq %rax, %r13
    call p_advance
    call parse_unary
    movq %rax, %r14
    movq $27, %rdi              # EXPR_BINOP
    movq 8(%r12), %rsi
    movq 16(%r12), %rdx
    call ast_new
    movq %r13, 24(%rax)
    movq %r12, 32(%rax)
    movq %r14, 40(%rax)
    movq %rax, %r12
    jmp .Lmul_loop
.Lmul_done:
    movq %r12, %rax
    addq $8, %rsp
    popq %r14
    popq %r13
    popq %r12
    popq %rbp
    ret

# parse_unary: -expr | postfix
parse_unary:
    call p_peek_kind
    cmpq $21, %rax              # TOK_MINUS
    jne parse_postfix
    pushq %rbp
    movq %rsp, %rbp
    pushq %r12
    pushq %r13
    call p_advance
    movq %rax, %r12             # minus tok
    call parse_unary
    movq %rax, %r13             # operand
    movq $26, %rdi              # EXPR_NEG
    movq 8(%r12), %rsi
    movq 16(%r12), %rdx
    call ast_new
    movq %r13, 24(%rax)
    popq %r13
    popq %r12
    popq %rbp
    ret

# parse_postfix: primary ('[' expr ']')*
parse_postfix:
    pushq %rbp
    movq %rsp, %rbp
    pushq %r12
    pushq %r13
    call parse_primary
    movq %rax, %r12
.Lpf_loop:
    call p_peek_kind
    cmpq $15, %rax              # TOK_LBRACK
    jne .Lpf_done
    call p_advance
    call parse_expr
    movq %rax, %r13             # index expr
    movq $16, %rdi              # TOK_RBRACK
    call p_expect
    movq $24, %rdi              # EXPR_INDEX
    movq 8(%r12), %rsi
    movq 16(%r12), %rdx
    call ast_new
    movq %r12, 24(%rax)
    movq %r13, 32(%rax)
    movq %rax, %r12
    jmp .Lpf_loop
.Lpf_done:
    movq %r12, %rax
    popq %r13
    popq %r12
    popq %rbp
    ret

# parse_primary: INT | STR | IDENT | IDENT(args) | (expr) | [elems]
parse_primary:
    pushq %rbp
    movq %rsp, %rbp
    pushq %r12
    pushq %r13
    pushq %r14
    pushq %r15

    call p_peek_kind
    cmpq $2, %rax;  je .Lpr_int
    cmpq $3, %rax;  je .Lpr_str
    cmpq $4, %rax;  je .Lpr_ident
    cmpq $11, %rax; je .Lpr_paren
    cmpq $15, %rax; je .Lpr_list
    call p_die_cur

.Lpr_int:
    call p_advance
    movq %rax, %r12
    movq $20, %rdi              # EXPR_INT
    movq 8(%r12), %rsi
    movq 16(%r12), %rdx
    call ast_new
    movq 24(%r12), %rcx
    movq %rcx, 24(%rax)
    jmp .Lpr_ret

.Lpr_str:
    call p_advance
    movq %rax, %r12
    movq $21, %rdi              # EXPR_STR
    movq 8(%r12), %rsi
    movq 16(%r12), %rdx
    call ast_new
    movq 24(%r12), %rcx
    movq %rcx, 24(%rax)
    jmp .Lpr_ret

.Lpr_ident:
    call p_advance
    movq %rax, %r12             # ident tok
    call p_peek_kind
    cmpq $11, %rax              # TOK_LPAREN -> call
    je .Lpr_call
    movq $22, %rdi              # EXPR_VAR
    movq 8(%r12), %rsi
    movq 16(%r12), %rdx
    call ast_new
    movq 24(%r12), %rcx
    movq %rcx, 24(%rax)
    jmp .Lpr_ret

.Lpr_call:
    call p_advance              # '('
    xorq %r13, %r13             # args head
    xorq %r14, %r14             # args tail
    xorq %r15, %r15             # arg count
    call p_peek_kind
    cmpq $12, %rax              # ')'
    je .Lcall_done
.Lcall_loop:
    call parse_expr
    testq %r13, %r13
    jnz .Lcall_app
    movq %rax, %r13
    jmp .Lcall_tail
.Lcall_app:
    movq %rax, 56(%r14)
.Lcall_tail:
    movq %rax, %r14
    incq %r15
    call p_peek_kind
    cmpq $17, %rax              # ','
    jne .Lcall_done
    call p_advance
    jmp .Lcall_loop
.Lcall_done:
    movq $12, %rdi              # ')'
    call p_expect
    movq $25, %rdi              # EXPR_CALL
    movq 8(%r12), %rsi
    movq 16(%r12), %rdx
    call ast_new
    movq 24(%r12), %rcx
    movq %rcx, 24(%rax)         # callee String*
    movq %r13, 32(%rax)         # args head
    movq %r15, 40(%rax)         # arg count
    jmp .Lpr_ret

.Lpr_paren:
    call p_advance              # '('
    call parse_expr
    movq %rax, %r12
    movq $12, %rdi              # ')'
    call p_expect
    movq %r12, %rax
    jmp .Lpr_ret

.Lpr_list:
    call p_advance              # '['
    movq %rax, %r12
    xorq %r13, %r13             # elems head
    xorq %r14, %r14             # elems tail
    xorq %r15, %r15             # elem count
    call p_peek_kind
    cmpq $16, %rax              # ']'
    je .Llist_done
.Llist_loop:
    call parse_expr
    testq %r13, %r13
    jnz .Llist_app
    movq %rax, %r13
    jmp .Llist_tail
.Llist_app:
    movq %rax, 56(%r14)
.Llist_tail:
    movq %rax, %r14
    incq %r15
    call p_peek_kind
    cmpq $17, %rax              # ','
    jne .Llist_done
    call p_advance
    jmp .Llist_loop
.Llist_done:
    movq $16, %rdi              # ']'
    call p_expect
    movq $23, %rdi              # EXPR_LIST
    movq 8(%r12), %rsi
    movq 16(%r12), %rdx
    call ast_new
    movq %r13, 24(%rax)         # elems head
    movq %r15, 32(%rax)         # elem count

.Lpr_ret:
    popq %r15
    popq %r14
    popq %r13
    popq %r12
    popq %rbp
    ret

.section .note.GNU-stack,"",@progbits
