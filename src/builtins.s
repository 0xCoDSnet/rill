# Rill v1 Built-in Functions: print, len, read_file, write_file

.section .rodata
s_print:      .ascii "print"
s_len:        .ascii "len"
s_read_file:  .ascii "read_file"
s_write_file: .ascii "write_file"
s_nl:         .ascii "\n"
s_none:       .asciz "none"
s_lbr:        .ascii "["
s_rbr:        .ascii "]"
s_sep:        .ascii ", "
msg_open_r:   .asciz "read_file: cannot open file"
msg_read_e:   .asciz "read_file: read error"
msg_open_w:   .asciz "write_file: cannot open file"
msg_write_e:  .asciz "write_file: write error"
msg_len_t:    .asciz "len expects string or list"
msg_path_t:   .asciz "file path must be string"
msg_cont_t:   .asciz "write_file content must be string"

.section .text

# read_file_cstr(path_cstr=%rdi) -> %rax (String*)
.globl read_file_cstr
read_file_cstr:
    pushq %rbp
    movq %rsp, %rbp
    pushq %r12
    pushq %r13
    pushq %r14
    pushq %r15
    pushq %rbx
    subq $8, %rsp

    movq %rdi, %rsi             # path
    movq $-100, %rdi            # AT_FDCWD
    xorq %rdx, %rdx             # O_RDONLY
    xorq %rcx, %rcx             # mode = 0
    call sys_openat
    testq %rax, %rax
    js .Lrf_open_err
    movq %rax, %r12             # fd

    movq $4096, %r13            # cap
    movq %r13, %rdi
    call mem_alloc
    movq %rax, %r14             # buf
    xorq %r15, %r15             # total_len

.Lrf_loop:
    movq %r13, %rax
    subq %r15, %rax             # remaining space
    cmpq $1024, %rax
    jae .Lrf_do_read
    # Grow buffer 2x
    movq %r13, %rbx
    shlq $1, %r13
    movq %r13, %rdi
    call mem_alloc
    movq %rax, %rdi             # new_buf
    movq %r14, %rsi             # old_buf
    movq %r15, %rdx             # total_len
    movq %rax, %r14
    call mem_cpy
.Lrf_do_read:
    movq %r12, %rdi             # fd
    leaq (%r14, %r15), %rsi     # buf + total_len
    movq %r13, %rdx
    subq %r15, %rdx             # cap - total_len
    call sys_read
    cmpq $-4, %rax              # EINTR
    je .Lrf_do_read
    testq %rax, %rax
    js .Lrf_read_err
    jz .Lrf_eof
    addq %rax, %r15
    jmp .Lrf_loop

.Lrf_eof:
    movq %r12, %rdi
    call sys_close
    movq %r14, %rdi
    movq %r15, %rsi
    call str_new

    addq $8, %rsp
    popq %rbx
    popq %r15
    popq %r14
    popq %r13
    popq %r12
    popq %rbp
    ret

.Lrf_open_err:
    leaq msg_open_r(%rip), %rdi
    call die_msg
.Lrf_read_err:
    movq %r12, %rdi
    call sys_close
    leaq msg_read_e(%rip), %rdi
    call die_msg

# print_val_inline(tag=%rdi, val=%rsi)
print_val_inline:
    pushq %rbp
    movq %rsp, %rbp
    pushq %r12
    pushq %r13
    pushq %r14
    subq $8, %rsp

    cmpq $0, %rdi
    je .Lpvi_int
    cmpq $1, %rdi
    je .Lpvi_str
    cmpq $2, %rdi
    je .Lpvi_list
    movq $1, %rdi
    leaq s_none(%rip), %rsi
    call write_cstr
    jmp .Lpvi_done

.Lpvi_int:
    movq $1, %rdi
    call write_i64
    jmp .Lpvi_done

.Lpvi_str:
    movq $1, %rdi
    movq (%rsi), %rdx
    leaq 8(%rsi), %rsi
    call write_all
    jmp .Lpvi_done

.Lpvi_list:
    movq %rsi, %r12             # List*
    movq (%r12), %r13           # len
    xorq %r14, %r14             # idx
    movq $1, %rdi; leaq s_lbr(%rip), %rsi; movq $1, %rdx; call write_all
.Lpvi_lloop:
    cmpq %r13, %r14
    jae .Lpvi_ldone
    testq %r14, %r14
    jz .Lpvi_lelem
    movq $1, %rdi; leaq s_sep(%rip), %rsi; movq $2, %rdx; call write_all
.Lpvi_lelem:
    movq %r14, %rcx
    shlq $4, %rcx
    movq 16(%r12), %rax
    movq (%rax, %rcx), %rdi
    movq 8(%rax, %rcx), %rsi
    call print_val_inline
    incq %r14
    jmp .Lpvi_lloop
