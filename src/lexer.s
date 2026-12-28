# Rill v1 Lexer with 1-based line:col tracking and command mode
# Token struct (32 bytes): { kind(0), line(8), col(16), val(24) }

.section .rodata
kw_let:     .ascii "let"
kw_if:      .ascii "if"
kw_else:    .ascii "else"
kw_while:   .ascii "while"
kw_fn:      .ascii "fn"
kw_return:  .ascii "return"
.align 8
kw_table:
    .quad kw_let,    3, 5
    .quad kw_if,     2, 6
    .quad kw_else,   4, 7
    .quad kw_while,  5, 8
    .quad kw_fn,     2, 9
    .quad kw_return, 6, 10
    .quad 0,         0, 0
punct_chars: .ascii "(){}[],;+-*/%"
punct_kinds: .byte 11,12,13,14,15,16,17,18,20,21,22,23,24
msg_unterm:  .asciz "unterminated string"
msg_badch:   .asciz "unexpected character"
msg_badvar:  .asciz "invalid variable in command"

.section .bss
.align 8
lx_src:     .quad 0
lx_len:     .quad 0
lx_pos:     .quad 0
lx_line:    .quad 0
lx_col:     .quad 0
lx_toks:    .quad 0
lx_cnt:     .quad 0
lx_scratch: .quad 0

.section .text

lx_emit:
    movq lx_cnt(%rip), %rax
    shlq $5, %rax
    addq lx_toks(%rip), %rax
    movq %rdi, (%rax)
    movq %rsi, 8(%rax)
    movq %rdx, 16(%rax)
    movq %rcx, 24(%rax)
    incq lx_cnt(%rip)
    ret

is_ident_start:
    cmpb $'_', %al; je .Lis_yes
    cmpb $'a', %al; jb .Lis_up
    cmpb $'z', %al; jbe .Lis_yes
.Lis_up:
    cmpb $'A', %al; jb .Lis_no
    cmpb $'Z', %al; jbe .Lis_yes
.Lis_no:
    xorl %eax, %eax; ret
.Lis_yes:
    movl $1, %eax; ret

is_ident_cont:
    cmpb $'0', %al; jb is_ident_start
    cmpb $'9', %al; jbe .Lis_yes
    jmp is_ident_start

lx_skip_comment:
    movq lx_pos(%rip), %rcx
    cmpq lx_len(%rip), %rcx; jae .Lsc_done
    movq lx_src(%rip), %rax
    cmpb $'\n', (%rax, %rcx); je .Lsc_done
    incq lx_pos(%rip); incq lx_col(%rip)
    jmp lx_skip_comment
.Lsc_done:
    ret

# lx_read_string(sline=%rdi, scol=%rsi) -> %rax (String*)
lx_read_string:
    pushq %rbp; movq %rsp, %rbp
    pushq %r12; pushq %r13; pushq %r14; subq $8, %rsp
    movq %rdi, %r12; movq %rsi, %r13; xorq %r14, %r14
.Lrs_loop:
    movq lx_pos(%rip), %rcx
    cmpq lx_len(%rip), %rcx; jae .Lrs_unterm
    movq lx_src(%rip), %rax
    movzbl (%rax, %rcx), %edx
    incq lx_pos(%rip); incq lx_col(%rip)
    cmpb $'"', %dl; je .Lrs_done
    cmpb $'\n', %dl; je .Lrs_unterm
    cmpb $'\\', %dl; jne .Lrs_store
    movq lx_pos(%rip), %rcx
    cmpq lx_len(%rip), %rcx; jae .Lrs_unterm
    movq lx_src(%rip), %rax
    movzbl (%rax, %rcx), %edx
    incq lx_pos(%rip); incq lx_col(%rip)
    cmpb $'n', %dl; je .Lrs_n
    cmpb $'t', %dl; je .Lrs_t
    jmp .Lrs_store
.Lrs_n: movb $10, %dl; jmp .Lrs_store
.Lrs_t: movb $9, %dl
.Lrs_store:
    movq lx_scratch(%rip), %rax
    movb %dl, (%rax, %r14)
    incq %r14
    jmp .Lrs_loop
.Lrs_unterm:
    movq %r12, %rdi; movq %r13, %rsi; leaq msg_unterm(%rip), %rdx; call die_loc
