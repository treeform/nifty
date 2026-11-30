// Frozen ARM64 core derived from genuine Nifty-generated C.
// No manual instruction changes; see json_document_manifest.json.
// The shared Hand C driver supplies input, timing, and verification.
	.build_version macos, 27, 2	sdk_version 27, 2
	.section	__TEXT,__text,regular,pure_instructions
	.globl	_jsonDocumentDrop               ; -- Begin function jsonDocumentDrop
	.p2align	2
_jsonDocumentDrop:                      ; @jsonDocumentDrop
	.cfi_startproc
; %bb.0:
	stp	x20, x19, [sp, #-32]!           ; 16-byte Folded Spill
	stp	x29, x30, [sp, #16]             ; 16-byte Folded Spill
	add	x29, sp, #16
	.cfi_def_cfa w29, 16
	.cfi_offset w30, -8
	.cfi_offset w29, -16
	.cfi_offset w19, -24
	.cfi_offset w20, -32
	mov	x19, x0
	ldr	x0, [x0]
	ldr	x20, [x19, #24]
	bl	_free
	mov	x0, x20
	bl	_free
	movi.2d	v0, #0000000000000000
	stp	q0, q0, [x19, #16]
	str	q0, [x19]
	ldp	x29, x30, [sp, #16]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp], #32             ; 16-byte Folded Reload
	ret
	.cfi_endproc
                                        ; -- End function
	.section	__TEXT,__literal16,16byte_literals
	.p2align	4, 0x0                          ; -- Begin function jsonDocumentParse
lCPI1_0:
	.quad	3                               ; 0x3
	.quad	21                              ; 0x15
lCPI1_1:
	.quad	3                               ; 0x3
	.quad	31                              ; 0x1f
lCPI1_2:
	.quad	6                               ; 0x6
	.quad	27                              ; 0x1b
lCPI1_3:
	.quad	3                               ; 0x3
	.quad	20                              ; 0x14
lCPI1_4:
	.quad	3                               ; 0x3
	.quad	19                              ; 0x13
lCPI1_5:
	.quad	2                               ; 0x2
	.quad	22                              ; 0x16
lCPI1_6:
	.quad	2                               ; 0x2
	.quad	31                              ; 0x1f
lCPI1_7:
	.quad	2                               ; 0x2
	.quad	27                              ; 0x1b
lCPI1_8:
	.quad	2                               ; 0x2
	.quad	26                              ; 0x1a
lCPI1_9:
	.quad	2                               ; 0x2
	.quad	32                              ; 0x20
lCPI1_10:
	.quad	5                               ; 0x5
	.quad	22                              ; 0x16
lCPI1_11:
	.quad	5                               ; 0x5
	.quad	19                              ; 0x13
lCPI1_12:
	.quad	3                               ; 0x3
	.quad	14                              ; 0xe
lCPI1_13:
	.quad	3                               ; 0x3
	.quad	17                              ; 0x11
lCPI1_14:
	.quad	0                               ; 0x0
	.quad	5                               ; 0x5
lCPI1_15:
	.quad	0                               ; 0x0
	.quad	3                               ; 0x3
	.section	__TEXT,__text,regular,pure_instructions
	.globl	_jsonDocumentParse
	.p2align	2
_jsonDocumentParse:                     ; @jsonDocumentParse
	.cfi_startproc
; %bb.0:
	sub	sp, sp, #464
	stp	x28, x27, [sp, #368]            ; 16-byte Folded Spill
	stp	x26, x25, [sp, #384]            ; 16-byte Folded Spill
	stp	x24, x23, [sp, #400]            ; 16-byte Folded Spill
	stp	x22, x21, [sp, #416]            ; 16-byte Folded Spill
	stp	x20, x19, [sp, #432]            ; 16-byte Folded Spill
	stp	x29, x30, [sp, #448]            ; 16-byte Folded Spill
	add	x29, sp, #448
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
	mov	x19, x3
	mov	x23, x2
	mov	x26, x1
	mov	x24, x0
Lloh0:
	adrp	x8, ___stack_chk_guard@GOTPAGE
Lloh1:
	ldr	x8, [x8, ___stack_chk_guard@GOTPAGEOFF]
Lloh2:
	ldr	x8, [x8]
	stur	x8, [x29, #-96]
	ldr	x0, [x2]
	ldr	x20, [x2, #24]
	bl	_free
	mov	x0, x20
	bl	_free
	movi.2d	v0, #0000000000000000
	stp	q0, q0, [x23, #16]
	str	q0, [x23]
	cmp	x24, #0
	cset	w8, eq
	cmp	x26, #0
	csel	w8, wzr, w8, eq
	csinc	w8, w8, wzr, ge
	cbz	x19, LBB1_3
; %bb.1:
	stp	xzr, xzr, [x19]
	cbz	w8, LBB1_4
; %bb.2:
	mov	w0, #0                          ; =0x0
Lloh3:
	adrp	x8, l_.str.1@PAGE
Lloh4:
	add	x8, x8, l_.str.1@PAGEOFF
Lloh5:
	adrp	x9, l_.str@PAGE
Lloh6:
	add	x9, x9, l_.str@PAGEOFF
	cmp	x24, #0
	csel	x8, x9, x8, eq
	str	x8, [x19, #8]
	b	LBB1_148
LBB1_3:
	tbnz	w8, #0, LBB1_147
LBB1_4:
	stp	x26, x26, [sp, #152]
	str	x24, [sp, #168]
	stur	q0, [sp, #120]
	stur	q0, [sp, #104]
	str	xzr, [sp, #96]
	str	xzr, [sp, #120]
	mov	x8, #-1                         ; =0xffffffffffffffff
	stp	xzr, x8, [sp, #136]
	add	x22, sp, #192
	stp	q0, q0, [sp, #192]
	stp	q0, q0, [sp, #224]
	stp	q0, q0, [sp, #256]
	stp	q0, q0, [sp, #288]
	str	q0, [sp, #320]
	str	xzr, [sp, #336]
	cbz	x26, LBB1_10
; %bb.5:
	cmp	x26, #9
	b.lo	LBB1_11
; %bb.6:
	mov	w8, #8                          ; =0x8
LBB1_7:                                 ; =>This Inner Loop Header: Depth=1
	lsl	x20, x8, #1
	cmp	x20, x26
	b.ge	LBB1_12
; %bb.8:                                ;   in Loop: Header=BB1_7 Depth=1
	lsr	x9, x8, #61
	mov	x8, x20
	cbz	x9, LBB1_7
; %bb.9:
	mov	x20, x26
	b	LBB1_12
LBB1_10:
	mov	x21, #0                         ; =0x0
	mov	x14, #0                         ; =0x0
	str	xzr, [sp, #120]
	b	LBB1_138
LBB1_11:
	mov	w20, #8                         ; =0x8
LBB1_12:
	add	x0, x20, #24
	bl	_malloc
	cbz	x0, LBB1_135
; %bb.13:
	mov	x21, x0
	mov	x1, x20
	bl	_bzero
	stp	x20, x21, [sp, #128]
	mov	x0, x21
	mov	x1, x24
	mov	x2, x26
	bl	_memcpy
	str	x26, [sp, #120]
	cmp	x26, #1
	b.lt	LBB1_136
; %bb.14:
	stp	x19, xzr, [sp, #40]             ; 16-byte Folded Spill
	mov	x14, #0                         ; =0x0
	mov	x21, #0                         ; =0x0
	mov	w1, #0                          ; =0x0
	mov	x28, #0                         ; =0x0
	mov	x16, #0                         ; =0x0
	mov	w15, #1                         ; =0x1
	mov	x27, #9728                      ; =0x2600
	movk	x27, #1, lsl #32
	mov	w17, #56                        ; =0x38
	mov	x8, #-5                         ; =0xfffffffffffffffb
	movk	x8, #32767, lsl #48
	sub	x8, x8, #1
	str	x8, [sp, #8]                    ; 8-byte Folded Spill
LBB1_15:                                ; =>This Loop Header: Depth=1
                                        ;     Child Loop BB1_47 Depth 2
                                        ;     Child Loop BB1_55 Depth 2
                                        ;     Child Loop BB1_67 Depth 2
                                        ;     Child Loop BB1_115 Depth 2
                                        ;     Child Loop BB1_124 Depth 2
	subs	x10, x26, x21
	b.le	LBB1_132
; %bb.16:                               ;   in Loop: Header=BB1_15 Depth=1
	add	x8, x24, x21
	ldrb	w9, [x8]
	cmp	w9, #32
	b.hi	LBB1_19
; %bb.17:                               ;   in Loop: Header=BB1_15 Depth=1
	lsl	x11, x15, x9
	and	x11, x11, x27
	ccmp	x11, #0, #4, ls
	b.eq	LBB1_19
; %bb.18:                               ;   in Loop: Header=BB1_15 Depth=1
	add	x21, x21, #1
	b	LBB1_130
LBB1_19:                                ;   in Loop: Header=BB1_15 Depth=1
	subs	x12, x16, #1
	b.lt	LBB1_26
; %bb.20:                               ;   in Loop: Header=BB1_15 Depth=1
	add	x19, x14, x12, lsl #5
	mov	x11, x19
	ldr	x25, [x11, #8]!
	and	x13, x25, #0xfffffffffffffffd
	cmp	w9, #93
	ccmp	x13, #0, #0, eq
	b.eq	LBB1_23
; %bb.21:                               ;   in Loop: Header=BB1_15 Depth=1
	cmp	w9, #125
	b.ne	LBB1_35
; %bb.22:                               ;   in Loop: Header=BB1_15 Depth=1
	and	x13, x25, #0xfffffffffffffffb
	cmp	x13, #3
	b.ne	LBB1_35
LBB1_23:                                ;   in Loop: Header=BB1_15 Depth=1
	lsl	x8, x12, #5
	ldr	x8, [x14, x8]
	tbnz	x8, #63, LBB1_151
; %bb.24:                               ;   in Loop: Header=BB1_15 Depth=1
	ldr	x9, [sp, #96]
	cmp	x8, x9
	b.ge	LBB1_151
; %bb.25:                               ;   in Loop: Header=BB1_15 Depth=1
	ldr	x10, [sp, #112]
	madd	x8, x8, x17, x10
	str	x9, [x8, #48]
	add	x21, x21, #1
	mov	x16, x12
	b	LBB1_130
LBB1_26:                                ;   in Loop: Header=BB1_15 Depth=1
	tbnz	w1, #0, LBB1_153
; %bb.27:                               ;   in Loop: Header=BB1_15 Depth=1
	mov	x25, #-1                        ; =0xffffffffffffffff
LBB1_28:                                ;   in Loop: Header=BB1_15 Depth=1
	cmp	w9, #90
	b.gt	LBB1_31
; %bb.29:                               ;   in Loop: Header=BB1_15 Depth=1
	cmp	w9, #34
	b.eq	LBB1_44
; %bb.30:                               ;   in Loop: Header=BB1_15 Depth=1
	cmp	w9, #45
	b.eq	LBB1_40
	b	LBB1_39
LBB1_31:                                ;   in Loop: Header=BB1_15 Depth=1
	cmp	w9, #123
	b.eq	LBB1_33
; %bb.32:                               ;   in Loop: Header=BB1_15 Depth=1
	cmp	w9, #91
	b.ne	LBB1_39
LBB1_33:                                ;   in Loop: Header=BB1_15 Depth=1
	cmp	x16, #512
	b.ge	LBB1_156
; %bb.34:                               ;   in Loop: Header=BB1_15 Depth=1
	mov	x22, #0                         ; =0x0
	str	xzr, [sp, #80]                  ; 8-byte Folded Spill
	mov	w10, #0                         ; =0x0
	cmp	w9, #91
	mov	w8, #4                          ; =0x4
	cinc	x11, x8, ne
	add	x21, x21, #1
	mov	w9, #1                          ; =0x1
	b	LBB1_102
LBB1_35:                                ;   in Loop: Header=BB1_15 Depth=1
	cmp	x25, #7
	ccmp	x25, #2, #4, ne
	b.ne	LBB1_69
; %bb.36:                               ;   in Loop: Header=BB1_15 Depth=1
	cmp	w9, #44
	b.ne	LBB1_158
; %bb.37:                               ;   in Loop: Header=BB1_15 Depth=1
	cmp	x25, #2
	mov	w8, #4                          ; =0x4
	csinc	x8, x8, xzr, ne
LBB1_38:                                ;   in Loop: Header=BB1_15 Depth=1
	str	x8, [x11]
	add	x21, x21, #1
	b	LBB1_130
LBB1_39:                                ;   in Loop: Header=BB1_15 Depth=1
	sub	w11, w9, #48
	cmp	w11, #9
	b.hi	LBB1_73
LBB1_40:                                ;   in Loop: Header=BB1_15 Depth=1
	cmp	w9, #45
	cinc	x22, x21, eq
	cmp	x22, x26
	b.hs	LBB1_155
; %bb.41:                               ;   in Loop: Header=BB1_15 Depth=1
	ldrb	w8, [x24, x22]
	cmp	w8, #48
	b.ne	LBB1_46
; %bb.42:                               ;   in Loop: Header=BB1_15 Depth=1
	add	x22, x22, #1
	cmp	x22, x26
	b.hs	LBB1_51
; %bb.43:                               ;   in Loop: Header=BB1_15 Depth=1
	ldrb	w8, [x24, x22]
	sub	w8, w8, #48
	cmp	w8, #9
	b.hi	LBB1_51
	b	LBB1_163
LBB1_44:                                ;   in Loop: Header=BB1_15 Depth=1
	mov	x27, x1
	mov	x20, x16
	ldr	x22, [sp, #120]
	add	x0, sp, #152
	add	x8, sp, #96
	add	x2, x8, #24
	add	x3, sp, #192
	mov	x1, x21
	mov	x19, x14
	bl	_f_niftyModule3_s_jsonAppendString
	mov	x14, x19
	tbz	w1, #0, LBB1_170
; %bb.45:                               ;   in Loop: Header=BB1_15 Depth=1
	mov	x21, x0
	str	x22, [sp, #80]                  ; 8-byte Folded Spill
	mov	w9, #0                          ; =0x0
	mov	w10, #0                         ; =0x0
	ldr	x22, [sp, #120]
	mov	w11, #3                         ; =0x3
	b	LBB1_101
LBB1_46:                                ;   in Loop: Header=BB1_15 Depth=1
	sub	w8, w8, #49
	cmp	w8, #8
	b.hi	LBB1_160
LBB1_47:                                ;   Parent Loop BB1_15 Depth=1
                                        ; =>  This Inner Loop Header: Depth=2
	ldrb	w8, [x24, x22]
	sub	w8, w8, #48
	cmp	w8, #9
	b.hi	LBB1_50
; %bb.48:                               ;   in Loop: Header=BB1_47 Depth=2
	add	x22, x22, #1
	cmp	x26, x22
	b.ne	LBB1_47
; %bb.49:                               ;   in Loop: Header=BB1_15 Depth=1
	mov	x22, x26
LBB1_50:                                ;   in Loop: Header=BB1_15 Depth=1
	tbnz	x22, #63, LBB1_96
LBB1_51:                                ;   in Loop: Header=BB1_15 Depth=1
	cmp	x22, x26
	b.ge	LBB1_59
; %bb.52:                               ;   in Loop: Header=BB1_15 Depth=1
	ldrb	w8, [x24, x22]
	cmp	w8, #46
	b.ne	LBB1_59
; %bb.53:                               ;   in Loop: Header=BB1_15 Depth=1
	add	x22, x22, #1
	cmp	x22, x26
	b.hs	LBB1_155
; %bb.54:                               ;   in Loop: Header=BB1_15 Depth=1
	ldrb	w8, [x24, x22]
	sub	w8, w8, #48
	cmp	w8, #9
	b.hi	LBB1_167
LBB1_55:                                ;   Parent Loop BB1_15 Depth=1
                                        ; =>  This Inner Loop Header: Depth=2
	ldrb	w8, [x24, x22]
	sub	w8, w8, #48
	cmp	w8, #9
	b.hi	LBB1_58
; %bb.56:                               ;   in Loop: Header=BB1_55 Depth=2
	add	x22, x22, #1
	cmp	x26, x22
	b.ne	LBB1_55
; %bb.57:                               ;   in Loop: Header=BB1_15 Depth=1
	mov	x22, x26
LBB1_58:                                ;   in Loop: Header=BB1_15 Depth=1
	tbnz	x22, #63, LBB1_96
LBB1_59:                                ;   in Loop: Header=BB1_15 Depth=1
	cmp	x22, x26
	b.ge	LBB1_96
; %bb.60:                               ;   in Loop: Header=BB1_15 Depth=1
	ldrb	w8, [x24, x22]
	orr	w8, w8, #0x20
	cmp	w8, #101
	b.ne	LBB1_96
; %bb.61:                               ;   in Loop: Header=BB1_15 Depth=1
	add	x8, x22, #1
	cmp	x8, x26
	b.hs	LBB1_65
; %bb.62:                               ;   in Loop: Header=BB1_15 Depth=1
	ldrb	w9, [x24, x8]
	cmp	w9, #45
	b.eq	LBB1_64
; %bb.63:                               ;   in Loop: Header=BB1_15 Depth=1
	cmp	w9, #43
	b.ne	LBB1_65
LBB1_64:                                ;   in Loop: Header=BB1_15 Depth=1
	add	x8, x22, #2
LBB1_65:                                ;   in Loop: Header=BB1_15 Depth=1
	cmp	x8, x26
	b.hs	LBB1_155
; %bb.66:                               ;   in Loop: Header=BB1_15 Depth=1
	ldrb	w9, [x24, x8]
	sub	w9, w9, #48
	cmp	w9, #9
	b.hi	LBB1_166
LBB1_67:                                ;   Parent Loop BB1_15 Depth=1
                                        ; =>  This Inner Loop Header: Depth=2
	ldrb	w9, [x24, x8]
	sub	w9, w9, #48
	cmp	w9, #9
	b.hi	LBB1_95
; %bb.68:                               ;   in Loop: Header=BB1_67 Depth=2
	add	x8, x8, #1
	cmp	x26, x8
	b.ne	LBB1_67
	b	LBB1_97
LBB1_69:                                ;   in Loop: Header=BB1_15 Depth=1
	sub	x12, x25, #3
	cmp	x12, #1
	b.hi	LBB1_79
; %bb.70:                               ;   in Loop: Header=BB1_15 Depth=1
	cmp	w9, #34
	b.ne	LBB1_164
; %bb.71:                               ;   in Loop: Header=BB1_15 Depth=1
	mov	x22, x1
	mov	x25, x16
	str	x14, [sp, #80]                  ; 8-byte Folded Spill
	ldr	x20, [sp, #120]
	add	x0, sp, #152
	add	x8, sp, #96
	add	x2, x8, #24
	add	x3, sp, #192
	mov	x1, x21
	bl	_f_niftyModule3_s_jsonAppendString
	tbz	w1, #0, LBB1_165
; %bb.72:                               ;   in Loop: Header=BB1_15 Depth=1
	mov	x21, x0
	ldr	x8, [sp, #120]
	mov	w9, #5                          ; =0x5
	stp	x9, x20, [x19, #8]
	str	x8, [x19, #24]
	ldr	x14, [sp, #80]                  ; 8-byte Folded Reload
	mov	w15, #1                         ; =0x1
	mov	x16, x25
	mov	w17, #56                        ; =0x38
	mov	x1, x22
	b	LBB1_130
LBB1_73:                                ;   in Loop: Header=BB1_15 Depth=1
	cmp	w9, #102
	b.eq	LBB1_88
; %bb.74:                               ;   in Loop: Header=BB1_15 Depth=1
	cmp	w9, #110
	b.eq	LBB1_82
; %bb.75:                               ;   in Loop: Header=BB1_15 Depth=1
	cmp	w9, #116
	b.ne	LBB1_157
; %bb.76:                               ;   in Loop: Header=BB1_15 Depth=1
	add	x0, sp, #152
	mov	x22, x1
	mov	x1, x21
	mov	w2, #4                          ; =0x4
	mov	w3, #29300                      ; =0x7274
	movk	w3, #25973, lsl #16
	mov	x19, x14
	mov	x20, x16
	bl	_f_niftyModule2_s_jsonLiteral
	mov	w17, #56                        ; =0x38
	mov	x14, x19
	cbz	w0, LBB1_157
; %bb.77:                               ;   in Loop: Header=BB1_15 Depth=1
	mov	x8, #-5                         ; =0xfffffffffffffffb
	movk	x8, #32767, lsl #48
	cmp	x21, x8
	b.hi	LBB1_161
; %bb.78:                               ;   in Loop: Header=BB1_15 Depth=1
	mov	x1, x22
	mov	x16, x20
	mov	w9, #0                          ; =0x0
	mov	x22, #0                         ; =0x0
	str	xzr, [sp, #80]                  ; 8-byte Folded Spill
	add	x21, x21, #4
	mov	w10, #1                         ; =0x1
	mov	w11, #1                         ; =0x1
	b	LBB1_102
LBB1_79:                                ;   in Loop: Header=BB1_15 Depth=1
	cmp	x25, #5
	b.ne	LBB1_28
; %bb.80:                               ;   in Loop: Header=BB1_15 Depth=1
	cmp	w9, #58
	b.ne	LBB1_172
; %bb.81:                               ;   in Loop: Header=BB1_15 Depth=1
	mov	w8, #6                          ; =0x6
	b	LBB1_38
LBB1_82:                                ;   in Loop: Header=BB1_15 Depth=1
	cmp	x10, #4
	b.lt	LBB1_157
; %bb.83:                               ;   in Loop: Header=BB1_15 Depth=1
	ldrb	w9, [x8, #1]
	cmp	w9, #117
	b.ne	LBB1_157
; %bb.84:                               ;   in Loop: Header=BB1_15 Depth=1
	ldrb	w9, [x8, #2]
	cmp	w9, #108
	b.ne	LBB1_157
; %bb.85:                               ;   in Loop: Header=BB1_15 Depth=1
	ldrb	w8, [x8, #3]
	cmp	w8, #108
	b.ne	LBB1_157
; %bb.86:                               ;   in Loop: Header=BB1_15 Depth=1
	mov	x8, #-5                         ; =0xfffffffffffffffb
	movk	x8, #32767, lsl #48
	cmp	x21, x8
	b.hi	LBB1_161
; %bb.87:                               ;   in Loop: Header=BB1_15 Depth=1
	mov	w9, #0                          ; =0x0
	mov	x22, #0                         ; =0x0
	str	xzr, [sp, #80]                  ; 8-byte Folded Spill
	mov	w10, #0                         ; =0x0
	mov	x11, #0                         ; =0x0
	add	x21, x21, #4
	b	LBB1_102
LBB1_88:                                ;   in Loop: Header=BB1_15 Depth=1
	cmp	x10, #5
	b.lt	LBB1_157
; %bb.89:                               ;   in Loop: Header=BB1_15 Depth=1
	ldrb	w9, [x8, #1]
	cmp	w9, #97
	b.ne	LBB1_157
; %bb.90:                               ;   in Loop: Header=BB1_15 Depth=1
	ldrb	w9, [x8, #2]
	cmp	w9, #108
	b.ne	LBB1_157
; %bb.91:                               ;   in Loop: Header=BB1_15 Depth=1
	ldrb	w9, [x8, #3]
	cmp	w9, #115
	b.ne	LBB1_157
; %bb.92:                               ;   in Loop: Header=BB1_15 Depth=1
	ldrb	w8, [x8, #4]
	cmp	w8, #101
	b.ne	LBB1_157
; %bb.93:                               ;   in Loop: Header=BB1_15 Depth=1
	ldr	x8, [sp, #8]                    ; 8-byte Folded Reload
	cmp	x21, x8
	b.hi	LBB1_161
; %bb.94:                               ;   in Loop: Header=BB1_15 Depth=1
	mov	w9, #0                          ; =0x0
	mov	x22, #0                         ; =0x0
	str	xzr, [sp, #80]                  ; 8-byte Folded Spill
	mov	w10, #0                         ; =0x0
	add	x21, x21, #5
	mov	w11, #1                         ; =0x1
	b	LBB1_102
LBB1_95:                                ;   in Loop: Header=BB1_15 Depth=1
	mov	x22, x8
LBB1_96:                                ;   in Loop: Header=BB1_15 Depth=1
	cmp	x22, x26
	b.ne	LBB1_98
LBB1_97:                                ;   in Loop: Header=BB1_15 Depth=1
	mov	w9, #0                          ; =0x0
	mov	w10, #0                         ; =0x0
	mov	x22, x26
	str	x21, [sp, #80]                  ; 8-byte Folded Spill
	mov	w11, #2                         ; =0x2
	mov	x21, x26
	b	LBB1_102
LBB1_98:                                ;   in Loop: Header=BB1_15 Depth=1
	b.hs	LBB1_159
; %bb.99:                               ;   in Loop: Header=BB1_15 Depth=1
	mov	x27, x1
	mov	x20, x16
	ldrb	w0, [x24, x22]
	mov	x19, x14
	bl	_f_niftyModule4_s_jsonNumberDelimiter
	mov	x14, x19
	tbz	w0, #0, LBB1_159
; %bb.100:                              ;   in Loop: Header=BB1_15 Depth=1
	mov	w9, #0                          ; =0x0
	mov	w10, #0                         ; =0x0
	str	x21, [sp, #80]                  ; 8-byte Folded Spill
	mov	w11, #2                         ; =0x2
	mov	x21, x22
LBB1_101:                               ;   in Loop: Header=BB1_15 Depth=1
	mov	x16, x20
	mov	w17, #56                        ; =0x38
	mov	x1, x27
LBB1_102:                               ;   in Loop: Header=BB1_15 Depth=1
	ldr	x20, [sp, #96]
	mov	x8, #9223372036854775807        ; =0x7fffffffffffffff
	cmp	x20, x8
	b.eq	LBB1_154
; %bb.103:                              ;   in Loop: Header=BB1_15 Depth=1
	subs	x8, x16, #1
	str	w9, [sp, #76]                   ; 4-byte Folded Spill
	stp	x11, x10, [sp, #56]             ; 16-byte Folded Spill
	b.lt	LBB1_106
; %bb.104:                              ;   in Loop: Header=BB1_15 Depth=1
	add	x8, x14, x8, lsl #5
	cmp	x25, #1
	str	w1, [sp, #92]                   ; 4-byte Folded Spill
	b.hi	LBB1_107
; %bb.105:                              ;   in Loop: Header=BB1_15 Depth=1
	mov	x12, #0                         ; =0x0
	mov	x13, #0                         ; =0x0
	mov	w9, #2                          ; =0x2
	b	LBB1_108
LBB1_106:                               ;   in Loop: Header=BB1_15 Depth=1
	mov	x12, #0                         ; =0x0
	mov	x13, #0                         ; =0x0
	str	x20, [sp, #144]
	mov	w8, #1                          ; =0x1
	str	w8, [sp, #92]                   ; 4-byte Folded Spill
	b	LBB1_109
LBB1_107:                               ;   in Loop: Header=BB1_15 Depth=1
	ldp	x13, x12, [x8, #16]
	mov	w9, #7                          ; =0x7
LBB1_108:                               ;   in Loop: Header=BB1_15 Depth=1
	str	x9, [x8, #8]
LBB1_109:                               ;   in Loop: Header=BB1_15 Depth=1
	ldr	x8, [sp, #96]
	mov	x9, #9223372036854775807        ; =0x7fffffffffffffff
	cmp	x8, x9
	b.eq	LBB1_150
; %bb.110:                              ;   in Loop: Header=BB1_15 Depth=1
	cmn	x8, #1
	b.lt	LBB1_150
; %bb.111:                              ;   in Loop: Header=BB1_15 Depth=1
	add	x9, x8, #1
	ldr	x10, [sp, #104]
	cmp	x8, x10
	b.ge	LBB1_113
; %bb.112:                              ;   in Loop: Header=BB1_15 Depth=1
	ldr	x25, [sp, #112]
	b	LBB1_118
LBB1_113:                               ;   in Loop: Header=BB1_15 Depth=1
	mov	x11, #9361                      ; =0x2491
	movk	x11, #37449, lsl #16
	movk	x11, #18724, lsl #32
	movk	x11, #1170, lsl #48
	cmp	x9, x11
	b.hi	LBB1_150
; %bb.114:                              ;   in Loop: Header=BB1_15 Depth=1
	stp	x13, x12, [sp, #16]             ; 16-byte Folded Spill
	str	x16, [sp, #32]                  ; 8-byte Folded Spill
	mov	x27, x14
	cmp	x10, #0
	mov	w11, #8                         ; =0x8
	csel	x10, x10, x11, gt
LBB1_115:                               ;   Parent Loop BB1_15 Depth=1
                                        ; =>  This Inner Loop Header: Depth=2
	mov	x11, x10
	lsl	x10, x10, #1
	cmp	x11, x8
	b.le	LBB1_115
; %bb.116:                              ;   in Loop: Header=BB1_15 Depth=1
	mov	x8, #9361                       ; =0x2491
	movk	x8, #37449, lsl #16
	movk	x8, #18724, lsl #32
	movk	x8, #1170, lsl #48
	cmp	x11, x8
	csel	x19, x9, x11, hi
	ldr	x0, [sp, #112]
	mov	x8, #24                         ; =0x18
	madd	x1, x19, x17, x8
	bl	_realloc
	mov	w9, #56                         ; =0x38
	mov	x14, x27
	cbz	x0, LBB1_150
; %bb.117:                              ;   in Loop: Header=BB1_15 Depth=1
	mov	x25, x0
	ldr	x8, [sp, #104]
	madd	x0, x8, x9, x0
	sub	x8, x19, x8
	lsl	x9, x8, #6
	sub	x1, x9, x8, lsl #3
	bl	_bzero
	ldp	x13, x12, [sp, #16]             ; 16-byte Folded Reload
	mov	w17, #56                        ; =0x38
	ldr	x16, [sp, #32]                  ; 8-byte Folded Reload
	mov	x14, x27
	stp	x19, x25, [sp, #104]
	ldr	x8, [sp, #96]
	add	x9, x8, #1
LBB1_118:                               ;   in Loop: Header=BB1_15 Depth=1
	str	x9, [sp, #96]
	madd	x8, x8, x17, x25
	ldp	x11, x10, [sp, #56]             ; 16-byte Folded Reload
	str	x11, [x8]
	add	x9, x20, #1
	strb	w10, [x8, #8]
	stur	wzr, [x8, #9]
	str	wzr, [x8, #12]
	ldr	x10, [sp, #80]                  ; 8-byte Folded Reload
	stp	x10, x22, [x8, #16]
	stp	x13, x12, [x8, #32]
	str	x9, [x8, #48]
	ldr	w8, [sp, #76]                   ; 4-byte Folded Reload
	cbz	w8, LBB1_128
; %bb.119:                              ;   in Loop: Header=BB1_15 Depth=1
	stp	xzr, xzr, [sp, #176]
	cmp	x11, #5
	mov	w8, #3                          ; =0x3
	csel	x9, x8, xzr, eq
	mov	x8, #9223372036854775807        ; =0x7fffffffffffffff
	cmp	x16, x8
	ldr	w1, [sp, #92]                   ; 4-byte Folded Reload
	b.eq	LBB1_152
; %bb.120:                              ;   in Loop: Header=BB1_15 Depth=1
	cmn	x16, #1
	b.lt	LBB1_152
; %bb.121:                              ;   in Loop: Header=BB1_15 Depth=1
	add	x22, x16, #1
	ldr	x8, [sp, #48]                   ; 8-byte Folded Reload
	cmp	x16, x8
	b.lt	LBB1_127
; %bb.122:                              ;   in Loop: Header=BB1_15 Depth=1
	lsr	x8, x22, #59
	cbnz	x8, LBB1_152
; %bb.123:                              ;   in Loop: Header=BB1_15 Depth=1
	str	x9, [sp, #80]                   ; 8-byte Folded Spill
	str	w1, [sp, #92]                   ; 4-byte Folded Spill
	ldr	x8, [sp, #48]                   ; 8-byte Folded Reload
	cmp	x8, #0
	mov	w9, #8                          ; =0x8
	csel	x9, x8, x9, gt
LBB1_124:                               ;   Parent Loop BB1_15 Depth=1
                                        ; =>  This Inner Loop Header: Depth=2
	mov	x8, x9
	lsl	x9, x9, #1
	cmp	x8, x16
	b.le	LBB1_124
; %bb.125:                              ;   in Loop: Header=BB1_15 Depth=1
	lsr	x9, x8, #59
	cmp	x9, #0
	csel	x19, x22, x8, ne
	mov	w8, #24                         ; =0x18
	orr	x1, x8, x19, lsl #5
	mov	x0, x14
	mov	x25, x14
	mov	x27, x16
	bl	_realloc
	mov	x14, x25
	cbz	x0, LBB1_152
; %bb.126:                              ;   in Loop: Header=BB1_15 Depth=1
	mov	x25, x0
	ldr	x8, [sp, #48]                   ; 8-byte Folded Reload
	add	x0, x0, x8, lsl #5
	sub	x8, x19, x8
	lsl	x1, x8, #5
	bl	_bzero
	ldr	x9, [sp, #80]                   ; 8-byte Folded Reload
	ldr	w1, [sp, #92]                   ; 4-byte Folded Reload
	mov	w17, #56                        ; =0x38
	mov	x16, x27
	str	x19, [sp, #48]                  ; 8-byte Folded Spill
	mov	x14, x25
LBB1_127:                               ;   in Loop: Header=BB1_15 Depth=1
	add	x8, x14, x16, lsl #5
	stp	x20, x9, [x8]
	ldr	q0, [sp, #176]
	str	q0, [x8, #16]
	mov	x16, x22
	b	LBB1_129
LBB1_128:                               ;   in Loop: Header=BB1_15 Depth=1
	ldr	w1, [sp, #92]                   ; 4-byte Folded Reload
LBB1_129:                               ;   in Loop: Header=BB1_15 Depth=1
	mov	w15, #1                         ; =0x1
	mov	x27, #9728                      ; =0x2600
	movk	x27, #1, lsl #32
LBB1_130:                               ;   in Loop: Header=BB1_15 Depth=1
	add	x28, x28, #1
	cmp	x28, x26
	b.ge	LBB1_132
; %bb.131:                              ;   in Loop: Header=BB1_15 Depth=1
	tbz	x21, #63, LBB1_15
LBB1_132:
	tbz	w1, #0, LBB1_137
; %bb.133:
	cbnz	x16, LBB1_137
; %bb.134:
	mov	x0, x14
	bl	_free
	ldr	x8, [sp, #112]
	str	x8, [x23]
	ldr	q0, [sp, #96]
	stur	q0, [x23, #8]
	ldr	x8, [sp, #136]
	str	x8, [x23, #24]
	ldur	q0, [sp, #120]
	str	q0, [x23, #32]
	mov	w0, #1                          ; =0x1
	b	LBB1_148
LBB1_135:
Lloh7:
	adrp	x8, lCPI1_14@PAGE
Lloh8:
	ldr	q0, [x8, lCPI1_14@PAGEOFF]
	str	q0, [sp, #192]
Lloh9:
	adrp	x8, l_.str.5@PAGE
Lloh10:
	add	x8, x8, l_.str.5@PAGEOFF
	ldp	q0, q1, [x8, #64]
	stur	q0, [x22, #88]
	stur	q1, [x22, #104]
	ldp	q0, q1, [x8, #96]
	stur	q0, [x22, #120]
	stur	q1, [x22, #136]
	ldp	q0, q1, [x8]
	stur	q0, [x22, #24]
	stur	q1, [x22, #40]
	ldp	q0, q1, [x8, #32]
	stur	q0, [x22, #56]
	mov	w8, #24                         ; =0x18
	str	x8, [sp, #208]
	stur	q1, [x22, #72]
	b	LBB1_139
LBB1_136:
	mov	x21, #0                         ; =0x0
	mov	x14, #0                         ; =0x0
	b	LBB1_138
LBB1_137:
	ldr	x19, [sp, #40]                  ; 8-byte Folded Reload
	add	x22, sp, #192
LBB1_138:
Lloh11:
	adrp	x8, lCPI1_0@PAGE
Lloh12:
	ldr	q0, [x8, lCPI1_0@PAGEOFF]
Lloh13:
	adrp	x8, l_.str.21@PAGE
Lloh14:
	add	x8, x8, l_.str.21@PAGEOFF
	stur	q0, [sp, #200]
	ldp	q0, q1, [x8, #64]
	stur	q0, [x22, #88]
	stur	q1, [x22, #104]
	ldp	q0, q1, [x8, #96]
	stur	q0, [x22, #120]
	stur	q1, [x22, #136]
	ldp	q0, q1, [x8]
	stur	q0, [x22, #24]
	stur	q1, [x22, #40]
	ldp	q0, q1, [x8, #32]
	stur	q0, [x22, #56]
	str	x21, [sp, #192]
	stur	q1, [x22, #72]
	mov	x0, x14
	bl	_free
LBB1_139:
	ldr	x8, [sp, #96]
	cmp	x8, #1
	b.lt	LBB1_141
; %bb.140:
	ldr	x0, [sp, #112]
	lsl	x9, x8, #6
	sub	x1, x9, x8, lsl #3
	bl	_bzero
LBB1_141:
	str	xzr, [sp, #96]
	ldr	x1, [sp, #120]
	cmp	x1, #1
	b.lt	LBB1_143
; %bb.142:
	ldr	x0, [sp, #136]
	bl	_bzero
LBB1_143:
	mov	x8, #-1                         ; =0xffffffffffffffff
	str	xzr, [sp, #120]
	str	x8, [sp, #144]
	ldr	x8, [sp, #200]
	cbnz	x8, LBB1_145
; %bb.144:
Lloh15:
	adrp	x8, lCPI1_15@PAGE
Lloh16:
	ldr	q0, [x8, lCPI1_15@PAGEOFF]
	str	q0, [sp, #192]
Lloh17:
	adrp	x8, l_.str.4@PAGE
Lloh18:
	add	x8, x8, l_.str.4@PAGEOFF
	ldp	q0, q1, [x8, #64]
	stur	q0, [x22, #88]
	stur	q1, [x22, #104]
	ldp	q0, q1, [x8, #96]
	stur	q0, [x22, #120]
	stur	q1, [x22, #136]
	ldp	q0, q1, [x8]
	stur	q0, [x22, #24]
	stur	q1, [x22, #40]
	ldp	q0, q1, [x8, #32]
	stur	q0, [x22, #56]
	mov	w8, #18                         ; =0x12
	str	x8, [sp, #208]
	stur	q1, [x22, #72]
LBB1_145:
	ldr	x0, [sp, #112]
	bl	_free
	ldr	x0, [sp, #136]
	bl	_free
	cbz	x19, LBB1_147
; %bb.146:
	ldr	x8, [sp, #208]
	mov	w9, #128                        ; =0x80
	cmp	x8, #128
	csel	x20, x8, x9, lo
Lloh19:
	adrp	x0, _jsonDocumentParse.message@TLVPPAGE
Lloh20:
	ldr	x0, [x0, _jsonDocumentParse.message@TLVPPAGEOFF]
	ldr	x8, [x0]
	blr	x8
	mov	x21, x0
	add	x1, x22, #24
	mov	x2, x20
	mov	w3, #129                        ; =0x81
	bl	___memcpy_chk
	mov	w0, #0                          ; =0x0
	strb	wzr, [x21, x20]
	ldr	x8, [sp, #192]
	stp	x8, x21, [x19]
	b	LBB1_148
LBB1_147:
	mov	w0, #0                          ; =0x0
LBB1_148:
	ldur	x8, [x29, #-96]
Lloh21:
	adrp	x9, ___stack_chk_guard@GOTPAGE
Lloh22:
	ldr	x9, [x9, ___stack_chk_guard@GOTPAGEOFF]
Lloh23:
	ldr	x9, [x9]
	cmp	x9, x8
	b.ne	LBB1_174
; %bb.149:
	ldp	x29, x30, [sp, #448]            ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #432]            ; 16-byte Folded Reload
	ldp	x22, x21, [sp, #416]            ; 16-byte Folded Reload
	ldp	x24, x23, [sp, #400]            ; 16-byte Folded Reload
	ldp	x26, x25, [sp, #384]            ; 16-byte Folded Reload
	ldp	x28, x27, [sp, #368]            ; 16-byte Folded Reload
	add	sp, sp, #464
	ret
LBB1_150:
Lloh24:
	adrp	x8, lCPI1_10@PAGE
Lloh25:
	ldr	q0, [x8, lCPI1_10@PAGEOFF]
Lloh26:
	adrp	x8, l_.str.19@PAGE
Lloh27:
	add	x8, x8, l_.str.19@PAGEOFF
	b	LBB1_173
LBB1_151:
Lloh28:
	adrp	x8, lCPI1_13@PAGE
Lloh29:
	ldr	q0, [x8, lCPI1_13@PAGEOFF]
Lloh30:
	adrp	x8, l_.str.8@PAGE
Lloh31:
	add	x8, x8, l_.str.8@PAGEOFF
	b	LBB1_173
LBB1_152:
Lloh32:
	adrp	x8, lCPI1_10@PAGE
Lloh33:
	ldr	q0, [x8, lCPI1_10@PAGEOFF]
Lloh34:
	adrp	x8, l_.str.20@PAGE
Lloh35:
	add	x8, x8, l_.str.20@PAGEOFF
	b	LBB1_173
LBB1_153:
Lloh36:
	adrp	x8, lCPI1_0@PAGE
Lloh37:
	ldr	q0, [x8, lCPI1_0@PAGEOFF]
Lloh38:
	adrp	x8, l_.str.12@PAGE
Lloh39:
	add	x8, x8, l_.str.12@PAGEOFF
	b	LBB1_173
LBB1_154:
Lloh40:
	adrp	x8, lCPI1_11@PAGE
Lloh41:
	ldr	q0, [x8, lCPI1_11@PAGEOFF]
Lloh42:
	adrp	x8, l_.str.18@PAGE
Lloh43:
	add	x8, x8, l_.str.18@PAGEOFF
	b	LBB1_162
LBB1_155:
Lloh44:
	adrp	x8, lCPI1_5@PAGE
Lloh45:
	ldr	q0, [x8, lCPI1_5@PAGEOFF]
Lloh46:
	adrp	x8, l_.str.36@PAGE
Lloh47:
	add	x8, x8, l_.str.36@PAGEOFF
	stur	q0, [sp, #200]
	ldp	q0, q1, [x8, #64]
	add	x9, sp, #192
	stur	q0, [x9, #88]
	stur	q1, [x9, #104]
	ldp	q0, q1, [x8, #96]
	stur	q0, [x9, #120]
	stur	q1, [x9, #136]
	ldp	q0, q1, [x8]
	stur	q0, [x9, #24]
	stur	q1, [x9, #40]
	ldp	q0, q1, [x8, #32]
	stur	q0, [x9, #56]
	str	x26, [sp, #192]
	b	LBB1_169
LBB1_156:
Lloh48:
	adrp	x8, lCPI1_2@PAGE
Lloh49:
	ldr	q0, [x8, lCPI1_2@PAGEOFF]
Lloh50:
	adrp	x8, l_.str.13@PAGE
Lloh51:
	add	x8, x8, l_.str.13@PAGEOFF
	b	LBB1_162
LBB1_157:
Lloh52:
	adrp	x8, lCPI1_4@PAGE
Lloh53:
	ldr	q0, [x8, lCPI1_4@PAGEOFF]
Lloh54:
	adrp	x8, l_.str.17@PAGE
Lloh55:
	add	x8, x8, l_.str.17@PAGEOFF
	b	LBB1_162
LBB1_158:
Lloh56:
	adrp	x8, lCPI1_1@PAGE
Lloh57:
	ldr	q0, [x8, lCPI1_1@PAGEOFF]
Lloh58:
	adrp	x8, l_.str.9@PAGE
Lloh59:
	add	x8, x8, l_.str.9@PAGEOFF
	b	LBB1_173
LBB1_159:
Lloh60:
	adrp	x8, lCPI1_9@PAGE
Lloh61:
	ldr	q0, [x8, lCPI1_9@PAGEOFF]
Lloh62:
	adrp	x8, l_.str.41@PAGE
Lloh63:
	add	x8, x8, l_.str.41@PAGEOFF
	b	LBB1_168
LBB1_160:
Lloh64:
	adrp	x8, lCPI1_6@PAGE
Lloh65:
	ldr	q0, [x8, lCPI1_6@PAGEOFF]
Lloh66:
	adrp	x8, l_.str.38@PAGE
Lloh67:
	add	x8, x8, l_.str.38@PAGEOFF
	b	LBB1_168
LBB1_161:
Lloh68:
	adrp	x8, lCPI1_3@PAGE
Lloh69:
	ldr	q0, [x8, lCPI1_3@PAGEOFF]
Lloh70:
	adrp	x8, l_.str.6@PAGE
Lloh71:
	add	x8, x8, l_.str.6@PAGEOFF
LBB1_162:
	stur	q0, [sp, #200]
	ldp	q0, q1, [x8, #64]
	add	x9, sp, #192
	stur	q0, [x9, #88]
	stur	q1, [x9, #104]
	ldp	q0, q1, [x8, #96]
	stur	q0, [x9, #120]
	stur	q1, [x9, #136]
	ldp	q0, q1, [x8]
	stur	q0, [x9, #24]
	stur	q1, [x9, #40]
	ldp	q0, q1, [x8, #32]
	stur	q0, [x9, #56]
	str	x21, [sp, #192]
	b	LBB1_169
LBB1_163:
Lloh72:
	adrp	x8, lCPI1_7@PAGE
Lloh73:
	ldr	q0, [x8, lCPI1_7@PAGEOFF]
Lloh74:
	adrp	x8, l_.str.37@PAGE
Lloh75:
	add	x8, x8, l_.str.37@PAGEOFF
	b	LBB1_168
LBB1_164:
Lloh76:
	adrp	x8, lCPI1_4@PAGE
Lloh77:
	ldr	q0, [x8, lCPI1_4@PAGEOFF]
Lloh78:
	adrp	x8, l_.str.10@PAGE
Lloh79:
	add	x8, x8, l_.str.10@PAGEOFF
	b	LBB1_173
LBB1_165:
	ldr	x0, [sp, #80]                   ; 8-byte Folded Reload
	b	LBB1_171
LBB1_166:
Lloh80:
	adrp	x9, lCPI1_8@PAGE
Lloh81:
	ldr	q0, [x9, lCPI1_8@PAGEOFF]
Lloh82:
	adrp	x9, l_.str.40@PAGE
Lloh83:
	add	x9, x9, l_.str.40@PAGEOFF
	stur	q0, [sp, #200]
	ldp	q0, q1, [x9, #64]
	add	x10, sp, #192
	stur	q0, [x10, #88]
	stur	q1, [x10, #104]
	ldp	q0, q1, [x9, #96]
	stur	q0, [x10, #120]
	stur	q1, [x10, #136]
	ldp	q0, q1, [x9]
	stur	q0, [x10, #24]
	stur	q1, [x10, #40]
	ldp	q0, q1, [x9, #32]
	stur	q0, [x10, #56]
	str	x8, [sp, #192]
	stur	q1, [x10, #72]
	b	LBB1_170
LBB1_167:
Lloh84:
	adrp	x8, lCPI1_7@PAGE
Lloh85:
	ldr	q0, [x8, lCPI1_7@PAGEOFF]
Lloh86:
	adrp	x8, l_.str.39@PAGE
Lloh87:
	add	x8, x8, l_.str.39@PAGEOFF
LBB1_168:
	stur	q0, [sp, #200]
	ldp	q0, q1, [x8, #64]
	add	x9, sp, #192
	stur	q0, [x9, #88]
	stur	q1, [x9, #104]
	ldp	q0, q1, [x8, #96]
	stur	q0, [x9, #120]
	stur	q1, [x9, #136]
	ldp	q0, q1, [x8]
	stur	q0, [x9, #24]
	stur	q1, [x9, #40]
	ldp	q0, q1, [x8, #32]
	stur	q0, [x9, #56]
	str	x22, [sp, #192]
LBB1_169:
	stur	q1, [x9, #72]
LBB1_170:
	mov	x0, x14
LBB1_171:
	bl	_free
	ldr	x19, [sp, #40]                  ; 8-byte Folded Reload
	add	x22, sp, #192
	b	LBB1_139
LBB1_172:
Lloh88:
	adrp	x8, lCPI1_12@PAGE
Lloh89:
	ldr	q0, [x8, lCPI1_12@PAGEOFF]
Lloh90:
	adrp	x8, l_.str.11@PAGE
Lloh91:
	add	x8, x8, l_.str.11@PAGEOFF
LBB1_173:
	stur	q0, [sp, #200]
	ldp	q0, q1, [x8, #64]
	add	x22, sp, #192
	stur	q0, [x22, #88]
	stur	q1, [x22, #104]
	ldp	q0, q1, [x8, #96]
	stur	q0, [x22, #120]
	stur	q1, [x22, #136]
	ldp	q0, q1, [x8]
	stur	q0, [x22, #24]
	stur	q1, [x22, #40]
	ldp	q0, q1, [x8, #32]
	stur	q0, [x22, #56]
	str	x21, [sp, #192]
	stur	q1, [x22, #72]
	mov	x0, x14
	bl	_free
	ldr	x19, [sp, #40]                  ; 8-byte Folded Reload
	b	LBB1_139
LBB1_174:
	bl	___stack_chk_fail
	.loh AdrpLdrGotLdr	Lloh0, Lloh1, Lloh2
	.loh AdrpAdd	Lloh5, Lloh6
	.loh AdrpAdd	Lloh3, Lloh4
	.loh AdrpAdd	Lloh9, Lloh10
	.loh AdrpAdrp	Lloh7, Lloh9
	.loh AdrpLdr	Lloh7, Lloh8
	.loh AdrpAdd	Lloh13, Lloh14
	.loh AdrpAdrp	Lloh11, Lloh13
	.loh AdrpLdr	Lloh11, Lloh12
	.loh AdrpAdd	Lloh17, Lloh18
	.loh AdrpAdrp	Lloh15, Lloh17
	.loh AdrpLdr	Lloh15, Lloh16
	.loh AdrpLdr	Lloh19, Lloh20
	.loh AdrpLdrGotLdr	Lloh21, Lloh22, Lloh23
	.loh AdrpAdd	Lloh26, Lloh27
	.loh AdrpAdrp	Lloh24, Lloh26
	.loh AdrpLdr	Lloh24, Lloh25
	.loh AdrpAdd	Lloh30, Lloh31
	.loh AdrpAdrp	Lloh28, Lloh30
	.loh AdrpLdr	Lloh28, Lloh29
	.loh AdrpAdd	Lloh34, Lloh35
	.loh AdrpAdrp	Lloh32, Lloh34
	.loh AdrpLdr	Lloh32, Lloh33
	.loh AdrpAdd	Lloh38, Lloh39
	.loh AdrpAdrp	Lloh36, Lloh38
	.loh AdrpLdr	Lloh36, Lloh37
	.loh AdrpAdd	Lloh42, Lloh43
	.loh AdrpAdrp	Lloh40, Lloh42
	.loh AdrpLdr	Lloh40, Lloh41
	.loh AdrpAdd	Lloh46, Lloh47
	.loh AdrpAdrp	Lloh44, Lloh46
	.loh AdrpLdr	Lloh44, Lloh45
	.loh AdrpAdd	Lloh50, Lloh51
	.loh AdrpAdrp	Lloh48, Lloh50
	.loh AdrpLdr	Lloh48, Lloh49
	.loh AdrpAdd	Lloh54, Lloh55
	.loh AdrpAdrp	Lloh52, Lloh54
	.loh AdrpLdr	Lloh52, Lloh53
	.loh AdrpAdd	Lloh58, Lloh59
	.loh AdrpAdrp	Lloh56, Lloh58
	.loh AdrpLdr	Lloh56, Lloh57
	.loh AdrpAdd	Lloh62, Lloh63
	.loh AdrpAdrp	Lloh60, Lloh62
	.loh AdrpLdr	Lloh60, Lloh61
	.loh AdrpAdd	Lloh66, Lloh67
	.loh AdrpAdrp	Lloh64, Lloh66
	.loh AdrpLdr	Lloh64, Lloh65
	.loh AdrpAdd	Lloh70, Lloh71
	.loh AdrpAdrp	Lloh68, Lloh70
	.loh AdrpLdr	Lloh68, Lloh69
	.loh AdrpAdd	Lloh74, Lloh75
	.loh AdrpAdrp	Lloh72, Lloh74
	.loh AdrpLdr	Lloh72, Lloh73
	.loh AdrpAdd	Lloh78, Lloh79
	.loh AdrpAdrp	Lloh76, Lloh78
	.loh AdrpLdr	Lloh76, Lloh77
	.loh AdrpAdd	Lloh82, Lloh83
	.loh AdrpAdrp	Lloh80, Lloh82
	.loh AdrpLdr	Lloh80, Lloh81
	.loh AdrpAdd	Lloh86, Lloh87
	.loh AdrpAdrp	Lloh84, Lloh86
	.loh AdrpLdr	Lloh84, Lloh85
	.loh AdrpAdd	Lloh90, Lloh91
	.loh AdrpAdrp	Lloh88, Lloh90
	.loh AdrpLdr	Lloh88, Lloh89
	.cfi_endproc
                                        ; -- End function
	.globl	_jsonDocumentDigest             ; -- Begin function jsonDocumentDigest
	.p2align	2
_jsonDocumentDigest:                    ; @jsonDocumentDigest
	.cfi_startproc
; %bb.0:
	sub	sp, sp, #192
	stp	x28, x27, [sp, #96]             ; 16-byte Folded Spill
	stp	x26, x25, [sp, #112]            ; 16-byte Folded Spill
	stp	x24, x23, [sp, #128]            ; 16-byte Folded Spill
	stp	x22, x21, [sp, #144]            ; 16-byte Folded Spill
	stp	x20, x19, [sp, #160]            ; 16-byte Folded Spill
	stp	x29, x30, [sp, #176]            ; 16-byte Folded Spill
	add	x29, sp, #176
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
	ldur	q0, [x0, #8]
	ldp	x8, x22, [x0]
	str	q0, [sp, #32]
	str	x8, [sp, #24]                   ; 8-byte Folded Spill
	str	x8, [sp, #48]
	ldr	q0, [x0, #32]
	stur	q0, [sp, #56]
	ldr	x8, [x0, #24]
	cmp	x22, #0
	csetm	x9, eq
	stp	x8, x9, [sp, #72]
	cmp	x22, #1
	b.lt	LBB2_42
; %bb.1:
	mov	x24, #0                         ; =0x0
	str	xzr, [sp, #16]                  ; 8-byte Folded Spill
	mov	x20, #0                         ; =0x0
	mov	x25, #0                         ; =0x0
	mov	x27, #0                         ; =0x0
	mov	x23, #36837                     ; =0x8fe5
	movk	x23, #4770, lsl #16
	movk	x23, #24369, lsl #32
	movk	x23, #35184, lsl #48
	mov	w28, #51719                     ; =0xca07
	movk	w28, #15258, lsl #16
	mov	x21, x22
LBB2_2:                                 ; =>This Loop Header: Depth=1
                                        ;     Child Loop BB2_5 Depth 2
                                        ;     Child Loop BB2_35 Depth 2
	cmp	x25, x21
	b.ne	LBB2_10
; %bb.3:                                ;   in Loop: Header=BB2_2 Depth=1
	cmp	x27, #1
	b.lt	LBB2_11
; %bb.4:                                ;   in Loop: Header=BB2_2 Depth=1
	sub	x8, x24, #8
	mov	w9, #1                          ; =0x1
	mov	x26, x27
LBB2_5:                                 ;   Parent Loop BB2_2 Depth=1
                                        ; =>  This Inner Loop Header: Depth=2
	subs	x10, x26, #1
	b.lt	LBB2_8
; %bb.6:                                ;   in Loop: Header=BB2_5 Depth=2
	ldr	x11, [x8, x26, lsl #3]
	cmp	x11, x21
	b.ne	LBB2_13
; %bb.7:                                ;   in Loop: Header=BB2_5 Depth=2
	add	x11, x20, x20, lsl #8
	add	x11, x11, #255
	smulh	x12, x11, x23
	add	x12, x12, x11
	asr	x13, x12, #29
	add	x12, x13, x12, lsr #63
	msub	x20, x12, x28, x11
	mov	x26, x10
LBB2_8:                                 ;   in Loop: Header=BB2_5 Depth=2
	cmp	x9, x27
	b.ge	LBB2_12
; %bb.9:                                ;   in Loop: Header=BB2_5 Depth=2
	add	x9, x9, #1
	cbnz	x26, LBB2_5
	b	LBB2_12
LBB2_10:                                ;   in Loop: Header=BB2_2 Depth=1
	mov	x26, x27
	cmp	x25, x22
	b.lt	LBB2_14
	b	LBB2_28
LBB2_11:                                ;   in Loop: Header=BB2_2 Depth=1
	mov	x26, x27
LBB2_12:                                ;   in Loop: Header=BB2_2 Depth=1
	mov	x21, x22
	cmp	x25, x22
	b.ge	LBB2_28
	b	LBB2_14
LBB2_13:                                ;   in Loop: Header=BB2_2 Depth=1
	mov	x21, x11
	cmp	x25, x22
	b.ge	LBB2_28
LBB2_14:                                ;   in Loop: Header=BB2_2 Depth=1
	ldr	x8, [sp, #24]                   ; 8-byte Folded Reload
	mov	w9, #56                         ; =0x38
	madd	x19, x25, x9, x8
	ldr	x1, [x19, #32]
	cmp	x1, #1
	b.lt	LBB2_16
; %bb.15:                               ;   in Loop: Header=BB2_2 Depth=1
	ldr	x2, [x19, #40]
	add	x8, sp, #32
	add	x0, x8, #24
	mov	x3, x20
	bl	_f_documentDigestTextBody
	mov	x20, x0
	tbnz	x0, #63, LBB2_43
LBB2_16:                                ;   in Loop: Header=BB2_2 Depth=1
	ldr	x8, [x19]
	cmp	x8, #1
	b.ne	LBB2_19
; %bb.17:                               ;   in Loop: Header=BB2_2 Depth=1
	ldrb	w9, [x19, #8]
	mov	w8, #513                        ; =0x201
	movk	w8, #1, lsl #16
	mul	x8, x20, x8
	cmp	w9, #1
	b.ne	LBB2_23
; %bb.18:                               ;   in Loop: Header=BB2_2 Depth=1
	add	x8, x8, #515
	b	LBB2_27
LBB2_19:                                ;   in Loop: Header=BB2_2 Depth=1
	add	x9, x20, x20, lsl #8
	add	x9, x9, x8
	add	x9, x9, #1
	smulh	x10, x9, x23
	add	x10, x10, x9
	asr	x11, x10, #29
	add	x10, x11, x10, lsr #63
	msub	x20, x10, x28, x9
	and	x8, x8, #0xfffffffffffffffe
	cmp	x8, #4
	b.eq	LBB2_24
; %bb.20:                               ;   in Loop: Header=BB2_2 Depth=1
	cmp	x8, #2
	b.ne	LBB2_28
; %bb.21:                               ;   in Loop: Header=BB2_2 Depth=1
	ldp	x1, x2, [x19, #16]
	add	x8, sp, #32
	add	x0, x8, #24
	mov	x3, x20
	bl	_f_documentDigestTextBody
	tbnz	x0, #63, LBB2_43
; %bb.22:                               ;   in Loop: Header=BB2_2 Depth=1
	mov	x20, x0
	b	LBB2_28
LBB2_23:                                ;   in Loop: Header=BB2_2 Depth=1
	add	x8, x8, #514
	b	LBB2_27
LBB2_24:                                ;   in Loop: Header=BB2_2 Depth=1
	ldr	x8, [sp, #24]                   ; 8-byte Folded Reload
	mov	w9, #56                         ; =0x38
	madd	x8, x25, x9, x8
	ldr	x19, [x8, #48]
	cmp	x19, x25
	ccmp	x19, x22, #0, gt
	b.gt	LBB2_43
; %bb.25:                               ;   in Loop: Header=BB2_2 Depth=1
	add	x8, x25, #1
	cmp	x19, x8
	b.ne	LBB2_30
; %bb.26:                               ;   in Loop: Header=BB2_2 Depth=1
	add	x8, x20, x20, lsl #8
	add	x8, x8, #255
LBB2_27:                                ;   in Loop: Header=BB2_2 Depth=1
	smulh	x9, x8, x23
	add	x9, x9, x8
	asr	x10, x9, #29
	add	x9, x10, x9, lsr #63
	msub	x20, x9, x28, x8
LBB2_28:                                ;   in Loop: Header=BB2_2 Depth=1
	mov	x27, x26
LBB2_29:                                ;   in Loop: Header=BB2_2 Depth=1
	add	x25, x25, #1
	cmp	x25, x22
	b.ne	LBB2_2
	b	LBB2_39
LBB2_30:                                ;   in Loop: Header=BB2_2 Depth=1
	mov	x8, #9223372036854775807        ; =0x7fffffffffffffff
	cmp	x26, x8
	b.eq	LBB2_43
; %bb.31:                               ;   in Loop: Header=BB2_2 Depth=1
	cmn	x26, #1
	b.lt	LBB2_43
; %bb.32:                               ;   in Loop: Header=BB2_2 Depth=1
	add	x27, x26, #1
	ldr	x8, [sp, #16]                   ; 8-byte Folded Reload
	cmp	x26, x8
	b.lt	LBB2_38
; %bb.33:                               ;   in Loop: Header=BB2_2 Depth=1
	mov	x8, #2305843009213693948        ; =0x1ffffffffffffffc
	cmp	x27, x8
	b.hi	LBB2_43
; %bb.34:                               ;   in Loop: Header=BB2_2 Depth=1
	mov	x10, x24
	ldr	x8, [sp, #16]                   ; 8-byte Folded Reload
	cmp	x8, #0
	mov	w9, #8                          ; =0x8
	csel	x8, x8, x9, gt
LBB2_35:                                ;   Parent Loop BB2_2 Depth=1
                                        ; =>  This Inner Loop Header: Depth=2
	mov	x9, x8
	lsl	x8, x8, #1
	cmp	x9, x26
	b.le	LBB2_35
; %bb.36:                               ;   in Loop: Header=BB2_2 Depth=1
	mov	x8, #2305843009213693948        ; =0x1ffffffffffffffc
	cmp	x9, x8
	csel	x24, x27, x9, hi
	lsl	x8, x24, #3
	add	x1, x8, #24
	mov	x0, x10
	str	x10, [sp, #8]                   ; 8-byte Folded Spill
	bl	_realloc
	cbz	x0, LBB2_45
; %bb.37:                               ;   in Loop: Header=BB2_2 Depth=1
	mov	x21, x0
	ldr	x8, [sp, #16]                   ; 8-byte Folded Reload
	add	x0, x0, x8, lsl #3
	sub	x8, x24, x8
	lsl	x1, x8, #3
	bl	_bzero
	str	x24, [sp, #16]                  ; 8-byte Folded Spill
	mov	x24, x21
LBB2_38:                                ;   in Loop: Header=BB2_2 Depth=1
	str	x19, [x24, x26, lsl #3]
	mov	x21, x19
	b	LBB2_29
LBB2_39:
	cmp	x27, #1
	b.lt	LBB2_44
; %bb.40:
	mov	w8, #51719                      ; =0xca07
	movk	w8, #15258, lsl #16
LBB2_41:                                ; =>This Inner Loop Header: Depth=1
	add	x9, x20, x20, lsl #8
	add	x9, x9, #255
	smulh	x10, x9, x23
	add	x10, x10, x9
	asr	x11, x10, #29
	add	x10, x11, x10, lsr #63
	msub	x20, x10, x8, x9
	subs	x27, x27, #1
	b.ne	LBB2_41
	b	LBB2_44
LBB2_42:
	mov	x24, #0                         ; =0x0
	mov	x20, #0                         ; =0x0
	b	LBB2_44
LBB2_43:
	mov	x20, #-1                        ; =0xffffffffffffffff
LBB2_44:
	mov	x0, x24
	bl	_free
	mov	x0, x20
	ldp	x29, x30, [sp, #176]            ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #160]            ; 16-byte Folded Reload
	ldp	x22, x21, [sp, #144]            ; 16-byte Folded Reload
	ldp	x24, x23, [sp, #128]            ; 16-byte Folded Reload
	ldp	x26, x25, [sp, #112]            ; 16-byte Folded Reload
	ldp	x28, x27, [sp, #96]             ; 16-byte Folded Reload
	add	sp, sp, #192
	ret
LBB2_45:
	mov	x20, #-1                        ; =0xffffffffffffffff
	ldr	x24, [sp, #8]                   ; 8-byte Folded Reload
	b	LBB2_44
	.cfi_endproc
                                        ; -- End function
	.section	__TEXT,__literal16,16byte_literals
	.p2align	4, 0x0                          ; -- Begin function f_niftyModule3_s_jsonAppendString
lCPI3_0:
	.quad	3                               ; 0x3
	.quad	15                              ; 0xf
lCPI3_1:
	.quad	3                               ; 0x3
	.quad	21                              ; 0x15
lCPI3_2:
	.quad	3                               ; 0x3
	.quad	19                              ; 0x13
lCPI3_3:
	.quad	5                               ; 0x5
	.quad	24                              ; 0x18
lCPI3_4:
	.quad	3                               ; 0x3
	.quad	17                              ; 0x11
lCPI3_5:
	.quad	4                               ; 0x4
	.quad	22                              ; 0x16
lCPI3_6:
	.quad	4                               ; 0x4
	.quad	21                              ; 0x15
lCPI3_7:
	.quad	4                               ; 0x4
	.quad	24                              ; 0x18
lCPI3_8:
	.quad	4                               ; 0x4
	.quad	26                              ; 0x1a
lCPI3_9:
	.quad	3                               ; 0x3
	.quad	22                              ; 0x16
	.section	__TEXT,__text,regular,pure_instructions
	.p2align	2
_f_niftyModule3_s_jsonAppendString:     ; @f_niftyModule3_s_jsonAppendString
	.cfi_startproc
; %bb.0:
	sub	sp, sp, #144
	stp	x28, x27, [sp, #48]             ; 16-byte Folded Spill
	stp	x26, x25, [sp, #64]             ; 16-byte Folded Spill
	stp	x24, x23, [sp, #80]             ; 16-byte Folded Spill
	stp	x22, x21, [sp, #96]             ; 16-byte Folded Spill
	stp	x20, x19, [sp, #112]            ; 16-byte Folded Spill
	stp	x29, x30, [sp, #128]            ; 16-byte Folded Spill
	add	x29, sp, #128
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
	mov	x20, x3
	mov	x19, x2
	ldr	x9, [x2]
	tbnz	x1, #63, LBB3_106
; %bb.1:
	mov	x22, x0
	ldr	x10, [x0]
	cmp	x1, x10
	b.ge	LBB3_106
; %bb.2:
	ldr	x8, [x22, #16]
	ldrb	w8, [x8, x1]
	cmp	w8, #34
	b.ne	LBB3_112
; %bb.3:
	stp	x9, x10, [sp, #8]               ; 16-byte Folded Spill
	mov	x24, #0                         ; =0x0
	mov	x27, #0                         ; =0x0
	add	x21, x1, #1
	mov	w8, #128                        ; =0x80
	mov	w9, #191                        ; =0xbf
	str	x9, [sp, #32]                   ; 8-byte Folded Spill
LBB3_4:                                 ; =>This Loop Header: Depth=1
                                        ;     Child Loop BB3_11 Depth 2
                                        ;       Child Loop BB3_18 Depth 3
                                        ;     Child Loop BB3_87 Depth 2
                                        ;     Child Loop BB3_73 Depth 2
                                        ;     Child Loop BB3_39 Depth 2
	tbnz	x21, #63, LBB3_114
; %bb.5:                                ;   in Loop: Header=BB3_4 Depth=1
	ldr	x25, [x22]
	cmp	x21, x25
	b.ge	LBB3_114
; %bb.6:                                ;   in Loop: Header=BB3_4 Depth=1
	cbz	x24, LBB3_8
; %bb.7:                                ;   in Loop: Header=BB3_4 Depth=1
	mov	x23, x25
	mov	x25, x21
	cmp	x25, x23
	b.lt	LBB3_26
	b	LBB3_117
LBB3_8:                                 ;   in Loop: Header=BB3_4 Depth=1
	str	x8, [sp, #24]                   ; 8-byte Folded Spill
	b	LBB3_11
LBB3_9:                                 ;   in Loop: Header=BB3_11 Depth=2
	ldr	x23, [x19, #16]
LBB3_10:                                ;   in Loop: Header=BB3_11 Depth=2
	strb	w26, [x23, x8]
	ldr	x8, [x19]
	add	x8, x8, #1
	str	x8, [x19]
	add	x21, x21, #1
	cmp	x21, x25
	b.eq	LBB3_24
LBB3_11:                                ;   Parent Loop BB3_4 Depth=1
                                        ; =>  This Loop Header: Depth=2
                                        ;       Child Loop BB3_18 Depth 3
	ldr	x8, [x22, #16]
	ldrb	w8, [x8, x21]
	sxtb	w26, w8
	cmp	w26, #32
	b.lt	LBB3_23
; %bb.12:                               ;   in Loop: Header=BB3_11 Depth=2
	cmp	w26, #34
	b.eq	LBB3_23
; %bb.13:                               ;   in Loop: Header=BB3_11 Depth=2
	and	w8, w26, #0xff
	cmp	w8, #92
	b.eq	LBB3_23
; %bb.14:                               ;   in Loop: Header=BB3_11 Depth=2
	ldr	x8, [x19]
	mov	x9, #9223372036854775807        ; =0x7fffffffffffffff
	cmp	x8, x9
	ccmn	x8, #1, #8, ne
	b.lt	LBB3_113
; %bb.15:                               ;   in Loop: Header=BB3_11 Depth=2
	ldr	x9, [x19, #8]
	cmp	x8, x9
	b.lt	LBB3_9
; %bb.16:                               ;   in Loop: Header=BB3_11 Depth=2
	cmp	x9, #0
	mov	w10, #8                         ; =0x8
	csel	x28, x9, x10, gt
	cmp	x28, x8
	b.gt	LBB3_21
; %bb.17:                               ;   in Loop: Header=BB3_11 Depth=2
	add	x9, x8, #1
	mov	x10, #4611686018427387903       ; =0x3fffffffffffffff
LBB3_18:                                ;   Parent Loop BB3_4 Depth=1
                                        ;     Parent Loop BB3_11 Depth=2
                                        ; =>    This Inner Loop Header: Depth=3
	cmp	x28, x10
	b.gt	LBB3_20
; %bb.19:                               ;   in Loop: Header=BB3_18 Depth=3
	lsl	x28, x28, #1
	cmp	x28, x8
	b.le	LBB3_18
	b	LBB3_21
LBB3_20:                                ;   in Loop: Header=BB3_11 Depth=2
	mov	x28, x9
LBB3_21:                                ;   in Loop: Header=BB3_11 Depth=2
	ldr	x0, [x19, #16]
	add	x1, x28, #24
	bl	_realloc
	cbz	x0, LBB3_113
; %bb.22:                               ;   in Loop: Header=BB3_11 Depth=2
	mov	x23, x0
	ldr	x8, [x19, #8]
	sub	x1, x28, x8
	add	x0, x0, x8
	bl	_bzero
	stp	x28, x23, [x19, #8]
	ldr	x8, [x19]
	b	LBB3_10
LBB3_23:                                ;   in Loop: Header=BB3_4 Depth=1
	mov	x25, x21
LBB3_24:                                ;   in Loop: Header=BB3_4 Depth=1
	ldr	x8, [sp, #24]                   ; 8-byte Folded Reload
	tbnz	x25, #63, LBB3_117
; %bb.25:                               ;   in Loop: Header=BB3_4 Depth=1
	ldr	x23, [x22]
	cmp	x25, x23
	b.ge	LBB3_117
LBB3_26:                                ;   in Loop: Header=BB3_4 Depth=1
	ldr	x28, [x22, #16]
	ldrb	w26, [x28, x25]
	add	x21, x25, #1
	subs	x24, x24, #1
	b.lt	LBB3_32
; %bb.27:                               ;   in Loop: Header=BB3_4 Depth=1
	cmp	x8, x26
	ldr	x8, [sp, #32]                   ; 8-byte Folded Reload
	ccmp	x8, x26, #8, le
	b.lt	LBB3_118
; %bb.28:                               ;   in Loop: Header=BB3_4 Depth=1
	ldr	x8, [x19]
	mov	x9, #9223372036854775807        ; =0x7fffffffffffffff
	cmp	x8, x9
	b.eq	LBB3_116
; %bb.29:                               ;   in Loop: Header=BB3_4 Depth=1
	cmn	x8, #1
	b.lt	LBB3_116
; %bb.30:                               ;   in Loop: Header=BB3_4 Depth=1
	ldr	x9, [x19, #8]
	cmp	x8, x9
	b.ge	LBB3_37
; %bb.31:                               ;   in Loop: Header=BB3_4 Depth=1
	ldr	x23, [x19, #16]
	b	LBB3_56
LBB3_32:                                ;   in Loop: Header=BB3_4 Depth=1
	cmp	w26, #92
	b.eq	LBB3_41
; %bb.33:                               ;   in Loop: Header=BB3_4 Depth=1
	cmp	w26, #34
	b.eq	LBB3_119
; %bb.34:                               ;   in Loop: Header=BB3_4 Depth=1
	cmp	w26, #31
	b.ls	LBB3_120
; %bb.35:                               ;   in Loop: Header=BB3_4 Depth=1
	tbnz	w26, #7, LBB3_57
; %bb.36:                               ;   in Loop: Header=BB3_4 Depth=1
	str	x8, [sp, #24]                   ; 8-byte Folded Spill
	mov	x24, #0                         ; =0x0
	b	LBB3_81
LBB3_37:                                ;   in Loop: Header=BB3_4 Depth=1
	cmp	x9, #0
	mov	w10, #8                         ; =0x8
	csel	x28, x9, x10, gt
	cmp	x28, x8
	b.gt	LBB3_54
; %bb.38:                               ;   in Loop: Header=BB3_4 Depth=1
	add	x9, x8, #1
	mov	x10, #4611686018427387903       ; =0x3fffffffffffffff
LBB3_39:                                ;   Parent Loop BB3_4 Depth=1
                                        ; =>  This Inner Loop Header: Depth=2
	cmp	x28, x10
	b.gt	LBB3_53
; %bb.40:                               ;   in Loop: Header=BB3_39 Depth=2
	lsl	x28, x28, #1
	cmp	x28, x8
	b.le	LBB3_39
	b	LBB3_54
LBB3_41:                                ;   in Loop: Header=BB3_4 Depth=1
	cmp	x21, x23
	b.hs	LBB3_123
; %bb.42:                               ;   in Loop: Header=BB3_4 Depth=1
	ldrb	w26, [x28, x21]
	add	x21, x25, #2
	str	x21, [sp, #40]
	cmp	w26, #101
	str	x8, [sp, #24]                   ; 8-byte Folded Spill
	b.le	LBB3_50
; %bb.43:                               ;   in Loop: Header=BB3_4 Depth=1
	cmp	w26, #113
	b.le	LBB3_59
; %bb.44:                               ;   in Loop: Header=BB3_4 Depth=1
	cmp	w26, #114
	b.eq	LBB3_65
; %bb.45:                               ;   in Loop: Header=BB3_4 Depth=1
	cmp	w26, #116
	b.eq	LBB3_64
; %bb.46:                               ;   in Loop: Header=BB3_4 Depth=1
	cmp	w26, #117
	b.ne	LBB3_125
; %bb.47:                               ;   in Loop: Header=BB3_4 Depth=1
	add	x1, sp, #40
	mov	x0, x22
	bl	_f_niftyModule3_s_jsonStringQuadValue
	tbnz	x0, #63, LBB3_126
; %bb.48:                               ;   in Loop: Header=BB3_4 Depth=1
	mov	x21, x0
	and	x8, x0, #0x7ffffffffffffc00
	mov	w9, #55296                      ; =0xd800
	cmp	x8, x9
	b.eq	LBB3_96
; %bb.49:                               ;   in Loop: Header=BB3_4 Depth=1
	mov	w9, #56320                      ; =0xdc00
	cmp	x8, x9
	b.ne	LBB3_104
	b	LBB3_132
LBB3_50:                                ;   in Loop: Header=BB3_4 Depth=1
	sub	w8, w26, #34
	cmp	w8, #58
	mov	w9, #1                          ; =0x1
	lsl	x8, x9, x8
	mov	x9, #8193                       ; =0x2001
	movk	x9, #1024, lsl #48
	and	x8, x8, x9
	ccmp	x8, #0, #4, ls
	b.ne	LBB3_67
; %bb.51:                               ;   in Loop: Header=BB3_4 Depth=1
	cmp	w26, #98
	b.ne	LBB3_125
; %bb.52:                               ;   in Loop: Header=BB3_4 Depth=1
	mov	w26, #8                         ; =0x8
	b	LBB3_67
LBB3_53:                                ;   in Loop: Header=BB3_4 Depth=1
	mov	x28, x9
LBB3_54:                                ;   in Loop: Header=BB3_4 Depth=1
	ldr	x0, [x19, #16]
	add	x1, x28, #24
	bl	_realloc
	cbz	x0, LBB3_116
; %bb.55:                               ;   in Loop: Header=BB3_4 Depth=1
	mov	x23, x0
	ldr	x8, [x19, #8]
	sub	x1, x28, x8
	add	x0, x0, x8
	bl	_bzero
	stp	x28, x23, [x19, #8]
	ldr	x8, [x19]
LBB3_56:                                ;   in Loop: Header=BB3_4 Depth=1
	strb	w26, [x23, x8]
	ldr	x8, [x19]
	add	x8, x8, #1
	str	x8, [x19]
	mov	w8, #191                        ; =0xbf
	str	x8, [sp, #32]                   ; 8-byte Folded Spill
	mov	w8, #128                        ; =0x80
	ldr	x10, [sp, #16]                  ; 8-byte Folded Reload
	b	LBB3_95
LBB3_57:                                ;   in Loop: Header=BB3_4 Depth=1
	sub	w8, w26, #194
	cmp	w8, #30
	b.hs	LBB3_62
; %bb.58:                               ;   in Loop: Header=BB3_4 Depth=1
	mov	w8, #191                        ; =0xbf
	str	x8, [sp, #32]                   ; 8-byte Folded Spill
	mov	w8, #128                        ; =0x80
	str	x8, [sp, #24]                   ; 8-byte Folded Spill
	mov	w24, #1                         ; =0x1
	b	LBB3_81
LBB3_59:                                ;   in Loop: Header=BB3_4 Depth=1
	cmp	w26, #102
	b.eq	LBB3_66
; %bb.60:                               ;   in Loop: Header=BB3_4 Depth=1
	cmp	w26, #110
	b.ne	LBB3_125
; %bb.61:                               ;   in Loop: Header=BB3_4 Depth=1
	mov	w26, #10                        ; =0xa
	b	LBB3_67
LBB3_62:                                ;   in Loop: Header=BB3_4 Depth=1
	and	w8, w26, #0xf0
	cmp	w8, #224
	b.ne	LBB3_79
; %bb.63:                               ;   in Loop: Header=BB3_4 Depth=1
	cmp	w26, #224
	mov	w8, #128                        ; =0x80
	mov	w9, #160                        ; =0xa0
	csel	x10, x9, x8, eq
	cmp	w26, #237
	mov	w8, #191                        ; =0xbf
	mov	w9, #159                        ; =0x9f
	csel	x8, x9, x8, eq
	stp	x10, x8, [sp, #24]              ; 16-byte Folded Spill
	mov	w24, #2                         ; =0x2
	b	LBB3_81
LBB3_64:                                ;   in Loop: Header=BB3_4 Depth=1
	mov	w26, #9                         ; =0x9
	b	LBB3_67
LBB3_65:                                ;   in Loop: Header=BB3_4 Depth=1
	mov	w26, #13                        ; =0xd
	b	LBB3_67
LBB3_66:                                ;   in Loop: Header=BB3_4 Depth=1
	mov	w26, #12                        ; =0xc
LBB3_67:                                ;   in Loop: Header=BB3_4 Depth=1
	ldr	x8, [x19]
	mov	x9, #9223372036854775807        ; =0x7fffffffffffffff
	cmp	x8, x9
	b.eq	LBB3_116
; %bb.68:                               ;   in Loop: Header=BB3_4 Depth=1
	cmn	x8, #1
	b.lt	LBB3_116
; %bb.69:                               ;   in Loop: Header=BB3_4 Depth=1
	ldr	x9, [x19, #8]
	cmp	x8, x9
	b.ge	LBB3_71
; %bb.70:                               ;   in Loop: Header=BB3_4 Depth=1
	ldr	x23, [x19, #16]
	b	LBB3_78
LBB3_71:                                ;   in Loop: Header=BB3_4 Depth=1
	cmp	x9, #0
	mov	w10, #8                         ; =0x8
	csel	x24, x9, x10, gt
	cmp	x24, x8
	b.gt	LBB3_76
; %bb.72:                               ;   in Loop: Header=BB3_4 Depth=1
	add	x9, x8, #1
	mov	x10, #4611686018427387903       ; =0x3fffffffffffffff
LBB3_73:                                ;   Parent Loop BB3_4 Depth=1
                                        ; =>  This Inner Loop Header: Depth=2
	cmp	x24, x10
	b.gt	LBB3_75
; %bb.74:                               ;   in Loop: Header=BB3_73 Depth=2
	lsl	x24, x24, #1
	cmp	x24, x8
	b.le	LBB3_73
	b	LBB3_76
LBB3_75:                                ;   in Loop: Header=BB3_4 Depth=1
	mov	x24, x9
LBB3_76:                                ;   in Loop: Header=BB3_4 Depth=1
	ldr	x0, [x19, #16]
	add	x1, x24, #24
	bl	_realloc
	cbz	x0, LBB3_116
; %bb.77:                               ;   in Loop: Header=BB3_4 Depth=1
	mov	x23, x0
	ldr	x8, [x19, #8]
	sub	x1, x24, x8
	add	x0, x0, x8
	bl	_bzero
	stp	x24, x23, [x19, #8]
	ldr	x8, [x19]
LBB3_78:                                ;   in Loop: Header=BB3_4 Depth=1
	mov	x24, #0                         ; =0x0
	strb	w26, [x23, x8]
	b	LBB3_93
LBB3_79:                                ;   in Loop: Header=BB3_4 Depth=1
	sub	w8, w26, #240
	cmp	w8, #4
	b.hi	LBB3_128
; %bb.80:                               ;   in Loop: Header=BB3_4 Depth=1
	cmp	w26, #240
	mov	w8, #128                        ; =0x80
	mov	w9, #144                        ; =0x90
	csel	x10, x9, x8, eq
	cmp	w26, #244
	mov	w8, #191                        ; =0xbf
	mov	w9, #143                        ; =0x8f
	csel	x8, x9, x8, eq
	stp	x10, x8, [sp, #24]              ; 16-byte Folded Spill
	mov	w24, #3                         ; =0x3
LBB3_81:                                ;   in Loop: Header=BB3_4 Depth=1
	ldr	x8, [x19]
	mov	x9, #9223372036854775807        ; =0x7fffffffffffffff
	cmp	x8, x9
	b.eq	LBB3_116
; %bb.82:                               ;   in Loop: Header=BB3_4 Depth=1
	cmn	x8, #1
	b.lt	LBB3_116
; %bb.83:                               ;   in Loop: Header=BB3_4 Depth=1
	ldr	x9, [x19, #8]
	cmp	x8, x9
	b.ge	LBB3_85
; %bb.84:                               ;   in Loop: Header=BB3_4 Depth=1
	ldr	x23, [x19, #16]
	b	LBB3_92
LBB3_85:                                ;   in Loop: Header=BB3_4 Depth=1
	cmp	x9, #0
	mov	w10, #8                         ; =0x8
	csel	x28, x9, x10, gt
	cmp	x28, x8
	b.gt	LBB3_90
; %bb.86:                               ;   in Loop: Header=BB3_4 Depth=1
	add	x9, x8, #1
	mov	x10, #4611686018427387903       ; =0x3fffffffffffffff
LBB3_87:                                ;   Parent Loop BB3_4 Depth=1
                                        ; =>  This Inner Loop Header: Depth=2
	cmp	x28, x10
	b.gt	LBB3_89
; %bb.88:                               ;   in Loop: Header=BB3_87 Depth=2
	lsl	x28, x28, #1
	cmp	x28, x8
	b.le	LBB3_87
	b	LBB3_90
LBB3_89:                                ;   in Loop: Header=BB3_4 Depth=1
	mov	x28, x9
LBB3_90:                                ;   in Loop: Header=BB3_4 Depth=1
	ldr	x0, [x19, #16]
	add	x1, x28, #24
	bl	_realloc
	cbz	x0, LBB3_116
; %bb.91:                               ;   in Loop: Header=BB3_4 Depth=1
	mov	x23, x0
	ldr	x8, [x19, #8]
	sub	x1, x28, x8
	add	x0, x0, x8
	bl	_bzero
	stp	x28, x23, [x19, #8]
	ldr	x8, [x19]
LBB3_92:                                ;   in Loop: Header=BB3_4 Depth=1
	strb	w26, [x23, x8]
LBB3_93:                                ;   in Loop: Header=BB3_4 Depth=1
	ldr	x8, [x19]
	add	x8, x8, #1
	str	x8, [x19]
LBB3_94:                                ;   in Loop: Header=BB3_4 Depth=1
	ldp	x10, x8, [sp, #16]              ; 16-byte Folded Reload
LBB3_95:                                ;   in Loop: Header=BB3_4 Depth=1
	add	x27, x27, #1
	cmp	x27, x10
	b.ne	LBB3_4
	b	LBB3_114
LBB3_96:                                ;   in Loop: Header=BB3_4 Depth=1
	ldr	x8, [sp, #40]
	tbnz	x8, #63, LBB3_124
; %bb.97:                               ;   in Loop: Header=BB3_4 Depth=1
	cmp	x8, x23
	b.hs	LBB3_124
; %bb.98:                               ;   in Loop: Header=BB3_4 Depth=1
	ldrb	w9, [x28, x8]
	cmp	w9, #92
	b.ne	LBB3_124
; %bb.99:                               ;   in Loop: Header=BB3_4 Depth=1
	add	x9, x8, #1
	cmp	x9, x23
	b.hs	LBB3_127
; %bb.100:                              ;   in Loop: Header=BB3_4 Depth=1
	ldrb	w10, [x28, x9]
	cmp	w10, #117
	b.ne	LBB3_127
; %bb.101:                              ;   in Loop: Header=BB3_4 Depth=1
	add	x8, x8, #2
	str	x8, [sp, #40]
	add	x1, sp, #40
	mov	x0, x22
	bl	_f_niftyModule3_s_jsonStringQuadValue
	tbnz	x0, #63, LBB3_129
; %bb.102:                              ;   in Loop: Header=BB3_4 Depth=1
	sub	x8, x0, #14, lsl #12            ; =57344
	cmn	x8, #1025
	b.ls	LBB3_129
; %bb.103:                              ;   in Loop: Header=BB3_4 Depth=1
	add	x8, x0, x21, lsl #10
	mov	x9, #-56320                     ; =0xffffffffffff2400
	movk	x9, #64672, lsl #16
	add	x21, x8, x9
LBB3_104:                               ;   in Loop: Header=BB3_4 Depth=1
	mov	x0, x19
	mov	x1, x21
	bl	_f_niftyModule3_s_jsonStringEncode
	cbz	w0, LBB3_116
; %bb.105:                              ;   in Loop: Header=BB3_4 Depth=1
	mov	x24, #0                         ; =0x0
	ldr	x21, [sp, #40]
	b	LBB3_94
LBB3_106:
Lloh92:
	adrp	x8, lCPI3_0@PAGE
Lloh93:
	ldr	q0, [x8, lCPI3_0@PAGEOFF]
Lloh94:
	adrp	x8, l_.str.22@PAGE
Lloh95:
	add	x8, x8, l_.str.22@PAGEOFF
LBB3_107:
	stur	q0, [x20, #8]
	ldp	q0, q1, [x8, #64]
	stur	q0, [x20, #88]
	stur	q1, [x20, #104]
	ldp	q0, q1, [x8, #96]
	stur	q0, [x20, #120]
	stur	q1, [x20, #136]
	ldp	q0, q1, [x8]
	stur	q0, [x20, #24]
	stur	q1, [x20, #40]
	ldp	q0, q1, [x8, #32]
	stur	q0, [x20, #56]
	str	x1, [x20]
	stur	q1, [x20, #72]
	tbnz	x9, #63, LBB3_109
LBB3_108:
	ldr	x8, [x19, #8]
	cmp	x9, x8
	b.le	LBB3_110
LBB3_109:
	mov	x21, #0                         ; =0x0
	mov	x1, #0                          ; =0x0
	b	LBB3_111
LBB3_110:
	mov	x21, #0                         ; =0x0
	mov	x1, #0                          ; =0x0
	str	x9, [x19]
LBB3_111:
	mov	x0, x21
	ldp	x29, x30, [sp, #128]            ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #112]            ; 16-byte Folded Reload
	ldp	x22, x21, [sp, #96]             ; 16-byte Folded Reload
	ldp	x24, x23, [sp, #80]             ; 16-byte Folded Reload
	ldp	x26, x25, [sp, #64]             ; 16-byte Folded Reload
	ldp	x28, x27, [sp, #48]             ; 16-byte Folded Reload
	add	sp, sp, #144
	ret
LBB3_112:
Lloh96:
	adrp	x8, lCPI3_1@PAGE
Lloh97:
	ldr	q0, [x8, lCPI3_1@PAGEOFF]
Lloh98:
	adrp	x8, l_.str.23@PAGE
Lloh99:
	add	x8, x8, l_.str.23@PAGEOFF
	b	LBB3_107
LBB3_113:
Lloh100:
	adrp	x8, lCPI3_3@PAGE
Lloh101:
	ldr	q0, [x8, lCPI3_3@PAGEOFF]
Lloh102:
	adrp	x8, l_.str.25@PAGE
Lloh103:
	add	x8, x8, l_.str.25@PAGEOFF
	b	LBB3_115
LBB3_114:
Lloh104:
	adrp	x8, lCPI3_2@PAGE
Lloh105:
	ldr	q0, [x8, lCPI3_2@PAGEOFF]
Lloh106:
	adrp	x8, l_.str.24@PAGE
Lloh107:
	add	x8, x8, l_.str.24@PAGEOFF
LBB3_115:
	stur	q0, [x20, #8]
	ldp	q0, q1, [x8, #64]
	stur	q0, [x20, #88]
	stur	q1, [x20, #104]
	ldp	q0, q1, [x8, #96]
	stur	q0, [x20, #120]
	stur	q1, [x20, #136]
	ldp	q0, q1, [x8]
	stur	q0, [x20, #24]
	stur	q1, [x20, #40]
	ldp	q0, q1, [x8, #32]
	stur	q0, [x20, #56]
	str	x21, [x20]
	b	LBB3_122
LBB3_116:
Lloh108:
	adrp	x8, lCPI3_3@PAGE
Lloh109:
	ldr	q0, [x8, lCPI3_3@PAGEOFF]
Lloh110:
	adrp	x8, l_.str.25@PAGE
Lloh111:
	add	x8, x8, l_.str.25@PAGEOFF
	b	LBB3_121
LBB3_117:
Lloh112:
	adrp	x8, lCPI3_2@PAGE
Lloh113:
	ldr	q0, [x8, lCPI3_2@PAGEOFF]
Lloh114:
	adrp	x8, l_.str.24@PAGE
Lloh115:
	add	x8, x8, l_.str.24@PAGEOFF
	b	LBB3_121
LBB3_118:
Lloh116:
	adrp	x8, lCPI3_8@PAGE
Lloh117:
	ldr	q0, [x8, lCPI3_8@PAGEOFF]
Lloh118:
	adrp	x8, l_.str.26@PAGE
Lloh119:
	add	x8, x8, l_.str.26@PAGEOFF
	b	LBB3_121
LBB3_119:
	mov	w1, #1                          ; =0x1
	b	LBB3_111
LBB3_120:
Lloh120:
	adrp	x8, lCPI3_9@PAGE
Lloh121:
	ldr	q0, [x8, lCPI3_9@PAGEOFF]
Lloh122:
	adrp	x8, l_.str.33@PAGE
Lloh123:
	add	x8, x8, l_.str.33@PAGEOFF
LBB3_121:
	stur	q0, [x20, #8]
	ldp	q0, q1, [x8, #64]
	stur	q0, [x20, #88]
	stur	q1, [x20, #104]
	ldp	q0, q1, [x8, #96]
	stur	q0, [x20, #120]
	stur	q1, [x20, #136]
	ldp	q0, q1, [x8]
	stur	q0, [x20, #24]
	stur	q1, [x20, #40]
	ldp	q0, q1, [x8, #32]
	stur	q0, [x20, #56]
	str	x25, [x20]
LBB3_122:
	stur	q1, [x20, #72]
	ldr	x9, [sp, #8]                    ; 8-byte Folded Reload
	tbz	x9, #63, LBB3_108
	b	LBB3_109
LBB3_123:
Lloh124:
	adrp	x8, lCPI3_4@PAGE
Lloh125:
	ldr	q0, [x8, lCPI3_4@PAGEOFF]
Lloh126:
	adrp	x8, l_.str.27@PAGE
Lloh127:
	add	x8, x8, l_.str.27@PAGEOFF
	b	LBB3_115
LBB3_124:
Lloh128:
	adrp	x9, lCPI3_6@PAGE
Lloh129:
	ldr	q0, [x9, lCPI3_6@PAGEOFF]
Lloh130:
	adrp	x9, l_.str.29@PAGE
Lloh131:
	add	x9, x9, l_.str.29@PAGEOFF
	stur	q0, [x20, #8]
	ldp	q0, q1, [x9, #64]
	stur	q0, [x20, #88]
	stur	q1, [x20, #104]
	ldp	q0, q1, [x9, #96]
	stur	q0, [x20, #120]
	stur	q1, [x20, #136]
	ldp	q0, q1, [x9]
	stur	q0, [x20, #24]
	stur	q1, [x20, #40]
	ldp	q0, q1, [x9, #32]
	stur	q0, [x20, #56]
	b	LBB3_131
LBB3_125:
Lloh132:
	adrp	x8, lCPI3_1@PAGE
Lloh133:
	ldr	q0, [x8, lCPI3_1@PAGEOFF]
Lloh134:
	adrp	x8, l_.str.32@PAGE
Lloh135:
	add	x8, x8, l_.str.32@PAGEOFF
	b	LBB3_121
LBB3_126:
Lloh136:
	adrp	x8, lCPI3_7@PAGE
Lloh137:
	ldr	q0, [x8, lCPI3_7@PAGEOFF]
	stur	q0, [x20, #8]
Lloh138:
	adrp	x8, l_.str.28@PAGE
Lloh139:
	add	x8, x8, l_.str.28@PAGEOFF
	b	LBB3_130
LBB3_127:
Lloh140:
	adrp	x8, lCPI3_6@PAGE
Lloh141:
	ldr	q0, [x8, lCPI3_6@PAGEOFF]
Lloh142:
	adrp	x8, l_.str.29@PAGE
Lloh143:
	add	x8, x8, l_.str.29@PAGEOFF
	stur	q0, [x20, #8]
	ldp	q0, q1, [x8, #64]
	stur	q0, [x20, #88]
	stur	q1, [x20, #104]
	ldp	q0, q1, [x8, #96]
	stur	q0, [x20, #120]
	stur	q1, [x20, #136]
	ldp	q0, q1, [x8]
	stur	q0, [x20, #24]
	stur	q1, [x20, #40]
	ldp	q0, q1, [x8, #32]
	stur	q0, [x20, #56]
	str	x9, [x20]
	b	LBB3_122
LBB3_128:
Lloh144:
	adrp	x8, lCPI3_8@PAGE
Lloh145:
	ldr	q0, [x8, lCPI3_8@PAGEOFF]
Lloh146:
	adrp	x8, l_.str.34@PAGE
Lloh147:
	add	x8, x8, l_.str.34@PAGEOFF
	b	LBB3_121
LBB3_129:
Lloh148:
	adrp	x8, lCPI3_6@PAGE
Lloh149:
	ldr	q0, [x8, lCPI3_6@PAGEOFF]
	stur	q0, [x20, #8]
Lloh150:
	adrp	x8, l_.str.30@PAGE
Lloh151:
	add	x8, x8, l_.str.30@PAGEOFF
LBB3_130:
	ldp	q0, q1, [x8, #64]
	stur	q0, [x20, #88]
	stur	q1, [x20, #104]
	ldp	q0, q1, [x8, #96]
	stur	q0, [x20, #120]
	stur	q1, [x20, #136]
	ldp	q0, q1, [x8]
	stur	q0, [x20, #24]
	stur	q1, [x20, #40]
	ldp	q0, q1, [x8, #32]
	stur	q0, [x20, #56]
	ldr	x8, [sp, #40]
LBB3_131:
	str	x8, [x20]
	b	LBB3_122
LBB3_132:
Lloh152:
	adrp	x8, lCPI3_5@PAGE
Lloh153:
	ldr	q0, [x8, lCPI3_5@PAGEOFF]
Lloh154:
	adrp	x8, l_.str.31@PAGE
Lloh155:
	add	x8, x8, l_.str.31@PAGEOFF
	b	LBB3_121
	.loh AdrpAdd	Lloh94, Lloh95
	.loh AdrpAdrp	Lloh92, Lloh94
	.loh AdrpLdr	Lloh92, Lloh93
	.loh AdrpAdd	Lloh98, Lloh99
	.loh AdrpAdrp	Lloh96, Lloh98
	.loh AdrpLdr	Lloh96, Lloh97
	.loh AdrpAdd	Lloh102, Lloh103
	.loh AdrpAdrp	Lloh100, Lloh102
	.loh AdrpLdr	Lloh100, Lloh101
	.loh AdrpAdd	Lloh106, Lloh107
	.loh AdrpAdrp	Lloh104, Lloh106
	.loh AdrpLdr	Lloh104, Lloh105
	.loh AdrpAdd	Lloh110, Lloh111
	.loh AdrpAdrp	Lloh108, Lloh110
	.loh AdrpLdr	Lloh108, Lloh109
	.loh AdrpAdd	Lloh114, Lloh115
	.loh AdrpAdrp	Lloh112, Lloh114
	.loh AdrpLdr	Lloh112, Lloh113
	.loh AdrpAdd	Lloh118, Lloh119
	.loh AdrpAdrp	Lloh116, Lloh118
	.loh AdrpLdr	Lloh116, Lloh117
	.loh AdrpAdd	Lloh122, Lloh123
	.loh AdrpAdrp	Lloh120, Lloh122
	.loh AdrpLdr	Lloh120, Lloh121
	.loh AdrpAdd	Lloh126, Lloh127
	.loh AdrpAdrp	Lloh124, Lloh126
	.loh AdrpLdr	Lloh124, Lloh125
	.loh AdrpAdd	Lloh130, Lloh131
	.loh AdrpAdrp	Lloh128, Lloh130
	.loh AdrpLdr	Lloh128, Lloh129
	.loh AdrpAdd	Lloh134, Lloh135
	.loh AdrpAdrp	Lloh132, Lloh134
	.loh AdrpLdr	Lloh132, Lloh133
	.loh AdrpAdd	Lloh138, Lloh139
	.loh AdrpAdrp	Lloh136, Lloh138
	.loh AdrpLdr	Lloh136, Lloh137
	.loh AdrpAdd	Lloh142, Lloh143
	.loh AdrpAdrp	Lloh140, Lloh142
	.loh AdrpLdr	Lloh140, Lloh141
	.loh AdrpAdd	Lloh146, Lloh147
	.loh AdrpAdrp	Lloh144, Lloh146
	.loh AdrpLdr	Lloh144, Lloh145
	.loh AdrpAdd	Lloh150, Lloh151
	.loh AdrpAdrp	Lloh148, Lloh150
	.loh AdrpLdr	Lloh148, Lloh149
	.loh AdrpAdd	Lloh154, Lloh155
	.loh AdrpAdrp	Lloh152, Lloh154
	.loh AdrpLdr	Lloh152, Lloh153
	.cfi_endproc
                                        ; -- End function
	.p2align	2                               ; -- Begin function f_niftyModule2_s_jsonLiteral
_f_niftyModule2_s_jsonLiteral:          ; @f_niftyModule2_s_jsonLiteral
	.cfi_startproc
; %bb.0:
	sub	sp, sp, #16
	.cfi_def_cfa_offset 16
	str	x3, [sp, #8]
	tbnz	x1, #63, LBB4_2
; %bb.1:
	ldr	x8, [x0]
	subs	x9, x8, x1
	ccmp	x2, x9, #0, ge
	b.le	LBB4_3
LBB4_2:
	mov	w0, #0                          ; =0x0
	add	sp, sp, #16
	ret
LBB4_3:
	cmp	x2, #1
	b.lt	LBB4_8
; %bb.4:
	mov	x9, sp
	add	x9, x9, #8
LBB4_5:                                 ; =>This Inner Loop Header: Depth=1
	cmp	x8, x1
	b.eq	LBB4_2
; %bb.6:                                ;   in Loop: Header=BB4_5 Depth=1
	ldr	x10, [x0, #16]
	ldrb	w10, [x10, x1]
	ldrb	w11, [x9], #1
	cmp	w10, w11
	b.ne	LBB4_2
; %bb.7:                                ;   in Loop: Header=BB4_5 Depth=1
	add	x1, x1, #1
	subs	x2, x2, #1
	b.ne	LBB4_5
LBB4_8:
	mov	w0, #1                          ; =0x1
	add	sp, sp, #16
	ret
	.cfi_endproc
                                        ; -- End function
	.p2align	2                               ; -- Begin function NS_ds_addByte
_NS_ds_addByte:                         ; @NS_ds_addByte
	.cfi_startproc
; %bb.0:
	ldr	x8, [x0]
	mov	x9, #9223372036854775807        ; =0x7fffffffffffffff
	cmp	x8, x9
	b.eq	LBB5_2
; %bb.1:
	cmn	x8, #1
	b.ge	LBB5_3
LBB5_2:
	mov	w0, #0                          ; =0x0
	ret
LBB5_3:
	stp	x22, x21, [sp, #-48]!           ; 16-byte Folded Spill
	stp	x20, x19, [sp, #16]             ; 16-byte Folded Spill
	stp	x29, x30, [sp, #32]             ; 16-byte Folded Spill
	add	x29, sp, #32
	.cfi_def_cfa w29, 16
	.cfi_offset w30, -8
	.cfi_offset w29, -16
	.cfi_offset w19, -24
	.cfi_offset w20, -32
	.cfi_offset w21, -40
	.cfi_offset w22, -48
	ldr	x9, [x0, #8]
	cmp	x8, x9
	b.ge	LBB5_5
; %bb.4:
	ldr	x19, [x0, #16]
	b	LBB5_12
LBB5_5:
	mov	w10, #8                         ; =0x8
	cmp	x9, #0
	csel	x20, x9, x10, gt
	cmp	x20, x8
	b.gt	LBB5_10
; %bb.6:
	add	x9, x8, #1
	mov	x10, #4611686018427387903       ; =0x3fffffffffffffff
LBB5_7:                                 ; =>This Inner Loop Header: Depth=1
	cmp	x20, x10
	b.gt	LBB5_9
; %bb.8:                                ;   in Loop: Header=BB5_7 Depth=1
	lsl	x20, x20, #1
	cmp	x20, x8
	b.le	LBB5_7
	b	LBB5_10
LBB5_9:
	mov	x20, x9
LBB5_10:
	mov	x21, x1
	mov	x22, x0
	ldr	x0, [x0, #16]
	add	x1, x20, #24
	bl	_realloc
	cbz	x0, LBB5_13
; %bb.11:
	mov	x19, x0
	ldr	x8, [x22, #8]
	sub	x1, x20, x8
	add	x0, x0, x8
	bl	_bzero
	mov	x0, x22
	stp	x20, x19, [x22, #8]
	ldr	x8, [x22]
	mov	x1, x21
LBB5_12:
	strb	w1, [x19, x8]
	ldr	x8, [x0]
	add	x8, x8, #1
	str	x8, [x0]
	mov	w0, #1                          ; =0x1
LBB5_13:
	ldp	x29, x30, [sp, #32]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #16]             ; 16-byte Folded Reload
	ldp	x22, x21, [sp], #48             ; 16-byte Folded Reload
	ret
	.cfi_endproc
                                        ; -- End function
	.p2align	2                               ; -- Begin function f_niftyModule3_s_jsonStringQuadValue
_f_niftyModule3_s_jsonStringQuadValue:  ; @f_niftyModule3_s_jsonStringQuadValue
	.cfi_startproc
; %bb.0:
	ldr	x8, [x1]
	tbnz	x8, #63, LBB6_24
; %bb.1:
	ldr	x10, [x0]
	cmp	x8, x10
	b.ge	LBB6_24
; %bb.2:
	ldr	x11, [x0, #16]
	ldrb	w12, [x11, x8]
	sub	x9, x12, #48
	cmp	x9, #10
	b.lo	LBB6_7
; %bb.3:
	sub	w9, w12, #65
	cmp	w9, #5
	b.hi	LBB6_5
; %bb.4:
	sub	x9, x12, #55
	b	LBB6_7
LBB6_5:
	sub	x9, x12, #103
	cmp	w12, #87
	ccmn	x9, #6, #0, hs
	b.lo	LBB6_24
; %bb.6:
	sub	x9, x12, #87
LBB6_7:
	add	x12, x8, #1
	cmp	x12, x10
	b.hs	LBB6_24
; %bb.8:
	ldrb	w13, [x11, x12]
	sub	x12, x13, #48
	cmp	x12, #10
	b.lo	LBB6_13
; %bb.9:
	sub	w12, w13, #65
	cmp	w12, #5
	b.hi	LBB6_11
; %bb.10:
	sub	x12, x13, #55
	b	LBB6_13
LBB6_11:
	sub	x12, x13, #103
	cmp	w13, #87
	ccmn	x12, #6, #0, hs
	b.lo	LBB6_24
; %bb.12:
	sub	x12, x13, #87
LBB6_13:
	add	x13, x8, #2
	cmp	x13, x10
	b.hs	LBB6_24
; %bb.14:
	ldrb	w14, [x11, x13]
	sub	x13, x14, #48
	cmp	x13, #10
	b.lo	LBB6_20
; %bb.15:
	sub	w13, w14, #65
	cmp	w13, #5
	b.hi	LBB6_17
; %bb.16:
	sub	x13, x14, #55
	b	LBB6_20
LBB6_17:
	mov	x0, #-1                         ; =0xffffffffffffffff
	cmp	w14, #87
	b.lo	LBB6_25
; %bb.18:
	sub	x13, x14, #103
	cmn	x13, #6
	b.lo	LBB6_25
; %bb.19:
	sub	x13, x14, #87
LBB6_20:
	add	x14, x8, #3
	cmp	x14, x10
	b.hs	LBB6_24
; %bb.21:
	ldrb	w10, [x11, x14]
	sub	x11, x10, #48
	cmp	x11, #10
	b.lo	LBB6_29
; %bb.22:
	sub	w11, w10, #65
	cmp	w11, #5
	b.hi	LBB6_26
; %bb.23:
	sub	x11, x10, #55
	b	LBB6_29
LBB6_24:
	mov	x0, #-1                         ; =0xffffffffffffffff
LBB6_25:
	ret
LBB6_26:
	mov	x0, #-1                         ; =0xffffffffffffffff
	cmp	w10, #87
	b.lo	LBB6_25
; %bb.27:
	sub	x11, x10, #103
	cmn	x11, #6
	b.lo	LBB6_25
; %bb.28:
	sub	x11, x10, #87
LBB6_29:
	lsl	x9, x9, #8
	add	x9, x9, x12, lsl #4
	add	x9, x9, x13
	add	x0, x11, x9, lsl #4
	add	x8, x8, #4
	str	x8, [x1]
	ret
	.cfi_endproc
                                        ; -- End function
	.p2align	2                               ; -- Begin function f_niftyModule3_s_jsonStringEncode
_f_niftyModule3_s_jsonStringEncode:     ; @f_niftyModule3_s_jsonStringEncode
	.cfi_startproc
; %bb.0:
	stp	x22, x21, [sp, #-48]!           ; 16-byte Folded Spill
	stp	x20, x19, [sp, #16]             ; 16-byte Folded Spill
	stp	x29, x30, [sp, #32]             ; 16-byte Folded Spill
	add	x29, sp, #32
	.cfi_def_cfa w29, 16
	.cfi_offset w30, -8
	.cfi_offset w29, -16
	.cfi_offset w19, -24
	.cfi_offset w20, -32
	.cfi_offset w21, -40
	.cfi_offset w22, -48
	cmp	x1, #127
	b.hi	LBB7_5
; %bb.1:
	ldr	x8, [x0]
	mov	x9, #9223372036854775807        ; =0x7fffffffffffffff
	cmp	x8, x9
	b.eq	LBB7_92
; %bb.2:
	cmn	x8, #1
	b.lt	LBB7_92
; %bb.3:
	ldr	x9, [x0, #8]
	cmp	x8, x9
	b.ge	LBB7_19
; %bb.4:
	ldr	x19, [x0, #16]
	b	LBB7_30
LBB7_5:
	cmp	x1, #2047
	b.hi	LBB7_10
; %bb.6:
	ldr	x8, [x0]
	mov	x9, #9223372036854775807        ; =0x7fffffffffffffff
	cmp	x8, x9
	b.eq	LBB7_92
; %bb.7:
	cmn	x8, #1
	b.lt	LBB7_92
; %bb.8:
	ldr	x9, [x0, #8]
	cmp	x8, x9
	b.ge	LBB7_23
; %bb.9:
	ldr	x19, [x0, #16]
	b	LBB7_43
LBB7_10:
	ldr	x8, [x0]
	lsr	x9, x1, #16
	cbnz	x9, LBB7_15
; %bb.11:
	mov	x9, #9223372036854775807        ; =0x7fffffffffffffff
	cmp	x8, x9
	b.eq	LBB7_92
; %bb.12:
	cmn	x8, #1
	b.lt	LBB7_92
; %bb.13:
	ldr	x9, [x0, #8]
	cmp	x8, x9
	b.ge	LBB7_32
; %bb.14:
	ldr	x19, [x0, #16]
	b	LBB7_54
LBB7_15:
	mov	x9, #9223372036854775807        ; =0x7fffffffffffffff
	cmp	x8, x9
	b.eq	LBB7_92
; %bb.16:
	cmn	x8, #1
	b.lt	LBB7_92
; %bb.17:
	ldr	x9, [x0, #8]
	cmp	x8, x9
	b.ge	LBB7_36
; %bb.18:
	ldr	x19, [x0, #16]
	b	LBB7_61
LBB7_19:
	mov	w10, #8                         ; =0x8
	cmp	x9, #0
	csel	x20, x9, x10, gt
	cmp	x20, x8
	b.gt	LBB7_28
; %bb.20:
	add	x9, x8, #1
	mov	x10, #4611686018427387903       ; =0x3fffffffffffffff
LBB7_21:                                ; =>This Inner Loop Header: Depth=1
	cmp	x20, x10
	b.gt	LBB7_27
; %bb.22:                               ;   in Loop: Header=BB7_21 Depth=1
	lsl	x20, x20, #1
	cmp	x20, x8
	b.le	LBB7_21
	b	LBB7_28
LBB7_23:
	mov	w10, #8                         ; =0x8
	cmp	x9, #0
	csel	x20, x9, x10, gt
	cmp	x20, x8
	b.gt	LBB7_41
; %bb.24:
	add	x9, x8, #1
	mov	x10, #4611686018427387903       ; =0x3fffffffffffffff
LBB7_25:                                ; =>This Inner Loop Header: Depth=1
	cmp	x20, x10
	b.gt	LBB7_40
; %bb.26:                               ;   in Loop: Header=BB7_25 Depth=1
	lsl	x20, x20, #1
	cmp	x20, x8
	b.le	LBB7_25
	b	LBB7_41
LBB7_27:
	mov	x20, x9
LBB7_28:
	mov	x21, x1
	mov	x22, x0
	ldr	x0, [x0, #16]
	add	x1, x20, #24
	bl	_realloc
	cbz	x0, LBB7_93
; %bb.29:
	mov	x19, x0
	ldr	x8, [x22, #8]
	sub	x1, x20, x8
	add	x0, x0, x8
	bl	_bzero
	mov	x0, x22
	stp	x20, x19, [x22, #8]
	ldr	x8, [x22]
	mov	x1, x21
LBB7_30:
	strb	w1, [x19, x8]
LBB7_31:
	ldr	x8, [x0]
	add	x8, x8, #1
	str	x8, [x0]
	mov	w0, #1                          ; =0x1
	b	LBB7_93
LBB7_32:
	mov	w10, #8                         ; =0x8
	cmp	x9, #0
	csel	x20, x9, x10, gt
	cmp	x20, x8
	b.gt	LBB7_52
; %bb.33:
	add	x9, x8, #1
	mov	x10, #4611686018427387903       ; =0x3fffffffffffffff
LBB7_34:                                ; =>This Inner Loop Header: Depth=1
	cmp	x20, x10
	b.gt	LBB7_51
; %bb.35:                               ;   in Loop: Header=BB7_34 Depth=1
	lsl	x20, x20, #1
	cmp	x20, x8
	b.le	LBB7_34
	b	LBB7_52
LBB7_36:
	mov	w10, #8                         ; =0x8
	cmp	x9, #0
	csel	x20, x9, x10, gt
	cmp	x20, x8
	b.gt	LBB7_59
; %bb.37:
	add	x9, x8, #1
	mov	x10, #4611686018427387903       ; =0x3fffffffffffffff
LBB7_38:                                ; =>This Inner Loop Header: Depth=1
	cmp	x20, x10
	b.gt	LBB7_58
; %bb.39:                               ;   in Loop: Header=BB7_38 Depth=1
	lsl	x20, x20, #1
	cmp	x20, x8
	b.le	LBB7_38
	b	LBB7_59
LBB7_40:
	mov	x20, x9
LBB7_41:
	mov	x21, x1
	mov	x22, x0
	ldr	x0, [x0, #16]
	add	x1, x20, #24
	bl	_realloc
	cbz	x0, LBB7_93
; %bb.42:
	mov	x19, x0
	ldr	x8, [x22, #8]
	sub	x1, x20, x8
	add	x0, x0, x8
	bl	_bzero
	mov	x0, x22
	stp	x20, x19, [x22, #8]
	ldr	x8, [x22]
	mov	x1, x21
LBB7_43:
	lsr	w9, w1, #6
	orr	w9, w9, #0xffffffc0
	strb	w9, [x19, x8]
	ldr	x9, [x0]
	add	x8, x9, #1
	str	x8, [x0]
	mov	x10, #9223372036854775807       ; =0x7fffffffffffffff
	cmp	x8, x10
	b.eq	LBB7_92
; %bb.44:
	cmn	x9, #2
	b.lt	LBB7_92
; %bb.45:
	ldr	x10, [x0, #8]
	cmp	x8, x10
	b.ge	LBB7_47
LBB7_46:
	ldr	x19, [x0, #16]
	b	LBB7_86
LBB7_47:
	mov	w11, #8                         ; =0x8
	cmp	x10, #0
	csel	x20, x10, x11, gt
	cmp	x20, x8
	b.gt	LBB7_84
; %bb.48:
	add	x9, x9, #2
	mov	x10, #4611686018427387903       ; =0x3fffffffffffffff
LBB7_49:                                ; =>This Inner Loop Header: Depth=1
	cmp	x20, x10
	b.gt	LBB7_83
; %bb.50:                               ;   in Loop: Header=BB7_49 Depth=1
	lsl	x20, x20, #1
	cmp	x20, x8
	b.le	LBB7_49
	b	LBB7_84
LBB7_51:
	mov	x20, x9
LBB7_52:
	mov	x21, x1
	mov	x22, x0
	ldr	x0, [x0, #16]
	add	x1, x20, #24
	bl	_realloc
	cbz	x0, LBB7_93
; %bb.53:
	mov	x19, x0
	ldr	x8, [x22, #8]
	sub	x1, x20, x8
	add	x0, x0, x8
	bl	_bzero
	mov	x0, x22
	stp	x20, x19, [x22, #8]
	ldr	x8, [x22]
	mov	x1, x21
LBB7_54:
	lsr	w9, w1, #12
	orr	w9, w9, #0xffffffe0
	strb	w9, [x19, x8]
	ldr	x9, [x0]
	add	x8, x9, #1
	str	x8, [x0]
	mov	x10, #9223372036854775807       ; =0x7fffffffffffffff
	cmp	x8, x10
	b.eq	LBB7_92
; %bb.55:
	cmn	x9, #2
	b.lt	LBB7_92
; %bb.56:
	ldr	x10, [x0, #8]
	cmp	x8, x10
	b.ge	LBB7_65
; %bb.57:
	ldr	x19, [x0, #16]
	b	LBB7_76
LBB7_58:
	mov	x20, x9
LBB7_59:
	mov	x21, x1
	mov	x22, x0
	ldr	x0, [x0, #16]
	add	x1, x20, #24
	bl	_realloc
	cbz	x0, LBB7_93
; %bb.60:
	mov	x19, x0
	ldr	x8, [x22, #8]
	sub	x1, x20, x8
	add	x0, x0, x8
	bl	_bzero
	mov	x0, x22
	stp	x20, x19, [x22, #8]
	ldr	x8, [x22]
	mov	x1, x21
LBB7_61:
	lsr	w9, w1, #18
	orr	w9, w9, #0xfffffff0
	strb	w9, [x19, x8]
	ldr	x9, [x0]
	add	x8, x9, #1
	str	x8, [x0]
	mov	x10, #9223372036854775807       ; =0x7fffffffffffffff
	cmp	x8, x10
	b.eq	LBB7_92
; %bb.62:
	cmn	x9, #2
	b.lt	LBB7_92
; %bb.63:
	ldr	x10, [x0, #8]
	cmp	x8, x10
	b.ge	LBB7_69
; %bb.64:
	ldr	x19, [x0, #16]
	b	LBB7_90
LBB7_65:
	mov	w11, #8                         ; =0x8
	cmp	x10, #0
	csel	x20, x10, x11, gt
	cmp	x20, x8
	b.gt	LBB7_74
; %bb.66:
	add	x9, x9, #2
	mov	x10, #4611686018427387903       ; =0x3fffffffffffffff
LBB7_67:                                ; =>This Inner Loop Header: Depth=1
	cmp	x20, x10
	b.gt	LBB7_73
; %bb.68:                               ;   in Loop: Header=BB7_67 Depth=1
	lsl	x20, x20, #1
	cmp	x20, x8
	b.le	LBB7_67
	b	LBB7_74
LBB7_69:
	mov	w11, #8                         ; =0x8
	cmp	x10, #0
	csel	x20, x10, x11, gt
	cmp	x20, x8
	b.gt	LBB7_88
; %bb.70:
	add	x9, x9, #2
	mov	x10, #4611686018427387903       ; =0x3fffffffffffffff
LBB7_71:                                ; =>This Inner Loop Header: Depth=1
	cmp	x20, x10
	b.gt	LBB7_87
; %bb.72:                               ;   in Loop: Header=BB7_71 Depth=1
	lsl	x20, x20, #1
	cmp	x20, x8
	b.le	LBB7_71
	b	LBB7_88
LBB7_73:
	mov	x20, x9
LBB7_74:
	mov	x21, x1
	mov	x22, x0
	ldr	x0, [x0, #16]
	add	x1, x20, #24
	bl	_realloc
	cbz	x0, LBB7_93
; %bb.75:
	mov	x19, x0
	ldr	x8, [x22, #8]
	sub	x1, x20, x8
	add	x0, x0, x8
	bl	_bzero
	mov	x0, x22
	stp	x20, x19, [x22, #8]
	ldr	x8, [x22]
	mov	x1, x21
LBB7_76:
	mov	w9, #-128                       ; =0xffffff80
	bfxil	w9, w1, #6, #6
	strb	w9, [x19, x8]
	ldr	x9, [x0]
	add	x8, x9, #1
	str	x8, [x0]
	mov	x10, #9223372036854775807       ; =0x7fffffffffffffff
	cmp	x8, x10
	b.eq	LBB7_92
; %bb.77:
	cmn	x9, #2
	b.lt	LBB7_92
; %bb.78:
	ldr	x10, [x0, #8]
	cmp	x8, x10
	b.lt	LBB7_46
; %bb.79:
	mov	w11, #8                         ; =0x8
	cmp	x10, #0
	csel	x20, x10, x11, gt
	cmp	x20, x8
	b.gt	LBB7_84
; %bb.80:
	add	x9, x9, #2
	mov	x10, #4611686018427387903       ; =0x3fffffffffffffff
LBB7_81:                                ; =>This Inner Loop Header: Depth=1
	cmp	x20, x10
	b.gt	LBB7_83
; %bb.82:                               ;   in Loop: Header=BB7_81 Depth=1
	lsl	x20, x20, #1
	cmp	x20, x8
	b.le	LBB7_81
	b	LBB7_84
LBB7_83:
	mov	x20, x9
LBB7_84:
	mov	x21, x1
	mov	x22, x0
	ldr	x0, [x0, #16]
	add	x1, x20, #24
	bl	_realloc
	cbz	x0, LBB7_93
; %bb.85:
	mov	x19, x0
	ldr	x8, [x22, #8]
	sub	x1, x20, x8
	add	x0, x0, x8
	bl	_bzero
	mov	x0, x22
	stp	x20, x19, [x22, #8]
	ldr	x8, [x22]
	mov	x1, x21
LBB7_86:
	mov	w9, #-128                       ; =0xffffff80
	bfxil	w9, w1, #0, #6
	strb	w9, [x19, x8]
	b	LBB7_31
LBB7_87:
	mov	x20, x9
LBB7_88:
	mov	x21, x1
	mov	x22, x0
	ldr	x0, [x0, #16]
	add	x1, x20, #24
	bl	_realloc
	cbz	x0, LBB7_93
; %bb.89:
	mov	x19, x0
	ldr	x8, [x22, #8]
	sub	x1, x20, x8
	add	x0, x0, x8
	bl	_bzero
	mov	x0, x22
	stp	x20, x19, [x22, #8]
	ldr	x8, [x22]
	mov	x1, x21
LBB7_90:
	mov	w9, #-128                       ; =0xffffff80
	bfxil	w9, w1, #12, #6
	strb	w9, [x19, x8]
	ldr	x9, [x0]
	add	x8, x9, #1
	str	x8, [x0]
	mov	x10, #9223372036854775807       ; =0x7fffffffffffffff
	cmp	x8, x10
	b.eq	LBB7_92
; %bb.91:
	cmn	x9, #2
	b.ge	LBB7_94
LBB7_92:
	mov	w0, #0                          ; =0x0
LBB7_93:
	ldp	x29, x30, [sp, #32]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #16]             ; 16-byte Folded Reload
	ldp	x22, x21, [sp], #48             ; 16-byte Folded Reload
	ret
LBB7_94:
	ldr	x10, [x0, #8]
	cmp	x8, x10
	b.ge	LBB7_96
; %bb.95:
	ldr	x19, [x0, #16]
	b	LBB7_103
LBB7_96:
	mov	w11, #8                         ; =0x8
	cmp	x10, #0
	csel	x20, x10, x11, gt
	cmp	x20, x8
	b.gt	LBB7_101
; %bb.97:
	add	x9, x9, #2
	mov	x10, #4611686018427387903       ; =0x3fffffffffffffff
LBB7_98:                                ; =>This Inner Loop Header: Depth=1
	cmp	x20, x10
	b.gt	LBB7_100
; %bb.99:                               ;   in Loop: Header=BB7_98 Depth=1
	lsl	x20, x20, #1
	cmp	x20, x8
	b.le	LBB7_98
	b	LBB7_101
LBB7_100:
	mov	x20, x9
LBB7_101:
	mov	x21, x1
	mov	x22, x0
	ldr	x0, [x0, #16]
	add	x1, x20, #24
	bl	_realloc
	cbz	x0, LBB7_93
; %bb.102:
	mov	x19, x0
	ldr	x8, [x22, #8]
	sub	x1, x20, x8
	add	x0, x0, x8
	bl	_bzero
	mov	x0, x22
	stp	x20, x19, [x22, #8]
	ldr	x8, [x22]
	mov	x1, x21
LBB7_103:
	mov	w9, #-128                       ; =0xffffff80
	bfxil	w9, w1, #6, #6
	strb	w9, [x19, x8]
	ldr	x8, [x0]
	add	x8, x8, #1
	str	x8, [x0]
	mov	w8, #128                        ; =0x80
	bfxil	x8, x1, #0, #6
	mov	x1, x8
	ldp	x29, x30, [sp, #32]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #16]             ; 16-byte Folded Reload
	ldp	x22, x21, [sp], #48             ; 16-byte Folded Reload
	b	_NS_ds_addByte
	.cfi_endproc
                                        ; -- End function
	.p2align	2                               ; -- Begin function f_niftyModule4_s_jsonNumberDelimiter
_f_niftyModule4_s_jsonNumberDelimiter:  ; @f_niftyModule4_s_jsonNumberDelimiter
	.cfi_startproc
; %bb.0:
	mov	x8, x0
	and	w9, w8, #0xff
	mov	w0, #1                          ; =0x1
	cmp	w9, #44
	b.hi	LBB8_3
; %bb.1:
	mov	w9, #1                          ; =0x1
	lsl	x9, x9, x8
	mov	x10, #9728                      ; =0x2600
	movk	x10, #4097, lsl #32
	tst	x9, x10
	b.eq	LBB8_3
; %bb.2:
	ret
LBB8_3:
	cmp	w8, #125
	csel	w9, w0, wzr, eq
	cmp	w8, #93
	csel	w0, w0, w9, eq
	ret
	.cfi_endproc
                                        ; -- End function
	.p2align	2                               ; -- Begin function f_documentDigestTextBody
_f_documentDigestTextBody:              ; @f_documentDigestTextBody
	.cfi_startproc
; %bb.0:
	orr	x8, x2, x1
	tbnz	x8, #63, LBB9_5
; %bb.1:
	ldr	x10, [x0]
	cmp	x2, x10
	b.gt	LBB9_5
; %bb.2:
	subs	x12, x2, x1
	b.mi	LBB9_5
; %bb.3:
	cmp	x2, x1
	b.ne	LBB9_6
LBB9_4:
	add	x8, x3, x3, lsl #8
	b	LBB9_28
LBB9_5:
	mov	x0, #-1                         ; =0xffffffffffffffff
	ret
LBB9_6:
	mov	w9, #769                        ; =0x301
	movk	w9, #259, lsl #16
	mov	w8, #513                        ; =0x201
	movk	w8, #1, lsl #16
	cmp	x12, #5
	b.hs	LBB9_20
LBB9_7:
	sub	x11, x2, x1
	mov	x12, #9223372036854775804       ; =0x7ffffffffffffffc
	cmp	x1, x12
	b.gt	LBB9_14
; %bb.8:
	cmp	x11, #4
	b.ne	LBB9_14
; %bb.9:
	cmp	x1, x10
	b.ge	LBB9_4
; %bb.10:
	add	x11, x1, #1
	cmp	x11, x10
	b.ge	LBB9_4
; %bb.11:
	add	x12, x1, #2
	cmp	x12, x10
	b.ge	LBB9_4
; %bb.12:
	add	x13, x1, #3
	cmp	x13, x10
	b.ge	LBB9_4
; %bb.13:
	mov	w10, #23642                     ; =0x5c5a
	movk	w10, #2363, lsl #16
	mul	x10, x3, x10
	ldr	x14, [x0, #16]
	ldrb	w15, [x14, x1]
	mov	w16, #56293                     ; =0xdbe5
	movk	w16, #5530, lsl #16
	umaddl	x10, w15, w16, x10
	ldrb	w11, [x14, x11]
	umaddl	x9, w11, w9, x10
	ldrb	w10, [x14, x12]
	umaddl	x8, w10, w8, x9
	ldrb	w9, [x14, x13]
	b	LBB9_27
LBB9_14:
	mov	x12, #-3                        ; =0xfffffffffffffffd
	movk	x12, #32767, lsl #48
	cmp	x1, x12
	b.gt	LBB9_24
; %bb.15:
	cmp	x11, #3
	b.ne	LBB9_24
; %bb.16:
	cmp	x1, x10
	b.ge	LBB9_4
; %bb.17:
	add	x11, x1, #1
	cmp	x11, x10
	b.ge	LBB9_4
; %bb.18:
	add	x12, x1, #2
	cmp	x12, x10
	b.ge	LBB9_4
; %bb.19:
	mov	w10, #56293                     ; =0xdbe5
	movk	w10, #5530, lsl #16
	mul	x10, x3, x10
	ldr	x13, [x0, #16]
	ldrb	w14, [x13, x1]
	umaddl	x9, w14, w9, x10
	ldrb	w10, [x13, x11]
	umaddl	x8, w10, w8, x9
	ldrb	w9, [x13, x12]
	b	LBB9_27
LBB9_20:
	mov	w11, #56293                     ; =0xdbe5
	movk	w11, #5530, lsl #16
	sub	x12, x12, #1
	lsr	x12, x12, #2
	sub	x13, x2, #4
	mov	x14, #-5                        ; =0xfffffffffffffffb
	movk	x14, #32767, lsl #48
	cmp	x13, x14
	csel	x13, x13, x14, lt
	mov	x14, #36837                     ; =0x8fe5
	movk	x14, #4770, lsl #16
	movk	x14, #24369, lsl #32
	movk	x14, #35184, lsl #48
	mov	w15, #51719                     ; =0xca07
	movk	w15, #15258, lsl #16
	b	LBB9_22
LBB9_21:                                ;   in Loop: Header=BB9_22 Depth=1
	subs	x12, x12, #1
	b.eq	LBB9_7
LBB9_22:                                ; =>This Inner Loop Header: Depth=1
	cmp	x1, x13
	b.gt	LBB9_21
; %bb.23:                               ;   in Loop: Header=BB9_22 Depth=1
	mul	x16, x3, x11
	ldr	x17, [x0, #16]
	add	x17, x17, x1
	ldrb	w3, [x17]
	umaddl	x16, w3, w9, x16
	ldrb	w3, [x17, #1]
	umaddl	x16, w3, w8, x16
	ldrb	w3, [x17, #2]
	orr	x3, x3, x3, lsl #8
	ldrb	w17, [x17, #3]
	add	x17, x3, x17
	add	x16, x16, x17
	smulh	x17, x16, x14
	add	x17, x17, x16
	asr	x3, x17, #29
	add	x17, x3, x17, lsr #63
	msub	x3, x17, x15, x16
	add	x1, x1, #4
	b	LBB9_21
LBB9_24:
	mov	x10, #9223372036854775807       ; =0x7fffffffffffffff
	cmp	x1, x10
	b.eq	LBB9_29
; %bb.25:
	cmp	x11, #2
	b.ne	LBB9_29
; %bb.26:
	mul	x9, x3, x9
	ldr	x10, [x0, #16]
	add	x10, x10, x1
	ldrb	w11, [x10]
	umaddl	x8, w11, w8, x9
	ldrb	w9, [x10, #1]
LBB9_27:
	orr	x9, x9, x9, lsl #8
	add	x8, x8, x9
LBB9_28:
	mov	x9, #36837                      ; =0x8fe5
	movk	x9, #4770, lsl #16
	movk	x9, #24369, lsl #32
	movk	x9, #35184, lsl #48
	smulh	x9, x8, x9
	add	x9, x9, x8
	asr	x10, x9, #29
	add	x9, x10, x9, lsr #63
	mov	w10, #51719                     ; =0xca07
	movk	w10, #15258, lsl #16
	msub	x0, x9, x10, x8
	ret
LBB9_29:
	cmp	x11, #1
	b.ne	LBB9_4
; %bb.30:
	ldr	x9, [x0, #16]
	ldrb	w9, [x9, x1]
	orr	x9, x9, x9, lsl #8
	madd	x8, x3, x8, x9
	b	LBB9_28
	.cfi_endproc
                                        ; -- End function
	.section	__TEXT,__cstring,cstring_literals
l_.str:                                 ; @.str
	.asciz	"Null input"

l_.str.1:                               ; @.str.1
	.asciz	"Input length exceeds int64"

.tbss _jsonDocumentParse.message$tlv$init, 129 ; @jsonDocumentParse.message

	.section	__DATA,__thread_vars,thread_local_variables
_jsonDocumentParse.message:
	.quad	__tlv_bootstrap
	.quad	0
	.quad	_jsonDocumentParse.message$tlv$init

	.section	__TEXT,__const
	.p2align	3, 0x0                          ; @.str.4
l_.str.4:
	.asciz	"Invalid JSON input\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

	.p2align	3, 0x0                          ; @.str.5
l_.str.5:
	.asciz	"Cannot retain JSON input\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

	.p2align	3, 0x0                          ; @.str.6
l_.str.6:
	.asciz	"JSON offset overflow\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

	.p2align	3, 0x0                          ; @.str.8
l_.str.8:
	.asciz	"Invalid JSON node\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

	.p2align	3, 0x0                          ; @.str.9
l_.str.9:
	.asciz	"Expected comma or container end\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

	.p2align	3, 0x0                          ; @.str.10
l_.str.10:
	.asciz	"Expected object key\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

	.p2align	3, 0x0                          ; @.str.11
l_.str.11:
	.asciz	"Expected colon\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

	.p2align	3, 0x0                          ; @.str.12
l_.str.12:
	.asciz	"Trailing JSON content\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

	.p2align	3, 0x0                          ; @.str.13
l_.str.13:
	.asciz	"JSON nesting depth exceeded\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

	.p2align	3, 0x0                          ; @.str.17
l_.str.17:
	.asciz	"Expected JSON value\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

	.p2align	3, 0x0                          ; @.str.18
l_.str.18:
	.asciz	"Too many JSON nodes\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

	.p2align	3, 0x0                          ; @.str.19
l_.str.19:
	.asciz	"Cannot grow JSON nodes\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

	.p2align	3, 0x0                          ; @.str.20
l_.str.20:
	.asciz	"Cannot grow JSON stack\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

	.p2align	3, 0x0                          ; @.str.21
l_.str.21:
	.asciz	"Incomplete JSON input\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

	.p2align	3, 0x0                          ; @.str.22
l_.str.22:
	.asciz	"Expected string\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

	.p2align	3, 0x0                          ; @.str.23
l_.str.23:
	.asciz	"Expected string quote\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

	.p2align	3, 0x0                          ; @.str.24
l_.str.24:
	.asciz	"Unterminated string\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

	.p2align	3, 0x0                          ; @.str.25
l_.str.25:
	.asciz	"String allocation failed\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

	.p2align	3, 0x0                          ; @.str.26
l_.str.26:
	.asciz	"Invalid UTF-8 continuation\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

	.p2align	3, 0x0                          ; @.str.27
l_.str.27:
	.asciz	"Incomplete escape\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

	.p2align	3, 0x0                          ; @.str.28
l_.str.28:
	.asciz	"Expected four hex digits\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

	.p2align	3, 0x0                          ; @.str.29
l_.str.29:
	.asciz	"Missing low surrogate\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

	.p2align	3, 0x0                          ; @.str.30
l_.str.30:
	.asciz	"Invalid low surrogate\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

	.p2align	3, 0x0                          ; @.str.31
l_.str.31:
	.asciz	"Unpaired low surrogate\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

	.p2align	3, 0x0                          ; @.str.32
l_.str.32:
	.asciz	"Unknown string escape\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

	.p2align	3, 0x0                          ; @.str.33
l_.str.33:
	.asciz	"Unescaped control byte\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

	.p2align	3, 0x0                          ; @.str.34
l_.str.34:
	.asciz	"Invalid UTF-8 leading byte\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

	.p2align	3, 0x0                          ; @.str.36
l_.str.36:
	.asciz	"Incomplete JSON number\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

	.p2align	3, 0x0                          ; @.str.37
l_.str.37:
	.asciz	"Leading zero in JSON number\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

	.p2align	3, 0x0                          ; @.str.38
l_.str.38:
	.asciz	"Expected a digit in JSON number\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

	.p2align	3, 0x0                          ; @.str.39
l_.str.39:
	.asciz	"Expected a fractional digit\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

	.p2align	3, 0x0                          ; @.str.40
l_.str.40:
	.asciz	"Expected an exponent digit\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

	.p2align	3, 0x0                          ; @.str.41
l_.str.41:
	.asciz	"Invalid character in JSON number\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000"

.subsections_via_symbols
