		;; For emacs: -*- MODE: asm; tab-width: 4; -*-

		;; console driver for VERA (initialisation part)
		;; x16/reset.s has already selected the 80x60 mode and the ISO
		;; character set

#include <console.h>

		;; Note:
		;;  the variables exported by vera_console.s
		;; get a "lkf_" prefix in here !

console_init:
		lda  #MAX_CONSOLES
		sta  lk_consmax
		lda  #0					; initialize fs_cons stuff
		sta  usage_map
		sta  usage_count

		sta  VERA_CTRL
		sta  VERA_L1_HSCRL_L
		sta  VERA_L1_HSCRL_H
		lda  #%01100000			; 128x64 cells, 16 colors, 1 bit per pixel
		sta  VERA_L1_CONFIG

		lda  #MAX_CONSOLES
		sta  current_output		; no console is swapped in
		ldx  #MAX_CONSOLES-1
	-	txa
		pha
		jsr  lkf_cons_select	; clear all consoles
		jsr  lkf_cons_clear
		jsr  lkf_cons_showcsr
		pla
		tax
		dex
		bpl  -

		lda  #1
		jsr  lkf_console_toggle	; show the first one

		;; print startup message
		ldx  #0
	-	lda  start_text,x
		beq  +
		jsr  lkf_printk
		inx
		bne  -

	+	rts

start_text:
		.text "VERA consoles (v0.1), 6x 80x60",$0a,0
