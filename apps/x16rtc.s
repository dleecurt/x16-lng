;   x16rtc - Date and time functions for the real time clock of the
;            Commander X16 (MCP7940N, on the I2C bus)
;
;   derived from ciartc
;   Copyright (C) 2000 Alexander Bluhm <mam96ehy@studserv.uni-leipzig.de>
;
;   This program is free software; you can redistribute it and/or modify
;   it under the terms of the GNU General Public License as published by
;   the Free Software Foundation; either version 2 of the License, or
;   (at your option) any later version.
;
;   This program is distributed in the hope that it will be useful,
;   but WITHOUT ANY WARRANTY; without even the implied warranty of
;   MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;   GNU General Public License for more details.
;
;   You should have received a copy of the GNU General Public License
;   along with this program; if not, write to the Free Software
;   Foundation, Inc., 59 Temple Place, Suite 330, Boston, MA  02111-1307  USA

; The clock keeps date, time and weekday (Monday is 1 and Sunday 7) on its
; own, also while the X16 is switched off. The years are 2000-2099, the
; century can't be set. The timezone is just stored in here and is lost, when
; the system is restarted.

#include <system.h>
#include <jumptab.h>
#include <stdio.h>
#include <kerrors.h>
#include <config.h>
#include MACHINE_H

start_of_code:
		.byte >LNG_MAGIC, <LNG_MAGIC
		.byte >LNG_VERSION_RES, <LNG_VERSION_RES
		.word 0

		jmp  initialize

;;; data -------------------------------------------------------------------

		RELO_JMP(+)

date:
weekday:	.byte	0	; range from 00 to 07, 00 means invalid
century:	.byte	0	; range form 00 to 99
year:		.byte	0	; range form 00 to 99
month:		.byte	1	; range form 01 to 12
day:		.byte	1	; range form 01 to 31
time:
hour:		.byte	0	; range from 00 to 23
minute:		.byte	0	; range from 00 to 59
second:		.byte	0	; range from 00 to 59
sec10:		.byte	0	; range from 00 to 09
end_of_time:
zonehour:	.byte	0	; range from 00 to 15, bit 7 sign, dst included
zonemin:	.byte	0	; range from 00 to 59, timezone can be 30 min
end_of_date:

regs:		.buf	7		; copy of the registers of the clock
regmask:	.byte	$7f,$7f,$3f,$07,$3f,$1f,$ff
			; sec min hour weekday day month year

refdate:	.buf	11		; last clock set, needed by ntp
end_of_refdate:

ntp:					; all values are big endian
li_vn_mode:	.byte	%11011100	; not synchronized, version 3, server
stratum:	.byte	1		; primary reference
poll:		.byte	6		; NTP.MINPOLL
precision:	.byte	~3+1		; 1/10 seconds
delay:		.byte	0,0,0,0		; 0 seconds
dispersion:	.byte	0,0,$05,$35	; 20 ms + 86*4 us
identifier:	.byte	0,0,0,0
end_of_ntp:

bits:		.byte	$01,$02,$04,$08,$10,$20,$40,$80


module_struct:
		.asc "rtc"	; module identifier
		.byte 7		; module interface size
		.byte 1		; module interface version number
		.byte 1		; weight (number of available virtual devices)
		.word 0000	; (reserved, used by kernel)
	
	+	jmp rtc_lock
		jmp rtc_time_read
		jmp rtc_time_write
		jmp rtc_date_read
		jmp rtc_date_write
		jmp rtc_ntp_read
		jmp rtc_ntp_write
		jmp rtc_ntp_reference
		
		
;;; utilities --------------------------------------------------------------

#define KERNAL_I2C_READ  $fec6	; X=device, Y=register > A
#define KERNAL_I2C_WRITE $fec9	; A=value, X=device, Y=register
#define RTC_DEVICE       $6f

	;; swap zeropage of task and KERNAL (see kernel/x16/README)
	;; irq must be disabled

