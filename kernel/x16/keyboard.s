		;; For emacs: -*- MODE: asm; tab-width: 4; -*-

		;; Commander X16 keyboard
		;;
		;; The keyboard is connected to a microcontroller on the I2C bus.
		;; The KERNAL fetches and decodes the key codes in its own IRQ
		;; handler. So call that one from here and then ask for a key.

.global kernal_irq

kernal_irq:	.word 0				; KERNAL's IRQ handler (set by x16/reset.s)
_key:		.byte 0
_modifiers:	.byte 0

		;; (the KERNAL does all the decoding and has its own lock keys)
locktab:
_keytab_normal:
_keytab_shift:

		;; function keys F1-F8, in the order of their codes ($85-$8c)
		;; F1-F6 switch to console 1-6, F7/F8 to the previous/next one
_fkeytab:	.byte $f1,$f3,$f5,$df,$f2,$f4,$f6,$f0

		;; other keys, pairs of KERNAL code and LNG code
_keymap:
		.byte $0d,$0a			; return
		.byte $8d,$0a			; shift+return
		.byte $14,$08			; backspace
		.byte $19,$7f			; delete (the character under the cursor)
		.byte $91,$81			; cursor up
		.byte $11,$82			; cursor down
		.byte $1d,$83			; cursor right
		.byte $9d,$84			; cursor left
		.byte $82,$02			; page up = CTRL+b
_keymap_end:

keyb_scan:
		;; (called by the system 64 times per second, IRQ is disabled)

		jsr  beep_tick

		lda  kernal_busy
		beq  +
		rts						; the KERNAL is in use (see iec_kernal.s)

	+	ldx  #KZP_SIZE-1
	-	lda  KZP,x
		sta  KZP_TASK,x
		lda  KZP_KERNAL,x
		sta  KZP,x
		dex
		bpl  -

		;; the KERNAL's handler ends with pulling Y,X,A and "rti"
		lda  #>_kernal_done
		pha
		lda  #<_kernal_done
		pha
		php
		pha
		pha
		pha
		jmp  (kernal_irq)

_kernal_done:
		jsr  KERNAL_GETIN
		sta  _key
		jsr  KERNAL_MODIFIERS
		sta  _modifiers

		ldx  #KZP_SIZE-1
	-	lda  KZP,x
		sta  KZP_KERNAL,x
		lda  KZP_TASK,x
		sta  KZP,x
		dex
		bpl  -

		lda  _key
		bne  +
		rts						; no key

		;; "page down" and "end" have the same codes as CTRL+b and CTRL+d
	+	cmp  #$02
		beq  +
		cmp  #$04
		bne  +++
	+	tax
		lda  _modifiers
		and  #4
		bne  +					; CTRL is pressed
		cpx  #$02
		beq  _pgdn
		ldx  #$05				; end = CTRL+e
		SKIP_WORD
_pgdn:	ldx  #$06				; page down = CTRL+f
	+	txa

	+	cmp  #$85
		bcc  +
		cmp  #$8d
		bcs  +
		sbc  #$85-1				; (c=0)
		tax
		lda  _fkeytab,x
		jmp  _addkey

	+	ldx  #_keymap_end-_keymap-2
	-	cmp  _keymap,x
		beq  +
		dex
		dex
		bpl  -
		cmp  #$80				; ignore keys without ASCII code
		bcc  ++
		rts

	+	lda  _keymap+1,x
	+	jmp  _addkey
