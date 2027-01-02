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
#define KERNAL_MACPTR $ff44		// read block
#define KERNAL_MCIOUT $feb1		// write block

#define DIRBUF_SIZE   64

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

		;; fill read-ahead buffer of the current file
		;; < syszp=SMB, ch_device, ch_secadr
		;; > iecsmb_rpos, iecsmb_rend, status
read_block_iec:
		lda  #iecsmb_rbuf
		ldy  #iecsmb_rpos
		sta  (syszp),y
		jsr  _blk_buffer
		lda  #SMB_SIZE-iecsmb_rbuf
		sta  blk_count
		jsr  read_direct_iec
		lda  #SMB_SIZE
		sec
		sbc  blk_count
		ldy  #iecsmb_rend
		sta  (syszp),y
		rts

		;; write contents of the buffer to the current file
		;; (the buffer is empty afterwards)
write_block_iec:
		jsr  _blk_buffer
		ldy  #iecsmb_rend
		lda  (syszp),y
		sec
		sbc  #iecsmb_rbuf
		sta  blk_count
		lda  #iecsmb_rbuf
		sta  (syszp),y
		jmp  write_direct_iec

_blk_buffer:
		clc
		lda  syszp
		adc  #iecsmb_rbuf
		sta  blk_addr
		lda  syszp+1
		sta  blk_addr+1			; (SMBs don't cross pages)
		lda  #0
		sta  blk_bank
		sta  blk_count+1
		rts

		;; Transfer a block between the current file and memory in a single
		;; visit to the KERNAL, up to 512 bytes. (The KERNAL calls are free to
		;; handle less.)
		;; The variables blk_... are protected by lsem_iec
		;; < ch_device, ch_secadr
		;; < blk_addr, blk_bank (0=current one), blk_count (not 0)
		;; > blk_addr, blk_count updated, status

read_direct_iec:
		lda  ch_device
		jsr  kernal_enter
		jsr  KERNAL_TALK
		jsr  KERNAL_READST
		bne  _rd_done			; device not present
		lda  ch_secadr
		jsr  KERNAL_TKSA
		lda  0
		pha
		jsr  _blk_select
		lda  #0					; 0: up to 512 bytes (256 in HostFS)
		ldx  blk_count+1
		cpx  #2
		bcs  +
		lda  blk_count
		dex
		bne  +
		lda  #$ff
	+	ldx  blk_addr
		ldy  blk_addr+1
		clc
		jsr  KERNAL_MACPTR		; > X/Y=number of bytes
		bcs  _rd_bytes
		jsr  _blk_advance
		jmp  _rd_end

		;; not supported for this channel (serial bus), up to 64 bytes
_rd_bytes:
		lda  #64
		sta  _blk_cnt
	-	jsr  KERNAL_ACPTR
		pha
		lda  blk_addr
		sta  tmpzp
		lda  blk_addr+1
		sta  tmpzp+1
		pla
		ldy  #0
		sta  (tmpzp),y
		jsr  KERNAL_READST
		and  #$ff-iecstatus_eof
		bne  _rd_end			; error, byte isn't valid
		ldx  #1
		ldy  #0
		jsr  _blk_advance
		beq  _rd_end
		jsr  KERNAL_READST
		bne  _rd_end
		dec  _blk_cnt
		bne  -
_rd_end:
		pla
		sta  0
		jsr  KERNAL_UNTLK
_rd_done:
		jsr  kernal_leave
		cmp  #iecstatus_eof+2	; nothing to read, end of file
		bne  +
		lda  #iecstatus_eof
		sta  status
	+	rts

write_direct_iec:
		lda  ch_device
		jsr  kernal_enter
		jsr  KERNAL_LISTEN
		jsr  KERNAL_READST
		bne  _wr_done			; device not present
		lda  ch_secadr
		jsr  KERNAL_SECOND
		lda  0
		pha
		jsr  _blk_select
		lda  blk_count
		ldx  blk_count+1
		beq  +
		lda  #0					; 256 bytes
	+	ldx  blk_addr
		ldy  blk_addr+1
		clc
		jsr  KERNAL_MCIOUT
		bcs  _wr_bytes
		jsr  _blk_advance
		jmp  _wr_end

_wr_bytes:
		lda  #64
		sta  _blk_cnt
	-	lda  blk_addr
		sta  tmpzp
		lda  blk_addr+1
		sta  tmpzp+1
		ldy  #0
		lda  (tmpzp),y
		jsr  KERNAL_CIOUT
		jsr  KERNAL_READST
		bne  _wr_end
		ldx  #1
		ldy  #0
		jsr  _blk_advance
		beq  _wr_end
		dec  _blk_cnt
		bne  -
_wr_end:
		pla
		sta  0
		jsr  KERNAL_UNLSN
_wr_done:
		jmp  kernal_leave

_blk_select:
		lda  blk_bank
		beq  +
		sta  0
	+	rts

		;; X/Y bytes are done, > Z: nothing left
_blk_advance:
		txa
		clc
		adc  blk_addr
		sta  blk_addr
		tya
		adc  blk_addr+1
		sta  blk_addr+1
		stx  _blk_tmp
		lda  blk_count
		sec
		sbc  _blk_tmp
		sta  blk_count
		sty  _blk_tmp
		lda  blk_count+1
		sbc  _blk_tmp
		sta  blk_count+1
		ora  blk_count
		rts

		;; fill dir_buf from the current channel (which is talking already)
		;; > dir_bufend, dir_bufstat
read_dirbuf_iec:
		jsr  kernal_enter
		lda  #0
		sta  dir_bufpos
		sta  dir_bufend
	-	jsr  KERNAL_ACPTR
		ldy  dir_bufend
		sta  dir_buf,y
		inc  dir_bufend
		jsr  KERNAL_READST
		bne  +
		ldy  dir_bufend
		cpy  #DIRBUF_SIZE
		bne  -
	+	jsr  kernal_leave
		sta  dir_bufstat
		lda  #0
		sta  status
		rts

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
blk_addr:		.buf 2
blk_bank:		.buf 1
blk_count:		.buf 2
_blk_cnt:		.buf 1
_blk_tmp:		.buf 1
dir_buf:		.buf DIRBUF_SIZE	; part of a directory (see dir_get_byte)
dir_bufpos:		.buf 1
dir_bufend:		.buf 1
dir_bufstat:	.buf 1				; status after the last byte
_kernal_a:		.buf 2
