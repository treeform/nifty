/* Frozen GCC-derived Windows AMD64 reference; see the adjacent manifest.
 * Baseline instructions are retained except documented manual edits. */
#if !defined(_WIN32) || !defined(__x86_64__)
#error "This reference requires the Windows AMD64 ABI"
#endif
	.file	"json_parser_straight.c"
	.intel_syntax noprefix
	.text
	.section .rdata,"dr"
.LC0:
	.ascii "Short Unicode escape\0"
.LC1:
	.ascii "Invalid Unicode escape\0"
	.text
	.p2align 4
	.def	jsonHex;	.scl	3;	.type	32;	.endef
	.seh_proc	jsonHex
jsonHex:
	.seh_endprologue
	mov	DWORD PTR [rdx], 0
	mov	rax, rcx
	mov	r9, QWORD PTR 16[rcx]
	mov	rcx, QWORD PTR 8[rcx]
	cmp	rcx, r9
	je	.L2
	mov	rcx, QWORD PTR [rax]
	lea	r8, 1[r9]
	mov	QWORD PTR 16[rax], r8
	movzx	ecx, BYTE PTR [rcx+r9]
	lea	r9d, -48[rcx]
	cmp	r9b, 9
	jbe	.L3
	lea	r9d, -97[rcx]
	cmp	r9b, 5
	jbe	.L4
	lea	r9d, -65[rcx]
	cmp	r9b, 5
	ja	.L5
	sub	ecx, 55
.L6:
	mov	r8d, DWORD PTR [rdx]
	sal	r8d, 4
	or	ecx, r8d
	mov	DWORD PTR [rdx], ecx
	mov	r9, QWORD PTR 16[rax]
	mov	rcx, QWORD PTR 8[rax]
	cmp	r9, rcx
	je	.L2
	mov	rcx, QWORD PTR [rax]
	lea	r8, 1[r9]
	mov	QWORD PTR 16[rax], r8
	movzx	ecx, BYTE PTR [rcx+r9]
	lea	r9d, -48[rcx]
	cmp	r9b, 9
	jbe	.L7
	lea	r9d, -97[rcx]
	cmp	r9b, 5
	jbe	.L8
	lea	r9d, -65[rcx]
	cmp	r9b, 5
	ja	.L5
	sub	ecx, 55
.L9:
	mov	r8d, DWORD PTR [rdx]
	sal	r8d, 4
	or	ecx, r8d
	mov	DWORD PTR [rdx], ecx
	mov	r9, QWORD PTR 16[rax]
	mov	rcx, QWORD PTR 8[rax]
	cmp	r9, rcx
	je	.L2
	mov	rcx, QWORD PTR [rax]
	lea	r8, 1[r9]
	mov	QWORD PTR 16[rax], r8
	movzx	ecx, BYTE PTR [rcx+r9]
	lea	r9d, -48[rcx]
	cmp	r9b, 9
	jbe	.L10
	lea	r9d, -97[rcx]
	cmp	r9b, 5
	jbe	.L11
	lea	r9d, -65[rcx]
	cmp	r9b, 5
	ja	.L5
	sub	ecx, 55
.L12:
	mov	r8d, DWORD PTR [rdx]
	sal	r8d, 4
	or	ecx, r8d
	mov	DWORD PTR [rdx], ecx
	mov	r9, QWORD PTR 16[rax]
	mov	rcx, QWORD PTR 8[rax]
	cmp	r9, rcx
	je	.L2
	mov	rcx, QWORD PTR [rax]
	lea	r8, 1[r9]
	mov	QWORD PTR 16[rax], r8
	movzx	ecx, BYTE PTR [rcx+r9]
	lea	r9d, -48[rcx]
	cmp	r9b, 9
	ja	.L16
	sub	ecx, 48
.L17:
	mov	eax, DWORD PTR [rdx]
	sal	eax, 4
	or	eax, ecx
	mov	DWORD PTR [rdx], eax
	mov	eax, 1
	ret
	.p2align 4,,10
	.p2align 3
.L3:
	sub	ecx, 48
	jmp	.L6
	.p2align 4,,10
	.p2align 3
.L7:
	sub	ecx, 48
	jmp	.L9
	.p2align 4,,10
	.p2align 3
.L10:
	sub	ecx, 48
	jmp	.L12
	.p2align 4,,10
	.p2align 3
.L16:
	lea	r9d, -97[rcx]
	cmp	r9b, 5
	ja	.L18
	sub	ecx, 87
	jmp	.L17
	.p2align 4,,10
	.p2align 3
.L4:
	sub	ecx, 87
	jmp	.L6
	.p2align 4,,10
	.p2align 3
.L8:
	sub	ecx, 87
	jmp	.L9
	.p2align 4,,10
	.p2align 3
.L11:
	sub	ecx, 87
	jmp	.L12
	.p2align 4,,10
	.p2align 3
.L18:
	lea	r9d, -65[rcx]
	cmp	r9b, 5
	ja	.L5
	sub	ecx, 55
	jmp	.L17
	.p2align 4,,10
	.p2align 3
.L2:
	mov	rdx, QWORD PTR 24[rax]
	test	rdx, rdx
	je	.L14
	cmp	QWORD PTR 8[rdx], 0
	je	.L26
.L14:
	xor	eax, eax
	ret
.L26:
	mov	QWORD PTR [rdx], rcx
	mov	rax, QWORD PTR 24[rax]
	lea	rdx, .LC0[rip]
	mov	QWORD PTR 8[rax], rdx
	xor	eax, eax
	ret
.L5:
	mov	rdx, QWORD PTR 24[rax]
	test	rdx, rdx
	je	.L14
	cmp	QWORD PTR 8[rdx], 0
	jne	.L14
	mov	QWORD PTR [rdx], r8
	mov	rax, QWORD PTR 24[rax]
	lea	rdx, .LC1[rip]
	mov	QWORD PTR 8[rax], rdx
	xor	eax, eax
	ret
	.seh_endproc
	.p2align 4
	.def	jsonVisit;	.scl	3;	.type	32;	.endef
	.seh_proc	jsonVisit
jsonVisit:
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
	mov	rax, rdx
	mov	r8, rcx
	mov	ecx, DWORD PTR [rcx]
	sal	rax, 8
	add	rax, rdx
	lea	r9d, 1[rcx]
	movabs	rdx, -8543223828751151131
	add	r9, rax
	mov	rax, r9
	mul	rdx
	shr	rdx, 29
	imul	rax, rdx, 1000000007
	mov	rdx, r9
	sub	rdx, rax
	cmp	ecx, 5
	ja	.L28
	lea	r9, .L30[rip]
	movsx	rax, DWORD PTR [r9+rcx*4]
	add	rax, r9
	jmp	rax
	.section .rdata,"dr"
	.align 4
.L30:
	.long	.L27-.L30
	.long	.L33-.L30
	.long	.L32-.L30
	.long	.L32-.L30
	.long	.L31-.L30
	.long	.L29-.L30
	.text
	.p2align 4,,10
	.p2align 3
.L31:
	mov	rdi, QWORD PTR 16[r8]
	test	rdi, rdi
	je	.L28
	mov	rsi, QWORD PTR 8[r8]
	xor	ebx, ebx
.L40:
	mov	rcx, rsi
	add	rbx, 1
	add	rsi, 32
	call	jsonVisit
	mov	rdx, rax
	cmp	rbx, rdi
	jne	.L40
.L28:
	mov	rax, rdx
	sal	rax, 8
	lea	rcx, 255[rdx+rax]
	movabs	rdx, -8543223828751151131
	mov	rax, rcx
	mul	rdx
	shr	rdx, 29
	imul	rax, rdx, 1000000007
	sub	rcx, rax
	mov	rdx, rcx
.L27:
	mov	rax, rdx
	add	rsp, 40
	pop	rbx
	pop	rsi
	pop	rdi
	pop	rbp
	ret
	.p2align 4,,10
	.p2align 3
.L32:
	mov	r9, QWORD PTR 16[r8]
	test	r9, r9
	je	.L38
	movabs	r10, -8543223828751151131
	mov	r8, QWORD PTR 8[r8]
	add	r9, r8
	sub	r9, 4
	cmp	r8, r9
	ja	.L39_tail_prep
	.p2align 4,,10
	.p2align 3
.L39_vec4:
	imul	rdx, rdx, 362470373
	mov	eax, DWORD PTR [r8]
	add	r8, 4
	movzx	ecx, al
	imul	rcx, rcx, 16974593
	add	rdx, rcx
	movzx	ecx, ah
	imul	ecx, ecx, 66049
	shr	eax, 16
	add	rdx, rcx
	movzx	ecx, al
	shr	eax, 8
	imul	ecx, ecx, 257
	add	eax, ecx
	lea	rcx, [rdx+rax]
	mov	rax, rcx
	mul	r10
	shr	rdx, 29
	imul	rax, rdx, 1000000007
	sub	rcx, rax
	mov	rdx, rcx
	cmp	r8, r9
	jbe	.L39_vec4
