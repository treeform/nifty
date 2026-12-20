/* Frozen GCC-derived Windows AMD64 reference; see the adjacent manifest.
 * Baseline instructions are retained except documented manual edits. */
#if !defined(_WIN32) || !defined(__x86_64__)
#error "This reference requires the Windows AMD64 ABI"
#endif
	.file	"snappy_straight.c"
	.intel_syntax noprefix
	.text
	.p2align 4
	.globl	snappyCompress
	.def	snappyCompress;	.scl	2;	.type	32;	.endef
	.seh_proc	snappyCompress
snappyCompress:
	push	r15
	.seh_pushreg	r15
	mov	eax, 32856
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
	call	___chkstk_ms
	sub	rsp, rax
	.seh_stackalloc	32856
	.seh_endprologue
	mov	eax, 3
	mov	QWORD PTR 32928[rsp], rcx
	mov	rcx, rdx
	shr	rcx, 32
	mov	QWORD PTR 32936[rsp], rdx
	mov	QWORD PTR 32944[rsp], r8
	mov	QWORD PTR 8[r8], 0
	jne	.L1
	movabs	rdx, -6148914691236517205
	mov	rcx, QWORD PTR [r8]
	mov	rax, rdx
	mul	QWORD PTR 32936[rsp]
	mov	rax, QWORD PTR 32936[rsp]
	shr	rdx, 2
	lea	rbx, 32[rax+rdx]
	cmp	rbx, QWORD PTR 16[r8]
	ja	.L81
.L3:
	cmp	QWORD PTR 32936[rsp], 127
	jbe	.L4
	mov	rax, QWORD PTR 32936[rsp]
	.p2align 4,,10
	.p2align 3
.L5:
	mov	edx, eax
	mov	r8, rcx
	shr	rax, 7
	add	rcx, 1
	or	edx, -128
	mov	BYTE PTR -1[rcx], dl
	cmp	rax, 127
	ja	.L5
	mov	BYTE PTR [rcx], al
	lea	r15, 2[r8]
.L36:
	mov	QWORD PTR 48[rsp], 0
	lea	rax, 80[rsp]
	mov	QWORD PTR 40[rsp], rax
	.p2align 4,,10
	.p2align 3
.L33:
	mov	rcx, QWORD PTR 48[rsp]
	mov	rdx, QWORD PTR 32936[rsp]
	mov	eax, 65536
	sub	rdx, rcx
	cmp	rdx, rax
	cmovbe	rax, rdx
	add	rcx, QWORD PTR 32928[rsp]
	mov	rbx, rcx
	mov	QWORD PTR 64[rsp], rax
	mov	rdi, rax
	cmp	rdx, 256
	jbe	.L8
	mov	esi, 24
	mov	eax, 256
	mov	rdx, rdi
	.p2align 4,,10
	.p2align 3
.L9:
	mov	r8, rax
	add	rax, rax
	sub	esi, 1
	cmp	rax, 16383
	ja	.L11
	cmp	rdx, rax
	ja	.L9
.L11:
	mov	rcx, QWORD PTR 40[rsp]
	sal	r8, 2
	xor	edx, edx
	call	memset
.L35:
	imul	edx, DWORD PTR 1[rbx], 506832829
	mov	rdi, QWORD PTR 64[rsp]
	mov	ecx, esi
	xor	r10d, r10d
	lea	rax, -15[rdi]
	shr	edx, cl
	lea	rcx, -4[rdi]
	mov	QWORD PTR 56[rsp], rax
	mov	eax, 1
	mov	QWORD PTR 72[rsp], rcx
.L29:
	mov	r12, QWORD PTR 56[rsp]
	mov	r13, QWORD PTR 40[rsp]
	mov	ecx, esi
	mov	r9, rax
	mov	r8d, 32
	jmp	.L13
	.p2align 4,,10
	.p2align 3
.L83:
	imul	eax, DWORD PTR [rbx+r9], 506832829
	shr	eax, cl
	mov	r11d, eax
	mov	eax, edx
	lea	rax, 0[r13+rax*2]
	movzx	edi, WORD PTR [rax]
	mov	WORD PTR [rax], bp
	mov	eax, DWORD PTR [rbx+rdi]
	cmp	DWORD PTR [rbx+rbp], eax
	je	.L82
	mov	edx, r11d
