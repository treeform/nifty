/* Frozen GCC-derived Windows AMD64 reference; see the adjacent manifest.
 * Baseline instructions are retained except documented manual edits. */
#if !defined(_WIN32) || !defined(__x86_64__)
#error "This reference requires the Windows AMD64 ABI"
#endif
	.file	"json_document_nifty_adapter.c"
	.intel_syntax noprefix
	.text
	.p2align 4
	.def	f_niftyModule3_s_jsonStringQuadValue;	.scl	3;	.type	32;	.endef
	.seh_proc	f_niftyModule3_s_jsonStringQuadValue
f_niftyModule3_s_jsonStringQuadValue:
	.seh_endprologue
	mov	r8, rdx
	mov	rdx, QWORD PTR [rdx]
	test	rdx, rdx
	js	.L23
	mov	r9, QWORD PTR [rcx]
	cmp	r9, rdx
	jle	.L23
	mov	rcx, QWORD PTR 16[rcx]
	movzx	r10d, BYTE PTR [rcx+rdx]
	lea	rax, -48[r10]
	cmp	rax, 9
	jbe	.L4
	lea	rax, -65[r10]
	cmp	rax, 5
	jbe	.L25
	lea	rax, -97[r10]
	cmp	rax, 5
	ja	.L23
	lea	rax, -87[r10]
.L4:
	lea	r10, 1[rdx]
	cmp	r9, r10
	jle	.L23
	movzx	r11d, BYTE PTR 1[rcx+rdx]
	lea	r10, -48[r11]
	cmp	r10, 9
	jbe	.L7
	lea	r10, -65[r11]
	cmp	r10, 5
	jbe	.L26
	lea	r10, -97[r11]
	cmp	r10, 5
	ja	.L23
	lea	r10, -87[r11]
.L7:
	sal	rax, 4
	add	rax, r10
	lea	r10, 2[rdx]
	cmp	r9, r10
	jle	.L23
	movzx	r11d, BYTE PTR 2[rcx+rdx]
	lea	r10, -48[r11]
	cmp	r10, 9
	jbe	.L10
	lea	r10, -65[r11]
	cmp	r10, 5
	jbe	.L27
	lea	r10, -97[r11]
	cmp	r10, 5
	ja	.L23
	lea	r10, -87[r11]
.L10:
	sal	rax, 4
	add	rax, r10
	lea	r10, 3[rdx]
	cmp	r9, r10
	jle	.L23
	movzx	r9d, BYTE PTR 3[rcx+rdx]
	lea	rcx, -48[r9]
	cmp	rcx, 9
	jbe	.L13
	lea	rcx, -65[r9]
	cmp	rcx, 5
	jbe	.L28
	lea	rcx, -97[r9]
	cmp	rcx, 5
	ja	.L23
	lea	rcx, -87[r9]
.L13:
	add	rdx, 4
	sal	rax, 4
	mov	QWORD PTR [r8], rdx
	add	rax, rcx
.L1:
	ret
	.p2align 4,,10
	.p2align 3
.L25:
	lea	rax, -55[r10]
	jmp	.L4
	.p2align 4,,10
	.p2align 3
.L26:
	lea	r10, -55[r11]
	jmp	.L7
	.p2align 4,,10
	.p2align 3
.L27:
	lea	r10, -55[r11]
	jmp	.L10
	.p2align 4,,10
	.p2align 3
.L28:
	lea	rcx, -55[r9]
	sal	rax, 4
	add	rdx, 4
	mov	QWORD PTR [r8], rdx
	add	rax, rcx
	jmp	.L1
	.p2align 4,,10
	.p2align 3
.L23:
	mov	rax, -1
	ret
	.seh_endproc
	.p2align 4
	.def	f_documentDigestTextBody;	.scl	3;	.type	32;	.endef
	.seh_proc	f_documentDigestTextBody
f_documentDigestTextBody:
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
	.seh_endprologue
	mov	rax, rdx
	mov	rsi, rcx
	mov	rcx, rdx
	or	rax, r8
	js	.L43
	mov	rdi, QWORD PTR [rsi]
	cmp	rdi, r8
	jl	.L43
	mov	rax, r8
	sub	rax, rdx
	js	.L43
	je	.L37
	lea	rbx, -1[rax]
	sar	rbx, 2
	je	.L32
	xor	r10d, r10d
	lea	rbp, -3[r8]
	lea	r12, -3[rdi]
	movabs	r11, 9223372036854775803
	movabs	r13, -8543223828751151131
	.p2align 4,,10
	.p2align 3
.L40:
	cmp	rcx, r11
	jle	.L74
.L33:
	mov	rax, r8
	sub	rax, rcx
.L32:
	cmp	rax, 4
	jne	.L36
	movabs	rdx, 9223372036854775804
	cmp	rcx, rdx
	jg	.L36
	lea	rax, 1[rcx]
	lea	r8, 2[rcx]
	cmp	rax, r8
	lea	rdx, 3[rcx]
	cmovl	rax, r8
	cmp	rax, rdx
	cmovl	rax, rdx
	cmp	rdi, rax
	jg	.L75
.L37:
	mov	rcx, r9
	sal	rcx, 8
.L72:
	add	rcx, r9
.L73:
	movabs	rdx, -8543223828751151131
	mov	rax, rcx
	imul	rdx
	lea	rax, [rdx+rcx]
	mov	rdx, rcx
	sar	rdx, 63
	sar	rax, 29
	sub	rax, rdx
	imul	rdx, rax, 1000000007
	mov	rax, rcx
	sub	rax, rdx
.L29:
	pop	rbx
	pop	rsi
	pop	rdi
	pop	rbp
	pop	r12
	pop	r13
	pop	r14
	ret
	.p2align 4,,10
	.p2align 3
.L74:
	cmp	rbp, rcx
	jle	.L34
	cmp	r12, rcx
	jle	.L34
	lea	rdx, 1[rcx]
	lea	r14, 2[rcx]
	cmp	rdx, r14
	lea	rax, 3[rcx]
	cmovl	rdx, r14
	cmp	rdx, rax
	cmovl	rdx, rax
	cmp	rdi, rdx
	jg	.L76
.L35:
	add	rcx, 4
.L34:
	add	r10, 1
	cmp	r10, rbx
	jne	.L40
	jmp	.L33
	.p2align 4,,10
	.p2align 3
.L36:
	cmp	rax, 3
	jne	.L38
	movabs	rdx, 9223372036854775805
	cmp	rcx, rdx
	jg	.L38
	lea	rax, 1[rcx]
	lea	rdx, 2[rcx]
	cmp	rax, rdx
	cmovl	rax, rdx
	cmp	rdi, rax
	jle	.L37
	mov	rdx, QWORD PTR 16[rsi]
	imul	r9, r9, 362470373
	movzx	eax, BYTE PTR [rdx+rcx]
	movzx	r8d, BYTE PTR 1[rdx+rcx]
	movzx	ecx, BYTE PTR 2[rdx+rcx]
	imul	rax, rax, 16974593
	imul	r8, r8, 66049
	mov	rdx, rcx
	sal	rdx, 8
	add	rax, r9
	add	rdx, rcx
	add	rax, r8
	lea	rcx, [rax+rdx]
	jmp	.L73
	.p2align 4,,10
	.p2align 3
.L38:
	cmp	rax, 2
	jne	.L39
	movabs	rdx, 9223372036854775807
	cmp	rcx, rdx
	je	.L39
	lea	rax, 1[rcx]
	cmp	rdi, rax
	jle	.L37
	mov	rdx, QWORD PTR 16[rsi]
	imul	r9, r9, 16974593
	movzx	eax, BYTE PTR [rdx+rcx]
	movzx	ecx, BYTE PTR 1[rdx+rcx]
	imul	rax, rax, 66049
	mov	rdx, rcx
	sal	rdx, 8
	add	rdx, rcx
	add	rax, r9
	lea	rcx, [rax+rdx]
	jmp	.L73
	.p2align 4,,10
	.p2align 3
.L39:
	cmp	rax, 1
	jne	.L37
	cmp	rdi, rcx
	jle	.L37
	mov	rax, QWORD PTR 16[rsi]
	imul	r9, r9, 66049
	movzx	eax, BYTE PTR [rax+rcx]
	mov	rcx, rax
	sal	rcx, 8
	add	rcx, rax
	jmp	.L72
.L75:
	mov	rdx, QWORD PTR 16[rsi]
	imul	r9, r9, 154885210
	movzx	eax, BYTE PTR [rdx+rcx]
	movzx	r8d, BYTE PTR 1[rdx+rcx]
	imul	rax, rax, 362470373
	imul	r8, r8, 16974593
	add	rax, r9
	add	rax, r8
	movzx	r8d, BYTE PTR 2[rdx+rcx]
	movzx	ecx, BYTE PTR 3[rdx+rcx]
	imul	r8, r8, 66049
	mov	rdx, rcx
	sal	rdx, 8
	add	rdx, rcx
	add	rax, r8
	lea	rcx, [rax+rdx]
	jmp	.L73
.L76:
	mov	rax, QWORD PTR 16[rsi]
	imul	r9, r9, 362470373
	movzx	r14d, BYTE PTR [rax+rcx]
	movzx	edx, BYTE PTR 1[rax+rcx]
	imul	r14, r14, 16974593
	imul	rdx, rdx, 66049
	add	r14, r9
	movzx	r9d, BYTE PTR 2[rax+rcx]
	movzx	eax, BYTE PTR 3[rax+rcx]
	add	r14, rdx
	mov	rdx, r9
	sal	rdx, 8
	add	rdx, r9
	add	r14, rdx
	add	r14, rax
	mov	rax, r14
	imul	r13
	mov	rax, r14
	sar	rax, 63
	lea	r9, [rdx+r14]
	sar	r9, 29
	sub	r9, rax
	imul	rax, r9, 1000000007
	sub	r14, rax
	mov	r9, r14
	jmp	.L35
.L43:
	mov	rax, -1
	jmp	.L29
	.seh_endproc
	.p2align 4
	.def	NS_ds_adds.constprop.0;	.scl	3;	.type	32;	.endef
	.seh_proc	NS_ds_adds.constprop.0
NS_ds_adds.constprop.0:
	push	r12
	.seh_pushreg	r12
	push	rdi
	.seh_pushreg	rdi
	push	rsi
	.seh_pushreg	rsi
	push	rbx
	.seh_pushreg	rbx
	sub	rsp, 40
	.seh_stackalloc	40
	.seh_endprologue
	movabs	rax, 9223372036854775807
	mov	rdi, rdx
	mov	rdx, QWORD PTR [rcx]
	mov	rbx, rcx
	cmp	rdx, rax
	jne	.L78
.L80:
	xor	eax, eax
	add	rsp, 40
	pop	rbx
	pop	rsi
	pop	rdi
	pop	r12
	ret
	.p2align 4,,10
	.p2align 3
.L78:
	mov	rsi, rdx
	add	rsi, 1
	js	.L80
	mov	rax, QWORD PTR 8[rcx]
	mov	r12, QWORD PTR 16[rcx]
	cmp	rsi, rax
	jle	.L81
	test	rax, rax
	jle	.L93
	movabs	rcx, 4611686018427387903
	cmp	rax, rcx
	jg	.L92
.L83:
	movabs	rcx, 4611686018427387903
	jmp	.L85
	.p2align 4,,10
	.p2align 3
.L86:
	cmp	rax, rcx
	jg	.L92
.L85:
	add	rax, rax
	cmp	rsi, rax
	jg	.L86
	lea	rdx, 24[rax]
	mov	rsi, rax
.L84:
	mov	rcx, r12
	call	realloc
	mov	r12, rax
	test	rax, rax
	je	.L80
	mov	rcx, QWORD PTR 8[rbx]
	xor	edx, edx
	mov	r8, rsi
	sub	r8, QWORD PTR 8[rbx]
	add	rcx, rax
	call	memset
	mov	QWORD PTR 16[rbx], r12
	mov	rdx, QWORD PTR [rbx]
	mov	QWORD PTR 8[rbx], rsi
.L81:
	movzx	eax, BYTE PTR [rdi]
	mov	BYTE PTR [r12+rdx], al
	mov	eax, 1
	add	QWORD PTR [rbx], 1
	add	rsp, 40
	pop	rbx
	pop	rsi
	pop	rdi
	pop	r12
	ret
	.p2align 4,,10
	.p2align 3
.L93:
	mov	eax, 8
	cmp	rsi, 8
	jg	.L83
	mov	edx, 32
	mov	esi, 8
	jmp	.L84
	.p2align 4,,10
	.p2align 3
.L92:
	add	rdx, 25
	jmp	.L84
	.seh_endproc
	.p2align 4
	.def	f_niftyModule3_s_jsonStringScanBody;	.scl	3;	.type	32;	.endef
	.seh_proc	f_niftyModule3_s_jsonStringScanBody
f_niftyModule3_s_jsonStringScanBody:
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
	sub	rsp, 392
	.seh_stackalloc	392
	.seh_endprologue
	mov	rbx, QWORD PTR 496[rsp]
	mov	r12, rcx
	mov	r13, rdx
	mov	rsi, r9
	test	r8, r8
	js	.L222
	mov	rax, QWORD PTR [rdx]
	mov	QWORD PTR 56[rsp], rax
	cmp	rax, r8
	jle	.L222
	mov	rax, QWORD PTR 16[rdx]
	cmp	BYTE PTR [rax+r8], 34
	je	.L98
	movabs	rax, 7234316346693023813
	mov	QWORD PTR [rbx], r8
	movabs	rdx, 2334956330985747232
	mov	QWORD PTR 104[rsp], rax
	movabs	rax, 435745158513
	mov	QWORD PTR 112[rsp], rdx
	xor	edx, edx
	mov	QWORD PTR 120[rsp], rax
	mov	QWORD PTR 128[rsp], rdx
	mov	QWORD PTR 136[rsp], 0
	mov	QWORD PTR 144[rsp], 0
	mov	QWORD PTR 152[rsp], 0
	mov	QWORD PTR 160[rsp], 0
	mov	QWORD PTR 168[rsp], 0
	mov	QWORD PTR 176[rsp], 0
	mov	QWORD PTR 184[rsp], 0
	mov	QWORD PTR 192[rsp], 0
	mov	QWORD PTR 200[rsp], 0
	mov	QWORD PTR 208[rsp], 0
	mov	QWORD PTR 216[rsp], 0
	mov	QWORD PTR 224[rsp], 0
	mov	QWORD PTR 96[rsp], 21
	jmp	.L223
	.p2align 4,,10
	.p2align 3
.L222:
	movabs	rax, 7234316346693023813
	mov	QWORD PTR [rbx], r8
	movabs	rdx, 29113321772053280
	mov	QWORD PTR 104[rsp], rax
	mov	QWORD PTR 112[rsp], rdx
	mov	QWORD PTR 120[rsp], 0
	mov	QWORD PTR 128[rsp], 0
	mov	QWORD PTR 136[rsp], 0
	mov	QWORD PTR 144[rsp], 0
	mov	QWORD PTR 152[rsp], 0
	mov	QWORD PTR 160[rsp], 0
	mov	QWORD PTR 168[rsp], 0
	mov	QWORD PTR 176[rsp], 0
	mov	QWORD PTR 184[rsp], 0
	mov	QWORD PTR 192[rsp], 0
	mov	QWORD PTR 200[rsp], 0
	mov	QWORD PTR 208[rsp], 0
	mov	QWORD PTR 216[rsp], 0
	mov	QWORD PTR 224[rsp], 0
	mov	QWORD PTR 96[rsp], 15
.L223:
	movdqa	xmm2, XMMWORD PTR 96[rsp]
	movdqa	xmm3, XMMWORD PTR 112[rsp]
	mov	QWORD PTR 8[rbx], 3
	movdqa	xmm4, XMMWORD PTR 128[rsp]
	movdqa	xmm5, XMMWORD PTR 144[rsp]
	movups	XMMWORD PTR 16[rbx], xmm2
	movups	XMMWORD PTR 32[rbx], xmm3
	movups	XMMWORD PTR 48[rbx], xmm4
	movups	XMMWORD PTR 64[rbx], xmm5
.L206:
	mov	rax, QWORD PTR 224[rsp]
	mov	BYTE PTR 8[r12], 0
	movdqa	xmm2, XMMWORD PTR 160[rsp]
	movdqa	xmm3, XMMWORD PTR 176[rsp]
	mov	QWORD PTR [r12], 0
	movdqa	xmm4, XMMWORD PTR 192[rsp]
	mov	QWORD PTR 144[rbx], rax
	movdqa	xmm5, XMMWORD PTR 208[rsp]
	movups	XMMWORD PTR 80[rbx], xmm2
	movups	XMMWORD PTR 96[rbx], xmm3
	movups	XMMWORD PTR 112[rbx], xmm4
	movups	XMMWORD PTR 128[rbx], xmm5
