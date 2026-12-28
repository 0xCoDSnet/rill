# Rill v1 External Command & Pipeline Executor (direct execve, zero shell)
# AST: STMT_CMD(8) { stages(24), stage_cnt(32) }
#      CMD_STAGE(9) { args(24), arg_cnt(32), next(56) }
#      CMD_ARG(10) { is_var(24), str_obj(32), next(56) }

.section .rodata
msg_cmd_type: .asciz "runtime error: command arg must be string or int"
msg_pipe_err: .asciz "runtime error: pipe failed"
msg_fork_err: .asciz "runtime error: fork failed"

.section .text

# build_stage_argv(stage=%rdi) -> %rax (char **argv)
build_stage_argv:
    pushq %rbp; movq %rsp, %rbp
    pushq %r12; pushq %r13; pushq %r14; subq $8, %rsp
    movq 24(%rdi), %r13         # arg_head
    movq 32(%rdi), %rax         # arg_cnt
    incq %rax
    shlq $3, %rax
    movq %rax, %rdi
    call mem_alloc
    movq %rax, %r12             # argv
    xorq %r14, %r14             # idx = 0
.Lba_loop:
    testq %r13, %r13; jz .Lba_done
    cmpq $0, 24(%r13); jne .Lba_var
    movq 32(%r13), %rax
    leaq 8(%rax), %rax
    jmp .Lba_store
.Lba_var:
    movq 32(%r13), %rdi
    call env_get                # rax=tag, rdx=payload
    cmpq $1, %rax; je .Lba_vstr
    cmpq $0, %rax; je .Lba_vint
    leaq msg_cmd_type(%rip), %rdi
    call die_msg
.Lba_vstr:
    leaq 8(%rdx), %rax
    jmp .Lba_store
.Lba_vint:
    movq %rdx, %rdi
    call i64_to_str
    leaq 8(%rax), %rax
.Lba_store:
    movq %rax, (%r12, %r14, 8)
    incq %r14
    movq 56(%r13), %r13
    jmp .Lba_loop
.Lba_done:
    movq $0, (%r12, %r14, 8)
    movq %r12, %rax
    addq $8, %rsp; popq %r14; popq %r13; popq %r12; popq %rbp; ret

# find_path_env() -> %rax (char* after "PATH=", or 0)
find_path_env:
    movq g_envp(%rip), %rcx
    testq %rcx, %rcx; jz .Lfp_none
.Lfp_loop:
    movq (%rcx), %rax
    testq %rax, %rax; jz .Lfp_none
    cmpb $'P', (%rax); jne .Lfp_next
    cmpb $'A', 1(%rax); jne .Lfp_next
    cmpb $'T', 2(%rax); jne .Lfp_next
    cmpb $'H', 3(%rax); jne .Lfp_next
    cmpb $'=', 4(%rax); jne .Lfp_next
    addq $5, %rax
    ret
.Lfp_next:
    addq $8, %rcx
    jmp .Lfp_loop
.Lfp_none:
    xorq %rax, %rax
    ret

# exec_with_path(argv=%rdi) - noreturn (exits 127 on failure)
exec_with_path:
    pushq %rbp; movq %rsp, %rbp
    pushq %r12; pushq %r13; pushq %r14; pushq %r15; pushq %rbx; subq $8, %rsp
    movq %rdi, %r12             # argv
    movq (%r12), %r13           # cmd = argv[0]
    testq %r13, %r13; jz .Lew_fail

    # Check if cmd contains '/'
    movq %r13, %rcx
.Lew_slash:
    movzbl (%rcx), %eax
    testl %eax, %eax; jz .Lew_path
    cmpb $'/', %al; je .Lew_direct
    incq %rcx; jmp .Lew_slash

.Lew_direct:
    movq %r13, %rdi
    movq %r12, %rsi
    movq g_envp(%rip), %rdx
    call sys_execve
    jmp .Lew_fail

.Lew_path:
    movq %r13, %rdi
    call cstr_len
    movq %rax, %r14             # cmd_len
    testq %r14, %r14; jz .Lew_fail

    call find_path_env
    testq %rax, %rax; jz .Lew_fail
    movq %rax, %r15             # path cursor