.Lpvi_ldone:
    movq $1, %rdi; leaq s_rbr(%rip), %rsi; movq $1, %rdx; call write_all

.Lpvi_done:
    addq $8, %rsp
    popq %r14
    popq %r13
    popq %r12
    popq %rbp
    ret

# try_eval_builtin(name=%rdi, args_head=%rsi, arg_cnt=%rdx) -> %rax (tag or -1), %rdx (val)
.globl try_eval_builtin
try_eval_builtin:
    pushq %rbp
    movq %rsp, %rbp
    pushq %r12
    pushq %r13
    pushq %r14
    pushq %r15

    movq %rdi, %r12             # name String*
    movq %rsi, %r13             # args_head

    # Check "print"
    leaq 8(%r12), %rdi; movq (%r12), %rsi; leaq s_print(%rip), %rdx; movq $5, %rcx
    call str_eq
    testq %rax, %rax
    jnz .Lbi_print

    # Check "len"
    leaq 8(%r12), %rdi; movq (%r12), %rsi; leaq s_len(%rip), %rdx; movq $3, %rcx
    call str_eq
    testq %rax, %rax
    jnz .Lbi_len

    # Check "read_file"
    leaq 8(%r12), %rdi; movq (%r12), %rsi; leaq s_read_file(%rip), %rdx; movq $9, %rcx
    call str_eq
    testq %rax, %rax
    jnz .Lbi_read_file

    # Check "write_file"
    leaq 8(%r12), %rdi; movq (%r12), %rsi; leaq s_write_file(%rip), %rdx; movq $10, %rcx
    call str_eq
    testq %rax, %rax
    jnz .Lbi_write_file

    movq %r12, %rdi
    movq %r13, %rsi
    call try_eval_builtin_ext
    jmp .Lbi_ret

.Lbi_print:
    movq %r13, %rdi
    call eval_expr              # rax=tag, rdx=val
    movq %rax, %rdi
    movq %rdx, %rsi
    call print_val_inline
    movq $1, %rdi
    leaq s_nl(%rip), %rsi
    movq $1, %rdx
    call write_all
    movq $3, %rax               # VAL_NONE
    xorq %rdx, %rdx
    jmp .Lbi_ret

.Lbi_len:
    movq %r13, %rdi
    call eval_expr
    cmpq $1, %rax               # VAL_STR
    je .Lbi_len_ok
    cmpq $2, %rax               # VAL_LIST
    je .Lbi_len_ok
    leaq msg_len_t(%rip), %rdi
    call die_msg
.Lbi_len_ok:
    movq (%rdx), %rdx           # both String and List store len at offset 0
    xorq %rax, %rax             # VAL_INT
    jmp .Lbi_ret

.Lbi_read_file:
    movq %r13, %rdi
    call eval_expr
    cmpq $1, %rax               # VAL_STR
    jne .Lbi_path_err
    leaq 8(%rdx), %rdi          # NUL-terminated path
    call read_file_cstr
    movq %rax, %rdx
    movq $1, %rax               # VAL_STR
    jmp .Lbi_ret

.Lbi_write_file:
    movq %r13, %rdi
    call eval_expr
    cmpq $1, %rax
    jne .Lbi_path_err
    movq %rdx, %r14             # path String*

    movq 56(%r13), %rdi         # 2nd arg
    call eval_expr
    cmpq $1, %rax
    jne .Lbi_cont_err
    movq %rdx, %r15             # content String*

    movq $-100, %rdi            # AT_FDCWD
    leaq 8(%r14), %rsi          # path
    movq $0x241, %rdx           # O_WRONLY | O_CREAT | O_TRUNC
    movq $420, %rcx             # 0644
    call sys_openat
    testq %rax, %rax
    js .Lbi_open_w_err
    movq %rax, %r12             # fd

    movq %r12, %rdi
    leaq 8(%r15), %rsi
    movq (%r15), %rdx
    call write_all
    testq %rax, %rax
    js .Lbi_write_err

    movq %r12, %rdi
    call sys_close
    movq $3, %rax               # VAL_NONE
    xorq %rdx, %rdx
    jmp .Lbi_ret

.Lbi_path_err:
    leaq msg_path_t(%rip), %rdi; call die_msg
.Lbi_cont_err:
    leaq msg_cont_t(%rip), %rdi; call die_msg
.Lbi_open_w_err:
    leaq msg_open_w(%rip), %rdi; call die_msg
.Lbi_write_err:
    movq %r12, %rdi; call sys_close
    leaq msg_write_e(%rip), %rdi; call die_msg

.Lbi_ret:
    popq %r15
    popq %r14
    popq %r13
    popq %r12
    popq %rbp
    ret

.section .note.GNU-stack,"",@progbits