.L94:
	mov	rax, r12
	add	rsp, 392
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
.L98:
	mov	r10, QWORD PTR 56[rsp]
	lea	rbp, 1[r8]
	mov	QWORD PTR 496[rsp], rbx
	movabs	r9, 4611686018427387903
	mov	QWORD PTR 88[rsp], rbp
	mov	rbx, r10
	mov	QWORD PTR 40[rsp], 0
	mov	QWORD PTR 72[rsp], 191
	mov	QWORD PTR 64[rsp], 128
	mov	QWORD PTR 48[rsp], 0
	mov	QWORD PTR 464[rsp], rcx
	cmp	rbp, rbx
	jge	.L226
.L101:
	cmp	QWORD PTR 48[rsp], 0
	je	.L227
	mov	rax, QWORD PTR 16[r13]
	lea	rcx, 1[rbp]
	movzx	eax, BYTE PTR [rax+rbp]
	mov	QWORD PTR 88[rsp], rcx
	mov	rdx, rax
	cmp	rax, QWORD PTR 64[rsp]
	jl	.L203
	cmp	rax, QWORD PTR 72[rsp]
	jg	.L203
	mov	BYTE PTR 240[rsp], dl
	mov	rcx, rsi
	lea	rdx, 240[rsp]
	sub	QWORD PTR 48[rsp], 1
	call	NS_ds_adds.constprop.0
	movabs	r9, 4611686018427387903
	test	al, al
	je	.L212
	mov	QWORD PTR 72[rsp], 191
	mov	QWORD PTR 64[rsp], 128
.L114:
	add	QWORD PTR 40[rsp], 1
	mov	rbp, QWORD PTR 88[rsp]
	mov	rax, QWORD PTR 40[rsp]
	cmp	QWORD PTR 56[rsp], rax
	jle	.L228
	test	rbp, rbp
	js	.L112
	mov	rbx, QWORD PTR 0[r13]
	cmp	rbp, rbx
	jl	.L101
.L226:
	mov	rbx, QWORD PTR 496[rsp]
	movabs	rax, 7956010554822520405
	movabs	rdx, 8247343400582739041
	mov	QWORD PTR 120[rsp], 6778473
	mov	QWORD PTR 104[rsp], rax
	mov	r12, QWORD PTR 464[rsp]
	mov	QWORD PTR 112[rsp], rdx
	movdqa	xmm5, XMMWORD PTR 112[rsp]
	mov	QWORD PTR 96[rsp], 19
	movdqa	xmm4, XMMWORD PTR 96[rsp]
	mov	QWORD PTR 128[rsp], 0
	mov	QWORD PTR 136[rsp], 0
	mov	QWORD PTR 144[rsp], 0
	mov	QWORD PTR 152[rsp], 0
	mov	QWORD PTR 160[rsp], 0
	mov	QWORD PTR 168[rsp], 0
	mov	QWORD PTR 176[rsp], 0
	mov	QWORD PTR 184[rsp], 0
	mov	QWORD PTR 192[rsp], 0
	mov	QWORD PTR 200[rsp], 0
	mov	QWORD PTR 208[rsp], 0
	mov	QWORD PTR 216[rsp], 0
	mov	QWORD PTR 224[rsp], 0
	mov	QWORD PTR [rbx], rbp
	mov	QWORD PTR 8[rbx], 3
	movups	XMMWORD PTR 16[rbx], xmm4
	movups	XMMWORD PTR 32[rbx], xmm5
.L215:
	movdqa	xmm4, XMMWORD PTR 128[rsp]
	movdqa	xmm5, XMMWORD PTR 144[rsp]
	movups	XMMWORD PTR 48[rbx], xmm4
	movups	XMMWORD PTR 64[rbx], xmm5
.L213:
	movdqa	xmm0, XMMWORD PTR 160[rsp]
	mov	BYTE PTR 8[r12], 0
	mov	rax, QWORD PTR 224[rsp]
	mov	QWORD PTR [r12], 0
	movdqa	xmm1, XMMWORD PTR 176[rsp]
	movups	XMMWORD PTR 80[rbx], xmm0
	movdqa	xmm2, XMMWORD PTR 192[rsp]
	movdqa	xmm3, XMMWORD PTR 208[rsp]
	mov	QWORD PTR 144[rbx], rax
	movups	XMMWORD PTR 96[rbx], xmm1
	movups	XMMWORD PTR 112[rbx], xmm2
	movups	XMMWORD PTR 128[rbx], xmm3
	jmp	.L94
	.p2align 4,,10
	.p2align 3
.L227:
	movabs	r12, 9223372036854775807
	.p2align 4,,10
	.p2align 3
.L111:
	mov	rax, QWORD PTR 16[r13]
	movzx	eax, BYTE PTR [rax+rbp]
	cmp	al, 34
	mov	rdi, rax
	sete	dl
	cmp	al, 92
	sete	cl
	or	dl, cl
	jne	.L103
	sub	rax, 32
	cmp	rax, 95
	ja	.L103
	mov	rdx, QWORD PTR [rsi]
	cmp	rdx, r12
	je	.L214
	mov	r14, rdx
	add	r14, 1
	js	.L214
	mov	rax, QWORD PTR 8[rsi]
	mov	r15, QWORD PTR 16[rsi]
	cmp	r14, rax
	jle	.L105
	test	rax, rax
	jg	.L110
	jmp	.L229
	.p2align 4,,10
	.p2align 3
.L109:
	add	rax, rax
	cmp	r14, rax
	jle	.L230
.L110:
	cmp	rax, r9
	jle	.L109
	add	rdx, 25
.L108:
	mov	rcx, r15
	call	realloc
	mov	r15, rax
	test	rax, rax
	je	.L214
	mov	rcx, QWORD PTR 8[rsi]
	xor	edx, edx
	mov	r8, r14
	sub	r8, QWORD PTR 8[rsi]
	add	rcx, rax
	call	memset
	mov	QWORD PTR 16[rsi], r15
	mov	rdx, QWORD PTR [rsi]
	movabs	r9, 4611686018427387903
	mov	QWORD PTR 8[rsi], r14
.L105:
	add	rbp, 1
	mov	BYTE PTR [r15+rdx], dil
	mov	QWORD PTR 88[rsp], rbp
	add	QWORD PTR [rsi], 1
	cmp	rbp, rbx
	jne	.L111
.L103:
	test	rbp, rbp
	js	.L112
	mov	r14, QWORD PTR 0[r13]
	cmp	rbp, r14
	jge	.L112
	mov	rdi, QWORD PTR 16[r13]
	lea	rcx, 1[rbp]
	movzx	eax, BYTE PTR [rdi+rbp]
	mov	QWORD PTR 88[rsp], rcx
	mov	rdx, rax
	cmp	al, 34
	je	.L231
	cmp	rax, 92
	je	.L232
	cmp	rax, 31
	jle	.L233
	cmp	rax, 127
	jle	.L143
	lea	rcx, -194[rax]
	cmp	rcx, 29
	jbe	.L157
	lea	rcx, -224[rax]
	cmp	rcx, 15
	jbe	.L234
	lea	rcx, -240[rax]
	cmp	rcx, 4
	ja	.L145
	cmp	rax, 240
	je	.L160
	cmp	rax, 244
	mov	ecx, 191
	mov	eax, 143
	mov	QWORD PTR 64[rsp], 128
	mov	QWORD PTR 48[rsp], 3
	cmovne	rax, rcx
	mov	QWORD PTR 72[rsp], rax
	.p2align 4,,10
	.p2align 3
.L143:
	mov	BYTE PTR 240[rsp], dl
	mov	rcx, rsi
	lea	rdx, 240[rsp]
	call	NS_ds_adds.constprop.0
	movabs	r9, 4611686018427387903
	test	al, al
	jne	.L114
.L212:
	mov	rbx, QWORD PTR 496[rsp]
	movabs	rax, 6998707544846922835
	movabs	rdx, 8028075772393516140
	mov	QWORD PTR 136[rsp], 0
	mov	QWORD PTR 104[rsp], rax
	movabs	rax, 7234307576302018670
	mov	r12, QWORD PTR 464[rsp]
	mov	QWORD PTR 112[rsp], rdx
	xor	edx, edx
	mov	QWORD PTR 120[rsp], rax
	movdqa	xmm5, XMMWORD PTR 112[rsp]
	mov	QWORD PTR 128[rsp], rdx
	movdqa	xmm0, XMMWORD PTR 128[rsp]
	mov	QWORD PTR 144[rsp], 0
	mov	QWORD PTR 152[rsp], 0
	movdqa	xmm1, XMMWORD PTR 144[rsp]
	mov	QWORD PTR 96[rsp], 24
	movdqa	xmm4, XMMWORD PTR 96[rsp]
	mov	QWORD PTR 160[rsp], 0
	mov	QWORD PTR 168[rsp], 0
	mov	QWORD PTR 176[rsp], 0
	mov	QWORD PTR 184[rsp], 0
	mov	QWORD PTR 192[rsp], 0
	mov	QWORD PTR 200[rsp], 0
	mov	QWORD PTR 208[rsp], 0
	mov	QWORD PTR 216[rsp], 0
	mov	QWORD PTR 224[rsp], 0
	mov	QWORD PTR [rbx], rbp
	mov	QWORD PTR 8[rbx], 5
	movups	XMMWORD PTR 16[rbx], xmm4
	movups	XMMWORD PTR 32[rbx], xmm5
	movups	XMMWORD PTR 48[rbx], xmm0
	movups	XMMWORD PTR 64[rbx], xmm1
	jmp	.L206
.L237:
	cmp	al, 34
	je	.L135
	cmp	al, 47
	jne	.L202
.L135:
	lea	rdx, 240[rsp]
	mov	rcx, rsi
	mov	BYTE PTR 240[rsp], al
	call	NS_ds_adds.constprop.0
	movabs	r9, 4611686018427387903
	test	al, al
	jne	.L114
	.p2align 4,,10
	.p2align 3
.L214:
	mov	rbx, QWORD PTR 496[rsp]
	movabs	rax, 6998707544846922835
	movabs	rdx, 8028075772393516140
	mov	QWORD PTR 136[rsp], 0
	mov	QWORD PTR 104[rsp], rax
	movabs	rax, 7234307576302018670
	mov	r12, QWORD PTR 464[rsp]
	mov	QWORD PTR 112[rsp], rdx
	xor	edx, edx
	mov	QWORD PTR 120[rsp], rax
	mov	QWORD PTR 128[rsp], rdx
	mov	QWORD PTR 144[rsp], 0
	mov	QWORD PTR 152[rsp], 0
	mov	QWORD PTR 160[rsp], 0
	mov	QWORD PTR 168[rsp], 0
	mov	QWORD PTR 176[rsp], 0
	mov	QWORD PTR 184[rsp], 0
	mov	QWORD PTR 192[rsp], 0
	mov	QWORD PTR 200[rsp], 0
	mov	QWORD PTR 208[rsp], 0
	mov	QWORD PTR 216[rsp], 0
	mov	QWORD PTR 224[rsp], 0
	mov	QWORD PTR 96[rsp], 24
	mov	QWORD PTR [rbx], rbp
	mov	QWORD PTR 8[rbx], 5
.L208:
	movdqa	xmm0, XMMWORD PTR 96[rsp]
	movdqa	xmm1, XMMWORD PTR 112[rsp]
	mov	QWORD PTR [r12], 0
	movdqa	xmm2, XMMWORD PTR 128[rsp]
	mov	BYTE PTR 8[r12], 0
	movdqa	xmm3, XMMWORD PTR 144[rsp]
	mov	rax, QWORD PTR 224[rsp]
	movups	XMMWORD PTR 16[rbx], xmm0
	movdqa	xmm4, XMMWORD PTR 160[rsp]
	movups	XMMWORD PTR 32[rbx], xmm1
	movdqa	xmm5, XMMWORD PTR 176[rsp]
	movdqa	xmm0, XMMWORD PTR 192[rsp]
	mov	QWORD PTR 144[rbx], rax
	movdqa	xmm1, XMMWORD PTR 208[rsp]
	movups	XMMWORD PTR 48[rbx], xmm2
	movups	XMMWORD PTR 64[rbx], xmm3
	movups	XMMWORD PTR 80[rbx], xmm4
	movups	XMMWORD PTR 96[rbx], xmm5
	movups	XMMWORD PTR 112[rbx], xmm0
	movups	XMMWORD PTR 128[rbx], xmm1
	jmp	.L94
	.p2align 4,,10
	.p2align 3
.L230:
	lea	rdx, 24[rax]
	mov	r14, rax
	jmp	.L108
	.p2align 4,,10
	.p2align 3
.L229:
	mov	eax, 8
	cmp	r14, 8
	jg	.L109
	mov	edx, 32
	mov	r14d, 8
	jmp	.L108
	.p2align 4,,10
	.p2align 3
.L112:
	mov	rbx, QWORD PTR 496[rsp]
	movabs	rax, 7956010554822520405
	movabs	rdx, 8247343400582739041
	mov	QWORD PTR 120[rsp], 6778473
	mov	QWORD PTR 104[rsp], rax
	mov	r12, QWORD PTR 464[rsp]
	mov	QWORD PTR 112[rsp], rdx
	mov	QWORD PTR 128[rsp], 0
	mov	QWORD PTR 136[rsp], 0
	mov	QWORD PTR 144[rsp], 0
	mov	QWORD PTR 152[rsp], 0
	mov	QWORD PTR 160[rsp], 0
	mov	QWORD PTR 168[rsp], 0
	mov	QWORD PTR 176[rsp], 0
	mov	QWORD PTR 184[rsp], 0
	mov	QWORD PTR 192[rsp], 0
	mov	QWORD PTR 200[rsp], 0
	mov	QWORD PTR 208[rsp], 0
	mov	QWORD PTR 216[rsp], 0
	mov	QWORD PTR 224[rsp], 0
	mov	QWORD PTR 96[rsp], 19
	mov	QWORD PTR [rbx], rbp
	jmp	.L223
	.p2align 4,,10
	.p2align 3
.L232:
	cmp	rcx, r14
	jge	.L235
	movzx	eax, BYTE PTR [rdi+rcx]
	lea	rdx, 2[rbp]
	mov	QWORD PTR 88[rsp], rdx
	cmp	al, 117
	je	.L236
	cmp	al, 116
	ja	.L202
	cmp	al, 91
	jbe	.L237
	lea	edx, -92[rax]
	cmp	dl, 24
	ja	.L202
	lea	rcx, .L137[rip]
	movzx	edx, dl
	movsx	rdx, DWORD PTR [rcx+rdx*4]
	add	rdx, rcx
	jmp	rdx
	.section .rdata,"dr"
	.align 4
.L137:
	.long	.L135-.L137
	.long	.L202-.L137
	.long	.L202-.L137
	.long	.L202-.L137
	.long	.L202-.L137
	.long	.L202-.L137
	.long	.L156-.L137
	.long	.L202-.L137
	.long	.L202-.L137
	.long	.L202-.L137
	.long	.L140-.L137
	.long	.L202-.L137
	.long	.L202-.L137
	.long	.L202-.L137
	.long	.L202-.L137
	.long	.L202-.L137
	.long	.L202-.L137
	.long	.L202-.L137
	.long	.L139-.L137
	.long	.L202-.L137
	.long	.L202-.L137
	.long	.L202-.L137
	.long	.L138-.L137
	.long	.L202-.L137
	.long	.L136-.L137
	.text
	.p2align 4,,10
	.p2align 3
.L202:
	mov	rbx, QWORD PTR 496[rsp]
	movabs	rax, 2336936577129475669
	movabs	rdx, 7286937920998634611
	mov	QWORD PTR 136[rsp], 0
	mov	QWORD PTR 104[rsp], rax
	movabs	rax, 435677127539
	mov	r12, QWORD PTR 464[rsp]
	mov	QWORD PTR 112[rsp], rdx
	xor	edx, edx
	mov	QWORD PTR 120[rsp], rax
	mov	QWORD PTR 128[rsp], rdx
	mov	QWORD PTR 144[rsp], 0
	mov	QWORD PTR 152[rsp], 0
	mov	QWORD PTR 160[rsp], 0
	mov	QWORD PTR 168[rsp], 0
	mov	QWORD PTR 176[rsp], 0
	mov	QWORD PTR 184[rsp], 0
	mov	QWORD PTR 192[rsp], 0
	mov	QWORD PTR 200[rsp], 0
	mov	QWORD PTR 208[rsp], 0
	mov	QWORD PTR 216[rsp], 0
	mov	QWORD PTR 224[rsp], 0
	mov	QWORD PTR 96[rsp], 21
	mov	QWORD PTR [rbx], rbp
	mov	QWORD PTR 8[rbx], 3
	jmp	.L208
	.p2align 4,,10
	.p2align 3