.L13:
	mov	rax, r8
	mov	rbp, r9
	add	r8, 1
	shr	rax, 5
	lea	r9, [r9+rax]
	cmp	r12, r9
	jnb	.L83
.L12:
	cmp	QWORD PTR 64[rsp], r10
	ja	.L84
.L30:
	mov	rcx, QWORD PTR 64[rsp]
	add	QWORD PTR 48[rsp], rcx
	mov	rax, QWORD PTR 48[rsp]
	cmp	QWORD PTR 32936[rsp], rax
	ja	.L33
.L7:
	mov	rcx, QWORD PTR 32944[rsp]
	mov	rax, r15
	sub	rax, QWORD PTR [rcx]
	mov	QWORD PTR 8[rcx], rax
	xor	eax, eax
.L1:
	add	rsp, 32856
	pop	rbx
	pop	rsi
	pop	rdi
	pop	rbp
	pop	r12
	pop	r13
	pop	r14
	pop	r15
	ret
.L84:
	mov	rsi, QWORD PTR 64[rsp]
	lea	rdx, [rbx+r10]
	lea	rcx, 1[r15]
	sub	rsi, r10
	lea	rax, -1[rsi]
	cmp	rax, 59
	ja	.L43
	sal	eax, 2
	mov	BYTE PTR [r15], al
	cmp	rsi, 16
	je	.L85
.L32:
	mov	r8, rsi
	call	memcpy
	lea	r15, [rax+rsi]
	jmp	.L30
	.p2align 4,,10
	.p2align 3
.L82:
	mov	r12, rbp
	mov	esi, ecx
	lea	rdx, [rbx+r10]
	sub	r12, r10
	lea	rcx, 1[r15]
	lea	rax, -1[r12]
	cmp	rax, 59
	ja	.L41
	sal	eax, 2
	mov	BYTE PTR [r15], al
	mov	rax, QWORD PTR 64[rsp]
	sub	rax, r10
	cmp	rax, 15
	jbe	.L15
	cmp	r12, 16
	ja	.L15
	movdqu	xmm1, XMMWORD PTR [rdx]
	movups	XMMWORD PTR 1[r15], xmm1
	lea	r15, [rcx+r12]
	jmp	.L16
.L41:
	xor	r8d, r8d
	.p2align 4,,10
	.p2align 3
.L14:
	add	rcx, 1
	add	r8d, 1
	mov	BYTE PTR -1[rcx], al
	shr	rax, 8
	jne	.L14
	lea	r8d, -20[0+r8*4]
	mov	BYTE PTR [r15], r8b
.L15:
	mov	r8, r12
	call	memcpy
	lea	r15, [rax+r12]
.L16:
	mov	r10, rbp
	mov	ecx, esi
	.p2align 4,,10
	.p2align 3
.L28:
	mov	r14, r10
	mov	r13, QWORD PTR 72[rsp]
	lea	rdx, 4[r10]
	lea	r11, 4[rbx+rdi]
	sub	r14, rdi
	lea	r9, [rbx+rdx]
	mov	rsi, r14
	sub	r13, r10
	mov	ebp, r14d
	shr	rsi, 8
	mov	r12d, esi
	cmp	r13, 7
	jbe	.L17
	lea	rax, -8[r13]
	shr	rax, 3
	lea	rdi, 8[0+rax*8]
	xor	eax, eax
	jmp	.L20
	.p2align 4,,10
	.p2align 3
.L18:
	add	rax, 8
	cmp	rdi, rax
	je	.L78
.L20:
	mov	rdx, QWORD PTR [r11+rax]
	xor	rdx, QWORD PTR [r9+rax]
	je	.L18
	bsf	rdx, rdx
	shr	edx, 3
	add	rax, rdx
.L19:
	lea	r8, 4[rax]
	add	r10, r8
	cmp	r8, 67
	jbe	.L42
