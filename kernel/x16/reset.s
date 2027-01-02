		;; started from BASIC, take over the machine

		lda  #0
		sta  1					; KERNAL instead of BASIC ROM

		;; 80x60 text, ISO (ASCII) character set and keyboard codes

		clc						; (c=0, set mode)
		lda  #0
		jsr  KERNAL_SCREEN_MODE
		lda  #$0f
		jsr  KERNAL_CHROUT

		;; disable all interrupt sources

		lda  #0
		sta  VERA_CTRL
		sta  VERA_IEN
		lda  #$0f
		sta  VERA_ISR
		lda  #$7f
		sta  VIA1_IER

		;; the interrupt handler of the KERNAL is still needed
		;; (see x16/keyboard.s)

		lda  KERNAL_CINV
		sta  lkf_kernal_irq
		lda  KERNAL_CINV+1
		sta  lkf_kernal_irq+1

		;; the KERNAL has no call to clear the status byte, so get its
		;; address out of READST ("jmp readst", "lda status")

		lda  $ffb8
		sta  tmpzp
		lda  $ffb9
		sta  tmpzp+1
		ldy  #0
		lda  (tmpzp),y
		cmp  #$ad
		bne  +
		iny
		lda  (tmpzp),y
		sta  lkf_kernal_status+1
		iny
		lda  (tmpzp),y
		sta  lkf_kernal_status+2
	+
		;; save the zeropage of the KERNAL

		ldx  #KZP_SIZE-1
	-	lda  KZP,x
		sta  KZP_KERNAL,x
		dex
		bpl  -

		sec						; number of RAM banks
		jsr  KERNAL_MEMTOP
		jsr  lkf_bank_init

		;; switch to LUnix' memory configuration

		lda  #MEMCONF_SYS
		SETMEMCONF

		lda  #larch_x16
		sta  lk_archtype
