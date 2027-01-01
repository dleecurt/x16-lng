		;; there is no access to the serial bus yet, every device is
		;; reported as "not present" (c=1 from read_port)
		;; disc access will be done by the KERNAL

		io_port   equ VIA1_IFR	; (only read, and never reached)

#define to_1ms     60
#define to_256us   15

#begindef DELAY_10us
		nop
#enddef

#begindef RECEIVE_BIT(destination)
		ror  destination
#enddef

read_port:
		lda  #$ff
		sec
DATA_lo:
DATA_hi:
CLOCK_lo:
CLOCK_hi:
ATN_lo:
ATN_hi:
delay_1ms:
delay_50us:
		rts

attention:
		sei
		rts

wait_data_hi_to:
wait_clock_hi_to:
		sec
		lda  #$ff
		rts
