		;; For emacs: -*- MODE: asm; tab-width: 4; -*-

		;; beep with the PSG of VERA (same sound as the X16 KERNAL makes)
		;; uses the last of the 16 voices

		.global beep_tick

#define PSG_VOICE	$f9fc		; VRAM $1f9c0 + 15*4
#define BEEP_TICKS	5			; duration in 1/64s
#define BEEP_PSG	1181		; 440Hz

beep:
		php
		sei
		lda  #BEEP_TICKS
		sta  _beep_count
		lda  #$ff				; left+right, maximum volume
		jsr  _set_voice
		plp
		rts

		;; switch sound off after some time
		;; (called by the system 64 times per second, IRQ is disabled)
beep_tick:
		lda  _beep_count
		beq  +
		dec  _beep_count
		bne  +
		lda  #0
		beq  _set_voice
	+	rts

		;; The console driver might have been interrupted, so the address
		;; registers must be restored.
_set_voice:
		sta  _volume
		lda  VERA_CTRL
		pha
		lda  #0
		sta  VERA_CTRL			; select port 0
		lda  VERA_ADDR_L
		pha
		lda  VERA_ADDR_M
		pha
		lda  VERA_ADDR_H
		pha
		lda  #<PSG_VOICE
		sta  VERA_ADDR_L
		lda  #>PSG_VOICE
		sta  VERA_ADDR_M
		lda  #$11
		sta  VERA_ADDR_H
		lda  #<BEEP_PSG
		sta  VERA_DATA0
		lda  #>BEEP_PSG
		sta  VERA_DATA0
		lda  _volume
		sta  VERA_DATA0
		lda  #$3f				; pulse, 50%
		sta  VERA_DATA0
		pla
		sta  VERA_ADDR_H
		pla
		sta  VERA_ADDR_M
		pla
		sta  VERA_ADDR_L
		pla
		sta  VERA_CTRL
		rts

_beep_count:	.byte 0
_volume:		.byte 0