.L39_tail_prep:
	add	r9, 4
	cmp	r9, r8
	je	.L38
	.p2align 4,,10
	.p2align 3
.L39:
	mov	rcx, rdx
	movzx	eax, BYTE PTR [r8]
	add	r8, 1
	sal	rcx, 8
	add	rcx, rdx
	add	rcx, rax
	mov	rax, rcx
	mul	r10
	shr	rdx, 29
	imul	rax, rdx, 1000000007
	sub	rcx, rax
	mov	rdx, rcx
	cmp	r9, r8
	jne	.L39
.L38:
	mov	rcx, rdx
	sal	rcx, 8
	add	rcx, rdx
	jmp	.L51
	.p2align 4,,10
	.p2align 3
.L29:
	mov	rbx, QWORD PTR 16[r8]
	test	rbx, rbx
	je	.L28
	movabs	rsi, -8543223828751151131
	mov	rbp, QWORD PTR 8[r8]
	xor	edi, edi
	add	rbp, 16
.L43:
	mov	r9, QWORD PTR -8[rbp]
	test	r9, r9
	je	.L41
	mov	r8, QWORD PTR -16[rbp]
	add	r9, r8
	sub	r9, 4
	cmp	r8, r9
	ja	.L42_tail_prep
	.p2align 4,,10
	.p2align 3
.L42_vec4:
	imul	rdx, rdx, 362470373
	mov	eax, DWORD PTR [r8]
	add	r8, 4
	movzx	ecx, al
	imul	rcx, rcx, 16974593
	add	rdx, rcx
	movzx	ecx, ah
	imul	ecx, ecx, 66049
	shr	eax, 16
	add	rdx, rcx
	movzx	ecx, al
	shr	eax, 8
	imul	ecx, ecx, 257
	add	eax, ecx
	lea	rcx, [rdx+rax]
	mov	rax, rcx
	mul	rsi
	shr	rdx, 29
	imul	rax, rdx, 1000000007
	sub	rcx, rax
	mov	rdx, rcx
	cmp	r8, r9
	jbe	.L42_vec4
.L42_tail_prep:
	add	r9, 4
	cmp	r9, r8
	je	.L41
	.p2align 4,,10
	.p2align 3
.L42:
	mov	rcx, rdx
	movzx	eax, BYTE PTR [r8]
	add	r8, 1
	sal	rcx, 8
	add	rcx, rdx
	add	rcx, rax
	mov	rax, rcx
	mul	rsi
	shr	rdx, 29
	imul	rax, rdx, 1000000007
	mov	rdx, rcx
	sub	rdx, rax
	cmp	r9, r8
	jne	.L42
.L41:
	mov	rcx, rdx
	add	rdi, 1
	sal	rcx, 8
	add	rcx, rdx
	mov	rax, rcx
	mul	rsi
	shr	rdx, 29
	imul	rax, rdx, 1000000007
	sub	rcx, rax
	mov	rdx, rcx
	mov	rcx, rbp
	add	rbp, 48
	call	jsonVisit
	mov	rdx, rax
	cmp	rdi, rbx
	jne	.L43
	jmp	.L28
	.p2align 4,,10
	.p2align 3
.L33:
	mov	rcx, rdx
	movzx	eax, BYTE PTR 8[r8]
	sal	rcx, 8
	add	rcx, rdx
	add	rcx, rax
.L51:
	movabs	rdx, -8543223828751151131
	mov	rax, rcx
	mul	rdx
	shr	rdx, 29
	imul	rax, rdx, 1000000007
	mov	rdx, rcx
	sub	rdx, rax
	mov	rax, rdx
	add	rsp, 40
	pop	rbx
	pop	rsi
	pop	rdi
	pop	rbp
	ret
	.seh_endproc
	.section .rdata,"dr"
.LC2:
	.ascii "Allocation overflow\0"
.LC3:
	.ascii "Out of memory\0"
	.text
	.p2align 4
	.def	jsonReserve;	.scl	3;	.type	32;	.endef
	.seh_proc	jsonReserve
jsonReserve:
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
	mov	eax, 1
	mov	rdi, rdx
	mov	rdx, QWORD PTR [r8]
	mov	rbp, rcx
	mov	rsi, r8
	mov	rbx, r9
	cmp	rdx, r9
	jnb	.L52
	test	rdx, rdx
	je	.L77
	js	.L56
	.p2align 4,,10
	.p2align 3
.L57:
	add	rdx, rdx
	cmp	rbx, rdx
	jbe	.L78
	test	rdx, rdx
	jns	.L57
.L56:
	mov	rax, rbx
	mul	QWORD PTR 112[rsp]
	jo	.L79
.L61:
	mov	rdx, QWORD PTR 112[rsp]
	mov	rcx, QWORD PTR [rdi]
	imul	rdx, rbx
	test	rcx, rcx
	je	.L64
	call	realloc
.L65:
	test	rax, rax
	je	.L80
	mov	QWORD PTR [rdi], rax
	mov	eax, 1
	mov	QWORD PTR [rsi], rbx
.L52:
	add	rsp, 40
	pop	rbx
	pop	rsi
	pop	rdi
	pop	rbp
	ret
	.p2align 4,,10
	.p2align 3
.L77:
	mov	edx, 8
	cmp	r9, 8
	ja	.L57
	mov	ebx, 8
	jmp	.L61
	.p2align 4,,10
	.p2align 3
.L78:
	mov	rbx, rdx
	jmp	.L56
	.p2align 4,,10
	.p2align 3
.L64:
	mov	rcx, rdx
	call	malloc
	jmp	.L65
.L79:
	mov	rax, QWORD PTR 24[rbp]
	test	rax, rax
	je	.L76
	cmp	QWORD PTR 8[rax], 0
	je	.L81
.L76:
	xor	eax, eax
.L82:
	add	rsp, 40
	pop	rbx
	pop	rsi
	pop	rdi
	pop	rbp
	ret
.L81:
	mov	rdx, QWORD PTR 16[rbp]
	lea	rdi, .LC2[rip]
	mov	QWORD PTR [rax], rdx
	mov	rax, QWORD PTR 24[rbp]
	mov	QWORD PTR 8[rax], rdi
	xor	eax, eax
	jmp	.L52
.L80:
	mov	rax, QWORD PTR 24[rbp]
	test	rax, rax
	je	.L76
	cmp	QWORD PTR 8[rax], 0
	jne	.L76
	mov	rdx, QWORD PTR 16[rbp]
	lea	rdi, .LC3[rip]
	mov	QWORD PTR [rax], rdx
	mov	rax, QWORD PTR 24[rbp]
	mov	QWORD PTR 8[rax], rdi
	xor	eax, eax
	jmp	.L82
	.seh_endproc
	.p2align 4
	.def	jsonBytes;	.scl	3;	.type	32;	.endef
	.seh_proc	jsonBytes
jsonBytes:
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
	mov	rax, -2
	mov	r12, QWORD PTR 128[rsp]
	sub	rax, r12
	mov	rbp, r8
	mov	r8, QWORD PTR 8[rdx]
	mov	rdi, rcx
	mov	rbx, rdx
	mov	r13, r9
	cmp	r8, rax
	jbe	.L84
	mov	rax, QWORD PTR 24[rcx]
	test	rax, rax
	je	.L104
	cmp	QWORD PTR 8[rax], 0
	je	.L105
.L104:
	xor	eax, eax
	add	rsp, 40
	pop	rbx
	pop	rsi
	pop	rdi
	pop	rbp
	pop	r12
	pop	r13
	ret
	.p2align 4,,10
	.p2align 3
.L84:
	mov	rcx, QWORD PTR [rdx]
	mov	rdx, QWORD PTR 0[rbp]
	lea	rsi, 1[r8+r12]
	cmp	rsi, rdx
	jbe	.L88
	test	rdx, rdx
	je	.L106
	js	.L91
	.p2align 4,,10
	.p2align 3
.L92:
	add	rdx, rdx
	cmp	rsi, rdx
	jbe	.L107
	test	rdx, rdx
	jns	.L92
.L91:
	test	rcx, rcx
	je	.L94
	mov	rdx, rsi
	call	realloc
	mov	rcx, rax
.L95:
	test	rcx, rcx
	je	.L108
	mov	QWORD PTR 0[rbp], rsi
	mov	r8, QWORD PTR 8[rbx]
.L88:
	mov	QWORD PTR [rbx], rcx
	mov	rdx, r13
	add	rcx, r8
	mov	r8, r12
	call	memcpy
	mov	rax, QWORD PTR [rbx]
	add	r12, QWORD PTR 8[rbx]
	mov	QWORD PTR 8[rbx], r12
	mov	BYTE PTR [rax+r12], 0
	mov	eax, 1
	add	rsp, 40
	pop	rbx
	pop	rsi
	pop	rdi
	pop	rbp
	pop	r12
	pop	r13
	ret
	.p2align 4,,10
	.p2align 3