.Lrs_done:
    movq lx_scratch(%rip), %rdi; movq %r14, %rsi; call str_new
    addq $8, %rsp; popq %r14; popq %r13; popq %r12; popq %rbp; ret

# lx_lex_cmd(): command mode until '\n' or EOF
lx_lex_cmd:
    pushq %rbp; movq %rsp, %rbp
    pushq %r12; pushq %r13; pushq %r14; subq $8, %rsp
.Lcmd_loop:
    movq lx_pos(%rip), %rcx
    cmpq lx_len(%rip), %rcx; jae .Lcmd_done
    movq lx_src(%rip), %rax
    movzbl (%rax, %rcx), %edx
    cmpb $' ', %dl;  je .Lcmd_ws
    cmpb $'\t', %dl; je .Lcmd_ws
    cmpb $'\r', %dl; je .Lcmd_ws
    cmpb $'\n', %dl; je .Lcmd_done
    cmpb $'#', %dl;  je .Lcmd_cmt
    cmpb $'|', %dl;  je .Lcmd_pipe
    cmpb $'"', %dl;  je .Lcmd_str
    cmpb $'$', %dl;  je .Lcmd_var
    jmp .Lcmd_word
.Lcmd_ws:
    incq lx_pos(%rip); incq lx_col(%rip); jmp .Lcmd_loop
.Lcmd_cmt:
    call lx_skip_comment; jmp .Lcmd_done
.Lcmd_pipe:
    movq $32, %rdi; movq lx_line(%rip), %rsi; movq lx_col(%rip), %rdx; xorq %rcx, %rcx
    call lx_emit
    incq lx_pos(%rip); incq lx_col(%rip); jmp .Lcmd_loop
.Lcmd_str:
    movq lx_line(%rip), %r12; movq lx_col(%rip), %r13
    incq lx_pos(%rip); incq lx_col(%rip)
    movq %r12, %rdi; movq %r13, %rsi; call lx_read_string
    movq $34, %rdi; movq %r12, %rsi; movq %r13, %rdx; movq %rax, %rcx; call lx_emit
    jmp .Lcmd_loop
.Lcmd_var:
    movq lx_line(%rip), %r12; movq lx_col(%rip), %r13
    incq lx_pos(%rip); incq lx_col(%rip)
    movq lx_pos(%rip), %r14
    cmpq lx_len(%rip), %r14; jae .Lcmd_badvar
    movq lx_src(%rip), %rax; movzbl (%rax, %r14), %eax
    call is_ident_start; testl %eax, %eax; jz .Lcmd_badvar
.Lcmd_vloop:
    movq lx_pos(%rip), %rcx
    cmpq lx_len(%rip), %rcx; jae .Lcmd_vemit
    movq lx_src(%rip), %rax; movzbl (%rax, %rcx), %eax
    call is_ident_cont; testl %eax, %eax; jz .Lcmd_vemit
    incq lx_pos(%rip); incq lx_col(%rip); jmp .Lcmd_vloop
.Lcmd_vemit:
    movq lx_src(%rip), %rdi; addq %r14, %rdi
    movq lx_pos(%rip), %rsi; subq %r14, %rsi; call str_new
    movq $35, %rdi; movq %r12, %rsi; movq %r13, %rdx; movq %rax, %rcx; call lx_emit
    jmp .Lcmd_loop
.Lcmd_badvar:
    movq %r12, %rdi; movq %r13, %rsi; leaq msg_badvar(%rip), %rdx; call die_loc
.Lcmd_word:
    movq lx_line(%rip), %r12; movq lx_col(%rip), %r13; movq lx_pos(%rip), %r14
.Lcmd_wloop:
    movq lx_pos(%rip), %rcx
    cmpq lx_len(%rip), %rcx; jae .Lcmd_wemit
    movq lx_src(%rip), %rax; movzbl (%rax, %rcx), %edx
    cmpb $' ', %dl;  je .Lcmd_wemit
    cmpb $'\t', %dl; je .Lcmd_wemit
    cmpb $'\r', %dl; je .Lcmd_wemit
    cmpb $'\n', %dl; je .Lcmd_wemit
    cmpb $'|', %dl;  je .Lcmd_wemit
    cmpb $'#', %dl;  je .Lcmd_wemit
    incq lx_pos(%rip); incq lx_col(%rip); jmp .Lcmd_wloop