.Lew_ploop:
    movq %r15, %rbx             # segment end
.Lew_scan:
    movzbl (%rbx), %eax
    testl %eax, %eax; jz .Lew_try
    cmpb $':', %al; je .Lew_try
    incq %rbx; jmp .Lew_scan

.Lew_try:
    movq %rbx, %rcx
    subq %r15, %rcx             # dir_len
    leaq 4(%rcx, %r14), %rdi    # room for "." + "/" + cmd + NUL
    call mem_alloc              # rax = candidate buf
    movq %rax, %rdi             # dst
    movq %rbx, %rcx
    subq %r15, %rcx             # dir_len
    testq %rcx, %rcx; jnz .Lew_hasdir
    movb $'.', (%rdi)
    movb $'/', 1(%rdi)
    leaq 2(%rdi), %rdi
    jmp .Lew_cpcmd
.Lew_hasdir:
    pushq %rax
    movq %r15, %rsi
    movq %rcx, %rdx
    call mem_cpy
    popq %rax
    movq %rbx, %rcx
    subq %r15, %rcx
    movb $'/', (%rax, %rcx)
    leaq 1(%rax, %rcx), %rdi
.Lew_cpcmd:
    pushq %rax
    movq %r13, %rsi
    movq %r14, %rdx
    call mem_cpy
    movb $0, (%rax, %r14)       # mem_cpy returns dst in %rax
    popq %rdi                   # candidate buf
    movq %r12, %rsi             # argv
    movq g_envp(%rip), %rdx     # envp
    call sys_execve

    cmpb $0, (%rbx); je .Lew_fail
    leaq 1(%rbx), %r15
    jmp .Lew_ploop

.Lew_fail:
    movq $127, %rdi
    call sys_exit_group

# close_all_pipes(pipes=%rdi, count=%rsi)
close_all_pipes:
    pushq %rbp; movq %rsp, %rbp
    pushq %r12; pushq %r13; pushq %r14; subq $8, %rsp
    movq %rdi, %r12             # pipes
    movq %rsi, %r13             # count
    xorq %r14, %r14             # i
.Lcp_loop:
    cmpq %r13, %r14; jae .Lcp_done
    movslq (%r12, %r14, 8), %rdi
    call sys_close
    movslq 4(%r12, %r14, 8), %rdi
    call sys_close
    incq %r14; jmp .Lcp_loop
.Lcp_done:
    addq $8, %rsp; popq %r14; popq %r13; popq %r12; popq %rbp; ret

# exec_cmd_stmt(node=%rdi)
# Stack layout:
#   0(%rsp)  = pids (int64*)
#   8(%rsp)  = fail_code (int64)
#   16(%rsp) = wstatus (int32)
#   24(%rsp) = pipe_cnt (int64)
.globl exec_cmd_stmt
exec_cmd_stmt:
    pushq %rbp; movq %rsp, %rbp
    pushq %r12; pushq %r13; pushq %r14; pushq %r15; pushq %rbx
    subq $40, %rsp

    movq 24(%rdi), %r15         # stage_head
    movq 32(%rdi), %r12         # N = stage_cnt

    # Build argv for every stage before creating pipes or forking
    movq %r12, %rdi; shlq $3, %rdi; call mem_alloc
    movq %rax, %r13             # argvs (char***)
    xorq %rbx, %rbx
.Lec_bargv:
    cmpq %r12, %rbx; jae .Lec_pipes
    movq %r15, %rdi; call build_stage_argv
    movq %rax, (%r13, %rbx, 8)
    movq 56(%r15), %r15
    incq %rbx; jmp .Lec_bargv

.Lec_pipes:
    movq %r12, %rdi; shlq $3, %rdi; call mem_alloc
    movq %rax, (%rsp)           # pids
    leaq -1(%r12), %rax
    movq %rax, 24(%rsp)         # pipe_cnt = N - 1
    xorq %r14, %r14             # pipes = NULL
    testq %rax, %rax; jz .Lec_fork_init

    shlq $3, %rax; movq %rax, %rdi; call mem_alloc
    movq %rax, %r14             # pipes
    xorq %rbx, %rbx
