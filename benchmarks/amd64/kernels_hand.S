/* Handwritten AMD64, SSE2 only. Win64 and System V leaf functions.
 * Dot inputs are restricted to [-31,31], n <= 16777216. Reduce chunks of
 * at most 1048576 elements to int64 before any packed int32 sum can overflow.
 * Every scalar tail is bounded; no out-of-range loads.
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
    and r11, -8
.Ldot_chunk:
    mov r10, r11
    sub r10, r9
    cmp r10, 1048576
    jbe .Ldot_chunk_end
    mov r10d, 1048576
.Ldot_chunk_end:
    add r10, r9
    pxor xmm0, xmm0
.Ldot_vector:
    cmp r9, r10
    jae .Ldot_reduce
    movdqu xmm1, [A + r9*2]
    movdqu xmm2, [B + r9*2]
    pmaddwd xmm1, xmm2
    paddd xmm0, xmm1
    add r9, 8
    jmp .Ldot_vector
.Ldot_reduce:
    pshufd xmm1, xmm0, 0x4e
    paddd xmm0, xmm1
    pshufd xmm1, xmm0, 0xb1
    paddd xmm0, xmm1
    movd r10d, xmm0
    movsxd r10, r10d
    add rax, r10
    cmp r9, r11
    jb .Ldot_chunk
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
HIST:
    pxor xmm0, xmm0
    xor r9d, r9d
.Lhist_clear:
    movdqu [B + r9], xmm0
    add r9, 16
    cmp r9, 2048
    jb .Lhist_clear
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
    jae .Lhist_done
    movzx eax, BYTE PTR [A + r9]
    inc QWORD PTR [B + rax*8]
    inc r9
    jmp .Lhist_tail
.Lhist_done:
    ret

.p2align 4
.globl CHASE
CHASE:
    mov rax, B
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
