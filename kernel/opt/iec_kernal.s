		;; For emacs: -*- MODE: asm; tab-width: 4; -*-

;**************************************************************************
;		disc access through the KERNAL of the Commander X16
;		(replaces opt/iec_1541.s)
;**************************************************************************

		;; The KERNAL has calls for all low level operations that fs_iec.s
		;; needs. It passes them to CMDR-DOS (SD card), to the emulator
		;; (HostFS) or to the serial bus.

		;; The IRQ stays disabled inside of the KERNAL, because closing a
		;; file uses $02-$09 temporarily, which is kernel data of LNG.
		;; Only the routines for the serial bus do a "cli" on their own.
		;; "kernal_busy" keeps the keyboard driver away meanwhile.

		.global kernal_busy
		.global kernal_status

#define KERNAL_SECOND $ff93
#define KERNAL_TKSA   $ff96
#define KERNAL_ACPTR  $ffa5
#define KERNAL_CIOUT  $ffa8
#define KERNAL_UNTLK  $ffab
#define KERNAL_UNLSN  $ffae
#define KERNAL_LISTEN $ffb1
#define KERNAL_TALK   $ffb4
#define KERNAL_READST $ffb7

		;; prepare to call the KERNAL (keeps A)
kernal_enter:
		jsr  locktsw
		sei
		inc  kernal_busy
		sta  _kernal_a
		ldx  #KZP_SIZE-1
	-	lda  KZP,x
		sta  KZP_TASK,x
		lda  KZP_KERNAL,x
		sta  KZP,x
		dex
		bpl  -
		lda  #0
kernal_status:
		sta  _kernal_a+1		; clear status of the KERNAL
								; (address is set by x16/reset.s)
		lda  _kernal_a
		rts

		;; get status of the last operation, back to LNG
		;; > A=status, Z
kernal_leave:
		jsr  KERNAL_READST
		ora  status
		sta  status
		sei
		ldx  #KZP_SIZE-1
	-	lda  KZP,x
		sta  KZP_KERNAL,x
		lda  KZP_TASK,x
		sta  KZP,x
		dex
		bpl  -
		dec  kernal_busy
		cli
		jsr  unlocktsw
		lda  status
		rts

send_talk_iec:
		jsr  kernal_enter
		jsr  KERNAL_TALK
		lda  #$80
		bne  +

send_listen_iec:
		jsr  kernal_enter
		jsr  KERNAL_LISTEN
		lda  #$40
	+	sta  ch_state			; remember state of bus
		jmp  kernal_leave

sec_adr_after_talk_iec:
		jsr  kernal_enter
		jsr  KERNAL_TKSA
		jmp  kernal_leave

sec_adr_after_listen_iec:
		jsr  kernal_enter
		jsr  KERNAL_SECOND
		jmp  kernal_leave

send_untalk_iec:
		jsr  kernal_enter
		jsr  KERNAL_UNTLK
		jmp  +

send_unlisten_iec:
		jsr  kernal_enter
		jsr  KERNAL_UNLSN
	+	lda  #0
		sta  ch_state
		jmp  kernal_leave

send_byte_iec:
		jsr  kernal_enter
		jsr  KERNAL_CIOUT
		jmp  kernal_leave

		;; > A=byte, c=0
get_byte_iec:
		jsr  kernal_enter
		jsr  KERNAL_ACPTR
		sta  byte
		jsr  kernal_leave
		lda  byte
		clc
		rts

		;; fill read-ahead buffer of the current file, everything in
		;; a single visit to the KERNAL
		;; < syszp=SMB, ch_device, ch_secadr
		;; > iecsmb_rpos, iecsmb_rend, status
read_block_iec:
		lda  #iecsmb_rbuf
		ldy  #iecsmb_rpos
		sta  (syszp),y
		sta  byte
		lda  ch_device
		jsr  kernal_enter
		jsr  KERNAL_TALK
		jsr  KERNAL_READST
		bne  ++					; device not present
		lda  ch_secadr
		jsr  KERNAL_TKSA
	-	jsr  KERNAL_ACPTR
		ldy  byte
		sta  (syszp),y
		inc  byte
		jsr  KERNAL_READST
		bne  +
		lda  byte
		cmp  #SMB_SIZE
		bne  -
		beq  ++
	+	and  #$ff-iecstatus_eof
		beq  +
		dec  byte				; error, byte isn't valid
	+	jsr  KERNAL_UNTLK
		jsr  kernal_leave
		lda  status
		cmp  #iecstatus_eof+2	; nothing to read, file is empty
		bne  +
		lda  #iecstatus_eof
		sta  status
	+	lda  byte
		ldy  #iecsmb_rend
		sta  (syszp),y
		rts

		;; write contents of the buffer to the current file
		;; (the buffer is empty afterwards)
write_block_iec:
		lda  ch_device
		jsr  kernal_enter
		jsr  KERNAL_LISTEN
		jsr  KERNAL_READST
		bne  ++					; device not present
		lda  ch_secadr
		jsr  KERNAL_SECOND
		lda  #iecsmb_rbuf
		sta  byte
	-	ldy  byte
		lda  (syszp),y
		jsr  KERNAL_CIOUT
		jsr  KERNAL_READST
		bne  +
		inc  byte
		ldy  #iecsmb_rend
		lda  (syszp),y
		cmp  byte
		bne  -
	+	jsr  KERNAL_UNLSN
	+	lda  #iecsmb_rbuf
		ldy  #iecsmb_rend
		sta  (syszp),y
		jmp  kernal_leave

open_iec_file_iec:
		lda  #0
		sta  status
		lda  ch_device
		jsr  kernal_enter
		jsr  KERNAL_LISTEN
		jsr  KERNAL_READST
		bne  _kernal_done		; device not present
		lda  ch_secadr
		ora  #$f0
		jsr  KERNAL_SECOND
		lda  #0
		sta  byte_count
	-	ldy  byte_count
		cpy  filename_length
		beq  +
		lda  filename,y
		jsr  KERNAL_CIOUT
		inc  byte_count
		bne  -

close_iec_file_iec:
		lda  ch_device
		jsr  kernal_enter
		jsr  KERNAL_LISTEN
		lda  ch_secadr
		and  #$0f
		ora  #$e0
		jsr  KERNAL_SECOND
	+	jsr  KERNAL_UNLSN
_kernal_done:
		lda  #0
		sta  ch_state
		jmp  kernal_leave

kernal_busy:	.byte 0
_kernal_a:		.buf 2