.L87:
	lea	r8, -64[rax]
	shr	r8, 6
	lea	rdx, 3[r8+r8*2]
	add	rdx, r15
	.p2align 4,,10
	.p2align 3
.L24:
	mov	BYTE PTR [r15], -2
	add	r15, 3
	mov	BYTE PTR -2[r15], bpl
	mov	BYTE PTR -1[r15], r12b
	cmp	rdx, r15
	jne	.L24
	neg	r8
	sal	r8, 6
	lea	r8, -60[rax+r8]
.L23:
	cmp	r8, 64
	jbe	.L25
	mov	BYTE PTR [rdx], -18
	sub	r8, 60
	add	rdx, 3
	mov	WORD PTR -2[rdx], r14w
.L25:
	mov	eax, r8d
	cmp	r8, 11
	ja	.L26
	cmp	r14, 2047
	ja	.L26
	sal	esi, 5
	lea	r15, 2[rdx]
	lea	eax, -15[rsi+rax*4]
.L27:
	mov	BYTE PTR 1[rdx], r14b
	mov	BYTE PTR [rdx], al
	cmp	QWORD PTR 56[rsp], r10
	jbe	.L12
	mov	edx, DWORD PTR [rbx+r10]
	lea	r8d, -1[r10]
	mov	rsi, QWORD PTR 40[rsp]
	imul	eax, DWORD PTR -1[rbx+r10], 506832829
	shr	eax, cl
	mov	WORD PTR 80[rsp+rax*2], r8w
	imul	eax, edx, 506832829
	shr	eax, cl
	lea	rax, [rsi+rax*2]
	movzx	edi, WORD PTR [rax]
	mov	WORD PTR [rax], r10w
	cmp	edx, DWORD PTR [rbx+rdi]
	je	.L28
	imul	edx, DWORD PTR 1[rbx+r10], 506832829
	mov	esi, ecx
	lea	rax, 1[r10]
	shr	edx, cl
	jmp	.L29
.L17:
	xor	eax, eax
	test	r13, r13
	je	.L86
	.p2align 4,,10
	.p2align 3
.L21:
	movzx	edi, BYTE PTR [r9+rax]
	cmp	BYTE PTR [r11+rax], dil
	jne	.L19
	add	rax, 1
.L78:
	cmp	r13, rax
	ja	.L21
	lea	r8, 4[rax]
	add	r10, r8
	cmp	r8, 67
	ja	.L87
.L42:
	mov	rdx, r15
	jmp	.L23
	.p2align 4,,10
	.p2align 3
.L26:
	mov	BYTE PTR 2[rdx], sil
	lea	eax, -2[0+rax*4]
	lea	r15, 3[rdx]
	jmp	.L27
.L43:
	xor	r8d, r8d
	.p2align 4,,10
	.p2align 3
.L31:
	add	rcx, 1
	add	r8d, 1
	mov	BYTE PTR -1[rcx], al
	shr	rax, 8
	jne	.L31
	lea	r8d, -20[0+r8*4]
	mov	BYTE PTR [r15], r8b
	jmp	.L32
.L8:
	mov	rdi, QWORD PTR 40[rsp]
	mov	ecx, 64
	xor	eax, eax
	rep stosq
	cmp	rdx, 14
	ja	.L88
	xor	r10d, r10d
	jmp	.L12
.L81:
	mov	rdx, rbx
	call	realloc
	mov	rcx, rax
	test	rax, rax
	je	.L38
	mov	rax, QWORD PTR 32944[rsp]
	mov	QWORD PTR [rax], rcx
	mov	QWORD PTR 16[rax], rbx
	jmp	.L3
.L85:
	movdqu	xmm0, XMMWORD PTR [rdx]
	add	r15, 17
	movups	XMMWORD PTR -16[r15], xmm0
	jmp	.L30
.L4:
	movzx	eax, BYTE PTR 32936[rsp]
	lea	r15, 1[rcx]
	cmp	QWORD PTR 32936[rsp], 0
	mov	BYTE PTR [rcx], al
	je	.L7
	jmp	.L36
	.p2align 4,,10
	.p2align 3
.L86:
	mov	r10, rdx
	mov	r8d, 4
	mov	rdx, r15
	jmp	.L25