.L106:
	mov	edx, 8
	cmp	rsi, 8
	ja	.L92
	mov	esi, 8
	jmp	.L91
	.p2align 4,,10
	.p2align 3
.L105:
	mov	rdx, QWORD PTR 16[rcx]
	lea	rdi, .LC2[rip]
	mov	QWORD PTR [rax], rdx
	mov	rax, QWORD PTR 24[rcx]
	mov	QWORD PTR 8[rax], rdi
	xor	eax, eax
	add	rsp, 40
	pop	rbx
	pop	rsi
	pop	rdi
	pop	rbp
	pop	r12
	pop	r13
	ret
	.p2align 4,,10
	.p2align 3
.L107:
	mov	rsi, rdx
	jmp	.L91
	.p2align 4,,10
	.p2align 3
.L94:
	mov	rcx, rsi
	call	malloc
	mov	rcx, rax
	jmp	.L95
.L108:
	mov	rax, QWORD PTR 24[rdi]
	test	rax, rax
	je	.L104
	cmp	QWORD PTR 8[rax], 0
	jne	.L104
	mov	rdx, QWORD PTR 16[rdi]
	mov	QWORD PTR [rax], rdx
	mov	rax, QWORD PTR 24[rdi]
	lea	rdi, .LC3[rip]
	mov	QWORD PTR 8[rax], rdi
	jmp	.L104
	.seh_endproc
	.section .rdata,"dr"
.LC4:
	.ascii "\0"
.LC5:
	.ascii "Control byte in string\0"
.LC6:
	.ascii "Short escape\0"
.LC7:
	.ascii "Missing low surrogate\0"
.LC8:
	.ascii "Invalid low surrogate\0"
.LC9:
	.ascii "Unpaired low surrogate\0"
.LC10:
	.ascii "Invalid escape\0"
.LC11:
	.ascii "Invalid UTF-8 leading byte\0"
.LC12:
	.ascii "Short UTF-8 sequence\0"
.LC13:
	.ascii "Invalid UTF-8 continuation\0"
.LC14:
	.ascii "Invalid UTF-8 scalar\0"
.LC15:
	.ascii "Unterminated string\0"
	.p2align 4
.Ljs_ctrl:
	.byte 32,32,32,32,32,32,32,32,32,32,32,32,32,32,32,32
.Ljs_quote:
	.byte 34,34,34,34,34,34,34,34,34,34,34,34,34,34,34,34
.Ljs_slash:
	.byte 92,92,92,92,92,92,92,92,92,92,92,92,92,92,92,92
	.text
	.p2align 4
	.def	jsonString;	.scl	3;	.type	32;	.endef
	.seh_proc	jsonString
jsonString:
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
	sub	rsp, 88
	.seh_stackalloc	88
	.seh_endprologue
	mov	rax, QWORD PTR 16[rcx]
	mov	r8, QWORD PTR 8[rcx]
	mov	QWORD PTR 72[rsp], 0
	mov	r13, rdx
	lea	rdx, 1[rax]
	mov	r12, rcx
	mov	QWORD PTR 16[rcx], rdx
	cmp	rdx, r8
	jnb	.L110
	lea	rsi, 63[rsp]
	lea	rbx, .L121[rip]
	movabs	rdi, 288230376151719937
.L154:
	mov	r10, QWORD PTR [r12]
	lea	r9, [r10+rdx]
	mov	r11, rdx
	mov	rax, r8
	sub	rax, r11
	cmp	rax, 16
	jb	.Ljs_ascii_tail
	movdqu	xmm3, XMMWORD PTR .Ljs_ctrl[rip]
	movdqu	xmm4, XMMWORD PTR .Ljs_quote[rip]
	movdqu	xmm5, XMMWORD PTR .Ljs_slash[rip]
.Ljs_ascii_vec:
	movdqu	xmm0, XMMWORD PTR [r10+r11]
	movdqa	xmm1, xmm3
	pcmpgtb	xmm1, xmm0
	movdqa	xmm2, xmm0
	pcmpeqb	xmm2, xmm4
	por	xmm1, xmm2
	movdqa	xmm2, xmm0
	pcmpeqb	xmm2, xmm5
	por	xmm1, xmm2
	pmovmskb	ecx, xmm1
	test	ecx, ecx
	jnz	.Ljs_ascii_hit
	add	r11, 16
	mov	rax, r8
	sub	rax, r11
	cmp	rax, 16
	jae	.Ljs_ascii_vec
.Ljs_ascii_tail:
	cmp	r11, r8
	jae	.Ljs_ascii_flush
	movzx	eax, BYTE PTR [r10+r11]
	cmp	al, 34
	je	.Ljs_ascii_flush
	cmp	al, 92
	je	.Ljs_ascii_flush
	sub	eax, 32
	cmp	al, 95
	ja	.Ljs_ascii_flush
	add	r11, 1
	jmp	.Ljs_ascii_tail
.Ljs_ascii_hit:
	bsf	ecx, ecx
	add	r11, rcx
.Ljs_ascii_flush:
	sub	r11, rdx
	jz	.Ljs_single_char
	add	rdx, r11
	mov	QWORD PTR 16[r12], rdx
	mov	QWORD PTR 32[rsp], r11
	lea	r8, 72[rsp]
	mov	rdx, r13
	mov	rcx, r12
	call	jsonBytes
	test	al, al
	je	.L208
	mov	rdx, QWORD PTR 16[r12]
	mov	r8, QWORD PTR 8[r12]
	cmp	rdx, r8
	jnb	.L110
	mov	r10, QWORD PTR [r12]
	cmp	BYTE PTR [r10+rdx], 34
	jne	.Ljs_after_run
	add	rdx, 1
	mov	QWORD PTR 16[r12], rdx
	mov	eax, 1
	jmp	.L109
.Ljs_after_run:
	lea	r9, [r10+rdx]
.Ljs_single_char:
	lea	rcx, 1[rdx]
	mov	QWORD PTR 16[r12], rcx
	movzx	eax, BYTE PTR [r9]
	mov	BYTE PTR 63[rsp], al
	cmp	al, 34
	je	.L209
	cmp	al, 31
	jbe	.L210
	cmp	al, 92
	je	.L211
	test	al, al
	js	.L212
.L127:
	mov	QWORD PTR 32[rsp], 1
	mov	r9, rsi
.L207:
	lea	r8, 72[rsp]
	mov	rdx, r13
	mov	rcx, r12
	call	jsonBytes
	test	al, al
	je	.L208
	mov	rdx, QWORD PTR 16[r12]
	mov	r8, QWORD PTR 8[r12]
	cmp	rdx, r8
	jb	.L154
.L110:
	mov	rcx, QWORD PTR 24[r12]
	xor	eax, eax
	test	rcx, rcx
	je	.L109
	cmp	QWORD PTR 8[rcx], 0
	jne	.L109
	mov	QWORD PTR [rcx], rdx
	mov	rdx, QWORD PTR 24[r12]
	lea	rdi, .LC15[rip]
	mov	QWORD PTR 8[rdx], rdi
	jmp	.L109
	.p2align 4,,10
	.p2align 3
.L211:
	cmp	rcx, r8
	je	.L213
	add	rdx, 2
	mov	QWORD PTR 16[r12], rdx
	movzx	eax, BYTE PTR [r10+rcx]
	mov	BYTE PTR 63[rsp], al
	cmp	al, 92
	jbe	.L214
	sub	eax, 98
	cmp	al, 19
	ja	.L119
	movzx	eax, al
	movsx	rax, DWORD PTR [rbx+rax*4]
	add	rax, rbx
	jmp	rax
	.section .rdata,"dr"
	.align 4
.L121:
	.long	.L126-.L121
	.long	.L119-.L121
	.long	.L119-.L121
	.long	.L119-.L121
	.long	.L125-.L121
	.long	.L119-.L121
	.long	.L119-.L121
	.long	.L119-.L121
	.long	.L119-.L121
	.long	.L119-.L121
	.long	.L119-.L121
	.long	.L119-.L121
	.long	.L124-.L121
	.long	.L119-.L121
	.long	.L119-.L121
	.long	.L119-.L121
	.long	.L123-.L121
	.long	.L119-.L121
	.long	.L122-.L121
	.long	.L120-.L121
	.text
	.p2align 4,,10
	.p2align 3
.L214:
	cmp	al, 33
	ja	.L215
.L119:
	mov	rax, QWORD PTR 24[r12]
	test	rax, rax
	je	.L208
	cmp	QWORD PTR 8[rax], 0
	je	.L216
	.p2align 4,,10
	.p2align 3
.L208:
	xor	eax, eax
.L109:
	add	rsp, 88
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
.L215:
	sub	eax, 34
	bt	rdi, rax
	jnc	.L119
	jmp	.L127
	.p2align 4,,10
	.p2align 3
.L212:
	lea	r11d, 62[rax]
	cmp	r11b, 29
	jbe	.L217
	lea	r11d, 32[rax]
	cmp	r11b, 15
	jbe	.L218
	lea	r11d, 16[rax]
	cmp	r11b, 4
	ja	.L146
	and	eax, 7
	mov	r14d, 4
	mov	ebp, 65536
	mov	r15d, 3
	mov	r11d, 3