kernal_enter:
		ldx	#KZP_SIZE-1
	-	lda	KZP,x
		sta	KZP_TASK,x
		lda	KZP_KERNAL,x
		sta	KZP,x
		dex
		bpl	-
		ldx	#RTC_DEVICE
		rts

kernal_leave:
		ldx	#KZP_SIZE-1
	-	lda	KZP,x
		sta	KZP_KERNAL,x
		lda	KZP_TASK,x
		sta	KZP,x
		dex
		bpl	-
		rts

	;; update_date
	;; read date and time from the clock
	;; irq must be disabled

update_date:
		jsr	kernal_enter
	-	ldy	#0
	-	jsr	KERNAL_I2C_READ
		and	regmask,y
		sta	regs,y
		iny
		cpy	#7
		bne	-
		ldy	#0		; read again, if there was an overflow of
		jsr	KERNAL_I2C_READ	; the seconds meanwhile
		and	#$7f
		cmp	regs
		bne	--
		jsr	kernal_leave

		lda	regs
		sta	second
		lda	regs+1
		sta	minute
		lda	regs+2
		sta	hour
		lda	regs+3
		sta	weekday
		lda	regs+4
		sta	day
		lda	regs+5
		sta	month
		lda	regs+6
		sta	year
		lda	#$20
		sta	century
		lda	#0
		sta	sec10
		rts

	;; write_time, write_date
	;; write (date and) time to the clock
	;; irq must be disabled

write_date:
		jsr	kernal_enter
		lda	weekday
		bne	+
		ldy	#3		; invalid, don't change
		jsr	KERNAL_I2C_READ
		and	#$07
	+	ora	#$08		; enable battery backup
		sta	regs+3
		lda	day
		sta	regs+4
		lda	month
		sta	regs+5
		lda	year
		sta	regs+6
		lda	#7
		bne	+

write_time:
		jsr	kernal_enter
		lda	#3
	+	sta	regcount
		lda	minute
		sta	regs+1
		lda	hour		; (bit 6=0, 24h format)
		sta	regs+2
		lda	#0
		tay
		jsr	KERNAL_I2C_WRITE	; stop clock
		iny
	-	lda	regs,y
		jsr	KERNAL_I2C_WRITE
		iny
		cpy	regcount
		bne	-
		ldy	#0
		lda	second
		ora	#$80
		jsr	KERNAL_I2C_WRITE	; start clock
		jsr	kernal_leave
		;; reset ntp
		lda	li_vn_mode
		ora	#%11000000	; not synchronized
		sta	li_vn_mode
		rts

regcount:	.byte	0


;;; api --------------------------------------------------------------------

	;; rtc api: rtc_lock
	;; < A device number

rtc_lock:
		clc
		rts

	;; rtc api: rtc_time_read
	;; read time from the clock
	;; < X/Y address of storage to be filled with time

rtc_time_read:
		php
		sei
		stx	tmpzp
		sty	tmpzp+1
		jsr	update_date
		ldy	#end_of_time-time-1
	-	lda	time,y
		sta	(tmpzp),y
		dey
		bpl	-
		plp
		rts


	;; rtc api: rtc_time_write
	;; write time to the clock
	;; checkdate should be called before
	;; < X/Y address of storage filled with time

rtc_time_write:
		php
		sei
		stx	tmpzp
		sty	tmpzp+1
		ldy	#end_of_time-time-1
	-	lda	(tmpzp),y
		sta	time,y
		dey
		bpl	-
		jsr	write_time
		ldy	#end_of_date-date-1
	-	lda	date,y
		sta	refdate,y
		dey
		bpl	-
		plp
		rts


	;; rtc api: rtc_date_read
	;; read date and time from the clock
	;; < X/Y address of storage to be filled with date

rtc_date_read:
		php
		sei
		stx	tmpzp
		sty	tmpzp+1
		jsr	update_date
		ldy	#end_of_date-date-1
	-	lda	date,y
		sta	(tmpzp),y
		dey
		bpl	-
		plp
		rts


	;; rtc api: rtc_date_write
	;; write date and time to the clock
	;; checkdate should be called before
	;; < X/Y address of storage filled with date