.Lec_mkpipe:
    cmpq 24(%rsp), %rbx; jae .Lec_fork_init
    leaq (%r14, %rbx, 8), %rdi
    call sys_pipe
    testq %rax, %rax; js .Lec_pipe_err
    incq %rbx; jmp .Lec_mkpipe

.Lec_fork_init:
    xorq %rbx, %rbx             # i = 0
.Lec_floop:
    cmpq %r12, %rbx; jae .Lec_parent_close
    call sys_fork
    testq %rax, %rax; js .Lec_fork_err
    jnz .Lec_parent_save

    # Child process for stage i (%rbx)
    testq %rbx, %rbx; jz .Lec_ch_out
    movslq -8(%r14, %rbx, 8), %rdi
    xorq %rsi, %rsi             # STDIN_FILENO
    call sys_dup2
    testq %rax, %rax; js .Lec_ch_dup_err
.Lec_ch_out:
    leaq 1(%rbx), %rax
    cmpq %r12, %rax; jae .Lec_ch_close
    movslq 4(%r14, %rbx, 8), %rdi
    movq $1, %rsi               # STDOUT_FILENO
    call sys_dup2
    testq %rax, %rax; js .Lec_ch_dup_err
.Lec_ch_close:
    movq 24(%rsp), %rsi
    testq %rsi, %rsi; jz .Lec_ch_exec
    movq %r14, %rdi
    call close_all_pipes
.Lec_ch_exec:
    movq (%r13, %rbx, 8), %rdi
    call exec_with_path
.Lec_ch_dup_err:
    movq $126, %rdi
    call sys_exit_group

.Lec_parent_save:
    movq (%rsp), %rcx           # pids
    movq %rax, (%rcx, %rbx, 8)
    incq %rbx; jmp .Lec_floop

.Lec_parent_close:
    movq 24(%rsp), %rsi
    testq %rsi, %rsi; jz .Lec_wait_init
    movq %r14, %rdi
    call close_all_pipes

.Lec_wait_init:
    movq $0, 8(%rsp)            # fail_code = 0
    xorq %rbx, %rbx             # i = 0
.Lec_wloop:
    cmpq %r12, %rbx; jae .Lec_wdone
.Lec_wretry:
    movq (%rsp), %rcx
    movq (%rcx, %rbx, 8), %rdi  # pids[i]
    leaq 16(%rsp), %rsi         # &wstatus
    xorq %rdx, %rdx             # options = 0
    xorq %rcx, %rcx             # rusage = NULL
    call sys_wait4
    cmpq $-4, %rax; je .Lec_wretry
    testq %rax, %rax; js .Lec_werr

    movl 16(%rsp), %eax
    movl %eax, %ecx
    andl $0x7f, %ecx            # termsig
    testl %ecx, %ecx; jnz .Lec_wsig
    shrl $8, %eax
    andl $0xff, %eax            # exit code
    testl %eax, %eax; jz .Lec_wnext
    cmpq $0, 8(%rsp); jne .Lec_wnext
    movq %rax, 8(%rsp)
    jmp .Lec_wnext
.Lec_wsig:
    cmpq $0, 8(%rsp); jne .Lec_wnext
    addl $128, %ecx
    movq %rcx, 8(%rsp)
    jmp .Lec_wnext
.Lec_werr:
    cmpq $0, 8(%rsp); jne .Lec_wnext
    movq $1, 8(%rsp)
.Lec_wnext:
    incq %rbx; jmp .Lec_wloop

.Lec_wdone:
    movq 8(%rsp), %rdi
    testq %rdi, %rdi; jz .Lec_ret
    call sys_exit_group

.Lec_pipe_err:
    leaq msg_pipe_err(%rip), %rdi; call die_msg
.Lec_fork_err:
    leaq msg_fork_err(%rip), %rdi; call die_msg

.Lec_ret:
    addq $40, %rsp
    popq %rbx; popq %r15; popq %r14; popq %r13; popq %r12; popq %rbp; ret

.section .note.GNU-stack,"",@progbits
