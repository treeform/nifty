/* Frozen GCC-derived Windows AMD64 reference; see the adjacent manifest.
 * Baseline instructions are retained except documented manual edits. */
#if !defined(_WIN32) || !defined(__x86_64__)
#error "This reference requires the Windows AMD64 ABI"
#endif
	.file	"path_fill_hand.c"
	.intel_syntax noprefix
	.text
	.p2align 4
	.globl	pathFill
	.def	pathFill;	.scl	2;	.type	32;	.endef
	.seh_proc	pathFill
pathFill:
	push	r15
	.seh_pushreg	r15
	push	r14
	.seh_pushreg	r14
	push	r13
	.seh_pushreg	r13
	push	r12
	.seh_pushreg	r12
	push	rbp
	.seh_pushreg	rbp
	push	rdi
	.seh_pushreg	rdi
	push	rsi
	.seh_pushreg	rsi
	push	rbx
	.seh_pushreg	rbx
	sub	rsp, 200
	.seh_stackalloc	200
	.seh_endprologue
	xor	eax, eax
	mov	QWORD PTR 280[rsp], rdx
	lea	edx, -1[r9]
	mov	ebx, r8d
	mov	QWORD PTR 272[rsp], rcx
	mov	DWORD PTR 296[rsp], r9d
	cmp	edx, 511
	ja	.L1
	cmp	r8d, 15
	ja	.L1
	mov	rax, rbx
	xor	edx, edx
	sar	ebx, 2
	sal	rax, 4
	sal	ebx, 4
	and	eax, 48
	mov	QWORD PTR 48[rsp], rax
	mov	eax, r9d
	imul	eax, r9d
	cdqe
	mov	r8, rax
	mov	QWORD PTR 80[rsp], rax
	call	memset
	mov	eax, DWORD PTR 296[rsp]
	mov	edx, 8
	mov	DWORD PTR 88[rsp], 0
	lea	edi, 0[0+rax*4]
	movsx	rax, ebx
	sub	rdx, rax
	mov	DWORD PTR 92[rsp], edi
	mov	rax, QWORD PTR 280[rsp]
	mov	r14, rdx
	add	rax, 352
	mov	QWORD PTR 64[rsp], rax
	movsx	rax, edi
	mov	QWORD PTR 72[rsp], rax
	.p2align 4,,10
	.p2align 3
.L18:
	xor	r12d, r12d
	mov	r9, QWORD PTR 64[rsp]
	mov	r10, QWORD PTR 72[rsp]
	mov	rcx, QWORD PTR 280[rsp]
	jmp	.L5
	.p2align 4,,10
	.p2align 3
.L3:
	add	rcx, 32
	cmp	rcx, r9
	je	.L47
.L5:
	mov	rdx, QWORD PTR 24[rcx]
	test	rdx, rdx
	jle	.L3
	mov	rax, QWORD PTR 8[rcx]
	cmp	rax, r14
	jg	.L3
	lea	r8, [rax+rdx]
	cmp	r8, r14
	jle	.L3
	mov	r11, r14
	mov	r8, QWORD PTR 48[rsp]
	add	r8, QWORD PTR [rcx]
	sub	r11, rax
	mov	rax, QWORD PTR 16[rcx]
	imul	r8, rdx
	imul	rax, r11
	add	rax, r8
	lea	rax, -1[rax+rdx*8]
	sal	rdx, 4
	test	rdx, rdx
	jle	.L6
	xor	edi, edi
	test	rax, rax
	jle	.Lstore_crossing
	mov	r8, rax
	or	r8, rdx
	shr	r8, 32
	jnz	.Ldiv64
	mov	r8d, edx
	xor	edx, edx
	div	r8d
	mov	edi, eax
	cmp	rdi, r10
	cmovg	rdi, r10
	jmp	.Lstore_crossing
.Ldiv64:
	mov	r8, rdx
	cqo
	idiv	r8
	mov	rdi, rax
	cmp	rdi, r10
	cmovg	rdi, r10
.Lstore_crossing:
	cmp	r12d, 10
	jg	.L3
	movsx	rax, r12d
	add	rcx, 32
	add	r12d, 1
	mov	QWORD PTR 96[rsp+rax*8], rdi
	cmp	rcx, r9
	jne	.L5
	.p2align 4,,10
	.p2align 3
.L47:
	test	r12d, r12d
	jz	.Lnext_row
	test	r12b, 1
	jne	.L6
	cmp	r12d, 2
	je	.Lsort2
	mov	edx, 1
.Lsort_outer:
	mov	rbp, QWORD PTR 96[rsp+rdx*8]
	mov	eax, edx
.Lsort_inner:
	mov	r15, QWORD PTR 88[rsp+rax*8]
	cmp	r15, rbp
	jle	.Lsort_insert
	mov	QWORD PTR 96[rsp+rax*8], r15
	sub	eax, 1
	jnz	.Lsort_inner
.Lsort_insert:
	mov	QWORD PTR 96[rsp+rax*8], rbp
	add	edx, 1
	cmp	edx, r12d
	jl	.Lsort_outer
	jmp	.L48
	.p2align 4,,10
	.p2align 3