.L88:
	mov	esi, 24
	jmp	.L35
.L38:
	mov	eax, 2
	jmp	.L1
	.seh_endproc
	.p2align 4
	.globl	snappyUncompress
	.def	snappyUncompress;	.scl	2;	.type	32;	.endef
	.seh_proc	snappyUncompress
snappyUncompress:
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
	sub	rsp, 40
	.seh_stackalloc	40
	.seh_endprologue
	mov	QWORD PTR 8[r8], 0
	mov	rsi, rcx
	mov	rdi, rdx
	mov	r13, r8
	test	rdx, rdx
	je	.L93
	movzx	eax, BYTE PTR [rcx]
	mov	r12d, eax
	and	r12d, 127
	test	al, al
	jns	.L130
	cmp	rdx, 1
	je	.L93
	movzx	edx, BYTE PTR 1[rcx]
	mov	eax, edx
	and	eax, 127
	sal	eax, 7
	or	r12d, eax
	test	dl, dl
	jns	.L131
	cmp	rdi, 2
	je	.L93
	movzx	edx, BYTE PTR 2[rcx]
	mov	eax, edx
	and	eax, 127
	sal	eax, 14
	or	r12d, eax
	test	dl, dl
	jns	.L132
	cmp	rdi, 3
	je	.L93
	movzx	edx, BYTE PTR 3[rcx]
	mov	eax, edx
	and	eax, 127
	sal	eax, 21
	or	r12d, eax
	test	dl, dl
	jns	.L133
	cmp	rdi, 4
	je	.L93
	movzx	eax, BYTE PTR 4[rcx]
	cmp	al, 15
	ja	.L93
	sal	eax, 28
	mov	r15d, 5
	or	r12d, eax
.L92:
	mov	eax, 3
	cmp	r12, r9
	ja	.L89
	cmp	r12, QWORD PTR 16[r13]
	ja	.L179
.L94:
	xor	r14d, r14d
	cmp	rdi, r15
	ja	.L126
	jmp	.L95
	.p2align 4,,10
	.p2align 3
.L180:
	lea	ebx, 1[rdx]
	cmp	ebx, 60
	ja	.L97
	mov	rax, r12
	sub	rax, r14
	cmp	rax, rbx
	jb	.L93
.L98:
	mov	rax, rdi
	sub	rax, rbp
	cmp	rax, rbx
	jb	.L93
	mov	rcx, QWORD PTR 0[r13]
	lea	rdx, [rsi+rbp]
	lea	r15, 0[rbp+rbx]
	add	rcx, r14
	cmp	rbx, 64
	ja	.Llit_memcpy
	cmp	ebx, 16
	ja	.Llit_gt16
	cmp	ebx, 8
	jae	.Llit_8_16
	cmp	ebx, 4
	jae	.Llit_4_7
	movzx	eax, BYTE PTR [rdx]
	mov	BYTE PTR [rcx], al
	cmp	ebx, 1
	je	.L105
	movzx	eax, WORD PTR -2[rdx+rbx]
	mov	WORD PTR -2[rcx+rbx], ax
	jmp	.L105
.Llit_4_7:
	mov	eax, DWORD PTR [rdx]
	mov	r8d, DWORD PTR -4[rdx+rbx]
	mov	DWORD PTR [rcx], eax
	mov	DWORD PTR -4[rcx+rbx], r8d
	jmp	.L105
.Llit_8_16:
	mov	rax, QWORD PTR [rdx]
	mov	r8, QWORD PTR -8[rdx+rbx]
	mov	QWORD PTR [rcx], rax
	mov	QWORD PTR -8[rcx+rbx], r8
	jmp	.L105
.Llit_gt16:
	cmp	ebx, 32
	ja	.Llit_33_64
	movups	xmm0, XMMWORD PTR [rdx]
	movups	xmm1, XMMWORD PTR -16[rdx+rbx]
	movups	XMMWORD PTR [rcx], xmm0
	movups	XMMWORD PTR -16[rcx+rbx], xmm1
	jmp	.L105