.L157:
	mov	QWORD PTR 72[rsp], 191
	mov	QWORD PTR 64[rsp], 128
	mov	QWORD PTR 48[rsp], 1
	jmp	.L143
.L234:
	cmp	rax, 224
	je	.L158
	cmp	rax, 237
	mov	ecx, 191
	mov	eax, 159
	mov	QWORD PTR 64[rsp], 128
	mov	QWORD PTR 48[rsp], 2
	cmovne	rax, rcx
	mov	QWORD PTR 72[rsp], rax
	jmp	.L143
.L139:
	mov	eax, 10
	jmp	.L135
.L136:
	mov	eax, 9
	jmp	.L135
.L138:
	mov	eax, 13
	jmp	.L135
.L156:
	mov	eax, 8
	jmp	.L135
.L140:
	mov	eax, 12
	jmp	.L135
.L236:
	lea	rbx, 88[rsp]
	mov	rcx, r13
	mov	rdx, rbx
	call	f_niftyModule3_s_jsonStringQuadValue
	mov	r15, rax
	test	rax, rax
	js	.L238
	lea	rax, -55296[rax]
	cmp	rax, 1023
	ja	.L119
	mov	r10, QWORD PTR 88[rsp]
	test	r10, r10
	js	.L220
	cmp	r10, r14
	jge	.L220
	cmp	BYTE PTR [rdi+r10], 92
	jne	.L220
	lea	r8, 1[r10]
	mov	QWORD PTR 88[rsp], r8
	cmp	r8, r14
	jge	.L221
	cmp	BYTE PTR 1[rdi+r10], 117
	jne	.L221
	add	r10, 2
	mov	rdx, rbx
	mov	rcx, r13
	mov	QWORD PTR 88[rsp], r10
	call	f_niftyModule3_s_jsonStringQuadValue
	test	rax, rax
	js	.L218
	sub	rax, 56320
	cmp	rax, 1023
	ja	.L218
	lea	rdi, -55232[r15]
	lea	r14, 240[rsp]
	mov	rcx, rsi
	sal	rdi, 10
	mov	rdx, r14
	add	rdi, rax
	mov	rax, rdi
	sar	rax, 18
	add	rax, 240
	mov	BYTE PTR 240[rsp], al
	call	NS_ds_adds.constprop.0
	test	al, al
	je	.L212
	mov	rax, rdi
	mov	rdx, r14
	mov	rcx, rsi
	sar	rax, 12
	and	eax, 63
	sub	rax, -128
	mov	BYTE PTR 240[rsp], al
	call	NS_ds_adds.constprop.0
	test	al, al
	je	.L212
	mov	rax, rdi
	mov	rdx, r14
	mov	rcx, rsi
	sar	rax, 6
	and	eax, 63
	sub	rax, -128
	mov	BYTE PTR 240[rsp], al
	call	NS_ds_adds.constprop.0
	test	al, al
	je	.L212
	mov	rax, rdi
.L205:
	and	eax, 63
	mov	rdx, r14
	mov	rcx, rsi
	sub	rax, -128
	mov	BYTE PTR 240[rsp], al
	call	NS_ds_adds.constprop.0
	movabs	r9, 4611686018427387903
.L131:
	test	al, al
	jne	.L114
	jmp	.L212
	.p2align 4,,10
	.p2align 3
.L228:
	movabs	rax, 7956010554822520405
	movabs	rdx, 8247343400582739041
	mov	QWORD PTR 120[rsp], 6778473
	mov	r12, QWORD PTR 464[rsp]
	mov	QWORD PTR 104[rsp], rax
	mov	rbx, QWORD PTR 496[rsp]
	mov	QWORD PTR 112[rsp], rdx
	mov	QWORD PTR 128[rsp], 0
	mov	QWORD PTR 136[rsp], 0
	mov	QWORD PTR 144[rsp], 0
	mov	QWORD PTR 152[rsp], 0
	mov	QWORD PTR 160[rsp], 0
	mov	QWORD PTR 168[rsp], 0
	mov	QWORD PTR 176[rsp], 0
	mov	QWORD PTR 184[rsp], 0
	mov	QWORD PTR 192[rsp], 0
	mov	QWORD PTR 200[rsp], 0
	mov	QWORD PTR 208[rsp], 0
	mov	QWORD PTR 216[rsp], 0
	mov	QWORD PTR 224[rsp], 0
	mov	QWORD PTR 96[rsp], 19
.L207:
	movdqa	xmm2, XMMWORD PTR 96[rsp]
	movdqa	xmm3, XMMWORD PTR 112[rsp]
	mov	QWORD PTR [rbx], rbp
	mov	QWORD PTR 8[rbx], 3
	movups	XMMWORD PTR 16[rbx], xmm2
	movups	XMMWORD PTR 32[rbx], xmm3
	jmp	.L215
.L203:
	mov	rbx, QWORD PTR 496[rsp]
	movabs	rax, 2334106421097295433
	movabs	rdx, 8026294386554197077
	mov	QWORD PTR 136[rsp], 0
	mov	QWORD PTR 104[rsp], rax
	movabs	rax, 7598805628272342126
	mov	r12, QWORD PTR 464[rsp]
	mov	QWORD PTR 112[rsp], rdx
	mov	edx, 28271
	mov	QWORD PTR 120[rsp], rax
	movdqa	xmm1, XMMWORD PTR 112[rsp]
	mov	QWORD PTR 128[rsp], rdx
	movdqa	xmm2, XMMWORD PTR 128[rsp]
	mov	QWORD PTR 144[rsp], 0
	mov	QWORD PTR 152[rsp], 0
	movdqa	xmm3, XMMWORD PTR 144[rsp]
	mov	QWORD PTR 96[rsp], 26
	movdqa	xmm0, XMMWORD PTR 96[rsp]
	mov	QWORD PTR 160[rsp], 0
	mov	QWORD PTR 168[rsp], 0
	mov	QWORD PTR 176[rsp], 0
	mov	QWORD PTR 184[rsp], 0
	mov	QWORD PTR 192[rsp], 0
	mov	QWORD PTR 200[rsp], 0
	mov	QWORD PTR 208[rsp], 0
	mov	QWORD PTR 216[rsp], 0
	mov	QWORD PTR 224[rsp], 0
	mov	QWORD PTR [rbx], rbp
	mov	QWORD PTR 8[rbx], 4
	movups	XMMWORD PTR 16[rbx], xmm0
	movups	XMMWORD PTR 32[rbx], xmm1
	movups	XMMWORD PTR 48[rbx], xmm2
	movups	XMMWORD PTR 64[rbx], xmm3
	jmp	.L213
.L158:
	mov	QWORD PTR 72[rsp], 191
	mov	QWORD PTR 64[rsp], 160
	mov	QWORD PTR 48[rsp], 2
	jmp	.L143
.L160:
	mov	QWORD PTR 72[rsp], 191
	mov	QWORD PTR 64[rsp], 144
	mov	QWORD PTR 48[rsp], 3
	jmp	.L143
.L119:
	lea	rax, -56320[r15]
	cmp	rax, 1023
	jbe	.L239
	cmp	r15, 65535
	jg	.L155
	mov	eax, r15d
	cmp	r15, 127
	jg	.L240
.L129:
	lea	rdx, 240[rsp]
	mov	rcx, rsi
	mov	BYTE PTR 240[rsp], al
	call	NS_ds_adds.constprop.0
	movabs	r9, 4611686018427387903
	jmp	.L131
.L231:
	mov	r12, QWORD PTR 464[rsp]
	mov	QWORD PTR [r12], rcx
	mov	BYTE PTR 8[r12], 1
	jmp	.L94
.L155:
	xor	eax, eax
	jmp	.L129
.L233:
	movabs	rax, 7309449274987998805
	movabs	rdx, 8030609103219007588
	mov	QWORD PTR 136[rsp], 0
	mov	r12, QWORD PTR 464[rsp]
	mov	QWORD PTR 104[rsp], rax
	movabs	rax, 111550927085676
	mov	rbx, QWORD PTR 496[rsp]
	mov	QWORD PTR 112[rsp], rdx
	xor	edx, edx
	mov	QWORD PTR 120[rsp], rax
	mov	QWORD PTR 128[rsp], rdx
	mov	QWORD PTR 144[rsp], 0
	mov	QWORD PTR 152[rsp], 0
	mov	QWORD PTR 160[rsp], 0
	mov	QWORD PTR 168[rsp], 0
	mov	QWORD PTR 176[rsp], 0
	mov	QWORD PTR 184[rsp], 0
	mov	QWORD PTR 192[rsp], 0
	mov	QWORD PTR 200[rsp], 0
	mov	QWORD PTR 208[rsp], 0
	mov	QWORD PTR 216[rsp], 0
	mov	QWORD PTR 224[rsp], 0
	mov	QWORD PTR 96[rsp], 22
	jmp	.L207
.L240:
	cmp	r15, 2047
	jg	.L241
	mov	rax, r15
	lea	r14, 240[rsp]
	sar	rax, 6
	add	rax, 192
	mov	BYTE PTR 240[rsp], al
.L225:
	mov	rdx, r14
	mov	rcx, rsi
	call	NS_ds_adds.constprop.0
	test	al, al
	je	.L212
	mov	rax, r15
	jmp	.L205
.L241:
	mov	rax, r15
	lea	r14, 240[rsp]
	mov	rcx, rsi
	sar	rax, 12
	mov	rdx, r14
	add	rax, 224
	mov	BYTE PTR 240[rsp], al
	call	NS_ds_adds.constprop.0
	test	al, al
	je	.L212
	mov	rax, r15
	sar	rax, 6
	and	eax, 63
	sub	rax, -128
	mov	BYTE PTR 240[rsp], al
	jmp	.L225
.L235:
	mov	rbx, QWORD PTR 496[rsp]
	movabs	rax, 7308339910638005833
	movabs	rdx, 8097862952257873268
	mov	QWORD PTR 120[rsp], 101
	mov	QWORD PTR 104[rsp], rax
	mov	r12, QWORD PTR 464[rsp]
	mov	QWORD PTR 112[rsp], rdx
	mov	QWORD PTR 128[rsp], 0
	mov	QWORD PTR 136[rsp], 0
	mov	QWORD PTR 144[rsp], 0
	mov	QWORD PTR 152[rsp], 0
	mov	QWORD PTR 160[rsp], 0
	mov	QWORD PTR 168[rsp], 0
	mov	QWORD PTR 176[rsp], 0
	mov	QWORD PTR 184[rsp], 0
	mov	QWORD PTR 192[rsp], 0
	mov	QWORD PTR 200[rsp], 0
	mov	QWORD PTR 208[rsp], 0
	mov	QWORD PTR 216[rsp], 0
	mov	QWORD PTR 224[rsp], 0
	mov	QWORD PTR 96[rsp], 17
	mov	QWORD PTR [rbx], rcx
	jmp	.L223
.L218:
	movabs	rax, 2334106421097295433
	lea	rdi, 136[rsp]
	movabs	rdx, 8246783004995186540
	mov	ecx, 24
	mov	QWORD PTR 104[rsp], rax
	mov	r12, QWORD PTR 464[rsp]
	movabs	rax, 435744237423
	mov	QWORD PTR 112[rsp], rdx
	xor	edx, edx
	mov	rbx, QWORD PTR 496[rsp]
	mov	QWORD PTR 120[rsp], rax
	xor	eax, eax
	mov	QWORD PTR 128[rsp], rdx
	rep stosd
	mov	QWORD PTR 96[rsp], 21
.L219:
	lea	rsi, 96[rsp]
	mov	ecx, 34
	mov	rax, QWORD PTR 88[rsp]
	lea	rdi, 240[rsp]
	rep movsd
	mov	QWORD PTR [rbx], rax
.L211:
	lea	rdi, 16[rbx]
	mov	ecx, 34
	mov	QWORD PTR 8[rbx], 4
	lea	rsi, 240[rsp]
	rep movsd
	mov	QWORD PTR [r12], 0
	mov	BYTE PTR 8[r12], 0
	jmp	.L94
.L145:
	movabs	rax, 2334106421097295433
	lea	rdi, 136[rsp]
	movabs	rdx, 7308251720965313621
	mov	ecx, 24
	mov	QWORD PTR 104[rsp], rax
	mov	r12, QWORD PTR 464[rsp]
	movabs	rax, 8746589054913045601
	mov	QWORD PTR 112[rsp], rdx
	mov	edx, 25972
	mov	rbx, QWORD PTR 496[rsp]
	mov	QWORD PTR 120[rsp], rax
	xor	eax, eax
	mov	QWORD PTR 128[rsp], rdx
	rep stosd
	mov	QWORD PTR 96[rsp], 26
.L209:
	lea	rdi, 240[rsp]
	lea	rsi, 96[rsp]
	mov	ecx, 34
	mov	QWORD PTR [rbx], rbp
	rep movsd
	jmp	.L211
.L238:
	movabs	rax, 7234316346693023813
	lea	rdi, 136[rsp]
	movabs	rdx, 7307126071377225248
	mov	ecx, 24
	mov	QWORD PTR 104[rsp], rax
	mov	r12, QWORD PTR 464[rsp]
	movabs	rax, 8319390304530866296
	mov	QWORD PTR 112[rsp], rdx
	xor	edx, edx
	mov	rbx, QWORD PTR 496[rsp]
	mov	QWORD PTR 120[rsp], rax
	xor	eax, eax
	mov	QWORD PTR 128[rsp], rdx
	rep stosd
	mov	QWORD PTR 96[rsp], 24
	jmp	.L219
.L221:
	movabs	rax, 2334956331002456397
	mov	ecx, 24
	lea	rsi, 96[rsp]
	movabs	rdx, 8246783004995186540
	mov	QWORD PTR 104[rsp], rax
	lea	rdi, 136[rsp]
	movabs	rax, 435744237423
	mov	rbx, QWORD PTR 496[rsp]
	mov	QWORD PTR 112[rsp], rdx
	xor	edx, edx
	mov	r12, QWORD PTR 464[rsp]
	mov	QWORD PTR 120[rsp], rax
	xor	eax, eax
	mov	QWORD PTR 128[rsp], rdx
	rep stosd
	mov	QWORD PTR [rbx], r8
	lea	rdi, 240[rsp]
	mov	ecx, 34
	mov	QWORD PTR 96[rsp], 21
	rep movsd
	jmp	.L211
.L220:
	movabs	rax, 2334956331002456397
	mov	ecx, 24
	lea	rsi, 96[rsp]
	movabs	rdx, 8246783004995186540
	mov	QWORD PTR 104[rsp], rax
	lea	rdi, 136[rsp]
	movabs	rax, 435744237423
	mov	rbx, QWORD PTR 496[rsp]
	mov	QWORD PTR 112[rsp], rdx
	xor	edx, edx
	mov	r12, QWORD PTR 464[rsp]
	mov	QWORD PTR 120[rsp], rax
	xor	eax, eax
	mov	QWORD PTR 128[rsp], rdx
	rep stosd
	mov	QWORD PTR [rbx], r10
	lea	rdi, 240[rsp]
	mov	ecx, 34
	mov	QWORD PTR 96[rsp], 21
	rep movsd
	jmp	.L211
.L239:
	movabs	rax, 7234314173372460629
	lea	rdi, 136[rsp]
	movabs	rdx, 8247624875878870048
	mov	ecx, 24
	mov	QWORD PTR 104[rsp], rax
	mov	r12, QWORD PTR 464[rsp]
	movabs	rax, 111550524780402
	mov	QWORD PTR 112[rsp], rdx
	xor	edx, edx
	mov	rbx, QWORD PTR 496[rsp]
	mov	QWORD PTR 120[rsp], rax
	xor	eax, eax
	mov	QWORD PTR 128[rsp], rdx
	rep stosd
	mov	QWORD PTR 96[rsp], 22
	jmp	.L209
	.seh_endproc
	.p2align 4
	.globl	jsonDocumentDrop
	.def	jsonDocumentDrop;	.scl	2;	.type	32;	.endef
	.seh_proc	jsonDocumentDrop
