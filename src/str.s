# String utilities, integer formatting, I/O helpers, and diagnostics
# String struct: { int64 len (offset 0), char data[len+1] (offset 8, NUL-terminated) }

.section .rodata
str_nl:
    .ascii "\n"
str_colon:
    .ascii ":"
str_colon_sp:
    .ascii ": "

.section .text

# cstr_len(s=%rdi) -> %rax
.globl cstr_len
cstr_len:
    xorq %rax, %rax
.Lcstr_loop:
    cmpb $0, (%rdi, %rax)
    je .Lcstr_done
    incq %rax
    jmp .Lcstr_loop
.Lcstr_done:
    ret

# str_eq(a=%rdi, alen=%rsi, b=%rdx, blen=%rcx) -> %rax (1 or 0)
.globl str_eq
str_eq:
    cmpq %rcx, %rsi
    jne .Lseq_false
    xorq %r8, %r8
.Lseq_loop:
    cmpq %rsi, %r8
    je .Lseq_true
    movzbl (%rdi, %r8), %eax
    movzbl (%rdx, %r8), %r9d
    cmpl %r9d, %eax
    jne .Lseq_false
    incq %r8
    jmp .Lseq_loop
.Lseq_true:
    movq $1, %rax
    ret
.Lseq_false:
    xorq %rax, %rax
    ret

# str_obj_eq(s1=%rdi, s2=%rsi) -> %rax (1 or 0)
.globl str_obj_eq
str_obj_eq:
    movq (%rsi), %rcx           # s2->len
    leaq 8(%rsi), %rdx          # s2->data
    movq (%rdi), %rsi           # s1->len
    leaq 8(%rdi), %rdi          # s1->data
    jmp str_eq

# str_new(ptr=%rdi, len=%rsi) -> %rax (String*)
.globl str_new
str_new:
    pushq %rbp
    movq %rsp, %rbp
    pushq %rbx
    pushq %r12
    pushq %r13
    subq $8, %rsp

    movq %rdi, %r12             # ptr
    movq %rsi, %r13             # len
    leaq 9(%r13), %rdi
    call mem_alloc
    movq %rax, %rbx             # String*

    movq %r13, (%rbx)           # store len
    leaq 8(%rbx), %rdi
    movq %r12, %rsi
    movq %r13, %rdx
    call mem_cpy
    movb $0, 8(%rbx, %r13)      # NUL terminator

    movq %rbx, %rax
    addq $8, %rsp
    popq %r13
    popq %r12
    popq %rbx
    popq %rbp
    ret

# str_concat(s1=%rdi, s2=%rsi) -> %rax (String*)
.globl str_concat
str_concat:
    pushq %rbp
    movq %rsp, %rbp
    pushq %rbx
    pushq %r12
    pushq %r13
    pushq %r14

    movq %rdi, %r12             # s1
    movq %rsi, %r13             # s2
    movq (%r12), %r14
    addq (%r13), %r14           # total len

    leaq 9(%r14), %rdi
    call mem_alloc
    movq %rax, %rbx             # dst String*
    movq %r14, (%rbx)

    leaq 8(%rbx), %rdi
    leaq 8(%r12), %rsi
    movq (%r12), %rdx
    call mem_cpy

    movq (%r12), %rax
    leaq 8(%rbx, %rax), %rdi
    leaq 8(%r13), %rsi
    movq (%r13), %rdx
    call mem_cpy

    movb $0, 8(%rbx, %r14)
    movq %rbx, %rax

    popq %r14
    popq %r13
    popq %r12
    popq %rbx
    popq %rbp
    ret

# i64_fmt_buf(val=%rdi, buf_end=%rsi) -> %rax (start ptr), %rdx (len)
# Writes decimal representation backwards ending at buf_end (exclusive)
i64_fmt_buf:
    movq %rsi, %rcx             # cursor = buf_end
    xorl %r9d, %r9d             # neg flag = 0
    movq %rdi, %rax
    testq %rax, %rax
    jns .Lfmt_pos
    movl $1, %r9d
    negq %rax                   # unsigned magnitude works even for INT64_MIN
.Lfmt_pos:
    movq $10, %r8
.Lfmt_loop:
    xorq %rdx, %rdx
    divq %r8                    # rax = q, rdx = r
    addb $'0', %dl
    decq %rcx
    movb %dl, (%rcx)
    testq %rax, %rax
    jnz .Lfmt_loop

    testl %r9d, %r9d
    jz .Lfmt_done
    decq %rcx
    movb $'-', (%rcx)
.Lfmt_done:
    movq %rcx, %rax
    movq %rsi, %rdx
    subq %rcx, %rdx
    ret

# i64_to_str(val=%rdi) -> %rax (String*)
.globl i64_to_str
i64_to_str:
    pushq %rbp
    movq %rsp, %rbp
    subq $32, %rsp

    leaq 32(%rsp), %rsi
    call i64_fmt_buf            # rax = start, rdx = len
    movq %rax, %rdi
    movq %rdx, %rsi
    call str_new

    addq $32, %rsp
    popq %rbp
    ret

# write_all(fd=%rdi, ptr=%rsi, len=%rdx) -> %rax (0 ok, -1 err)
.globl write_all
write_all:
    pushq %rbp
    movq %rsp, %rbp
    pushq %r12
    pushq %r13
    pushq %r14
    subq $8, %rsp

    movq %rdi, %r12             # fd
    movq %rsi, %r13             # ptr
    movq %rdx, %r14             # rem
.Lwa_loop:
    testq %r14, %r14
    jz .Lwa_ok
    movq %r12, %rdi
    movq %r13, %rsi
    movq %r14, %rdx
    call sys_write
    cmpq $-4, %rax              # EINTR
    je .Lwa_loop
    testq %rax, %rax
    jle .Lwa_err
    addq %rax, %r13
    subq %rax, %r14
    jmp .Lwa_loop
.Lwa_ok:
    xorq %rax, %rax
    jmp .Lwa_ret
.Lwa_err:
    movq $-1, %rax
.Lwa_ret:
    addq $8, %rsp
    popq %r14
    popq %r13
    popq %r12
    popq %rbp
    ret

# write_cstr(fd=%rdi, cstr=%rsi)
.globl write_cstr
write_cstr:
    pushq %rbp
    movq %rsp, %rbp
    pushq %r12
    pushq %r13

    movq %rdi, %r12
    movq %rsi, %r13
    movq %r13, %rdi
    call cstr_len
    movq %r12, %rdi
    movq %r13, %rsi
    movq %rax, %rdx
    call write_all

    popq %r13
    popq %r12
    popq %rbp
    ret

# write_i64(fd=%rdi, val=%rsi)
.globl write_i64
write_i64:
    pushq %rbp
    movq %rsp, %rbp
    pushq %r12
    subq $40, %rsp

    movq %rdi, %r12
    movq %rsi, %rdi
    leaq 32(%rsp), %rsi
    call i64_fmt_buf            # rax = start, rdx = len
    movq %r12, %rdi
    movq %rax, %rsi
    call write_all

    addq $40, %rsp
    popq %r12
    popq %rbp
    ret

# die_msg(cstr=%rdi)
.globl die_msg
die_msg:
    pushq %rbp
    movq %rsp, %rbp
    movq %rdi, %rsi
    movq $2, %rdi
    call write_cstr
    movq $2, %rdi
    leaq str_nl(%rip), %rsi
    movq $1, %rdx
    call write_all
    movq $1, %rdi
    call sys_exit_group

# die_loc(line=%rdi, col=%rsi, cstr=%rdx)
.globl die_loc
die_loc:
    pushq %rbp
    movq %rsp, %rbp
    pushq %r12
    pushq %r13
    pushq %r14
    subq $8, %rsp

    movq %rdi, %r12             # line
    movq %rsi, %r13             # col
    movq %rdx, %r14             # cstr

    movq $2, %rdi
    movq %r12, %rsi
    call write_i64

    movq $2, %rdi
    leaq str_colon(%rip), %rsi
    movq $1, %rdx
    call write_all

    movq $2, %rdi
    movq %r13, %rsi
    call write_i64

    movq $2, %rdi
    leaq str_colon_sp(%rip), %rsi
    movq $2, %rdx
    call write_all

    movq $2, %rdi
    movq %r14, %rsi
    call write_cstr

    movq $2, %rdi
    leaq str_nl(%rip), %rsi
    movq $1, %rdx
    call write_all

    movq $1, %rdi
    call sys_exit_group

.section .note.GNU-stack,"",@progbits
