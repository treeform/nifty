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
