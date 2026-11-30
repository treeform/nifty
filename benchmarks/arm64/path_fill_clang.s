	.build_version macos, 27, 2	sdk_version 27, 2
	.section	__TEXT,__text,regular,pure_instructions
	.globl	_pathFill                       ; -- Begin function pathFill
	.p2align	2
_pathFill:                              ; @pathFill
	.cfi_startproc
; %bb.0:
	sub	sp, sp, #240
	stp	x28, x27, [sp, #144]            ; 16-byte Folded Spill
	stp	x26, x25, [sp, #160]            ; 16-byte Folded Spill
	stp	x24, x23, [sp, #176]            ; 16-byte Folded Spill
	stp	x22, x21, [sp, #192]            ; 16-byte Folded Spill
	stp	x20, x19, [sp, #208]            ; 16-byte Folded Spill
	stp	x29, x30, [sp, #224]            ; 16-byte Folded Spill
	add	x29, sp, #224
	.cfi_def_cfa w29, 16
	.cfi_offset w30, -8
	.cfi_offset w29, -16
	.cfi_offset w19, -24
	.cfi_offset w20, -32
	.cfi_offset w21, -40
	.cfi_offset w22, -48
	.cfi_offset w23, -56
	.cfi_offset w24, -64
	.cfi_offset w25, -72
	.cfi_offset w26, -80
	.cfi_offset w27, -88
	.cfi_offset w28, -96
	mov	x20, x0
	mov	w0, #0                          ; =0x0
Lloh0:
	adrp	x8, ___stack_chk_guard@GOTPAGE
Lloh1:
	ldr	x8, [x8, ___stack_chk_guard@GOTPAGEOFF]
Lloh2:
	ldr	x8, [x8]
	stur	x8, [x29, #-88]
	cmp	w2, #15
	b.hi	LBB0_128
; %bb.1:
	mov	x19, x3
	sub	w8, w3, #513
	cmn	w8, #512
	b.lo	LBB0_128
; %bb.2:
	mov	x22, x1
	add	x8, sp, #48
	add	x23, x8, #8
	add	x24, x8, #16
	add	x25, x8, #24
	add	x26, x8, #32
	add	x10, x8, #40
	add	x9, x8, #48
	stp	x9, x10, [sp, #32]              ; 16-byte Folded Spill
	add	x10, x8, #56
	add	x9, x8, #64
	stp	x9, x10, [sp, #16]              ; 16-byte Folded Spill
	add	x9, x8, #72
	add	x8, x8, #80
	stp	x8, x9, [sp]                    ; 16-byte Folded Spill
	lsl	w8, w2, #2
	and	w28, w8, #0x30
	mul	w21, w19, w19
	mov	x0, x20
	mov	x1, x21
	mov	x27, x2
	bl	_bzero
	mov	x8, #0                          ; =0x0
	lsl	w9, w19, #2
	mov	w10, #8                         ; =0x8
	mov	x11, x10
	bfi	w11, w27, #4, #2
	add	x12, x22, #16
	movi.2d	v0, #0000000000000000
	add	x13, sp, #48
	b	LBB0_4
LBB0_3:                                 ;   in Loop: Header=BB0_4 Depth=1
	add	x8, x8, #1
	cmp	x8, x9
	b.eq	LBB0_130
LBB0_4:                                 ; =>This Loop Header: Depth=1
                                        ;     Child Loop BB0_6 Depth 2
                                        ;     Child Loop BB0_104 Depth 2
                                        ;     Child Loop BB0_108 Depth 2
                                        ;     Child Loop BB0_113 Depth 2
                                        ;     Child Loop BB0_119 Depth 2
                                        ;     Child Loop BB0_124 Depth 2
	mov	w14, #0                         ; =0x0
	str	xzr, [sp, #128]
	stp	q0, q0, [sp, #96]
	orr	x15, x10, x8, lsl #4
	sub	x15, x15, x28
	stp	q0, q0, [sp, #64]
	str	q0, [sp, #48]
	mov	w16, #11                        ; =0xb
	mov	x17, x12
	b	LBB0_6
LBB0_5:                                 ;   in Loop: Header=BB0_6 Depth=2
	add	x17, x17, #32
	subs	x16, x16, #1
	b.eq	LBB0_8
LBB0_6:                                 ;   Parent Loop BB0_4 Depth=1
                                        ; =>  This Inner Loop Header: Depth=2
	ldur	x1, [x17, #-8]
	ldr	x0, [x17, #8]
	add	x2, x0, x1
	cmp	x0, #1
	ccmp	x15, x1, #8, ge
	ccmp	x15, x2, #0, ge
	ccmp	w14, #10, #0, lt
	b.gt	LBB0_5
; %bb.7:                                ;   in Loop: Header=BB0_6 Depth=2
	ldur	x2, [x17, #-16]
	sub	x1, x15, x1
	ldr	x3, [x17]
	add	x2, x2, x11
	mul	x2, x2, x0
	madd	x1, x3, x1, x2
	sub	x1, x1, #1
	lsl	x0, x0, #4
	sdiv	x0, x1, x0
	bic	x1, x0, x0, asr #63
	cmp	x0, x9
	csel	x0, x1, x9, lt
	str	x0, [x13, w14, sxtw #3]
	add	w14, w14, #1
	b	LBB0_5
LBB0_8:                                 ;   in Loop: Header=BB0_4 Depth=1
	tbnz	w14, #0, LBB0_127
; %bb.9:                                ;   in Loop: Header=BB0_4 Depth=1
	cmp	w14, #2
	b.lt	LBB0_3
; %bb.10:                               ;   in Loop: Header=BB0_4 Depth=1
	ldp	x17, x15, [sp, #48]
	mov	x16, x23
	cmp	x17, x15
	b.le	LBB0_12
; %bb.11:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #56]
	add	x16, sp, #48
LBB0_12:                                ;   in Loop: Header=BB0_4 Depth=1
	str	x15, [x16]
	cmp	w14, #2
	b.eq	LBB0_86
; %bb.13:                               ;   in Loop: Header=BB0_4 Depth=1
	ldp	x17, x15, [sp, #56]
	mov	x16, x24
	cmp	x17, x15
	b.le	LBB0_16
; %bb.14:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #64]
	ldr	x17, [sp, #48]
	mov	x16, x23
	cmp	x17, x15
	b.le	LBB0_16
; %bb.15:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #56]
	add	x16, sp, #48
LBB0_16:                                ;   in Loop: Header=BB0_4 Depth=1
	str	x15, [x16]
	cmp	w14, #4
	b.lo	LBB0_86
; %bb.17:                               ;   in Loop: Header=BB0_4 Depth=1
	ldp	x17, x15, [sp, #64]
	mov	x16, x25
	cmp	x17, x15
	b.le	LBB0_21
; %bb.18:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #72]
	ldr	x17, [sp, #56]
	mov	x16, x24
	cmp	x17, x15
	b.le	LBB0_21
; %bb.19:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #64]
	ldr	x17, [sp, #48]
	mov	x16, x23
	cmp	x17, x15
	b.le	LBB0_21
; %bb.20:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #56]
	add	x16, sp, #48
LBB0_21:                                ;   in Loop: Header=BB0_4 Depth=1
	str	x15, [x16]
	cmp	w14, #4
	b.eq	LBB0_87
; %bb.22:                               ;   in Loop: Header=BB0_4 Depth=1
	ldp	x17, x15, [sp, #72]
	mov	x16, x26
	cmp	x17, x15
	b.le	LBB0_27
; %bb.23:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #80]
	ldr	x17, [sp, #64]
	mov	x16, x25
	cmp	x17, x15
	b.le	LBB0_27
; %bb.24:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #72]
	ldr	x17, [sp, #56]
	mov	x16, x24
	cmp	x17, x15
	b.le	LBB0_27
; %bb.25:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #64]
	ldr	x17, [sp, #48]
	mov	x16, x23
	cmp	x17, x15
	b.le	LBB0_27
; %bb.26:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #56]
	add	x16, sp, #48
LBB0_27:                                ;   in Loop: Header=BB0_4 Depth=1
	str	x15, [x16]
	cmp	w14, #6
	b.lo	LBB0_87
; %bb.28:                               ;   in Loop: Header=BB0_4 Depth=1
	ldp	x17, x15, [sp, #80]
	ldr	x16, [sp, #40]                  ; 8-byte Folded Reload
	cmp	x17, x15
	b.le	LBB0_34
; %bb.29:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #88]
	ldr	x17, [sp, #72]
	mov	x16, x26
	cmp	x17, x15
	b.le	LBB0_34
; %bb.30:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #80]
	ldr	x17, [sp, #64]
	mov	x16, x25
	cmp	x17, x15
	b.le	LBB0_34
; %bb.31:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #72]
	ldr	x17, [sp, #56]
	mov	x16, x24
	cmp	x17, x15
	b.le	LBB0_34
; %bb.32:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #64]
	ldr	x17, [sp, #48]
	mov	x16, x23
	cmp	x17, x15
	b.le	LBB0_34
; %bb.33:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #56]
	add	x16, sp, #48
LBB0_34:                                ;   in Loop: Header=BB0_4 Depth=1
	str	x15, [x16]
	cmp	w14, #6
	b.eq	LBB0_88
; %bb.35:                               ;   in Loop: Header=BB0_4 Depth=1
	ldp	x17, x15, [sp, #88]
	ldr	x16, [sp, #32]                  ; 8-byte Folded Reload
	cmp	x17, x15
	b.le	LBB0_42
; %bb.36:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #96]
	ldr	x17, [sp, #80]
	ldr	x16, [sp, #40]                  ; 8-byte Folded Reload
	cmp	x17, x15
	b.le	LBB0_42
; %bb.37:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #88]
	ldr	x17, [sp, #72]
	mov	x16, x26
	cmp	x17, x15
	b.le	LBB0_42
; %bb.38:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #80]
	ldr	x17, [sp, #64]
	mov	x16, x25
	cmp	x17, x15
	b.le	LBB0_42
; %bb.39:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #72]
	ldr	x17, [sp, #56]
	mov	x16, x24
	cmp	x17, x15
	b.le	LBB0_42
; %bb.40:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #64]
	ldr	x17, [sp, #48]
	mov	x16, x23
	cmp	x17, x15
	b.le	LBB0_42
; %bb.41:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #56]
	add	x16, sp, #48
LBB0_42:                                ;   in Loop: Header=BB0_4 Depth=1
	str	x15, [x16]
	cmp	w14, #8
	b.lo	LBB0_88
; %bb.43:                               ;   in Loop: Header=BB0_4 Depth=1
	ldp	x17, x15, [sp, #96]
	ldr	x16, [sp, #24]                  ; 8-byte Folded Reload
	cmp	x17, x15
	b.le	LBB0_51
; %bb.44:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #104]
	ldr	x17, [sp, #88]
	ldr	x16, [sp, #32]                  ; 8-byte Folded Reload
	cmp	x17, x15
	b.le	LBB0_51
; %bb.45:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #96]
	ldr	x17, [sp, #80]
	ldr	x16, [sp, #40]                  ; 8-byte Folded Reload
	cmp	x17, x15
	b.le	LBB0_51
; %bb.46:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #88]
	ldr	x17, [sp, #72]
	mov	x16, x26
	cmp	x17, x15
	b.le	LBB0_51
; %bb.47:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #80]
	ldr	x17, [sp, #64]
	mov	x16, x25
	cmp	x17, x15
	b.le	LBB0_51
; %bb.48:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #72]
	ldr	x17, [sp, #56]
	mov	x16, x24
	cmp	x17, x15
	b.le	LBB0_51
; %bb.49:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #64]
	ldr	x17, [sp, #48]
	mov	x16, x23
	cmp	x17, x15
	b.le	LBB0_51
; %bb.50:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #56]
	add	x16, sp, #48
LBB0_51:                                ;   in Loop: Header=BB0_4 Depth=1
	str	x15, [x16]
	cmp	w14, #8
	b.eq	LBB0_89
; %bb.52:                               ;   in Loop: Header=BB0_4 Depth=1
	ldp	x17, x15, [sp, #104]
	ldr	x16, [sp, #16]                  ; 8-byte Folded Reload
	cmp	x17, x15
	b.le	LBB0_61
; %bb.53:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #112]
	ldr	x17, [sp, #96]
	ldr	x16, [sp, #24]                  ; 8-byte Folded Reload
	cmp	x17, x15
	b.le	LBB0_61
; %bb.54:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #104]
	ldr	x17, [sp, #88]
	ldr	x16, [sp, #32]                  ; 8-byte Folded Reload
	cmp	x17, x15
	b.le	LBB0_61
; %bb.55:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #96]
	ldr	x17, [sp, #80]
	ldr	x16, [sp, #40]                  ; 8-byte Folded Reload
	cmp	x17, x15
	b.le	LBB0_61
; %bb.56:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #88]
	ldr	x17, [sp, #72]
	mov	x16, x26
	cmp	x17, x15
	b.le	LBB0_61
; %bb.57:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #80]
	ldr	x17, [sp, #64]
	mov	x16, x25
	cmp	x17, x15
	b.le	LBB0_61
; %bb.58:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #72]
	ldr	x17, [sp, #56]
	mov	x16, x24
	cmp	x17, x15
	b.le	LBB0_61
; %bb.59:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #64]
	ldr	x17, [sp, #48]
	mov	x16, x23
	cmp	x17, x15
	b.le	LBB0_61
; %bb.60:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #56]
	add	x16, sp, #48
LBB0_61:                                ;   in Loop: Header=BB0_4 Depth=1
	str	x15, [x16]
	cmp	w14, #10
	b.lo	LBB0_89
; %bb.62:                               ;   in Loop: Header=BB0_4 Depth=1
	ldp	x17, x15, [sp, #112]
	ldr	x16, [sp, #8]                   ; 8-byte Folded Reload
	cmp	x17, x15
	b.le	LBB0_72
; %bb.63:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #120]
	ldr	x17, [sp, #104]
	ldr	x16, [sp, #16]                  ; 8-byte Folded Reload
	cmp	x17, x15
	b.le	LBB0_72
; %bb.64:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #112]
	ldr	x17, [sp, #96]
	ldr	x16, [sp, #24]                  ; 8-byte Folded Reload
	cmp	x17, x15
	b.le	LBB0_72
; %bb.65:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #104]
	ldr	x17, [sp, #88]
	ldr	x16, [sp, #32]                  ; 8-byte Folded Reload
	cmp	x17, x15
	b.le	LBB0_72
; %bb.66:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #96]
	ldr	x17, [sp, #80]
	ldr	x16, [sp, #40]                  ; 8-byte Folded Reload
	cmp	x17, x15
	b.le	LBB0_72
; %bb.67:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #88]
	ldr	x17, [sp, #72]
	mov	x16, x26
	cmp	x17, x15
	b.le	LBB0_72
; %bb.68:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #80]
	ldr	x17, [sp, #64]
	mov	x16, x25
	cmp	x17, x15
	b.le	LBB0_72
; %bb.69:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #72]
	ldr	x17, [sp, #56]
	mov	x16, x24
	cmp	x17, x15
	b.le	LBB0_72
; %bb.70:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #64]
	ldr	x17, [sp, #48]
	mov	x16, x23
	cmp	x17, x15
	b.le	LBB0_72
; %bb.71:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x17, [sp, #56]
	add	x16, sp, #48
LBB0_72:                                ;   in Loop: Header=BB0_4 Depth=1
	str	x15, [x16]
	cmp	w14, #10
	b.eq	LBB0_85
; %bb.73:                               ;   in Loop: Header=BB0_4 Depth=1
	ldp	x16, x14, [sp, #120]
	ldr	x15, [sp]                       ; 8-byte Folded Reload
	cmp	x16, x14
	b.le	LBB0_84
; %bb.74:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x16, [sp, #128]
	ldr	x16, [sp, #112]
	ldr	x15, [sp, #8]                   ; 8-byte Folded Reload
	cmp	x16, x14
	b.le	LBB0_84
; %bb.75:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x16, [sp, #120]
	ldr	x16, [sp, #104]
	ldr	x15, [sp, #16]                  ; 8-byte Folded Reload
	cmp	x16, x14
	b.le	LBB0_84
; %bb.76:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x16, [sp, #112]
	ldr	x16, [sp, #96]
	ldr	x15, [sp, #24]                  ; 8-byte Folded Reload
	cmp	x16, x14
	b.le	LBB0_84
; %bb.77:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x16, [sp, #104]
	ldr	x16, [sp, #88]
	ldr	x15, [sp, #32]                  ; 8-byte Folded Reload
	cmp	x16, x14
	b.le	LBB0_84
; %bb.78:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x16, [sp, #96]
	ldr	x16, [sp, #80]
	ldr	x15, [sp, #40]                  ; 8-byte Folded Reload
	cmp	x16, x14
	b.le	LBB0_84
; %bb.79:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x16, [sp, #88]
	ldr	x16, [sp, #72]
	mov	x15, x26
	cmp	x16, x14
	b.le	LBB0_84
; %bb.80:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x16, [sp, #80]
	ldr	x16, [sp, #64]
	mov	x15, x25
	cmp	x16, x14
	b.le	LBB0_84
; %bb.81:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x16, [sp, #72]
	ldr	x16, [sp, #56]
	mov	x15, x24
	cmp	x16, x14
	b.le	LBB0_84
; %bb.82:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x16, [sp, #64]
	ldr	x16, [sp, #48]
	mov	x15, x23
	cmp	x16, x14
	b.le	LBB0_84
; %bb.83:                               ;   in Loop: Header=BB0_4 Depth=1
	str	x16, [sp, #56]
	add	x15, sp, #48
LBB0_84:                                ;   in Loop: Header=BB0_4 Depth=1
	str	x14, [x15]
LBB0_85:                                ;   in Loop: Header=BB0_4 Depth=1
	mov	w14, #1                         ; =0x1
	b	LBB0_90
LBB0_86:                                ;   in Loop: Header=BB0_4 Depth=1
	mov	w14, #0                         ; =0x0
	mov	w15, #0                         ; =0x0
	mov	w17, #0                         ; =0x0
	mov	w0, #0                          ; =0x0
	b	LBB0_93
LBB0_87:                                ;   in Loop: Header=BB0_4 Depth=1
	mov	w14, #0                         ; =0x0
	mov	w15, #0                         ; =0x0
	mov	w17, #0                         ; =0x0
	b	LBB0_92
LBB0_88:                                ;   in Loop: Header=BB0_4 Depth=1
	mov	w14, #0                         ; =0x0
	mov	w15, #0                         ; =0x0
	b	LBB0_91
LBB0_89:                                ;   in Loop: Header=BB0_4 Depth=1
	mov	w14, #0                         ; =0x0
LBB0_90:                                ;   in Loop: Header=BB0_4 Depth=1
	mov	w15, #1                         ; =0x1
LBB0_91:                                ;   in Loop: Header=BB0_4 Depth=1
	mov	w17, #1                         ; =0x1
LBB0_92:                                ;   in Loop: Header=BB0_4 Depth=1
	mov	w0, #1                          ; =0x1
LBB0_93:                                ;   in Loop: Header=BB0_4 Depth=1
	lsr	w16, w8, #2
	mul	w16, w16, w19
	ldp	x1, x2, [sp, #48]
	cmp	x1, x2
	b.lt	LBB0_104
LBB0_94:                                ;   in Loop: Header=BB0_4 Depth=1
	cbz	w0, LBB0_96
; %bb.95:                               ;   in Loop: Header=BB0_4 Depth=1
	ldp	x0, x1, [sp, #64]
	cmp	x0, x1
	b.lt	LBB0_108
LBB0_96:                                ;   in Loop: Header=BB0_4 Depth=1
	cbz	w17, LBB0_98
; %bb.97:                               ;   in Loop: Header=BB0_4 Depth=1
	ldp	x17, x0, [sp, #80]
	cmp	x17, x0
	b.lt	LBB0_113
LBB0_98:                                ;   in Loop: Header=BB0_4 Depth=1
	cbz	w15, LBB0_100
; %bb.99:                               ;   in Loop: Header=BB0_4 Depth=1
	ldp	x15, x17, [sp, #96]
	cmp	x15, x17
	b.lt	LBB0_119
LBB0_100:                               ;   in Loop: Header=BB0_4 Depth=1
	cbz	w14, LBB0_3
; %bb.101:                              ;   in Loop: Header=BB0_4 Depth=1
	ldp	x14, x15, [sp, #112]
	cmp	x14, x15
	b.lt	LBB0_124
	b	LBB0_3
LBB0_102:                               ;   in Loop: Header=BB0_104 Depth=2
	add	w4, w4, #1
	strb	w4, [x20, x3]
LBB0_103:                               ;   in Loop: Header=BB0_104 Depth=2
	add	x1, x1, #1
	cmp	x2, x1
	b.eq	LBB0_94
LBB0_104:                               ;   Parent Loop BB0_4 Depth=1
                                        ; =>  This Inner Loop Header: Depth=2
	add	x3, x1, #3
	cmp	x1, #0
	csel	x3, x3, x1, lt
	adds	x3, x16, x3, asr #2
	b.mi	LBB0_103
; %bb.105:                              ;   in Loop: Header=BB0_104 Depth=2
	cmp	x3, x21
	b.ge	LBB0_103
; %bb.106:                              ;   in Loop: Header=BB0_104 Depth=2
	ldrb	w4, [x20, x3]
	cmp	w4, #15
	b.ls	LBB0_102
	b	LBB0_127
LBB0_107:                               ;   in Loop: Header=BB0_108 Depth=2
	add	x0, x0, #1
	cmp	x1, x0
	b.eq	LBB0_96
LBB0_108:                               ;   Parent Loop BB0_4 Depth=1
                                        ; =>  This Inner Loop Header: Depth=2
	add	x2, x0, #3
	cmp	x0, #0
	csel	x2, x2, x0, lt
	adds	x2, x16, x2, asr #2
	b.mi	LBB0_107
; %bb.109:                              ;   in Loop: Header=BB0_108 Depth=2
	cmp	x2, x21
	b.ge	LBB0_107
; %bb.110:                              ;   in Loop: Header=BB0_108 Depth=2
	ldrb	w3, [x20, x2]
	cmp	w3, #15
	b.hi	LBB0_127
; %bb.111:                              ;   in Loop: Header=BB0_108 Depth=2
	add	w3, w3, #1
	strb	w3, [x20, x2]
	b	LBB0_107
LBB0_112:                               ;   in Loop: Header=BB0_113 Depth=2
	add	x17, x17, #1
	cmp	x0, x17
	b.eq	LBB0_98
LBB0_113:                               ;   Parent Loop BB0_4 Depth=1
                                        ; =>  This Inner Loop Header: Depth=2
	add	x1, x17, #3
	cmp	x17, #0
	csel	x1, x1, x17, lt
	adds	x1, x16, x1, asr #2
	b.mi	LBB0_112
; %bb.114:                              ;   in Loop: Header=BB0_113 Depth=2
	cmp	x1, x21
	b.ge	LBB0_112
; %bb.115:                              ;   in Loop: Header=BB0_113 Depth=2
	ldrb	w2, [x20, x1]
	cmp	w2, #15
	b.hi	LBB0_127
; %bb.116:                              ;   in Loop: Header=BB0_113 Depth=2
	add	w2, w2, #1
	strb	w2, [x20, x1]
	b	LBB0_112
LBB0_117:                               ;   in Loop: Header=BB0_119 Depth=2
	add	w1, w1, #1
	strb	w1, [x20, x0]
LBB0_118:                               ;   in Loop: Header=BB0_119 Depth=2
	add	x15, x15, #1
	cmp	x17, x15
	b.eq	LBB0_100
LBB0_119:                               ;   Parent Loop BB0_4 Depth=1
                                        ; =>  This Inner Loop Header: Depth=2
	add	x0, x15, #3
	cmp	x15, #0
	csel	x0, x0, x15, lt
	adds	x0, x16, x0, asr #2
	b.mi	LBB0_118
; %bb.120:                              ;   in Loop: Header=BB0_119 Depth=2
	cmp	x0, x21
	b.ge	LBB0_118
; %bb.121:                              ;   in Loop: Header=BB0_119 Depth=2
	ldrb	w1, [x20, x0]
	cmp	w1, #15
	b.ls	LBB0_117
	b	LBB0_127
LBB0_122:                               ;   in Loop: Header=BB0_124 Depth=2
	add	w0, w0, #1
	strb	w0, [x20, x17]
LBB0_123:                               ;   in Loop: Header=BB0_124 Depth=2
	add	x14, x14, #1
	cmp	x15, x14
	b.eq	LBB0_3
LBB0_124:                               ;   Parent Loop BB0_4 Depth=1
                                        ; =>  This Inner Loop Header: Depth=2
	add	x17, x14, #3
	cmp	x14, #0
	csel	x17, x17, x14, lt
	adds	x17, x16, x17, asr #2
	b.mi	LBB0_123
; %bb.125:                              ;   in Loop: Header=BB0_124 Depth=2
	cmp	x17, x21
	b.ge	LBB0_123
; %bb.126:                              ;   in Loop: Header=BB0_124 Depth=2
	ldrb	w0, [x20, x17]
	cmp	w0, #15
	b.ls	LBB0_122
LBB0_127:
	mov	w0, #0                          ; =0x0
LBB0_128:
	ldur	x8, [x29, #-88]
Lloh3:
	adrp	x9, ___stack_chk_guard@GOTPAGE
Lloh4:
	ldr	x9, [x9, ___stack_chk_guard@GOTPAGEOFF]
Lloh5:
	ldr	x9, [x9]
	cmp	x9, x8
	b.ne	LBB0_131
; %bb.129:
	ldp	x29, x30, [sp, #224]            ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #208]            ; 16-byte Folded Reload
	ldp	x22, x21, [sp, #192]            ; 16-byte Folded Reload
	ldp	x24, x23, [sp, #176]            ; 16-byte Folded Reload
	ldp	x26, x25, [sp, #160]            ; 16-byte Folded Reload
	ldp	x28, x27, [sp, #144]            ; 16-byte Folded Reload
	add	sp, sp, #240
	ret
LBB0_130:
	mov	w0, #1                          ; =0x1
	b	LBB0_128
LBB0_131:
	bl	___stack_chk_fail
	.loh AdrpLdrGotLdr	Lloh0, Lloh1, Lloh2
	.loh AdrpLdrGotLdr	Lloh3, Lloh4, Lloh5
	.cfi_endproc
                                        ; -- End function
	.globl	_pathDigest                     ; -- Begin function pathDigest
	.p2align	2
_pathDigest:                            ; @pathDigest
	.cfi_startproc
; %bb.0:
	sub	w8, w1, #513
	cmn	w8, #512
	b.hs	LBB1_2
; %bb.1:
	mov	x0, #0                          ; =0x0
	ret
LBB1_2:
	mov	x9, #0                          ; =0x0
	mov	x8, #0                          ; =0x0
	mul	w10, w1, w1
	umull	x11, w10, w10
	lsl	x11, x11, #4
LBB1_3:                                 ; =>This Inner Loop Header: Depth=1
	ldrb	w12, [x0, x9]
	madd	x13, x12, x9, x12
	add	x13, x13, x8
	cmp	x13, x11
	csel	x13, x8, x13, gt
	cmp	x12, #16
	csel	x8, x8, x13, hi
	add	x9, x9, #1
	cmp	x10, x9
	b.ne	LBB1_3
; %bb.4:
	mov	x0, x8
	ret
	.cfi_endproc
                                        ; -- End function
.subsections_via_symbols