jsonDocumentDrop:
	push	r12
	.seh_pushreg	r12
	push	rbx
	.seh_pushreg	rbx
	sub	rsp, 40
	.seh_stackalloc	40
	.seh_endprologue
	mov	r12, QWORD PTR 24[rcx]
	mov	rbx, rcx
	mov	rcx, QWORD PTR [rcx]
	call	free
	mov	rcx, r12
	call	free
	mov	QWORD PTR [rbx], 0
	mov	QWORD PTR 8[rbx], 0
	mov	QWORD PTR 16[rbx], 0
	mov	QWORD PTR 24[rbx], 0
	mov	QWORD PTR 32[rbx], 0
	mov	QWORD PTR 40[rbx], 0
	add	rsp, 40
	pop	rbx
	pop	r12
	ret
	.seh_endproc
	.section .rdata,"dr"
.LC0:
	.ascii "Null input\0"
.LC1:
	.ascii "Input length exceeds int64\0"
	.text
	.p2align 4
	.globl	jsonDocumentParse
	.def	jsonDocumentParse;	.scl	2;	.type	32;	.endef
	.seh_proc	jsonDocumentParse
jsonDocumentParse:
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
	sub	rsp, 712
	.seh_stackalloc	712
	movaps	XMMWORD PTR 672[rsp], xmm6
	.seh_savexmm	xmm6, 672
	movaps	XMMWORD PTR 688[rsp], xmm7
	.seh_savexmm	xmm7, 688
	.seh_endprologue
	mov	r13, QWORD PTR 24[r8]
	mov	r12, rcx
	mov	rcx, QWORD PTR [r8]
	mov	rbx, r8
	mov	rsi, rdx
	mov	r15, r9
	call	free
	mov	rcx, r13
	call	free
	test	r12, r12
	mov	QWORD PTR [rbx], 0
	sete	al
	test	rsi, rsi
	mov	QWORD PTR 8[rbx], 0
	setne	dl
	mov	QWORD PTR 16[rbx], 0
	mov	QWORD PTR 24[rbx], 0
	and	eax, edx
	mov	QWORD PTR 32[rbx], 0
	mov	QWORD PTR 40[rbx], 0
	test	r15, r15
	je	.L244
	mov	QWORD PTR [r15], 0
	mov	QWORD PTR 8[r15], 0
	test	al, al
	jne	.L482
	movq	xmm0, rsi
	punpcklqdq	xmm0, xmm0
	test	rsi, rsi
	js	.L483
.L363:
	mov	QWORD PTR 112[rsp], r12
	mov	QWORD PTR 160[rsp], 0
	mov	QWORD PTR 168[rsp], 0
	mov	QWORD PTR 176[rsp], 0
	mov	QWORD PTR 184[rsp], 0
	mov	QWORD PTR 192[rsp], 0
	mov	QWORD PTR 200[rsp], 0
	mov	QWORD PTR 512[rsp], 0
	mov	QWORD PTR 520[rsp], 0
	mov	QWORD PTR 528[rsp], 0
	mov	QWORD PTR 208[rsp], -1
	mov	QWORD PTR 536[rsp], 0
	mov	QWORD PTR 544[rsp], 0
	mov	QWORD PTR 552[rsp], 0
	mov	QWORD PTR 560[rsp], 0
	mov	QWORD PTR 568[rsp], 0
	mov	QWORD PTR 576[rsp], 0
	mov	QWORD PTR 584[rsp], 0
	mov	QWORD PTR 592[rsp], 0
	mov	QWORD PTR 600[rsp], 0
	mov	QWORD PTR 608[rsp], 0
	mov	QWORD PTR 616[rsp], 0
	mov	QWORD PTR 624[rsp], 0
	mov	QWORD PTR 632[rsp], 0
	mov	QWORD PTR 640[rsp], 0
	mov	QWORD PTR 648[rsp], 0
	mov	QWORD PTR 656[rsp], 0
	movaps	XMMWORD PTR 96[rsp], xmm0
	test	rsi, rsi
	je	.L248
	mov	eax, 59
	mov	edi, 8
	mov	ecx, 32
	mov	r8d, 8
	cmp	rsi, 8
	jle	.L250
.L249:
	add	rdi, rdi
	cmp	rdi, rsi
	jge	.L484
	sub	eax, 1
	jne	.L249
	lea	rcx, 24[rsi]
	mov	r8, rsi
	mov	rdi, rsi
.L250:
	mov	QWORD PTR 56[rsp], r8
	call	malloc
	mov	rcx, rax
	test	rax, rax
	je	.L252
	mov	r8, QWORD PTR 56[rsp]
	xor	edx, edx
	xor	ebp, ebp
	call	memset
	mov	r8, rsi
	mov	rdx, r12
	mov	QWORD PTR 192[rsp], rdi
	mov	rcx, rax
	mov	QWORD PTR 200[rsp], rax
	call	memcpy
	xor	r11d, r11d
	xor	r10d, r10d
	mov	rdx, rsi
	mov	QWORD PTR 184[rsp], rsi
	mov	QWORD PTR 792[rsp], rsi
	mov	rsi, r10
	mov	QWORD PTR 808[rsp], r15
	mov	r15, r11
	mov	QWORD PTR 128[rsp], 0
	mov	QWORD PTR 136[rsp], 0
	mov	QWORD PTR 144[rsp], 0
	mov	BYTE PTR 56[rsp], 0
	mov	QWORD PTR 800[rsp], rbx
	jmp	.L253
	.p2align 4,,10
	.p2align 3
.L487:
	lea	r9, -1[rbx]
	mov	r13, r9
	sal	r13, 5
	add	r13, r15
	mov	r8, QWORD PTR 8[r13]
	cmp	rcx, 93
	je	.L485
	cmp	rcx, 125
	je	.L486
	cmp	r8, 2
	je	.L380
	cmp	r8, 7
	jne	.L266
.L380:
	cmp	rcx, 44
	jne	.L462
	xor	eax, eax
	cmp	r8, 2
	setne	al
	add	rbp, 1
	lea	rax, 1[rax+rax*2]
	mov	QWORD PTR 8[r13], rax
	.p2align 4,,10
	.p2align 3
.L257:
	add	rsi, 1
	cmp	rsi, QWORD PTR 792[rsp]
	jge	.L255
	test	rbp, rbp
	js	.L255
	mov	rdx, QWORD PTR 96[rsp]
	cmp	rdx, rbp
	jle	.L255
	mov	r12, QWORD PTR 112[rsp]
.L253:
	movzx	ecx, BYTE PTR [r12+rbp]
	mov	rax, rcx
	cmp	cl, 32
	ja	.L256
	movabs	r8, 4294977024
	bt	r8, rcx
	jc	.L468
.L256:
	mov	rbx, QWORD PTR 128[rsp]
	test	rbx, rbx
	jg	.L487
	cmp	BYTE PTR 56[rsp], 0
	jne	.L488
	cmp	al, 91
	je	.L374
	ja	.L355
	cmp	al, 45
	je	.L375
	ja	.L356
	mov	rdi, -1
.L467:
	cmp	al, 34
	jne	.L350
	lea	rax, 512[rsp]
	mov	r8, rbp
	lea	rcx, 80[rsp]
	mov	r12, QWORD PTR 184[rsp]
	mov	QWORD PTR 32[rsp], rax
	lea	rdx, 96[rsp]
	lea	r9, 184[rsp]
	call	f_niftyModule3_s_jsonStringScanBody
	cmp	BYTE PTR 88[rsp], 0
	mov	rbp, QWORD PTR 80[rsp]
	jne	.L278
	mov	r11, r15
	mov	r15, QWORD PTR 808[rsp]
	test	r12, r12
	js	.L473
	cmp	r12, QWORD PTR 192[rsp]
	jg	.L473
	mov	QWORD PTR 184[rsp], r12
	.p2align 4,,10
	.p2align 3
.L473:
	mov	rcx, r11
	call	free
.L472:
	mov	r12, QWORD PTR 160[rsp]
.L265:
	test	r12, r12
	jle	.L254
.L310:
	lea	r8, 0[0+r12*8]
	mov	rcx, QWORD PTR 176[rsp]
	xor	edx, edx
	sub	r8, r12
	sal	r8, 3
	call	memset
.L254:
	mov	r8, QWORD PTR 184[rsp]
	mov	QWORD PTR 160[rsp], 0
	test	r8, r8
	jle	.L336
	mov	rcx, QWORD PTR 200[rsp]
	xor	edx, edx
	call	memset
.L336:
	cmp	QWORD PTR 520[rsp], 0
	mov	QWORD PTR 184[rsp], 0
	mov	QWORD PTR 208[rsp], -1
	jne	.L337
	movabs	rax, 2334106421097295433
	movabs	rdx, 8101528367159792458
	mov	QWORD PTR 392[rsp], 29813
	mov	r11, QWORD PTR 392[rsp]
	mov	QWORD PTR 376[rsp], rax
	mov	rdi, QWORD PTR 376[rsp]
	mov	QWORD PTR 384[rsp], rdx
	mov	r10, QWORD PTR 384[rsp]
	mov	QWORD PTR 400[rsp], 0
	mov	r8, QWORD PTR 400[rsp]
	mov	QWORD PTR 408[rsp], 0
	mov	r9, QWORD PTR 408[rsp]
	mov	QWORD PTR 416[rsp], 0
	mov	rcx, QWORD PTR 416[rsp]
	mov	QWORD PTR 424[rsp], 0
	mov	rbx, QWORD PTR 424[rsp]
	mov	QWORD PTR 368[rsp], 18
	mov	rsi, QWORD PTR 368[rsp]
	mov	QWORD PTR 432[rsp], 0
	mov	QWORD PTR 440[rsp], 0
	mov	QWORD PTR 448[rsp], 0
	mov	QWORD PTR 456[rsp], 0
	mov	QWORD PTR 464[rsp], 0
	mov	QWORD PTR 472[rsp], 0
	mov	QWORD PTR 480[rsp], 0
	mov	QWORD PTR 488[rsp], 0
	mov	QWORD PTR 496[rsp], 0
	mov	QWORD PTR 224[rsp], rsi
	mov	QWORD PTR 232[rsp], rdi
	mov	QWORD PTR 240[rsp], r10
	mov	QWORD PTR 248[rsp], r11
	mov	QWORD PTR 256[rsp], r8
	mov	QWORD PTR 264[rsp], r9
	mov	QWORD PTR 272[rsp], rcx
	mov	QWORD PTR 280[rsp], rbx
	mov	rax, QWORD PTR 432[rsp]
	mov	rdx, QWORD PTR 440[rsp]
	mov	r12, QWORD PTR 448[rsp]
	mov	QWORD PTR 528[rsp], rsi
	mov	r13, QWORD PTR 456[rsp]
	mov	rbp, QWORD PTR 496[rsp]
	mov	QWORD PTR 288[rsp], rax
	movdqa	xmm0, XMMWORD PTR .LC2[rip]
	mov	QWORD PTR 296[rsp], rdx
	movdqa	xmm4, XMMWORD PTR 464[rsp]
	mov	QWORD PTR 304[rsp], r12
	movdqa	xmm2, XMMWORD PTR 480[rsp]
	mov	QWORD PTR 312[rsp], r13
	mov	QWORD PTR 352[rsp], rbp
	mov	QWORD PTR 536[rsp], rdi
	mov	QWORD PTR 544[rsp], r10
	mov	QWORD PTR 552[rsp], r11
	mov	QWORD PTR 560[rsp], r8
	mov	QWORD PTR 568[rsp], r9
	mov	QWORD PTR 576[rsp], rcx
	mov	QWORD PTR 584[rsp], rbx
	mov	QWORD PTR 592[rsp], rax
	mov	QWORD PTR 600[rsp], rdx
	mov	QWORD PTR 608[rsp], r12
	mov	QWORD PTR 616[rsp], r13
	mov	QWORD PTR 656[rsp], rbp
	movaps	XMMWORD PTR 320[rsp], xmm4
	movaps	XMMWORD PTR 336[rsp], xmm2
	movaps	XMMWORD PTR 512[rsp], xmm0
	movaps	XMMWORD PTR 624[rsp], xmm4
	movaps	XMMWORD PTR 640[rsp], xmm2
.L337:
	mov	rcx, QWORD PTR 176[rsp]
	call	free
	mov	rcx, QWORD PTR 200[rsp]
	call	free
	mov	QWORD PTR 160[rsp], 0
	mov	QWORD PTR 168[rsp], 0
	mov	QWORD PTR 176[rsp], 0
	mov	QWORD PTR 184[rsp], 0
	mov	QWORD PTR 192[rsp], 0
	mov	QWORD PTR 200[rsp], 0
	mov	QWORD PTR 208[rsp], 0
	test	r15, r15
	je	.L478
	mov	rbx, QWORD PTR 528[rsp]
	mov	eax, 128
	lea	rcx, __emutls_v.message.0[rip]
	lea	rsi, 536[rsp]
	cmp	rbx, rax
	cmova	rbx, rax
	call	__emutls_get_address
	cmp	ebx, 8
	jnb	.L339
	test	bl, 4
	jne	.L489
	test	ebx, ebx
	je	.L340
	movzx	edx, BYTE PTR 536[rsp]
	mov	BYTE PTR [rax], dl
	test	bl, 2
	jne	.L490
.L340:
	mov	rdx, QWORD PTR 512[rsp]
	mov	BYTE PTR [rax+rbx], 0
	mov	QWORD PTR [r15], rdx
	jmp	.L477
	.p2align 4,,10
	.p2align 3
.L483:
	test	r12, r12
	lea	rax, .LC0[rip]
	lea	rdx, .LC1[rip]
	cmovne	rax, rdx
.L477:
	mov	QWORD PTR 8[r15], rax
.L478:
	mov	BYTE PTR 56[rsp], 0
.L243:
	movzx	eax, BYTE PTR 56[rsp]
	movaps	xmm6, XMMWORD PTR 672[rsp]
	movaps	xmm7, XMMWORD PTR 688[rsp]
	add	rsp, 712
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
.L244:
	test	al, al
	jne	.L478
	movq	xmm0, rsi
	punpcklqdq	xmm0, xmm0
	test	rsi, rsi
	jns	.L363
	jmp	.L478
	.p2align 4,,10
	.p2align 3
.L482:
	lea	rax, .LC0[rip]
	jmp	.L477
	.p2align 4,,10
	.p2align 3
.L485:
	test	r8, -3
	jne	.L261
.L260:
	mov	rdx, QWORD PTR 0[r13]
	mov	r12, QWORD PTR 160[rsp]
	test	rdx, rdx
	js	.L263
	cmp	rdx, r12
	jge	.L263
	lea	rax, 0[0+rdx*8]
	mov	QWORD PTR 128[rsp], r9
	sub	rax, rdx
	mov	rdx, QWORD PTR 176[rsp]
	lea	rax, [rdx+rax*8]
	mov	QWORD PTR 48[rax], r12
.L468:
	add	rbp, 1
	jmp	.L257
	.p2align 4,,10
	.p2align 3
.L356:
	lea	r8d, -48[rax]
	mov	rdi, -1
	cmp	r8b, 9
	ja	.L377
.L351:
	mov	r8, rbp
.L280:
	cmp	al, 48
	je	.L491
	movzx	ecx, al
	lea	r9, -49[rcx]
	cmp	r9, 8
	jbe	.L288
	jmp	.L285
	.p2align 4,,10
	.p2align 3
.L492:
	add	r8, 1
	cmp	r8, rdx
	jge	.L287
	movzx	ecx, BYTE PTR [r12+r8]
	mov	rax, rcx
.L288:
	sub	rcx, 48
	cmp	rcx, 9
	jbe	.L492
	cmp	r8, rdx
	jge	.L283
.L284:
	cmp	al, 46
	je	.L493
.L289:
	mov	ecx, eax
	and	ecx, -33
	cmp	cl, 69
	jne	.L368
	lea	r9, 1[r8]
	cmp	r9, rdx
	jl	.L494
.L294:
	movabs	rdi, 7308339910638005833
	mov	ecx, 24
	xor	eax, eax
	mov	r11, r15
	mov	QWORD PTR 376[rsp], rdi
	lea	rsi, 368[rsp]
	movabs	rbp, 2327885276541642100
	movabs	rdi, 125779768604014
	mov	QWORD PTR 384[rsp], rbp
	xor	ebp, ebp
	mov	r15, QWORD PTR 808[rsp]
	mov	QWORD PTR 392[rsp], rdi
	lea	rdi, 408[rsp]
	mov	QWORD PTR 400[rsp], rbp
	rep stosd
	lea	rdi, 224[rsp]
	mov	ecx, 34
	mov	QWORD PTR 368[rsp], 22
	mov	QWORD PTR 512[rsp], rdx
	rep movsd
.L465:
	lea	rdi, 528[rsp]
	lea	rsi, 224[rsp]
	mov	ecx, 34
	mov	QWORD PTR 520[rsp], 2
	rep movsd
	jmp	.L473
	.p2align 4,,10
	.p2align 3
.L355:
	cmp	al, 116
	jne	.L495
	mov	rdi, -1
.L352:
	mov	rax, rdx
	sub	rax, rbp
	cmp	rax, 3
	jle	.L457
	lea	rax, 1[rbp]
	cmp	rax, rdx
	jge	.L457
	cmp	BYTE PTR 1[r12+rbp], 114
	jne	.L457
	lea	rax, 2[rbp]
	cmp	rax, rdx
	jge	.L457
	cmp	BYTE PTR 2[r12+rbp], 117
	jne	.L457
	lea	rax, 3[rbp]
	cmp	rax, rdx
	jge	.L457
	cmp	BYTE PTR 3[r12+rbp], 101
	jne	.L457
	add	rbp, 4
	mov	r11d, 1
	mov	r14d, 1
	jmp	.L301
.L503:
	cmp	rcx, 110
	jne	.L457
	mov	rax, rdx
	sub	rax, rbp
	cmp	rax, 3
	jle	.L457
	lea	rax, 1[rbp]
	cmp	rax, rdx
	jl	.L496
	.p2align 4,,10
	.p2align 3
.L457:
	movabs	rax, 7234316346693023813
	mov	r11, r15
	movabs	rdx, 7022836189641263648
	mov	QWORD PTR 392[rsp], 6649196
	mov	QWORD PTR 376[rsp], rax
	mov	r9, QWORD PTR 392[rsp]
	mov	QWORD PTR 384[rsp], rdx
	mov	r8, QWORD PTR 384[rsp]
	mov	QWORD PTR 400[rsp], 0
	mov	rcx, QWORD PTR 400[rsp]
	mov	QWORD PTR 408[rsp], 0
	mov	rbx, QWORD PTR 408[rsp]
	mov	QWORD PTR 416[rsp], 0
	mov	rax, QWORD PTR 416[rsp]
	mov	QWORD PTR 424[rsp], 0
	mov	rdx, QWORD PTR 424[rsp]
	mov	QWORD PTR 368[rsp], 19
	movdqa	xmm6, XMMWORD PTR 368[rsp]
	mov	QWORD PTR 432[rsp], 0
	mov	r15, QWORD PTR 808[rsp]
	mov	QWORD PTR 440[rsp], 0
	mov	QWORD PTR 448[rsp], 0
	mov	QWORD PTR 456[rsp], 0
	mov	QWORD PTR 464[rsp], 0
	mov	QWORD PTR 472[rsp], 0
	mov	QWORD PTR 480[rsp], 0
	mov	QWORD PTR 488[rsp], 0
	mov	QWORD PTR 496[rsp], 0
	mov	QWORD PTR 240[rsp], r8
	mov	QWORD PTR 248[rsp], r9
	mov	QWORD PTR 256[rsp], rcx
	mov	QWORD PTR 264[rsp], rbx
	mov	QWORD PTR 272[rsp], rax
	mov	QWORD PTR 280[rsp], rdx
	movaps	XMMWORD PTR 224[rsp], xmm6
	mov	rsi, QWORD PTR 432[rsp]
	mov	rdi, QWORD PTR 440[rsp]
	mov	r12, QWORD PTR 496[rsp]
	movdqa	xmm4, XMMWORD PTR 448[rsp]
	mov	QWORD PTR 512[rsp], rbp
	movdqa	xmm0, XMMWORD PTR 464[rsp]
	mov	QWORD PTR 288[rsp], rsi
	movdqa	xmm2, XMMWORD PTR 480[rsp]
	mov	QWORD PTR 296[rsp], rdi
	mov	QWORD PTR 352[rsp], r12
	mov	QWORD PTR 520[rsp], 3
	movaps	XMMWORD PTR 304[rsp], xmm4
	movaps	XMMWORD PTR 320[rsp], xmm0
	movaps	XMMWORD PTR 336[rsp], xmm2
.L474:
	mov	QWORD PTR 560[rsp], rcx
	mov	rcx, r11
	mov	QWORD PTR 656[rsp], r12
	mov	QWORD PTR 544[rsp], r8
	mov	QWORD PTR 552[rsp], r9
	mov	QWORD PTR 568[rsp], rbx
	mov	QWORD PTR 576[rsp], rax
	mov	QWORD PTR 584[rsp], rdx
	mov	QWORD PTR 592[rsp], rsi
	mov	QWORD PTR 600[rsp], rdi
	movaps	XMMWORD PTR 528[rsp], xmm6
	movaps	XMMWORD PTR 608[rsp], xmm4
	movaps	XMMWORD PTR 624[rsp], xmm0
	movaps	XMMWORD PTR 640[rsp], xmm2
	call	free
	mov	r12, QWORD PTR 160[rsp]
	jmp	.L265
	.p2align 4,,10
	.p2align 3
.L495:
	cmp	al, 123
	jne	.L377
	mov	rdi, -1
.L476:
	mov	r14d, 5
.L354:
	add	rbp, 1
	xor	edx, edx
	xor	r12d, r12d
	xor	r11d, r11d
	mov	r10d, 1
.L343:
	movq	xmm6, r12
	movq	xmm1, rdx
	mov	r12, QWORD PTR 160[rsp]
	movabs	rax, 9223372036854775807
	punpcklqdq	xmm6, xmm1
	cmp	r12, rax
	je	.L497
	lea	r13, 1[r12]
	test	rbx, rbx
	jle	.L311
	lea	rax, -1[rbx]
	sal	rax, 5
	add	rax, r15
	cmp	rdi, 1
	jbe	.L498
	mov	QWORD PTR 8[rax], 7
	movdqu	xmm7, XMMWORD PTR 16[rax]
.L313:
	test	r13, r13
	js	.L459
.L504:
	mov	rdi, QWORD PTR 168[rsp]
	cmp	r13, rdi
	jle	.L315
	movabs	rax, 329406144173384849
	cmp	r13, rax
	ja	.L459
	test	rdi, rdi
	jle	.L499
	.p2align 4,,10
	.p2align 3
.L318:
	add	rdi, rdi
	cmp	r13, rdi
	jg	.L318
	movabs	rax, 329406144173384849
	cmp	rdi, rax
	jle	.L319
	lea	rax, 0[0+r13*8]
	mov	rdi, r13
	sub	rax, r13
	lea	rdx, 24[0+rax*8]
.L320:
	mov	rcx, QWORD PTR 176[rsp]
	mov	BYTE PTR 78[rsp], r10b
	mov	BYTE PTR 64[rsp], r11b
	call	realloc
	movzx	r11d, BYTE PTR 64[rsp]
	movzx	r10d, BYTE PTR 78[rsp]
	test	rax, rax
	mov	r9, rax
	je	.L500
	mov	rdx, QWORD PTR 168[rsp]
	mov	rax, rdi
	mov	BYTE PTR 79[rsp], r10b
	mov	BYTE PTR 78[rsp], r11b
	sub	rax, rdx
	mov	QWORD PTR 64[rsp], r9
	lea	r8, 0[0+rax*8]
	sub	r8, rax
	lea	rax, 0[0+rdx*8]
	sub	rax, rdx
	sal	r8, 3
	xor	edx, edx
	lea	rcx, [r9+rax*8]
	call	memset
	mov	r9, QWORD PTR 64[rsp]
	mov	rdx, QWORD PTR 160[rsp]
	mov	QWORD PTR 168[rsp], rdi
	movzx	r11d, BYTE PTR 78[rsp]
	movzx	r10d, BYTE PTR 79[rsp]
	mov	QWORD PTR 176[rsp], r9
	lea	rax, 1[rdx]
	jmp	.L322
	.p2align 4,,10
	.p2align 3
.L486:
	mov	r11, r8
	and	r11, -5
	cmp	r11, 3
	je	.L260
.L261:
	cmp	r8, 7
	je	.L462
	cmp	r8, 2
	je	.L462
.L266:
	lea	r9, -3[r8]
	mov	rdi, r8
	cmp	r9, 1
	jbe	.L501
	cmp	r8, 5
	je	.L502
	cmp	al, 91
	je	.L345
	ja	.L346
	cmp	al, 45
	je	.L347
	jbe	.L467
	lea	r8d, -48[rax]
	cmp	r8b, 9
	jbe	.L351
	.p2align 4,,10
	.p2align 3
.L350:
	cmp	rcx, 102
	jne	.L503
	mov	rax, rdx
	sub	rax, rbp
	cmp	rax, 4
	jle	.L457
	lea	rax, 1[rbp]
	cmp	rax, rdx
	jge	.L457
	cmp	BYTE PTR 1[r12+rbp], 97
	jne	.L457
	lea	rax, 2[rbp]
	cmp	rax, rdx
	jge	.L457
	cmp	BYTE PTR 2[r12+rbp], 108
	jne	.L457
	lea	rax, 3[rbp]
	cmp	rax, rdx
	jge	.L457
	cmp	BYTE PTR 3[r12+rbp], 115
	jne	.L457
	lea	rax, 4[rbp]
	cmp	rax, rdx
	jge	.L457
	cmp	BYTE PTR 4[r12+rbp], 101
	jne	.L457
	add	rbp, 5
	mov	r14d, 1
	jmp	.L306
	.p2align 4,,10
	.p2align 3
.L346:
	cmp	al, 116
	je	.L352
	cmp	al, 123
	jne	.L350
	cmp	rbx, 511
	jle	.L476
.L361:
	movabs	rax, 8315173372041319242
	mov	r11, r15
	movabs	rdx, 8098989595232725364
	mov	QWORD PTR 408[rsp], 0
	mov	QWORD PTR 376[rsp], rax
	movabs	rax, 7306355339222345844
	mov	rbx, QWORD PTR 408[rsp]
	mov	QWORD PTR 384[rsp], rdx
	mov	edx, 6579556
	mov	r8, QWORD PTR 384[rsp]
	mov	QWORD PTR 392[rsp], rax
	mov	r9, QWORD PTR 392[rsp]
	mov	QWORD PTR 400[rsp], rdx
	mov	rcx, QWORD PTR 400[rsp]
	mov	QWORD PTR 416[rsp], 0
	mov	rax, QWORD PTR 416[rsp]
	mov	QWORD PTR 424[rsp], 0
	mov	rdx, QWORD PTR 424[rsp]
	mov	QWORD PTR 368[rsp], 27
	movdqa	xmm6, XMMWORD PTR 368[rsp]
	mov	QWORD PTR 432[rsp], 0
	mov	r15, QWORD PTR 808[rsp]
	mov	QWORD PTR 440[rsp], 0
	mov	QWORD PTR 448[rsp], 0
	mov	QWORD PTR 456[rsp], 0
	mov	QWORD PTR 464[rsp], 0
	mov	QWORD PTR 472[rsp], 0
	mov	QWORD PTR 480[rsp], 0
	mov	QWORD PTR 488[rsp], 0
	mov	QWORD PTR 496[rsp], 0
	mov	QWORD PTR 240[rsp], r8
	mov	QWORD PTR 248[rsp], r9
	mov	QWORD PTR 256[rsp], rcx
	mov	QWORD PTR 264[rsp], rbx
	mov	QWORD PTR 272[rsp], rax
	mov	QWORD PTR 280[rsp], rdx
	movaps	XMMWORD PTR 224[rsp], xmm6
	mov	rsi, QWORD PTR 432[rsp]
	mov	rdi, QWORD PTR 440[rsp]
	mov	r12, QWORD PTR 496[rsp]
	mov	QWORD PTR 512[rsp], rbp
	movdqa	xmm4, XMMWORD PTR 448[rsp]
	mov	QWORD PTR 288[rsp], rsi
	movdqa	xmm0, XMMWORD PTR 464[rsp]
	mov	QWORD PTR 296[rsp], rdi
	movdqa	xmm2, XMMWORD PTR 480[rsp]
	mov	QWORD PTR 352[rsp], r12
	mov	QWORD PTR 520[rsp], 6
	movaps	XMMWORD PTR 304[rsp], xmm4
	movaps	XMMWORD PTR 320[rsp], xmm0
	movaps	XMMWORD PTR 336[rsp], xmm2
	jmp	.L474
	.p2align 4,,10
	.p2align 3
.L311:
	mov	QWORD PTR 208[rsp], r12
	pxor	xmm7, xmm7
	mov	BYTE PTR 56[rsp], 1
	test	r13, r13
	jns	.L504
.L459:
	mov	r11, r15
	mov	r15, QWORD PTR 808[rsp]
.L314:
	movabs	rax, 7431067407104237891
	movabs	rdx, 5642820435955904370
	mov	QWORD PTR 408[rsp], 0
	mov	rbx, QWORD PTR 408[rsp]
	mov	QWORD PTR 376[rsp], rax
	movabs	rax, 126879313915424
	mov	QWORD PTR 384[rsp], rdx
	xor	edx, edx
	mov	r8, QWORD PTR 384[rsp]
	mov	QWORD PTR 392[rsp], rax
	mov	r9, QWORD PTR 392[rsp]
	mov	QWORD PTR 400[rsp], rdx
	mov	rcx, QWORD PTR 400[rsp]
	mov	QWORD PTR 416[rsp], 0
	mov	rax, QWORD PTR 416[rsp]
	mov	QWORD PTR 424[rsp], 0
	mov	rdx, QWORD PTR 424[rsp]
	mov	QWORD PTR 368[rsp], 22
	movdqa	xmm6, XMMWORD PTR 368[rsp]
	mov	QWORD PTR 432[rsp], 0
	mov	rsi, QWORD PTR 432[rsp]
	mov	QWORD PTR 440[rsp], 0
	mov	QWORD PTR 448[rsp], 0
	mov	QWORD PTR 456[rsp], 0
	mov	QWORD PTR 464[rsp], 0
	mov	QWORD PTR 472[rsp], 0
	mov	QWORD PTR 480[rsp], 0
	mov	QWORD PTR 488[rsp], 0
	mov	QWORD PTR 496[rsp], 0
	mov	QWORD PTR 240[rsp], r8
	mov	QWORD PTR 248[rsp], r9
	mov	QWORD PTR 256[rsp], rcx
	mov	QWORD PTR 264[rsp], rbx
	mov	QWORD PTR 272[rsp], rax
	mov	QWORD PTR 280[rsp], rdx
	movaps	XMMWORD PTR 224[rsp], xmm6
	mov	rdi, QWORD PTR 440[rsp]
	mov	r13, QWORD PTR 496[rsp]
	movdqa	xmm4, XMMWORD PTR 448[rsp]
	mov	QWORD PTR 288[rsp], rsi
	movdqa	xmm0, XMMWORD PTR 464[rsp]
	mov	QWORD PTR 296[rsp], rdi
	movdqa	xmm2, XMMWORD PTR 480[rsp]
	mov	QWORD PTR 352[rsp], r13
	mov	QWORD PTR 512[rsp], rbp
	mov	QWORD PTR 520[rsp], 5
	movaps	XMMWORD PTR 304[rsp], xmm4
	movaps	XMMWORD PTR 320[rsp], xmm0
	movaps	XMMWORD PTR 336[rsp], xmm2
.L471:
	mov	QWORD PTR 560[rsp], rcx
	mov	rcx, r11
	mov	QWORD PTR 544[rsp], r8
	mov	QWORD PTR 552[rsp], r9
	mov	QWORD PTR 568[rsp], rbx
	mov	QWORD PTR 576[rsp], rax
	mov	QWORD PTR 584[rsp], rdx
	mov	QWORD PTR 592[rsp], rsi
	mov	QWORD PTR 600[rsp], rdi
	mov	QWORD PTR 656[rsp], r13
	movaps	XMMWORD PTR 528[rsp], xmm6
	movaps	XMMWORD PTR 608[rsp], xmm4
	movaps	XMMWORD PTR 624[rsp], xmm0
	movaps	XMMWORD PTR 640[rsp], xmm2
	call	free
	jmp	.L265
	.p2align 4,,10
	.p2align 3
.L377:
	mov	rdi, -1
	jmp	.L350
