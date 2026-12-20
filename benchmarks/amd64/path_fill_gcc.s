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
	lea	rax, 96[rsp]
	mov	DWORD PTR 92[rsp], edi
	mov	QWORD PTR 40[rsp], rax
	mov	rax, QWORD PTR 280[rsp]
	mov	r14, rdx
	add	rax, 352
	mov	QWORD PTR 64[rsp], rax
	movsx	rax, edi
	mov	QWORD PTR 72[rsp], rax
.L18:
	mov	rdi, QWORD PTR 40[rsp]
	mov	ecx, 11
	xor	eax, eax
	xor	r12d, r12d
	mov	r9, QWORD PTR 64[rsp]
	mov	r10, QWORD PTR 72[rsp]
	rep stosq
	mov	rcx, QWORD PTR 280[rsp]
	jmp	.L5
	.p2align 4,,10
	.p2align 3
.L3:
	add	rcx, 32
	cmp	rcx, r9
	je	.L47
.L5:
	mov	rax, QWORD PTR 8[rcx]
	mov	rdx, QWORD PTR 24[rcx]
	cmp	rax, r14
	jg	.L3
	test	rdx, rdx
	jle	.L3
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
	mov	r8, rdx
	cqo
	idiv	r8
	xor	edx, edx
	test	rax, rax
	cmovns	rdx, rax
	cmp	r10, rax
	cmovle	rdx, r10
	cmp	r12d, 10
	jg	.L3
	movsx	rax, r12d
	add	rcx, 32
	add	r12d, 1
	mov	QWORD PTR 96[rsp+rax*8], rdx
	cmp	rcx, r9
	jne	.L5
	.p2align 4,,10
	.p2align 3
.L47:
	test	r12b, 1
	jne	.L6
	mov	rax, QWORD PTR 40[rsp]
	mov	edi, -7
	mov	esi, -5
	mov	r9d, -6
	mov	r8d, -4
	mov	ebx, -3
	mov	ecx, -2
	mov	r10d, -1
	mov	QWORD PTR 56[rsp], rax
	mov	r11d, -8
	mov	edx, 1
	jmp	.L11
	.p2align 4,,10
	.p2align 3
.L7:
	add	edx, 1
	add	r11d, 1
	add	r10d, 1
	add	ecx, 1
	add	ebx, 1
	add	r8d, 1
	add	esi, 1
	add	r9d, 1
	add	edi, 1
	add	rax, 8
	cmp	edx, 11
	je	.L48
.L11:
	cmp	r12d, edx
	jle	.L7
	mov	rbp, QWORD PTR 8[rax]
	mov	r15, QWORD PTR [rax]
	lea	r13d, -1[rdx]
	cmp	rbp, r15
	jge	.L21
	mov	QWORD PTR 8[rax], r15
	cmp	r10d, -1
	je	.L32
	mov	r15, QWORD PTR -8[rax]
	cmp	rbp, r15
	jge	.L8
	mov	QWORD PTR [rax], r15
	mov	r13d, ecx
	cmp	ecx, -1
	je	.L32
	mov	r15, QWORD PTR -16[rax]
	cmp	rbp, r15
	jge	.L24
	mov	QWORD PTR -8[rax], r15
	cmp	ebx, -1
	je	.L32
	mov	r15, QWORD PTR -24[rax]
	cmp	rbp, r15
	jge	.L8
	mov	QWORD PTR -16[rax], r15
	mov	r13d, r8d
	cmp	r8d, -1
	je	.L32
	mov	r15, QWORD PTR -32[rax]
	cmp	rbp, r15
	jge	.L27
	mov	QWORD PTR -24[rax], r15
	cmp	esi, -1
	je	.L32
	mov	r15, QWORD PTR -40[rax]
	cmp	rbp, r15
	jge	.L8
	mov	QWORD PTR -32[rax], r15
	mov	r13d, r9d
	cmp	r9d, -1
	je	.L32
	mov	r15, QWORD PTR -48[rax]
	cmp	rbp, r15
	jge	.L30
	mov	QWORD PTR -40[rax], r15
	cmp	edi, -1
	je	.L32
	mov	r15, QWORD PTR -56[rax]
	cmp	rbp, r15
	jge	.L8
	mov	QWORD PTR -48[rax], r15
	mov	r13d, r11d
	cmp	r11d, -1
	je	.L32
	mov	r15, QWORD PTR -64[rax]
	cmp	rbp, r15
	jge	.L33
	mov	QWORD PTR -56[rax], r15
	cmp	edx, 9
	je	.L32
	mov	r15, QWORD PTR -72[rax]
	cmp	r15, rbp
	jle	.L8
	mov	QWORD PTR -64[rax], r15
	xor	r13d, r13d
.L8:
	movsx	r13, r13d
	mov	QWORD PTR 96[rsp+r13*8], rbp
	jmp	.L7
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
.L49:
	add	r8d, 1
	mov	BYTE PTR [rax], r8b
.L16:
	add	rdx, 1
	cmp	r9, rdx
	je	.L15
.L17:
	test	rdx, rdx
	lea	rax, 3[rdx]
	cmovns	rax, rdx
	sar	rax, 2
	add	rax, rcx
	js	.L16
	cmp	rbx, rax
	jle	.L16
	add	rax, rsi
	movzx	r8d, BYTE PTR [rax]
	cmp	r8b, 15
	jbe	.L49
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
	mov	r11, QWORD PTR 56[rsp]
	mov	r10d, 1
	mov	rsi, QWORD PTR 272[rsp]
	mov	rbx, QWORD PTR 80[rsp]
	sar	ecx, 2
	imul	ecx, DWORD PTR 296[rsp]
.L13:
	cmp	r10d, r12d
	jl	.L12
.L15:
	add	r10d, 2
	add	r11, 16
	cmp	r10d, 11
	jne	.L13
	add	DWORD PTR 88[rsp], 1
	add	r14, 16
	mov	eax, DWORD PTR 88[rsp]
	cmp	eax, DWORD PTR 92[rsp]
	jne	.L18
	mov	eax, 1
	jmp	.L1
	.p2align 4,,10
	.p2align 3
.L32:
	xor	r13d, r13d
	jmp	.L8
.L21:
	mov	r13d, edx
	jmp	.L8
.L24:
	mov	r13d, r10d
	jmp	.L8
.L27:
	mov	r13d, ebx
	jmp	.L8
.L30:
	mov	r13d, esi
	jmp	.L8
.L33:
	mov	r13d, edi
	jmp	.L8
	.seh_endproc
	.p2align 4
	.globl	pathDigest
	.def	pathDigest;	.scl	2;	.type	32;	.endef
	.seh_proc	pathDigest
pathDigest:
	.seh_endprologue
	xor	r8d, r8d
	lea	eax, -1[rdx]
	cmp	eax, 511
	ja	.L50
	imul	edx, edx
	movsx	r9, edx
	lea	r10d, 1[rdx]
	mov	edx, 1
	imul	r9, r9
	sal	r9, 4
	.p2align 4,,10
	.p2align 3
.L53:
	movzx	eax, BYTE PTR -1[rcx+rdx]
	cmp	al, 16
	ja	.L52
	imul	rax, rdx
	add	rax, r8
	cmp	r9, rax
	cmovge	r8, rax
.L52:
	add	rdx, 1
	cmp	r10, rdx
	jne	.L53
.L50:
	mov	rax, r8
	ret
	.seh_endproc
	.ident	"GCC: (MinGW-W64 x86_64-posix-seh, built by Brecht Sanders) 11.1.0"
	.def	memset;	.scl	2;	.type	32;	.endef
