/* Handwritten AMD64, SSE2 only. Win64 and System V functions.
 * Dot inputs are restricted to [-31,31], n <= 16777216. Reduce chunks of
 * at most 1048576 elements to int64 before any packed int32 sum can overflow,
 * using 4 independent SSE2 accumulators (32 int16 elements / 64 bytes per loop)
 * to break serial paddd latency chains.
 * Histogram splits counts >= 64 (and <= 2^30-1) across 4 independent banks
 * (output int64[256] + three stack uint32[256] tables = 3072 bytes) using
 * 64-bit word loads to eliminate store-to-load forwarding stalls on collisions.
 * Every scalar tail and chase start index is bounded; no out-of-range loads.
 * Only volatile registers are used on both ABIs, including xmm0..xmm5.
 */
.intel_syntax noprefix
#ifdef __APPLE__
#define DOT _kernel_dot
#define HIST _kernel_histogram
#define CHASE _kernel_chase
#else
#define DOT kernel_dot
#define HIST kernel_histogram
#define CHASE kernel_chase
#endif
#ifdef _WIN32
#define A rcx
#define B rdx
#define N r8
#else
#define A rdi
#define B rsi
#define N rdx
#endif
.text
.p2align 4
.globl DOT
DOT:
    xor eax, eax
    xor r9d, r9d
    mov r11, N
    cmp r11, 8
    jb .Ldot_tail
.Ldot_chunk:
    and r11, -8
    cmp r11, 1048576
    jbe .Ldot_chunk_len
    mov r11d, 1048576
.Ldot_chunk_len:
    lea r10, [r9 + r11]
    and r11, -32
    add r11, r9
    pxor xmm0, xmm0
    pxor xmm1, xmm1
    pxor xmm2, xmm2
    pxor xmm3, xmm3
    cmp r9, r11
    jae .Ldot_vec8
    .p2align 4
.Ldot_vec32:
    movdqu xmm4, XMMWORD PTR [A + r9*2]
    movdqu xmm5, XMMWORD PTR [B + r9*2]
    pmaddwd xmm4, xmm5
    paddd xmm0, xmm4

    movdqu xmm4, XMMWORD PTR [A + r9*2 + 16]
    movdqu xmm5, XMMWORD PTR [B + r9*2 + 16]
    pmaddwd xmm4, xmm5
    paddd xmm1, xmm4

    movdqu xmm4, XMMWORD PTR [A + r9*2 + 32]
    movdqu xmm5, XMMWORD PTR [B + r9*2 + 32]
    pmaddwd xmm4, xmm5
    paddd xmm2, xmm4

    movdqu xmm4, XMMWORD PTR [A + r9*2 + 48]
    movdqu xmm5, XMMWORD PTR [B + r9*2 + 48]
    pmaddwd xmm4, xmm5
    paddd xmm3, xmm4

    add r9, 32
    cmp r9, r11
    jb .Ldot_vec32
.Ldot_vec8:
    cmp r9, r10
    jae .Ldot_reduce
    movdqu xmm4, XMMWORD PTR [A + r9*2]
    movdqu xmm5, XMMWORD PTR [B + r9*2]
    pmaddwd xmm4, xmm5
    paddd xmm0, xmm4
    add r9, 8
    jmp .Ldot_vec8
.Ldot_reduce:
    paddd xmm0, xmm1
    paddd xmm2, xmm3
    paddd xmm0, xmm2
    pshufd xmm1, xmm0, 0x4e
    paddd xmm0, xmm1
    pshufd xmm1, xmm0, 0xb1
    paddd xmm0, xmm1
    movd r10d, xmm0
    movsxd r10, r10d
    add rax, r10
    mov r11, N
    sub r11, r9
    cmp r11, 8
    jae .Ldot_chunk
.Ldot_tail:
    cmp r9, N
    jae .Ldot_done
    movsx r10, WORD PTR [A + r9*2]
    movsx r11, WORD PTR [B + r9*2]
    imul r10, r11
    add rax, r10
    inc r9
    jmp .Ldot_tail
.Ldot_done:
    ret

.p2align 4
.globl HIST
#ifdef _WIN32
.seh_proc HIST
#endif
HIST:
    sub rsp, 3080
#ifdef _WIN32
    .seh_stackalloc 3080
    .seh_endprologue
#endif
    pxor xmm0, xmm0
    xor r9d, r9d