.Lsort2:
	mov	rdx, QWORD PTR 96[rsp]
	mov	r9, QWORD PTR 104[rsp]
	cmp	rdx, r9
	jle	.L48
	mov	QWORD PTR 96[rsp], r9
	mov	QWORD PTR 104[rsp], rdx
	jmp	.L48
	.p2align 4,,10
	.p2align 3
.L12:
	mov	rdx, QWORD PTR [r11]
	mov	r9, QWORD PTR 8[r11]
	cmp	r9, rdx
	jg	.L17
	jmp	.L15
	.p2align 4,,10
	.p2align 3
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

.L6:
	xor	eax, eax
.L1:
	add	rsp, 200
	pop	rbx
	pop	rsi
	pop	rdi
	pop	rbp
	pop	r12
	pop	r13
	pop	r14
	pop	r15
	ret
	.p2align 4,,10
	.p2align 3
.L48:
	mov	ecx, DWORD PTR 88[rsp]
	lea	r11, 96[rsp]
	mov	r10d, 1
	mov	rsi, QWORD PTR 272[rsp]
	sar	ecx, 2
	imul	ecx, DWORD PTR 296[rsp]
	jmp	.L12
.L15:
	add	r10d, 2
	add	r11, 16
	cmp	r10d, r12d
	jl	.L12
.Lnext_row:
	add	DWORD PTR 88[rsp], 1
	add	r14, 16
	mov	eax, DWORD PTR 88[rsp]
	cmp	eax, DWORD PTR 92[rsp]
	jne	.L18
	mov	eax, 1
	jmp	.L1
	.seh_endproc
	.p2align 4
/* Handwritten SSE2 Win64 leaf. Read at most size*size bytes, including tails.
 * Coverage >16 contributes zero. sum <= 8*n*(n+1) <= 16*n*n for n>=1,
 * so the C overflow guard cannot reject a valid contribution.
 * Accumulate both the block-base term (psadbw * offset via pmuludq) and the
 * intra-block weighted term (pmaddwd 1..16) entirely in SSE2 registers across
 * the loop, performing horizontal reduction once after .Lpd_block.
 * Only volatile integer registers and XMM0..5 are modified.
 */
	.text
	.p2align 4
	.globl pathDigest
	.def pathDigest; .scl 2; .type 32; .endef
	.seh_proc pathDigest
pathDigest:
	.seh_endprologue
	xor r10d, r10d
	lea eax, [rdx-1]
	cmp eax, 511
	ja .Lpd_done
	imul edx, edx
	mov r11d, edx
	and r11d, -16
	xor eax, eax
	test r11d, r11d
	jz .Lpd_tail
	pxor xmm2, xmm2
	pxor xmm3, xmm3
	pxor xmm4, xmm4
	pxor xmm5, xmm5
	.p2align 4
.Lpd_block:
	movdqu xmm0, XMMWORD PTR [rcx+rax]
	movdqa xmm1, xmm0
	psubusb xmm1, XMMWORD PTR .Lpd_limit[rip]
	pcmpeqb xmm1, xmm2
	pand xmm0, xmm1
	movdqa xmm1, xmm0
	psadbw xmm1, xmm2
	pmuludq xmm1, xmm3
	paddq xmm5, xmm1
	movdqa xmm1, xmm0
	punpcklbw xmm0, xmm2
	punpckhbw xmm1, xmm2
	pmaddwd xmm0, XMMWORD PTR .Lpd_low[rip]
	pmaddwd xmm1, XMMWORD PTR .Lpd_high[rip]
	paddd xmm4, xmm0
	paddd xmm4, xmm1
	paddq xmm3, XMMWORD PTR .Lpd_step16[rip]
	add rax, 16
	cmp rax, r11
	jb .Lpd_block
	movhlps xmm0, xmm5
	paddq xmm5, xmm0
	movq r10, xmm5
	pshufd xmm0, xmm4, 78
	paddd xmm4, xmm0
	pshufd xmm0, xmm4, 177
	paddd xmm4, xmm0
	movd r8d, xmm4
	add r10, r8
.Lpd_tail:
	cmp eax, edx
	jae .Lpd_done
	movzx r8d, BYTE PTR [rcx+rax]
	inc rax
	cmp r8d, 16
	ja .Lpd_tail
	imul r8, rax
	add r10, r8
	jmp .Lpd_tail
.Lpd_done:
	mov rax, r10
	ret
	.seh_endproc
	.section .rdata,"dr"
	.p2align 4
.Lpd_limit:
	.byte 16,16,16,16,16,16,16,16,16,16,16,16,16,16,16,16
.Lpd_low:
	.word 1,2,3,4,5,6,7,8
.Lpd_high:
	.word 9,10,11,12,13,14,15,16
.Lpd_step16:
	.quad 16,16
	.text

	.ident	"GCC: (MinGW-W64 x86_64-posix-seh, built by Brecht Sanders) 11.1.0"
	.def	memset;	.scl	2;	.type	32;	.endef
