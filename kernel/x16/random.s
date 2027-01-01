		;; function:	update_random
		;; Update random number generator
		;; < nothing
		;; > nothing

		;; (don't touch the low bytes of the timers, reading them
		;;  clears the interrupt flags)

		lda  lastrnd
		adc  VIA1_T1CH
		adc  VIA1_T2CH
		adc  VERA_SCANLINE
		sta  lastrnd
		rts
