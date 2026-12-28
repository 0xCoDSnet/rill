# Direct Linux x86_64 syscall wrappers (SysV AMD64 ABI, zero libc)

.section .text

.globl sys_read
sys_read:
    movq $0, %rax
    syscall
    ret

.globl sys_write
sys_write:
    movq $1, %rax
    syscall
    ret

.globl sys_openat
sys_openat:
    movq %rcx, %r10
    movq $257, %rax
    syscall
    ret

.globl sys_close
sys_close:
    movq $3, %rax
    syscall
    ret

.globl sys_mmap
sys_mmap:
    movq %rcx, %r10
    movq $9, %rax
    syscall
    ret

.globl sys_pipe
sys_pipe:
    movq $22, %rax
    syscall
    ret

.globl sys_dup2
sys_dup2:
    movq $33, %rax
    syscall
    ret

.globl sys_fork
sys_fork:
    movq $57, %rax
    syscall
    ret

.globl sys_execve
sys_execve:
    movq $59, %rax
    syscall
    ret

.globl sys_wait4
sys_wait4:
    movq %rcx, %r10
    movq $61, %rax
    syscall
    ret

.globl sys_exit_group
sys_exit_group:
    movq $231, %rax
    syscall
    ud2

.section .note.GNU-stack,"",@progbits