rtc_date_write:
		php
		sei
		stx	tmpzp
		sty	tmpzp+1
		ldy	#end_of_date-date-1
	-	lda	(tmpzp),y
		sta	date,y
		sta	refdate,y
		dey
		bpl	-
		jsr	write_date
		plp
		rts


	;; rtc api: rtc_ntp_read
	;; get ntp header
	;; < X/Y address for header

rtc_ntp_read:
		php
		sei
		stx	tmpzp
		sty	tmpzp+1
		ldy	#end_of_ntp-ntp-1
	-	lda	ntp,y
		sta	(tmpzp),y
		dey
		bpl	-
		plp
		rts


	;; rtc api: rtc_ntp_write
	;; write ntp information
	;; should be called immedeatly after rtc_date_write
	;; < X/Y address of storage filled with ntp information

rtc_ntp_write:
		php
		sei
		stx	tmpzp		; copy all ntp
		sty	tmpzp+1
		ldy	#end_of_ntp-ntp-1
	-	lda	(tmpzp),y
		sta	ntp,y
		dey
		bpl	-

		;; stratum = peer.stratum + 1
		inc	stratum		; FIXME: must be <= NTP.MAXSTRATUM
		
		;; dispersion = peer.dispersion + 
		;;		(1<<peer.precision) + sys.dispersion
		lda	precision
		clc
		adc	#16
		bvs	+		; should never jump
		bmi	+		; too small
		lsr	a
		lsr	a
		lsr	a
		eor	#$ff		; 3-a = 3+(~a+1) = ~a+4
		clc
		adc	#4
		bmi	+		; should never jump
		tay
		lda	precision
		and	#$07
		tax
		lda	bits,x
		clc
	-	adc	dispersion,y
		sta	dispersion,y
		bcc	+
		lda	#0
		dey
		bpl	-		; should always jump
	+
		lda	#$35
		clc
		adc	dispersion+3
		sta	dispersion+3
		lda	#$05
		adc	dispersion+2
		sta	dispersion+2
		bcc	+
		inc	dispersion+1
		bne	+
		inc	dispersion+0	; should never overflow
	+

		lda	#~3+1		; precision = sys.precision
		sta	precision
		
		plp
		rts


	;; rtc api: rtc_ntp_reference
	;; get date when clock was last set
	;; < X/Y address of storage to be filled with date

rtc_ntp_reference:
		php
		sei
		stx	tmpzp
		sty	tmpzp+1
		ldy	#end_of_refdate-refdate-1
	-	lda	refdate,y
		sta	(tmpzp),y
		dey
		bpl	-
		plp
		rts


;;; main -------------------------------------------------------------------

main:

main_loop:
		ldx	#$ff
		ldy	#$ff
		jsr	lkf_sleep	; about 17 minutes
		jmp	main_loop	; (nothing to do, but must stay resident)


end_of_permanent_code:	
;;; initialisation data ----------------------------------------------------

		RELO_JMP(+)

howto_txt:	.text "usage: x16rtc",$0a,0

	+

;;; initialisation ---------------------------------------------------------

hiaddr_modstr:	bit	module_struct
		
initialize:
		;; parse commandline
		ldx	userzp
		cpx	#1
		beq	normal_mode
		
HowTo:		ldx	#stdout
		bit	howto_txt
		jsr	lkf_strout
		lda	#1
		rts
		
normal_mode:
		;; free memory used for commandline arguments
		ldx	userzp+1
		jsr	lkf_free
		nop
		lda	#0
		jsr	lkf_set_zpsize
		nop

		;; register module
		ldx	#<module_struct
		ldy	hiaddr_modstr+2		; #>module_struct 
		jsr	lkf_add_module
		nop
	
		jmp	main
				
end_of_code:
