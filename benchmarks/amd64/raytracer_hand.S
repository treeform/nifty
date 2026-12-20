/* Frozen GCC-derived Windows AMD64 reference; see the adjacent manifest.
 * Baseline instructions are retained except documented manual edits. */
#if !defined(_WIN32) || !defined(__x86_64__)
#error "This reference requires the Windows AMD64 ABI"
#endif
	.file	"raytracer_straight.c"
	.intel_syntax noprefix
	.text
	.p2align 4
	.globl	vector
	.def	vector;	.scl	2;	.type	32;	.endef
	.seh_proc	vector
vector:
	.seh_endprologue
	mov	rax, rcx
	unpcklpd	xmm1, xmm2
	movsd	QWORD PTR 16[rcx], xmm3
	movups	XMMWORD PTR [rcx], xmm1
	ret
	.seh_endproc
	.p2align 4
	.globl	add
	.def	add;	.scl	2;	.type	32;	.endef
	.seh_proc	add
add:
	.seh_endprologue
	movupd	xmm1, XMMWORD PTR [rdx]
	movupd	xmm2, XMMWORD PTR [r8]
	movsd	xmm0, QWORD PTR 16[rdx]
	addsd	xmm0, QWORD PTR 16[r8]
	addpd	xmm1, xmm2
	mov	rax, rcx
	movsd	QWORD PTR 16[rcx], xmm0
	movups	XMMWORD PTR [rcx], xmm1
	ret
	.seh_endproc
	.p2align 4
	.globl	subtract
	.def	subtract;	.scl	2;	.type	32;	.endef
	.seh_proc	subtract
subtract:
	.seh_endprologue
	movupd	xmm1, XMMWORD PTR [rdx]
	movupd	xmm2, XMMWORD PTR [r8]
	movsd	xmm0, QWORD PTR 16[rdx]
	subsd	xmm0, QWORD PTR 16[r8]
	subpd	xmm1, xmm2
	mov	rax, rcx
	movsd	QWORD PTR 16[rcx], xmm0
	movups	XMMWORD PTR [rcx], xmm1
	ret
	.seh_endproc
	.p2align 4
	.globl	scale
	.def	scale;	.scl	2;	.type	32;	.endef
	.seh_proc	scale
scale:
	.seh_endprologue
	movsd	xmm1, QWORD PTR 16[rdx]
	movupd	xmm0, XMMWORD PTR [rdx]
	mulsd	xmm1, xmm2
	unpcklpd	xmm2, xmm2
	mov	rax, rcx
	mulpd	xmm0, xmm2
	movsd	QWORD PTR 16[rcx], xmm1
	movups	XMMWORD PTR [rcx], xmm0
	ret
	.seh_endproc
	.p2align 4
	.globl	multiply
	.def	multiply;	.scl	2;	.type	32;	.endef
	.seh_proc	multiply
multiply:
	.seh_endprologue
	movupd	xmm1, XMMWORD PTR [rdx]
	movupd	xmm2, XMMWORD PTR [r8]
	movsd	xmm0, QWORD PTR 16[rdx]
	mulsd	xmm0, QWORD PTR 16[r8]
	mulpd	xmm1, xmm2
	mov	rax, rcx
	movsd	QWORD PTR 16[rcx], xmm0
	movups	XMMWORD PTR [rcx], xmm1
	ret
	.seh_endproc
	.p2align 4
	.globl	dot
	.def	dot;	.scl	2;	.type	32;	.endef
	.seh_proc	dot
dot:
	.seh_endprologue
	movsd	xmm0, QWORD PTR [rcx]
	movsd	xmm1, QWORD PTR 8[rcx]
	mulsd	xmm0, QWORD PTR [rdx]
	mulsd	xmm1, QWORD PTR 8[rdx]
	addsd	xmm0, xmm1
	movsd	xmm1, QWORD PTR 16[rcx]
	mulsd	xmm1, QWORD PTR 16[rdx]
	addsd	xmm0, xmm1
	ret
	.seh_endproc
	.p2align 4
	.globl	cross
	.def	cross;	.scl	2;	.type	32;	.endef
	.seh_proc	cross
cross:
	.seh_endprologue
	movsd	xmm5, QWORD PTR [rdx]
	movsd	xmm4, QWORD PTR [r8]
	movsd	xmm2, QWORD PTR 16[r8]
	movsd	xmm3, QWORD PTR 16[rdx]
	movupd	xmm1, XMMWORD PTR 8[rdx]
	movupd	xmm0, XMMWORD PTR 8[r8]
	unpcklpd	xmm2, xmm4
	unpcklpd	xmm3, xmm5
	mulpd	xmm3, xmm0
	mov	rax, rcx
	mulpd	xmm2, xmm1
	mulsd	xmm0, xmm5
	mulsd	xmm1, xmm4
	subpd	xmm2, xmm3
	subsd	xmm0, xmm1
	movups	XMMWORD PTR [rcx], xmm2
	movsd	QWORD PTR 16[rcx], xmm0
	ret
	.seh_endproc
	.p2align 4
	.globl	magnitude
	.def	magnitude;	.scl	2;	.type	32;	.endef
	.seh_proc	magnitude
magnitude:
	.seh_endprologue
	movsd	xmm0, QWORD PTR [rcx]
	movsd	xmm2, QWORD PTR 8[rcx]
	movsd	xmm1, QWORD PTR 16[rcx]
	mulsd	xmm0, xmm0
	mulsd	xmm2, xmm2
	mulsd	xmm1, xmm1
	addsd	xmm0, xmm2
	addsd	xmm0, xmm1
	pxor	xmm1, xmm1
	ucomisd	xmm1, xmm0
	ja	.L17
	sqrtsd	xmm0, xmm0
	ret
.L17:
	jmp	sqrt
	.seh_endproc
	.p2align 4
	.globl	normalize
	.def	normalize;	.scl	2;	.type	32;	.endef
	.seh_proc	normalize
normalize:
	sub	rsp, 72
	.seh_stackalloc	72
	movaps	XMMWORD PTR 32[rsp], xmm6
	.seh_savexmm	xmm6, 32
	movaps	XMMWORD PTR 48[rsp], xmm7
	.seh_savexmm	xmm7, 48
	.seh_endprologue
	movupd	xmm7, XMMWORD PTR [rdx]
	movsd	xmm6, QWORD PTR 16[rdx]
	movapd	xmm2, xmm7
	movapd	xmm0, xmm7
	mulsd	xmm0, xmm7
	unpckhpd	xmm2, xmm2
	movapd	xmm1, xmm2
	mov	rax, rcx
	mulsd	xmm1, xmm2
	addsd	xmm0, xmm1
	movapd	xmm1, xmm6
	mulsd	xmm1, xmm6
	addsd	xmm0, xmm1
	pxor	xmm1, xmm1
	ucomisd	xmm1, xmm0
	ja	.L23
	sqrtsd	xmm0, xmm0
.L21:
	divsd	xmm6, xmm0
	movapd	xmm1, xmm0
	unpcklpd	xmm1, xmm1
	divpd	xmm7, xmm1
	movsd	QWORD PTR 16[rax], xmm6
	movups	XMMWORD PTR [rax], xmm7
	movaps	xmm6, XMMWORD PTR 32[rsp]
	movaps	xmm7, XMMWORD PTR 48[rsp]
	add	rsp, 72
	ret
.L23:
	mov	QWORD PTR 80[rsp], rcx
	call	sqrt
	mov	rax, QWORD PTR 80[rsp]
	jmp	.L21
	.seh_endproc
	.p2align 4
	.globl	newCamera
	.def	newCamera;	.scl	2;	.type	32;	.endef
	.seh_proc	newCamera
newCamera:
	sub	rsp, 200
	.seh_stackalloc	200
	movaps	XMMWORD PTR 48[rsp], xmm6
	.seh_savexmm	xmm6, 48
	movaps	XMMWORD PTR 64[rsp], xmm7
	.seh_savexmm	xmm7, 64
	movaps	XMMWORD PTR 80[rsp], xmm8
	.seh_savexmm	xmm8, 80
	movaps	XMMWORD PTR 96[rsp], xmm9
	.seh_savexmm	xmm9, 96
	movaps	XMMWORD PTR 112[rsp], xmm10
	.seh_savexmm	xmm10, 112
	movaps	XMMWORD PTR 128[rsp], xmm11
	.seh_savexmm	xmm11, 128
	movaps	XMMWORD PTR 144[rsp], xmm12
	.seh_savexmm	xmm12, 144
	movaps	XMMWORD PTR 160[rsp], xmm13
	.seh_savexmm	xmm13, 160
	movaps	XMMWORD PTR 176[rsp], xmm14
	.seh_savexmm	xmm14, 176
	.seh_endprologue
	pxor	xmm10, xmm10
	movupd	xmm4, XMMWORD PTR [rdx]
	movupd	xmm11, XMMWORD PTR [r8]
	movupd	xmm7, XMMWORD PTR 8[r8]
	movsd	xmm3, QWORD PTR 16[r8]
	subpd	xmm11, xmm4
	movupd	xmm4, XMMWORD PTR 8[rdx]
	movsd	xmm6, QWORD PTR 8[r8]
	subsd	xmm3, QWORD PTR 16[rdx]
	subsd	xmm6, QWORD PTR 8[rdx]
	subpd	xmm7, xmm4
	mov	rax, rcx
	movapd	xmm5, xmm11
	movapd	xmm1, xmm11
	mulsd	xmm1, xmm11
	unpckhpd	xmm5, xmm5
	movapd	xmm2, xmm5
	movapd	xmm4, xmm7
	mulsd	xmm2, xmm5
	unpckhpd	xmm4, xmm4
	movapd	xmm0, xmm4
	mulsd	xmm0, xmm4
	addsd	xmm1, xmm2
	addsd	xmm1, xmm0
	ucomisd	xmm10, xmm1
	ja	.L37
	sqrtsd	xmm1, xmm1
.L27:
	divsd	xmm6, xmm1
	movapd	xmm0, xmm1
	pxor	xmm14, xmm14
	unpcklpd	xmm0, xmm0
	divpd	xmm11, xmm0
	divpd	xmm7, xmm0
	movapd	xmm0, xmm6
	mulsd	xmm0, xmm10
	movapd	xmm4, xmm11
	movapd	xmm5, xmm11
	movapd	xmm6, xmm11
	mulsd	xmm4, xmm10
	unpckhpd	xmm5, xmm5
	movapd	xmm2, xmm11
	xorpd	xmm6, XMMWORD PTR .LC1[rip]
	movapd	xmm8, xmm5
	subsd	xmm6, xmm0
	mulsd	xmm2, xmm6
	divsd	xmm3, xmm1
	mulpd	xmm14, xmm7
	unpckhpd	xmm7, xmm7
	movapd	xmm1, xmm3
	addsd	xmm0, xmm3
	unpcklpd	xmm1, xmm4
	movapd	xmm5, xmm1
	addpd	xmm5, xmm14
	subpd	xmm14, xmm1
	movapd	xmm1, xmm3
	mulsd	xmm1, xmm10
	movapd	xmm12, xmm0
	movapd	xmm3, xmm0
	mulsd	xmm12, xmm7
	mulsd	xmm0, xmm0
	movsd	xmm14, xmm5
	mulsd	xmm3, xmm8
	mulsd	xmm8, xmm6
	subsd	xmm1, xmm4
	subsd	xmm12, xmm2
	movapd	xmm9, xmm1
	movapd	xmm2, xmm1
	mulsd	xmm1, xmm1
	mulsd	xmm9, xmm11
	mulsd	xmm2, xmm7
	addsd	xmm0, xmm1
	movapd	xmm1, xmm6
	mulsd	xmm1, xmm6
	subsd	xmm9, xmm3
	subsd	xmm8, xmm2
	addsd	xmm0, xmm1
	ucomisd	xmm10, xmm0
	ja	.L38
	sqrtsd	xmm0, xmm0