.L252:
	movabs	rax, 8223700941521445187
	movabs	rdx, 6001645112011093093
	mov	QWORD PTR 408[rsp], 0
	mov	r9, QWORD PTR 408[rsp]
	mov	QWORD PTR 376[rsp], rax
	movabs	rax, 8391737100187225679
	mov	rdi, QWORD PTR 376[rsp]
	mov	QWORD PTR 384[rsp], rdx
	xor	edx, edx
	mov	r10, QWORD PTR 384[rsp]
	mov	QWORD PTR 392[rsp], rax
	mov	r11, QWORD PTR 392[rsp]
	mov	QWORD PTR 400[rsp], rdx
	mov	r8, QWORD PTR 400[rsp]
	mov	QWORD PTR 416[rsp], 0
	mov	rcx, QWORD PTR 416[rsp]
	mov	QWORD PTR 424[rsp], 0
	mov	rbx, QWORD PTR 424[rsp]
	mov	QWORD PTR 368[rsp], 24
	mov	rsi, QWORD PTR 368[rsp]
	mov	QWORD PTR 432[rsp], 0
	mov	QWORD PTR 440[rsp], 0
	mov	QWORD PTR 448[rsp], 0
	mov	QWORD PTR 456[rsp], 0
	mov	QWORD PTR 464[rsp], 0
	mov	QWORD PTR 472[rsp], 0
	mov	QWORD PTR 480[rsp], 0
	mov	QWORD PTR 488[rsp], 0
	mov	QWORD PTR 496[rsp], 0
	mov	QWORD PTR 224[rsp], rsi
	mov	QWORD PTR 232[rsp], rdi
	mov	QWORD PTR 240[rsp], r10
	mov	QWORD PTR 248[rsp], r11
	mov	QWORD PTR 256[rsp], r8
	mov	QWORD PTR 264[rsp], r9
	mov	QWORD PTR 272[rsp], rcx
	mov	QWORD PTR 280[rsp], rbx
	mov	rax, QWORD PTR 432[rsp]
	mov	rdx, QWORD PTR 440[rsp]
	mov	r12, QWORD PTR 448[rsp]
	mov	QWORD PTR 520[rsp], 5
	mov	r13, QWORD PTR 456[rsp]
	mov	rbp, QWORD PTR 496[rsp]
	mov	QWORD PTR 288[rsp], rax
	movdqa	xmm2, XMMWORD PTR 464[rsp]
	mov	QWORD PTR 296[rsp], rdx
	movdqa	xmm0, XMMWORD PTR 480[rsp]
	mov	QWORD PTR 304[rsp], r12
	mov	QWORD PTR 312[rsp], r13
	mov	QWORD PTR 352[rsp], rbp
	mov	QWORD PTR 528[rsp], rsi
	mov	QWORD PTR 536[rsp], rdi
	mov	QWORD PTR 544[rsp], r10
	mov	QWORD PTR 552[rsp], r11
	mov	QWORD PTR 560[rsp], r8
	mov	QWORD PTR 568[rsp], r9
	mov	QWORD PTR 576[rsp], rcx
	mov	QWORD PTR 584[rsp], rbx
	mov	QWORD PTR 592[rsp], rax
	mov	QWORD PTR 600[rsp], rdx
	mov	QWORD PTR 608[rsp], r12
	mov	QWORD PTR 616[rsp], r13
	mov	QWORD PTR 656[rsp], rbp
	movaps	XMMWORD PTR 320[rsp], xmm2
	movaps	XMMWORD PTR 336[rsp], xmm0
	movaps	XMMWORD PTR 624[rsp], xmm2
	movaps	XMMWORD PTR 640[rsp], xmm0
	jmp	.L254
	.p2align 4,,10
	.p2align 3
.L278:
	mov	rdx, QWORD PTR 184[rsp]
	xor	r11d, r11d
	mov	r14d, 3
	xor	r10d, r10d
	jmp	.L343
	.p2align 4,,10
	.p2align 3
.L298:
	movabs	rcx, -17596481021441
	bt	rcx, rax
	jc	.L463
.L287:
	mov	r12, rbp
	xor	r11d, r11d
	mov	rbp, rdx
	mov	r14d, 2
	xor	r10d, r10d
	jmp	.L343
	.p2align 4,,10
	.p2align 3
.L498:
	mov	QWORD PTR 8[rax], 2
	pxor	xmm7, xmm7
	jmp	.L313
	.p2align 4,,10
	.p2align 3
.L501:
	cmp	rcx, 34
	jne	.L505
	lea	rax, 512[rsp]
	mov	r8, rbp
	lea	rcx, 80[rsp]
	mov	rdi, QWORD PTR 184[rsp]
	mov	QWORD PTR 32[rsp], rax
	lea	rdx, 96[rsp]
	lea	r9, 184[rsp]
	call	f_niftyModule3_s_jsonStringScanBody
	cmp	BYTE PTR 88[rsp], 0
	mov	rbp, QWORD PTR 80[rsp]
	jne	.L273
	mov	r11, r15
	mov	r15, QWORD PTR 808[rsp]
	test	rdi, rdi
	js	.L473
	cmp	rdi, QWORD PTR 192[rsp]
	jg	.L473
	mov	QWORD PTR 184[rsp], rdi
	jmp	.L473
	.p2align 4,,10
	.p2align 3
.L273:
	mov	rax, QWORD PTR 184[rsp]
	mov	QWORD PTR 8[r13], 5
	mov	QWORD PTR 16[r13], rdi
	mov	QWORD PTR 24[r13], rax
	jmp	.L257
	.p2align 4,,10
	.p2align 3
.L375:
	mov	rdi, -1
.L347:
	lea	r8, 1[rbp]
	cmp	r8, rdx
	jge	.L506
	movzx	eax, BYTE PTR 1[r12+rbp]
	jmp	.L280
	.p2align 4,,10
	.p2align 3
.L255:
	cmp	BYTE PTR 56[rsp], 0
	mov	r11, r15
	mov	rbx, QWORD PTR 800[rsp]
	mov	r15, QWORD PTR 808[rsp]
	mov	r12, QWORD PTR 160[rsp]
	je	.L334
	cmp	QWORD PTR 128[rsp], 0
	je	.L335
.L334:
	movabs	rax, 7308339910638005833
	movabs	rdx, 2327885276541642100
	mov	QWORD PTR 408[rsp], 0
	mov	QWORD PTR 376[rsp], rax
	movabs	rax, 500186508905
	mov	QWORD PTR 384[rsp], rdx
	xor	edx, edx
	mov	QWORD PTR 392[rsp], rax
	mov	QWORD PTR 400[rsp], rdx
	mov	QWORD PTR 416[rsp], 0
	mov	QWORD PTR 424[rsp], 0
	mov	QWORD PTR 432[rsp], 0
	mov	QWORD PTR 440[rsp], 0
	mov	QWORD PTR 448[rsp], 0
	mov	QWORD PTR 456[rsp], 0
	mov	QWORD PTR 464[rsp], 0
	mov	QWORD PTR 472[rsp], 0
	mov	QWORD PTR 480[rsp], 0
	mov	QWORD PTR 488[rsp], 0
	mov	QWORD PTR 496[rsp], 0
	mov	QWORD PTR 368[rsp], 21
.L475:
	mov	r8, QWORD PTR 384[rsp]
	mov	r9, QWORD PTR 392[rsp]
	mov	QWORD PTR 512[rsp], rbp
	mov	rcx, QWORD PTR 400[rsp]
	mov	rbx, QWORD PTR 408[rsp]
	mov	QWORD PTR 520[rsp], 3
	mov	rax, QWORD PTR 416[rsp]
	mov	rdx, QWORD PTR 424[rsp]
	mov	QWORD PTR 240[rsp], r8
	mov	rsi, QWORD PTR 432[rsp]
	movdqa	xmm6, XMMWORD PTR 368[rsp]
	mov	QWORD PTR 248[rsp], r9
	mov	rdi, QWORD PTR 440[rsp]
	movdqa	xmm4, XMMWORD PTR 448[rsp]
	mov	QWORD PTR 256[rsp], rcx
	mov	r13, QWORD PTR 496[rsp]
	mov	QWORD PTR 264[rsp], rbx
	movdqa	xmm0, XMMWORD PTR 464[rsp]
	mov	QWORD PTR 272[rsp], rax
	movdqa	xmm2, XMMWORD PTR 480[rsp]
	mov	QWORD PTR 280[rsp], rdx
	mov	QWORD PTR 288[rsp], rsi
	mov	QWORD PTR 296[rsp], rdi
	mov	QWORD PTR 352[rsp], r13
	movaps	XMMWORD PTR 224[rsp], xmm6
	movaps	XMMWORD PTR 304[rsp], xmm4
	movaps	XMMWORD PTR 320[rsp], xmm0
	movaps	XMMWORD PTR 336[rsp], xmm2
	jmp	.L471
	.p2align 4,,10
	.p2align 3
.L335:
	mov	rcx, r11
	call	free
	mov	rax, QWORD PTR 176[rsp]
	movq	xmm0, r12
	movdqu	xmm3, XMMWORD PTR 184[rsp]
	movhps	xmm0, QWORD PTR 168[rsp]
	mov	QWORD PTR [rbx], rax
	mov	rax, QWORD PTR 200[rsp]
	movups	XMMWORD PTR 8[rbx], xmm0
	mov	QWORD PTR 24[rbx], rax
	movups	XMMWORD PTR 32[rbx], xmm3
	jmp	.L243
	.p2align 4,,10
	.p2align 3
.L315:
	mov	r9, QWORD PTR 176[rsp]
	mov	rax, r13
	mov	rdx, r12
.L322:
	mov	QWORD PTR 160[rsp], rax
	lea	rax, 0[0+rdx*8]
	sub	rax, rdx
	lea	rax, [r9+rax*8]
	mov	QWORD PTR [rax], r14
	mov	BYTE PTR 8[rax], r11b
	mov	QWORD PTR 48[rax], r13
	movups	XMMWORD PTR 16[rax], xmm6
	movups	XMMWORD PTR 32[rax], xmm7
	test	r10b, r10b
	je	.L257
	xor	eax, eax
	cmp	r14, 5
	movq	xmm6, r12
	sete	al
	lea	rax, [rax+rax*2]
	movq	xmm5, rax
	movabs	rax, 9223372036854775807
	punpcklqdq	xmm6, xmm5
	cmp	rbx, rax
	je	.L324
	mov	r12, rbx
	add	r12, 1
	js	.L324
	mov	r14, QWORD PTR 136[rsp]
	cmp	r12, r14
	jle	.L326
	movabs	rax, 576460752303423487
	cmp	r12, rax
	ja	.L324
	mov	rdi, r14
	test	r14, r14
	jle	.L507
	.p2align 4,,10
	.p2align 3
.L329:
	add	rdi, rdi
	cmp	r12, rdi
	jg	.L329
	movabs	rax, 576460752303423487
	cmp	rdi, rax
	jle	.L330
	mov	rdx, r12
	mov	rdi, r12
	sal	rdx, 5
	add	rdx, 24
.L331:
	mov	rcx, r15
	call	realloc
	mov	r13, rax
	test	rax, rax
	je	.L324
	mov	r8, rdi
	xor	edx, edx
	mov	r15, r13
	sub	r8, r14
	sal	r14, 5
	lea	rcx, [rax+r14]
	sal	r8, 5
	call	memset
	mov	QWORD PTR 136[rsp], rdi
.L326:
	sal	rbx, 5
	pxor	xmm0, xmm0
	mov	QWORD PTR 128[rsp], r12
	add	rbx, r15
	movups	XMMWORD PTR [rbx], xmm6
	movups	XMMWORD PTR 16[rbx], xmm0
	jmp	.L257
	.p2align 4,,10
	.p2align 3
.L324:
	movabs	rax, 7431067407104237891
	mov	r11, r15
	movabs	rdx, 5642820435955904370
	mov	QWORD PTR 408[rsp], 0
	mov	QWORD PTR 376[rsp], rax
	movabs	rax, 118074580955936
	mov	rbx, QWORD PTR 408[rsp]
	mov	QWORD PTR 384[rsp], rdx
	xor	edx, edx
	mov	r8, QWORD PTR 384[rsp]
	mov	QWORD PTR 392[rsp], rax
	mov	r9, QWORD PTR 392[rsp]
	mov	QWORD PTR 400[rsp], rdx
	mov	rcx, QWORD PTR 400[rsp]
	mov	QWORD PTR 416[rsp], 0
	mov	rax, QWORD PTR 416[rsp]
	mov	QWORD PTR 424[rsp], 0
	mov	rdx, QWORD PTR 424[rsp]
	mov	QWORD PTR 368[rsp], 22
	movdqa	xmm6, XMMWORD PTR 368[rsp]
	mov	QWORD PTR 432[rsp], 0
	mov	r15, QWORD PTR 808[rsp]
	mov	QWORD PTR 440[rsp], 0
	mov	QWORD PTR 448[rsp], 0
	mov	QWORD PTR 456[rsp], 0
	mov	QWORD PTR 464[rsp], 0
	mov	QWORD PTR 472[rsp], 0
	mov	QWORD PTR 480[rsp], 0
	mov	QWORD PTR 488[rsp], 0
	mov	QWORD PTR 496[rsp], 0
	mov	QWORD PTR 240[rsp], r8
	mov	QWORD PTR 248[rsp], r9
	mov	QWORD PTR 256[rsp], rcx
	mov	QWORD PTR 264[rsp], rbx
	mov	QWORD PTR 272[rsp], rax
	mov	QWORD PTR 280[rsp], rdx
	movaps	XMMWORD PTR 224[rsp], xmm6
	mov	rsi, QWORD PTR 432[rsp]
	mov	rdi, QWORD PTR 440[rsp]
	mov	r12, QWORD PTR 496[rsp]
	movdqa	xmm4, XMMWORD PTR 448[rsp]
	mov	QWORD PTR 512[rsp], rbp
	movdqa	xmm0, XMMWORD PTR 464[rsp]
	mov	QWORD PTR 288[rsp], rsi
	movdqa	xmm2, XMMWORD PTR 480[rsp]
	mov	QWORD PTR 296[rsp], rdi
	mov	QWORD PTR 352[rsp], r12
	mov	QWORD PTR 520[rsp], 5
	movaps	XMMWORD PTR 304[rsp], xmm4
	movaps	XMMWORD PTR 320[rsp], xmm0
	movaps	XMMWORD PTR 336[rsp], xmm2
.L469:
	mov	QWORD PTR 544[rsp], r8
	mov	QWORD PTR 552[rsp], r9
	mov	QWORD PTR 560[rsp], rcx
	mov	QWORD PTR 568[rsp], rbx
	mov	QWORD PTR 576[rsp], rax
	mov	QWORD PTR 584[rsp], rdx
	mov	QWORD PTR 592[rsp], rsi
	mov	QWORD PTR 600[rsp], rdi
	mov	QWORD PTR 656[rsp], r12
	movaps	XMMWORD PTR 528[rsp], xmm6
	movaps	XMMWORD PTR 608[rsp], xmm4
	movaps	XMMWORD PTR 624[rsp], xmm0
	movaps	XMMWORD PTR 640[rsp], xmm2
	jmp	.L473
	.p2align 4,,10
	.p2align 3
.L496:
	cmp	BYTE PTR 1[r12+rbp], 117
	jne	.L457
	lea	rax, 2[rbp]
	cmp	rax, rdx
	jge	.L457
	cmp	BYTE PTR 2[r12+rbp], 108
	jne	.L457
	lea	rax, 3[rbp]
	cmp	rax, rdx
	jge	.L457
	cmp	BYTE PTR 3[r12+rbp], 108
	jne	.L457
	add	rbp, 4
	xor	r14d, r14d
.L306:
	xor	r11d, r11d
.L301:
	xor	edx, edx
	xor	r12d, r12d
	xor	r10d, r10d
	jmp	.L343
	.p2align 4,,10
	.p2align 3
.L319:
	lea	rax, 0[0+rdi*8]
	sub	rax, rdi
	lea	rdx, 24[0+rax*8]
	jmp	.L320
	.p2align 4,,10
	.p2align 3
.L339:
	mov	rdx, QWORD PTR 536[rsp]
	lea	rdi, 8[rax]
	and	rdi, -8
	mov	QWORD PTR [rax], rdx
	mov	edx, ebx
	mov	rcx, QWORD PTR -8[rsi+rdx]
	mov	QWORD PTR -8[rax+rdx], rcx
	mov	rdx, rax
	sub	rdx, rdi
	lea	ecx, [rbx+rdx]
	sub	rsi, rdx
	shr	ecx, 3
	rep movsq
	jmp	.L340
	.p2align 4,,10
	.p2align 3
.L499:
	cmp	r13, 8
	jle	.L370
	mov	edi, 8
	jmp	.L318