.Llit_33_64:
	movups	xmm0, XMMWORD PTR [rdx]
	movups	xmm1, XMMWORD PTR 16[rdx]
	movups	xmm2, XMMWORD PTR -32[rdx+rbx]
	movups	xmm3, XMMWORD PTR -16[rdx+rbx]
	movups	XMMWORD PTR [rcx], xmm0
	movups	XMMWORD PTR 16[rcx], xmm1
	movups	XMMWORD PTR -32[rcx+rbx], xmm2
	movups	XMMWORD PTR -16[rcx+rbx], xmm3
	jmp	.L105
.Llit_memcpy:
	mov	r8, rbx
	call	memcpy
.L105:
	add	r14, rbx
	cmp	r15, rdi
	jnb	.L95
.L126:
	lea	r8, [rsi+r15]
	lea	rbp, 1[r15]
	movzx	ecx, BYTE PTR [r8]
	mov	edx, ecx
	mov	eax, ecx
	shr	edx, 2
	and	eax, 3
	je	.L180
	cmp	al, 1
	je	.L100
	lea	ebx, 1[rdx]
	mov	rdx, rdi
	sub	rdx, rbp
	cmp	al, 2
	jne	.Lcopy4_tag
	cmp	rdx, 2
	jb	.L93
	movzx	eax, WORD PTR [rsi+rbp]
	lea	r15, 3[r15]
	jmp	.L129
.Lcopy4_tag:
	cmp	rdx, 4
	jb	.L93
	mov	eax, DWORD PTR [rsi+rbp]
	lea	r15, 5[r15]
.L129:
	test	eax, eax
	je	.L93
	mov	edx, eax
	cmp	rdx, r14
	ja	.L93
	mov	rcx, r12
	sub	rcx, r14
	cmp	rbx, rcx
	ja	.L93
	mov	r9, QWORD PTR 0[r13]
	lea	rcx, [r9+r14]
	cmp	eax, 1
	jne	.L106
	movzx	edx, BYTE PTR -1[r9+r14]
	mov	eax, ebx
	movabs	r11, 72340172838076673
	imul	rdx, r11
	cmp	ebx, 8
	jnb	.L107
	test	bl, 4
	jne	.L181
	test	eax, eax
	je	.L105
	mov	BYTE PTR [rcx], dl
	test	al, 2
	je	.L105
	mov	WORD PTR -2[rcx+rax], dx
	jmp	.L105
	.p2align 4,,10
	.p2align 3
.L97:
	mov	rcx, rdi
	lea	eax, -59[rdx]
	sub	rcx, rbp
	cmp	rcx, rax
	jb	.L93
	lea	r9d, -60[rdx]
	xor	eax, eax
	xor	ebx, ebx
	.p2align 4,,10
	.p2align 3
.L99:
	movzx	edx, BYTE PTR 1[r8+rax]
	lea	ecx, 0[0+rax*8]
	sal	edx, cl
	or	ebx, edx
	mov	rdx, rax
	add	rax, 1
	cmp	r9, rdx
	jne	.L99
	mov	rax, r12
	add	rbx, 1
	lea	rbp, 2[r15+r9]
	sub	rax, r14
	cmp	rbx, rax
	jbe	.L98
	.p2align 4,,10
	.p2align 3
.L93:
	mov	eax, 1
.L89:
	add	rsp, 40
	pop	rbx
	pop	rsi
	pop	rdi
	pop	rbp
	pop	r12
	pop	r13
	pop	r14
	pop	r15
	ret
.L106:
	cmp	rbx, rdx
	mov	r8, rdx
	mov	rax, r14
	cmovbe	r8, rbx
	sub	rax, rdx
	add	r9, rax
	mov	eax, r8d
	cmp	r8d, 8
	jnb	.L113
	test	r8b, 4
	jne	.L182
	test	eax, eax
	je	.L178
	movzx	edx, BYTE PTR [r9]
	mov	BYTE PTR [rcx], dl
	test	al, 2
	je	.L178
	movzx	edx, WORD PTR -2[r9+rax]
	mov	WORD PTR -2[rcx+rax], dx
	jmp	.L178
	.p2align 4,,10
	.p2align 3