.L30:
	divsd	xmm6, xmm0
	movapd	xmm1, xmm0
	movapd	xmm0, xmm8
	movapd	xmm13, XMMWORD PTR .LC2[rip]
	mulsd	xmm0, xmm8
	unpcklpd	xmm1, xmm1
	divpd	xmm14, xmm1
	movapd	xmm1, xmm12
	mulsd	xmm1, xmm12
	addsd	xmm0, xmm1
	movapd	xmm1, xmm9
	mulsd	xmm1, xmm9
	addsd	xmm0, xmm1
	ucomisd	xmm10, xmm0
	mulpd	xmm14, xmm13
	ja	.L39
	sqrtsd	xmm0, xmm0
.L33:
	divsd	xmm8, xmm0
	movdqu	xmm5, XMMWORD PTR [rdx]
	movsd	xmm1, QWORD PTR .LC3[rip]
	movups	XMMWORD PTR [rax], xmm11
	mov	rdx, QWORD PTR 16[rdx]
	movsd	QWORD PTR 16[rax], xmm7
	movups	XMMWORD PTR 24[rax], xmm14
	mov	QWORD PTR 88[rax], rdx
	movups	XMMWORD PTR 72[rax], xmm5
	divsd	xmm12, xmm0
	unpcklpd	xmm6, xmm8
	mulpd	xmm6, xmm13
	movups	XMMWORD PTR 40[rax], xmm6
	divsd	xmm9, xmm0
	mulsd	xmm12, xmm1
	movsd	QWORD PTR 56[rax], xmm12
	mulsd	xmm9, xmm1
	movsd	QWORD PTR 64[rax], xmm9
	movaps	xmm6, XMMWORD PTR 48[rsp]
	movaps	xmm7, XMMWORD PTR 64[rsp]
	movaps	xmm8, XMMWORD PTR 80[rsp]
	movaps	xmm9, XMMWORD PTR 96[rsp]
	movaps	xmm11, XMMWORD PTR 128[rsp]
	movaps	xmm10, XMMWORD PTR 112[rsp]
	movaps	xmm12, XMMWORD PTR 144[rsp]
	movaps	xmm13, XMMWORD PTR 160[rsp]
	movaps	xmm14, XMMWORD PTR 176[rsp]
	add	rsp, 200
	ret
.L37:
	movapd	xmm0, xmm1
	mov	QWORD PTR 216[rsp], rdx
	movsd	QWORD PTR 40[rsp], xmm3
	mov	QWORD PTR 208[rsp], rcx
	call	sqrt
	mov	rdx, QWORD PTR 216[rsp]
	mov	rax, QWORD PTR 208[rsp]
	movsd	xmm3, QWORD PTR 40[rsp]
	movapd	xmm1, xmm0
	jmp	.L27
.L39:
	mov	QWORD PTR 216[rsp], rdx
	mov	QWORD PTR 208[rsp], rax
	call	sqrt
	mov	rdx, QWORD PTR 216[rsp]
	mov	rax, QWORD PTR 208[rsp]
	jmp	.L33
.L38:
	mov	QWORD PTR 216[rsp], rdx
	mov	QWORD PTR 208[rsp], rax
	call	sqrt
	mov	rdx, QWORD PTR 216[rsp]
	mov	rax, QWORD PTR 208[rsp]
	jmp	.L30
	.seh_endproc
	.p2align 4
	.globl	getNormal
	.def	getNormal;	.scl	2;	.type	32;	.endef
	.seh_proc	getNormal
getNormal:
	sub	rsp, 72
	.seh_stackalloc	72
	movaps	XMMWORD PTR 32[rsp], xmm6
	.seh_savexmm	xmm6, 32
	movaps	XMMWORD PTR 48[rsp], xmm7
	.seh_savexmm	xmm7, 48
	.seh_endprologue
	lea	r9, things[rip]
	mov	rax, rcx
	lea	rcx, [rdx+rdx*4]
	sal	rcx, 4
	lea	rdx, [rcx+r9]
	movapd	xmm1, XMMWORD PTR 48[r9+rcx]
	cmp	QWORD PTR [rdx], 1
	movapd	xmm3, XMMWORD PTR 16[rdx]
	movsd	xmm2, QWORD PTR 32[rdx]
	movsd	xmm0, QWORD PTR 64[rdx]
	je	.L48
	movups	XMMWORD PTR [rax], xmm1
	movsd	QWORD PTR 16[rax], xmm0
	movaps	xmm6, XMMWORD PTR 32[rsp]
	movaps	xmm7, XMMWORD PTR 48[rsp]
	add	rsp, 72
	ret
	.p2align 4,,10
	.p2align 3
.L48:
	movupd	xmm7, XMMWORD PTR [r8]
	movsd	xmm6, QWORD PTR 16[r8]
	subpd	xmm7, xmm3
	subsd	xmm6, xmm2
	movapd	xmm4, xmm7
	movapd	xmm0, xmm7
	mulsd	xmm0, xmm7
	unpckhpd	xmm4, xmm4
	movapd	xmm1, xmm4
	mulsd	xmm1, xmm4
	addsd	xmm0, xmm1
	movapd	xmm1, xmm6
	mulsd	xmm1, xmm6
	addsd	xmm0, xmm1
	pxor	xmm1, xmm1
	ucomisd	xmm1, xmm0
	ja	.L47
	sqrtsd	xmm0, xmm0
.L44:
	divsd	xmm6, xmm0
	movapd	xmm1, xmm0
	unpcklpd	xmm1, xmm1
	divpd	xmm7, xmm1
	movsd	QWORD PTR 16[rax], xmm6
	movups	XMMWORD PTR [rax], xmm7
	movaps	xmm6, XMMWORD PTR 32[rsp]
	movaps	xmm7, XMMWORD PTR 48[rsp]
	add	rsp, 72
	ret
.L47:
	mov	QWORD PTR 80[rsp], rax
	call	sqrt
	mov	rax, QWORD PTR 80[rsp]
	jmp	.L44
	.seh_endproc
	.p2align 4
	.globl	objectIntersect
	.def	objectIntersect;	.scl	2;	.type	32;	.endef
	.seh_proc	objectIntersect
objectIntersect:
	push	r12
	.seh_pushreg	r12
	push	rbx
	.seh_pushreg	rbx
	sub	rsp, 184
	.seh_stackalloc	184
	movaps	XMMWORD PTR 48[rsp], xmm6
	.seh_savexmm	xmm6, 48
	movaps	XMMWORD PTR 64[rsp], xmm7
	.seh_savexmm	xmm7, 64
	movaps	XMMWORD PTR 80[rsp], xmm8
	.seh_savexmm	xmm8, 80
	movaps	XMMWORD PTR 96[rsp], xmm9
	.seh_savexmm	xmm9, 96
	movaps	XMMWORD PTR 112[rsp], xmm10
	.seh_savexmm	xmm10, 112
	movaps	XMMWORD PTR 128[rsp], xmm11
	.seh_savexmm	xmm11, 128
	movaps	XMMWORD PTR 144[rsp], xmm12
	.seh_savexmm	xmm12, 144
	movaps	XMMWORD PTR 160[rsp], xmm13
	.seh_savexmm	xmm13, 160
	.seh_endprologue
	movsd	xmm11, QWORD PTR [r8]
	movsd	xmm10, QWORD PTR 8[r8]
	movsd	xmm8, QWORD PTR 16[r8]
	movsd	xmm1, QWORD PTR 24[r8]
	movsd	xmm3, QWORD PTR 32[r8]
	movsd	xmm6, QWORD PTR 40[r8]
	lea	rax, [rdx+rdx*4]
	mov	rbx, rdx
	lea	rdx, things[rip]
	mov	r12, rcx
	sal	rax, 4
	add	rax, rdx
	cmp	QWORD PTR [rax], 1
	movsd	xmm4, QWORD PTR 16[rax]
	movsd	xmm12, QWORD PTR 24[rax]
	movsd	xmm13, QWORD PTR 32[rax]
	movsd	xmm0, QWORD PTR 40[rax]
	movsd	xmm2, QWORD PTR 48[rax]
	movsd	xmm7, QWORD PTR 56[rax]
	movsd	xmm5, QWORD PTR 64[rax]
	movsd	xmm9, QWORD PTR 72[rax]
	je	.L65
	mulsd	xmm1, xmm2
	mulsd	xmm3, xmm7
	mulsd	xmm6, xmm5
	movapd	xmm0, xmm1
	addsd	xmm0, xmm3
	addsd	xmm0, xmm6
	pxor	xmm6, xmm6
	comisd	xmm6, xmm0
	ja	.L66
.L51:
	mov	rbx, -1
	movapd	xmm1, xmm6
.L57:
	movaps	xmm6, XMMWORD PTR 48[rsp]
	movaps	xmm7, XMMWORD PTR 64[rsp]
	mov	rax, r12
	mov	QWORD PTR [r12], rbx
	movaps	xmm8, XMMWORD PTR 80[rsp]
	movaps	xmm9, XMMWORD PTR 96[rsp]
	movsd	QWORD PTR 8[r12], xmm1
	movaps	xmm11, XMMWORD PTR 128[rsp]
	movaps	xmm10, XMMWORD PTR 112[rsp]
	movaps	xmm12, XMMWORD PTR 144[rsp]
	movaps	xmm13, XMMWORD PTR 160[rsp]
	add	rsp, 184
	pop	rbx
	pop	r12
	ret
	.p2align 4,,10
	.p2align 3
.L65:
	movapd	xmm5, xmm12
	subsd	xmm4, xmm11
	movapd	xmm2, xmm13
	subsd	xmm5, xmm10
	subsd	xmm2, xmm8
	mulsd	xmm1, xmm4
	mulsd	xmm3, xmm5
	mulsd	xmm6, xmm2
	addsd	xmm3, xmm1
	addsd	xmm3, xmm6
	pxor	xmm6, xmm6
	comisd	xmm3, xmm6
	jb	.L51
	mulsd	xmm4, xmm4
	mulsd	xmm5, xmm5
	mulsd	xmm2, xmm2
	addsd	xmm4, xmm5
	addsd	xmm4, xmm2
	movapd	xmm2, xmm3
	mulsd	xmm2, xmm3
	subsd	xmm4, xmm2
	subsd	xmm0, xmm4
	comisd	xmm0, xmm6
	jb	.L51
	ucomisd	xmm6, xmm0
	ja	.L64
	sqrtsd	xmm0, xmm0
.L56:
	subsd	xmm3, xmm0
	ucomisd	xmm3, xmm6
	movapd	xmm1, xmm3
	jp	.L57
	jne	.L57
	jmp	.L51
	.p2align 4,,10
	.p2align 3
.L66:
	mulsd	xmm2, xmm11
	mulsd	xmm7, xmm10
	mulsd	xmm5, xmm8
	addsd	xmm2, xmm7
	addsd	xmm2, xmm5
	addsd	xmm2, xmm9
	movapd	xmm1, xmm2
	xorpd	xmm1, XMMWORD PTR .LC1[rip]
	divsd	xmm1, xmm0
	jmp	.L57
.L64:
	movsd	QWORD PTR 40[rsp], xmm3
	call	sqrt
	movsd	xmm3, QWORD PTR 40[rsp]
	jmp	.L56
	.seh_endproc
	.p2align 4
	.globl	getProperties
	.def	getProperties;	.scl	2;	.type	32;	.endef
	.seh_proc	getProperties