.L144:
	sub	r8, rcx
	cmp	r8, r15
	jb	.L219
	lea	r8, 2[rdx]
	mov	QWORD PTR 16[r12], r8
	movzx	ecx, BYTE PTR [r10+rcx]
	mov	r15d, ecx
	and	r15d, -64
	cmp	r15b, -128
	jne	.L148
	sal	eax, 6
	and	ecx, 63
	or	ecx, eax
	cmp	r11d, 1
	je	.L149
	lea	r15, 3[rdx]
	mov	QWORD PTR 16[r12], r15
	movzx	eax, BYTE PTR [r10+r8]
	mov	r8d, eax
	and	r8d, -64
	cmp	r8b, -128
	jne	.L156
	sal	ecx, 6
	and	eax, 63
	or	eax, ecx
	cmp	r11d, 3
	jne	.L157
	lea	r8, 4[rdx]
	mov	QWORD PTR 16[r12], r8
	movzx	edx, BYTE PTR [r10+r15]
	mov	ecx, edx
	and	ecx, -64
	cmp	cl, -128
	jne	.L148
	sal	eax, 6
	and	edx, 63
	or	eax, edx
.L150:
	cmp	ebp, eax
	ja	.L152
	cmp	eax, 1114111
	ja	.L152
	sub	eax, 55296
	cmp	eax, 2047
	jbe	.L152
.L153:
	mov	QWORD PTR 32[rsp], r14
	jmp	.L207
	.p2align 4,,10
	.p2align 3
.L218:
	and	eax, 15
	mov	r14d, 3
	mov	ebp, 2048
	mov	r15d, 2
	mov	r11d, 2
	jmp	.L144
.L156:
	mov	r8, r15
.L148:
	mov	rax, QWORD PTR 24[r12]
	test	rax, rax
	je	.L208
	cmp	QWORD PTR 8[rax], 0
	jne	.L208
	mov	QWORD PTR [rax], r8
	mov	rax, QWORD PTR 24[r12]
	lea	rdi, .LC13[rip]
	mov	QWORD PTR 8[rax], rdi
	xor	eax, eax
	jmp	.L109
	.p2align 4,,10
	.p2align 3
.L217:
	and	eax, 31
	mov	r14d, 2
	mov	ebp, 128
	mov	r15d, 1
	mov	r11d, 1
	jmp	.L144
	.p2align 4,,10
	.p2align 3
.L126:
	mov	BYTE PTR 63[rsp], 8
	jmp	.L127
	.p2align 4,,10
	.p2align 3
.L125:
	mov	BYTE PTR 63[rsp], 12
	jmp	.L127
	.p2align 4,,10
	.p2align 3
.L124:
	mov	BYTE PTR 63[rsp], 10
	jmp	.L127
	.p2align 4,,10
	.p2align 3
.L123:
	mov	BYTE PTR 63[rsp], 13
	jmp	.L127
	.p2align 4,,10
	.p2align 3
.L122:
	mov	BYTE PTR 63[rsp], 9
	jmp	.L127
	.p2align 4,,10
	.p2align 3
.L120:
	lea	rdx, 64[rsp]
	mov	rcx, r12
	call	jsonHex
	test	al, al
	je	.L208
	mov	eax, DWORD PTR 64[rsp]
	lea	r10d, -55296[rax]
	cmp	r10d, 1023
	ja	.L130
	mov	rax, QWORD PTR 16[r12]
	mov	rdx, QWORD PTR 8[r12]
	sub	rdx, rax
	cmp	rdx, 1
	jbe	.L131
	mov	rdx, QWORD PTR [r12]
	cmp	BYTE PTR [rdx+rax], 92
	jne	.L131
	cmp	BYTE PTR 1[rdx+rax], 117
	jne	.L131
	add	rax, 2
	lea	r11, 68[rsp]
	mov	rcx, r12
	mov	QWORD PTR 16[r12], rax
	mov	rdx, r11
	call	jsonHex
	test	al, al
	je	.L208
	mov	eax, DWORD PTR 68[rsp]
	lea	edx, -56320[rax]
	cmp	edx, 1023
	ja	.L220
	sal	r10d, 10
	lea	eax, 9216[rax+r10]
.L136:
	mov	ecx, eax
	xor	edx, edx
	shr	ecx, 18
	or	ecx, -16
	mov	dl, cl
	mov	ecx, eax
	shr	ecx, 12
	and	ecx, 63
	or	ecx, -128
	mov	dh, cl
	mov	ecx, eax
	and	eax, 63
	shr	ecx, 6
	movzx	edx, dx
	or	al, -128
	and	ecx, 63
	sal	eax, 24
	or	cl, -128
	sal	ecx, 16
	or	edx, ecx
	or	eax, edx
	mov	DWORD PTR 68[rsp], eax
	mov	eax, 4
	.p2align 4,,10
	.p2align 3
.L140:
	mov	QWORD PTR 32[rsp], rax
	mov	r9, r11
	jmp	.L207
.L209:
	mov	QWORD PTR 32[rsp], 0
	lea	r9, .LC4[rip]
	mov	rdx, r13
	mov	rcx, r12
	lea	r8, 72[rsp]
	call	jsonBytes
	jmp	.L109
.L210:
	mov	rax, QWORD PTR 24[r12]
	test	rax, rax
	je	.L208
	cmp	QWORD PTR 8[rax], 0
	jne	.L208
	mov	QWORD PTR [rax], rcx
	mov	rax, QWORD PTR 24[r12]
	lea	rdi, .LC5[rip]
	mov	QWORD PTR 8[rax], rdi
	xor	eax, eax
	jmp	.L109
.L130:
	lea	edx, -56320[rax]
	cmp	edx, 1023
	jbe	.L221
	cmp	eax, 127
	ja	.L139
	mov	BYTE PTR 68[rsp], al
	lea	r11, 68[rsp]
	mov	eax, 1
	jmp	.L140
.L216:
	mov	QWORD PTR [rax], rdx
	mov	rax, QWORD PTR 24[r12]
	lea	rdi, .LC10[rip]
	mov	QWORD PTR 8[rax], rdi
	jmp	.L208
.L149:
	cmp	ebp, ecx
	jbe	.L153
.L152:
	mov	rax, QWORD PTR 24[r12]
	test	rax, rax
	je	.L208
	cmp	QWORD PTR 8[rax], 0
	jne	.L208
	mov	QWORD PTR [rax], r8
	mov	rax, QWORD PTR 24[r12]
	lea	rdi, .LC14[rip]
	mov	QWORD PTR 8[rax], rdi
	xor	eax, eax
	jmp	.L109
	.p2align 4,,10
	.p2align 3
.L139:
	mov	ecx, eax
	mov	edx, eax
	and	ecx, 63
	shr	edx, 6
	or	ecx, -128
	cmp	eax, 2047
	ja	.L141
	xor	eax, eax
	or	edx, -64
	lea	r11, 68[rsp]
	mov	al, dl
	mov	ah, cl
	mov	WORD PTR 68[rsp], ax
	mov	eax, 2
	jmp	.L140
.L157:
	mov	r8, r15
	jmp	.L150
.L213:
	mov	rax, QWORD PTR 24[r12]
	test	rax, rax
	je	.L208
	cmp	QWORD PTR 8[rax], 0
	jne	.L208
	mov	QWORD PTR [rax], r8
	mov	rax, QWORD PTR 24[r12]
	lea	rdi, .LC6[rip]
	mov	QWORD PTR 8[rax], rdi
	xor	eax, eax
	jmp	.L109
.L219:
	mov	rax, QWORD PTR 24[r12]
	test	rax, rax
	je	.L208
	cmp	QWORD PTR 8[rax], 0
	jne	.L208
	mov	QWORD PTR [rax], rcx
	mov	rax, QWORD PTR 24[r12]
	lea	rdi, .LC12[rip]
	mov	QWORD PTR 8[rax], rdi
	xor	eax, eax
	jmp	.L109
.L141:
	mov	r8d, eax
	and	edx, 63
	shr	r8d, 12
	or	edx, -128
	cmp	eax, 65535
	ja	.L222
	xor	eax, eax
	or	r8d, -32
	mov	BYTE PTR 70[rsp], cl
	lea	r11, 68[rsp]
	mov	al, r8b
	mov	ah, dl
	mov	WORD PTR 68[rsp], ax
	mov	eax, 3
	jmp	.L140
.L146:
	mov	rax, QWORD PTR 24[r12]
	test	rax, rax
	je	.L208
	cmp	QWORD PTR 8[rax], 0
	jne	.L208
	mov	QWORD PTR [rax], rcx
	mov	rax, QWORD PTR 24[r12]
	lea	rdi, .LC11[rip]
	mov	QWORD PTR 8[rax], rdi
	xor	eax, eax
	jmp	.L109
