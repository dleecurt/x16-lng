		;; no calibration needed, all X16 run at 8MHz
		;;  delay = value*5+26 cycles = 50us = 400 cycles -> value = 75

		ldx  #<($10000 - 75)
		ldy  #>($10000 - 75)
		stx  lkf_delay_calib_lo
		sty  lkf_delay_calib_hi