getProperties:
	sub	rsp, 24
	.seh_stackalloc	24
	movaps	XMMWORD PTR [rsp], xmm6
	.seh_savexmm	xmm6, 0
	.seh_endprologue
	lea	rdx, [rdx+rdx*4]
	mov	rax, rcx
	lea	rcx, things[rip]
	sal	rdx, 4
	cmp	QWORD PTR 8[rcx+rdx], 1
	je	.L71
	movsd	xmm1, QWORD PTR 16[r8]
	movq	xmm2, QWORD PTR .LC11[rip]
	movsd	xmm5, QWORD PTR .LC10[rip]
	movsd	xmm0, QWORD PTR .LC4[rip]
	movapd	xmm3, xmm1
	movapd	xmm4, xmm2
	andpd	xmm3, xmm2
	ucomisd	xmm5, xmm3
	ja	.L74
.L69:
	movsd	xmm3, QWORD PTR [r8]
	movapd	xmm4, xmm3
	andpd	xmm4, xmm2
	ucomisd	xmm5, xmm4
	ja	.L75
	addsd	xmm1, xmm3
	cvttsd2si	rdx, xmm1
	and	edx, 1
	jne	.L76
.L72:
	movsd	xmm3, QWORD PTR .LC6[rip]
	movsd	xmm2, QWORD PTR .LC9[rip]
	pxor	xmm1, xmm1
.L68:
	movaps	xmm6, XMMWORD PTR [rsp]
	movsd	QWORD PTR [rax], xmm1
	movsd	QWORD PTR 8[rax], xmm1
	movsd	QWORD PTR 16[rax], xmm1
	movsd	QWORD PTR 24[rax], xmm0
	movsd	QWORD PTR 32[rax], xmm0
	movsd	QWORD PTR 40[rax], xmm0
	movsd	QWORD PTR 48[rax], xmm3
	movsd	QWORD PTR 56[rax], xmm2
	add	rsp, 24
	ret
	.p2align 4,,10
	.p2align 3
.L75:
	cvttsd2si	rdx, xmm3
	pxor	xmm4, xmm4
	andnpd	xmm2, xmm3
	cvtsi2sd	xmm4, rdx
	movapd	xmm5, xmm4
	cmpnlesd	xmm5, xmm3
	andpd	xmm5, xmm0
	subsd	xmm4, xmm5
	orpd	xmm4, xmm2
	movapd	xmm3, xmm4
	addsd	xmm1, xmm3
	cvttsd2si	rdx, xmm1
	and	edx, 1
	je	.L72
.L76:
	movsd	xmm3, QWORD PTR .LC8[rip]
	movsd	xmm2, QWORD PTR .LC9[rip]
	movapd	xmm1, xmm0
	jmp	.L68
	.p2align 4,,10
	.p2align 3
.L74:
	cvttsd2si	rdx, xmm1
	pxor	xmm3, xmm3
	andnpd	xmm4, xmm1
	cvtsi2sd	xmm3, rdx
	movapd	xmm6, xmm3
	cmpnlesd	xmm6, xmm1
	andpd	xmm6, xmm0
	subsd	xmm3, xmm6
	movapd	xmm1, xmm3
	orpd	xmm1, xmm4
	jmp	.L69
	.p2align 4,,10
	.p2align 3
.L71:
	movsd	xmm1, QWORD PTR .LC4[rip]
	movsd	xmm0, QWORD PTR .LC5[rip]
	movsd	xmm3, QWORD PTR .LC6[rip]
	movsd	xmm2, QWORD PTR .LC7[rip]
	jmp	.L68
	.seh_endproc
	.p2align 4
	.globl	intersections
	.def	intersections;	.scl	2;	.type	32;	.endef
	.seh_proc	intersections
intersections:
	push	rbx
	.seh_pushreg	rbx
	sub	rsp, 192
	.seh_stackalloc	192
	movaps	XMMWORD PTR 32[rsp], xmm6
	.seh_savexmm	xmm6, 32
	movaps	XMMWORD PTR 48[rsp], xmm7
	.seh_savexmm	xmm7, 48
	movaps	XMMWORD PTR 64[rsp], xmm8
	.seh_savexmm	xmm8, 64
	movaps	XMMWORD PTR 80[rsp], xmm9
	.seh_savexmm	xmm9, 80
	movaps	XMMWORD PTR 96[rsp], xmm10
	.seh_savexmm	xmm10, 96
	movaps	XMMWORD PTR 112[rsp], xmm11
	.seh_savexmm	xmm11, 112
	movaps	XMMWORD PTR 128[rsp], xmm12
	.seh_savexmm	xmm12, 128
	movaps	XMMWORD PTR 144[rsp], xmm13
	.seh_savexmm	xmm13, 144
	movaps	XMMWORD PTR 160[rsp], xmm14
	.seh_savexmm	xmm14, 160
	movaps	XMMWORD PTR 176[rsp], xmm15
	.seh_savexmm	xmm15, 176
	.seh_endprologue
	pxor	xmm8, xmm8
	movsd	xmm6, QWORD PTR 24[rdx]
	movsd	xmm9, QWORD PTR 40[rdx]
	movsd	xmm10, QWORD PTR 32[rdx]
	movsd	xmm13, QWORD PTR 16[rdx]
	movapd	xmm0, xmm6
	movapd	xmm1, xmm9
	movsd	xmm12, QWORD PTR 8[rdx]
	movsd	xmm11, QWORD PTR [rdx]
	mulsd	xmm0, xmm8
	mulsd	xmm1, xmm8
	mov	rax, rcx
	addsd	xmm0, xmm10
	addsd	xmm0, xmm1
	comisd	xmm8, xmm0
	ja	.L113
	movsd	xmm7, QWORD PTR .LC12[rip]
	movapd	xmm14, xmm8
	mov	rbx, -1
.L78:
	movapd	xmm2, xmm8
	movapd	xmm15, xmm6
	movsd	xmm0, QWORD PTR .LC4[rip]
	movapd	xmm4, xmm10
	subsd	xmm2, xmm11
	movsd	xmm1, QWORD PTR .LC13[rip]
	movapd	xmm3, xmm0
	subsd	xmm3, xmm12
	subsd	xmm1, xmm13
	mulsd	xmm15, xmm2
	mulsd	xmm4, xmm3
	addsd	xmm15, xmm4
	movapd	xmm4, xmm9
	mulsd	xmm4, xmm1
	addsd	xmm15, xmm4
	comisd	xmm15, xmm8
	jb	.L82
	mulsd	xmm3, xmm3
	mulsd	xmm2, xmm2
	mulsd	xmm1, xmm1
	addsd	xmm2, xmm3
	movapd	xmm3, xmm15
	mulsd	xmm3, xmm15
	addsd	xmm1, xmm2
	subsd	xmm1, xmm3
	subsd	xmm0, xmm1
	comisd	xmm0, xmm8
	jnb	.L114
	.p2align 4,,10
	.p2align 3
.L82:
	movsd	xmm2, QWORD PTR .LC5[rip]
	movsd	xmm0, QWORD PTR .LC14[rip]
	movsd	xmm1, QWORD PTR .LC3[rip]
	subsd	xmm2, xmm12
	subsd	xmm0, xmm11
	subsd	xmm1, xmm13
	mulsd	xmm6, xmm0
	mulsd	xmm10, xmm2
	mulsd	xmm9, xmm1
	addsd	xmm6, xmm10
	addsd	xmm6, xmm9
	comisd	xmm6, xmm8
	jb	.L98
	mulsd	xmm2, xmm2
	mulsd	xmm0, xmm0
	mulsd	xmm1, xmm1
	addsd	xmm0, xmm2
	movapd	xmm2, xmm6
	mulsd	xmm2, xmm6
	addsd	xmm1, xmm0
	movsd	xmm0, QWORD PTR .LC15[rip]
	subsd	xmm1, xmm2
	subsd	xmm0, xmm1
	comisd	xmm0, xmm8
	jnb	.L115
.L98:
	mov	QWORD PTR [rax], rbx
	movsd	QWORD PTR 8[rax], xmm14
	movaps	xmm6, XMMWORD PTR 32[rsp]
	movaps	xmm7, XMMWORD PTR 48[rsp]
	movaps	xmm8, XMMWORD PTR 64[rsp]
	movaps	xmm9, XMMWORD PTR 80[rsp]
	movaps	xmm10, XMMWORD PTR 96[rsp]
	movaps	xmm11, XMMWORD PTR 112[rsp]
	movaps	xmm12, XMMWORD PTR 128[rsp]
	movaps	xmm13, XMMWORD PTR 144[rsp]
	movaps	xmm14, XMMWORD PTR 160[rsp]
	movaps	xmm15, XMMWORD PTR 176[rsp]
	add	rsp, 192
	pop	rbx
	ret
	.p2align 4,,10
	.p2align 3
.L113:
	movapd	xmm7, xmm11
	movapd	xmm1, xmm13
	mulsd	xmm7, xmm8
	mulsd	xmm1, xmm8
	addsd	xmm7, xmm12
	addsd	xmm7, xmm1
	addsd	xmm7, xmm8
	xorpd	xmm7, XMMWORD PTR .LC1[rip]
	divsd	xmm7, xmm0
	movsd	xmm0, QWORD PTR .LC12[rip]
	comisd	xmm0, xmm7
	jbe	.L116
	movapd	xmm14, xmm7
	xor	ebx, ebx
	jmp	.L78
	.p2align 4,,10
	.p2align 3
.L116:
	movapd	xmm14, xmm8
	mov	rbx, -1
	movapd	xmm7, xmm0
	jmp	.L78
	.p2align 4,,10
	.p2align 3
.L115:
	ucomisd	xmm8, xmm0
	ja	.L111
	sqrtsd	xmm0, xmm0
.L95:
	subsd	xmm6, xmm0
	ucomisd	xmm6, xmm8
	jp	.L96
	je	.L98
.L96:
	movapd	xmm0, xmm6
	ucomisd	xmm7, xmm6
	mov	edx, 2
	cmpnltsd	xmm0, xmm7
	cmova	rbx, rdx
	andpd	xmm14, xmm0
	andnpd	xmm0, xmm6
	orpd	xmm14, xmm0
	jmp	.L98
	.p2align 4,,10
	.p2align 3
.L114:
	ucomisd	xmm8, xmm0
	ja	.L117
	sqrtsd	xmm0, xmm0
.L89:
	subsd	xmm15, xmm0
	ucomisd	xmm15, xmm8
	jp	.L87
	je	.L82
.L87:
	comisd	xmm7, xmm15
	jbe	.L82
	movapd	xmm14, xmm15
	movapd	xmm7, xmm15
	mov	ebx, 1
	jmp	.L82
.L111:
	mov	QWORD PTR 208[rsp], rax
	call	sqrt
	mov	rax, QWORD PTR 208[rsp]
	jmp	.L95
.L117:
	mov	QWORD PTR 208[rsp], rax
	call	sqrt
	mov	rax, QWORD PTR 208[rsp]
	jmp	.L89
	.seh_endproc
	.p2align 4
	.globl	getNaturalColor
	.def	getNaturalColor;	.scl	2;	.type	32;	.endef
	.seh_proc	getNaturalColor
