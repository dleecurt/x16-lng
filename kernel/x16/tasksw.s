		;; For emacs: -*- MODE: asm; tab-width: 4; -*-

		;; add CPU time spent to task's time
		;;  5 bytes, counted in us as on the C64 (timer 2 counts 1/8us)

		lda  lk_ipid
		bmi  _idle				; skip next, if we're idle

		;; timer 2 has been started with $ffff. It may have underrun
		;; once since then (up to 125000 cycles from tick to tick), the
		;; flag is used as bit 16.

		lda  VIA1_IFR
		and  #VIA_T2_FLAG
		cmp  #VIA_T2_FLAG		; -> carry
		php
	-	ldx  VIA1_T2CH
		lda  VIA1_T2CL
		cpx  VIA1_T2CH
		bne  -
		eor  #$ff
		sta  irqzp
		txa
		eor  #$ff
		plp
		ror  a					; 17bit / 8
		ror  irqzp
		lsr  a
		ror  irqzp
		lsr  a
		sta  irqzp+1
		ror  irqzp

		ldy  #tsp_time
		clc
		lda  (lk_tsp),y
		adc  irqzp
		sta  (lk_tsp),y			; add to time0
		iny
		lda  (lk_tsp),y
		adc  irqzp+1
		sta  (lk_tsp),y			; add to time1
		ldx  #3
	-	bcc  +
		iny
		lda  (lk_tsp),y
		adc  #0
		sta  (lk_tsp),y			; increase time2,3,4
		dex
		bne  -

	+	dec  lk_timer
		beq  do_taskswitch		; end of time slice, so switch

_checktimer:
		;; look for a timer tick (set by irqentry.s)
		lda  _tick
		beq  +++				; no timer IRQ, then return to user task
		lda  #0
		sta  _tick

		inc  lk_systic			; system ticks (overflow after 72.8h)
		bne  +
		inc  lk_systic+1		; (nearly counts seconds/4)
		bne  +
		inc  lk_systic+2
	+	inc  lk_sleepcnt		; time to wakeup a sleeping task ?
		bne  +					; (not jet)
		inc  lk_sleepcnt+1
		bne  +					; (not jet)
		jsr  _wakeup			; Yes!
	+

_irq_jobptr:
		bit  $ffff				; placeholder for up to 3 IRQ routines
		bit  $ffff				; all called once every 1/64 second
		bit  $ffff

	+	lda  #$ff
		sta  VIA1_T2CL			; restart timer 2
		sta  VIA1_T2CH
		pla
		SETMEMCONF				; switch to task's memory configuration
		pla
		tay
		pla
		tax
		pla
		rti

_irq_alertptr:
		bit  $ffff				; (the X16 has no alarm interrupt)

;_idle is here