.L462:
	movabs	rax, 7234316346693023813
	mov	r11, r15
	movabs	rdx, 8007507260080087840
	mov	QWORD PTR 408[rsp], 0
	mov	QWORD PTR 376[rsp], rax
	movabs	rax, 7593478464387358834
	mov	r15, QWORD PTR 808[rsp]
	mov	QWORD PTR 384[rsp], rdx
	movabs	rdx, 28268878286185838
	mov	QWORD PTR 392[rsp], rax
	mov	QWORD PTR 400[rsp], rdx
	mov	QWORD PTR 416[rsp], 0
	mov	QWORD PTR 424[rsp], 0
	mov	QWORD PTR 432[rsp], 0
	mov	QWORD PTR 440[rsp], 0
	mov	QWORD PTR 448[rsp], 0
	mov	QWORD PTR 456[rsp], 0
	mov	QWORD PTR 464[rsp], 0
	mov	QWORD PTR 472[rsp], 0
	mov	QWORD PTR 480[rsp], 0
	mov	QWORD PTR 488[rsp], 0
	mov	QWORD PTR 496[rsp], 0
	mov	QWORD PTR 368[rsp], 31
.L480:
	mov	r8, QWORD PTR 384[rsp]
	mov	r9, QWORD PTR 392[rsp]
	mov	QWORD PTR 512[rsp], rbp
	mov	rcx, QWORD PTR 400[rsp]
	mov	rbx, QWORD PTR 408[rsp]
	mov	QWORD PTR 520[rsp], 3
	mov	rax, QWORD PTR 416[rsp]
	mov	rdx, QWORD PTR 424[rsp]
	mov	QWORD PTR 240[rsp], r8
	mov	rsi, QWORD PTR 432[rsp]
	movdqa	xmm6, XMMWORD PTR 368[rsp]
	mov	QWORD PTR 248[rsp], r9
	mov	rdi, QWORD PTR 440[rsp]
	movdqa	xmm4, XMMWORD PTR 448[rsp]
	mov	QWORD PTR 256[rsp], rcx
	mov	r12, QWORD PTR 496[rsp]
	mov	QWORD PTR 264[rsp], rbx
	movdqa	xmm0, XMMWORD PTR 464[rsp]
	mov	QWORD PTR 272[rsp], rax
	movdqa	xmm2, XMMWORD PTR 480[rsp]
	mov	QWORD PTR 280[rsp], rdx
	mov	QWORD PTR 288[rsp], rsi
	mov	QWORD PTR 296[rsp], rdi
	mov	QWORD PTR 352[rsp], r12
	movaps	XMMWORD PTR 224[rsp], xmm6
	movaps	XMMWORD PTR 304[rsp], xmm4
	movaps	XMMWORD PTR 320[rsp], xmm0
	movaps	XMMWORD PTR 336[rsp], xmm2
	jmp	.L469
.L506:
	movabs	rdi, 7308339910638005833
	mov	r11, r15
	movabs	rbp, 2327885276541642100
	mov	QWORD PTR 408[rsp], 0
	mov	QWORD PTR 376[rsp], rdi
	movabs	rdi, 125779768604014
	mov	r15, QWORD PTR 808[rsp]
	mov	QWORD PTR 384[rsp], rbp
	xor	ebp, ebp
	mov	QWORD PTR 392[rsp], rdi
	mov	QWORD PTR 400[rsp], rbp
	mov	QWORD PTR 416[rsp], 0
	mov	QWORD PTR 424[rsp], 0
	mov	QWORD PTR 432[rsp], 0
	mov	QWORD PTR 440[rsp], 0
	mov	QWORD PTR 448[rsp], 0
	mov	QWORD PTR 456[rsp], 0
	mov	QWORD PTR 464[rsp], 0
	mov	QWORD PTR 472[rsp], 0
	mov	QWORD PTR 480[rsp], 0
	mov	QWORD PTR 488[rsp], 0
	mov	QWORD PTR 496[rsp], 0
	mov	QWORD PTR 368[rsp], 22
.L464:
	mov	r8, QWORD PTR 384[rsp]
	mov	r9, QWORD PTR 392[rsp]
	mov	QWORD PTR 512[rsp], rdx
	mov	rcx, QWORD PTR 400[rsp]
	mov	rsi, QWORD PTR 416[rsp]
	mov	QWORD PTR 520[rsp], 2
	mov	rdi, QWORD PTR 424[rsp]
	mov	r12, QWORD PTR 432[rsp]
	mov	QWORD PTR 240[rsp], r8
	mov	r13, QWORD PTR 440[rsp]
	movdqa	xmm6, XMMWORD PTR 368[rsp]
	mov	QWORD PTR 248[rsp], r9
	mov	rax, QWORD PTR 496[rsp]
	mov	rbx, QWORD PTR 408[rsp]
	mov	QWORD PTR 256[rsp], rcx
	movdqa	xmm4, XMMWORD PTR 448[rsp]
	mov	QWORD PTR 272[rsp], rsi
	movdqa	xmm0, XMMWORD PTR 464[rsp]
	mov	QWORD PTR 264[rsp], rbx
	movdqa	xmm2, XMMWORD PTR 480[rsp]
	mov	QWORD PTR 280[rsp], rdi
	mov	QWORD PTR 288[rsp], r12
	mov	QWORD PTR 296[rsp], r13
	mov	QWORD PTR 352[rsp], rax
	mov	QWORD PTR 544[rsp], r8
	mov	QWORD PTR 552[rsp], r9
	mov	QWORD PTR 560[rsp], rcx
	movaps	XMMWORD PTR 224[rsp], xmm6
	movaps	XMMWORD PTR 304[rsp], xmm4
	movaps	XMMWORD PTR 320[rsp], xmm0
	movaps	XMMWORD PTR 336[rsp], xmm2
	movaps	XMMWORD PTR 528[rsp], xmm6
	mov	QWORD PTR 568[rsp], rbx
	mov	QWORD PTR 576[rsp], rsi
	mov	QWORD PTR 584[rsp], rdi
	mov	QWORD PTR 592[rsp], r12
	mov	QWORD PTR 600[rsp], r13
	mov	QWORD PTR 656[rsp], rax
	movaps	XMMWORD PTR 608[rsp], xmm4
	movaps	XMMWORD PTR 624[rsp], xmm0
	movaps	XMMWORD PTR 640[rsp], xmm2
	jmp	.L473
	.p2align 4,,10
	.p2align 3
.L502:
	cmp	rcx, 58
	jne	.L508
	mov	QWORD PTR 8[r13], 6
	add	rbp, 1
	jmp	.L257
	.p2align 4,,10
	.p2align 3
.L374:
	mov	rdi, -1
	mov	r14d, 4
	jmp	.L354
	.p2align 4,,10
	.p2align 3
.L491:
	add	r8, 1
	cmp	r8, rdx
	jl	.L509
.L283:
	cmp	r8, rdx
	je	.L287
	mov	r11, r15
	mov	r15, QWORD PTR 808[rsp]
	mov	rdx, r8
.L299:
	movabs	rdi, 2334106421097295433
	movabs	rbp, 7310577365311121507
	mov	QWORD PTR 408[rsp], 0
	mov	QWORD PTR 376[rsp], rdi
	movabs	rdi, 5715993855215083634
	mov	QWORD PTR 384[rsp], rbp
	movabs	rbp, 8243102915232669774
	mov	QWORD PTR 392[rsp], rdi
	mov	QWORD PTR 400[rsp], rbp
	mov	QWORD PTR 416[rsp], 0
	mov	QWORD PTR 424[rsp], 0
	mov	QWORD PTR 432[rsp], 0
	mov	QWORD PTR 440[rsp], 0
	mov	QWORD PTR 448[rsp], 0
	mov	QWORD PTR 456[rsp], 0
	mov	QWORD PTR 464[rsp], 0
	mov	QWORD PTR 472[rsp], 0
	mov	QWORD PTR 480[rsp], 0
	mov	QWORD PTR 488[rsp], 0
	mov	QWORD PTR 496[rsp], 0
	mov	QWORD PTR 368[rsp], 32
	jmp	.L464
	.p2align 4,,10
	.p2align 3
.L484:
	mov	r8, rdi
	lea	rcx, 24[rdi]
	jmp	.L250
	.p2align 4,,10
	.p2align 3
.L330:
	mov	rdx, rdi
	sal	rdx, 5
	add	rdx, 24
	jmp	.L331
	.p2align 4,,10
	.p2align 3
.L509:
	movzx	ecx, BYTE PTR [r12+r8]
	mov	rax, rcx
	sub	rcx, 48
	cmp	rcx, 9
	ja	.L284
	movabs	rax, 2334956330749617484
	mov	r11, r15
	mov	r15, QWORD PTR 808[rsp]
	movabs	rdx, 2336920844681504122
	mov	QWORD PTR 376[rsp], rax
	movabs	rax, 7887331407441122122
	mov	QWORD PTR 384[rsp], rdx
	mov	edx, 7497058
.L481:
	mov	QWORD PTR 392[rsp], rax
	mov	ecx, 24
	xor	eax, eax
	lea	rdi, 408[rsp]
	mov	QWORD PTR 400[rsp], rdx
	rep stosd
	mov	QWORD PTR 368[rsp], 27
.L479:
	lea	rdi, 224[rsp]
	lea	rsi, 368[rsp]
	mov	ecx, 34
	mov	QWORD PTR 512[rsp], r8
	rep movsd
	jmp	.L465
	.p2align 4,,10
	.p2align 3
.L507:
	cmp	r12, 8
	jle	.L373
	mov	edi, 8
	jmp	.L329
.L368:
	mov	rdx, r8
.L293:
	cmp	al, 44
	jbe	.L298
	and	eax, -33
	cmp	al, 93
	je	.L287
.L463:
	mov	r11, r15
	mov	r15, QWORD PTR 808[rsp]
	jmp	.L299
.L493:
	add	r8, 1
	cmp	r8, rdx
	jge	.L294
	movzx	eax, BYTE PTR [r12+r8]
	sub	rax, 48
	cmp	rax, 9
	jbe	.L291
	jmp	.L510
	.p2align 4,,10
	.p2align 3
.L292:
	movzx	ecx, BYTE PTR [r12+r8]
	mov	rax, rcx
	sub	rcx, 48
	cmp	rcx, 9
	ja	.L289
.L291:
	add	r8, 1
	cmp	r8, rdx
	jne	.L292
	jmp	.L287
	.p2align 4,,10
	.p2align 3
.L248:
	xor	r12d, r12d
	xor	ebp, ebp
	xor	r11d, r11d
	mov	QWORD PTR 184[rsp], 0
	jmp	.L334
.L488:
	movabs	rax, 7453010347690127956
	mov	r11, r15
	movabs	rdx, 8026294481614752288
	mov	QWORD PTR 408[rsp], 0
	mov	QWORD PTR 376[rsp], rax
	movabs	rax, 500068349038
	mov	r15, QWORD PTR 808[rsp]
	mov	QWORD PTR 384[rsp], rdx
	xor	edx, edx
	mov	QWORD PTR 392[rsp], rax
	mov	QWORD PTR 400[rsp], rdx
	mov	QWORD PTR 416[rsp], 0
	mov	QWORD PTR 424[rsp], 0
	mov	QWORD PTR 432[rsp], 0
	mov	QWORD PTR 440[rsp], 0
	mov	QWORD PTR 448[rsp], 0
	mov	QWORD PTR 456[rsp], 0
	mov	QWORD PTR 464[rsp], 0
	mov	QWORD PTR 472[rsp], 0
	mov	QWORD PTR 480[rsp], 0
	mov	QWORD PTR 488[rsp], 0
	mov	QWORD PTR 496[rsp], 0
	mov	QWORD PTR 368[rsp], 21
	jmp	.L480
.L345:
	cmp	rbx, 511
	jg	.L361
	mov	r14d, 4
	jmp	.L354
	.p2align 4,,10
	.p2align 3
.L497:
	movabs	rax, 8750038247350955860
	mov	r11, r15
	movabs	rdx, 8029390706358569504
	mov	QWORD PTR 392[rsp], 7562596
	mov	QWORD PTR 376[rsp], rax
	mov	r9, QWORD PTR 392[rsp]
	mov	QWORD PTR 384[rsp], rdx
	mov	r8, QWORD PTR 384[rsp]
	mov	QWORD PTR 400[rsp], 0
	mov	rcx, QWORD PTR 400[rsp]
	mov	QWORD PTR 408[rsp], 0
	mov	rbx, QWORD PTR 408[rsp]
	mov	QWORD PTR 256[rsp], rcx
	mov	r15, QWORD PTR 808[rsp]
	mov	QWORD PTR 416[rsp], 0
	mov	rax, QWORD PTR 416[rsp]
	mov	QWORD PTR 424[rsp], 0
	mov	rdx, QWORD PTR 424[rsp]
	mov	QWORD PTR 368[rsp], 19
	movdqa	xmm6, XMMWORD PTR 368[rsp]
	mov	QWORD PTR 432[rsp], 0
	mov	QWORD PTR 440[rsp], 0
	mov	QWORD PTR 448[rsp], 0
	mov	QWORD PTR 456[rsp], 0
	mov	QWORD PTR 464[rsp], 0
	mov	QWORD PTR 472[rsp], 0
	mov	QWORD PTR 480[rsp], 0
	mov	QWORD PTR 488[rsp], 0
	mov	QWORD PTR 496[rsp], 0
	mov	QWORD PTR 240[rsp], r8
	mov	QWORD PTR 248[rsp], r9
	mov	QWORD PTR 264[rsp], rbx
	mov	QWORD PTR 272[rsp], rax
	mov	QWORD PTR 280[rsp], rdx
	movaps	XMMWORD PTR 224[rsp], xmm6
	mov	rsi, QWORD PTR 432[rsp]
	mov	rdi, QWORD PTR 440[rsp]
	mov	r13, QWORD PTR 496[rsp]
	mov	QWORD PTR 560[rsp], rcx
	mov	rcx, r11
	movdqa	xmm4, XMMWORD PTR 448[rsp]
	mov	QWORD PTR 288[rsp], rsi
	movdqa	xmm0, XMMWORD PTR 464[rsp]
	mov	QWORD PTR 296[rsp], rdi
	movdqa	xmm2, XMMWORD PTR 480[rsp]
	mov	QWORD PTR 352[rsp], r13
	mov	QWORD PTR 512[rsp], rbp
	mov	QWORD PTR 520[rsp], 5
	mov	QWORD PTR 544[rsp], r8
	mov	QWORD PTR 552[rsp], r9
	mov	QWORD PTR 568[rsp], rbx
	mov	QWORD PTR 576[rsp], rax
	mov	QWORD PTR 584[rsp], rdx
	mov	QWORD PTR 592[rsp], rsi
	mov	QWORD PTR 600[rsp], rdi
	mov	QWORD PTR 656[rsp], r13
	movaps	XMMWORD PTR 304[rsp], xmm4
	movaps	XMMWORD PTR 320[rsp], xmm0
	movaps	XMMWORD PTR 336[rsp], xmm2
	movaps	XMMWORD PTR 528[rsp], xmm6
	movaps	XMMWORD PTR 608[rsp], xmm4
	movaps	XMMWORD PTR 624[rsp], xmm0
	movaps	XMMWORD PTR 640[rsp], xmm2
	call	free
	jmp	.L310
.L263:
	movabs	rax, 2334106421097295433
	mov	r11, r15
	movabs	rdx, 7237124211239506762
	mov	QWORD PTR 392[rsp], 101
	mov	QWORD PTR 376[rsp], rax
	mov	r15, QWORD PTR 808[rsp]
	mov	QWORD PTR 384[rsp], rdx
	mov	QWORD PTR 400[rsp], 0
	mov	QWORD PTR 408[rsp], 0
	mov	QWORD PTR 416[rsp], 0
	mov	QWORD PTR 424[rsp], 0
	mov	QWORD PTR 432[rsp], 0
	mov	QWORD PTR 440[rsp], 0
	mov	QWORD PTR 448[rsp], 0
	mov	QWORD PTR 456[rsp], 0
	mov	QWORD PTR 464[rsp], 0
	mov	QWORD PTR 472[rsp], 0
	mov	QWORD PTR 480[rsp], 0
	mov	QWORD PTR 488[rsp], 0
	mov	QWORD PTR 496[rsp], 0
	mov	QWORD PTR 368[rsp], 17
	jmp	.L475
.L494:
	movzx	eax, BYTE PTR 1[r12+r8]
	lea	ecx, -43[rax]
	and	ecx, 253
	jne	.L295
	lea	r9, 2[r8]
	cmp	r9, rdx
	jge	.L294
	movzx	eax, BYTE PTR 2[r12+r8]