getNaturalColor:
	push	r15
	.seh_pushreg	r15
	push	r14
	.seh_pushreg	r14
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
	sub	rsp, 336
	.seh_stackalloc	336
	movaps	XMMWORD PTR 176[rsp], xmm6
	.seh_savexmm	xmm6, 176
	movaps	XMMWORD PTR 192[rsp], xmm7
	.seh_savexmm	xmm7, 192
	movaps	XMMWORD PTR 208[rsp], xmm8
	.seh_savexmm	xmm8, 208
	movaps	XMMWORD PTR 224[rsp], xmm9
	.seh_savexmm	xmm9, 224
	movaps	XMMWORD PTR 240[rsp], xmm10
	.seh_savexmm	xmm10, 240
	movaps	XMMWORD PTR 256[rsp], xmm11
	.seh_savexmm	xmm11, 256
	movaps	XMMWORD PTR 272[rsp], xmm12
	.seh_savexmm	xmm12, 272
	movaps	XMMWORD PTR 288[rsp], xmm13
	.seh_savexmm	xmm13, 288
	movaps	XMMWORD PTR 304[rsp], xmm14
	.seh_savexmm	xmm14, 304
	movaps	XMMWORD PTR 320[rsp], xmm15
	.seh_savexmm	xmm15, 320
	.seh_endprologue
	pxor	xmm7, xmm7
	mov	rax, QWORD PTR 432[rsp]
	movsd	xmm13, QWORD PTR [r8]
	movsd	xmm15, QWORD PTR 8[r8]
	movsd	xmm14, QWORD PTR 16[r8]
	movsd	xmm6, QWORD PTR [rax]
	movsd	xmm8, QWORD PTR 8[rax]
	movsd	xmm9, QWORD PTR 16[rax]
	movapd	xmm0, xmm6
	movapd	xmm1, xmm8
	mov	r12, rcx
	mov	rsi, r9
	mulsd	xmm1, xmm8
	mulsd	xmm0, xmm6
	addsd	xmm0, xmm1
	movapd	xmm1, xmm9
	mulsd	xmm1, xmm9
	addsd	xmm0, xmm1
	ucomisd	xmm7, xmm0
	ja	.L175
	sqrtsd	xmm0, xmm0
.L121:
	divsd	xmm9, xmm0
	lea	rax, [rdx+rdx*4]
	lea	rdx, things[rip]
	sal	rax, 4
	cmp	QWORD PTR 8[rdx+rax], 1
	divsd	xmm8, xmm0
	movsd	QWORD PTR 104[rsp], xmm9
	divsd	xmm6, xmm0
	movsd	QWORD PTR 112[rsp], xmm8
	movsd	QWORD PTR 120[rsp], xmm6
	je	.L156
	movq	xmm0, QWORD PTR .LC11[rip]
	movsd	xmm4, QWORD PTR .LC10[rip]
	movapd	xmm2, xmm14
	movapd	xmm1, xmm14
	movsd	xmm5, QWORD PTR .LC4[rip]
	andpd	xmm2, xmm0
	movapd	xmm3, xmm0
	ucomisd	xmm4, xmm2
	movsd	QWORD PTR 56[rsp], xmm5
	ja	.L183
.L123:
	movapd	xmm2, xmm13
	movapd	xmm3, xmm13
	andpd	xmm2, xmm0
	ucomisd	xmm4, xmm2
	ja	.L184
.L124:
	addsd	xmm1, xmm3
	movsd	xmm3, QWORD PTR .LC9[rip]
	movq	r15, xmm3
	movsd	xmm3, QWORD PTR 56[rsp]
	cvttsd2si	rax, xmm1
	movsd	QWORD PTR 72[rsp], xmm3
	test	al, 1
	jne	.L157
	movsd	xmm3, QWORD PTR .LC5[rip]
	movsd	QWORD PTR 96[rsp], xmm7
	movq	r14, xmm3
.L122:
	movsd	xmm3, QWORD PTR 72[rsp]
	lea	rbx, lights[rip]
	movsd	QWORD PTR 48[rsp], xmm7
	lea	rbp, 192[rbx]
	unpcklpd	xmm3, xmm3
	movaps	XMMWORD PTR 128[rsp], xmm3
	movsd	xmm3, QWORD PTR 96[rsp]
	unpcklpd	xmm3, xmm3
	movaps	XMMWORD PTR 144[rsp], xmm3
	pxor	xmm3, xmm3
	movaps	XMMWORD PTR 32[rsp], xmm3
.L152:
	movsd	xmm8, QWORD PTR 8[rbx]
	movsd	xmm6, QWORD PTR [rbx]
	movsd	xmm10, QWORD PTR 16[rbx]
	movsd	xmm4, QWORD PTR 40[rbx]
	subsd	xmm8, xmm15
	subsd	xmm6, xmm13
	movupd	xmm3, XMMWORD PTR 24[rbx]
	subsd	xmm10, xmm14
	movsd	QWORD PTR 64[rsp], xmm4
	movapd	xmm0, xmm6
	movapd	xmm9, xmm8
	mulsd	xmm0, xmm6
	mulsd	xmm9, xmm8
	addsd	xmm9, xmm0
	movapd	xmm0, xmm10
	mulsd	xmm0, xmm10
	addsd	xmm9, xmm0
	ucomisd	xmm7, xmm9
	ja	.L176
	sqrtsd	xmm9, xmm9
	movapd	xmm0, xmm6
	unpcklpd	xmm0, xmm8
	movapd	xmm1, xmm9
	unpcklpd	xmm1, xmm1
	divpd	xmm0, xmm1
	divsd	xmm10, xmm9
	movapd	xmm6, xmm0
	movapd	xmm8, xmm0
	unpckhpd	xmm8, xmm8
.L127:
	movapd	xmm0, xmm6
	movapd	xmm1, xmm10
	mulsd	xmm0, xmm7
	mulsd	xmm1, xmm7
	addsd	xmm0, xmm8
	addsd	xmm0, xmm1
	comisd	xmm7, xmm0
	ja	.L185
	mov	rax, QWORD PTR .LC12[rip]
	movapd	xmm1, xmm7
	mov	rdi, -1
	movq	xmm11, rax
.L128:
	movsd	xmm4, QWORD PTR 56[rsp]
	movapd	xmm0, xmm7
	movapd	xmm12, xmm6
	movapd	xmm5, xmm8
	subsd	xmm0, xmm13
	movsd	xmm2, QWORD PTR .LC13[rip]
	subsd	xmm4, xmm15
	subsd	xmm2, xmm14
	mulsd	xmm12, xmm0
	mulsd	xmm5, xmm4
	addsd	xmm5, xmm12
	movapd	xmm12, xmm10
	mulsd	xmm12, xmm2
	addsd	xmm12, xmm5
	comisd	xmm12, xmm7
	jb	.L155
	mulsd	xmm0, xmm0
	movapd	xmm5, xmm12
	mulsd	xmm4, xmm4
	mulsd	xmm2, xmm2
	mulsd	xmm5, xmm12
	addsd	xmm4, xmm0
	movapd	xmm0, xmm4
	addsd	xmm0, xmm2
	movsd	xmm2, QWORD PTR 56[rsp]
	subsd	xmm0, xmm5
	subsd	xmm2, xmm0
	comisd	xmm2, xmm7
	jnb	.L186
	.p2align 4,,10
	.p2align 3
.L155:
	movq	xmm4, r14
	movapd	xmm12, xmm6
	movsd	xmm0, QWORD PTR .LC14[rip]
	movapd	xmm5, xmm8
	subsd	xmm4, xmm15
	movsd	xmm2, QWORD PTR .LC3[rip]
	subsd	xmm0, xmm13
	subsd	xmm2, xmm14
	mulsd	xmm5, xmm4
	mulsd	xmm12, xmm0
	addsd	xmm5, xmm12
	movapd	xmm12, xmm10
	mulsd	xmm12, xmm2
	addsd	xmm12, xmm5
	comisd	xmm12, xmm7
	jb	.L154
	mulsd	xmm0, xmm0
	mulsd	xmm4, xmm4
	mulsd	xmm2, xmm2
	addsd	xmm4, xmm0
	addsd	xmm4, xmm2
	movapd	xmm2, xmm12
	mulsd	xmm2, xmm12
	movapd	xmm0, xmm4
	subsd	xmm0, xmm2
	movsd	xmm2, QWORD PTR .LC15[rip]
	subsd	xmm2, xmm0
	comisd	xmm2, xmm7
	jnb	.L187
	.p2align 4,,10
	.p2align 3
.L154:
	cmp	rdi, -1
	je	.L149
.L153:
	comisd	xmm9, xmm1
	jnb	.L148
.L149:
	movsd	xmm0, QWORD PTR [rsi]
	movsd	xmm9, QWORD PTR 8[rsi]
	mulsd	xmm0, xmm6
	mulsd	xmm9, xmm8
	mulsd	xmm6, QWORD PTR 120[rsp]
	mulsd	xmm8, QWORD PTR 112[rsp]
	addsd	xmm0, xmm9
	movsd	xmm9, QWORD PTR 16[rsi]
	mulsd	xmm9, xmm10
	addsd	xmm8, xmm6
	movsd	xmm6, QWORD PTR 104[rsp]
	mulsd	xmm6, xmm10
	addsd	xmm0, xmm9
	addsd	xmm6, xmm8
	comisd	xmm0, xmm7
	movapd	xmm1, xmm0
	unpcklpd	xmm1, xmm1
	mulpd	xmm1, xmm3
	jbe	.L188
	mulsd	xmm0, QWORD PTR 64[rsp]
	movapd	xmm9, xmm0
.L147:
	comisd	xmm6, xmm7
	movapd	xmm8, XMMWORD PTR 32[rsp]
	movaps	XMMWORD PTR 80[rsp], xmm3
	pxor	xmm0, xmm0
	mulpd	xmm1, XMMWORD PTR 144[rsp]
	movapd	xmm2, xmm7
	addpd	xmm8, xmm1
	jbe	.L150
	movq	xmm1, r15
	movapd	xmm0, xmm6
	call	pow
	movapd	xmm3, XMMWORD PTR 80[rsp]
	movapd	xmm2, xmm0
	unpcklpd	xmm0, xmm0
	mulpd	xmm0, xmm3
	mulsd	xmm2, QWORD PTR 64[rsp]
.L150:
	mulpd	xmm0, XMMWORD PTR 128[rsp]
	mulsd	xmm2, QWORD PTR 72[rsp]
	mulsd	xmm9, QWORD PTR 96[rsp]
	addsd	xmm9, QWORD PTR 48[rsp]
	addpd	xmm0, xmm8
	addsd	xmm9, xmm2
	movaps	XMMWORD PTR 32[rsp], xmm0
	movsd	QWORD PTR 48[rsp], xmm9
.L148:
	add	rbx, 48
	cmp	rbx, rbp
	jne	.L152
	movapd	xmm7, XMMWORD PTR 32[rsp]
	mov	rax, r12
	movaps	xmm6, XMMWORD PTR 176[rsp]
	movaps	xmm8, XMMWORD PTR 208[rsp]
	movaps	xmm9, XMMWORD PTR 224[rsp]
	movaps	xmm10, XMMWORD PTR 240[rsp]
	movups	XMMWORD PTR [r12], xmm7
	movsd	xmm7, QWORD PTR 48[rsp]
	movaps	xmm11, XMMWORD PTR 256[rsp]
	movaps	xmm12, XMMWORD PTR 272[rsp]
	movaps	xmm13, XMMWORD PTR 288[rsp]
	movsd	QWORD PTR 16[r12], xmm7
	movaps	xmm14, XMMWORD PTR 304[rsp]
	movaps	xmm7, XMMWORD PTR 192[rsp]
	movaps	xmm15, XMMWORD PTR 320[rsp]
	add	rsp, 336
	pop	rbx
	pop	rsi
	pop	rdi
	pop	rbp
	pop	r12
	pop	r14
	pop	r15
	ret
	.p2align 4,,10
	.p2align 3
.L185:
	movapd	xmm11, xmm13
	movapd	xmm1, xmm14
	movsd	xmm4, QWORD PTR .LC12[rip]
	mulsd	xmm11, xmm7
	mulsd	xmm1, xmm7
	addsd	xmm11, xmm15
	addsd	xmm11, xmm1
	addsd	xmm11, xmm7
	xorpd	xmm11, XMMWORD PTR .LC1[rip]
	divsd	xmm11, xmm0
	comisd	xmm4, xmm11
	ja	.L159
	movapd	xmm1, xmm7
	mov	rdi, -1
	movapd	xmm11, xmm4
	jmp	.L128
	.p2align 4,,10
	.p2align 3
