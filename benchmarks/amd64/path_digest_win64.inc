/* Handwritten SSE2 Win64 leaf. Read at most size*size bytes, including tails.
 * Coverage >16 contributes zero. sum <= 8*n*(n+1) <= 16*n*n for n>=1,
 * so the C overflow guard cannot reject a valid contribution.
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
	movdqa xmm5, XMMWORD PTR .Lpd_limit[rip]
	test r11d, r11d
	jz .Lpd_tail
.Lpd_block:
	movdqu xmm0, XMMWORD PTR [rcx+rax]
	movdqa xmm1, xmm0
	psubusb xmm1, xmm5
	pxor xmm2, xmm2
	pcmpeqb xmm1, xmm2
	pand xmm0, xmm1
	movdqa xmm1, xmm0
	psadbw xmm1, xmm2
	movhlps xmm3, xmm1
	paddq xmm1, xmm3
	movq r8, xmm1
	imul r8, rax
	add r10, r8
	movdqa xmm1, xmm0
	punpcklbw xmm0, xmm2
	punpckhbw xmm1, xmm2
	pmaddwd xmm0, XMMWORD PTR .Lpd_low[rip]
	pmaddwd xmm1, XMMWORD PTR .Lpd_high[rip]
	paddd xmm0, xmm1
	pshufd xmm1, xmm0, 78
	paddd xmm0, xmm1
	pshufd xmm1, xmm0, 177
	paddd xmm0, xmm1
	movd r8d, xmm0
	add r10, r8
	add rax, 16
	cmp rax, r11
	jb .Lpd_block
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
	.text