.Lcmd_wemit:
    movq lx_src(%rip), %rdi; addq %r14, %rdi
    movq lx_pos(%rip), %rsi; subq %r14, %rsi; call str_new
    movq $33, %rdi; movq %r12, %rsi; movq %r13, %rdx; movq %rax, %rcx; call lx_emit
    jmp .Lcmd_loop
.Lcmd_done:
    addq $8, %rsp; popq %r14; popq %r13; popq %r12; popq %rbp; ret

# lex_all(src_ptr=%rdi, src_len=%rsi) -> %rax (Token*), %rdx (count)
.globl lex_all
lex_all:
    pushq %rbp; movq %rsp, %rbp
    pushq %r12; pushq %r13; pushq %r14; pushq %r15

    movq %rdi, lx_src(%rip); movq %rsi, lx_len(%rip)
    movq $0, lx_pos(%rip); movq $1, lx_line(%rip); movq $1, lx_col(%rip)
    movq $0, lx_cnt(%rip)

    leaq 2(%rsi), %rdi; shlq $5, %rdi; call mem_alloc
    movq %rax, lx_toks(%rip)
    movq lx_len(%rip), %rdi; incq %rdi; call mem_alloc
    movq %rax, lx_scratch(%rip)

.Lmain_loop:
    movq lx_pos(%rip), %rcx
    cmpq lx_len(%rip), %rcx; jae .Lemit_eof
    movq lx_src(%rip), %rax; movzbl (%rax, %rcx), %edx

    cmpb $' ', %dl;  je .Lskip_ws
    cmpb $'\t', %dl; je .Lskip_ws
    cmpb $'\r', %dl; je .Lskip_ws
    cmpb $'\n', %dl; je .Ldo_nl
    cmpb $'#', %dl;  je .Ldo_cmt
    cmpb $'$', %dl;  je .Ldo_dollar
    cmpb $'"', %dl;  je .Ldo_str
    cmpb $'0', %dl;  jb .Lnot_dig
    cmpb $'9', %dl;  jbe .Ldo_int
.Lnot_dig:
    movl %edx, %eax; call is_ident_start
    testl %eax, %eax; jnz .Ldo_ident
    jmp .Ldo_punct

.Lskip_ws:
    incq lx_pos(%rip); incq lx_col(%rip); jmp .Lmain_loop
.Ldo_nl:
    movq $1, %rdi; movq lx_line(%rip), %rsi; movq lx_col(%rip), %rdx; xorq %rcx, %rcx
    call lx_emit
    incq lx_pos(%rip); incq lx_line(%rip); movq $1, lx_col(%rip); jmp .Lmain_loop
.Ldo_cmt:
    call lx_skip_comment; jmp .Lmain_loop
.Ldo_dollar:
    movq $31, %rdi; movq lx_line(%rip), %rsi; movq lx_col(%rip), %rdx; xorq %rcx, %rcx
    call lx_emit
    incq lx_pos(%rip); incq lx_col(%rip)
    call lx_lex_cmd; jmp .Lmain_loop
.Ldo_str:
    movq lx_line(%rip), %r12; movq lx_col(%rip), %r13
    incq lx_pos(%rip); incq lx_col(%rip)
    movq %r12, %rdi; movq %r13, %rsi; call lx_read_string
    movq $3, %rdi; movq %r12, %rsi; movq %r13, %rdx; movq %rax, %rcx; call lx_emit
    jmp .Lmain_loop
.Ldo_int:
    movq lx_line(%rip), %r12; movq lx_col(%rip), %r13; xorq %r14, %r14
.Lint_loop:
    movq lx_pos(%rip), %rcx
    cmpq lx_len(%rip), %rcx; jae .Lint_emit
    movq lx_src(%rip), %rax; movzbl (%rax, %rcx), %edx
    cmpb $'0', %dl; jb .Lint_emit
    cmpb $'9', %dl; ja .Lint_emit
    imulq $10, %r14, %r14; subq $'0', %rdx; addq %rdx, %r14
    incq lx_pos(%rip); incq lx_col(%rip); jmp .Lint_loop
.Lint_emit:
    movq $2, %rdi; movq %r12, %rsi; movq %r13, %rdx; movq %r14, %rcx; call lx_emit
    jmp .Lmain_loop