.L159:
	movapd	xmm1, xmm11
	xor	edi, edi
	jmp	.L128
	.p2align 4,,10
	.p2align 3
.L188:
	pxor	xmm1, xmm1
	movapd	xmm9, xmm7
	jmp	.L147
	.p2align 4,,10
	.p2align 3
.L184:
	cvttsd2si	rax, xmm13
	pxor	xmm2, xmm2
	movsd	xmm4, QWORD PTR 56[rsp]
	andnpd	xmm0, xmm13
	cvtsi2sd	xmm2, rax
	movapd	xmm3, xmm2
	cmpnlesd	xmm3, xmm13
	andpd	xmm3, xmm4
	subsd	xmm2, xmm3
	movapd	xmm3, xmm2
	orpd	xmm3, xmm0
	jmp	.L124
	.p2align 4,,10
	.p2align 3
.L183:
	cvttsd2si	rax, xmm14
	pxor	xmm2, xmm2
	andnpd	xmm3, xmm14
	cvtsi2sd	xmm2, rax
	movapd	xmm1, xmm2
	cmpnlesd	xmm1, xmm14
	andpd	xmm1, xmm5
	subsd	xmm2, xmm1
	orpd	xmm2, xmm3
	movapd	xmm1, xmm2
	jmp	.L123
	.p2align 4,,10
	.p2align 3
.L187:
	ucomisd	xmm7, xmm2
	ja	.L179
	sqrtsd	xmm2, xmm2
.L143:
	subsd	xmm12, xmm2
	ucomisd	xmm12, xmm7
	jp	.L144
	je	.L154
.L144:
	comisd	xmm11, xmm12
	jbe	.L154
	movapd	xmm1, xmm12
	jmp	.L153
	.p2align 4,,10
	.p2align 3
.L186:
	ucomisd	xmm7, xmm2
	ja	.L178
	sqrtsd	xmm2, xmm2
.L135:
	subsd	xmm12, xmm2
	ucomisd	xmm12, xmm7
	jp	.L136
	je	.L155
.L136:
	comisd	xmm11, xmm12
	jbe	.L155
	movapd	xmm1, xmm12
	movapd	xmm11, xmm12
	mov	edi, 1
	jmp	.L155
	.p2align 4,,10
	.p2align 3
.L157:
	movsd	QWORD PTR 96[rsp], xmm3
	movsd	xmm3, QWORD PTR .LC5[rip]
	movq	r14, xmm3
	jmp	.L122
	.p2align 4,,10
	.p2align 3
.L156:
	movsd	xmm3, QWORD PTR .LC7[rip]
	movq	r15, xmm3
	movsd	xmm3, QWORD PTR .LC5[rip]
	movq	r14, xmm3
	movsd	QWORD PTR 72[rsp], xmm3
	movsd	xmm3, QWORD PTR .LC4[rip]
	movsd	QWORD PTR 56[rsp], xmm3
	movsd	QWORD PTR 96[rsp], xmm3
	jmp	.L122
.L176:
	movapd	xmm0, xmm9
	movaps	XMMWORD PTR 80[rsp], xmm3
	call	sqrt
	divsd	xmm10, xmm0
	divsd	xmm8, xmm0
	divsd	xmm6, xmm0
	movapd	xmm0, xmm9
	call	sqrt
	movapd	xmm3, XMMWORD PTR 80[rsp]
	movapd	xmm9, xmm0
	jmp	.L127
.L175:
	mov	QWORD PTR 408[rsp], rdx
	call	sqrt
	mov	rdx, QWORD PTR 408[rsp]
	jmp	.L121
.L179:
	movapd	xmm0, xmm2
	movaps	XMMWORD PTR 160[rsp], xmm3
	movsd	QWORD PTR 80[rsp], xmm1
	call	sqrt
	movsd	xmm1, QWORD PTR 80[rsp]
	movapd	xmm3, XMMWORD PTR 160[rsp]
	movapd	xmm2, xmm0
	jmp	.L143
.L178:
	movapd	xmm0, xmm2
	movaps	XMMWORD PTR 160[rsp], xmm3
	movsd	QWORD PTR 80[rsp], xmm1
	call	sqrt
	movsd	xmm1, QWORD PTR 80[rsp]
	movapd	xmm3, XMMWORD PTR 160[rsp]
	movapd	xmm2, xmm0
	jmp	.L135
	.seh_endproc
	.p2align 4
	.globl	shade
	.def	shade;	.scl	2;	.type	32;	.endef
	.seh_proc	shade
shade:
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
	sub	rsp, 552
	.seh_stackalloc	552
	movaps	XMMWORD PTR 384[rsp], xmm6
	.seh_savexmm	xmm6, 384
	movaps	XMMWORD PTR 400[rsp], xmm7
	.seh_savexmm	xmm7, 400
	movaps	XMMWORD PTR 416[rsp], xmm8
	.seh_savexmm	xmm8, 416
	movaps	XMMWORD PTR 432[rsp], xmm9
	.seh_savexmm	xmm9, 432
	movaps	XMMWORD PTR 448[rsp], xmm10
	.seh_savexmm	xmm10, 448
	movaps	XMMWORD PTR 464[rsp], xmm11
	.seh_savexmm	xmm11, 464
	movaps	XMMWORD PTR 480[rsp], xmm12
	.seh_savexmm	xmm12, 480
	movaps	XMMWORD PTR 496[rsp], xmm13
	.seh_savexmm	xmm13, 496
	movaps	XMMWORD PTR 512[rsp], xmm14
	.seh_savexmm	xmm14, 512
	movaps	XMMWORD PTR 528[rsp], xmm15
	.seh_savexmm	xmm15, 528
	.seh_endprologue
	lea	rbp, things[rip]
	movsd	xmm6, QWORD PTR 8[r8]
	movsd	xmm1, QWORD PTR 32[rdx]
	movsd	xmm0, QWORD PTR 24[rdx]
	movupd	xmm7, XMMWORD PTR 24[rdx]
	mulsd	xmm1, xmm6
	movapd	xmm3, xmm6
	mov	rsi, QWORD PTR [r8]
	movupd	xmm13, XMMWORD PTR [rdx]
	movsd	xmm9, QWORD PTR 40[rdx]
	mulsd	xmm0, xmm6
	unpcklpd	xmm6, xmm6
	movapd	xmm5, xmm7
	mulpd	xmm6, xmm7
	movsd	xmm14, QWORD PTR 16[rdx]
	unpckhpd	xmm5, xmm5
	mov	r12, rcx
	lea	rax, [rsi+rsi*4]
	movapd	xmm15, xmm5
	movapd	xmm2, xmm7
	mov	rdi, r9
	mulsd	xmm3, xmm9
	sal	rax, 4
	movupd	xmm12, XMMWORD PTR 16[rdx]
	movupd	xmm10, XMMWORD PTR 32[rdx]
	movapd	xmm4, XMMWORD PTR 48[rbp+rax]
	add	rax, rbp
	movapd	xmm11, xmm0
	cmp	QWORD PTR [rax], 1
	addsd	xmm0, QWORD PTR [rdx]
	addpd	xmm6, xmm13
	unpcklpd	xmm11, xmm1
	addsd	xmm1, QWORD PTR 8[rdx]
	movsd	xmm8, QWORD PTR 48[rax]
	movsd	xmm5, QWORD PTR 64[rax]
	addsd	xmm14, xmm3
	movq	rcx, xmm1
	movq	rbx, xmm6
	movsd	xmm1, QWORD PTR 56[rax]
	movaps	XMMWORD PTR 176[rsp], xmm6
	movsd	QWORD PTR 192[rsp], xmm14
	je	.L205
.L190:
	movapd	xmm0, xmm4
	movapd	xmm6, xmm8
	mov	rdx, rsi
	mov	rax, QWORD PTR 192[rsp]
	mulsd	xmm0, xmm2
	movapd	xmm2, xmm4
	movsd	QWORD PTR 224[rsp], xmm5
	lea	r13, 80[rsp]
	unpckhpd	xmm2, xmm2
	mov	QWORD PTR 160[rsp], rax
	mov	rax, QWORD PTR 224[rsp]
	lea	rcx, 304[rsp]
	mulsd	xmm2, xmm15
	mov	QWORD PTR 32[rsp], r13
	lea	r9, 112[rsp]
	lea	r8, 144[rsp]
	movaps	XMMWORD PTR 112[rsp], xmm4
	pxor	xmm8, xmm8
	addpd	xmm11, xmm13
	mov	QWORD PTR 128[rsp], rax
	addsd	xmm0, xmm2
	movapd	xmm2, xmm9
	mulsd	xmm2, xmm5
	addsd	xmm0, xmm2
	mulsd	xmm6, xmm0
	movapd	xmm2, xmm0
	mulsd	xmm2, xmm5
	movdqa	xmm5, XMMWORD PTR 176[rsp]
	mulsd	xmm1, xmm0
	unpcklpd	xmm0, xmm0
	mulpd	xmm0, xmm4
	movaps	XMMWORD PTR 144[rsp], xmm5
	addsd	xmm6, xmm6
	addsd	xmm2, xmm2
	addsd	xmm1, xmm1
	addpd	xmm0, xmm0
	unpcklpd	xmm3, xmm6
	subsd	xmm9, xmm2
	unpcklpd	xmm1, xmm2
	subpd	xmm10, xmm1
	movapd	xmm1, xmm3
	subpd	xmm7, xmm0
	movsd	QWORD PTR 256[rsp], xmm9
	addpd	xmm1, xmm12
	subpd	xmm12, xmm3
	mov	rax, QWORD PTR 256[rsp]
	movaps	XMMWORD PTR 80[rsp], xmm7
	movsd	xmm12, xmm1
	mov	QWORD PTR 96[rsp], rax
	call	getNaturalColor
	pxor	xmm1, xmm1
	movapd	xmm7, XMMWORD PTR 304[rsp]
	addsd	xmm8, QWORD PTR 320[rsp]
	addpd	xmm7, xmm1
	cmp	rdi, 4
	jle	.L206
	movapd	xmm1, XMMWORD PTR .LC16[rip]
	movsd	xmm0, QWORD PTR .LC5[rip]
.L194:
	addpd	xmm1, xmm7
	addsd	xmm0, xmm8
	mov	rax, r12
	movaps	xmm6, XMMWORD PTR 384[rsp]
	movaps	xmm7, XMMWORD PTR 400[rsp]
	movaps	xmm8, XMMWORD PTR 416[rsp]
	movaps	xmm9, XMMWORD PTR 432[rsp]
	movaps	xmm10, XMMWORD PTR 448[rsp]
	movaps	xmm11, XMMWORD PTR 464[rsp]
	movups	XMMWORD PTR [r12], xmm1
	movaps	xmm12, XMMWORD PTR 480[rsp]
	movaps	xmm13, XMMWORD PTR 496[rsp]
	movsd	QWORD PTR 16[r12], xmm0
	movaps	xmm14, XMMWORD PTR 512[rsp]
	movaps	xmm15, XMMWORD PTR 528[rsp]
	add	rsp, 552
	pop	rbx
	pop	rsi
	pop	rdi
	pop	rbp
	pop	r12
	pop	r13
	ret
	.p2align 4,,10
	.p2align 3
.L206:
	lea	rcx, 272[rsp]
	lea	r8, 1[rdi]
	mov	rdx, r13
	movaps	XMMWORD PTR 80[rsp], xmm11
	movaps	XMMWORD PTR 96[rsp], xmm12
	movaps	XMMWORD PTR 112[rsp], xmm10
	call	traceRay
	lea	rax, [rsi+rsi*4]
	sal	rax, 4
	cmp	QWORD PTR 8[rbp+rax], 1
	je	.L199
	movq	xmm1, QWORD PTR .LC11[rip]
	movsd	xmm3, QWORD PTR .LC10[rip]
	movapd	xmm0, xmm14
	andpd	xmm0, xmm1
	movapd	xmm2, xmm1
	ucomisd	xmm3, xmm0
	ja	.L207