.L131:
	mov	rdx, QWORD PTR 24[r12]
	test	rdx, rdx
	je	.L208
	cmp	QWORD PTR 8[rdx], 0
	jne	.L208
	mov	QWORD PTR [rdx], rax
	mov	rax, QWORD PTR 24[r12]
	lea	rdi, .LC7[rip]
	mov	QWORD PTR 8[rax], rdi
	jmp	.L208
.L220:
	mov	rax, QWORD PTR 24[r12]
	test	rax, rax
	je	.L208
	cmp	QWORD PTR 8[rax], 0
	jne	.L208
	mov	rdx, QWORD PTR 16[r12]
	lea	rdi, .LC8[rip]
	mov	QWORD PTR [rax], rdx
	mov	rax, QWORD PTR 24[r12]
	mov	QWORD PTR 8[rax], rdi
	jmp	.L208
.L221:
	mov	rax, QWORD PTR 24[r12]
	test	rax, rax
	je	.L208
	cmp	QWORD PTR 8[rax], 0
	jne	.L208
	mov	rdx, QWORD PTR 16[r12]
	lea	rdi, .LC9[rip]
	mov	QWORD PTR [rax], rdx
	mov	rax, QWORD PTR 24[r12]
	mov	QWORD PTR 8[rax], rdi
	jmp	.L208
.L222:
	lea	r11, 68[rsp]
	jmp	.L136
	.seh_endproc
	.p2align 4
	.globl	jsonDrop
	.def	jsonDrop;	.scl	2;	.type	32;	.endef
	.seh_proc	jsonDrop
jsonDrop:
	push	rdi
	.seh_pushreg	rdi
	push	rsi
	.seh_pushreg	rsi
	push	rbx
	.seh_pushreg	rbx
	sub	rsp, 32
	.seh_stackalloc	32
	.seh_endprologue
	mov	eax, DWORD PTR [rcx]
	lea	edx, -2[rax]
	mov	rbx, rcx
	cmp	edx, 1
	jbe	.L229
	cmp	eax, 4
	je	.L233
	cmp	eax, 5
	jne	.L225
	cmp	QWORD PTR 16[rcx], 0
	je	.L229
	xor	esi, esi
	xor	edi, edi
.L230:
	mov	rax, QWORD PTR 8[rbx]
	add	rdi, 1
	mov	rcx, QWORD PTR [rax+rsi]
	call	free
	mov	rcx, QWORD PTR 8[rbx]
	add	rcx, rsi
	add	rsi, 48
	add	rcx, 16
	call	jsonDrop
	cmp	QWORD PTR 16[rbx], rdi
	ja	.L230
	.p2align 4,,10
	.p2align 3
.L229:
	mov	rcx, QWORD PTR 8[rbx]
	call	free
.L225:
	mov	QWORD PTR [rbx], 0
	mov	QWORD PTR 8[rbx], 0
	mov	QWORD PTR 16[rbx], 0
	mov	QWORD PTR 24[rbx], 0
	add	rsp, 32
	pop	rbx
	pop	rsi
	pop	rdi
	ret
	.p2align 4,,10
	.p2align 3
.L233:
	cmp	QWORD PTR 16[rcx], 0
	je	.L229
	xor	esi, esi
.L228:
	mov	rcx, rsi
	add	rsi, 1
	sal	rcx, 5
	add	rcx, QWORD PTR 8[rbx]
	call	jsonDrop
	cmp	QWORD PTR 16[rbx], rsi
	ja	.L228
	jmp	.L229
	.seh_endproc
	.section .rdata,"dr"
.LC16:
	.ascii "null\0"
.LC17:
	.ascii "true\0"
.LC18:
	.ascii "false\0"
.LC19:
	.ascii "Expected JSON value\0"
.LC20:
	.ascii "Expected number digit\0"
.LC21:
	.ascii "Expected fraction digit\0"
.LC22:
	.ascii "Expected exponent digit\0"
.LC23:
	.ascii "JSON nesting depth exceeded\0"
.LC24:
	.ascii "Expected object key\0"
.LC25:
	.ascii "Expected colon\0"
.LC26:
	.ascii "Unclosed container\0"
	.align 8
.LC27:
	.ascii "Expected comma or closing delimiter\0"
.LC28:
	.ascii "Invalid JSON value\0"
.LC29:
	.ascii "Invalid literal\0"
	.text
	.p2align 4
	.def	jsonValue;	.scl	3;	.type	32;	.endef
	.seh_proc	jsonValue
jsonValue:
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
	add	rsp, -128
	.seh_stackalloc	128
	.seh_endprologue
	mov	rbx, QWORD PTR 16[rcx]
	mov	rdi, rdx
	mov	rdx, QWORD PTR 8[rcx]
	mov	r12, rcx
	cmp	rbx, rdx
	jnb	.L235
	movabs	r9, -4294977025
	mov	rax, QWORD PTR [rcx]
	.p2align 4,,10
	.p2align 3
.L238:
	movzx	esi, BYTE PTR [rax+rbx]
	lea	rcx, [rax+rbx]
	cmp	sil, 32
	jbe	.L371
.L236:
	cmp	sil, 34
	je	.L372
	cmp	sil, 123
	ja	.L244
	cmp	sil, 90
	jbe	.L373
	lea	eax, -91[rsi]
	cmp	al, 32
	ja	.L244
	lea	r9, .L249[rip]
	movzx	eax, al
	movsx	rax, DWORD PTR [r9+rax*4]
	add	rax, r9
	jmp	rax
	.section .rdata,"dr"
	.align 4
.L249:
	.long	.L248-.L249
	.long	.L244-.L249
	.long	.L244-.L249
	.long	.L244-.L249
	.long	.L244-.L249
	.long	.L244-.L249
	.long	.L244-.L249
	.long	.L244-.L249
	.long	.L244-.L249
	.long	.L244-.L249
	.long	.L244-.L249
	.long	.L321-.L249
	.long	.L244-.L249
	.long	.L244-.L249
	.long	.L244-.L249
	.long	.L244-.L249
	.long	.L244-.L249
	.long	.L244-.L249
	.long	.L244-.L249
	.long	.L251-.L249
	.long	.L244-.L249
	.long	.L244-.L249
	.long	.L244-.L249
	.long	.L244-.L249
	.long	.L244-.L249
	.long	.L250-.L249
	.long	.L244-.L249
	.long	.L244-.L249
	.long	.L244-.L249
	.long	.L244-.L249
	.long	.L244-.L249
	.long	.L244-.L249
	.long	.L248-.L249
	.text
	.p2align 4,,10
	.p2align 3
.L371:
	bt	r9, rsi
	jc	.L237
	add	rbx, 1
	mov	QWORD PTR 16[r12], rbx
	cmp	rbx, rdx
	jne	.L238
.L239:
	mov	rax, QWORD PTR 24[r12]
	test	rax, rax
	je	.L370
	cmp	QWORD PTR 8[rax], 0
	je	.L374
	.p2align 4,,10
	.p2align 3
.L370:
	xor	eax, eax
.L234:
	sub	rsp, -128
	pop	rbx
	pop	rsi
	pop	rdi
	pop	rbp
	pop	r12
	pop	r13
	pop	r14
	ret
.L373:
	cmp	sil, 45
	je	.L246
	.p2align 4,,10
	.p2align 3
.L237:
	sub	esi, 48
	cmp	sil, 9
	jbe	.L375
.L244:
	mov	rax, QWORD PTR 24[r12]
	test	rax, rax
	je	.L370
	cmp	QWORD PTR 8[rax], 0
	jne	.L370
	mov	QWORD PTR [rax], rbx
	mov	rax, QWORD PTR 24[r12]
	lea	rdi, .LC28[rip]
	mov	QWORD PTR 8[rax], rdi
	xor	eax, eax
	jmp	.L234
	.p2align 4,,10
	.p2align 3
.L235:
	je	.L239
	mov	rax, QWORD PTR [rcx]
	lea	rcx, [rax+rbx]
	movzx	esi, BYTE PTR [rcx]
	jmp	.L236
	.p2align 4,,10
	.p2align 3
.L375:
	mov	rcx, QWORD PTR 16[r12]
.L253:
	cmp	rcx, rdx
	jb	.L376
.L254:
	mov	rax, QWORD PTR 24[r12]
	test	rax, rax
	je	.L370
	cmp	QWORD PTR 8[rax], 0
	jne	.L370
	mov	QWORD PTR [rax], rcx
	mov	rax, QWORD PTR 24[r12]
	lea	rdi, .LC20[rip]
	mov	QWORD PTR 8[rax], rdi
	xor	eax, eax
	jmp	.L234
	.p2align 4,,10
	.p2align 3
.L248:
	cmp	r8d, 512
	je	.L377
	xor	eax, eax
	cmp	sil, 123
	sete	al
	add	eax, 4
	mov	DWORD PTR [rdi], eax
	mov	rax, QWORD PTR 16[r12]
	mov	r9, QWORD PTR 8[r12]
	add	rax, 1
	mov	QWORD PTR 16[r12], rax
	cmp	r9, rax
	jbe	.L273
	movabs	r10, -4294977025
	mov	rcx, QWORD PTR [r12]
	.p2align 4,,10
	.p2align 3