.Lhist_clear:
    movdqu XMMWORD PTR [B + r9], xmm0
    movdqu XMMWORD PTR [B + r9 + 16], xmm0
    movdqu XMMWORD PTR [B + r9 + 32], xmm0
    movdqu XMMWORD PTR [B + r9 + 48], xmm0
    add r9, 64
    cmp r9, 2048
    jb .Lhist_clear

    cmp N, 64
    jb .Lhist_small
    cmp N, 0x3fffffff
    ja .Lhist_small

    mov eax, 3008
.Lhist_clear_banks:
    movdqa XMMWORD PTR [rsp + rax], xmm0
    movdqa XMMWORD PTR [rsp + rax + 16], xmm0
    movdqa XMMWORD PTR [rsp + rax + 32], xmm0
    movdqa XMMWORD PTR [rsp + rax + 48], xmm0
    sub eax, 64
    jns .Lhist_clear_banks

    mov r9, A
    lea r11, [r9 + N]
    mov QWORD PTR [rsp + 3072], r11
    mov r10, N
    and r10, -8
    add r10, r9
    mov r8, B

    .p2align 4
.Lhist_loop8:
    mov rax, QWORD PTR [r9]
    mov r11, rax
    shr r11, 32

    movzx ecx, al
    movzx edx, ah
    shr eax, 16
    inc QWORD PTR [r8 + rcx*8]
    inc DWORD PTR [rsp + rdx*4]

    movzx ecx, al
    movzx edx, ah
    inc DWORD PTR [rsp + rcx*4 + 1024]
    inc DWORD PTR [rsp + rdx*4 + 2048]

    mov eax, r11d
    movzx ecx, al
    movzx edx, ah
    shr eax, 16
    inc QWORD PTR [r8 + rcx*8]
    inc DWORD PTR [rsp + rdx*4]

    movzx ecx, al
    movzx edx, ah
    inc DWORD PTR [rsp + rcx*4 + 1024]
    inc DWORD PTR [rsp + rdx*4 + 2048]

    add r9, 8
    cmp r9, r10
    jb .Lhist_loop8

    pxor xmm4, xmm4
    xor ecx, ecx
.Lhist_merge:
    movdqa xmm0, XMMWORD PTR [rsp + rcx*4]
    paddd xmm0, XMMWORD PTR [rsp + rcx*4 + 1024]
    paddd xmm0, XMMWORD PTR [rsp + rcx*4 + 2048]
    movdqa xmm1, xmm0
    punpckldq xmm0, xmm4
    punpckhdq xmm1, xmm4
    movdqu xmm2, XMMWORD PTR [r8 + rcx*8]
    movdqu xmm3, XMMWORD PTR [r8 + rcx*8 + 16]
    paddq xmm2, xmm0
    paddq xmm3, xmm1
    movdqu XMMWORD PTR [r8 + rcx*8], xmm2
    movdqu XMMWORD PTR [r8 + rcx*8 + 16], xmm3
    add ecx, 4
    cmp ecx, 256
    jb .Lhist_merge

    mov r10, QWORD PTR [rsp + 3072]
.Lhist_banked_tail:
    cmp r9, r10
    jae .Lhist_exit
    movzx eax, BYTE PTR [r9]
    inc QWORD PTR [r8 + rax*8]
    inc r9
    jmp .Lhist_banked_tail

.Lhist_small:
    xor r9d, r9d
    mov r10, N
    and r10, -4
.Lhist_four:
    cmp r9, r10
    jae .Lhist_tail
    movzx eax, BYTE PTR [A + r9]
    inc QWORD PTR [B + rax*8]
    movzx eax, BYTE PTR [A + r9 + 1]
    inc QWORD PTR [B + rax*8]
    movzx eax, BYTE PTR [A + r9 + 2]
    inc QWORD PTR [B + rax*8]
    movzx eax, BYTE PTR [A + r9 + 3]
    inc QWORD PTR [B + rax*8]
    add r9, 4
    jmp .Lhist_four
.Lhist_tail:
    cmp r9, N
    jae .Lhist_exit
    movzx eax, BYTE PTR [A + r9]
    inc QWORD PTR [B + rax*8]
    inc r9
    jmp .Lhist_tail
.Lhist_exit:
    add rsp, 3080
    ret
#ifdef _WIN32
.seh_endproc
#endif

.p2align 4
.globl CHASE
CHASE:
    mov rax, B
    cmp rax, N
    jae .Lchase_invalid
    lea r9, [N + 17]
.Lchase_loop:
    mov eax, DWORD PTR [A + rax*4]
    cmp rax, N
    jae .Lchase_invalid
    dec r9
    jnz .Lchase_loop
    ret
.Lchase_invalid:
    mov rax, -1
    ret
#if defined(__ELF__)
.section .note.GNU-stack,"",@progbits
#endif