.L196:
	movq	xmm2, rbx
	movq	xmm0, rbx
	andpd	xmm2, xmm1
	ucomisd	xmm3, xmm2
	ja	.L208
.L197:
	addsd	xmm14, xmm0
	movsd	xmm0, QWORD PTR .LC6[rip]
	cvttsd2si	rax, xmm14
	test	al, 1
	jne	.L209
.L195:
	movapd	xmm1, xmm0
	mulsd	xmm0, QWORD PTR 288[rsp]
	unpcklpd	xmm1, xmm1
	mulpd	xmm1, XMMWORD PTR 272[rsp]
	jmp	.L194
	.p2align 4,,10
	.p2align 3
.L208:
	cvttsd2si	rax, xmm0
	pxor	xmm2, xmm2
	movsd	xmm4, QWORD PTR .LC4[rip]
	andnpd	xmm1, xmm0
	cvtsi2sd	xmm2, rax
	movapd	xmm3, xmm2
	cmpnlesd	xmm3, xmm0
	andpd	xmm3, xmm4
	subsd	xmm2, xmm3
	orpd	xmm2, xmm1
	movapd	xmm0, xmm2
	jmp	.L197
	.p2align 4,,10
	.p2align 3
.L207:
	cvttsd2si	rax, xmm14
	pxor	xmm0, xmm0
	andnpd	xmm2, xmm14
	movsd	xmm5, QWORD PTR .LC4[rip]
	cvtsi2sd	xmm0, rax
	movapd	xmm4, xmm0
	cmpnlesd	xmm4, xmm14
	andpd	xmm4, xmm5
	subsd	xmm0, xmm4
	orpd	xmm0, xmm2
	movapd	xmm14, xmm0
	jmp	.L196
	.p2align 4,,10
	.p2align 3
.L209:
	movsd	xmm0, QWORD PTR .LC8[rip]
	jmp	.L195
	.p2align 4,,10
	.p2align 3
.L205:
	subpd	xmm6, XMMWORD PTR 16[rax]
	movapd	xmm8, xmm0
	movapd	xmm5, xmm14
	subsd	xmm5, QWORD PTR 32[rax]
	movq	xmm1, rcx
	subsd	xmm8, QWORD PTR 16[rax]
	subsd	xmm1, QWORD PTR 24[rax]
	movapd	xmm4, xmm6
	movapd	xmm0, xmm6
	mulsd	xmm0, xmm6
	unpckhpd	xmm4, xmm4
	mulsd	xmm4, xmm4
	addsd	xmm4, xmm0
	movapd	xmm0, xmm5
	mulsd	xmm0, xmm5
	addsd	xmm0, xmm4
	pxor	xmm4, xmm4
	ucomisd	xmm4, xmm0
	ja	.L204
	sqrtsd	xmm0, xmm0
.L193:
	divsd	xmm5, xmm0
	movapd	xmm4, xmm0
	unpcklpd	xmm4, xmm4
	divpd	xmm6, xmm4
	movapd	xmm4, xmm6
	movapd	xmm8, xmm6
	movapd	xmm1, xmm6
	unpckhpd	xmm1, xmm1
	jmp	.L190
	.p2align 4,,10
	.p2align 3
.L199:
	movsd	xmm0, QWORD PTR .LC6[rip]
	jmp	.L195
.L204:
	movsd	QWORD PTR 64[rsp], xmm1
	movsd	QWORD PTR 56[rsp], xmm5
	movsd	QWORD PTR 48[rsp], xmm3
	movsd	QWORD PTR 72[rsp], xmm7
	call	sqrt
	movsd	xmm2, QWORD PTR 72[rsp]
	movsd	xmm1, QWORD PTR 64[rsp]
	movsd	xmm5, QWORD PTR 56[rsp]
	movsd	xmm3, QWORD PTR 48[rsp]
	jmp	.L193
	.seh_endproc
	.p2align 4
	.globl	traceRay
	.def	traceRay;	.scl	2;	.type	32;	.endef
	.seh_proc	traceRay
traceRay:
	push	r12
	.seh_pushreg	r12
	push	rbx
	.seh_pushreg	rbx
	sub	rsp, 264
	.seh_stackalloc	264
	movaps	XMMWORD PTR 112[rsp], xmm6
	.seh_savexmm	xmm6, 112
	movaps	XMMWORD PTR 128[rsp], xmm7
	.seh_savexmm	xmm7, 128
	movaps	XMMWORD PTR 144[rsp], xmm8
	.seh_savexmm	xmm8, 144
	movaps	XMMWORD PTR 160[rsp], xmm9
	.seh_savexmm	xmm9, 160
	movaps	XMMWORD PTR 176[rsp], xmm10
	.seh_savexmm	xmm10, 176
	movaps	XMMWORD PTR 192[rsp], xmm11
	.seh_savexmm	xmm11, 192
	movaps	XMMWORD PTR 208[rsp], xmm12
	.seh_savexmm	xmm12, 208
	movaps	XMMWORD PTR 224[rsp], xmm13
	.seh_savexmm	xmm13, 224
	movaps	XMMWORD PTR 240[rsp], xmm14
	.seh_savexmm	xmm14, 240
	.seh_endprologue
	pxor	xmm8, xmm8
	movsd	xmm6, QWORD PTR 24[rdx]
	movsd	xmm9, QWORD PTR 40[rdx]
	movsd	xmm10, QWORD PTR 32[rdx]
	movsd	xmm11, QWORD PTR [rdx]
	movapd	xmm0, xmm6
	movapd	xmm1, xmm9
	movsd	xmm12, QWORD PTR 8[rdx]
	movsd	xmm13, QWORD PTR 16[rdx]
	mulsd	xmm0, xmm8
	mulsd	xmm1, xmm8
	mov	r12, rcx
	addsd	xmm0, xmm10
	addsd	xmm0, xmm1
	comisd	xmm8, xmm0
	ja	.L251
	movsd	xmm7, QWORD PTR .LC12[rip]
	movapd	xmm14, xmm8
	mov	rbx, -1
.L211:
	movapd	xmm1, xmm8
	movapd	xmm2, xmm6
	movsd	xmm0, QWORD PTR .LC4[rip]
	movapd	xmm5, xmm10
	subsd	xmm1, xmm11
	movsd	xmm3, QWORD PTR .LC13[rip]
	movapd	xmm4, xmm0
	subsd	xmm4, xmm12
	subsd	xmm3, xmm13
	mulsd	xmm2, xmm1
	mulsd	xmm5, xmm4
	addsd	xmm2, xmm5
	movapd	xmm5, xmm9
	mulsd	xmm5, xmm3
	addsd	xmm2, xmm5
	comisd	xmm2, xmm8
	jb	.L217
	mulsd	xmm1, xmm1
	mulsd	xmm4, xmm4
	mulsd	xmm3, xmm3
	addsd	xmm1, xmm4
	addsd	xmm1, xmm3
	movapd	xmm3, xmm2
	mulsd	xmm3, xmm2
	subsd	xmm1, xmm3
	subsd	xmm0, xmm1
	comisd	xmm0, xmm8
	jnb	.L252
	.p2align 4,,10
	.p2align 3
.L217:
	movsd	xmm2, QWORD PTR .LC5[rip]
	movsd	xmm0, QWORD PTR .LC14[rip]
	movsd	xmm1, QWORD PTR .LC3[rip]
	subsd	xmm2, xmm12
	subsd	xmm0, xmm11
	subsd	xmm1, xmm13
	mulsd	xmm6, xmm0
	mulsd	xmm10, xmm2
	mulsd	xmm9, xmm1
	addsd	xmm6, xmm10
	addsd	xmm6, xmm9
	comisd	xmm6, xmm8
	jb	.L234
	mulsd	xmm2, xmm2
	mulsd	xmm0, xmm0
	mulsd	xmm1, xmm1
	addsd	xmm0, xmm2
	movapd	xmm2, xmm6
	mulsd	xmm2, xmm6
	addsd	xmm1, xmm0
	movsd	xmm0, QWORD PTR .LC15[rip]
	subsd	xmm1, xmm2
	subsd	xmm0, xmm1
	comisd	xmm0, xmm8
	jnb	.L253
	.p2align 4,,10
	.p2align 3
.L234:
	movq	rax, xmm14
	cmp	rbx, -1
	jne	.L236
	mov	QWORD PTR 16[r12], 0x000000000
	pxor	xmm0, xmm0
	movups	XMMWORD PTR [r12], xmm0
.L250:
	movaps	xmm6, XMMWORD PTR 112[rsp]
	mov	rax, r12
	movaps	xmm7, XMMWORD PTR 128[rsp]
	movaps	xmm8, XMMWORD PTR 144[rsp]
	movaps	xmm9, XMMWORD PTR 160[rsp]
	movaps	xmm10, XMMWORD PTR 176[rsp]
	movaps	xmm11, XMMWORD PTR 192[rsp]
	movaps	xmm12, XMMWORD PTR 208[rsp]
	movaps	xmm13, XMMWORD PTR 224[rsp]
	movaps	xmm14, XMMWORD PTR 240[rsp]
	add	rsp, 264
	pop	rbx
	pop	r12
	ret
	.p2align 4,,10
	.p2align 3
.L251:
	movapd	xmm7, xmm11
	movapd	xmm1, xmm13
	mulsd	xmm7, xmm8
	mulsd	xmm1, xmm8
	addsd	xmm7, xmm12
	addsd	xmm7, xmm1
	addsd	xmm7, xmm8
	xorpd	xmm7, XMMWORD PTR .LC1[rip]
	divsd	xmm7, xmm0
	movsd	xmm0, QWORD PTR .LC12[rip]
	comisd	xmm0, xmm7
	jbe	.L247
	movapd	xmm14, xmm7
	xor	ebx, ebx
	jmp	.L211
	.p2align 4,,10
	.p2align 3
.L247:
	movapd	xmm14, xmm8
	mov	rbx, -1
	movapd	xmm7, xmm0
	jmp	.L211
	.p2align 4,,10
	.p2align 3
.L253:
	ucomisd	xmm8, xmm0
	ja	.L249
	sqrtsd	xmm0, xmm0
.L229:
	subsd	xmm6, xmm0
	ucomisd	xmm6, xmm8
	jp	.L230
	je	.L234
.L230:
	comisd	xmm7, xmm6
	jbe	.L234
	mov	ebx, 2
	movq	rax, xmm6
.L236:
	movdqu	xmm3, XMMWORD PTR [rdx]
	mov	r9, r8
	mov	rcx, r12
	lea	r8, 48[rsp]
	movaps	XMMWORD PTR 64[rsp], xmm3
	movdqu	xmm4, XMMWORD PTR 16[rdx]
	movaps	XMMWORD PTR 80[rsp], xmm4
	movdqu	xmm3, XMMWORD PTR 32[rdx]
	lea	rdx, 64[rsp]
	mov	QWORD PTR 48[rsp], rbx
	mov	QWORD PTR 56[rsp], rax
	movaps	XMMWORD PTR 96[rsp], xmm3
	call	shade
	jmp	.L250
	.p2align 4,,10
	.p2align 3
.L252:
	ucomisd	xmm8, xmm0
	ja	.L254
	sqrtsd	xmm0, xmm0
.L223:
	subsd	xmm2, xmm0
	ucomisd	xmm2, xmm8
	jp	.L221
	je	.L217
.L221:
	comisd	xmm7, xmm2
	jbe	.L217
	movapd	xmm14, xmm2
	movapd	xmm7, xmm2
	mov	ebx, 1
	jmp	.L217