.L275:
	movzx	edx, BYTE PTR [rcx+rax]
	cmp	dl, 32
	jbe	.L378
.L274:
	cmp	sil, 123
	mov	ebp, 125
	mov	edx, 93
	cmovne	ebp, edx
	cmp	r9, rax
	jbe	.L280
	cmp	BYTE PTR [rcx+rax], bpl
	jne	.L280
	add	rax, 1
	mov	QWORD PTR 16[r12], rax
	mov	eax, 1
	jmp	.L234
	.p2align 4,,10
	.p2align 3
.L251:
	mov	ebp, 4
	lea	r9, .LC16[rip]
.L252:
	sub	rdx, rbx
	cmp	rdx, rbp
	jb	.L307
	mov	r8, rbp
	mov	rdx, r9
	call	memcmp
	test	eax, eax
	jne	.L307
	add	rbp, rbx
	mov	eax, 1
	mov	QWORD PTR 16[r12], rbp
	cmp	sil, 110
	je	.L234
	cmp	sil, 116
	mov	DWORD PTR [rdi], 1
	sete	BYTE PTR 8[rdi]
	sub	rsp, -128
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
.L378:
	bt	r10, rdx
	jc	.L274
	add	rax, 1
	mov	QWORD PTR 16[r12], rax
	cmp	r9, rax
	ja	.L275
.L273:
	mov	ebp, 125
	cmp	sil, 123
	je	.L280
	mov	ebp, 93
.L280:
	movabs	r13, -4294977025
	lea	ebx, 1[r8]
	.p2align 4,,10
	.p2align 3
.L305:
	mov	QWORD PTR 80[rsp], 0
	mov	QWORD PTR 88[rsp], 0
	mov	QWORD PTR 96[rsp], 0
	mov	QWORD PTR 104[rsp], 0
	mov	QWORD PTR 112[rsp], 0
	mov	QWORD PTR 120[rsp], 0
	cmp	sil, 123
	jne	.L281
	mov	rax, QWORD PTR 16[r12]
	cmp	rax, r9
	je	.L282
	mov	rdx, QWORD PTR [r12]
	cmp	BYTE PTR [rdx+rax], 34
	jne	.L282
	lea	rdx, 80[rsp]
	mov	rcx, r12
	call	jsonString
	test	al, al
	je	.L286
	mov	rax, QWORD PTR 16[r12]
	mov	rcx, QWORD PTR 8[r12]
	cmp	rax, rcx
	jnb	.L379
	mov	r8, QWORD PTR [r12]
	.p2align 4,,10
	.p2align 3
.L291:
	movzx	edx, BYTE PTR [r8+rax]
	cmp	dl, 32
	jbe	.L380
.L289:
	cmp	dl, 58
	jne	.L290
	add	rax, 1
	lea	r14, 96[rsp]
	mov	r8d, ebx
	mov	rcx, r12
	mov	QWORD PTR 16[r12], rax
	mov	rdx, r14
	call	jsonValue
	test	al, al
	je	.L318
	mov	rax, QWORD PTR 8[rdi]
	lea	rdx, 72[rsp]
	lea	r8, 24[rdi]
	mov	rcx, r12
	mov	QWORD PTR 72[rsp], rax
	mov	rax, QWORD PTR 16[rdi]
	mov	QWORD PTR 32[rsp], 48
	lea	r9, 1[rax]
	call	jsonReserve
	test	al, al
	je	.L381
	mov	rdx, QWORD PTR 16[rdi]
	mov	rax, QWORD PTR 72[rsp]
	movdqa	xmm2, XMMWORD PTR 80[rsp]
	movdqa	xmm3, XMMWORD PTR 96[rsp]
	lea	rcx, 1[rdx]
	lea	rdx, [rdx+rdx*2]
	movdqa	xmm4, XMMWORD PTR 112[rsp]
	mov	QWORD PTR 8[rdi], rax
	sal	rdx, 4
	mov	QWORD PTR 16[rdi], rcx
	add	rax, rdx
	movups	XMMWORD PTR [rax], xmm2
	movups	XMMWORD PTR 16[rax], xmm3
	movups	XMMWORD PTR 32[rax], xmm4
.L297:
	mov	rax, QWORD PTR 16[r12]
	mov	r9, QWORD PTR 8[r12]
	cmp	rax, r9
	jnb	.L299
	mov	rcx, QWORD PTR [r12]
	jmp	.L301
	.p2align 4,,10
	.p2align 3
.L364:
	add	rax, 1
	bt	r13, rdx
	jc	.L300
	mov	QWORD PTR 16[r12], rax
	cmp	rax, r9
	je	.L302
.L301:
	movzx	edx, BYTE PTR [rcx+rax]
	lea	r8, [rcx+rax]
	cmp	dl, 32
	jbe	.L364
.L369:
	add	rax, 1
.L300:
	mov	QWORD PTR 16[r12], rax
	movzx	r8d, BYTE PTR [r8]
	mov	rdx, rax
	cmp	r8b, bpl
	je	.L328
	cmp	r8b, 44
	je	.L368
	jmp	.L303
	.p2align 4,,10
	.p2align 3
.L382:
	bt	r13, rax
	jc	.L305
	add	rdx, 1
	mov	QWORD PTR 16[r12], rdx
.L368:
	cmp	rdx, r9
	jnb	.L305
	movzx	eax, BYTE PTR [rcx+rdx]
	cmp	al, 32
	ja	.L305
	jmp	.L382
	.p2align 4,,10
	.p2align 3
.L380:
	bt	r13, rdx
	jc	.L290
	add	rax, 1
	mov	QWORD PTR 16[r12], rax
	cmp	rax, rcx
	jne	.L291
.L290:
	mov	rcx, QWORD PTR 80[rsp]
	call	free
	mov	rax, QWORD PTR 24[r12]
	test	rax, rax
	je	.L370
	cmp	QWORD PTR 8[rax], 0
	jne	.L370
	mov	rdx, QWORD PTR 16[r12]
	lea	rdi, .LC25[rip]
	mov	QWORD PTR [rax], rdx
	mov	rax, QWORD PTR 24[r12]
	mov	QWORD PTR 8[rax], rdi
	xor	eax, eax
	jmp	.L234
	.p2align 4,,10
	.p2align 3
.L299:
	je	.L302
	mov	rcx, QWORD PTR [r12]
	lea	r8, [rcx+rax]
	jmp	.L369
	.p2align 4,,10
	.p2align 3
.L281:
	lea	r14, 96[rsp]
	mov	r8d, ebx
	mov	rcx, r12
	mov	rdx, r14
	call	jsonValue
	test	al, al
	je	.L318
	mov	rax, QWORD PTR 8[rdi]
	lea	rdx, 72[rsp]
	lea	r8, 24[rdi]
	mov	rcx, r12
	mov	QWORD PTR 72[rsp], rax
	mov	rax, QWORD PTR 16[rdi]
	mov	QWORD PTR 32[rsp], 32
	lea	r9, 1[rax]
	call	jsonReserve
	test	al, al
	je	.L383
	mov	rdx, QWORD PTR 16[rdi]
	mov	rax, QWORD PTR 72[rsp]
	movdqa	xmm0, XMMWORD PTR 96[rsp]
	movdqa	xmm1, XMMWORD PTR 112[rsp]
	lea	rcx, 1[rdx]
	sal	rdx, 5
	mov	QWORD PTR 8[rdi], rax
	add	rax, rdx
	mov	QWORD PTR 16[rdi], rcx
	movups	XMMWORD PTR [rax], xmm0
	movups	XMMWORD PTR 16[rax], xmm1
	jmp	.L297
	.p2align 4,,10
	.p2align 3
.L307:
	mov	rax, QWORD PTR 24[r12]
	test	rax, rax
	je	.L370
	cmp	QWORD PTR 8[rax], 0
	jne	.L370
	mov	QWORD PTR [rax], rbx
	mov	rax, QWORD PTR 24[r12]
	lea	rdi, .LC29[rip]
	mov	QWORD PTR 8[rax], rdi
	jmp	.L370
.L379:
	je	.L290
	mov	rdx, QWORD PTR [r12]
	movzx	edx, BYTE PTR [rdx+rax]
	jmp	.L289
.L372:
	lea	rdx, 8[rdi]
	mov	rcx, r12
	mov	DWORD PTR [rdi], 3
	sub	rsp, -128
	pop	rbx
	pop	rsi
	pop	rdi
	pop	rbp
	pop	r12
	pop	r13
	pop	r14
	jmp	jsonString
.L318:
	mov	rcx, QWORD PTR 80[rsp]
	call	free
	mov	rcx, r14
	call	jsonDrop
	xor	eax, eax
	jmp	.L234
.L376:
	movzx	r8d, BYTE PTR [rax+rcx]
	lea	r9d, -48[r8]
	cmp	r9b, 9
	ja	.L254
	cmp	r8b, 48
	je	.L384
	add	rcx, 1