.L185:
	test	dl, 4
	jne	.L183
	test	edx, edx
	je	.L120
	movzx	r9d, BYTE PTR [rcx]
	mov	BYTE PTR [rax], r9b
	test	dl, 2
	jne	.L184
.L120:
	add	r8, rdx
.L178:
	cmp	rbx, r8
	jbe	.L105
	mov	rdx, rbx
	mov	rcx, QWORD PTR 0[r13]
	lea	rax, [r8+r14]
	sub	rdx, r8
	cmp	rdx, r8
	cmova	rdx, r8
	add	rax, QWORD PTR 0[r13]
	add	rcx, r14
	cmp	edx, 8
	jb	.L185
	cmp	edx, 16
	ja	.Lov_gt16
	mov	r9, QWORD PTR [rcx]
	mov	r10, QWORD PTR -8[rcx+rdx]
	mov	QWORD PTR [rax], r9
	mov	QWORD PTR -8[rax+rdx], r10
	jmp	.L120
.Lov_gt16:
	cmp	edx, 32
	ja	.Lov_33_64
	movups	xmm0, XMMWORD PTR [rcx]
	movups	xmm1, XMMWORD PTR -16[rcx+rdx]
	movups	XMMWORD PTR [rax], xmm0
	movups	XMMWORD PTR -16[rax+rdx], xmm1
	jmp	.L120
.Lov_33_64:
	movups	xmm0, XMMWORD PTR [rcx]
	movups	xmm1, XMMWORD PTR 16[rcx]
	movups	xmm2, XMMWORD PTR -32[rcx+rdx]
	movups	xmm3, XMMWORD PTR -16[rcx+rdx]
	movups	XMMWORD PTR [rax], xmm0
	movups	XMMWORD PTR 16[rax], xmm1
	movups	XMMWORD PTR -32[rax+rdx], xmm2
	movups	XMMWORD PTR -16[rax+rdx], xmm3
	jmp	.L120
	.p2align 4,,10
	.p2align 3
.L107:
	cmp	ebx, 16
	ja	.Lrle_gt16
	mov	QWORD PTR [rcx], rdx
	mov	QWORD PTR -8[rcx+rbx], rdx
	jmp	.L105
.Lrle_gt16:
	movq	xmm0, rdx
	punpcklqdq	xmm0, xmm0
	cmp	ebx, 32
	ja	.Lrle_33_64
	movups	XMMWORD PTR [rcx], xmm0
	movups	XMMWORD PTR -16[rcx+rbx], xmm0
	jmp	.L105
.Lrle_33_64:
	movups	XMMWORD PTR [rcx], xmm0
	movups	XMMWORD PTR 16[rcx], xmm0
	movups	XMMWORD PTR -32[rcx+rbx], xmm0
	movups	XMMWORD PTR -16[rcx+rbx], xmm0
	jmp	.L105
	.p2align 4,,10
	.p2align 3
.L113:
	cmp	r8d, 16
	ja	.Lcp_gt16
	mov	rax, QWORD PTR [r9]
	mov	rdx, QWORD PTR -8[r9+r8]
	mov	QWORD PTR [rcx], rax
	mov	QWORD PTR -8[rcx+r8], rdx
	cmp	rbx, r8
	ja	.Lcp_rem
	jmp	.L105
.Lcp_gt16:
	cmp	r8d, 32
	ja	.Lcp_33_64
	movups	xmm0, XMMWORD PTR [r9]
	movups	xmm1, XMMWORD PTR -16[r9+r8]
	movups	XMMWORD PTR [rcx], xmm0
	movups	XMMWORD PTR -16[rcx+r8], xmm1
	cmp	rbx, r8
	ja	.Lcp_rem
	jmp	.L105
.Lcp_33_64:
	movups	xmm0, XMMWORD PTR [r9]
	movups	xmm1, XMMWORD PTR 16[r9]
	movups	xmm2, XMMWORD PTR -32[r9+r8]
	movups	xmm3, XMMWORD PTR -16[r9+r8]
	movups	XMMWORD PTR [rcx], xmm0
	movups	XMMWORD PTR 16[rcx], xmm1
	movups	XMMWORD PTR -32[rcx+r8], xmm2
	movups	XMMWORD PTR -16[rcx+r8], xmm3
	cmp	rbx, r8
	jbe	.L105