.L249:
	mov	QWORD PTR 304[rsp], r8
	mov	QWORD PTR 296[rsp], rdx
	call	sqrt
	mov	r8, QWORD PTR 304[rsp]
	mov	rdx, QWORD PTR 296[rsp]
	jmp	.L229
.L254:
	mov	QWORD PTR 304[rsp], r8
	mov	QWORD PTR 296[rsp], rdx
	movsd	QWORD PTR 40[rsp], xmm2
	call	sqrt
	movsd	xmm2, QWORD PTR 40[rsp]
	mov	rdx, QWORD PTR 296[rsp]
	mov	r8, QWORD PTR 304[rsp]
	jmp	.L223
	.seh_endproc
	.p2align 4
	.globl	getPoint
	.def	getPoint;	.scl	2;	.type	32;	.endef
	.seh_proc	getPoint
getPoint:
	sub	rsp, 72
	.seh_stackalloc	72
	movaps	XMMWORD PTR 32[rsp], xmm6
	.seh_savexmm	xmm6, 32
	movaps	XMMWORD PTR 48[rsp], xmm7
	.seh_savexmm	xmm7, 48
	.seh_endprologue
	pxor	xmm2, xmm2
	pxor	xmm0, xmm0
	pxor	xmm1, xmm1
	movsd	xmm3, QWORD PTR .LC5[rip]
	movupd	xmm7, XMMWORD PTR 48[r9]
	movupd	xmm5, XMMWORD PTR [r9]
	cvtsi2sd	xmm2, QWORD PTR 112[rsp]
	mov	rax, rcx
	cvtsi2sd	xmm0, r8
	cvtsi2sd	xmm1, rdx
	movapd	xmm4, xmm2
	mulsd	xmm4, xmm3
	subsd	xmm0, xmm4
	xorpd	xmm0, XMMWORD PTR .LC1[rip]
	subsd	xmm1, xmm4
	movapd	xmm6, xmm0
	mulsd	xmm6, xmm3
	mulsd	xmm1, xmm3
	movupd	xmm3, XMMWORD PTR 24[r9]
	divsd	xmm6, xmm2
	divsd	xmm1, xmm2
	movapd	xmm0, xmm6
	mulsd	xmm6, QWORD PTR 64[r9]
	unpcklpd	xmm0, xmm0
	mulpd	xmm7, xmm0
	movapd	xmm0, xmm1
	mulsd	xmm1, QWORD PTR 40[r9]
	unpcklpd	xmm0, xmm0
	mulpd	xmm0, xmm3
	addsd	xmm6, xmm1
	addsd	xmm6, QWORD PTR 16[r9]
	addpd	xmm7, xmm0
	movapd	xmm1, xmm6
	addpd	xmm7, xmm5
	mulsd	xmm1, xmm6
	movapd	xmm5, xmm7
	movapd	xmm0, xmm7
	mulsd	xmm0, xmm7
	unpckhpd	xmm5, xmm5
	movapd	xmm2, xmm5
	mulsd	xmm2, xmm5
	addsd	xmm0, xmm2
	addsd	xmm0, xmm1
	pxor	xmm1, xmm1
	ucomisd	xmm1, xmm0
	ja	.L260
	sqrtsd	xmm0, xmm0
.L258:
	divsd	xmm6, xmm0
	movapd	xmm1, xmm0
	unpcklpd	xmm1, xmm1
	divpd	xmm7, xmm1
	movsd	QWORD PTR 16[rax], xmm6
	movups	XMMWORD PTR [rax], xmm7
	movaps	xmm6, XMMWORD PTR 32[rsp]
	movaps	xmm7, XMMWORD PTR 48[rsp]
	add	rsp, 72
	ret
.L260:
	mov	QWORD PTR 80[rsp], rcx
	call	sqrt
	mov	rax, QWORD PTR 80[rsp]
	jmp	.L258
	.seh_endproc
	.p2align 4
	.globl	channel
	.def	channel;	.scl	2;	.type	32;	.endef
	.seh_proc	channel
channel:
	sub	rsp, 40
	.seh_stackalloc	40
	.seh_endprologue
	mulsd	xmm0, QWORD PTR .LC17[rip]
	call	round
	cvttsd2si	rax, xmm0
	cqo
	shr	rdx, 56
	add	rax, rdx
	movzx	eax, al
	sub	rax, rdx
	add	rsp, 40
	ret
	.seh_endproc
	.p2align 4
	.globl	render
	.def	render;	.scl	2;	.type	32;	.endef
	.seh_proc	render
render:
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
	sub	rsp, 488
	.seh_stackalloc	488
	movaps	XMMWORD PTR 320[rsp], xmm6
	.seh_savexmm	xmm6, 320
	movaps	XMMWORD PTR 336[rsp], xmm7
	.seh_savexmm	xmm7, 336
	movaps	XMMWORD PTR 352[rsp], xmm8
	.seh_savexmm	xmm8, 352
	movaps	XMMWORD PTR 368[rsp], xmm9
	.seh_savexmm	xmm9, 368
	movaps	XMMWORD PTR 384[rsp], xmm10
	.seh_savexmm	xmm10, 384
	movaps	XMMWORD PTR 400[rsp], xmm11
	.seh_savexmm	xmm11, 400
	movaps	XMMWORD PTR 416[rsp], xmm12
	.seh_savexmm	xmm12, 416
	movaps	XMMWORD PTR 432[rsp], xmm13
	.seh_savexmm	xmm13, 432
	movaps	XMMWORD PTR 448[rsp], xmm14
	.seh_savexmm	xmm14, 448
	movaps	XMMWORD PTR 464[rsp], xmm15
	.seh_savexmm	xmm15, 464
	.seh_endprologue
	mov	rdi, rcx
	mov	r13, r8
	test	r8, r8
	jle	.L262
	pxor	xmm2, xmm2
	movsd	xmm12, QWORD PTR 88[rdx]
	xor	ebx, ebx
	xor	esi, esi
	cvtsi2sd	xmm2, r8
	pxor	xmm8, xmm8
	movapd	xmm3, xmm2
	movsd	QWORD PTR 40[rsp], xmm2
	movsd	xmm2, QWORD PTR .LC5[rip]
	mulsd	xmm3, xmm2
	movsd	QWORD PTR 64[rsp], xmm3
	movupd	xmm3, XMMWORD PTR 72[rdx]
	movapd	xmm5, xmm3
	movaps	XMMWORD PTR 112[rsp], xmm3
	movapd	xmm13, xmm3
	movsd	xmm3, QWORD PTR 64[rdx]
	unpckhpd	xmm5, xmm5
	movsd	QWORD PTR 136[rsp], xmm3
	movupd	xmm3, XMMWORD PTR 48[rdx]
	movapd	xmm14, xmm5
	movaps	XMMWORD PTR 144[rsp], xmm3
	movupd	xmm3, XMMWORD PTR [rdx]
	movaps	XMMWORD PTR 80[rsp], xmm3
	movupd	xmm3, XMMWORD PTR 24[rdx]
	movaps	XMMWORD PTR 96[rsp], xmm3
	movsd	xmm3, QWORD PTR 16[rdx]
	movsd	QWORD PTR 72[rsp], xmm3
	movsd	xmm3, QWORD PTR 40[rdx]
	movsd	QWORD PTR 128[rsp], xmm3
	movsd	xmm3, QWORD PTR .LC12[rip]
	.p2align 4,,10
	.p2align 3
.L264:
	pxor	xmm15, xmm15
	lea	rbp, [rbx+rbx*2]
	xor	r12d, r12d
	cvtsi2sd	xmm15, rsi
	subsd	xmm15, QWORD PTR 64[rsp]
	add	rbp, rdi
	xorpd	xmm15, XMMWORD PTR .LC1[rip]
	mulsd	xmm15, xmm2
	divsd	xmm15, QWORD PTR 40[rsp]
	movapd	xmm0, xmm15
	mulsd	xmm15, QWORD PTR 136[rsp]
	unpcklpd	xmm0, xmm0
	mulpd	xmm0, XMMWORD PTR 144[rsp]
	movaps	XMMWORD PTR 48[rsp], xmm0
	jmp	.L286
	.p2align 4,,10
	.p2align 3
.L305:
	movq	r15, xmm8
	mov	r14, -1
	movapd	xmm7, xmm3
.L268:
	movapd	xmm0, xmm8
	movapd	xmm11, xmm10
	movsd	xmm4, QWORD PTR .LC4[rip]
	movapd	xmm5, xmm9
	subsd	xmm0, xmm13
	movsd	xmm1, QWORD PTR .LC13[rip]
	subsd	xmm4, xmm14
	subsd	xmm1, xmm12
	mulsd	xmm11, xmm0
	mulsd	xmm5, xmm4
	addsd	xmm5, xmm11
	movapd	xmm11, xmm6
	mulsd	xmm11, xmm1
	addsd	xmm11, xmm5
	comisd	xmm11, xmm8
	jb	.L291
	mulsd	xmm0, xmm0
	mulsd	xmm4, xmm4
	mulsd	xmm1, xmm1
	addsd	xmm4, xmm0
	addsd	xmm4, xmm1
	movapd	xmm1, xmm11
	mulsd	xmm1, xmm11
	movapd	xmm0, xmm4
	subsd	xmm0, xmm1
	movsd	xmm1, QWORD PTR .LC4[rip]
	subsd	xmm1, xmm0
	comisd	xmm1, xmm8
	jnb	.L308
	.p2align 4,,10
	.p2align 3
.L291:
	movsd	xmm0, QWORD PTR .LC14[rip]
	movapd	xmm4, xmm2
	movsd	xmm1, QWORD PTR .LC3[rip]
	subsd	xmm4, xmm14
	subsd	xmm0, xmm13
	subsd	xmm1, xmm12
	mulsd	xmm9, xmm4
	mulsd	xmm10, xmm0
	mulsd	xmm6, xmm1
	addsd	xmm9, xmm10
	addsd	xmm6, xmm9
	comisd	xmm6, xmm8
	jb	.L289
	mulsd	xmm0, xmm0
	mulsd	xmm4, xmm4
	mulsd	xmm1, xmm1
	addsd	xmm4, xmm0
	addsd	xmm4, xmm1
	movapd	xmm1, xmm6
	mulsd	xmm1, xmm6
	movapd	xmm0, xmm4
	subsd	xmm0, xmm1
	movsd	xmm1, QWORD PTR .LC15[rip]
	subsd	xmm1, xmm0
	comisd	xmm1, xmm8
	jnb	.L309
	.p2align 4,,10
	.p2align 3
.L289:
	cmp	r14, -1
	jne	.L287
	xor	eax, eax
	xor	r15d, r15d
	xor	r14d, r14d
.L290:
	mov	BYTE PTR 2[rbp], al
	lea	rax, 1[r12]
	add	rbp, 3
	mov	BYTE PTR -3[rbp], r14b
	mov	BYTE PTR -2[rbp], r15b
	cmp	r13, rax
	je	.L310
	mov	r12, rax
.L286:
	pxor	xmm6, xmm6
	cvtsi2sd	xmm6, r12
	subsd	xmm6, QWORD PTR 64[rsp]
	mulsd	xmm6, xmm2
	divsd	xmm6, QWORD PTR 40[rsp]
	movapd	xmm1, xmm6
	mulsd	xmm6, QWORD PTR 128[rsp]
	unpcklpd	xmm1, xmm1
	mulpd	xmm1, XMMWORD PTR 96[rsp]
	addpd	xmm1, XMMWORD PTR 48[rsp]
	addpd	xmm1, XMMWORD PTR 80[rsp]
	movapd	xmm5, xmm1
	movapd	xmm0, xmm1
	addsd	xmm6, xmm15
	mulsd	xmm0, xmm1
	unpckhpd	xmm5, xmm5
	addsd	xmm6, QWORD PTR 72[rsp]
	movapd	xmm4, xmm5
	mulsd	xmm4, xmm5
	addsd	xmm0, xmm4
	movapd	xmm4, xmm6
	mulsd	xmm4, xmm6
	addsd	xmm0, xmm4
	ucomisd	xmm8, xmm0
	ja	.L304
	sqrtsd	xmm0, xmm0
