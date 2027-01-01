;// 6522 VIA #1 of the Commander X16
;// The X16 KERNAL uses its ports (I2C, serial bus, game controllers) and,
;// for serial bus transfers only, timer 2. Timer 1 is free.

#ifndef _VIA_H
#define _VIA_H

#define VIA1_T1CL	$9f04	; reading this acknowledges the timer 1 IRQ
#define VIA1_T1CH	$9f05
#define VIA1_T2CL	$9f08	; reading this clears the timer 2 flag
#define VIA1_T2CH	$9f09
#define VIA1_ACR	$9f0b	; auxiliary control (timer modes)
#define VIA1_IFR	$9f0d	; interrupt flags
#define VIA1_IER	$9f0e	; interrupt enable

#define VIA_T1_FLAG	%01000000
#define VIA_T2_FLAG	%00100000

#endif