.L259:
	mov	QWORD PTR 16[r12], rcx
	cmp	rcx, rdx
	jne	.L313
.L266:
	mov	DWORD PTR [rdi], 2
	mov	rax, QWORD PTR 16[r12]
	lea	rdx, 8[rdi]
	mov	rcx, r12
	mov	QWORD PTR 80[rsp], 0
	lea	r8, 80[rsp]
	sub	rax, rbx
	add	rbx, QWORD PTR [r12]
	mov	QWORD PTR 32[rsp], rax
	mov	r9, rbx
	call	jsonBytes
	sub	rsp, -128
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
.L313:
	movzx	esi, BYTE PTR [rax+rcx]
	lea	r9, 1[rcx]
	lea	r8d, -48[rsi]
	cmp	r8b, 9
	jbe	.L322
.L258:
	cmp	rcx, rdx
	jnb	.L266
	cmp	BYTE PTR [rax+rcx], 46
	je	.L385
.L261:
	movzx	r8d, BYTE PTR [rax+rcx]
	and	r8d, -33
	cmp	r8b, 69
	jne	.L266
	lea	r8, 1[rcx]
	mov	QWORD PTR 16[r12], r8
	cmp	r8, rdx
	jb	.L386
.L267:
	mov	rax, QWORD PTR 24[r12]
	test	rax, rax
	je	.L370
	cmp	QWORD PTR 8[rax], 0
	jne	.L370
	mov	QWORD PTR [rax], r8
	mov	rax, QWORD PTR 24[r12]
	lea	rdi, .LC22[rip]
	mov	QWORD PTR 8[rax], rdi
	xor	eax, eax
	jmp	.L234
	.p2align 4,,10
	.p2align 3
.L246:
	lea	rcx, 1[rbx]
	mov	QWORD PTR 16[r12], rcx
	jmp	.L253
.L374:
	mov	QWORD PTR [rax], rdx
	mov	rax, QWORD PTR 24[r12]
	lea	rdi, .LC19[rip]
	mov	QWORD PTR 8[rax], rdi
	xor	eax, eax
	jmp	.L234
.L321:
	mov	ebp, 5
	lea	r9, .LC18[rip]
	jmp	.L252
.L250:
	mov	ebp, 4
	lea	r9, .LC17[rip]
	jmp	.L252
.L322:
	mov	rcx, r9
	jmp	.L259
.L384:
	add	rcx, 1
	mov	QWORD PTR 16[r12], rcx
	jmp	.L258
.L377:
	mov	rax, QWORD PTR 24[r12]
	test	rax, rax
	je	.L370
	cmp	QWORD PTR 8[rax], 0
	jne	.L370
	mov	QWORD PTR [rax], rbx
	mov	rax, QWORD PTR 24[r12]
	lea	rdi, .LC23[rip]
	mov	QWORD PTR 8[rax], rdi
	xor	eax, eax
	jmp	.L234
.L385:
	lea	r8, 1[rcx]
	mov	QWORD PTR 16[r12], r8
	cmp	r8, rdx
	jb	.L387
.L262:
	mov	rax, QWORD PTR 24[r12]
	test	rax, rax
	je	.L370
	cmp	QWORD PTR 8[rax], 0
	jne	.L370
	mov	QWORD PTR [rax], r8
	mov	rax, QWORD PTR 24[r12]
	lea	rdi, .LC21[rip]
	mov	QWORD PTR 8[rax], rdi
	xor	eax, eax
	jmp	.L234
	.p2align 4,,10
	.p2align 3
.L386:
	movzx	esi, BYTE PTR 1[rax+rcx]
	lea	r9d, -43[rsi]
	and	r9d, 253
	jne	.L268
	lea	r8, 2[rcx]
	mov	QWORD PTR 16[r12], r8
	cmp	r8, rdx
	jnb	.L267
.L268:
	movzx	esi, BYTE PTR [rax+r8]
	lea	ecx, -48[rsi]
	cmp	cl, 9
	ja	.L267
	lea	rcx, 1[r8]
.L270:
	mov	QWORD PTR 16[r12], rcx
	cmp	rcx, rdx
	je	.L266
	movzx	esi, BYTE PTR [rax+rcx]
	add	rcx, 1
	lea	r8d, -48[rsi]
	cmp	r8b, 9
	ja	.L266
	jmp	.L270
.L282:
	mov	rdx, QWORD PTR 24[r12]
	test	rdx, rdx
	je	.L370
	cmp	QWORD PTR 8[rdx], 0
	jne	.L370
	mov	QWORD PTR [rdx], rax
	mov	rax, QWORD PTR 24[r12]
	lea	rdi, .LC24[rip]
	mov	QWORD PTR 8[rax], rdi
	xor	eax, eax
	jmp	.L234
.L328:
	mov	eax, 1
	jmp	.L234
	.p2align 4,,10
	.p2align 3
.L302:
	mov	rax, QWORD PTR 24[r12]
	test	rax, rax
	je	.L370
	cmp	QWORD PTR 8[rax], 0
	jne	.L370
	mov	QWORD PTR [rax], r9
	mov	rax, QWORD PTR 24[r12]
	lea	rdi, .LC26[rip]
	mov	QWORD PTR 8[rax], rdi
	xor	eax, eax
	jmp	.L234
.L303:
	mov	rdx, QWORD PTR 24[r12]
	test	rdx, rdx
	je	.L370
	cmp	QWORD PTR 8[rdx], 0
	jne	.L370
	mov	QWORD PTR [rdx], rax
	mov	rax, QWORD PTR 24[r12]
	lea	rdi, .LC27[rip]
	mov	QWORD PTR 8[rax], rdi
	xor	eax, eax
	jmp	.L234
.L383:
	mov	rcx, r14
	mov	BYTE PTR 63[rsp], al
	call	jsonDrop
	movzx	eax, BYTE PTR 63[rsp]
	jmp	.L234
.L286:
	mov	rcx, QWORD PTR 80[rsp]
	mov	BYTE PTR 63[rsp], al
	call	free
	movzx	eax, BYTE PTR 63[rsp]
	jmp	.L234
.L387:
	movzx	esi, BYTE PTR 1[rax+rcx]
	lea	r9d, -48[rsi]
	cmp	r9b, 9
	ja	.L262
	add	rcx, 2
.L265:
	mov	QWORD PTR 16[r12], rcx
	cmp	rdx, rcx
	je	.L266
	movzx	esi, BYTE PTR [rax+rcx]
	lea	r9, 1[rcx]
	lea	r8d, -48[rsi]
	cmp	r8b, 9
	jbe	.L323
	cmp	rdx, rcx
	ja	.L261
	jmp	.L266
	.p2align 4,,10
	.p2align 3
.L323:
	mov	rcx, r9
	jmp	.L265
.L381:
	mov	rcx, QWORD PTR 80[rsp]
	mov	BYTE PTR 63[rsp], al
	call	free
	mov	rcx, r14
	call	jsonDrop
	movzx	eax, BYTE PTR 63[rsp]
	jmp	.L234
	.seh_endproc
	.section .rdata,"dr"
.LC30:
	.ascii "Null input\0"
.LC31:
	.ascii "Trailing input\0"
	.text
	.p2align 4
	.globl	jsonParse
	.def	jsonParse;	.scl	2;	.type	32;	.endef
	.seh_proc	jsonParse
jsonParse:
	push	r12
	.seh_pushreg	r12
	push	rdi
	.seh_pushreg	rdi
	push	rsi
	.seh_pushreg	rsi
	push	rbx
	.seh_pushreg	rbx
	sub	rsp, 72
	.seh_stackalloc	72
	.seh_endprologue
	mov	rdi, rcx
	mov	rcx, r8
	mov	rsi, rdx
	mov	r12, r8
	mov	rbx, r9
	call	jsonDrop
	test	rdi, rdi
	sete	al
	test	rsi, rsi
	setne	dl
	and	eax, edx
	test	rbx, rbx
	je	.L389
	mov	QWORD PTR [rbx], 0
	mov	QWORD PTR 8[rbx], 0
	mov	QWORD PTR 32[rsp], rdi
	mov	QWORD PTR 40[rsp], rsi
	mov	QWORD PTR 48[rsp], 0
	mov	QWORD PTR 56[rsp], rbx
	test	al, al
	je	.L390
	lea	rax, .LC30[rip]
	xor	r8d, r8d
	mov	QWORD PTR 8[rbx], rax
.L388:
	mov	eax, r8d
	add	rsp, 72
	pop	rbx
	pop	rsi
	pop	rdi
	pop	r12
	ret
	.p2align 4,,10
	.p2align 3
.L389:
	mov	QWORD PTR 32[rsp], rdi
	xor	r8d, r8d
	mov	QWORD PTR 40[rsp], rsi
	mov	QWORD PTR 48[rsp], 0
	mov	QWORD PTR 56[rsp], 0
	test	al, al
	jne	.L388
