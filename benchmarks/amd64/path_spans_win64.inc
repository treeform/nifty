/* Handwritten replacement of GCC's per-subsample loop. Crossings have been
 * clipped to [0, size*4], and row is in [0, size*4), so pixel is in bounds.
 * Peel any unaligned left partial pixel, then vectorize 16-, 8-, and 4-pixel
 * interior chunks (+4 coverage per pixel) with SSE2 when all lanes are <= 12.
 * If any lane exceeds 12, fall back to the exact per-pixel loop so partial
 * writes on coverage overflow remain bit-identical to C.
 * R13 is already saved by the surrounding Win64 function prologue.
 */
.L17:
	mov rax, rdx
	shr rax, 2
	add rax, rcx
	add rax, rsi
	test edx, 3
	jz .L17_aligned
	mov r13d, edx
	and r13d, 3
	mov r8d, 4
	sub r8d, r13d
	mov r13, r9
	sub r13, rdx
	cmp r13, r8
	cmova r13, r8
	movzx r8d, BYTE PTR [rax]
	add r8d, r13d
	cmp r8d, 16
	ja .Lspan_overflow
	mov BYTE PTR [rax], r8b
	add rdx, r13
	cmp rdx, r9
	je .L15
	add rax, 1
.L17_aligned:
	mov r13, r9
	sub r13, rdx
	cmp r13, 16
	jb .L17_tail
	pxor xmm2, xmm2
	cmp r13, 64
	jb .L17_check8
.L17_vec16:
	movdqu xmm0, XMMWORD PTR [rax]
	movdqa xmm1, xmm0
	psubusb xmm1, XMMWORD PTR .Lps_max12[rip]
	pcmpeqb xmm1, xmm2
	pmovmskb r8d, xmm1
	cmp r8d, 65535
	jne .L17_scalar
	paddb xmm0, XMMWORD PTR .Lps_add4[rip]
	movdqu XMMWORD PTR [rax], xmm0
	add rax, 16
	add rdx, 64
	sub r13, 64
	cmp r13, 64
	jae .L17_vec16
.L17_check8:
	cmp r13, 32
	jb .L17_check4
	movq xmm0, QWORD PTR [rax]
	movdqa xmm1, xmm0
	psubusb xmm1, XMMWORD PTR .Lps_max12[rip]
	pcmpeqb xmm1, xmm2
	pmovmskb r8d, xmm1
	and r8d, 255
	cmp r8d, 255
	jne .L17_scalar
	paddb xmm0, XMMWORD PTR .Lps_add4[rip]
	movq QWORD PTR [rax], xmm0
	add rax, 8
	add rdx, 32
	sub r13, 32
.L17_check4:
	cmp r13, 16
	jb .L17_tail
	movd xmm0, DWORD PTR [rax]
	movdqa xmm1, xmm0
	psubusb xmm1, XMMWORD PTR .Lps_max12[rip]
	pcmpeqb xmm1, xmm2
	pmovmskb r8d, xmm1
	and r8d, 15
	cmp r8d, 15
	jne .L17_scalar
	paddb xmm0, XMMWORD PTR .Lps_add4[rip]
	movd DWORD PTR [rax], xmm0
	add rax, 4
	add rdx, 16
	sub r13, 16
.L17_tail:
	test r13, r13
	jz .L15
.L17_scalar:
	mov r13, r9
	sub r13, rdx
	mov r8d, 4
	cmp r13, r8
	cmova r13, r8
	movzx r8d, BYTE PTR [rax]
	add r8d, r13d
	cmp r8d, 16
	ja .Lspan_overflow
	mov BYTE PTR [rax], r8b
	add rax, 1
	add rdx, r13
	cmp rdx, r9
	jne .L17_scalar
	jmp .L15
.Lspan_overflow:
	mov BYTE PTR [rax], 16
	jmp .L6
	.section .rdata,"dr"
	.p2align 4
.Lps_max12:
	.byte 12,12,12,12,12,12,12,12,12,12,12,12,12,12,12,12
.Lps_add4:
	.byte 4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4
	.text