.Ldo_ident:
    movq lx_line(%rip), %r12; movq lx_col(%rip), %r13; movq lx_pos(%rip), %r14
.Lid_loop:
    movq lx_pos(%rip), %rcx
    cmpq lx_len(%rip), %rcx; jae .Lid_kw
    movq lx_src(%rip), %rax; movzbl (%rax, %rcx), %eax
    call is_ident_cont; testl %eax, %eax; jz .Lid_kw
    incq lx_pos(%rip); incq lx_col(%rip); jmp .Lid_loop
.Lid_kw:
    leaq kw_table(%rip), %r15
.Lkw_loop:
    cmpq $0, (%r15); je .Lid_new
    movq lx_src(%rip), %rdi; addq %r14, %rdi
    movq lx_pos(%rip), %rsi; subq %r14, %rsi
    movq (%r15), %rdx; movq 8(%r15), %rcx
    call str_eq
    testq %rax, %rax; jnz .Lkw_hit
    addq $24, %r15; jmp .Lkw_loop
.Lkw_hit:
    movq 16(%r15), %rdi; jmp .Lemit_simple
.Lid_new:
    movq lx_src(%rip), %rdi; addq %r14, %rdi
    movq lx_pos(%rip), %rsi; subq %r14, %rsi; call str_new
    movq $4, %rdi; movq %r12, %rsi; movq %r13, %rdx; movq %rax, %rcx; call lx_emit
    jmp .Lmain_loop

.Ldo_punct:
    movq lx_line(%rip), %r12; movq lx_col(%rip), %r13
    movq lx_pos(%rip), %rcx; movq lx_src(%rip), %rax
    movzbl (%rax, %rcx), %edx
    incq lx_pos(%rip); incq lx_col(%rip)

    # Single-char punct table (13 entries)
    xorq %rcx, %rcx
    leaq punct_chars(%rip), %r14
    leaq punct_kinds(%rip), %r15
.Lpt_loop:
    cmpq $13, %rcx; jae .Lpt_two
    cmpb (%r14, %rcx), %dl; je .Lpt_hit
    incq %rcx; jmp .Lpt_loop
.Lpt_hit:
    movzbl (%r15, %rcx), %edi; jmp .Lemit_simple

.Lpt_two:
    cmpb $'=', %dl; je .Lp_eq
    cmpb $'!', %dl; je .Lp_bang
    cmpb $'<', %dl; je .Lp_lt
    cmpb $'>', %dl; je .Lp_gt
.Lbad_char:
    movq %r12, %rdi; movq %r13, %rsi; leaq msg_badch(%rip), %rdx; call die_loc

.Lp_eq:   movq $25, %rdi; movq $19, %rsi; jmp .Lp_chk_eq
.Lp_lt:   movq $28, %rdi; movq $27, %rsi; jmp .Lp_chk_eq
.Lp_gt:   movq $30, %rdi; movq $29, %rsi; jmp .Lp_chk_eq
.Lp_bang:
    movq lx_pos(%rip), %rcx; cmpq lx_len(%rip), %rcx; jae .Lbad_char
    movq lx_src(%rip), %rax; cmpb $'=', (%rax, %rcx); jne .Lbad_char
    incq lx_pos(%rip); incq lx_col(%rip); movq $26, %rdi; jmp .Lemit_simple
.Lp_chk_eq:
    movq lx_pos(%rip), %rcx; cmpq lx_len(%rip), %rcx; jae .Lp_single
    movq lx_src(%rip), %rax; cmpb $'=', (%rax, %rcx); jne .Lp_single
    incq lx_pos(%rip); incq lx_col(%rip); jmp .Lemit_simple
.Lp_single:
    movq %rsi, %rdi
.Lemit_simple:
    movq %r12, %rsi; movq %r13, %rdx; xorq %rcx, %rcx; call lx_emit
    jmp .Lmain_loop

.Lemit_eof:
    xorq %rdi, %rdi; movq lx_line(%rip), %rsi; movq lx_col(%rip), %rdx; xorq %rcx, %rcx
    call lx_emit
    movq lx_toks(%rip), %rax; movq lx_cnt(%rip), %rdx
    popq %r15; popq %r14; popq %r13; popq %r12; popq %rbp; ret

.section .note.GNU-stack,"",@progbits
