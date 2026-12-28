# Bump arena allocator via sys_mmap (256 MiB, 8-byte aligned)

.section .rodata
msg_oom:
    .asciz "out of memory"

.section .bss
.align 8
arena_cur:
    .quad 0
arena_end:
    .quad 0

.section .text

# mem_init()
.globl mem_init
mem_init:
    pushq %rbp
    movq %rsp, %rbp

    xorq %rdi, %rdi             # addr = NULL
    movq $268435456, %rsi       # len = 256 MiB
    movq $3, %rdx               # PROT_READ | PROT_WRITE
    movq $0x22, %rcx            # MAP_PRIVATE | MAP_ANONYMOUS
    movq $-1, %r8               # fd = -1
    xorq %r9, %r9               # offset = 0
    call sys_mmap

    cmpq $-4095, %rax
    jae .Loom

    movq %rax, arena_cur(%rip)
    addq $268435456, %rax
    movq %rax, arena_end(%rip)

    popq %rbp
    ret

# mem_alloc(size=%rdi) -> %rax (8-byte aligned pointer)
.globl mem_alloc
mem_alloc:
    addq $7, %rdi
    andq $-8, %rdi
    movq arena_cur(%rip), %rax
    leaq (%rax, %rdi), %rcx
    cmpq arena_end(%rip), %rcx
    ja .Loom
    movq %rcx, arena_cur(%rip)
    ret

.Loom:
    leaq msg_oom(%rip), %rdi
    call die_msg

# mem_cpy(dst=%rdi, src=%rsi, n=%rdx) -> dst
.globl mem_cpy
mem_cpy:
    movq %rdi, %rax
    movq %rdx, %rcx
    rep movsb
    ret

# mem_zero(dst=%rdi, n=%rsi) -> dst
.globl mem_zero
mem_zero:
    movq %rdi, %rdx
    movq %rsi, %rcx
    xorl %eax, %eax
    rep stosb
    movq %rdx, %rax
    ret

.section .note.GNU-stack,"",@progbits
