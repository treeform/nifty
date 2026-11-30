// Hand-tuned JSON document core derived from json_document_clang.s.
// Bounded ASCII appends and four-byte checksum reduction preserve semantics.
// See json_document_manifest.json and ../JSON_DOCUMENT_HAND_ASM.md.
	.build_version macos, 11, 0
	.section	__TEXT,__text,regular,pure_instructions
	.globl	_jsonDrop                       ; -- Begin function jsonDrop
	.p2align	2
_jsonDrop:                              ; @jsonDrop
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
	mov	x19, x0
	ldr	w8, [x0]
	sub	w9, w8, #2
	cmp	w9, #2
	b.lo	LBB0_6
; %bb.1:
	cmp	w8, #4
	b.eq	LBB0_7
; %bb.2:
	cmp	w8, #5
	b.ne	LBB0_11
; %bb.3:
	add	x20, x19, #8
	ldr	x8, [x19, #16]
	cbz	x8, LBB0_10
; %bb.4:
	mov	x21, #0                         ; =0x0
	mov	x22, #0                         ; =0x0
LBB0_5:                                 ; =>This Inner Loop Header: Depth=1
	ldr	x8, [x19, #8]
	ldr	x0, [x8, x21]
	bl	_free
	ldr	x8, [x19, #8]
	add	x8, x8, x21
	add	x0, x8, #16
	bl	_jsonDrop
	add	x22, x22, #1
	ldr	x8, [x19, #16]
	add	x21, x21, #48
	cmp	x22, x8
	b.lo	LBB0_5
	b	LBB0_10
LBB0_6:
	add	x20, x19, #8
	b	LBB0_10
LBB0_7:
	add	x20, x19, #8
	ldr	x8, [x19, #16]
	cbz	x8, LBB0_10
; %bb.8:
	mov	x21, #0                         ; =0x0
	mov	x22, #0                         ; =0x0
LBB0_9:                                 ; =>This Inner Loop Header: Depth=1
	ldr	x8, [x19, #8]
	add	x0, x8, x21
	bl	_jsonDrop
	add	x22, x22, #1
	ldr	x8, [x19, #16]
	add	x21, x21, #32
	cmp	x22, x8
	b.lo	LBB0_9
LBB0_10:
	ldr	x0, [x20]
	bl	_free
LBB0_11:
	movi.2d	v0, #0000000000000000
	stp	q0, q0, [x19]
	ldp	x29, x30, [sp, #32]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #16]             ; 16-byte Folded Reload
	ldp	x22, x21, [sp], #48             ; 16-byte Folded Reload
	ret
	.cfi_endproc
                                        ; -- End function
	.globl	_jsonParse                      ; -- Begin function jsonParse
	.p2align	2
_jsonParse:                             ; @jsonParse
	.cfi_startproc
; %bb.0:
	sub	sp, sp, #80
	stp	x22, x21, [sp, #32]             ; 16-byte Folded Spill
	stp	x20, x19, [sp, #48]             ; 16-byte Folded Spill
	stp	x29, x30, [sp, #64]             ; 16-byte Folded Spill
	add	x29, sp, #64
	.cfi_def_cfa w29, 16
	.cfi_offset w30, -8
	.cfi_offset w29, -16
	.cfi_offset w19, -24
	.cfi_offset w20, -32
	.cfi_offset w21, -40
	.cfi_offset w22, -48
	mov	x21, x3
	mov	x19, x2
	mov	x20, x1
	mov	x22, x0
	mov	x0, x2
	bl	_jsonDrop
	cbz	x21, LBB1_2
; %bb.1:
	stp	xzr, xzr, [x21]
LBB1_2:
	stp	x22, x20, [sp]
	stp	xzr, x21, [sp, #16]
	cbnz	x22, LBB1_7
; %bb.3:
	cbz	x20, LBB1_7
; %bb.4:
	cbz	x21, LBB1_19
; %bb.5:
	ldr	x8, [x21, #8]
	cbnz	x8, LBB1_19
; %bb.6:
	mov	w0, #0                          ; =0x0
Lloh0:
	adrp	x8, l_.str@PAGE
Lloh1:
	add	x8, x8, l_.str@PAGEOFF
	stp	xzr, x8, [x21]
	b	LBB1_20
LBB1_7:
	mov	x0, sp
	mov	x1, x19
	mov	w2, #0                          ; =0x0
	bl	_jsonValue
	cbz	w0, LBB1_18
; %bb.8:
	ldp	x9, x8, [sp, #8]
	cmp	x8, x9
	b.hs	LBB1_13
; %bb.9:
	ldr	x10, [sp]
	mov	w11, #1                         ; =0x1
	mov	x12, #9728                      ; =0x2600
	movk	x12, #1, lsl #32
LBB1_10:                                ; =>This Inner Loop Header: Depth=1
	ldrb	w13, [x10, x8]
	cmp	w13, #32
	lsl	x13, x11, x13
	and	x13, x13, x12
	ccmp	x13, #0, #4, ls
	b.eq	LBB1_13
; %bb.11:                               ;   in Loop: Header=BB1_10 Depth=1
	add	x8, x8, #1
	str	x8, [sp, #16]
	cmp	x9, x8
	b.ne	LBB1_10
; %bb.12:
	mov	x8, x9
LBB1_13:
	cmp	x8, x20
	b.ne	LBB1_15
; %bb.14:
	mov	w0, #1                          ; =0x1
	b	LBB1_20
LBB1_15:
	ldr	x9, [sp, #24]
	cbz	x9, LBB1_18
; %bb.16:
	ldr	x10, [x9, #8]
	cbnz	x10, LBB1_18
; %bb.17:
	str	x8, [x9]
	ldr	x8, [sp, #24]
Lloh2:
	adrp	x9, l_.str.1@PAGE
Lloh3:
	add	x9, x9, l_.str.1@PAGEOFF
	str	x9, [x8, #8]
LBB1_18:
	mov	x0, x19
	bl	_jsonDrop
LBB1_19:
	mov	w0, #0                          ; =0x0
LBB1_20:
	ldp	x29, x30, [sp, #64]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #48]             ; 16-byte Folded Reload
	ldp	x22, x21, [sp, #32]             ; 16-byte Folded Reload
	add	sp, sp, #80
	ret
	.loh AdrpAdd	Lloh0, Lloh1
	.loh AdrpAdd	Lloh2, Lloh3
	.cfi_endproc
                                        ; -- End function
	.p2align	2                               ; -- Begin function jsonValue
_jsonValue:                             ; @jsonValue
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
	ldp	x8, x21, [x0, #8]
	cmp	x21, x8
	b.hs	LBB2_4
; %bb.1:
	ldr	x9, [x0]
	mov	w10, #1                         ; =0x1
	mov	x11, #9728                      ; =0x2600
	movk	x11, #1, lsl #32
LBB2_2:                                 ; =>This Inner Loop Header: Depth=1
	ldrb	w12, [x9, x21]
	cmp	w12, #32
	lsl	x12, x10, x12
	and	x12, x12, x11
	ccmp	x12, #0, #4, ls
	b.eq	LBB2_4
; %bb.3:                                ;   in Loop: Header=BB2_2 Depth=1
	add	x21, x21, #1
	str	x21, [x0, #16]
	cmp	x8, x21
	b.ne	LBB2_2
	b	LBB2_5
LBB2_4:
	subs	x11, x8, x21
	b.ne	LBB2_9
LBB2_5:
	ldr	x9, [x0, #24]
	cbz	x9, LBB2_7
; %bb.6:
	ldr	x10, [x9, #8]
	cbz	x10, LBB2_12
LBB2_7:
	mov	w0, #0                          ; =0x0
LBB2_8:
	ldp	x29, x30, [sp, #128]            ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #112]            ; 16-byte Folded Reload
	ldp	x22, x21, [sp, #96]             ; 16-byte Folded Reload
	ldp	x24, x23, [sp, #80]             ; 16-byte Folded Reload
	ldp	x26, x25, [sp, #64]             ; 16-byte Folded Reload
	ldp	x28, x27, [sp, #48]             ; 16-byte Folded Reload
	add	sp, sp, #144
	ret
LBB2_9:
	ldr	x9, [x0]
	ldrb	w20, [x9, x21]
	cmp	w20, #45
	b.eq	LBB2_13
; %bb.10:
	cmp	w20, #34
	b.ne	LBB2_14
; %bb.11:
	mov	w8, #3                          ; =0x3
	str	w8, [x1], #8
	ldp	x29, x30, [sp, #128]            ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #112]            ; 16-byte Folded Reload
	ldp	x22, x21, [sp, #96]             ; 16-byte Folded Reload
	ldp	x24, x23, [sp, #80]             ; 16-byte Folded Reload
	ldp	x26, x25, [sp, #64]             ; 16-byte Folded Reload
	ldp	x28, x27, [sp, #48]             ; 16-byte Folded Reload
	add	sp, sp, #144
	b	_jsonString
LBB2_12:
	str	x8, [x9]
	ldr	x8, [x0, #24]
	mov	w0, #0                          ; =0x0
Lloh4:
	adrp	x9, l_.str.2@PAGE
Lloh5:
	add	x9, x9, l_.str.2@PAGEOFF
	str	x9, [x8, #8]
	b	LBB2_8
LBB2_13:
	add	x10, x21, #1
	str	x10, [x0, #16]
	b	LBB2_15
LBB2_14:
	sub	w12, w20, #48
	mov	x10, x21
	cmp	w12, #10
	b.hs	LBB2_30
LBB2_15:
	cmp	x10, x8
	b.hs	LBB2_27
; %bb.16:
	ldrb	w11, [x9, x10]
	sub	w12, w11, #48
	cmp	w12, #10
	b.hs	LBB2_27
; %bb.17:
	cmp	w11, #48
	b.ne	LBB2_25
; %bb.18:
	add	x10, x10, #1
	str	x10, [x0, #16]
LBB2_19:
	cmp	x10, x8
	b.hs	LBB2_34
; %bb.20:
	ldrb	w11, [x9, x10]
	cmp	w11, #46
	b.ne	LBB2_34
; %bb.21:
	add	x10, x10, #1
	str	x10, [x0, #16]
	cmp	x10, x8
	b.hs	LBB2_71
; %bb.22:
	ldrb	w11, [x9, x10]
	sub	w11, w11, #48
	cmp	w11, #9
	b.hi	LBB2_71
LBB2_23:                                ; =>This Inner Loop Header: Depth=1
	ldrb	w11, [x9, x10]
	sub	w11, w11, #48
	cmp	w11, #9
	b.hi	LBB2_34
; %bb.24:                               ;   in Loop: Header=BB2_23 Depth=1
	add	x10, x10, #1
	str	x10, [x0, #16]
	cmp	x8, x10
	b.ne	LBB2_23
	b	LBB2_44
LBB2_25:                                ; =>This Inner Loop Header: Depth=1
	ldrb	w11, [x9, x10]
	sub	w11, w11, #48
	cmp	w11, #9
	b.hi	LBB2_19
; %bb.26:                               ;   in Loop: Header=BB2_25 Depth=1
	add	x10, x10, #1
	str	x10, [x0, #16]
	cmp	x8, x10
	b.ne	LBB2_25
	b	LBB2_44
LBB2_27:
	ldr	x8, [x0, #24]
	cbz	x8, LBB2_7
; %bb.28:
	ldr	x9, [x8, #8]
	cbnz	x9, LBB2_7
; %bb.29:
	str	x10, [x8]
	ldr	x8, [x0, #24]
	mov	w0, #0                          ; =0x0
Lloh6:
	adrp	x9, l_.str.28@PAGE
Lloh7:
	add	x9, x9, l_.str.28@PAGEOFF
	str	x9, [x8, #8]
	b	LBB2_8
LBB2_30:
	cmp	w20, #109
	b.le	LBB2_45
; %bb.31:
	cmp	w20, #110
	b.eq	LBB2_52
; %bb.32:
	cmp	w20, #116
	b.eq	LBB2_53
; %bb.33:
	cmp	w20, #123
	b.eq	LBB2_48
	b	LBB2_65
LBB2_34:
	cmp	x10, x8
	b.hs	LBB2_44
; %bb.35:
	ldrb	w11, [x9, x10]
	orr	w11, w11, #0x20
	cmp	w11, #101
	b.ne	LBB2_44
; %bb.36:
	add	x11, x10, #1
	str	x11, [x0, #16]
	cmp	x11, x8
	b.hs	LBB2_40
; %bb.37:
	ldrb	w12, [x9, x11]
	cmp	w12, #45
	b.eq	LBB2_39
; %bb.38:
	cmp	w12, #43
	b.ne	LBB2_40
LBB2_39:
	add	x11, x10, #2
	str	x11, [x0, #16]
LBB2_40:
	cmp	x11, x8
	b.hs	LBB2_68
; %bb.41:
	ldrb	w10, [x9, x11]
	sub	w10, w10, #48
	cmp	w10, #9
	b.hi	LBB2_68
LBB2_42:                                ; =>This Inner Loop Header: Depth=1
	ldrb	w10, [x9, x11]
	sub	w10, w10, #48
	cmp	w10, #9
	b.hi	LBB2_44
; %bb.43:                               ;   in Loop: Header=BB2_42 Depth=1
	add	x11, x11, #1
	str	x11, [x0, #16]
	cmp	x8, x11
	b.ne	LBB2_42
LBB2_44:
	mov	w8, #2                          ; =0x2
	str	w8, [x1], #8
	str	xzr, [sp]
	ldr	x8, [x0]
	ldr	x9, [x0, #16]
	sub	x4, x9, x21
	mov	x2, sp
	add	x3, x8, x21
	bl	_jsonBytes
	b	LBB2_8
LBB2_45:
	cmp	w20, #91
	b.eq	LBB2_48
; %bb.46:
	cmp	w20, #102
	b.ne	LBB2_65
; %bb.47:
	mov	x22, x1
Lloh8:
	adrp	x1, l_.str.10@PAGE
Lloh9:
	add	x1, x1, l_.str.10@PAGEOFF
	mov	w19, #5                         ; =0x5
	b	LBB2_55
LBB2_48:
	cmp	w2, #512
	b.ne	LBB2_60
; %bb.49:
	ldr	x8, [x0, #24]
	cbz	x8, LBB2_7
; %bb.50:
	ldr	x9, [x8, #8]
	cbnz	x9, LBB2_7
; %bb.51:
	str	x21, [x8]
	ldr	x8, [x0, #24]
	mov	w0, #0                          ; =0x0
Lloh10:
	adrp	x9, l_.str.3@PAGE
Lloh11:
	add	x9, x9, l_.str.3@PAGEOFF
	str	x9, [x8, #8]
	b	LBB2_8
LBB2_52:
	mov	x22, x1
Lloh12:
	adrp	x1, l_.str.8@PAGE
Lloh13:
	add	x1, x1, l_.str.8@PAGEOFF
	b	LBB2_54
LBB2_53:
	mov	x22, x1
Lloh14:
	adrp	x1, l_.str.9@PAGE
Lloh15:
	add	x1, x1, l_.str.9@PAGEOFF
LBB2_54:
	mov	w19, #4                         ; =0x4
LBB2_55:
	cmp	x11, x19
	b.lo	LBB2_57
; %bb.56:
	mov	x23, x0
	add	x0, x9, x21
	mov	x2, x19
	bl	_memcmp
	mov	x8, x0
	mov	x0, x23
	cbz	w8, LBB2_128
LBB2_57:
	ldr	x8, [x0, #24]
	cbz	x8, LBB2_7
; %bb.58:
	ldr	x9, [x8, #8]
	cbnz	x9, LBB2_7
; %bb.59:
	str	x21, [x8]
	ldr	x8, [x0, #24]
	mov	w0, #0                          ; =0x0
Lloh16:
	adrp	x9, l_.str.12@PAGE
Lloh17:
	add	x9, x9, l_.str.12@PAGEOFF
	str	x9, [x8, #8]
	b	LBB2_8
LBB2_60:
	cmp	w20, #123
	mov	w8, #4                          ; =0x4
	cinc	w8, w8, eq
	str	w8, [x1]
	ldp	x8, x9, [x0, #8]
	add	x9, x9, #1
	str	x9, [x0, #16]
	cmp	x9, x8
	b.hs	LBB2_74
; %bb.61:
	ldr	x10, [x0]
	mov	w11, #1                         ; =0x1
	mov	x12, #9728                      ; =0x2600
	movk	x12, #1, lsl #32
LBB2_62:                                ; =>This Inner Loop Header: Depth=1
	ldrb	w13, [x10, x9]
	cmp	w13, #32
	lsl	x13, x11, x13
	and	x13, x13, x12
	ccmp	x13, #0, #4, ls
	b.eq	LBB2_74
; %bb.63:                               ;   in Loop: Header=BB2_62 Depth=1
	add	x9, x9, #1
	str	x9, [x0, #16]
	cmp	x8, x9
	b.ne	LBB2_62
; %bb.64:
	mov	w9, #93                         ; =0x5d
	mov	w10, #125                       ; =0x7d
	cmp	w20, #123
	csel	w21, w10, w9, eq
	mov	x9, x8
	b	LBB2_77
LBB2_65:
	ldr	x8, [x0, #24]
	cbz	x8, LBB2_7
; %bb.66:
	ldr	x9, [x8, #8]
	cbnz	x9, LBB2_7
; %bb.67:
	str	x21, [x8]
	ldr	x8, [x0, #24]
	mov	w0, #0                          ; =0x0
Lloh18:
	adrp	x9, l_.str.11@PAGE
Lloh19:
	add	x9, x9, l_.str.11@PAGEOFF
	str	x9, [x8, #8]
	b	LBB2_8
LBB2_68:
	ldr	x8, [x0, #24]
	cbz	x8, LBB2_7
; %bb.69:
	ldr	x9, [x8, #8]
	cbnz	x9, LBB2_7
; %bb.70:
	str	x11, [x8]
	ldr	x8, [x0, #24]
	mov	w0, #0                          ; =0x0
Lloh20:
	adrp	x9, l_.str.30@PAGE
Lloh21:
	add	x9, x9, l_.str.30@PAGEOFF
	str	x9, [x8, #8]
	b	LBB2_8
LBB2_71:
	ldr	x8, [x0, #24]
	cbz	x8, LBB2_7
; %bb.72:
	ldr	x9, [x8, #8]
	cbnz	x9, LBB2_7
; %bb.73:
	str	x10, [x8]
	ldr	x8, [x0, #24]
	mov	w0, #0                          ; =0x0
Lloh22:
	adrp	x9, l_.str.29@PAGE
Lloh23:
	add	x9, x9, l_.str.29@PAGEOFF
	str	x9, [x8, #8]
	b	LBB2_8
LBB2_74:
	mov	w10, #93                        ; =0x5d
	mov	w11, #125                       ; =0x7d
	cmp	w20, #123
	csel	w21, w11, w10, eq
	cmp	x9, x8
	b.hs	LBB2_77
; %bb.75:
	ldr	x10, [x0]
	ldrb	w10, [x10, x9]
	cmp	w10, w21
	b.ne	LBB2_77
; %bb.76:
	add	x8, x9, #1
	str	x8, [x0, #16]
	mov	w0, #1                          ; =0x1
	b	LBB2_8
LBB2_77:
	mov	x19, sp
	mov	w22, #1                         ; =0x1
	movi.2d	v0, #0000000000000000
	mov	x23, #9728                      ; =0x2600
	movk	x23, #1, lsl #32
	mov	w24, #8                         ; =0x8
	mov	w26, #48                        ; =0x30
	mov	x27, x2
LBB2_78:                                ; =>This Loop Header: Depth=1
                                        ;     Child Loop BB2_89 Depth 2
                                        ;     Child Loop BB2_84 Depth 2
                                        ;     Child Loop BB2_98 Depth 2
                                        ;     Child Loop BB2_119 Depth 2
                                        ;     Child Loop BB2_125 Depth 2
	stp	q0, q0, [sp, #16]
	str	q0, [sp]
	cmp	w20, #123
	b.ne	LBB2_86
; %bb.79:                               ;   in Loop: Header=BB2_78 Depth=1
	cmp	x9, x8
	b.eq	LBB2_136
; %bb.80:                               ;   in Loop: Header=BB2_78 Depth=1
	ldr	x8, [x0]
	ldrb	w8, [x8, x9]
	cmp	w8, #34
	b.ne	LBB2_136
; %bb.81:                               ;   in Loop: Header=BB2_78 Depth=1
	mov	x25, x1
	mov	x1, sp
	mov	x28, x0
	bl	_jsonString
	tbz	w0, #0, LBB2_139
; %bb.82:                               ;   in Loop: Header=BB2_78 Depth=1
	mov	x0, x28
	ldp	x10, x8, [x28, #8]
	cmp	x8, x10
	b.hs	LBB2_92
; %bb.83:                               ;   in Loop: Header=BB2_78 Depth=1
	ldr	x11, [x0]
	mov	x9, x27
LBB2_84:                                ;   Parent Loop BB2_78 Depth=1
                                        ; =>  This Inner Loop Header: Depth=2
	ldrb	w12, [x11, x8]
	cmp	w12, #32
	lsl	x12, x22, x12
	and	x12, x12, x23
	ccmp	x12, #0, #4, ls
	b.eq	LBB2_93
; %bb.85:                               ;   in Loop: Header=BB2_84 Depth=2
	add	x8, x8, #1
	str	x8, [x0, #16]
	cmp	x10, x8
	b.ne	LBB2_84
	b	LBB2_133
LBB2_86:                                ;   in Loop: Header=BB2_78 Depth=1
	mov	x28, x1
	add	x1, x19, #16
	add	w2, w2, #1
	mov	x25, x0
	bl	_jsonValue
	tbz	w0, #0, LBB2_158
; %bb.87:                               ;   in Loop: Header=BB2_78 Depth=1
	ldp	x8, x10, [x28, #8]
	add	x9, x10, #1
	ldr	x11, [x28, #24]
	cmp	x9, x11
	b.ls	LBB2_91
; %bb.88:                               ;   in Loop: Header=BB2_78 Depth=1
	cmp	x11, #0
	csel	x26, x24, x11, eq
	cmp	x26, x9
	b.hs	LBB2_102
LBB2_89:                                ;   Parent Loop BB2_78 Depth=1
                                        ; =>  This Inner Loop Header: Depth=2
	tbnz	x26, #63, LBB2_101
; %bb.90:                               ;   in Loop: Header=BB2_89 Depth=2
	lsl	x26, x26, #1
	cmp	x26, x9
	b.lo	LBB2_89
	b	LBB2_102
LBB2_91:                                ;   in Loop: Header=BB2_78 Depth=1
	mov	x1, x28
	mov	x0, x25
	mov	x2, x27
	b	LBB2_108
LBB2_92:                                ;   in Loop: Header=BB2_78 Depth=1
	mov	x9, x27
LBB2_93:                                ;   in Loop: Header=BB2_78 Depth=1
	cmp	x8, x10
	b.eq	LBB2_133
; %bb.94:                               ;   in Loop: Header=BB2_78 Depth=1
	ldr	x10, [x0]
	ldrb	w10, [x10, x8]
	cmp	w10, #58
	b.ne	LBB2_133
; %bb.95:                               ;   in Loop: Header=BB2_78 Depth=1
	add	x8, x8, #1
	str	x8, [x0, #16]
	add	x1, x19, #16
	add	w2, w9, #1
	bl	_jsonValue
	tbz	w0, #0, LBB2_158
; %bb.96:                               ;   in Loop: Header=BB2_78 Depth=1
	ldp	x8, x10, [x25, #8]
	add	x9, x10, #1
	ldr	x11, [x25, #24]
	cmp	x9, x11
	b.ls	LBB2_100
; %bb.97:                               ;   in Loop: Header=BB2_78 Depth=1
	cmp	x11, #0
	csel	x26, x24, x11, eq
	cmp	x26, x9
	b.hs	LBB2_110
LBB2_98:                                ;   Parent Loop BB2_78 Depth=1
                                        ; =>  This Inner Loop Header: Depth=2
	tbnz	x26, #63, LBB2_109
; %bb.99:                               ;   in Loop: Header=BB2_98 Depth=2
	lsl	x26, x26, #1
	cmp	x26, x9
	b.lo	LBB2_98
	b	LBB2_110
LBB2_100:                               ;   in Loop: Header=BB2_78 Depth=1
	mov	x1, x25
	mov	x0, x28
	mov	x2, x27
	b	LBB2_116
LBB2_101:                               ;   in Loop: Header=BB2_78 Depth=1
	mov	x26, x9
LBB2_102:                               ;   in Loop: Header=BB2_78 Depth=1
	lsr	x9, x26, #59
	cbnz	x9, LBB2_144
; %bb.103:                              ;   in Loop: Header=BB2_78 Depth=1
	lsl	x1, x26, #5
	cbz	x8, LBB2_105
; %bb.104:                              ;   in Loop: Header=BB2_78 Depth=1
	mov	x0, x8
	bl	_realloc
	b	LBB2_106
LBB2_105:                               ;   in Loop: Header=BB2_78 Depth=1
	mov	x0, x1
	bl	_malloc
LBB2_106:                               ;   in Loop: Header=BB2_78 Depth=1
	mov	x8, x0
	mov	x0, x25
	cbz	x8, LBB2_147
; %bb.107:                              ;   in Loop: Header=BB2_78 Depth=1
	mov	x1, x28
	mov	x2, x27
	str	x26, [x28, #24]
	ldr	x10, [x28, #16]
	add	x9, x10, #1
	mov	w26, #48                        ; =0x30
LBB2_108:                               ;   in Loop: Header=BB2_78 Depth=1
	stp	x8, x9, [x1, #8]
	add	x8, x8, x10, lsl #5
	ldp	q0, q1, [x19, #16]
	b	LBB2_117
LBB2_109:                               ;   in Loop: Header=BB2_78 Depth=1
	mov	x26, x9
LBB2_110:                               ;   in Loop: Header=BB2_78 Depth=1
	mov	x9, #6148914691236517205        ; =0x5555555555555555
	movk	x9, #21846
	movk	x9, #1365, lsl #48
	cmp	x26, x9
	b.hs	LBB2_151
; %bb.111:                              ;   in Loop: Header=BB2_78 Depth=1
	add	x9, x26, x26, lsl #1
	lsl	x1, x9, #4
	cbz	x8, LBB2_113
; %bb.112:                              ;   in Loop: Header=BB2_78 Depth=1
	mov	x0, x8
	bl	_realloc
	b	LBB2_114
LBB2_113:                               ;   in Loop: Header=BB2_78 Depth=1
	mov	x0, x1
	bl	_malloc
LBB2_114:                               ;   in Loop: Header=BB2_78 Depth=1
	mov	x8, x0
	mov	x0, x28
	cbz	x8, LBB2_154
; %bb.115:                              ;   in Loop: Header=BB2_78 Depth=1
	mov	x1, x25
	mov	x2, x27
	str	x26, [x25, #24]
	ldr	x10, [x25, #16]
	add	x9, x10, #1
	mov	w26, #48                        ; =0x30
LBB2_116:                               ;   in Loop: Header=BB2_78 Depth=1
	stp	x8, x9, [x1, #8]
	madd	x8, x10, x26, x8
	ldp	q0, q1, [sp]
	ldr	q2, [sp, #32]
	str	q2, [x8, #32]
LBB2_117:                               ;   in Loop: Header=BB2_78 Depth=1
	stp	q0, q1, [x8]
	ldp	x8, x10, [x0, #8]
	cmp	x10, x8
	movi.2d	v0, #0000000000000000
	b.hs	LBB2_121
; %bb.118:                              ;   in Loop: Header=BB2_78 Depth=1
	ldr	x9, [x0]
LBB2_119:                               ;   Parent Loop BB2_78 Depth=1
                                        ; =>  This Inner Loop Header: Depth=2
	ldrb	w11, [x9, x10]
	cmp	w11, #32
	lsl	x11, x22, x11
	and	x11, x11, x23
	ccmp	x11, #0, #4, ls
	b.eq	LBB2_121
; %bb.120:                              ;   in Loop: Header=BB2_119 Depth=2
	add	x10, x10, #1
	str	x10, [x0, #16]
	cmp	x8, x10
	b.ne	LBB2_119
	b	LBB2_130
LBB2_121:                               ;   in Loop: Header=BB2_78 Depth=1
	cmp	x10, x8
	b.eq	LBB2_130
; %bb.122:                              ;   in Loop: Header=BB2_78 Depth=1
	ldr	x11, [x0]
	add	x9, x10, #1
	str	x9, [x0, #16]
	ldrb	w10, [x11, x10]
	cmp	w10, w21
	b.eq	LBB2_140
; %bb.123:                              ;   in Loop: Header=BB2_78 Depth=1
	cmp	w10, #44
	b.ne	LBB2_141
; %bb.124:                              ;   in Loop: Header=BB2_78 Depth=1
	cmp	x9, x8
	b.hs	LBB2_78
LBB2_125:                               ;   Parent Loop BB2_78 Depth=1
                                        ; =>  This Inner Loop Header: Depth=2
	ldrb	w10, [x11, x9]
	cmp	w10, #32
	lsl	x10, x22, x10
	and	x10, x10, x23
	ccmp	x10, #0, #4, ls
	b.eq	LBB2_78
; %bb.126:                              ;   in Loop: Header=BB2_125 Depth=2
	add	x9, x9, #1
	str	x9, [x0, #16]
	cmp	x8, x9
	b.ne	LBB2_125
; %bb.127:                              ;   in Loop: Header=BB2_78 Depth=1
	mov	x9, x8
	b	LBB2_78
LBB2_128:
	add	x8, x19, x21
	str	x8, [x0, #16]
	mov	w0, #1                          ; =0x1
	cmp	w20, #110
	b.eq	LBB2_8
; %bb.129:
	str	w0, [x22]
	cmp	w20, #116
	cset	w8, eq
	strb	w8, [x22, #8]
	b	LBB2_8
LBB2_130:
	ldr	x9, [x0, #24]
	cbz	x9, LBB2_7
; %bb.131:
	ldr	x10, [x9, #8]
	cbnz	x10, LBB2_7
; %bb.132:
	str	x8, [x9]
	ldr	x8, [x0, #24]
	mov	w0, #0                          ; =0x0
Lloh24:
	adrp	x9, l_.str.6@PAGE
Lloh25:
	add	x9, x9, l_.str.6@PAGEOFF
	str	x9, [x8, #8]
	b	LBB2_8
LBB2_133:
	ldr	x0, [sp]
	bl	_free
	ldr	x8, [x28, #24]
	cbz	x8, LBB2_7
; %bb.134:
	ldr	x9, [x8, #8]
	cbnz	x9, LBB2_7
; %bb.135:
	mov	w0, #0                          ; =0x0
	ldr	x9, [x28, #16]
	str	x9, [x8]
	ldr	x8, [x28, #24]
Lloh26:
	adrp	x9, l_.str.5@PAGE
Lloh27:
	add	x9, x9, l_.str.5@PAGEOFF
	str	x9, [x8, #8]
	b	LBB2_8
LBB2_136:
	ldr	x8, [x0, #24]
	cbz	x8, LBB2_7
; %bb.137:
	ldr	x10, [x8, #8]
	cbnz	x10, LBB2_7
; %bb.138:
	str	x9, [x8]
	ldr	x8, [x0, #24]
	mov	w0, #0                          ; =0x0
Lloh28:
	adrp	x9, l_.str.4@PAGE
Lloh29:
	add	x9, x9, l_.str.4@PAGEOFF
	str	x9, [x8, #8]
	b	LBB2_8
LBB2_139:
	ldr	x0, [sp]
	bl	_free
	b	LBB2_7
LBB2_140:
	mov	w0, #1                          ; =0x1
	b	LBB2_8
LBB2_141:
	ldr	x8, [x0, #24]
	cbz	x8, LBB2_7
; %bb.142:
	ldr	x10, [x8, #8]
	cbnz	x10, LBB2_7
; %bb.143:
	str	x9, [x8]
	ldr	x8, [x0, #24]
	mov	w0, #0                          ; =0x0
Lloh30:
	adrp	x9, l_.str.7@PAGE
Lloh31:
	add	x9, x9, l_.str.7@PAGEOFF
	str	x9, [x8, #8]
	b	LBB2_8
LBB2_144:
	ldr	x8, [x25, #24]
	cbz	x8, LBB2_159
; %bb.145:
	ldr	x9, [x8, #8]
	cbnz	x9, LBB2_159
; %bb.146:
Lloh32:
	adrp	x9, l_.str.25@PAGE
Lloh33:
	add	x9, x9, l_.str.25@PAGEOFF
	b	LBB2_150
LBB2_147:
	ldr	x8, [x0, #24]
	cbz	x8, LBB2_159
; %bb.148:
	ldr	x9, [x8, #8]
	cbnz	x9, LBB2_159
; %bb.149:
Lloh34:
	adrp	x9, l_.str.31@PAGE
Lloh35:
	add	x9, x9, l_.str.31@PAGEOFF
LBB2_150:
	ldr	x10, [x25, #16]
	str	x10, [x8]
	ldr	x8, [x25, #24]
	str	x9, [x8, #8]
	b	LBB2_159
LBB2_151:
	ldr	x8, [x28, #24]
	cbz	x8, LBB2_158
; %bb.152:
	ldr	x9, [x8, #8]
	cbnz	x9, LBB2_158
; %bb.153:
Lloh36:
	adrp	x9, l_.str.25@PAGE
Lloh37:
	add	x9, x9, l_.str.25@PAGEOFF
	b	LBB2_157
LBB2_154:
	ldr	x8, [x0, #24]
	cbz	x8, LBB2_158
; %bb.155:
	ldr	x9, [x8, #8]
	cbnz	x9, LBB2_158
; %bb.156:
Lloh38:
	adrp	x9, l_.str.31@PAGE
Lloh39:
	add	x9, x9, l_.str.31@PAGEOFF
LBB2_157:
	ldr	x10, [x28, #16]
	str	x10, [x8]
	ldr	x8, [x28, #24]
	str	x9, [x8, #8]
LBB2_158:
	ldr	x0, [sp]
	bl	_free
LBB2_159:
	add	x0, x19, #16
	bl	_jsonDrop
	b	LBB2_7
	.loh AdrpAdd	Lloh4, Lloh5
	.loh AdrpAdd	Lloh6, Lloh7
	.loh AdrpAdd	Lloh8, Lloh9
	.loh AdrpAdd	Lloh10, Lloh11
	.loh AdrpAdd	Lloh12, Lloh13
	.loh AdrpAdd	Lloh14, Lloh15
	.loh AdrpAdd	Lloh16, Lloh17
	.loh AdrpAdd	Lloh18, Lloh19
	.loh AdrpAdd	Lloh20, Lloh21
	.loh AdrpAdd	Lloh22, Lloh23
	.loh AdrpAdd	Lloh24, Lloh25
	.loh AdrpAdd	Lloh26, Lloh27
	.loh AdrpAdd	Lloh28, Lloh29
	.loh AdrpAdd	Lloh30, Lloh31
	.loh AdrpAdd	Lloh32, Lloh33
	.loh AdrpAdd	Lloh34, Lloh35
	.loh AdrpAdd	Lloh36, Lloh37
	.loh AdrpAdd	Lloh38, Lloh39
	.cfi_endproc
                                        ; -- End function
	.globl	_jsonDigest                     ; -- Begin function jsonDigest
	.p2align	2
_jsonDigest:                            ; @jsonDigest
	.cfi_startproc
; %bb.0:
	mov	x1, #0                          ; =0x0
	b	_jsonVisit
	.cfi_endproc
                                        ; -- End function
	.p2align	2                               ; -- Begin function jsonVisit
_jsonVisit:                             ; @jsonVisit
	.cfi_startproc
; %bb.0:
	stp	x24, x23, [sp, #-64]!           ; 16-byte Folded Spill
	stp	x22, x21, [sp, #16]             ; 16-byte Folded Spill
	stp	x20, x19, [sp, #32]             ; 16-byte Folded Spill
	stp	x29, x30, [sp, #48]             ; 16-byte Folded Spill
	add	x29, sp, #48
	.cfi_def_cfa w29, 16
	.cfi_offset w30, -8
	.cfi_offset w29, -16
	.cfi_offset w19, -24
	.cfi_offset w20, -32
	.cfi_offset w21, -40
	.cfi_offset w22, -48
	.cfi_offset w23, -56
	.cfi_offset w24, -64
	ldr	w8, [x0]
	add	w9, w8, #1
	add	x10, x1, x1, lsl #8
	add	x9, x10, x9
	mov	x20, #36837                     ; =0x8fe5
	movk	x20, #4770, lsl #16
	movk	x20, #24369, lsl #32
	movk	x20, #35184, lsl #48
	umulh	x10, x9, x20
	lsr	x10, x10, #29
	mov	w11, #51719                     ; =0xca07
	movk	w11, #15258, lsl #16
	msub	x1, x10, x11, x9
	cmp	w8, #1
	b.le	LBB4_10
; %bb.1:
	sub	w9, w8, #2
	cmp	w9, #2
	b.lo	LBB4_13
; %bb.2:
	cmp	w8, #4
	b.eq	LBB4_17
; %bb.3:
	cmp	w8, #5
	b.ne	LBB4_20
; %bb.4:
	ldr	x19, [x0, #16]
	cbz	x19, LBB4_20
; %bb.5:
	mov	x21, #0                         ; =0x0
	ldr	x22, [x0, #8]
	mov	w23, #48                        ; =0x30
	mov	w24, #51719                     ; =0xca07
	movk	w24, #15258, lsl #16
	b	LBB4_7
LBB4_6:                                 ;   in Loop: Header=BB4_7 Depth=1
	add	x8, x1, x1, lsl #8
	umulh	x9, x8, x20
	lsr	x9, x9, #29
	msub	x1, x9, x24, x8
	madd	x8, x21, x23, x22
	add	x0, x8, #16
	bl	_jsonVisit
	mov	x1, x0
	add	x21, x21, #1
	cmp	x21, x19
	b.eq	LBB4_20
LBB4_7:                                 ; =>This Loop Header: Depth=1
                                        ;     Child Loop BB4_9 Depth 2
	madd	x9, x21, x23, x22
	ldr	x8, [x9, #8]
	cbz	x8, LBB4_6
; %bb.8:                                ;   in Loop: Header=BB4_7 Depth=1
	ldr	x9, [x9]
LBB4_9:                                 ;   Parent Loop BB4_7 Depth=1
                                        ; =>  This Inner Loop Header: Depth=2
	ldrb	w10, [x9], #1
	add	x11, x1, x1, lsl #8
	add	x10, x11, x10
	umulh	x11, x10, x20
	lsr	x11, x11, #29
	msub	x1, x11, x24, x10
	subs	x8, x8, #1
	b.ne	LBB4_9
	b	LBB4_6
LBB4_10:
	cbz	w8, LBB4_22
; %bb.11:
	cmp	w8, #1
	b.ne	LBB4_20
; %bb.12:
	ldrb	w8, [x0, #8]
	add	x9, x1, x1, lsl #8
	add	x8, x9, x8
	b	LBB4_21
LBB4_13:
	ldr	x8, [x0, #16]
	cbz	x8, LBB4_16
; %bb.14:
	ldr	x9, [x0, #8]
	mov	w10, #51719                     ; =0xca07
	movk	w10, #15258, lsl #16
LBB4_15:                                ; =>This Inner Loop Header: Depth=1
	ldrb	w11, [x9], #1
	add	x12, x1, x1, lsl #8
	add	x11, x12, x11
	umulh	x12, x11, x20
	lsr	x12, x12, #29
	msub	x1, x12, x10, x11
	subs	x8, x8, #1
	b.ne	LBB4_15
LBB4_16:
	add	x8, x1, x1, lsl #8
	b	LBB4_21
LBB4_17:
	ldr	x21, [x0, #16]
	cbz	x21, LBB4_20
; %bb.18:
	ldr	x19, [x0, #8]
LBB4_19:                                ; =>This Inner Loop Header: Depth=1
	mov	x0, x19
	bl	_jsonVisit
	mov	x1, x0
	add	x19, x19, #32
	subs	x21, x21, #1
	b.ne	LBB4_19
LBB4_20:
	add	x8, x1, x1, lsl #8
	add	x8, x8, #255
LBB4_21:
	umulh	x9, x8, x20
	lsr	x9, x9, #29
	mov	w10, #51719                     ; =0xca07
	movk	w10, #15258, lsl #16
	msub	x1, x9, x10, x8
LBB4_22:
	mov	x0, x1
	ldp	x29, x30, [sp, #48]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #32]             ; 16-byte Folded Reload
	ldp	x22, x21, [sp, #16]             ; 16-byte Folded Reload
	ldp	x24, x23, [sp], #64             ; 16-byte Folded Reload
	ret
	.cfi_endproc
                                        ; -- End function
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
	bl	_free
	ldr	x0, [x19, #24]
	bl	_free
	movi.2d	v0, #0000000000000000
	stp	q0, q0, [x19, #16]
	str	q0, [x19]
	ldp	x29, x30, [sp, #16]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp], #32             ; 16-byte Folded Reload
	ret
	.cfi_endproc
                                        ; -- End function
	.globl	_jsonDocumentParse              ; -- Begin function jsonDocumentParse
	.p2align	2
_jsonDocumentParse:                     ; @jsonDocumentParse
	.cfi_startproc
; %bb.0:
	sub	sp, sp, #80
	stp	x22, x21, [sp, #32]             ; 16-byte Folded Spill
	stp	x20, x19, [sp, #48]             ; 16-byte Folded Spill
	stp	x29, x30, [sp, #64]             ; 16-byte Folded Spill
	add	x29, sp, #64
	.cfi_def_cfa w29, 16
	.cfi_offset w30, -8
	.cfi_offset w29, -16
	.cfi_offset w19, -24
	.cfi_offset w20, -32
	.cfi_offset w21, -40
	.cfi_offset w22, -48
	mov	x21, x3
	mov	x19, x2
	mov	x20, x1
	mov	x22, x0
	ldr	x0, [x2]
	bl	_free
	ldr	x0, [x19, #24]
	bl	_free
	movi.2d	v0, #0000000000000000
	stp	q0, q0, [x19, #16]
	str	q0, [x19]
	cbz	x21, LBB6_2
; %bb.1:
	stp	xzr, xzr, [x21]
LBB6_2:
	stp	x22, x20, [sp]
	stp	xzr, x21, [sp, #16]
	cbnz	x22, LBB6_7
; %bb.3:
	cbz	x20, LBB6_7
; %bb.4:
	cbz	x21, LBB6_6
; %bb.5:
	ldr	x8, [x21, #8]
	cbz	x8, LBB6_16
LBB6_6:
	mov	w0, #0                          ; =0x0
	b	LBB6_21
LBB6_7:
	mov	x0, sp
	mov	x1, x19
	mov	x2, x22
	mov	x3, x20
	bl	_docBytes
	cbz	w0, LBB6_20
; %bb.8:
	mov	x0, sp
	mov	x1, x19
	mov	w2, #0                          ; =0x0
	mov	x3, #0                          ; =0x0
	mov	x4, #0                          ; =0x0
	bl	_docValue
	cbz	w0, LBB6_20
; %bb.9:
	ldp	x9, x8, [sp, #8]
	cmp	x8, x9
	b.hs	LBB6_14
; %bb.10:
	ldr	x10, [sp]
	mov	w11, #1                         ; =0x1
	mov	x12, #9728                      ; =0x2600
	movk	x12, #1, lsl #32
LBB6_11:                                ; =>This Inner Loop Header: Depth=1
	ldrb	w13, [x10, x8]
	cmp	w13, #32
	lsl	x13, x11, x13
	and	x13, x13, x12
	ccmp	x13, #0, #4, ls
	b.eq	LBB6_14
; %bb.12:                               ;   in Loop: Header=BB6_11 Depth=1
	add	x8, x8, #1
	cmp	x9, x8
	b.ne	LBB6_11
; %bb.13:
	mov	x8, x9
LBB6_14:
	cmp	x8, x20
	b.ne	LBB6_17
; %bb.15:
	mov	w0, #1                          ; =0x1
	b	LBB6_21
LBB6_16:
	mov	w0, #0                          ; =0x0
Lloh40:
	adrp	x8, l_.str@PAGE
Lloh41:
	add	x8, x8, l_.str@PAGEOFF
	stp	xzr, x8, [x21]
	b	LBB6_21
LBB6_17:
	ldr	x9, [sp, #24]
	cbz	x9, LBB6_20
; %bb.18:
	ldr	x10, [x9, #8]
	cbnz	x10, LBB6_20
; %bb.19:
Lloh42:
	adrp	x10, l_.str.1@PAGE
Lloh43:
	add	x10, x10, l_.str.1@PAGEOFF
	stp	x8, x10, [x9]
LBB6_20:
	ldr	x0, [x19]
	bl	_free
	ldr	x0, [x19, #24]
	bl	_free
	mov	w0, #0                          ; =0x0
	movi.2d	v0, #0000000000000000
	stp	q0, q0, [x19, #16]
	str	q0, [x19]
LBB6_21:
	ldp	x29, x30, [sp, #64]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #48]             ; 16-byte Folded Reload
	ldp	x22, x21, [sp, #32]             ; 16-byte Folded Reload
	add	sp, sp, #80
	ret
	.loh AdrpAdd	Lloh40, Lloh41
	.loh AdrpAdd	Lloh42, Lloh43
	.cfi_endproc
                                        ; -- End function
	.p2align	2                               ; -- Begin function docBytes
_docBytes:                              ; @docBytes
	.cfi_startproc
; %bb.0:
	stp	x24, x23, [sp, #-64]!           ; 16-byte Folded Spill
	stp	x22, x21, [sp, #16]             ; 16-byte Folded Spill
	stp	x20, x19, [sp, #32]             ; 16-byte Folded Spill
	stp	x29, x30, [sp, #48]             ; 16-byte Folded Spill
	add	x29, sp, #48
	.cfi_def_cfa w29, 16
	.cfi_offset w30, -8
	.cfi_offset w29, -16
	.cfi_offset w19, -24
	.cfi_offset w20, -32
	.cfi_offset w21, -40
	.cfi_offset w22, -48
	.cfi_offset w23, -56
	.cfi_offset w24, -64
	mov	x8, x0
	ldr	x9, [x1, #32]
	cmn	x9, x3
	b.lo	LBB7_4
; %bb.1:
	ldr	x9, [x8, #24]
	cbz	x9, LBB7_3
; %bb.2:
	ldr	x10, [x9, #8]
	cbz	x10, LBB7_8
LBB7_3:
	mov	w0, #0                          ; =0x0
	b	LBB7_16
LBB7_4:
	mov	x19, x3
	mov	x20, x1
	ldr	x0, [x1, #24]
	ldr	x11, [x1, #40]
	add	x10, x9, x3
	cmp	x10, x11
	b.ls	LBB7_13
; %bb.5:
	mov	w9, #8                          ; =0x8
	cmp	x11, #0
	csel	x21, x9, x11, eq
	cmp	x21, x10
	b.hs	LBB7_10
LBB7_6:                                 ; =>This Inner Loop Header: Depth=1
	tbnz	x21, #63, LBB7_9
; %bb.7:                                ;   in Loop: Header=BB7_6 Depth=1
	lsl	x21, x21, #1
	cmp	x21, x10
	b.lo	LBB7_6
	b	LBB7_10
LBB7_8:
	mov	w0, #0                          ; =0x0
	ldr	x10, [x8, #16]
	str	x10, [x9]
	ldr	x8, [x8, #24]
Lloh44:
	adrp	x9, l_.str.32@PAGE
Lloh45:
	add	x9, x9, l_.str.32@PAGEOFF
	str	x9, [x8, #8]
	b	LBB7_16
LBB7_9:
	mov	x21, x10
LBB7_10:
	mov	x22, x2
	mov	x23, x8
	cbz	x0, LBB7_17
; %bb.11:
	mov	x1, x21
	bl	_realloc
	cbz	x0, LBB7_18
LBB7_12:
	mov	x2, x22
	str	x21, [x20, #40]
	ldr	x9, [x20, #32]
LBB7_13:
	str	x0, [x20, #24]
	cbz	x19, LBB7_15
; %bb.14:
	add	x0, x0, x9
	mov	x1, x2
	mov	x2, x19
	bl	_memcpy
	ldr	x9, [x20, #32]
LBB7_15:
	add	x8, x9, x19
	str	x8, [x20, #32]
	mov	w0, #1                          ; =0x1
LBB7_16:
	ldp	x29, x30, [sp, #48]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #32]             ; 16-byte Folded Reload
	ldp	x22, x21, [sp, #16]             ; 16-byte Folded Reload
	ldp	x24, x23, [sp], #64             ; 16-byte Folded Reload
	ret
LBB7_17:
	mov	x0, x21
	bl	_malloc
	cbnz	x0, LBB7_12
LBB7_18:
	ldr	x8, [x23, #24]
	cbz	x8, LBB7_3
; %bb.19:
	ldr	x9, [x8, #8]
	cbnz	x9, LBB7_3
; %bb.20:
	mov	w0, #0                          ; =0x0
	ldr	x9, [x23, #16]
	str	x9, [x8]
	ldr	x8, [x23, #24]
Lloh46:
	adrp	x9, l_.str.31@PAGE
Lloh47:
	add	x9, x9, l_.str.31@PAGEOFF
	str	x9, [x8, #8]
	b	LBB7_16
	.loh AdrpAdd	Lloh44, Lloh45
	.loh AdrpAdd	Lloh46, Lloh47
	.cfi_endproc
                                        ; -- End function
	.p2align	2                               ; -- Begin function docValue
_docValue:                              ; @docValue
	.cfi_startproc
; %bb.0:
	stp	x28, x27, [sp, #-96]!           ; 16-byte Folded Spill
	stp	x26, x25, [sp, #16]             ; 16-byte Folded Spill
	stp	x24, x23, [sp, #32]             ; 16-byte Folded Spill
	stp	x22, x21, [sp, #48]             ; 16-byte Folded Spill
	stp	x20, x19, [sp, #64]             ; 16-byte Folded Spill
	stp	x29, x30, [sp, #80]             ; 16-byte Folded Spill
	add	x29, sp, #80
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
	ldp	x8, x9, [x0, #8]
	cmp	x9, x8
	b.hs	LBB8_4
; %bb.1:
	ldr	x10, [x0]
	mov	w11, #1                         ; =0x1
	mov	x12, #9728                      ; =0x2600
	movk	x12, #1, lsl #32
LBB8_2:                                 ; =>This Inner Loop Header: Depth=1
	ldrb	w13, [x10, x9]
	cmp	w13, #32
	lsl	x13, x11, x13
	and	x13, x13, x12
	ccmp	x13, #0, #4, ls
	b.eq	LBB8_4
; %bb.3:                                ;   in Loop: Header=BB8_2 Depth=1
	add	x9, x9, #1
	str	x9, [x0, #16]
	cmp	x8, x9
	b.ne	LBB8_2
	b	LBB8_5
LBB8_4:
	cmp	x9, x8
	b.ne	LBB8_9
LBB8_5:
	ldr	x9, [x0, #24]
	cbz	x9, LBB8_7
; %bb.6:
	ldr	x10, [x9, #8]
	cbz	x10, LBB8_14
LBB8_7:
	mov	w0, #0                          ; =0x0
LBB8_8:
	ldp	x29, x30, [sp, #80]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #64]             ; 16-byte Folded Reload
	ldp	x22, x21, [sp, #48]             ; 16-byte Folded Reload
	ldp	x24, x23, [sp, #32]             ; 16-byte Folded Reload
	ldp	x26, x25, [sp, #16]             ; 16-byte Folded Reload
	ldp	x28, x27, [sp], #96             ; 16-byte Folded Reload
	ret
LBB8_9:
	ldr	x20, [x1, #8]
	cmn	x20, #1
	b.eq	LBB8_15
; %bb.10:
	ldr	x8, [x1]
	add	x10, x20, #1
	ldr	x11, [x1, #16]
	cmp	x20, x11
	b.lo	LBB8_28
; %bb.11:
	mov	w12, #8                         ; =0x8
	cmp	x11, #0
	csel	x19, x12, x11, eq
	cmp	x19, x20
	b.hi	LBB8_19
LBB8_12:                                ; =>This Inner Loop Header: Depth=1
	tbnz	x19, #63, LBB8_18
; %bb.13:                               ;   in Loop: Header=BB8_12 Depth=1
	lsl	x19, x19, #1
	cmp	x19, x20
	b.ls	LBB8_12
	b	LBB8_19
LBB8_14:
	str	x8, [x9]
	ldr	x8, [x0, #24]
	mov	w0, #0                          ; =0x0
Lloh48:
	adrp	x9, l_.str.2@PAGE
Lloh49:
	add	x9, x9, l_.str.2@PAGEOFF
	str	x9, [x8, #8]
	b	LBB8_8
LBB8_15:
	ldr	x8, [x0, #24]
	cbz	x8, LBB8_7
; %bb.16:
	ldr	x10, [x8, #8]
	cbnz	x10, LBB8_7
; %bb.17:
	str	x9, [x8]
	ldr	x8, [x0, #24]
	mov	w0, #0                          ; =0x0
Lloh50:
	adrp	x9, l_.str.33@PAGE
Lloh51:
	add	x9, x9, l_.str.33@PAGEOFF
	str	x9, [x8, #8]
	b	LBB8_8
LBB8_18:
	mov	x19, x10
LBB8_19:
	mov	x10, #9363                      ; =0x2493
	movk	x10, #37449, lsl #16
	movk	x10, #18724, lsl #32
	movk	x10, #1170, lsl #48
	cmp	x19, x10
	b.lo	LBB8_23
; %bb.20:
	ldr	x8, [x0, #24]
	cbz	x8, LBB8_7
; %bb.21:
	ldr	x10, [x8, #8]
	cbnz	x10, LBB8_7
; %bb.22:
	str	x9, [x8]
	ldr	x8, [x0, #24]
	mov	w0, #0                          ; =0x0
Lloh52:
	adrp	x9, l_.str.25@PAGE
Lloh53:
	add	x9, x9, l_.str.25@PAGEOFF
	str	x9, [x8, #8]
	b	LBB8_8
LBB8_23:
	mov	x20, x3
	mov	x21, x4
	mov	x22, x2
	mov	x23, x1
	mov	x24, x0
	lsl	x9, x19, #6
	sub	x1, x9, x19, lsl #3
	cbz	x8, LBB8_25
; %bb.24:
	mov	x0, x8
	bl	_realloc
	b	LBB8_26
LBB8_25:
	mov	x0, x1
	bl	_malloc
LBB8_26:
	mov	x8, x0
	mov	x0, x24
	cbz	x8, LBB8_53
; %bb.27:
	mov	x1, x23
	mov	x2, x22
	mov	x4, x21
	mov	x3, x20
	str	x19, [x23, #16]
	ldr	x20, [x23, #8]
	add	x10, x20, #1
LBB8_28:
	stp	x8, x10, [x1]
	mov	w9, #56                         ; =0x38
	madd	x22, x20, x9, x8
	movi.2d	v0, #0000000000000000
	stp	q0, q0, [x22, #16]
	stp	x4, xzr, [x22, #40]
	str	q0, [x22]
	str	x3, [x22, #32]
	ldr	x8, [x0]
	ldr	x23, [x0, #16]
	ldrb	w21, [x8, x23]
	cmp	w21, #45
	b.eq	LBB8_32
; %bb.29:
	cmp	w21, #34
	b.ne	LBB8_33
; %bb.30:
	mov	w8, #3                          ; =0x3
	str	x8, [x22]
	ldr	x8, [x1, #32]
	str	x8, [x22, #16]
	mov	x19, x1
	bl	_docString
	cbz	w0, LBB8_8
; %bb.31:
	mov	x1, x19
	ldr	x8, [x19, #32]
	b	LBB8_67
LBB8_32:
	add	x10, x23, #1
	str	x10, [x0, #16]
	b	LBB8_34
LBB8_33:
	sub	w9, w21, #48
	mov	x10, x23
	cmp	w9, #10
	b.hs	LBB8_49
LBB8_34:
	ldr	x9, [x0, #8]
	cmp	x10, x9
	b.hs	LBB8_46
; %bb.35:
	ldrb	w11, [x8, x10]
	sub	w12, w11, #48
	cmp	w12, #10
	b.hs	LBB8_46
; %bb.36:
	cmp	w11, #48
	b.ne	LBB8_44
; %bb.37:
	add	x10, x10, #1
	str	x10, [x0, #16]
LBB8_38:
	cmp	x10, x9
	b.hs	LBB8_56
; %bb.39:
	ldrb	w11, [x8, x10]
	cmp	w11, #46
	b.ne	LBB8_56
; %bb.40:
	add	x10, x10, #1
	str	x10, [x0, #16]
	cmp	x10, x9
	b.hs	LBB8_95
; %bb.41:
	ldrb	w11, [x8, x10]
	sub	w11, w11, #48
	cmp	w11, #9
	b.hi	LBB8_95
LBB8_42:                                ; =>This Inner Loop Header: Depth=1
	ldrb	w11, [x8, x10]
	sub	w11, w11, #48
	cmp	w11, #9
	b.hi	LBB8_56
; %bb.43:                               ;   in Loop: Header=BB8_42 Depth=1
	add	x10, x10, #1
	str	x10, [x0, #16]
	cmp	x9, x10
	b.ne	LBB8_42
	b	LBB8_66
LBB8_44:                                ; =>This Inner Loop Header: Depth=1
	ldrb	w11, [x8, x10]
	sub	w11, w11, #48
	cmp	w11, #9
	b.hi	LBB8_38
; %bb.45:                               ;   in Loop: Header=BB8_44 Depth=1
	add	x10, x10, #1
	str	x10, [x0, #16]
	cmp	x9, x10
	b.ne	LBB8_44
	b	LBB8_66
LBB8_46:
	ldr	x8, [x0, #24]
	cbz	x8, LBB8_7
; %bb.47:
	ldr	x9, [x8, #8]
	cbnz	x9, LBB8_7
; %bb.48:
	str	x10, [x8]
	ldr	x8, [x0, #24]
	mov	w0, #0                          ; =0x0
Lloh54:
	adrp	x9, l_.str.28@PAGE
Lloh55:
	add	x9, x9, l_.str.28@PAGEOFF
	str	x9, [x8, #8]
	b	LBB8_8
LBB8_49:
	cmp	w21, #109
	b.le	LBB8_69
; %bb.50:
	cmp	w21, #110
	b.eq	LBB8_76
; %bb.51:
	cmp	w21, #116
	b.eq	LBB8_77
; %bb.52:
	cmp	w21, #123
	b.eq	LBB8_72
	b	LBB8_89
LBB8_53:
	ldr	x8, [x0, #24]
	cbz	x8, LBB8_7
; %bb.54:
	ldr	x9, [x8, #8]
	cbnz	x9, LBB8_7
; %bb.55:
	ldr	x10, [x0, #16]
	str	x10, [x8]
	ldr	x8, [x0, #24]
	mov	w0, #0                          ; =0x0
Lloh56:
	adrp	x9, l_.str.31@PAGE
Lloh57:
	add	x9, x9, l_.str.31@PAGEOFF
	str	x9, [x8, #8]
	b	LBB8_8
LBB8_56:
	cmp	x10, x9
	b.hs	LBB8_66
; %bb.57:
	ldrb	w11, [x8, x10]
	orr	w11, w11, #0x20
	cmp	w11, #101
	b.ne	LBB8_66
; %bb.58:
	add	x11, x10, #1
	str	x11, [x0, #16]
	cmp	x11, x9
	b.hs	LBB8_62
; %bb.59:
	ldrb	w12, [x8, x11]
	cmp	w12, #45
	b.eq	LBB8_61
; %bb.60:
	cmp	w12, #43
	b.ne	LBB8_62
LBB8_61:
	add	x11, x10, #2
	str	x11, [x0, #16]
LBB8_62:
	cmp	x11, x9
	b.hs	LBB8_92
; %bb.63:
	ldrb	w10, [x8, x11]
	sub	w10, w10, #48
	cmp	w10, #9
	b.hi	LBB8_92
LBB8_64:                                ; =>This Inner Loop Header: Depth=1
	ldrb	w10, [x8, x11]
	sub	w10, w10, #48
	cmp	w10, #9
	b.hi	LBB8_66
; %bb.65:                               ;   in Loop: Header=BB8_64 Depth=1
	add	x11, x11, #1
	str	x11, [x0, #16]
	cmp	x9, x11
	b.ne	LBB8_64
LBB8_66:
	mov	w8, #2                          ; =0x2
	str	x8, [x22]
	str	x23, [x22, #16]
	ldr	x8, [x0, #16]
LBB8_67:
	str	x8, [x22, #24]
LBB8_68:
	ldp	x9, x8, [x1]
	mov	w10, #56                        ; =0x38
	madd	x9, x20, x10, x9
	str	x8, [x9, #48]
	mov	w0, #1                          ; =0x1
	b	LBB8_8
LBB8_69:
	cmp	w21, #91
	b.eq	LBB8_72
; %bb.70:
	cmp	w21, #102
	b.ne	LBB8_89
; %bb.71:
	mov	x24, x1
Lloh58:
	adrp	x1, l_.str.10@PAGE
Lloh59:
	add	x1, x1, l_.str.10@PAGEOFF
	mov	w19, #5                         ; =0x5
	b	LBB8_79
LBB8_72:
	cmp	w2, #512
	b.ne	LBB8_84
; %bb.73:
	ldr	x8, [x0, #24]
	cbz	x8, LBB8_7
; %bb.74:
	ldr	x9, [x8, #8]
	cbnz	x9, LBB8_7
; %bb.75:
	str	x23, [x8]
	ldr	x8, [x0, #24]
	mov	w0, #0                          ; =0x0
Lloh60:
	adrp	x9, l_.str.3@PAGE
Lloh61:
	add	x9, x9, l_.str.3@PAGEOFF
	str	x9, [x8, #8]
	b	LBB8_8
LBB8_76:
	mov	x24, x1
Lloh62:
	adrp	x1, l_.str.8@PAGE
Lloh63:
	add	x1, x1, l_.str.8@PAGEOFF
	b	LBB8_78
LBB8_77:
	mov	x24, x1
Lloh64:
	adrp	x1, l_.str.9@PAGE
Lloh65:
	add	x1, x1, l_.str.9@PAGEOFF
LBB8_78:
	mov	w19, #4                         ; =0x4
LBB8_79:
	ldr	x9, [x0, #8]
	sub	x9, x9, x23
	cmp	x9, x19
	b.lo	LBB8_81
; %bb.80:
	mov	x25, x0
	add	x0, x8, x23
	mov	x2, x19
	bl	_memcmp
	mov	x8, x0
	mov	x0, x25
	cbz	w8, LBB8_127
LBB8_81:
	ldr	x8, [x0, #24]
	cbz	x8, LBB8_7
; %bb.82:
	ldr	x9, [x8, #8]
	cbnz	x9, LBB8_7
; %bb.83:
	str	x23, [x8]
	ldr	x8, [x0, #24]
	mov	w0, #0                          ; =0x0
Lloh66:
	adrp	x9, l_.str.12@PAGE
Lloh67:
	add	x9, x9, l_.str.12@PAGEOFF
	str	x9, [x8, #8]
	b	LBB8_8
LBB8_84:
	mov	w8, #93                         ; =0x5d
	mov	w9, #125                        ; =0x7d
	cmp	w21, #123
	csel	w23, w9, w8, eq
	mov	w8, #4                          ; =0x4
	cinc	x8, x8, eq
	str	x8, [x22]
	ldp	x8, x9, [x0, #8]
	add	x9, x9, #1
	str	x9, [x0, #16]
	cmp	x9, x8
	b.hs	LBB8_98
; %bb.85:
	ldr	x10, [x0]
	mov	w11, #1                         ; =0x1
	mov	x12, #9728                      ; =0x2600
	movk	x12, #1, lsl #32
LBB8_86:                                ; =>This Inner Loop Header: Depth=1
	ldrb	w13, [x10, x9]
	cmp	w13, #32
	lsl	x13, x11, x13
	and	x13, x13, x12
	ccmp	x13, #0, #4, ls
	b.eq	LBB8_98
; %bb.87:                               ;   in Loop: Header=BB8_86 Depth=1
	add	x9, x9, #1
	str	x9, [x0, #16]
	cmp	x8, x9
	b.ne	LBB8_86
; %bb.88:
	mov	x9, x8
	b	LBB8_101
LBB8_89:
	ldr	x8, [x0, #24]
	cbz	x8, LBB8_7
; %bb.90:
	ldr	x9, [x8, #8]
	cbnz	x9, LBB8_7
; %bb.91:
	str	x23, [x8]
	ldr	x8, [x0, #24]
	mov	w0, #0                          ; =0x0
Lloh68:
	adrp	x9, l_.str.11@PAGE
Lloh69:
	add	x9, x9, l_.str.11@PAGEOFF
	str	x9, [x8, #8]
	b	LBB8_8
LBB8_92:
	ldr	x8, [x0, #24]
	cbz	x8, LBB8_7
; %bb.93:
	ldr	x9, [x8, #8]
	cbnz	x9, LBB8_7
; %bb.94:
	str	x11, [x8]
	ldr	x8, [x0, #24]
	mov	w0, #0                          ; =0x0
Lloh70:
	adrp	x9, l_.str.30@PAGE
Lloh71:
	add	x9, x9, l_.str.30@PAGEOFF
	str	x9, [x8, #8]
	b	LBB8_8
LBB8_95:
	ldr	x8, [x0, #24]
	cbz	x8, LBB8_7
; %bb.96:
	ldr	x9, [x8, #8]
	cbnz	x9, LBB8_7
; %bb.97:
	str	x10, [x8]
	ldr	x8, [x0, #24]
	mov	w0, #0                          ; =0x0
Lloh72:
	adrp	x9, l_.str.29@PAGE
Lloh73:
	add	x9, x9, l_.str.29@PAGEOFF
	str	x9, [x8, #8]
	b	LBB8_8
LBB8_98:
	cmp	x9, x8
	b.hs	LBB8_101
; %bb.99:
	ldr	x10, [x0]
	ldrb	w10, [x10, x9]
	cmp	w10, w23
	b.ne	LBB8_101
; %bb.100:
	add	x8, x9, #1
	str	x8, [x0, #16]
	b	LBB8_68
LBB8_101:
	mov	w22, #1                         ; =0x1
	mov	x24, #9728                      ; =0x2600
	movk	x24, #1, lsl #32
LBB8_102:                               ; =>This Loop Header: Depth=1
                                        ;     Child Loop BB8_108 Depth 2
                                        ;     Child Loop BB8_118 Depth 2
                                        ;     Child Loop BB8_124 Depth 2
	cmp	w21, #123
	b.ne	LBB8_110
; %bb.103:                              ;   in Loop: Header=BB8_102 Depth=1
	cmp	x9, x8
	b.eq	LBB8_132
; %bb.104:                              ;   in Loop: Header=BB8_102 Depth=1
	ldr	x8, [x0]
	ldrb	w8, [x8, x9]
	cmp	w8, #34
	b.ne	LBB8_132
; %bb.105:                              ;   in Loop: Header=BB8_102 Depth=1
	mov	x25, x2
	ldr	x19, [x1, #32]
	mov	x26, x0
	mov	x27, x1
	bl	_docString
	cbz	w0, LBB8_8
; %bb.106:                              ;   in Loop: Header=BB8_102 Depth=1
	mov	x1, x27
	ldr	x4, [x27, #32]
	mov	x0, x26
	ldp	x8, x9, [x26, #8]
	cmp	x9, x8
	b.hs	LBB8_111
; %bb.107:                              ;   in Loop: Header=BB8_102 Depth=1
	ldr	x10, [x0]
	mov	x2, x25
LBB8_108:                               ;   Parent Loop BB8_102 Depth=1
                                        ; =>  This Inner Loop Header: Depth=2
	ldrb	w11, [x10, x9]
	cmp	w11, #32
	lsl	x11, x22, x11
	and	x11, x11, x24
	ccmp	x11, #0, #4, ls
	b.eq	LBB8_112
; %bb.109:                              ;   in Loop: Header=BB8_108 Depth=2
	add	x9, x9, #1
	str	x9, [x0, #16]
	cmp	x8, x9
	b.ne	LBB8_108
	b	LBB8_139
LBB8_110:                               ;   in Loop: Header=BB8_102 Depth=1
	mov	x19, #0                         ; =0x0
	mov	x4, #0                          ; =0x0
	b	LBB8_115
LBB8_111:                               ;   in Loop: Header=BB8_102 Depth=1
	mov	x2, x25
LBB8_112:                               ;   in Loop: Header=BB8_102 Depth=1
	cmp	x9, x8
	b.eq	LBB8_139
; %bb.113:                              ;   in Loop: Header=BB8_102 Depth=1
	ldr	x8, [x0]
	ldrb	w8, [x8, x9]
	cmp	w8, #58
	b.ne	LBB8_138
; %bb.114:                              ;   in Loop: Header=BB8_102 Depth=1
	add	x8, x9, #1
	str	x8, [x0, #16]
LBB8_115:                               ;   in Loop: Header=BB8_102 Depth=1
	mov	x26, x2
	add	w2, w2, #1
	mov	x25, x0
	mov	x27, x1
	mov	x3, x19
	bl	_docValue
	cbz	w0, LBB8_8
; %bb.116:                              ;   in Loop: Header=BB8_102 Depth=1
	mov	x0, x25
	ldp	x8, x10, [x25, #8]
	cmp	x10, x8
	mov	x1, x27
	mov	x2, x26
	b.hs	LBB8_120
; %bb.117:                              ;   in Loop: Header=BB8_102 Depth=1
	ldr	x9, [x0]
LBB8_118:                               ;   Parent Loop BB8_102 Depth=1
                                        ; =>  This Inner Loop Header: Depth=2
	ldrb	w11, [x9, x10]
	cmp	w11, #32
	lsl	x11, x22, x11
	and	x11, x11, x24
	ccmp	x11, #0, #4, ls
	b.eq	LBB8_120
; %bb.119:                              ;   in Loop: Header=BB8_118 Depth=2
	add	x10, x10, #1
	str	x10, [x0, #16]
	cmp	x8, x10
	b.ne	LBB8_118
	b	LBB8_129
LBB8_120:                               ;   in Loop: Header=BB8_102 Depth=1
	cmp	x10, x8
	b.eq	LBB8_129
; %bb.121:                              ;   in Loop: Header=BB8_102 Depth=1
	ldr	x11, [x0]
	add	x9, x10, #1
	str	x9, [x0, #16]
	ldrb	w10, [x11, x10]
	cmp	w10, w23
	b.eq	LBB8_68
; %bb.122:                              ;   in Loop: Header=BB8_102 Depth=1
	cmp	w10, #44
	b.ne	LBB8_135
; %bb.123:                              ;   in Loop: Header=BB8_102 Depth=1
	cmp	x9, x8
	b.hs	LBB8_102
LBB8_124:                               ;   Parent Loop BB8_102 Depth=1
                                        ; =>  This Inner Loop Header: Depth=2
	ldrb	w10, [x11, x9]
	cmp	w10, #32
	lsl	x10, x22, x10
	and	x10, x10, x24
	ccmp	x10, #0, #4, ls
	b.eq	LBB8_102
; %bb.125:                              ;   in Loop: Header=BB8_124 Depth=2
	add	x9, x9, #1
	str	x9, [x0, #16]
	cmp	x8, x9
	b.ne	LBB8_124
; %bb.126:                              ;   in Loop: Header=BB8_102 Depth=1
	mov	x9, x8
	b	LBB8_102
LBB8_127:
	add	x8, x19, x23
	str	x8, [x0, #16]
	cmp	w21, #110
	mov	x1, x24
	b.eq	LBB8_68
; %bb.128:
	mov	w8, #1                          ; =0x1
	str	x8, [x22]
	cmp	w21, #116
	cset	w8, eq
	strb	w8, [x22, #8]
	b	LBB8_68
LBB8_129:
	ldr	x9, [x0, #24]
	cbz	x9, LBB8_7
; %bb.130:
	ldr	x10, [x9, #8]
	cbnz	x10, LBB8_7
; %bb.131:
	str	x8, [x9]
	ldr	x8, [x0, #24]
	mov	w0, #0                          ; =0x0
Lloh74:
	adrp	x9, l_.str.6@PAGE
Lloh75:
	add	x9, x9, l_.str.6@PAGEOFF
	str	x9, [x8, #8]
	b	LBB8_8
LBB8_132:
	ldr	x8, [x0, #24]
	cbz	x8, LBB8_7
; %bb.133:
	ldr	x10, [x8, #8]
	cbnz	x10, LBB8_7
; %bb.134:
	str	x9, [x8]
	ldr	x8, [x0, #24]
	mov	w0, #0                          ; =0x0
Lloh76:
	adrp	x9, l_.str.4@PAGE
Lloh77:
	add	x9, x9, l_.str.4@PAGEOFF
	str	x9, [x8, #8]
	b	LBB8_8
LBB8_135:
	ldr	x8, [x0, #24]
	cbz	x8, LBB8_7
; %bb.136:
	ldr	x10, [x8, #8]
	cbnz	x10, LBB8_7
; %bb.137:
	mov	w0, #0                          ; =0x0
	str	x9, [x8]
	ldr	x8, [x25, #24]
Lloh78:
	adrp	x9, l_.str.7@PAGE
Lloh79:
	add	x9, x9, l_.str.7@PAGEOFF
	str	x9, [x8, #8]
	b	LBB8_8
LBB8_138:
	mov	x8, x9
LBB8_139:
	ldr	x9, [x0, #24]
	cbz	x9, LBB8_7
; %bb.140:
	ldr	x10, [x9, #8]
	cbnz	x10, LBB8_7
; %bb.141:
	str	x8, [x9]
	ldr	x8, [x0, #24]
	mov	w0, #0                          ; =0x0
Lloh80:
	adrp	x9, l_.str.5@PAGE
Lloh81:
	add	x9, x9, l_.str.5@PAGEOFF
	str	x9, [x8, #8]
	b	LBB8_8
	.loh AdrpAdd	Lloh48, Lloh49
	.loh AdrpAdd	Lloh50, Lloh51
	.loh AdrpAdd	Lloh52, Lloh53
	.loh AdrpAdd	Lloh54, Lloh55
	.loh AdrpAdd	Lloh56, Lloh57
	.loh AdrpAdd	Lloh58, Lloh59
	.loh AdrpAdd	Lloh60, Lloh61
	.loh AdrpAdd	Lloh62, Lloh63
	.loh AdrpAdd	Lloh64, Lloh65
	.loh AdrpAdd	Lloh66, Lloh67
	.loh AdrpAdd	Lloh68, Lloh69
	.loh AdrpAdd	Lloh70, Lloh71
	.loh AdrpAdd	Lloh72, Lloh73
	.loh AdrpAdd	Lloh74, Lloh75
	.loh AdrpAdd	Lloh76, Lloh77
	.loh AdrpAdd	Lloh78, Lloh79
	.loh AdrpAdd	Lloh80, Lloh81
	.cfi_endproc
                                        ; -- End function
	.globl	_jsonDocumentDigest             ; -- Begin function jsonDocumentDigest
	.p2align	2
_jsonDocumentDigest:                    ; @jsonDocumentDigest
	.cfi_startproc
; %bb.0:
	mov	x1, #0                          ; =0x0
	mov	x2, #0                          ; =0x0
	b	_docVisit
	.cfi_endproc
                                        ; -- End function
	.p2align	2                               ; -- Begin function docVisit
_docVisit:                              ; @docVisit
	.cfi_startproc
; %bb.0:
	stp	x26, x25, [sp, #-80]!           ; 16-byte Folded Spill
	stp	x24, x23, [sp, #16]             ; 16-byte Folded Spill
	stp	x22, x21, [sp, #32]             ; 16-byte Folded Spill
	stp	x20, x19, [sp, #48]             ; 16-byte Folded Spill
	stp	x29, x30, [sp, #64]             ; 16-byte Folded Spill
	add	x29, sp, #64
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
	mov	x19, x0
	ldr	x22, [x0]
	mov	w8, #56                         ; =0x38
	madd	x8, x1, x8, x22
	ldr	x23, [x8]
	add	w9, w23, #1
	add	x10, x2, x2, lsl #8
	add	x9, x9, x10
	mov	x21, #36837                     ; =0x8fe5
	movk	x21, #4770, lsl #16
	movk	x21, #24369, lsl #32
	movk	x21, #35184, lsl #48
	umulh	x10, x9, x21
	lsr	x10, x10, #29
	mov	w11, #51719                     ; =0xca07
	movk	w11, #15258, lsl #16
	msub	x2, x10, x11, x9
	sub	x9, x23, #2
	cmp	x9, #2
	b.lo	LBB10_10
; %bb.1:
	sub	x9, x23, #4
	cmp	x9, #2
	b.hs	LBB10_14
; %bb.2:
	add	x20, x1, #1
	ldr	x24, [x8, #48]
	cmp	x20, x24
	b.hs	LBB10_16
; %bb.3:
	mov	w25, #56                        ; =0x38
	mov	w26, #51719                     ; =0xca07
	movk	w26, #15258, lsl #16
	b	LBB10_6
LBB10_4:                                ;   in Loop: Header=BB10_6 Depth=1
	add	x8, x2, x2, lsl #8
	umulh	x9, x8, x21
	lsr	x9, x9, #29
	msub	x2, x9, x26, x8
LBB10_5:                                ;   in Loop: Header=BB10_6 Depth=1
	mov	x0, x19
	mov	x1, x20
	bl	_docVisit
	mov	x2, x0
	madd	x8, x20, x25, x22
	ldr	x20, [x8, #48]
	cmp	x20, x24
	b.hs	LBB10_16
LBB10_6:                                ; =>This Loop Header: Depth=1
                                        ;     Child Loop BB10_9 Depth 2
	cmp	x23, #5
	b.ne	LBB10_5
; %bb.7:                                ;   in Loop: Header=BB10_6 Depth=1
	madd	x8, x20, x25, x22
	ldp	x9, x8, [x8, #32]
	subs	x8, x8, x9
	b.ls	LBB10_4
; %bb.8:                                ;   in Loop: Header=BB10_6 Depth=1
	ldr	x10, [x19, #24]
	add	x9, x10, x9
	cmp	x8, #4
	b.lo	LBB10_9
LdocNameFour:
	ldrb	w10, [x9], #1
	add	x11, x2, x2, lsl #8
	add	x2, x11, x10
	ldrb	w10, [x9], #1
	add	x11, x2, x2, lsl #8
	add	x2, x11, x10
	ldrb	w10, [x9], #1
	add	x11, x2, x2, lsl #8
	add	x2, x11, x10
	ldrb	w10, [x9], #1
	add	x11, x2, x2, lsl #8
	add	x2, x11, x10
	umulh	x11, x2, x21
	lsr	x11, x11, #29
	msub	x2, x11, x26, x2
	sub	x8, x8, #4
	cmp	x8, #4
	b.hs	LdocNameFour
	cbz	x8, LBB10_4
LBB10_9:                                ;   Parent Loop BB10_6 Depth=1
                                        ; =>  This Inner Loop Header: Depth=2
	ldrb	w10, [x9], #1
	add	x11, x2, x2, lsl #8
	add	x10, x11, x10
	umulh	x11, x10, x21
	lsr	x11, x11, #29
	msub	x2, x11, x26, x10
	subs	x8, x8, #1
	b.ne	LBB10_9
	b	LBB10_4
LBB10_10:
	ldp	x9, x8, [x8, #16]
	subs	x8, x8, x9
	b.ls	LBB10_13
; %bb.11:
	ldr	x10, [x19, #24]
	add	x9, x10, x9
	mov	w10, #51719                     ; =0xca07
	movk	w10, #15258, lsl #16
	cmp	x8, #4
	b.lo	LBB10_12
LdocTextFour:
	ldrb	w11, [x9], #1
	add	x12, x2, x2, lsl #8
	add	x2, x12, x11
	ldrb	w11, [x9], #1
	add	x12, x2, x2, lsl #8
	add	x2, x12, x11
	ldrb	w11, [x9], #1
	add	x12, x2, x2, lsl #8
	add	x2, x12, x11
	ldrb	w11, [x9], #1
	add	x12, x2, x2, lsl #8
	add	x2, x12, x11
	umulh	x12, x2, x21
	lsr	x12, x12, #29
	msub	x2, x12, x10, x2
	sub	x8, x8, #4
	cmp	x8, #4
	b.hs	LdocTextFour
	cbz	x8, LBB10_13
LBB10_12:                               ; =>This Inner Loop Header: Depth=1
	ldrb	w11, [x9], #1
	add	x12, x2, x2, lsl #8
	add	x11, x12, x11
	umulh	x12, x11, x21
	lsr	x12, x12, #29
	msub	x2, x12, x10, x11
	subs	x8, x8, #1
	b.ne	LBB10_12
LBB10_13:
	add	x8, x2, x2, lsl #8
	b	LBB10_17
LBB10_14:
	cmp	x23, #1
	b.ne	LBB10_18
; %bb.15:
	ldrb	w8, [x8, #8]
	add	x9, x2, x2, lsl #8
	add	x8, x9, x8
	b	LBB10_17
LBB10_16:
	add	x8, x2, x2, lsl #8
	add	x8, x8, #255
LBB10_17:
	umulh	x9, x8, x21
	lsr	x9, x9, #29
	mov	w10, #51719                     ; =0xca07
	movk	w10, #15258, lsl #16
	msub	x2, x9, x10, x8
LBB10_18:
	mov	x0, x2
	ldp	x29, x30, [sp, #64]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #48]             ; 16-byte Folded Reload
	ldp	x22, x21, [sp, #32]             ; 16-byte Folded Reload
	ldp	x24, x23, [sp, #16]             ; 16-byte Folded Reload
	ldp	x26, x25, [sp], #80             ; 16-byte Folded Reload
	ret
	.cfi_endproc
                                        ; -- End function
	.p2align	2                               ; -- Begin function jsonString
_jsonString:                            ; @jsonString
	.cfi_startproc
; %bb.0:
	sub	sp, sp, #112
	stp	x26, x25, [sp, #32]             ; 16-byte Folded Spill
	stp	x24, x23, [sp, #48]             ; 16-byte Folded Spill
	stp	x22, x21, [sp, #64]             ; 16-byte Folded Spill
	stp	x20, x19, [sp, #80]             ; 16-byte Folded Spill
	stp	x29, x30, [sp, #96]             ; 16-byte Folded Spill
	add	x29, sp, #96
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
	mov	x19, x0
	str	xzr, [sp, #24]
	ldp	x11, x8, [x0, #8]
	add	x10, x8, #1
	str	x10, [x0, #16]
	cmp	x10, x11
	b.hs	LBB11_60
; %bb.1:
	mov	x20, x1
	mov	w21, #1                         ; =0x1
	mov	x22, #8193                      ; =0x2001
	movk	x22, #1024, lsl #48
	mov	w23, #55296                     ; =0xd800
	mov	w24, #9216                      ; =0x2400
	movk	w24, #64672, lsl #16
	mov	w25, #56320                     ; =0xdc00
LBB11_2:                                ; =>This Inner Loop Header: Depth=1
	ldr	x9, [x19]
	add	x8, x10, #1
	str	x8, [x19, #16]
	ldrb	w14, [x9, x10]
	strb	w14, [sp, #23]
	cmp	w14, #34
	b.eq	LBB11_65
; %bb.3:                                ;   in Loop: Header=BB11_2 Depth=1
	cmp	w14, #31
	b.ls	LBB11_67
; %bb.4:                                ;   in Loop: Header=BB11_2 Depth=1
	cmp	w14, #92
	b.ne	LBB11_16
; %bb.5:                                ;   in Loop: Header=BB11_2 Depth=1
	cmp	x11, x8
	b.eq	LBB11_70
; %bb.6:                                ;   in Loop: Header=BB11_2 Depth=1
	add	x10, x10, #2
	str	x10, [x19, #16]
	ldrb	w8, [x9, x8]
	strb	w8, [sp, #23]
	cmp	w8, #101
	b.le	LBB11_19
; %bb.7:                                ;   in Loop: Header=BB11_2 Depth=1
	cmp	w8, #113
	b.le	LBB11_22
; %bb.8:                                ;   in Loop: Header=BB11_2 Depth=1
	cmp	w8, #114
	b.eq	LBB11_28
; %bb.9:                                ;   in Loop: Header=BB11_2 Depth=1
	cmp	w8, #116
	b.eq	LBB11_27
; %bb.10:                               ;   in Loop: Header=BB11_2 Depth=1
	cmp	w8, #117
	b.ne	LBB11_86
; %bb.11:                               ;   in Loop: Header=BB11_2 Depth=1
	add	x1, sp, #16
	mov	x0, x19
	bl	_jsonHex
	cbz	w0, LBB11_62
; %bb.12:                               ;   in Loop: Header=BB11_2 Depth=1
	ldr	w26, [sp, #16]
	and	w8, w26, #0xfffffc00
	cmp	w8, w23
	b.eq	LBB11_46
; %bb.13:                               ;   in Loop: Header=BB11_2 Depth=1
	cmp	w8, w25
	b.eq	LBB11_92
; %bb.14:                               ;   in Loop: Header=BB11_2 Depth=1
	cmp	w26, #127
	b.hi	LBB11_53
; %bb.15:                               ;   in Loop: Header=BB11_2 Depth=1
	strb	w26, [sp, #12]
	mov	w4, #1                          ; =0x1
	b	LBB11_57
LBB11_16:                               ;   in Loop: Header=BB11_2 Depth=1
	tbz	w14, #7, LBB11_31
; %bb.17:                               ;   in Loop: Header=BB11_2 Depth=1
	sub	w15, w14, #194
	cmp	w15, #30
	b.hs	LBB11_25
; %bb.18:                               ;   in Loop: Header=BB11_2 Depth=1
	mov	w16, #0                         ; =0x0
	mov	w12, #128                       ; =0x80
	mov	w17, #31                        ; =0x1f
	mov	w13, #1                         ; =0x1
	b	LBB11_34
LBB11_19:                               ;   in Loop: Header=BB11_2 Depth=1
	sub	w9, w8, #34
	cmp	w9, #58
	lsl	x9, x21, x9
	and	x9, x9, x22
	ccmp	x9, #0, #4, ls
	b.ne	LBB11_31
; %bb.20:                               ;   in Loop: Header=BB11_2 Depth=1
	cmp	w8, #98
	b.ne	LBB11_86
; %bb.21:                               ;   in Loop: Header=BB11_2 Depth=1
	mov	w8, #8                          ; =0x8
	b	LBB11_30
LBB11_22:                               ;   in Loop: Header=BB11_2 Depth=1
	cmp	w8, #102
	b.eq	LBB11_29
; %bb.23:                               ;   in Loop: Header=BB11_2 Depth=1
	cmp	w8, #110
	b.ne	LBB11_86
; %bb.24:                               ;   in Loop: Header=BB11_2 Depth=1
	mov	w8, #10                         ; =0xa
	b	LBB11_30
LBB11_25:                               ;   in Loop: Header=BB11_2 Depth=1
	and	w12, w14, #0xf0
	cmp	w12, #224
	b.ne	LBB11_32
; %bb.26:                               ;   in Loop: Header=BB11_2 Depth=1
	mov	w12, #2048                      ; =0x800
	mov	w16, #1                         ; =0x1
	mov	w17, #15                        ; =0xf
	mov	w13, #2                         ; =0x2
	b	LBB11_34
LBB11_27:                               ;   in Loop: Header=BB11_2 Depth=1
	mov	w8, #9                          ; =0x9
	b	LBB11_30
LBB11_28:                               ;   in Loop: Header=BB11_2 Depth=1
	mov	w8, #13                         ; =0xd
	b	LBB11_30
LBB11_29:                               ;   in Loop: Header=BB11_2 Depth=1
	mov	w8, #12                         ; =0xc
LBB11_30:                               ;   in Loop: Header=BB11_2 Depth=1
	strb	w8, [sp, #23]
LBB11_31:                               ;   in Loop: Header=BB11_2 Depth=1
	add	x2, sp, #24
	add	x3, sp, #23
	mov	x0, x19
	mov	x1, x20
	mov	w4, #1                          ; =0x1
	bl	_jsonBytes
	tbnz	w0, #0, LBB11_59
	b	LBB11_62
LBB11_32:                               ;   in Loop: Header=BB11_2 Depth=1
	sub	w12, w14, #240
	cmp	w12, #5
	b.hs	LBB11_89
; %bb.33:                               ;   in Loop: Header=BB11_2 Depth=1
	mov	w16, #0                         ; =0x0
	mov	w12, #65536                     ; =0x10000
	mov	w17, #7                         ; =0x7
	mov	w13, #3                         ; =0x3
LBB11_34:                               ;   in Loop: Header=BB11_2 Depth=1
	sub	x11, x11, x8
	cmp	x11, x13
	b.lo	LBB11_73
; %bb.35:                               ;   in Loop: Header=BB11_2 Depth=1
	add	x11, x10, #2
	str	x11, [x19, #16]
	ldrb	w1, [x9, x8]
	and	w0, w1, #0xc0
	cmp	w0, #128
	b.ne	LBB11_80
; %bb.36:                               ;   in Loop: Header=BB11_2 Depth=1
	and	w14, w17, w14
	lsl	w17, w14, #6
	mov	x0, x17
	bfxil	w0, w1, #0, #6
	cmp	w15, #30
	b.hs	LBB11_38
; %bb.37:                               ;   in Loop: Header=BB11_2 Depth=1
	mov	x10, x0
	b	LBB11_43
LBB11_38:                               ;   in Loop: Header=BB11_2 Depth=1
	add	x15, x10, #3
	str	x15, [x19, #16]
	ldrb	w11, [x9, x11]
	and	w14, w11, #0xc0
	cmp	w14, #128
	b.ne	LBB11_79
; %bb.39:                               ;   in Loop: Header=BB11_2 Depth=1
	lsl	w17, w0, #6
	mov	x14, x17
	bfxil	w14, w11, #0, #6
	tbz	w16, #0, LBB11_41
; %bb.40:                               ;   in Loop: Header=BB11_2 Depth=1
	mov	x10, x14
	mov	x14, x0
	mov	x11, x15
	b	LBB11_43
LBB11_41:                               ;   in Loop: Header=BB11_2 Depth=1
	add	x11, x10, #4
	str	x11, [x19, #16]
	ldrb	w15, [x9, x15]
	and	w10, w15, #0xc0
	cmp	w10, #128
	b.ne	LBB11_80
; %bb.42:                               ;   in Loop: Header=BB11_2 Depth=1
	lsl	w17, w14, #6
	mov	x10, x17
	bfxil	w10, w15, #0, #6
LBB11_43:                               ;   in Loop: Header=BB11_2 Depth=1
	cmp	w10, w12
	lsr	w10, w17, #16
	ccmp	w10, #16, #2, hs
	b.hi	LBB11_76
; %bb.44:                               ;   in Loop: Header=BB11_2 Depth=1
	and	w10, w14, #0x7fe0
	cmp	w10, #864
	b.eq	LBB11_76
; %bb.45:                               ;   in Loop: Header=BB11_2 Depth=1
	add	x8, x9, x8
	sub	x3, x8, #1
	add	x2, sp, #24
	add	x4, x13, #1
	b	LBB11_58
LBB11_46:                               ;   in Loop: Header=BB11_2 Depth=1
	ldp	x9, x8, [x19, #8]
	sub	x9, x9, x8
	cmp	x9, #2
	b.lo	LBB11_83
; %bb.47:                               ;   in Loop: Header=BB11_2 Depth=1
	ldr	x9, [x19]
	add	x9, x9, x8
	ldrb	w10, [x9]
	cmp	w10, #92
	b.ne	LBB11_83
; %bb.48:                               ;   in Loop: Header=BB11_2 Depth=1
	ldrb	w9, [x9, #1]
	cmp	w9, #117
	b.ne	LBB11_83
; %bb.49:                               ;   in Loop: Header=BB11_2 Depth=1
	add	x8, x8, #2
	str	x8, [x19, #16]
	add	x1, sp, #12
	mov	x0, x19
	bl	_jsonHex
	cbz	w0, LBB11_62
; %bb.50:                               ;   in Loop: Header=BB11_2 Depth=1
	ldr	w8, [sp, #12]
	sub	w9, w8, #14, lsl #12            ; =57344
	cmn	w9, #1025
	b.ls	LBB11_95
; %bb.51:                               ;   in Loop: Header=BB11_2 Depth=1
	add	w8, w8, w26, lsl #10
	add	w26, w8, w24
	str	w26, [sp, #16]
LBB11_52:                               ;   in Loop: Header=BB11_2 Depth=1
	lsr	w8, w26, #18
	orr	w8, w8, #0xf0
	strb	w8, [sp, #12]
	mov	w8, #128                        ; =0x80
	bfxil	w8, w26, #12, #6
	strb	w8, [sp, #13]
	mov	w8, #128                        ; =0x80
	bfxil	w8, w26, #6, #6
	strb	w8, [sp, #14]
	mov	w8, #128                        ; =0x80
	bfxil	w8, w26, #0, #6
	strb	w8, [sp, #15]
	mov	w4, #4                          ; =0x4
	b	LBB11_57
LBB11_53:                               ;   in Loop: Header=BB11_2 Depth=1
	cmp	w26, #2047
	b.hi	LBB11_55
; %bb.54:                               ;   in Loop: Header=BB11_2 Depth=1
	lsr	w8, w26, #6
	orr	w8, w8, #0xc0
	strb	w8, [sp, #12]
	mov	w8, #128                        ; =0x80
	bfxil	w8, w26, #0, #6
	strb	w8, [sp, #13]
	mov	w4, #2                          ; =0x2
	b	LBB11_57
LBB11_55:                               ;   in Loop: Header=BB11_2 Depth=1
	lsr	w8, w26, #16
	cbnz	w8, LBB11_52
; %bb.56:                               ;   in Loop: Header=BB11_2 Depth=1
	lsr	w8, w26, #12
	orr	w8, w8, #0xe0
	strb	w8, [sp, #12]
	mov	w8, #128                        ; =0x80
	bfxil	w8, w26, #6, #6
	strb	w8, [sp, #13]
	mov	w8, #128                        ; =0x80
	bfxil	w8, w26, #0, #6
	strb	w8, [sp, #14]
	mov	w4, #3                          ; =0x3
LBB11_57:                               ;   in Loop: Header=BB11_2 Depth=1
	add	x2, sp, #24
	add	x3, sp, #12
LBB11_58:                               ;   in Loop: Header=BB11_2 Depth=1
	mov	x0, x19
	mov	x1, x20
	bl	_jsonBytes
	tbz	w0, #0, LBB11_62
LBB11_59:                               ;   in Loop: Header=BB11_2 Depth=1
	ldp	x11, x10, [x19, #8]
	cmp	x10, x11
	b.lo	LBB11_2
LBB11_60:
	ldr	x8, [x19, #24]
	cbz	x8, LBB11_62
; %bb.61:
	ldr	x9, [x8, #8]
	cbz	x9, LBB11_63
LBB11_62:
	mov	w0, #0                          ; =0x0
	b	LBB11_66
LBB11_63:
	mov	w0, #0                          ; =0x0
	str	x10, [x8]
	ldr	x8, [x19, #24]
Lloh82:
	adrp	x9, l_.str.24@PAGE
Lloh83:
	add	x9, x9, l_.str.24@PAGEOFF
LBB11_64:
	str	x9, [x8, #8]
	b	LBB11_66
LBB11_65:
Lloh84:
	adrp	x3, l_.str.13@PAGE
Lloh85:
	add	x3, x3, l_.str.13@PAGEOFF
	add	x2, sp, #24
	mov	x0, x19
	mov	x1, x20
	mov	x4, #0                          ; =0x0
	bl	_jsonBytes
LBB11_66:
	ldp	x29, x30, [sp, #96]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #80]             ; 16-byte Folded Reload
	ldp	x22, x21, [sp, #64]             ; 16-byte Folded Reload
	ldp	x24, x23, [sp, #48]             ; 16-byte Folded Reload
	ldp	x26, x25, [sp, #32]             ; 16-byte Folded Reload
	add	sp, sp, #112
	ret
LBB11_67:
	ldr	x9, [x19, #24]
	cbz	x9, LBB11_62
; %bb.68:
	ldr	x10, [x9, #8]
	cbnz	x10, LBB11_62
; %bb.69:
	mov	w0, #0                          ; =0x0
	str	x8, [x9]
	ldr	x8, [x19, #24]
Lloh86:
	adrp	x9, l_.str.14@PAGE
Lloh87:
	add	x9, x9, l_.str.14@PAGEOFF
	b	LBB11_64
LBB11_70:
	ldr	x8, [x19, #24]
	cbz	x8, LBB11_62
; %bb.71:
	ldr	x9, [x8, #8]
	cbnz	x9, LBB11_62
; %bb.72:
	mov	w0, #0                          ; =0x0
	str	x11, [x8]
	ldr	x8, [x19, #24]
Lloh88:
	adrp	x9, l_.str.15@PAGE
Lloh89:
	add	x9, x9, l_.str.15@PAGEOFF
	b	LBB11_64
LBB11_73:
	ldr	x9, [x19, #24]
	cbz	x9, LBB11_62
; %bb.74:
	ldr	x10, [x9, #8]
	cbnz	x10, LBB11_62
; %bb.75:
	mov	w0, #0                          ; =0x0
	str	x8, [x9]
	ldr	x8, [x19, #24]
Lloh90:
	adrp	x9, l_.str.21@PAGE
Lloh91:
	add	x9, x9, l_.str.21@PAGEOFF
	b	LBB11_64
LBB11_76:
	ldr	x8, [x19, #24]
	cbz	x8, LBB11_62
; %bb.77:
	ldr	x9, [x8, #8]
	cbnz	x9, LBB11_62
; %bb.78:
	mov	w0, #0                          ; =0x0
	str	x11, [x8]
	ldr	x8, [x19, #24]
Lloh92:
	adrp	x9, l_.str.23@PAGE
Lloh93:
	add	x9, x9, l_.str.23@PAGEOFF
	b	LBB11_64
LBB11_79:
	mov	x11, x15
LBB11_80:
	ldr	x8, [x19, #24]
	cbz	x8, LBB11_62
; %bb.81:
	ldr	x9, [x8, #8]
	cbnz	x9, LBB11_62
; %bb.82:
	mov	w0, #0                          ; =0x0
	str	x11, [x8]
	ldr	x8, [x19, #24]
Lloh94:
	adrp	x9, l_.str.22@PAGE
Lloh95:
	add	x9, x9, l_.str.22@PAGEOFF
	b	LBB11_64
LBB11_83:
	ldr	x9, [x19, #24]
	cbz	x9, LBB11_62
; %bb.84:
	ldr	x10, [x9, #8]
	cbnz	x10, LBB11_62
; %bb.85:
	str	x8, [x9]
	ldr	x8, [x19, #24]
Lloh96:
	adrp	x9, l_.str.16@PAGE
Lloh97:
	add	x9, x9, l_.str.16@PAGEOFF
	b	LBB11_98
LBB11_86:
	ldr	x8, [x19, #24]
	cbz	x8, LBB11_62
; %bb.87:
	ldr	x9, [x8, #8]
	cbnz	x9, LBB11_62
; %bb.88:
	mov	w0, #0                          ; =0x0
	str	x10, [x8]
	ldr	x8, [x19, #24]
Lloh98:
	adrp	x9, l_.str.19@PAGE
Lloh99:
	add	x9, x9, l_.str.19@PAGEOFF
	b	LBB11_64
LBB11_89:
	ldr	x9, [x19, #24]
	cbz	x9, LBB11_62
; %bb.90:
	ldr	x10, [x9, #8]
	cbnz	x10, LBB11_62
; %bb.91:
	mov	w0, #0                          ; =0x0
	str	x8, [x9]
	ldr	x8, [x19, #24]
Lloh100:
	adrp	x9, l_.str.20@PAGE
Lloh101:
	add	x9, x9, l_.str.20@PAGEOFF
	b	LBB11_64
LBB11_92:
	ldr	x8, [x19, #24]
	cbz	x8, LBB11_62
; %bb.93:
	ldr	x9, [x8, #8]
	cbnz	x9, LBB11_62
; %bb.94:
	ldr	x9, [x19, #16]
	str	x9, [x8]
	ldr	x8, [x19, #24]
Lloh102:
	adrp	x9, l_.str.18@PAGE
Lloh103:
	add	x9, x9, l_.str.18@PAGEOFF
	b	LBB11_98
LBB11_95:
	ldr	x8, [x19, #24]
	cbz	x8, LBB11_62
; %bb.96:
	ldr	x9, [x8, #8]
	cbnz	x9, LBB11_62
; %bb.97:
	ldr	x9, [x19, #16]
	str	x9, [x8]
	ldr	x8, [x19, #24]
Lloh104:
	adrp	x9, l_.str.17@PAGE
Lloh105:
	add	x9, x9, l_.str.17@PAGEOFF
LBB11_98:
	str	x9, [x8, #8]
	mov	w0, #0                          ; =0x0
	b	LBB11_66
	.loh AdrpAdd	Lloh82, Lloh83
	.loh AdrpAdd	Lloh84, Lloh85
	.loh AdrpAdd	Lloh86, Lloh87
	.loh AdrpAdd	Lloh88, Lloh89
	.loh AdrpAdd	Lloh90, Lloh91
	.loh AdrpAdd	Lloh92, Lloh93
	.loh AdrpAdd	Lloh94, Lloh95
	.loh AdrpAdd	Lloh96, Lloh97
	.loh AdrpAdd	Lloh98, Lloh99
	.loh AdrpAdd	Lloh100, Lloh101
	.loh AdrpAdd	Lloh102, Lloh103
	.loh AdrpAdd	Lloh104, Lloh105
	.cfi_endproc
                                        ; -- End function
	.p2align	2                               ; -- Begin function jsonBytes
_jsonBytes:                             ; @jsonBytes
	.cfi_startproc
; %bb.0:
	stp	x24, x23, [sp, #-64]!           ; 16-byte Folded Spill
	stp	x22, x21, [sp, #16]             ; 16-byte Folded Spill
	stp	x20, x19, [sp, #32]             ; 16-byte Folded Spill
	stp	x29, x30, [sp, #48]             ; 16-byte Folded Spill
	add	x29, sp, #48
	.cfi_def_cfa w29, 16
	.cfi_offset w30, -8
	.cfi_offset w29, -16
	.cfi_offset w19, -24
	.cfi_offset w20, -32
	.cfi_offset w21, -40
	.cfi_offset w22, -48
	.cfi_offset w23, -56
	.cfi_offset w24, -64
	mov	x8, x0
	ldr	x10, [x1, #8]
	mov	x9, #-2                         ; =0xfffffffffffffffe
	sub	x9, x9, x4
	cmp	x10, x9
	b.ls	LBB12_4
; %bb.1:
	ldr	x9, [x8, #24]
	cbz	x9, LBB12_3
; %bb.2:
	ldr	x10, [x9, #8]
	cbz	x10, LBB12_8
LBB12_3:
	mov	w0, #0                          ; =0x0
	b	LBB12_14
LBB12_4:
	mov	x19, x4
	mov	x20, x1
	ldr	x0, [x1]
	add	x9, x4, x10
	add	x9, x9, #1
	ldr	x11, [x2]
	cmp	x9, x11
	b.ls	LBB12_13
; %bb.5:
	mov	w10, #8                         ; =0x8
	cmp	x11, #0
	csel	x21, x10, x11, eq
	cmp	x21, x9
	b.hs	LBB12_10
LBB12_6:                                ; =>This Inner Loop Header: Depth=1
	tbnz	x21, #63, LBB12_9
; %bb.7:                                ;   in Loop: Header=BB12_6 Depth=1
	lsl	x21, x21, #1
	cmp	x21, x9
	b.lo	LBB12_6
	b	LBB12_10
LBB12_8:
	mov	w0, #0                          ; =0x0
	ldr	x10, [x8, #16]
	str	x10, [x9]
	ldr	x8, [x8, #24]
Lloh106:
	adrp	x9, l_.str.25@PAGE
Lloh107:
	add	x9, x9, l_.str.25@PAGEOFF
	str	x9, [x8, #8]
	b	LBB12_14
LBB12_9:
	mov	x21, x9
LBB12_10:
	mov	x22, x2
	mov	x23, x3
	mov	x24, x8
	cbz	x0, LBB12_15
; %bb.11:
	mov	x1, x21
	bl	_realloc
	cbz	x0, LBB12_16
LBB12_12:
	mov	x3, x23
	str	x21, [x22]
	ldr	x10, [x20, #8]
LBB12_13:
	str	x0, [x20]
	add	x0, x0, x10
	mov	x1, x3
	mov	x2, x19
	bl	_memcpy
	ldp	x9, x8, [x20]
	add	x8, x8, x19
	str	x8, [x20, #8]
	strb	wzr, [x9, x8]
	mov	w0, #1                          ; =0x1
LBB12_14:
	ldp	x29, x30, [sp, #48]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #32]             ; 16-byte Folded Reload
	ldp	x22, x21, [sp, #16]             ; 16-byte Folded Reload
	ldp	x24, x23, [sp], #64             ; 16-byte Folded Reload
	ret
LBB12_15:
	mov	x0, x21
	bl	_malloc
	cbnz	x0, LBB12_12
LBB12_16:
	ldr	x8, [x24, #24]
	cbz	x8, LBB12_3
; %bb.17:
	ldr	x9, [x8, #8]
	cbnz	x9, LBB12_3
; %bb.18:
	mov	w0, #0                          ; =0x0
	ldr	x9, [x24, #16]
	str	x9, [x8]
	ldr	x8, [x24, #24]
Lloh108:
	adrp	x9, l_.str.31@PAGE
Lloh109:
	add	x9, x9, l_.str.31@PAGEOFF
	str	x9, [x8, #8]
	b	LBB12_14
	.loh AdrpAdd	Lloh106, Lloh107
	.loh AdrpAdd	Lloh108, Lloh109
	.cfi_endproc
                                        ; -- End function
	.p2align	2                               ; -- Begin function jsonHex
_jsonHex:                               ; @jsonHex
	.cfi_startproc
; %bb.0:
	str	wzr, [x1]
	ldp	x8, x9, [x0, #8]
	cmp	x9, x8
	b.eq	LBB13_22
; %bb.1:
	ldr	x10, [x0]
	add	x8, x9, #1
	str	x8, [x0, #16]
	ldrb	w9, [x10, x9]
	sub	w10, w9, #48
	cmp	w10, #10
	b.hs	LBB13_3
; %bb.2:
	mov	w8, #-48                        ; =0xffffffd0
	b	LBB13_7
LBB13_3:
	sub	w10, w9, #97
	cmp	w10, #6
	b.hs	LBB13_5
; %bb.4:
	mov	w8, #-87                        ; =0xffffffa9
	b	LBB13_7
LBB13_5:
	sub	w10, w9, #65
	cmp	w10, #6
	b.hs	LBB13_33
; %bb.6:
	mov	w8, #-55                        ; =0xffffffc9
LBB13_7:
	add	w8, w8, w9
	ldr	w9, [x1]
	orr	w8, w8, w9, lsl #4
	str	w8, [x1]
	ldp	x8, x9, [x0, #8]
	cmp	x9, x8
	b.eq	LBB13_22
; %bb.8:
	ldr	x10, [x0]
	add	x8, x9, #1
	str	x8, [x0, #16]
	ldrb	w9, [x10, x9]
	sub	w10, w9, #48
	cmp	w10, #10
	b.hs	LBB13_10
; %bb.9:
	mov	w8, #-48                        ; =0xffffffd0
	b	LBB13_14
LBB13_10:
	sub	w10, w9, #97
	cmp	w10, #6
	b.hs	LBB13_12
; %bb.11:
	mov	w8, #-87                        ; =0xffffffa9
	b	LBB13_14
LBB13_12:
	sub	w10, w9, #65
	cmp	w10, #5
	b.hi	LBB13_33
; %bb.13:
	mov	w8, #-55                        ; =0xffffffc9
LBB13_14:
	add	w8, w8, w9
	ldr	w9, [x1]
	orr	w8, w8, w9, lsl #4
	str	w8, [x1]
	ldp	x8, x9, [x0, #8]
	cmp	x9, x8
	b.eq	LBB13_22
; %bb.15:
	ldr	x10, [x0]
	add	x8, x9, #1
	str	x8, [x0, #16]
	ldrb	w9, [x10, x9]
	sub	w10, w9, #48
	cmp	w10, #10
	b.hs	LBB13_17
; %bb.16:
	mov	w8, #-48                        ; =0xffffffd0
	b	LBB13_21
LBB13_17:
	sub	w10, w9, #97
	cmp	w10, #6
	b.hs	LBB13_19
; %bb.18:
	mov	w8, #-87                        ; =0xffffffa9
	b	LBB13_21
LBB13_19:
	sub	w10, w9, #65
	cmp	w10, #5
	b.hi	LBB13_33
; %bb.20:
	mov	w8, #-55                        ; =0xffffffc9
LBB13_21:
	add	w8, w8, w9
	ldr	w9, [x1]
	orr	w8, w8, w9, lsl #4
	str	w8, [x1]
	ldp	x8, x9, [x0, #8]
	cmp	x9, x8
	b.ne	LBB13_26
LBB13_22:
	ldr	x8, [x0, #24]
	cbz	x8, LBB13_24
; %bb.23:
	ldr	x10, [x8, #8]
	cbz	x10, LBB13_25
LBB13_24:
	mov	w0, #0                          ; =0x0
	ret
LBB13_25:
	str	x9, [x8]
	ldr	x8, [x0, #24]
	mov	w0, #0                          ; =0x0
Lloh110:
	adrp	x9, l_.str.26@PAGE
Lloh111:
	add	x9, x9, l_.str.26@PAGEOFF
	str	x9, [x8, #8]
	ret
LBB13_26:
	ldr	x10, [x0]
	add	x8, x9, #1
	str	x8, [x0, #16]
	ldrb	w9, [x10, x9]
	sub	w10, w9, #48
	cmp	w10, #10
	b.hs	LBB13_28
; %bb.27:
	mov	w8, #-48                        ; =0xffffffd0
	b	LBB13_32
LBB13_28:
	sub	w10, w9, #97
	cmp	w10, #6
	b.hs	LBB13_30
; %bb.29:
	mov	w8, #-87                        ; =0xffffffa9
	b	LBB13_32
LBB13_30:
	sub	w10, w9, #65
	cmp	w10, #5
	b.hi	LBB13_33
; %bb.31:
	mov	w8, #-55                        ; =0xffffffc9
LBB13_32:
	add	w8, w8, w9
	ldr	w9, [x1]
	orr	w8, w8, w9, lsl #4
	str	w8, [x1]
	mov	w0, #1                          ; =0x1
	ret
LBB13_33:
	ldr	x9, [x0, #24]
	cbz	x9, LBB13_24
; %bb.34:
	ldr	x10, [x9, #8]
	cbnz	x10, LBB13_24
; %bb.35:
	str	x8, [x9]
	ldr	x8, [x0, #24]
	mov	w0, #0                          ; =0x0
Lloh112:
	adrp	x9, l_.str.27@PAGE
Lloh113:
	add	x9, x9, l_.str.27@PAGEOFF
	str	x9, [x8, #8]
	ret
	.loh AdrpAdd	Lloh110, Lloh111
	.loh AdrpAdd	Lloh112, Lloh113
	.cfi_endproc
                                        ; -- End function
	.p2align	2                               ; -- Begin function docString
_docString:                             ; @docString
	.cfi_startproc
; %bb.0:
	sub	sp, sp, #112
	stp	x28, x27, [sp, #16]             ; 16-byte Folded Spill
	stp	x26, x25, [sp, #32]             ; 16-byte Folded Spill
	stp	x24, x23, [sp, #48]             ; 16-byte Folded Spill
	stp	x22, x21, [sp, #64]             ; 16-byte Folded Spill
	stp	x20, x19, [sp, #80]             ; 16-byte Folded Spill
	stp	x29, x30, [sp, #96]             ; 16-byte Folded Spill
	add	x29, sp, #96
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
	mov	x20, x1
	mov	x19, x0
	ldr	x8, [x0, #16]
	add	x8, x8, #1
	mov	w21, #1                         ; =0x1
	str	x8, [x0, #16]
	mov	x22, #8193                      ; =0x2001
	movk	x22, #1024, lsl #48
	mov	w23, #56320                     ; =0xdc00
Lloh114:
	adrp	x24, l_.str.18@PAGE
Lloh115:
	add	x24, x24, l_.str.18@PAGEOFF
Lloh116:
	adrp	x26, l_.str.16@PAGE
Lloh117:
	add	x26, x26, l_.str.16@PAGEOFF
Lloh118:
	adrp	x28, l_.str.17@PAGE
Lloh119:
	add	x28, x28, l_.str.17@PAGEOFF
LBB14_1:                                ; =>This Inner Loop Header: Depth=1
	ldp	x13, x10, [x19, #8]
	cmp	x10, x13
	b.hs	LBB14_70
; %bb.2:                                ;   in Loop: Header=BB14_1 Depth=1
	ldr	x9, [x19]
	add	x8, x10, #1
	str	x8, [x19, #16]
	ldrb	w14, [x9, x10]
	strb	w14, [sp, #15]
	cmp	w14, #34
	b.eq	LBB14_73
; %bb.3:                                ;   in Loop: Header=BB14_1 Depth=1
	cmp	w14, #31
	b.ls	LBB14_74
; %bb.4:                                ;   in Loop: Header=BB14_1 Depth=1
	cmp	w14, #92
	b.ne	LBB14_22
; %bb.5:                                ;   in Loop: Header=BB14_1 Depth=1
	cmp	x13, x8
	b.eq	LBB14_77
; %bb.6:                                ;   in Loop: Header=BB14_1 Depth=1
	add	x10, x10, #2
	str	x10, [x19, #16]
	ldrb	w8, [x9, x8]
	strb	w8, [sp, #15]
	cmp	w8, #101
	b.le	LBB14_25
; %bb.7:                                ;   in Loop: Header=BB14_1 Depth=1
	cmp	w8, #113
	b.le	LBB14_28
; %bb.8:                                ;   in Loop: Header=BB14_1 Depth=1
	cmp	w8, #114
	b.eq	LBB14_34
; %bb.9:                                ;   in Loop: Header=BB14_1 Depth=1
	cmp	w8, #116
	b.eq	LBB14_33
; %bb.10:                               ;   in Loop: Header=BB14_1 Depth=1
	cmp	w8, #117
	b.ne	LBB14_93
; %bb.11:                               ;   in Loop: Header=BB14_1 Depth=1
	add	x1, sp, #8
	mov	x0, x19
	bl	_jsonHex
	cbz	w0, LBB14_61
; %bb.12:                               ;   in Loop: Header=BB14_1 Depth=1
	mov	w9, #55296                      ; =0xd800
	mov	w25, #9216                      ; =0x2400
	movk	w25, #64672, lsl #16
	ldr	w27, [sp, #8]
	and	w8, w27, #0xfffffc00
	cmp	w8, w23
	b.eq	LBB14_54
; %bb.13:                               ;   in Loop: Header=BB14_1 Depth=1
	cmp	w8, w9
	b.ne	LBB14_57
; %bb.14:                               ;   in Loop: Header=BB14_1 Depth=1
	ldp	x9, x8, [x19, #8]
	sub	x9, x9, x8
	cmp	x9, #2
	b.lo	LBB14_59
; %bb.15:                               ;   in Loop: Header=BB14_1 Depth=1
	ldr	x9, [x19]
	add	x9, x9, x8
	ldrb	w10, [x9]
	cmp	w10, #92
	b.ne	LBB14_59
; %bb.16:                               ;   in Loop: Header=BB14_1 Depth=1
	ldrb	w9, [x9, #1]
	cmp	w9, #117
	b.ne	LBB14_59
; %bb.17:                               ;   in Loop: Header=BB14_1 Depth=1
	add	x8, x8, #2
	str	x8, [x19, #16]
	add	x1, sp, #4
	mov	x0, x19
	bl	_jsonHex
	cbz	w0, LBB14_61
; %bb.18:                               ;   in Loop: Header=BB14_1 Depth=1
	ldr	w8, [sp, #4]
	sub	w9, w8, #14, lsl #12            ; =57344
	cmn	w9, #1025
	b.hi	LBB14_67
; %bb.19:                               ;   in Loop: Header=BB14_1 Depth=1
	ldr	x8, [x19, #24]
	cbz	x8, LBB14_61
; %bb.20:                               ;   in Loop: Header=BB14_1 Depth=1
	ldr	x9, [x8, #8]
	cbnz	x9, LBB14_61
; %bb.21:                               ;   in Loop: Header=BB14_1 Depth=1
	ldr	x9, [x19, #16]
	str	x9, [x8]
	ldr	x8, [x19, #24]
	str	x28, [x8, #8]
	b	LBB14_61
LBB14_22:                               ;   in Loop: Header=BB14_1 Depth=1
	tbz	w14, #7, LdocAscii
; %bb.23:                               ;   in Loop: Header=BB14_1 Depth=1
	sub	w15, w14, #194
	cmp	w15, #30
	b.hs	LBB14_31
; %bb.24:                               ;   in Loop: Header=BB14_1 Depth=1
	mov	w16, #0                         ; =0x0
	mov	w11, #128                       ; =0x80
	mov	w17, #31                        ; =0x1f
	mov	w12, #1                         ; =0x1
	b	LBB14_42
LBB14_25:                               ;   in Loop: Header=BB14_1 Depth=1
	sub	w9, w8, #34
	cmp	w9, #58
	lsl	x9, x21, x9
	and	x9, x9, x22
	ccmp	x9, #0, #4, ls
	b.ne	LBB14_37
; %bb.26:                               ;   in Loop: Header=BB14_1 Depth=1
	cmp	w8, #98
	b.ne	LBB14_93
; %bb.27:                               ;   in Loop: Header=BB14_1 Depth=1
	mov	w8, #8                          ; =0x8
	b	LBB14_36
LBB14_28:                               ;   in Loop: Header=BB14_1 Depth=1
	cmp	w8, #102
	b.eq	LBB14_35
; %bb.29:                               ;   in Loop: Header=BB14_1 Depth=1
	cmp	w8, #110
	b.ne	LBB14_93
; %bb.30:                               ;   in Loop: Header=BB14_1 Depth=1
	mov	w8, #10                         ; =0xa
	b	LBB14_36
LBB14_31:                               ;   in Loop: Header=BB14_1 Depth=1
	and	w11, w14, #0xf0
	cmp	w11, #224
	b.ne	LBB14_40
; %bb.32:                               ;   in Loop: Header=BB14_1 Depth=1
	mov	w11, #2048                      ; =0x800
	mov	w16, #1                         ; =0x1
	mov	w17, #15                        ; =0xf
	mov	w12, #2                         ; =0x2
	b	LBB14_42
LBB14_33:                               ;   in Loop: Header=BB14_1 Depth=1
	mov	w8, #9                          ; =0x9
	b	LBB14_36
LBB14_34:                               ;   in Loop: Header=BB14_1 Depth=1
	mov	w8, #13                         ; =0xd
	b	LBB14_36
LBB14_35:                               ;   in Loop: Header=BB14_1 Depth=1
	mov	w8, #12                         ; =0xc
LBB14_36:                               ;   in Loop: Header=BB14_1 Depth=1
	strb	w8, [sp, #15]
LBB14_37:                               ;   in Loop: Header=BB14_1 Depth=1
	add	x2, sp, #15
	mov	x0, x19
	mov	x1, x20
	mov	w3, #1                          ; =0x1
LBB14_38:                               ;   in Loop: Header=BB14_1 Depth=1
	bl	_docBytes
	eor	w8, w0, #0x1
LBB14_39:                               ;   in Loop: Header=BB14_1 Depth=1
	tbz	w8, #0, LBB14_1
	b	LBB14_89
LBB14_40:                               ;   in Loop: Header=BB14_1 Depth=1
	sub	w11, w14, #240
	cmp	w11, #5
	b.hs	LBB14_96
; %bb.41:                               ;   in Loop: Header=BB14_1 Depth=1
	mov	w16, #0                         ; =0x0
	mov	w11, #65536                     ; =0x10000
	mov	w17, #7                         ; =0x7
	mov	w12, #3                         ; =0x3
LBB14_42:                               ;   in Loop: Header=BB14_1 Depth=1
	sub	x13, x13, x8
	cmp	x13, x12
	b.lo	LBB14_80
; %bb.43:                               ;   in Loop: Header=BB14_1 Depth=1
	add	x13, x10, #2
	str	x13, [x19, #16]
	ldrb	w1, [x9, x8]
	and	w0, w1, #0xc0
	cmp	w0, #128
	b.ne	LBB14_87
; %bb.44:                               ;   in Loop: Header=BB14_1 Depth=1
	and	w14, w17, w14
	lsl	w17, w14, #6
	mov	x0, x17
	bfxil	w0, w1, #0, #6
	cmp	w15, #30
	b.hs	LBB14_46
; %bb.45:                               ;   in Loop: Header=BB14_1 Depth=1
	mov	x10, x0
	b	LBB14_51
LBB14_46:                               ;   in Loop: Header=BB14_1 Depth=1
	add	x15, x10, #3
	str	x15, [x19, #16]
	ldrb	w13, [x9, x13]
	and	w14, w13, #0xc0
	cmp	w14, #128
	b.ne	LBB14_86
; %bb.47:                               ;   in Loop: Header=BB14_1 Depth=1
	lsl	w17, w0, #6
	mov	x14, x17
	bfxil	w14, w13, #0, #6
	tbz	w16, #0, LBB14_49
; %bb.48:                               ;   in Loop: Header=BB14_1 Depth=1
	mov	x10, x14
	mov	x14, x0
	mov	x13, x15
	b	LBB14_51
LBB14_49:                               ;   in Loop: Header=BB14_1 Depth=1
	add	x13, x10, #4
	str	x13, [x19, #16]
	ldrb	w15, [x9, x15]
	and	w10, w15, #0xc0
	cmp	w10, #128
	b.ne	LBB14_87
; %bb.50:                               ;   in Loop: Header=BB14_1 Depth=1
	lsl	w17, w14, #6
	mov	x10, x17
	bfxil	w10, w15, #0, #6
LBB14_51:                               ;   in Loop: Header=BB14_1 Depth=1
	cmp	w10, w11
	lsr	w10, w17, #16
	ccmp	w10, #16, #2, hs
	b.hi	LBB14_83
; %bb.52:                               ;   in Loop: Header=BB14_1 Depth=1
	and	w10, w14, #0x7fe0
	cmp	w10, #864
	b.eq	LBB14_83
; %bb.53:                               ;   in Loop: Header=BB14_1 Depth=1
	add	x8, x9, x8
	sub	x2, x8, #1
	add	x3, x12, #1
	mov	x0, x19
	mov	x1, x20
	bl	_docBytes
	tbnz	w0, #0, LBB14_1
	b	LBB14_89
LBB14_54:                               ;   in Loop: Header=BB14_1 Depth=1
	ldr	x8, [x19, #24]
	cbz	x8, LBB14_61
; %bb.55:                               ;   in Loop: Header=BB14_1 Depth=1
	ldr	x9, [x8, #8]
	cbnz	x9, LBB14_61
; %bb.56:                               ;   in Loop: Header=BB14_1 Depth=1
	ldr	x9, [x19, #16]
	str	x9, [x8]
	ldr	x8, [x19, #24]
	str	x24, [x8, #8]
	mov	w8, #1                          ; =0x1
	b	LBB14_39
LBB14_57:                               ;   in Loop: Header=BB14_1 Depth=1
	cmp	w27, #127
	b.hi	LBB14_62
; %bb.58:                               ;   in Loop: Header=BB14_1 Depth=1
	strb	w27, [sp]
	mov	w3, #1                          ; =0x1
	b	LBB14_69
LBB14_59:                               ;   in Loop: Header=BB14_1 Depth=1
	ldr	x9, [x19, #24]
	cbz	x9, LBB14_61
; %bb.60:                               ;   in Loop: Header=BB14_1 Depth=1
	ldr	x10, [x9, #8]
	cbz	x10, LBB14_66
LBB14_61:                               ;   in Loop: Header=BB14_1 Depth=1
	mov	w8, #1                          ; =0x1
	b	LBB14_39
LBB14_62:                               ;   in Loop: Header=BB14_1 Depth=1
	cmp	w27, #2047
	b.hi	LBB14_64
; %bb.63:                               ;   in Loop: Header=BB14_1 Depth=1
	lsr	w8, w27, #6
	orr	w8, w8, #0xc0
	strb	w8, [sp]
	mov	w8, #128                        ; =0x80
	bfxil	w8, w27, #0, #6
	strb	w8, [sp, #1]
	mov	w3, #2                          ; =0x2
	b	LBB14_69
LBB14_64:                               ;   in Loop: Header=BB14_1 Depth=1
	lsr	w8, w27, #16
	cbnz	w8, LBB14_68
; %bb.65:                               ;   in Loop: Header=BB14_1 Depth=1
	lsr	w8, w27, #12
	orr	w8, w8, #0xe0
	strb	w8, [sp]
	mov	w8, #128                        ; =0x80
	bfxil	w8, w27, #6, #6
	strb	w8, [sp, #1]
	mov	w8, #128                        ; =0x80
	bfxil	w8, w27, #0, #6
	strb	w8, [sp, #2]
	mov	w3, #3                          ; =0x3
	b	LBB14_69
LBB14_66:                               ;   in Loop: Header=BB14_1 Depth=1
	str	x8, [x9]
	ldr	x8, [x19, #24]
	str	x26, [x8, #8]
	mov	w8, #1                          ; =0x1
	b	LBB14_39
LBB14_67:                               ;   in Loop: Header=BB14_1 Depth=1
	add	w8, w8, w27, lsl #10
	add	w27, w8, w25
	str	w27, [sp, #8]
LBB14_68:                               ;   in Loop: Header=BB14_1 Depth=1
	lsr	w8, w27, #18
	orr	w8, w8, #0xf0
	strb	w8, [sp]
	mov	w8, #128                        ; =0x80
	bfxil	w8, w27, #12, #6
	strb	w8, [sp, #1]
	mov	w8, #128                        ; =0x80
	bfxil	w8, w27, #6, #6
	strb	w8, [sp, #2]
	mov	w8, #128                        ; =0x80
	bfxil	w8, w27, #0, #6
	strb	w8, [sp, #3]
	mov	w3, #4                          ; =0x4
LBB14_69:                               ;   in Loop: Header=BB14_1 Depth=1
	mov	x2, sp
	mov	x0, x19
	mov	x1, x20
	b	LBB14_38
LBB14_70:
	ldr	x8, [x19, #24]
	cbz	x8, LBB14_89
; %bb.71:
	ldr	x9, [x8, #8]
	cbnz	x9, LBB14_89
; %bb.72:
	mov	w0, #0                          ; =0x0
	str	x10, [x8]
	ldr	x8, [x19, #24]
Lloh120:
	adrp	x9, l_.str.24@PAGE
Lloh121:
	add	x9, x9, l_.str.24@PAGEOFF
	b	LBB14_92
LBB14_73:
Lloh122:
	adrp	x2, l_.str.13@PAGE
Lloh123:
	add	x2, x2, l_.str.13@PAGEOFF
	mov	x0, x19
	mov	x1, x20
	mov	x3, #0                          ; =0x0
	bl	_docBytes
	b	LBB14_90
LBB14_74:
	ldr	x9, [x19, #24]
	cbz	x9, LBB14_89
; %bb.75:
	ldr	x10, [x9, #8]
	cbnz	x10, LBB14_89
; %bb.76:
	mov	w0, #0                          ; =0x0
	str	x8, [x9]
	ldr	x8, [x19, #24]
Lloh124:
	adrp	x9, l_.str.14@PAGE
Lloh125:
	add	x9, x9, l_.str.14@PAGEOFF
	b	LBB14_92
LBB14_77:
	ldr	x8, [x19, #24]
	cbz	x8, LBB14_89
; %bb.78:
	ldr	x9, [x8, #8]
	cbnz	x9, LBB14_89
; %bb.79:
	mov	w0, #0                          ; =0x0
	str	x13, [x8]
	ldr	x8, [x19, #24]
Lloh126:
	adrp	x9, l_.str.15@PAGE
Lloh127:
	add	x9, x9, l_.str.15@PAGEOFF
	b	LBB14_92
LBB14_80:
	ldr	x9, [x19, #24]
	cbz	x9, LBB14_89
; %bb.81:
	ldr	x10, [x9, #8]
	cbnz	x10, LBB14_89
; %bb.82:
	mov	w0, #0                          ; =0x0
	str	x8, [x9]
	ldr	x8, [x19, #24]
Lloh128:
	adrp	x9, l_.str.21@PAGE
Lloh129:
	add	x9, x9, l_.str.21@PAGEOFF
	b	LBB14_92
LBB14_83:
	ldr	x8, [x19, #24]
	cbz	x8, LBB14_89
; %bb.84:
	ldr	x9, [x8, #8]
	cbnz	x9, LBB14_89
; %bb.85:
	mov	w0, #0                          ; =0x0
	str	x13, [x8]
	ldr	x8, [x19, #24]
Lloh130:
	adrp	x9, l_.str.23@PAGE
Lloh131:
	add	x9, x9, l_.str.23@PAGEOFF
	b	LBB14_92
LBB14_86:
	mov	x13, x15
LBB14_87:
	ldr	x8, [x19, #24]
	cbz	x8, LBB14_89
; %bb.88:
	ldr	x9, [x8, #8]
	cbz	x9, LBB14_91
LBB14_89:
	mov	w0, #0                          ; =0x0
LBB14_90:
	ldp	x29, x30, [sp, #96]             ; 16-byte Folded Reload
	ldp	x20, x19, [sp, #80]             ; 16-byte Folded Reload
	ldp	x22, x21, [sp, #64]             ; 16-byte Folded Reload
	ldp	x24, x23, [sp, #48]             ; 16-byte Folded Reload
	ldp	x26, x25, [sp, #32]             ; 16-byte Folded Reload
	ldp	x28, x27, [sp, #16]             ; 16-byte Folded Reload
	add	sp, sp, #112
	ret
LBB14_91:
	mov	w0, #0                          ; =0x0
	str	x13, [x8]
	ldr	x8, [x19, #24]
Lloh132:
	adrp	x9, l_.str.22@PAGE
Lloh133:
	add	x9, x9, l_.str.22@PAGEOFF
LBB14_92:
	str	x9, [x8, #8]
	b	LBB14_90
LBB14_93:
	ldr	x8, [x19, #24]
	cbz	x8, LBB14_89
; %bb.94:
	ldr	x9, [x8, #8]
	cbnz	x9, LBB14_89
; %bb.95:
	mov	w0, #0                          ; =0x0
	str	x10, [x8]
	ldr	x8, [x19, #24]
Lloh134:
	adrp	x9, l_.str.19@PAGE
Lloh135:
	add	x9, x9, l_.str.19@PAGEOFF
	b	LBB14_92
LBB14_96:
	ldr	x9, [x19, #24]
	cbz	x9, LBB14_89
; %bb.97:
	ldr	x10, [x9, #8]
	cbnz	x10, LBB14_89
; %bb.98:
	mov	w0, #0                          ; =0x0
	str	x8, [x9]
	ldr	x8, [x19, #24]
Lloh136:
	adrp	x9, l_.str.20@PAGE
Lloh137:
	add	x9, x9, l_.str.20@PAGEOFF
	b	LBB14_92
	.loh AdrpAdd	Lloh118, Lloh119
	.loh AdrpAdd	Lloh116, Lloh117
// Append ordinary ASCII within the current capacity, preserving growth points.
LdocAscii:
	ldp	x11, x12, [x20, #32]
	cmp	x11, x12
	b.hs	LBB14_37
	ldr	x15, [x20, #24]
LdocAsciiLoop:
	strb	w14, [x15, x11]
	add	x11, x11, #1
	cmp	x8, x13
	b.hs	LdocAsciiDone
	cmp	x11, x12
	b.hs	LdocAsciiDone
	ldrb	w14, [x9, x8]
	sub	w16, w14, #32
	cmp	w16, #96
	b.hs	LdocAsciiDone
	cmp	w14, #34
	b.eq	LdocAsciiDone
	cmp	w14, #92
	b.eq	LdocAsciiDone
	add	x8, x8, #1
	b	LdocAsciiLoop
LdocAsciiDone:
	str	x11, [x20, #32]
	str	x8, [x19, #16]
	b	LBB14_1
	.loh AdrpAdd	Lloh114, Lloh115
	.loh AdrpAdd	Lloh120, Lloh121
	.loh AdrpAdd	Lloh122, Lloh123
	.loh AdrpAdd	Lloh124, Lloh125
	.loh AdrpAdd	Lloh126, Lloh127
	.loh AdrpAdd	Lloh128, Lloh129
	.loh AdrpAdd	Lloh130, Lloh131
	.loh AdrpAdd	Lloh132, Lloh133
	.loh AdrpAdd	Lloh134, Lloh135
	.loh AdrpAdd	Lloh136, Lloh137
	.cfi_endproc
                                        ; -- End function
	.section	__TEXT,__cstring,cstring_literals
l_.str:                                 ; @.str
	.asciz	"Null input"

l_.str.1:                               ; @.str.1
	.asciz	"Trailing input"

l_.str.2:                               ; @.str.2
	.asciz	"Expected JSON value"

l_.str.3:                               ; @.str.3
	.asciz	"JSON nesting depth exceeded"

l_.str.4:                               ; @.str.4
	.asciz	"Expected object key"

l_.str.5:                               ; @.str.5
	.asciz	"Expected colon"

l_.str.6:                               ; @.str.6
	.asciz	"Unclosed container"

l_.str.7:                               ; @.str.7
	.asciz	"Expected comma or closing delimiter"

l_.str.8:                               ; @.str.8
	.asciz	"null"

l_.str.9:                               ; @.str.9
	.asciz	"true"

l_.str.10:                              ; @.str.10
	.asciz	"false"

l_.str.11:                              ; @.str.11
	.asciz	"Invalid JSON value"

l_.str.12:                              ; @.str.12
	.asciz	"Invalid literal"

l_.str.13:                              ; @.str.13
	.space	1

l_.str.14:                              ; @.str.14
	.asciz	"Control byte in string"

l_.str.15:                              ; @.str.15
	.asciz	"Short escape"

l_.str.16:                              ; @.str.16
	.asciz	"Missing low surrogate"

l_.str.17:                              ; @.str.17
	.asciz	"Invalid low surrogate"

l_.str.18:                              ; @.str.18
	.asciz	"Unpaired low surrogate"

l_.str.19:                              ; @.str.19
	.asciz	"Invalid escape"

l_.str.20:                              ; @.str.20
	.asciz	"Invalid UTF-8 leading byte"

l_.str.21:                              ; @.str.21
	.asciz	"Short UTF-8 sequence"

l_.str.22:                              ; @.str.22
	.asciz	"Invalid UTF-8 continuation"

l_.str.23:                              ; @.str.23
	.asciz	"Invalid UTF-8 scalar"

l_.str.24:                              ; @.str.24
	.asciz	"Unterminated string"

l_.str.25:                              ; @.str.25
	.asciz	"Allocation overflow"

l_.str.26:                              ; @.str.26
	.asciz	"Short Unicode escape"

l_.str.27:                              ; @.str.27
	.asciz	"Invalid Unicode escape"

l_.str.28:                              ; @.str.28
	.asciz	"Expected number digit"

l_.str.29:                              ; @.str.29
	.asciz	"Expected fraction digit"

l_.str.30:                              ; @.str.30
	.asciz	"Expected exponent digit"

l_.str.31:                              ; @.str.31
	.asciz	"Out of memory"

l_.str.32:                              ; @.str.32
	.asciz	"Byte pool overflow"

l_.str.33:                              ; @.str.33
	.asciz	"Node pool overflow"

.subsections_via_symbols