.L295:
	sub	rax, 48
	cmp	rax, 9
	ja	.L511
	.p2align 4,,10
	.p2align 3
.L296:
	add	r9, 1
	cmp	r9, rdx
	jge	.L287
	movzx	ecx, BYTE PTR [r12+r9]
	mov	rax, rcx
	sub	rcx, 48
	cmp	rcx, 9
	jbe	.L296
	mov	rdx, r9
	jmp	.L293
.L370:
	mov	edx, 472
	mov	edi, 8
	jmp	.L320
.L489:
	mov	edx, DWORD PTR 536[rsp]
	mov	DWORD PTR [rax], edx
	mov	edx, ebx
	mov	ecx, DWORD PTR -4[rsi+rdx]
	mov	DWORD PTR -4[rax+rdx], ecx
	jmp	.L340
.L373:
	mov	edx, 280
	mov	edi, 8
	jmp	.L331
.L505:
	movabs	rax, 7234316346693023813
	mov	r11, r15
	movabs	rdx, 2338603393739812640
	mov	QWORD PTR 392[rsp], 7955819
	mov	QWORD PTR 376[rsp], rax
	mov	r9, QWORD PTR 392[rsp]
	mov	QWORD PTR 384[rsp], rdx
	mov	r8, QWORD PTR 384[rsp]
	mov	QWORD PTR 400[rsp], 0
	mov	rcx, QWORD PTR 400[rsp]
	mov	QWORD PTR 408[rsp], 0
	mov	rbx, QWORD PTR 408[rsp]
	mov	QWORD PTR 256[rsp], rcx
	mov	r15, QWORD PTR 808[rsp]
	mov	QWORD PTR 416[rsp], 0
	mov	rax, QWORD PTR 416[rsp]
	mov	QWORD PTR 424[rsp], 0
	mov	rdx, QWORD PTR 424[rsp]
	mov	QWORD PTR 368[rsp], 19
	movdqa	xmm6, XMMWORD PTR 368[rsp]
	mov	QWORD PTR 432[rsp], 0
	mov	QWORD PTR 440[rsp], 0
	mov	QWORD PTR 448[rsp], 0
	mov	QWORD PTR 456[rsp], 0
	mov	QWORD PTR 464[rsp], 0
	mov	QWORD PTR 472[rsp], 0
	mov	QWORD PTR 480[rsp], 0
	mov	QWORD PTR 488[rsp], 0
	mov	QWORD PTR 496[rsp], 0
	mov	QWORD PTR 240[rsp], r8
	mov	QWORD PTR 248[rsp], r9
	mov	QWORD PTR 264[rsp], rbx
	mov	QWORD PTR 272[rsp], rax
	mov	QWORD PTR 280[rsp], rdx
	movaps	XMMWORD PTR 224[rsp], xmm6
	mov	rsi, QWORD PTR 432[rsp]
	mov	rdi, QWORD PTR 440[rsp]
	mov	r12, QWORD PTR 496[rsp]
	mov	QWORD PTR 560[rsp], rcx
	mov	rcx, r11
	movdqa	xmm4, XMMWORD PTR 448[rsp]
	mov	QWORD PTR 288[rsp], rsi
	movdqa	xmm0, XMMWORD PTR 464[rsp]
	mov	QWORD PTR 296[rsp], rdi
	movdqa	xmm2, XMMWORD PTR 480[rsp]
	mov	QWORD PTR 352[rsp], r12
	mov	QWORD PTR 512[rsp], rbp
	mov	QWORD PTR 520[rsp], 3
	mov	QWORD PTR 544[rsp], r8
	mov	QWORD PTR 552[rsp], r9
	mov	QWORD PTR 568[rsp], rbx
	mov	QWORD PTR 576[rsp], rax
	mov	QWORD PTR 584[rsp], rdx
	mov	QWORD PTR 592[rsp], rsi
	mov	QWORD PTR 600[rsp], rdi
	mov	QWORD PTR 656[rsp], r12
	movaps	XMMWORD PTR 304[rsp], xmm4
	movaps	XMMWORD PTR 320[rsp], xmm0
	movaps	XMMWORD PTR 336[rsp], xmm2
	movaps	XMMWORD PTR 528[rsp], xmm6
	movaps	XMMWORD PTR 608[rsp], xmm4
	movaps	XMMWORD PTR 624[rsp], xmm0
	movaps	XMMWORD PTR 640[rsp], xmm2
	call	free
	jmp	.L472
.L490:
	mov	edx, ebx
	movzx	ecx, WORD PTR -2[rsi+rdx]
	mov	WORD PTR -2[rax+rdx], cx
	jmp	.L340
.L508:
	lea	rdi, 392[rsp]
	mov	ecx, 28
	mov	r11, r15
	movabs	rax, 7234316346693023813
	mov	QWORD PTR 376[rsp], rax
	xor	eax, eax
	movabs	rdx, 121424839664416
	lea	rsi, 368[rsp]
	mov	QWORD PTR 384[rsp], rdx
	mov	r15, QWORD PTR 808[rsp]
	rep stosd
	mov	QWORD PTR 368[rsp], 14
	lea	rdi, 224[rsp]
	mov	ecx, 34
	mov	QWORD PTR 512[rsp], rbp
	rep movsd
	mov	QWORD PTR 520[rsp], 3
	lea	rdi, 528[rsp]
	lea	rsi, 224[rsp]
	mov	ecx, 34
	rep movsd
	jmp	.L473
.L285:
	lea	rdi, 408[rsp]
	mov	ecx, 24
	mov	r11, r15
	movabs	rax, 7234316346693023813
	mov	QWORD PTR 376[rsp], rax
	mov	r15, QWORD PTR 808[rsp]
	movabs	rdx, 8388349483303330080
	movabs	rax, 5642820435955312928
	mov	QWORD PTR 384[rsp], rdx
	movabs	rdx, 32199620762627616
	mov	QWORD PTR 392[rsp], rax
	xor	eax, eax
	mov	QWORD PTR 400[rsp], rdx
	rep stosd
	mov	QWORD PTR 368[rsp], 31
	jmp	.L479
.L510:
	movabs	rax, 7234316346693023813
	mov	r11, r15
	mov	r15, QWORD PTR 808[rsp]
	movabs	rdx, 8386654075061559584
	mov	QWORD PTR 376[rsp], rax
	movabs	rax, 7594230521516683113
	mov	QWORD PTR 384[rsp], rdx
	mov	edx, 7629159
	jmp	.L481
.L511:
	lea	rdi, 408[rsp]
	mov	ecx, 24
	mov	r11, r15
	movabs	rax, 7234316346693023813
	mov	QWORD PTR 376[rsp], rax
	lea	rsi, 368[rsp]
	movabs	rdx, 8030050511332729120
	movabs	rax, 7451597149016319342
	mov	QWORD PTR 384[rsp], rdx
	mov	edx, 29801
	mov	r15, QWORD PTR 808[rsp]
	mov	QWORD PTR 392[rsp], rax
	xor	eax, eax
	mov	QWORD PTR 400[rsp], rdx
	rep stosd
	mov	QWORD PTR 512[rsp], r9
	lea	rdi, 224[rsp]
	mov	ecx, 34
	mov	QWORD PTR 368[rsp], 26
	rep movsd
	jmp	.L465
.L500:
	mov	r11, r15
	mov	r12, QWORD PTR 160[rsp]
	mov	r15, QWORD PTR 808[rsp]
	jmp	.L314
	.seh_endproc
	.p2align 4
	.globl	jsonDocumentDigest
	.def	jsonDocumentDigest;	.scl	2;	.type	32;	.endef
	.seh_proc	jsonDocumentDigest
jsonDocumentDigest:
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
	sub	rsp, 168
	.seh_stackalloc	168
	.seh_endprologue
	movdqu	xmm0, XMMWORD PTR 8[rcx]
	mov	rax, QWORD PTR 24[rcx]
	mov	rsi, QWORD PTR [rcx]
	movdqu	xmm1, XMMWORD PTR 32[rcx]
	movq	rbp, xmm0
	cmp	rbp, 1
	mov	QWORD PTR 136[rsp], rax
	sbb	rax, rax
	mov	QWORD PTR 112[rsp], rsi
	mov	QWORD PTR 144[rsp], rax
	mov	QWORD PTR 64[rsp], 0
	mov	QWORD PTR 72[rsp], 0
	mov	QWORD PTR 80[rsp], 0
	movaps	XMMWORD PTR 96[rsp], xmm0
	movups	XMMWORD PTR 120[rsp], xmm1
	test	rbp, rbp
	jle	.L544
	movq	r15, xmm0
	mov	ebx, 1
	xor	r12d, r12d
	xor	r9d, r9d
	movabs	rdi, -8543223828751151131
	movabs	r14, 9223372036854775807
	jmp	.L514
	.p2align 4,,10
	.p2align 3
.L523:
	mov	rax, r9
	sal	rax, 8
	add	rax, r9
	lea	r8, 1[rcx+rax]
	mov	rax, r8
	imul	rdi
	mov	rax, r8
	sar	rax, 63
	lea	r9, [rdx+r8]
	sar	r9, 29
	sub	r9, rax
	imul	rax, r9, 1000000007
	sub	r8, rax
	lea	rax, -2[rcx]
	mov	r9, r8
	cmp	rax, 1
	jbe	.L563
	sub	rcx, 4
	cmp	rcx, 1
	jbe	.L564
.L525:
	cmp	rbp, rbx
	jle	.L541
.L542:
	cmp	r15, rbx
	je	.L565
.L515:
	add	rsi, 56
	add	rbx, 1
.L514:
	mov	rdx, QWORD PTR 32[rsi]
	test	rdx, rdx
	jle	.L521
	mov	r8, QWORD PTR 40[rsi]
	lea	rcx, 120[rsp]
	call	f_documentDigestTextBody
	mov	r9, rax
	test	rax, rax
	js	.L532
.L521:
	mov	rcx, QWORD PTR [rsi]
	cmp	rcx, 1
	jne	.L523
	imul	rcx, r9, 66049
	cmp	BYTE PTR 8[rsi], 0
	je	.L524
	add	rcx, 515
.L562:
	mov	rax, rcx
	imul	rdi
	mov	rax, rcx
	sar	rax, 63
	lea	r9, [rdx+rcx]
	sar	r9, 29
	sub	r9, rax
	imul	rax, r9, 1000000007
	sub	rcx, rax
	mov	r9, rcx
	cmp	rbp, rbx
	jg	.L542
.L541:
	mov	r10, QWORD PTR 64[rsp]
	test	r10, r10
	jle	.L513
	movabs	r11, -8543223828751151131
	xor	r8d, r8d
	.p2align 4,,10
	.p2align 3
.L543:
	mov	rax, r9
	add	r8, 1
	sal	rax, 8
	lea	rcx, 255[r9+rax]
	mov	rax, rcx
	imul	r11
	mov	rax, rcx
	sar	rax, 63
	lea	r9, [rdx+rcx]
	sar	r9, 29
	sub	r9, rax
	imul	rax, r9, 1000000007
	sub	rcx, rax
	mov	r9, rcx
	cmp	r8, r10
	jne	.L543
.L513:
	mov	rcx, r12
	mov	QWORD PTR 32[rsp], r9
	call	free
	mov	rax, QWORD PTR 32[rsp]
	jmp	.L512
	.p2align 4,,10
	.p2align 3
.L565:
	mov	r10, QWORD PTR 64[rsp]
	xor	edx, edx
	xor	r8d, r8d
	mov	rcx, r10
	test	r10, r10
	jle	.L561
	.p2align 4,,10
	.p2align 3
.L516:
	mov	rax, rcx
	sub	rcx, 1
	mov	r15, QWORD PTR [r12+rcx*8]
	cmp	r15, rbx
	jne	.L566
	mov	rax, r9
	add	r8, 1
	sal	rax, 8
	lea	r11, 255[r9+rax]
	mov	rax, r11
	imul	rdi
	mov	rax, r11
	sar	rax, 63
	lea	r9, [rdx+r11]
	sar	r9, 29
	sub	r9, rax
	imul	rax, r9, 1000000007
	sub	r11, rax
	mov	r9, r11
	cmp	r10, r8
	je	.L567
	mov	edx, 1
	test	rcx, rcx
	jne	.L516
	mov	QWORD PTR 64[rsp], 0
.L561:
	mov	r15, rbp
	jmp	.L515
	.p2align 4,,10
	.p2align 3
.L563:
	mov	rdx, QWORD PTR 16[rsi]
	mov	r8, QWORD PTR 24[rsi]
	lea	rcx, 120[rsp]
	call	f_documentDigestTextBody
	mov	r9, rax
	test	rax, rax
	jns	.L525
	.p2align 4,,10
	.p2align 3
.L532:
	mov	rcx, r12
	call	free
	mov	rax, -1
.L512:
	add	rsp, 168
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
.L524:
	add	rcx, 514
	jmp	.L562
	.p2align 4,,10
	.p2align 3
.L564:
	mov	r13, QWORD PTR 48[rsi]
	lea	rax, -1[rbx]
	cmp	rax, r13
	jge	.L532
	cmp	r13, rbp
	jg	.L532
	cmp	r13, rbx
	jne	.L531
	mov	rax, r8
	sal	rax, 8
	lea	rcx, 255[r8+rax]
	jmp	.L562
	.p2align 4,,10
	.p2align 3
.L567:
	mov	QWORD PTR 64[rsp], rcx
	mov	r15, rbp
	jmp	.L515
	.p2align 4,,10
	.p2align 3
.L531:
	mov	r10, QWORD PTR 64[rsp]
	cmp	r10, r14
	je	.L532
	mov	r11, r10
	add	r11, 1
	js	.L532
	mov	r8, QWORD PTR 72[rsp]
	cmp	r11, r8
	jle	.L533
	movabs	rax, 2305843009213693948
	cmp	r11, rax
	ja	.L532
	test	r8, r8
	jle	.L534
	mov	r15, r8
	.p2align 4,,10
	.p2align 3
.L535:
	add	r15, r15
	cmp	r11, r15
	jg	.L535
	movabs	rax, 2305843009213693948
	cmp	r15, rax
	jle	.L539
	lea	rdx, 32[0+r10*8]
	mov	r15, r11
.L540:
	mov	rcx, r12
	mov	QWORD PTR 56[rsp], r8
	mov	QWORD PTR 48[rsp], r11
	mov	QWORD PTR 40[rsp], r10
	mov	QWORD PTR 32[rsp], r9
	call	realloc
	mov	rdx, rax
	test	rax, rax
	je	.L532
	mov	r8, QWORD PTR 56[rsp]
	mov	rax, r15
	mov	r12, rdx
	sub	rax, r8
	lea	rcx, [rdx+r8*8]
	xor	edx, edx
	lea	r8, 0[0+rax*8]
	call	memset
	mov	QWORD PTR 72[rsp], r15
	mov	r11, QWORD PTR 48[rsp]
	mov	r10, QWORD PTR 40[rsp]
	mov	r9, QWORD PTR 32[rsp]
.L533:
	mov	QWORD PTR 64[rsp], r11
	mov	QWORD PTR [r12+r10*8], r13
	cmp	rbx, rbp
	jge	.L541
	mov	r15, r13
	jmp	.L515
	.p2align 4,,10
	.p2align 3
.L566:
	test	dl, dl
	je	.L515
	mov	QWORD PTR 64[rsp], rax
	jmp	.L515
.L534:
	mov	r15d, 8
	mov	edx, 88
	cmp	r11, 8
	jg	.L535
	jmp	.L540
	.p2align 4,,10
	.p2align 3
.L539:
	lea	rdx, 24[0+r15*8]
	jmp	.L540
.L544:
	xor	r12d, r12d
	xor	r9d, r9d
	jmp	.L513
	.seh_endproc
	.data
	.align 32
__emutls_v.message.0:
	.quad	129
	.quad	1
	.quad	0
	.quad	0
	.section .rdata,"dr"
	.align 16
.LC2:
	.quad	0
	.quad	3
	.ident	"GCC: (MinGW-W64 x86_64-posix-seh, built by Brecht Sanders) 11.1.0"
	.def	realloc;	.scl	2;	.type	32;	.endef
	.def	memset;	.scl	2;	.type	32;	.endef
	.def	free;	.scl	2;	.type	32;	.endef
	.def	malloc;	.scl	2;	.type	32;	.endef
	.def	memcpy;	.scl	2;	.type	32;	.endef
	.def	__emutls_get_address;	.scl	2;	.type	32;	.endef