.Lcp_rem:
	mov	rdx, rbx
	sub	rdx, r8
	cmp	rdx, r8
	ja	.L178
	lea	rax, [rcx+r8]
	cmp	edx, 16
	ja	.Lcp_rem_17_32
	cmp	edx, 8
	jae	.Lcp_rem_8_16
	cmp	edx, 4
	jae	.Lcp_rem_4_7
	movzx	r10d, BYTE PTR [r9]
	mov	BYTE PTR [rax], r10b
	cmp	edx, 1
	je	.L105
	movzx	r10d, WORD PTR -2[r9+rdx]
	mov	WORD PTR -2[rax+rdx], r10w
	jmp	.L105
.Lcp_rem_4_7:
	mov	r10d, DWORD PTR [r9]
	mov	r11d, DWORD PTR -4[r9+rdx]
	mov	DWORD PTR [rax], r10d
	mov	DWORD PTR -4[rax+rdx], r11d
	jmp	.L105
.Lcp_rem_8_16:
	mov	r10, QWORD PTR [r9]
	mov	r11, QWORD PTR -8[r9+rdx]
	mov	QWORD PTR [rax], r10
	mov	QWORD PTR -8[rax+rdx], r11
	jmp	.L105
.Lcp_rem_17_32:
	movups	xmm0, XMMWORD PTR [r9]
	movups	xmm1, XMMWORD PTR -16[r9+rdx]
	movups	XMMWORD PTR [rax], xmm0
	movups	XMMWORD PTR -16[rax+rdx], xmm1
	jmp	.L105
	.p2align 4,,10
	.p2align 3
.L100:
	and	edx, 7
	lea	rbx, 4[rdx]
	cmp	rdi, rbp
	je	.L93
	movzx	eax, BYTE PTR [rsi+rbp]
	shr	ecx, 5
	add	r15, 2
	sal	ecx, 8
	add	eax, ecx
	jmp	.L129
	.p2align 4,,10
	.p2align 3
.L183:
	mov	r9d, DWORD PTR [rcx]
	mov	DWORD PTR [rax], r9d
	mov	r9d, edx
	mov	ecx, DWORD PTR -4[rcx+r9]
	mov	DWORD PTR -4[rax+r9], ecx
	jmp	.L120
.L179:
	mov	rcx, QWORD PTR 0[r13]
	mov	rdx, r12
	call	realloc
	test	rax, rax
	je	.L135
	mov	QWORD PTR 0[r13], rax
	mov	QWORD PTR 16[r13], r12
	jmp	.L94
.L184:
	mov	r9d, edx
	movzx	ecx, WORD PTR -2[rcx+r9]
	mov	WORD PTR -2[rax+r9], cx
	jmp	.L120
.L130:
	mov	r15d, 1
	jmp	.L92
.L131:
	mov	r15d, 2
	jmp	.L92
.L132:
	mov	r15d, 3
	jmp	.L92
.L133:
	mov	r15d, 4
	jmp	.L92
.L95:
	cmp	r12, r14
	jne	.L93
	mov	QWORD PTR 8[r13], r12
	xor	eax, eax
	jmp	.L89
.L181:
	mov	DWORD PTR [rcx], edx
	mov	DWORD PTR -4[rcx+rax], edx
	jmp	.L105
.L182:
	mov	edx, DWORD PTR [r9]
	mov	DWORD PTR [rcx], edx
	mov	edx, DWORD PTR -4[r9+rax]
	mov	DWORD PTR -4[rcx+rax], edx
	jmp	.L178
.L135:
	mov	eax, 2
	jmp	.L89
	.seh_endproc
	.ident	"GCC: (MinGW-W64 x86_64-posix-seh, built by Brecht Sanders) 11.1.0"
	.def	memset;	.scl	2;	.type	32;	.endef
	.def	memcpy;	.scl	2;	.type	32;	.endef
	.def	realloc;	.scl	2;	.type	32;	.endef
