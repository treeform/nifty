/* Handwritten replacement of GCC's per-subsample loop. Crossings have been
 * clipped to [0, size*4], and row is in [0, size*4), so pixel is in bounds.
 * Group only subsamples belonging to this one pixel (at most four).
 * On overflow, retain the partial writes of the original incremental loop:
 * its last successful update set this pixel to 16 before returning failure.
 * R13 is already saved by the surrounding Win64 function prologue.
 */
.L17:
	mov rax, rdx
	shr rax, 2
	add rax, rcx
	add rax, rsi
	mov r13, rdx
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
	jne .L17
	jmp .L15
.Lspan_overflow:
	mov BYTE PTR [rax], 16
	jmp .L6