.L390:
	xor	r8d, r8d
	lea	rcx, 32[rsp]
	mov	rdx, r12
	call	jsonValue
	mov	r8d, eax
	test	al, al
	jne	.L405
.L393:
	mov	rcx, r12
	call	jsonDrop
	xor	r8d, r8d
	mov	eax, r8d
	add	rsp, 72
	pop	rbx
	pop	rsi
	pop	rdi
	pop	r12
	ret
	.p2align 4,,10
	.p2align 3
.L405:
	mov	rdx, QWORD PTR 48[rsp]
	mov	rax, QWORD PTR 40[rsp]
	cmp	rax, rdx
	jbe	.L394
	movabs	r10, -4294977025
	mov	r9, QWORD PTR 32[rsp]
	.p2align 4,,10
	.p2align 3
.L395:
	movzx	ecx, BYTE PTR [r9+rdx]
	cmp	cl, 32
	jbe	.L406
.L394:
	cmp	rsi, rdx
	je	.L388
	mov	rax, QWORD PTR 56[rsp]
	test	rax, rax
	je	.L393
	cmp	QWORD PTR 8[rax], 0
	jne	.L393
	mov	QWORD PTR [rax], rdx
	mov	rax, QWORD PTR 56[rsp]
	lea	rdi, .LC31[rip]
	mov	QWORD PTR 8[rax], rdi
	jmp	.L393
	.p2align 4,,10
	.p2align 3
.L406:
	bt	r10, rcx
	jc	.L394
	add	rdx, 1
	mov	QWORD PTR 48[rsp], rdx
	cmp	rdx, rax
	jne	.L395
	jmp	.L394
	.seh_endproc
	.p2align 4
	.globl	jsonDigest
	.def	jsonDigest;	.scl	2;	.type	32;	.endef
	.seh_proc	jsonDigest
jsonDigest:
	push	rdi
	.seh_pushreg	rdi
	push	rsi
	.seh_pushreg	rsi
	push	rbx
	.seh_pushreg	rbx
	sub	rsp, 32
	.seh_stackalloc	32
	.seh_endprologue
	movabs	rdx, -8543223828751151131
	mov	r8, rcx
	mov	ecx, DWORD PTR [rcx]
	lea	r9d, 1[rcx]
	mov	rax, r9
	mul	rdx
	shr	rdx, 29
	imul	rax, rdx, 1000000007
	mov	rdx, r9
	sub	rdx, rax
	cmp	ecx, 5
	ja	.L408
	lea	r9, .L410[rip]
	movsx	rax, DWORD PTR [r9+rcx*4]
	add	rax, r9
	jmp	rax
	.section .rdata,"dr"
	.align 4
.L410:
	.long	.L407-.L410
	.long	.L413-.L410
	.long	.L412-.L410
	.long	.L412-.L410
	.long	.L411-.L410
	.long	.L409-.L410
	.text
	.p2align 4,,10
	.p2align 3
.L411:
	mov	rsi, QWORD PTR 16[r8]
	test	rsi, rsi
	je	.L408
	mov	rbx, QWORD PTR 8[r8]
	xor	r11d, r11d
.L420:
	mov	rcx, rbx
	add	r11, 1
	add	rbx, 32
	call	jsonVisit
	mov	rdx, rax
	cmp	r11, rsi
	jne	.L420
.L408:
	mov	rax, rdx
	sal	rax, 8
	lea	rcx, 255[rdx+rax]
	movabs	rdx, -8543223828751151131
	mov	rax, rcx
	mul	rdx
	shr	rdx, 29
	imul	rax, rdx, 1000000007
	sub	rcx, rax
	mov	rdx, rcx
.L407:
	mov	rax, rdx
	add	rsp, 32
	pop	rbx
	pop	rsi
	pop	rdi
	ret
	.p2align 4,,10
	.p2align 3
.L412:
	mov	r9, QWORD PTR 16[r8]
	test	r9, r9
	je	.L418
	movabs	r10, -8543223828751151131
	mov	r8, QWORD PTR 8[r8]
	add	r9, r8
	sub	r9, 4
	cmp	r8, r9
	ja	.L419_tail_prep
	.p2align 4,,10
	.p2align 3
.L419_vec4:
	imul	rdx, rdx, 362470373
	mov	eax, DWORD PTR [r8]
	add	r8, 4
	movzx	ecx, al
	imul	rcx, rcx, 16974593
	add	rdx, rcx
	movzx	ecx, ah
	imul	ecx, ecx, 66049
	shr	eax, 16
	add	rdx, rcx
	movzx	ecx, al
	shr	eax, 8
	imul	ecx, ecx, 257
	add	eax, ecx
	lea	rcx, [rdx+rax]
	mov	rax, rcx
	mul	r10
	shr	rdx, 29
	imul	rax, rdx, 1000000007
	sub	rcx, rax
	mov	rdx, rcx
	cmp	r8, r9
	jbe	.L419_vec4
.L419_tail_prep:
	add	r9, 4
	cmp	r9, r8
	je	.L418
	.p2align 4,,10
	.p2align 3
.L419:
	mov	rcx, rdx
	movzx	eax, BYTE PTR [r8]
	add	r8, 1
	sal	rcx, 8
	add	rcx, rdx
	add	rcx, rax
	mov	rax, rcx
	mul	r10
	shr	rdx, 29
	imul	rax, rdx, 1000000007
	sub	rcx, rax
	mov	rdx, rcx
	cmp	r9, r8
	jne	.L419
.L418:
	mov	rcx, rdx
	sal	rcx, 8
	add	rcx, rdx
	jmp	.L431
	.p2align 4,,10
	.p2align 3
.L409:
	mov	r11, QWORD PTR 16[r8]
	test	r11, r11
	je	.L408
	movabs	rbx, -8543223828751151131
	mov	rdi, QWORD PTR 8[r8]
	xor	esi, esi
	add	rdi, 16
.L423:
	mov	r9, QWORD PTR -8[rdi]
	test	r9, r9
	je	.L421
	mov	r8, QWORD PTR -16[rdi]
	add	r9, r8
	sub	r9, 4
	cmp	r8, r9
	ja	.L422_tail_prep
	.p2align 4,,10
	.p2align 3
.L422_vec4:
	imul	rdx, rdx, 362470373
	mov	eax, DWORD PTR [r8]
	add	r8, 4
	movzx	ecx, al
	imul	rcx, rcx, 16974593
	add	rdx, rcx
	movzx	ecx, ah
	imul	ecx, ecx, 66049
	shr	eax, 16
	add	rdx, rcx
	movzx	ecx, al
	shr	eax, 8
	imul	ecx, ecx, 257
	add	eax, ecx
	lea	rcx, [rdx+rax]
	mov	rax, rcx
	mul	rbx
	shr	rdx, 29
	imul	rax, rdx, 1000000007
	sub	rcx, rax
	mov	rdx, rcx
	cmp	r8, r9
	jbe	.L422_vec4
.L422_tail_prep:
	add	r9, 4
	cmp	r9, r8
	je	.L421
	.p2align 4,,10
	.p2align 3
.L422:
	mov	rcx, rdx
	movzx	eax, BYTE PTR [r8]
	add	r8, 1
	sal	rcx, 8
	add	rcx, rdx
	add	rcx, rax
	mov	rax, rcx
	mul	rbx
	shr	rdx, 29
	imul	rax, rdx, 1000000007
	mov	rdx, rcx
	sub	rdx, rax
	cmp	r9, r8
	jne	.L422
.L421:
	mov	rcx, rdx
	add	rsi, 1
	sal	rcx, 8
	add	rcx, rdx
	mov	rax, rcx
	mul	rbx
	shr	rdx, 29
	imul	rax, rdx, 1000000007
	mov	rdx, rcx
	mov	rcx, rdi
	add	rdi, 48
	sub	rdx, rax
	call	jsonVisit
	mov	rdx, rax
	cmp	r11, rsi
	jne	.L423
	jmp	.L408
	.p2align 4,,10
	.p2align 3
.L413:
	mov	rcx, rdx
	movzx	eax, BYTE PTR 8[r8]
	sal	rcx, 8
	add	rcx, rdx
	add	rcx, rax
.L431:
	movabs	rdx, -8543223828751151131
	mov	rax, rcx
	mul	rdx
	shr	rdx, 29
	imul	rax, rdx, 1000000007
	mov	rdx, rcx
	sub	rdx, rax
	mov	rax, rdx
	add	rsp, 32
	pop	rbx
	pop	rsi
	pop	rdi
	ret
	.seh_endproc
	.ident	"GCC: (MinGW-W64 x86_64-posix-seh, built by Brecht Sanders) 11.1.0"
	.def	realloc;	.scl	2;	.type	32;	.endef
	.def	malloc;	.scl	2;	.type	32;	.endef
	.def	memcpy;	.scl	2;	.type	32;	.endef
	.def	free;	.scl	2;	.type	32;	.endef
	.def	memcmp;	.scl	2;	.type	32;	.endef
