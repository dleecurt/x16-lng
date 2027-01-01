		;; init system interrupt
		;;
		;; 1/64s are 125000 cycles, too much for a 16bit timer. So timer 1
		;; runs at 128Hz and irqentry.s ignores every second interrupt.
		;; Timer 2 measures the time spent in a task (see tasksw.s).

		lda  VIA1_ACR
		and  #%00011111
		ora  #%01000000			; timer 1 continuous, timer 2 one-shot
		sta  VIA1_ACR
		lda  #<62498			; (period is value+2 = 8MHz/128)
		sta  VIA1_T1CL
		lda  #>62498
		sta  VIA1_T1CH
		lda  #$ff
		sta  VIA1_T2CL
		sta  VIA1_T2CH
		lda  #$80|VIA_T1_FLAG
		sta  VIA1_IER			; enable timer 1 interrupt
