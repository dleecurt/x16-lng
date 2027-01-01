		;; For emacs: -*- MODE: asm; tab-width: 4; -*-

		;; IRQ entry (replaces "irq_handler" of tasksw.s)
		;;
		;; The KERNAL's IRQ code has already saved the ROM bank, has put a
		;; faked interrupt frame on the stack, pushed A, X and Y and then
		;; jumps through KERNAL_CINV. The stack looks as if LNG had been
		;; called by the CPU directly. The final "rti" returns to the
		;; KERNAL, which restores the ROM bank and does the real "rti".
		;; BRK is passed to brk_handler by the KERNAL.

irq_handler:
		lda  VIA1_IFR
		and  #VIA_T1_FLAG
		bne  +

		;; not our timer, should not happen, try to get rid of it
		lda  #$0f
		sta  VERA_ISR
		bne  _leave_irq

	+	lda  VIA1_T1CL			; acknowledge timer interrupt
		lda  _half_tick
		eor  #$ff
		sta  _half_tick
		bne  _leave_irq			; 128Hz -> 64Hz
		lda  #1
		sta  _tick				; tell _checktimer about it
		bne  irq_handler_2

_leave_irq:
		pla
		tay
		pla
		tax
		pla
		rti

_half_tick:	.byte 0
_tick:		.byte 0