.L267:
	divsd	xmm6, xmm0
	movapd	xmm4, xmm0
	movsd	QWORD PTR 288[rsp], xmm12
	unpcklpd	xmm4, xmm4
	divpd	xmm1, xmm4
	movsd	QWORD PTR 312[rsp], xmm6
	movapd	xmm0, xmm1
	movapd	xmm5, xmm1
	movapd	xmm10, xmm1
	movups	XMMWORD PTR 296[rsp], xmm1
	mulsd	xmm0, xmm8
	movapd	xmm1, xmm6
	unpckhpd	xmm5, xmm5
	mulsd	xmm1, xmm8
	movapd	xmm9, xmm5
	movapd	xmm5, XMMWORD PTR 112[rsp]
	movaps	XMMWORD PTR 272[rsp], xmm5
	addsd	xmm0, xmm9
	addsd	xmm0, xmm1
	comisd	xmm8, xmm0
	jbe	.L305
	movapd	xmm7, xmm13
	movapd	xmm1, xmm12
	mulsd	xmm7, xmm8
	mulsd	xmm1, xmm8
	addsd	xmm7, xmm14
	addsd	xmm7, xmm1
	addsd	xmm7, xmm8
	xorpd	xmm7, XMMWORD PTR .LC1[rip]
	divsd	xmm7, xmm0
	comisd	xmm3, xmm7
	jbe	.L305
	movq	r15, xmm7
	xor	r14d, r14d
	jmp	.L268
	.p2align 4,,10
	.p2align 3
.L309:
	ucomisd	xmm8, xmm1
	ja	.L307
	sqrtsd	xmm1, xmm1
.L283:
	subsd	xmm6, xmm1
	ucomisd	xmm6, xmm8
	jp	.L284
	je	.L289
.L284:
	comisd	xmm7, xmm6
	jbe	.L289
	mov	r14d, 2
	movq	r15, xmm6
.L287:
	movdqa	xmm3, XMMWORD PTR 272[rsp]
	lea	rcx, 240[rsp]
	movdqa	xmm2, XMMWORD PTR 288[rsp]
	lea	rdx, 192[rsp]
	xor	r9d, r9d
	lea	r8, 176[rsp]
	mov	QWORD PTR 176[rsp], r14
	movaps	XMMWORD PTR 192[rsp], xmm3
	movdqa	xmm3, XMMWORD PTR 304[rsp]
	movaps	XMMWORD PTR 208[rsp], xmm2
	movaps	XMMWORD PTR 224[rsp], xmm3
	mov	QWORD PTR 184[rsp], r15
	call	shade
	movsd	xmm4, QWORD PTR .LC17[rip]
	movdqa	xmm3, XMMWORD PTR .LC11[rip]
	movsd	xmm5, QWORD PTR .LC10[rip]
	movsd	xmm2, QWORD PTR .LC5[rip]
	movsd	xmm0, QWORD PTR 240[rsp]
	mulsd	xmm0, xmm4
	movapd	xmm1, xmm0
	andpd	xmm1, xmm3
	ucomisd	xmm5, xmm1
	jbe	.Lrender_round_slow
	cvttsd2si	r14, xmm1
	pxor	xmm0, xmm0
	cvtsi2sd	xmm0, r14
	subsd	xmm1, xmm0
	xor	ecx, ecx
	ucomisd	xmm1, xmm2
	setnb	cl
	add	r14, rcx
	mov	rcx, QWORD PTR 240[rsp]
	sar	rcx, 63
	xor	r14, rcx
	sub	r14, rcx
	movsd	xmm0, QWORD PTR 248[rsp]
	mulsd	xmm0, xmm4
	movapd	xmm1, xmm0
	andpd	xmm1, xmm3
	ucomisd	xmm5, xmm1
	jbe	.Lrender_round_slow
	cvttsd2si	r15, xmm1
	pxor	xmm0, xmm0
	cvtsi2sd	xmm0, r15
	subsd	xmm1, xmm0
	xor	ecx, ecx
	ucomisd	xmm1, xmm2
	setnb	cl
	add	r15, rcx
	mov	rcx, QWORD PTR 248[rsp]
	sar	rcx, 63
	xor	r15, rcx
	sub	r15, rcx
	movsd	xmm0, QWORD PTR 256[rsp]
	mulsd	xmm0, xmm4
	movapd	xmm1, xmm0
	andpd	xmm1, xmm3
	ucomisd	xmm5, xmm1
	jbe	.Lrender_round_slow
	cvttsd2si	rax, xmm1
	pxor	xmm0, xmm0
	cvtsi2sd	xmm0, rax
	subsd	xmm1, xmm0
	xor	ecx, ecx
	ucomisd	xmm1, xmm2
	setnb	cl
	add	rax, rcx
	mov	rcx, QWORD PTR 256[rsp]
	sar	rcx, 63
	xor	rax, rcx
	sub	rax, rcx
	movsd	xmm3, QWORD PTR .LC12[rip]
	jmp	.L290
.Lrender_round_slow:
	movsd	xmm0, QWORD PTR .LC17[rip]
	mulsd	xmm0, QWORD PTR 240[rsp]
	call	round
	cvttsd2si	r14, xmm0
	movsd	xmm0, QWORD PTR .LC17[rip]
	mulsd	xmm0, QWORD PTR 248[rsp]
	call	round
	cvttsd2si	r15, xmm0
	movsd	xmm0, QWORD PTR .LC17[rip]
	mulsd	xmm0, QWORD PTR 256[rsp]
	call	round
	mov	rcx, QWORD PTR .LC5[rip]
	mov	rdx, QWORD PTR .LC12[rip]
	cvttsd2si	rax, xmm0
	movq	xmm2, rcx
	movq	xmm3, rdx
	jmp	.L290
	.p2align 4,,10
	.p2align 3
.L310:
	lea	rax, 1[rsi]
	add	rbx, r13
	cmp	r12, rsi
	je	.L262
	mov	rsi, rax
	jmp	.L264
	.p2align 4,,10
	.p2align 3
.L308:
	ucomisd	xmm8, xmm1
	ja	.L306
	sqrtsd	xmm1, xmm1
.L275:
	subsd	xmm11, xmm1
	ucomisd	xmm11, xmm8
	jp	.L276
	je	.L291
.L276:
	comisd	xmm7, xmm11
	jbe	.L291
	movq	r15, xmm11
	movapd	xmm7, xmm11
	mov	r14d, 1
	jmp	.L291
.L262:
	movaps	xmm6, XMMWORD PTR 320[rsp]
	movaps	xmm7, XMMWORD PTR 336[rsp]
	movaps	xmm8, XMMWORD PTR 352[rsp]
	movaps	xmm9, XMMWORD PTR 368[rsp]
	movaps	xmm10, XMMWORD PTR 384[rsp]
	movaps	xmm11, XMMWORD PTR 400[rsp]
	movaps	xmm12, XMMWORD PTR 416[rsp]
	movaps	xmm13, XMMWORD PTR 432[rsp]
	movaps	xmm14, XMMWORD PTR 448[rsp]
	movaps	xmm15, XMMWORD PTR 464[rsp]
	add	rsp, 488
	pop	rbx
	pop	rsi
	pop	rdi
	pop	rbp
	pop	r12
	pop	r13
	pop	r14
	pop	r15
	ret
.L304:
	movaps	XMMWORD PTR 160[rsp], xmm1
	call	sqrt
	mov	rax, QWORD PTR .LC5[rip]
	movapd	xmm1, XMMWORD PTR 160[rsp]
	movq	xmm2, rax
	mov	rax, QWORD PTR .LC12[rip]
	movq	xmm3, rax
	jmp	.L267
.L306:
	movapd	xmm0, xmm1
	call	sqrt
	mov	rax, QWORD PTR .LC5[rip]
	movapd	xmm1, xmm0
	movq	xmm2, rax
	mov	rax, QWORD PTR .LC12[rip]
	movq	xmm3, rax
	jmp	.L275
.L307:
	movapd	xmm0, xmm1
	call	sqrt
	mov	rax, QWORD PTR .LC5[rip]
	movapd	xmm1, xmm0
	movq	xmm2, rax
	mov	rax, QWORD PTR .LC12[rip]
	movq	xmm3, rax
	jmp	.L283
	.seh_endproc
	.section .rdata,"dr"
	.align 32
lights:
	.long	0
	.long	-1073741824
	.long	0
	.long	1074003968
	.long	0
	.long	0
	.long	-171798692
	.long	1071602728
	.long	515396076
	.long	1068624773
	.long	515396076
	.long	1068624773
	.long	0
	.long	1073217536
	.long	0
	.long	1074003968
	.long	0
	.long	1073217536
	.long	515396076
	.long	1068624773
	.long	515396076
	.long	1068624773
	.long	-171798692
	.long	1071602728
	.long	0
	.long	1073217536
	.long	0
	.long	1074003968
	.long	0
	.long	-1074266112
	.long	515396076
	.long	1068624773
	.long	-171798692
	.long	1071602728
	.long	1443109011
	.long	1068641550
	.long	0
	.long	0
	.long	0
	.long	1074528256
	.long	0
	.long	0
	.long	-1374389535
	.long	1070260551
	.long	-1374389535
	.long	1070260551
	.long	1717986918
	.long	1071015526
	.align 32
things:
	.quad	0
	.quad	0
	.space 32
	.long	0
	.long	0
	.long	0
	.long	1072693248
	.long	0
	.long	0
	.space 8
	.quad	1
	.quad	1
	.long	0
	.long	0
	.long	0
	.long	1072693248
	.long	0
	.long	-1076887552
	.long	0
	.long	1072693248
	.space 32
	.quad	1
	.quad	1
	.long	0
	.long	-1074790400
	.long	0
	.long	1071644672
	.long	0
	.long	1073217536
	.long	0
	.long	1070596096
	.space 32
	.align 16
.LC1:
	.long	0
	.long	-2147483648
	.long	0
	.long	0
	.align 16
.LC2:
	.long	0
	.long	1073217536
	.long	0
	.long	1073217536
	.set	.LC3,.LC2
	.align 8
.LC4:
	.long	0
	.long	1072693248
	.set	.LC5,.LC16
	.align 8
.LC6:
	.long	1717986918
	.long	1072064102
	.align 8
.LC7:
	.long	0
	.long	1081032704
	.align 8
.LC8:
	.long	-1717986918
	.long	1069128089
	.align 8
.LC9:
	.long	0
	.long	1080213504
	.align 8
.LC10:
	.long	0
	.long	1127219200
	.align 16
.LC11:
	.long	-1
	.long	2147483647
	.long	0
	.long	0
	.align 8
.LC12:
	.long	0
	.long	1093567616
	.align 8
.LC13:
	.long	0
	.long	-1076887552
	.align 8
.LC14:
	.long	0
	.long	-1074790400
	.align 8
.LC15:
	.long	0
	.long	1070596096
	.align 16
.LC16:
	.long	0
	.long	1071644672
	.long	0
	.long	1071644672
	.align 8
.LC17:
	.long	0
	.long	1081073664
	.ident	"GCC: (MinGW-W64 x86_64-posix-seh, built by Brecht Sanders) 11.1.0"
	.def	sqrt;	.scl	2;	.type	32;	.endef
	.def	pow;	.scl	2;	.type	32;	.endef
	.def	round;	.scl	2;	.type	32;	.endef
