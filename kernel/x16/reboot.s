		;; leave LUnix, reset the X16

reboot:
		sei
		lda  #$7f
		sta  VIA1_IER			; no more timer interrupts
		lda  #0
		sta  1					; switch to KERNAL ROM
		jmp  ($fffc)
