		;; IEC bus routines
		;; (serial kind of IEC, only using the signals
		;;  DATA, CLOCK and ATN)

#include <config.h>

#include MACHINE_H
#include <system.h>
#include <kerrors.h>
#include <fs.h>
#include <zp.h>

# define FILENAME_MAX 64		; (including the path)

		.global fs_iec_fopen
		.global fs_iec_fopendir
		.global fs_iec_fclose
		.global fs_iec_fgetc
		.global fs_iec_fputc
		.global fs_iec_fcmd
		.global fs_iec_freaddir
		.global fs_iec_fread
		.global fs_iec_fwrite
		.global prg_load

		.global enter_atomic
		.global leave_atomic
		.global unix2cbm
		.global cbm2unix
		.global filename
		.global CBMerr_tab
		.global CBMerr2lng

bit_count		equ tmpzp
byte_count		equ syszp+5
byte			equ syszp+6
status			equ syszp+7

		;; include lowlevel stuff
# include "opt/iec_kernal.s"

; without 64net/2 support
	send_byte		equ send_byte_iec
	get_byte		equ get_byte_iec
	send_listen		equ send_listen_iec
	sec_adr_after_listen	equ sec_adr_after_listen_iec
	send_unlisten		equ send_unlisten_iec
	send_talk		equ send_talk_iec
	sec_adr_after_talk	equ sec_adr_after_talk_iec
	send_untalk		equ send_untalk_iec
	open_iec_file		equ open_iec_file_iec
	close_iec_file		equ close_iec_file_iec

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
sleep_if_1541:					; no delay needed for SD card/HostFS
check_64net2_flag:
		rts					; dummy...

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; everything below is common

		;; needs ch_device set (changes ch_secadr to 15)
		;; returns A=CBM-error number
		;;  c=1 : i/o error

readout_errchannel:
		ldy  #0
		sty  filename_length
		lda  #$6f
		sta  ch_secadr			; (secadr=15)
		jsr  open_iec_file
		lda  status
		bne  _deep_error1

		lda  ch_device
		jsr  send_talk
		lda  ch_secadr			; channel number 15 (CBM error channel)
		jsr  sec_adr_after_talk
		lda  status
		bne  _deep_error1

		jsr  get_byte
		ldx  status
		bne  _deep_error2
		and  #$0f
		sta  byte_count
		asl  a
		asl  a
		adc  byte_count
		asl  a
		sta  byte_count

		jsr  get_byte
		ldx  status
		bne  _deep_error2
		clc
		and  #$0f
		adc  byte_count
		sta  byte_count			; CBM error number
		sta  cbm_error
		beq  ++					; no error, then skip

		;; translate CBM into LNG errorcode
		ldx  #CBMerr2lng-CBMerr_tab
	-	dex
		bmi  +
		cmp  CBMerr_tab,x
		bne  -
		lda  CBMerr2lng,x
		SKIP_WORD
	+	lda  #lerr_ioerror	
		sta  byte_count

	+
		;; read until the end, otherwise the next message won't start with
		;; its first byte. (the 5th last byte is the last digit of the
		;; number of files that have been deleted: ",nn,nn",13)
	-	lda  status
		bne  +
		ldx  #0
	-	lda  cbm_tail+1,x
		sta  cbm_tail,x
		inx
		cpx  #6
		bne  -
		jsr  get_byte
		sta  cbm_tail+6
		jmp  --
	+	lda  #0					; (EOF is no error)
		sta  status
		sei
		jsr  send_untalk
		lda  status
		cmp  #1					; if A<>0 then c=1
		lda  byte_count
		cli
		rts

_deep_error2:
		sei
		jsr  send_untalk

_deep_error1:
		cli
		lda  #$ff				; unknown CBM-error
		sec
		rts

;**************************************************************************
;		LNG filesystem interface wrapper
;**************************************************************************

toomanyf:
		jsr  leave_atomic
		lda  #lerr_toomanyfiles
		SKIP_WORD
illdev:
		lda  #lerr_deverror
		SKIP_WORD
	-	lda  #lerr_notimp
		jmp  catcherr

		;; iec_open
		;;  open file on iec-device
		;;
		;;  Note: read/write mode is not supported !
		;;        read only/write only/write append works

		;; syszp=file, syszp+2=fmode
		;; X=minor (device number)

fs_iec_fopen:
		lda  syszp+2
		cmp  #fmode_rw			; read/write is not supported
		beq  -

		cpx  #8
		bcc  illdev
		cpx  #16
		bcs  illdev

		stx  syszp+3
		jsr  dos_begin
		ldx  #0
		stx  fopen_flags		; clear all fopen-flags
		jsr  copy_name
		bcs  name_too_long
		txa
		tay
		bne  +
name_too_long:					; (or illegal)
		jsr  leave_atomic
		lda  #lerr_nosuchfile
		jmp  catcherr

		;; add filename extension
		;;    ,p,r - for fmode_r (read only)
		;;    ,p,w - for fmode_w (write only)
		;;    ,p,a - for fmode_a (append, write only)

	+	lda  #","
		sta  filename,y
		sta  filename+2,y
		lda  #80				; "p"
		sta  filename+1,y
		lda  syszp+2
		cmp  #fmode_ro
		beq  ++
		cmp  #fmode_wo
		beq  +
		lda  #65				; "a"
		SKIP_WORD
	+	lda  #87				; "w"
		SKIP_WORD
	+	lda  #82				; "r"
		sta  filename+3,y
		tya
		clc
		adc  #4
_raw_fopen:
		sta  filename_length

		jsr  disable_nmi
		SPEED_1MHZ				; switch to 1MHz mode
		jsr  close_channel
		SPEED_MAX				; switch to fast mode
		jsr  enable_nmi

		;; the driver manages up to 8 open streams (secadr 2..9) for
		;; each device (8..15)

		ldx  syszp+3
		stx  ch_device
		jsr check_64net2_flag
		;; directories can only be read through channel 0
		bit  fopen_flags
		bpl  +
		ldy  #0
		beq  ++
	+
		jsr  alloc_secadr
		bcs  toomanyf
	+
		tya
		ora  #$60
		sta  ch_secadr

		jsr  alloc_pfd
		sta  byte_count			; (error code to return)
		bcs  _oerr1
		stx  syszp+4			; remember fd
		sec						; non blocking
		jsr  smb_alloc
		sta  byte_count			; (error code to return)
		bcs  _oerr2
		stx  syszp+3			; remember SMB-ID
		lda  syszp+4
		clc
		adc  #tsp_ftab
		tay
		txa
		sta  (lk_tsp),y			; store SMB-ID
		ldy  #0
		lda  #MAJOR_IEC
		sta  (syszp),y			; major
		lda  ch_device
		iny
		sta  (syszp),y			; minor (=device number)

		lda  syszp+2
		cmp  #fmode_ro
		beq  +
		lda  #0					; rdcnt=0 / wrcnt=1
		ldx  #fflags_write		; flags= write only
		bne  ++
	+	lda  #1					; rdcnt=1 / wrcnt=0
		ldx  #fflags_read		; flags= read only
	+	iny
		sta  (syszp),y			; ->rdcnt
		eor  #1
		iny
		sta  (syszp),y			; ->wrcnt
		iny
		txa
		sta  (syszp),y			; ->flags

		ldy  #iecsmb_secadr
		lda  ch_secadr
		sta  (syszp),y			; remember secundary address

		ldy  #iecsmb_dirstate
		lda  fopen_flags
		sta  (syszp),y

		lda  #iecsmb_rbuf		; read buffer is empty
		ldy  #iecsmb_rpos
		sta  (syszp),y
		iny
		sta  (syszp),y

		jsr  disable_nmi
		SPEED_1MHZ				; switch to 1MHz
		jsr  open_iec_file
		lda  status
		beq  +
		lda  #lerr_ioerror
		sta  byte_count			; (error code to return)

		;; free SMB, fd, semaphore
_oerr3:
		ldx  syszp+3
		jsr  smb_free

_oerr2:
		clc
		lda  syszp+4
		adc  #tsp_ftab
		tay
		lda  #0
		sta  (lk_tsp),y
_oerr1:
		SPEED_MAX				; switch to fast mode
		jsr  enable_nmi
		lda  ch_secadr
		and  #$0f
		tay
		ldx  ch_device
		jsr  free_secadr
		lda  byte_count			; (error code)
		pha
		jsr  dos_root
		jsr  leave_atomic
		pla
		jmp  catcherr

		;; there are two ways to check, if fopen has been successfull
		;;  - try a getc (simple, less overhead)
		;;  - read back errorchannel (maybe more reliable)
		;;     problem:	when closing channel 15 all other channels get closed
		;;              also


	+	jsr  sleep_if_1541		; give drive some time to locate file

		jsr  readout_errchannel
		beq  +

		ldy  #iecsmb_secadr
		lda  (syszp),y
		sta  ch_secadr
		jsr  close_iec_file
		jmp  _oerr3

	+	ldy  #iecsmb_status
		lda  #0
		sta  (syszp),y
		bit  fopen_flags
		bpl  leave_all
		jsr  dir_load
leave_all:
		jsr  dos_root			; (if a directory has been opened)
		jsr  leave_atomic

		;; we're ready for get_byte

		SPEED_MAX				; switch to fast mode
		jsr  enable_nmi
#ifndef ALWAYS_SZU
		sei
		ldx  lk_ipid
		lda  #$ff-tstatus_szu
		and  lk_tstatus,x
		sta  lk_tstatus,x
		ldx  syszp+4			; load fd
		cli
#else
		ldx  syszp+4
#endif
		clc
		rts

		;; > A=0 or error code (last bytes couldn't be written)
fs_iec_fclose:
		ldy  #iecsmb_dirstate
		lda  (syszp),y
		bpl  fclose_file
		ldy  #iecsmb_dirpage	; free all pages of the directory
		lda  (syszp),y
		beq  +
		tax
		jsr  pfree
	+	lda  #0
		rts

fclose_file:
		jsr  enter_atomic
		jsr  close_channel
		lda  #0
		pha
		ldy  #fsmb_flags
		lda  (syszp),y
		and  #fflags_write
		beq  +
		jsr  write_behind
		ldy  #iecsmb_status
		lda  (syszp),y
		beq  +
		pla
		lda  #lerr_ioerror
		pha
	+
		ldy  #iecsmb_secadr
		lda  (syszp),y
		sta  ch_secadr
		ldy  #fsmb_minor
		lda  (syszp),y
		sta  ch_device
		jsr  close_iec_file
		lda  ch_secadr
		and  #$0f
		tay
		ldx  ch_device
		jsr  free_secadr
		ldy  #fsmb_flags
		lda  (syszp),y
		and  #fflags_write
		beq  +
		jsr  readout_errchannel	; (disc full?)
		beq  +
		tax
		pla
		txa
		pha
	+	jsr  leave_atomic
		pla
		rts

fs_iec_fgetc:
		jsr  _get_buffered
		bcc  +
		jsr  enter_atomic
		jsr  _get_buffered		; (somebody else might have filled it)
		bcc  ++

		ldy  #iecsmb_status
		lda  (syszp),y
		cmp  #iecstatus_eof
		beq  _fgetc_eof
		jsr  close_channel
		jsr  read_ahead
		jsr  _get_buffered
		bcc  ++
		ldy  #iecsmb_status
		lda  (syszp),y
		cmp  #iecstatus_eof
		bne  get_ioerr

_fgetc_eof:
		lda  #lerr_eof
		bne  get_ioerr+2

	+	jmp  io_return
	+	pha
		jsr  leave_atomic
		pla
		jmp  io_return

		;; get byte from read-ahead buffer, c=1 if empty
_get_buffered:
		sei
		ldy  #iecsmb_rpos
		lda  (syszp),y
		iny						; (-> iecsmb_rend)
		cmp  (syszp),y
		beq  +					; (c=1)
		pha
		adc  #1					; (c=0, rpos<rend)
		dey
		sta  (syszp),y
		pla
		tay
		lda  (syszp),y
		clc
	+	cli
		rts

		;; fill buffer, updates iecsmb_status
read_ahead:
		jsr  _select_file
		jsr  read_block_iec
	-	ldy  #iecsmb_status
		lda  status
		sta  (syszp),y
		rts

_select_file:
		lda  #0
		sta  status
		ldy  #iecsmb_secadr
		lda  (syszp),y
		sta  ch_secadr
		ldy  #fsmb_minor
		lda  (syszp),y
		sta  ch_device
		rts

		;; write contents of the buffer, updates iecsmb_status
write_behind:
		ldy  #iecsmb_rend
		lda  (syszp),y
		cmp  #iecsmb_rbuf
		beq  +					; nothing to do
		jsr  close_channel
		jsr  _select_file
		jsr  write_block_iec
		jmp  -
	+	rts

		;; Bytes are collected in the SMB. So an error (eg. disc full) might
		;; be reported some bytes too late.
fs_iec_fputc:
		jsr  enter_atomic
		ldy  #iecsmb_status		; (don't try again after an error, the
		lda  (syszp),y			;  DOS would search the whole disc for
		bne  get_ioerr			;  free space every time)
		ldy  #iecsmb_rend
		lda  (syszp),y
		tay
		lda  syszp+5
		sta  (syszp),y
		iny
		tya
		ldy  #iecsmb_rend
		sta  (syszp),y
		cmp  #SMB_SIZE
		bne  +
		jsr  write_behind
		ldy  #iecsmb_status
		lda  (syszp),y
		bne  get_ioerr
	+	jsr  leave_atomic
		lda  syszp+5
		jmp  io_return


		;; iec_fread, iec_fwrite
		;; transfer a block
		;; < syszp=SMB, syszp+4=address of parameters (see fs.s)

fs_iec_fread:
		jsr  enter_atomic
		jsr  blk_get
		jsr  blk_read
		ldx  syszp+4			; something read ?
		lda  blk_count
		cmp  3,x
		bne  blk_ok
		lda  blk_count+1
		cmp  4,x
		bne  blk_ok
		ldy  #iecsmb_status
		lda  (syszp),y
		beq  blk_ok				; (0 bytes wanted)
		cmp  #iecstatus_eof
		bne  blk_ioerr
		lda  #lerr_eof
		SKIP_WORD
blk_ioerr:
		lda  #lerr_ioerror
		pha
		jsr  leave_atomic
		pla
		jmp  catcherr

blk_ok:	ldx  syszp+4
		lda  blk_addr
		sta  0,x
		lda  blk_addr+1
		sta  1,x
		lda  blk_count
		sta  3,x
		lda  blk_count+1
		sta  4,x
		jsr  leave_atomic
		jsr  szu_release
		clc
		rts

fs_iec_fwrite:
		jsr  enter_atomic
		jsr  blk_get
_fwr_loop:
		ldy  #iecsmb_status		; (see fputc)
		lda  (syszp),y
		bne  blk_ioerr
		lda  blk_count
		ora  blk_count+1
		beq  blk_ok
		lda  blk_count+1
		bne  +
		lda  blk_count
		cmp  #SMB_SIZE-iecsmb_rbuf
		bcc  _fwr_small
	+	jsr  blk_flush		; (bytes that are in the buffer)
		ldy  #iecsmb_status
		lda  (syszp),y
		bne  blk_ioerr
		jsr  close_channel
		jsr  _select_file
		jsr  write_direct_iec
		ldy  #iecsmb_status
		lda  status
		sta  (syszp),y
		jmp  _fwr_loop

_fwr_small:						; collect bytes in the buffer
		jsr  blk_pointer
		lda  (tmpzp),y
		sta  byte
		jsr  blk_next
		ldy  #iecsmb_rend
		lda  (syszp),y
		tay
		lda  byte
		sta  (syszp),y
		iny
		tya
		ldy  #iecsmb_rend
		sta  (syszp),y
		cmp  #SMB_SIZE
		bne  _fwr_loop
		jsr  blk_flush
		jmp  _fwr_loop

		;; write_behind without changing the parameters of the block
blk_flush:
		ldx  #4
	-	lda  blk_addr,x
		pha
		dex
		bpl  -
		jsr  write_behind
		ldx  #0
	-	pla
		sta  blk_addr,x
		inx
		cpx  #5
		bne  -
		rts

		;; read until blk_count is 0 or iecsmb_status isn't
blk_read:
		lda  blk_count
		ora  blk_count+1
		beq  _blk_rts
		jsr  _get_buffered		; first the bytes from the buffer
		bcs  +
		pha
		jsr  blk_pointer
		pla
		sta  (tmpzp),y
		jsr  blk_next
		jmp  blk_read
	+	ldy  #iecsmb_status
		lda  (syszp),y
		bne  _blk_rts
		jsr  close_channel
		jsr  _select_file
		lda  blk_count+1
		bne  +
		lda  blk_count
		cmp  #SMB_SIZE-iecsmb_rbuf
		bcc  _blk_small
	+	jsr  read_direct_iec
		ldy  #iecsmb_status
		lda  status
		sta  (syszp),y
		jmp  blk_read

		;; (the parameters are overwritten by read_block)
_blk_small:
		ldx  #4
	-	lda  blk_addr,x
		pha
		dex
		bpl  -
		jsr  read_ahead
		ldx  #0
	-	pla
		sta  blk_addr,x
		inx
		cpx  #5
		bne  -
		ldy  #iecsmb_rpos		; (read_ahead has checked the status, but
		lda  (syszp),y			;  there might be some bytes, too)
		iny
		cmp  (syszp),y
		bne  blk_read
_blk_rts:
		rts

		;; prepare to access single byte of the block (disables IRQ)
		;; > (tmpzp),y=address, call blk_next after that
blk_pointer:
		sei
		lda  0
		sta  tmpzp+2
		lda  blk_bank
		beq  +
		sta  0
	+	lda  blk_addr
		sta  tmpzp
		lda  blk_addr+1
		sta  tmpzp+1
		ldy  #0
		rts

blk_next:
		lda  tmpzp+2
		sta  0
		cli
		ldx  #1
		ldy  #0
		jmp  _blk_advance

blk_get:
		ldx  syszp+4
		lda  0,x
		sta  blk_addr
		lda  1,x
		sta  blk_addr+1
		lda  2,x
		sta  blk_bank
		lda  3,x
		sta  blk_count
		lda  4,x
		sta  blk_count+1
		rts

		;; load a part of a program (see execute.s)
		;; < X=fd, A=0: first page except 2 bytes, A=1: all other pages
		;;   on the stack: first page, number of pages, RAM bank or 0
		;; > syszp+5/6=address of the end, syszp+7=status (not 0: end of file)
		;; > c=1: A=error
prg_load:
		pha
		jsr  resolve_fileno
		bcs  +
		cpy  #MAJOR_IEC+MAJOR_IEC
		beq  ++
		lda  #lerr_illcode
	+	tax
		pla
		txa
		sec
		rts

	+	jsr  enter_atomic
		tsx
		lda  $104,x
		clc
		adc  $101,x
		sta  blk_addr+1
		lda  $105,x
		sec
		sbc  $101,x
		sta  blk_count+1
		lda  $106,x
		sta  blk_bank
		lda  #0
		sta  blk_addr
		sta  blk_count
		pla
		bne  +
		lda  #2
		sta  blk_addr
		lda  #254
		sta  blk_count
		dec  blk_count+1
	+	jsr  blk_read
		lda  blk_addr
		sta  syszp+5
		lda  blk_addr+1
		sta  syszp+6
		ldy  #iecsmb_status
		lda  (syszp),y
		sta  syszp+7
		jsr  leave_atomic
		lda  syszp+7
		and  #$ff-iecstatus_eof
		cmp  #1
		lda  #lerr_ioerror
		rts

get_ioerr:
		lda  #lerr_ioerror
		;; (get_ioerr+2 is used above)
	+	pha
		jsr  leave_atomic
		pla
		jmp  io_return_error

		;; prepare to read from specific input channel
prep_inchannel:	
		ldy  #iecsmb_status
		lda  (syszp),y
		cmp  #iecstatus_eof
		beq  ++					; return with lerr_eof
		jsr  enter_atomic
		jsr  disable_nmi
		SPEED_1MHZ				; switch to 1MHz
		lda  #0
		sta  status		
		bit  ch_state
		bpl  +
		lda  ch_device
		ldy  #fsmb_minor
		cmp  (syszp),y
		bne  +
		lda  ch_secadr
		ldy  #iecsmb_secadr
		cmp  (syszp),y
		bne  +
	-	clc
		rts
		;; need_sendtalk
	+	jsr  close_channel
		ldy  #iecsmb_secadr
		lda  (syszp),y
		sta  ch_secadr
		ldy  #fsmb_minor
		lda  (syszp),y
		sta  ch_device
		jsr check_64net2_flag
		jsr  send_talk
		lda  ch_secadr
		jsr  sec_adr_after_talk
		ldy  #iecsmb_status
		lda  status
		sta  (syszp),y
		beq  -
		lda  #lerr_ioerror
		SKIP_WORD
	+	lda  #lerr_eof	
		sec
		rts


		;; bring channel into idle state
close_channel:
		sei
		bit  ch_state
		bmi  +
		bvc  ++
		jmp  send_unlisten
	+	jmp  send_untalk	
	+	cli
		rts

		;; X=ch_device (range 8..15)
alloc_secadr:
		lda  adrmap-8,x
		ldy  #7
	-	lsr  a
		bcc  +
		dey
		bpl  -
		rts						; return with carry set

	+	lda  btab2r,y
		ora  adrmap-8,x
		sta  adrmap-8,x
		iny
		iny
		rts						; return with carry clear, y=secadr (2..9)

		;; X=ch_device (range 8..15), Y=secadr (range 2..9, 0=directory)
free_secadr:
		cpy  #0
		beq  +
		lda  btab2r-2,y
		eor  #$ff
		and  adrmap-8,x
		sta  adrmap-8,x
	+	rts

		;; pass local semaphore
enter_atomic:
		sec						; blocking
		ldx  #lsem_iec
		jmp  lock

		;; release local semaphore
leave_atomic:
		ldx  #lsem_iec
		jsr  unlock
		jmp  kill_check


	-	lda  #lerr_deverror
		SKIP_WORD	
	-	lda  #lerr_notimp
		jmp  catcherr

		;; iec_fcmd
		;;  perform file operations

		;; syszp=file, syszp+2=command id
		;; X=minor (device number)

fs_iec_fcmd:
		cpx  #8
		bcc  --
		cpx  #16
		bcs  --
		stx  syszp+3
		lda  syszp+2
		cmp  #fcmd_rename+1
		bcs  -
		tax
		lda  cmd_len,x
		beq  -					; not implemented

		jsr  dos_begin
		lda  syszp+2
		asl  a
		tax
		lda  cmd_tab,x			; name of command (1 or 2 characters)
		sta  filename
		lda  cmd_tab+1,x
		sta  filename+1
		ldx  syszp+2
		lda  cmd_len,x
		tax
		lda  #58				; ":"
		sta  filename,x
		inx

		lda  syszp+2
		cmp  #fcmd_rename
		bne  +
		lda  #"="				; two names
		sta  name_sep
		jsr  copy_name_sep
		bcs  name_too_long
		cpx  name_base
		beq  name_too_long
		lda  (syszp),y
		beq  name_too_long		; 2nd name is missing
		sta  filename,x
		inx
		iny
		jsr  copy_name_2
		jmp  ++
	+	jsr  copy_name
	+	bcs  name_too_long
		cpx  name_base
		beq  name_too_long
		txa
		tay
		jsr  send_command
		bne  +
		lda  syszp+2			; rmdir returns "file deleted", too. But
		cmp  #fcmd_rmdir		; the DOS doesn't complain, if it is not
		bne  ++					; empty
		lda  cbm_error
		beq  ++
		lda  cbm_tail+1
		ora  cbm_tail+2
		and  #$0f
		bne  ++
		lda  #lerr_fileexists
	+	pha
		jsr  leave_atomic
		pla
		jmp  catcherr
	+	jsr  leave_atomic
		clc
		rts

cmd_illdev:
		lda  #lerr_deverror
		jmp  catcherr

		;; (del, chdir, mkdir, rmdir, fsck, rename)
cmd_len:	.byte 1,0,2,2,0,1
cmd_tab:	.byte 83,0, 0,0, 77,68, 82,68, 0,0, 82,0

		;; send command "filename" (Y=length) to device syszp+3 (ch_device)
		;; > A=error code (Z), cbm_error
send_command:
		lda  syszp+3
send_command_dev:
		sta  ch_device
		tya
		pha
		jsr  close_channel
		pla
		tay
		jmp  readout_errchannel+2

		;; The current directory of the DOS is always the root directory,
		;; LNG has got one for every process (PWD). But the DOS of the emulator
		;; (HostFS) can only list its current directory, so it is changed
		;; while reading a directory.

		;; Begin of every operation that needs a name. (doesn't return, if
		;; there is an error)
		;; The DOS of the SD card can only handle 4 open files. If there are
		;; more, fopen fails without any error message, but other commands
		;; don't. So "cd:/" is also used to find out, if there is a free one.
		;; Wait some time for it, loading a program doesn't take long.
		;; < syszp+3=device, changes: syszp+4
dos_begin:
		lda  #20
		sta  syszp+4
dos_retry:
		jsr  enter_atomic
		lda  syszp+3
		sta  dir_device
		jsr  dos_root_now
		cmp  #lerr_toomanyfiles
		bne  dos_ready
		jsr  leave_atomic
		dec  syszp+4
		beq  dos_busy
		ldx  lk_ipid
		lda  kill_pend,x		; (CTRL+c)
		bne  dos_busy
		ldx  #16				; (1/4 second)
		ldy  #0
		jsr  sleep
		jmp  dos_retry
dos_busy:
		pla
		pla
		lda  #lerr_toomanyfiles
		jmp  catcherr

dos_root:
		lda  dos_cwd
		beq  dos_ready
dos_root_now:
		lda  #47				; "cd:/"
		sta  filename+3
		ldy  #4
		jsr  dos_cd
		ldx  #0
		stx  dos_cwd
dos_ready:
		rts

		;; > c=1 error
dos_enter:
		lda  #1					; (if something goes wrong, it will be
		sta  dos_cwd			; corrected by the next dos_root)
		ldx  #$ff
	-	inx
		lda  dir_path,x
		sta  filename+3,x
		bne  -
		txa
		clc
		adc  #3
		tay
dos_cd:
		lda  #67				; "cd:"
		sta  filename
		lda  #68
		sta  filename+1
		lda  #58
		sta  filename+2
		lda  dir_device
		jsr  send_command_dev
		cmp  #1
		rts

		;; copy name from syszp and simplify the path
		;; "/", ":" separate components, "." and ".." are resolved
		;; < X=position in "filename"
		;; > X=position after the name (zero terminated), Y=position in syszp
		;; > c=1: illegal name. Wildcards are never allowed, because the DOS
		;;        would do something with the first (or all) matching files
copy_name:
		ldy  #0
		sty  name_sep
		jmp  copy_name_2
copy_name_sep:
		ldy  #0
copy_name_2:
		stx  name_base
cn_next:
		lda  (syszp),y
		beq  cn_end
		cmp  name_sep
		beq  cn_end
		iny
		cmp  #"/"
		beq  cn_next
		cmp  #58				; ":"
		beq  cn_next
		cmp  #"."
		bne  cn_comp
		lda  (syszp),y
		jsr  cn_is_sep
		beq  cn_next			; "."
		cmp  #"."
		bne  cn_comp
		iny
		lda  (syszp),y
		jsr  cn_is_sep
		beq  cn_up				; ".."
		dey
cn_comp:
		dey						; (first character)
		cpx  name_base
		beq  +
		lda  #"/"
		sta  filename,x
		inx
	+	lda  #0
		sta  name_cnt
	-	lda  (syszp),y
		jsr  cn_is_sep
		beq  cn_next
		cmp  #"*"
		beq  cn_bad
		cmp  #"?"
		beq  cn_bad
		sta  filename,x
		inx
		iny
		inc  name_cnt
		lda  name_cnt			; (longer names are cut off in directories)
		cmp  #MAX_FILENAME
		bcs  cn_bad
		txa
		sec
		sbc  name_base
		cmp  #FILENAME_MAX
		bcc  -
cn_bad:	sec
		rts

cn_up:	cpx  name_base
		beq  cn_next
		dex
		lda  filename,x
		cmp  #"/"
		bne  cn_up
		jmp  cn_next

cn_end:	lda  #0
		sta  filename,x
		clc
		rts

cn_is_sep:
		cmp  #0
		beq  +
		cmp  name_sep
		beq  +
		cmp  #"/"
		beq  +
		cmp  #58
	+	rts

		;; iec_opendir
		;;  open directory on iec-device

		;; syszp=dirname
		;; X=minor (device number)
fs_iec_fopendir:
		cpx  #8
		bcc  cmd_illdev
		cpx  #16
		bcs  cmd_illdev

		;; If the last component of the path is "=L", then the long format of
		;; the DOS is used. This takes longer, but has got the exact length
		;; and the date
		stx  syszp+3
		jsr  dos_begin
		ldx  #3
		jsr  copy_name
		bcs  dir_notfound

		lda  #1
		sta  dir_len
		cpx  #5
		bcc  dir_short
		lda  filename-1,x
		cmp  #"L"
		bne  dir_short
		lda  filename-2,x
		cmp  #"="
		bne  dir_short
		cpx  #5
		beq  +
		lda  filename-3,x
		cmp  #"/"
		bne  dir_short
		dex
	+	dex
		dex
		lda  #0
		sta  filename,x
		lda  #3
		sta  dir_len

dir_short:
		ldx  #$ff
	-	inx
		lda  filename+3,x
		sta  dir_path,x
		bne  -
		txa
		beq  +					; (root directory)
		jsr  dos_enter
		bcs  dir_notfound
	+
		lda  #$80
		sta  fopen_flags
		lda  #fmode_ro
		sta  syszp+2
		lda  #"$"
		sta  filename
		lda  #"="
		sta  filename+1
		lda  #"L"
		sta  filename+2
		lda  dir_len
		jmp  _raw_fopen

dir_notfound:
		jsr  dos_root
		jsr  leave_atomic
		lda  #lerr_nosuchdir
		jmp  catcherr

		;; dir-structure for LNG (= lib6502 standard):
		;;   .buf 1    - valid bits (0:perm, 1:len, 2:date)
		;;   .buf 1    - permissions (d----rwx)
		;;   .buf 4    - file length in bytes (approx)
		;;   .buf 6    - date (year-1990, month, day, hr, min, sec)
		;;   .buf 17   - filename,0
		;; -----------
		;;        29 bytes

		;; CBM directory structure:
		;;   .buf 1    - type ($80=valid, $40=write protect,
		;;                     0=del, 1=seq, 2=prg, 3=usr, 4=rel)
		;;   .buf 1    - track of first block
		;;   .buf 1    - sector of first block
		;;   .buf 16   - filename padded with $a0
		;;   .buf 3    - (used for rel-files)
		;;   .buf 4    - unused
		;;   .buf 2    - track/sector of new file, when overwriting (@:...)
		;;   .buf 2    - number of used blocks (each up to 254 bytes)
		;;   (.buf 2   - unused, not always present)

		;; get next entry from memory (see dir_load)
		;; < (syszp)=SMB, (syszp+5)=dir-structure

fs_iec_freaddir:
		ldy  #iecsmb_dirstate
		lda  (syszp),y
		bpl  _readdir_eof		; (can not readdir from normal file)
		ldy  #iecsmb_dirpos
		lda  (syszp),y
		sta  syszp+2
		iny
		lda  (syszp),y			; (iecsmb_dircur)
		beq  _readdir_end
		sta  syszp+3

		ldy  #0
		lda  (syszp+2),y
		bne  +
		ldx  syszp+3			; end of this page
		sty  syszp+2
		jsr  locktsw			; (page may be in a RAM bank)
		jsr  win_sync
		lda  lk_memnxt,x
		sta  syszp+3
		jsr  unlocktsw
		lda  syszp+3
		ldy  #iecsmb_dircur
		sta  (syszp),y
		tax
		beq  _readdir_end
		ldy  #0

	+ -	lda  (syszp+2),y		; copy entry
		sta  (syszp+5),y
		iny
		cpy  #12
		bcc  -
		cmp  #0
		bne  -
		cpy  #13				; (byte 11 isn't the end)
		bcc  -
		tya
		clc
		adc  syszp+2
		ldy  #iecsmb_dirpos
		sta  (syszp),y
		ldx  syszp+3
		lda  #0
		beq  _readdir_done

_readdir_end:
		ldy  #iecsmb_status
		lda  (syszp),y
		SKIP_WORD
_readdir_eof:
		lda  #lerr_eof
_readdir_done:
		pha
#ifndef ALWAYS_SZU
		sei
		ldx  lk_ipid
		lda  #$ff-tstatus_szu
		and  lk_tstatus,x
		sta  lk_tstatus,x
		cli
#endif
		pla
		beq  +
		jmp  catcherr
	+	clc
		rts

		;; Read the whole directory into memory. The DOS of the ROM can't
		;; continue after any other file operation, and HostFS only reads the
		;; current directory. So do it at once.
		;; < (syszp)=SMB, channel is open
		;; changes: syszp(2,3,5,6,7)

dir_load:
		lda  syszp+4			; (fd)
		pha
		ldy  #iecsmb_dirpage
		lda  #0
		sta  (syszp),y			; no page yet
		ldy  #iecsmb_dircur
		sta  (syszp),y
		sta  syszp+3
		ldy  #iecsmb_dirpos
		sta  (syszp),y
		sta  syszp+2			; (syszp+2)=next free byte
		ldy  #iecsmb_dirstate
		lda  #$80
		sta  (syszp),y

		jsr  prep_inchannel
		bcs  _load_end
		lda  #0
		sta  dir_bufpos
		sta  dir_bufend
		jsr  dir_header
_load_loop:
		jsr  next_entry
		bcs  _load_end

		ldx  #11				; length of entry
	-	inx
		lda  dir_entry,x
		bne  -
		inx
		stx  syszp+4
		lda  syszp+3			; enough space left in this page ?
		beq  +
		txa
		clc
		adc  syszp+2
		bcc  +++
	+	ldx  lk_ipid
		ldy  #0
		jsr  spalloc
		lda  #lerr_outofmem
		bcs  _load_end
		ldy  syszp+3
		stx  syszp+3
		lda  #0
		sta  syszp+2
		tya
		beq  +
		jsr  locktsw
		jsr  win_sync
		txa
		sta  lk_memnxt,y		; append page to the previous one
		jsr  unlocktsw
		jmp  ++
	+	txa
		ldy  #iecsmb_dirpage	; first page
		sta  (syszp),y
		ldy  #iecsmb_dircur
		sta  (syszp),y
	+	ldy  #0
	-	lda  dir_entry,y
		sta  (syszp+2),y
		iny
		cpy  syszp+4
		bne  -
		tya
		clc
		adc  syszp+2
		sta  syszp+2
		ldy  #0
		tya
		sta  (syszp+2),y		; (end of page)
		beq  _load_loop

_load_end:						; A=error code for the last freaddir
		ldy  #iecsmb_status
		sta  (syszp),y
		jsr  close_channel
		lda  dir_device
		sta  ch_device
		lda  #$60
		sta  ch_secadr
		jsr  close_iec_file
		pla
		sta  syszp+4
		rts

		;; formatted directory (as displayed by BASIC), every line is
		;;   .buf 2    - link (0 after the last line)
		;;   .buf 2    - length in blocks of 256 bytes
		;;   .text     - "name" in quotes, type, "<" if write protected
		;;   .byte 0
		;; the first line is the name of the disc, the last one (without
		;; quotes) tells the free space

dir_header:
		jsr  dir_get_byte			; skip load address
		jsr  dir_get_byte
		jsr  dir_get_byte			; skip link and number
		jsr  dir_get_byte
		jsr  dir_get_byte
		jsr  dir_get_byte
	-	jsr  dir_get_char
		bne  -
		rts

		;; > c=1: no more entries, A=error code
		;; > c=0: dir_entry
next_entry:
		ldx  status
		bne  dir_error
		jsr  dir_get_byte
		sta  byte_count
		jsr  dir_get_byte
		ora  byte_count
		beq  dir_eof			; no more lines
		ldx  status
		bne  dir_error

		ldy  #2
		lda  #0
	-	sta  dir_entry,y		; clear length and date
		iny
		cpy  #12
		bne  -
		jsr  dir_get_byte
		ldy  #3
		sta  dir_entry,y
		jsr  dir_get_byte
		ldy  #4
		sta  dir_entry,y

	-	jsr  dir_get_char		; search for beginning of name
		beq  dir_eof			; no name, it's the last line
		cmp  #$22
		bne  -

		lda  #12				; read filename
		sta  byte_count
	-	jsr  dir_get_char
		beq  +
		cmp  #$22
		beq  +
		ldy  byte_count
		cpy  #12+MAX_FILENAME
		beq  -					; (too long, truncate)
		sta  dir_entry,y
		inc  byte_count
		bne  -
	+	ldy  byte_count
		lda  #0
		sta  dir_entry,y		; terminate with $00

	-	jsr  dir_get_char		; file type
		beq  +
		cmp  #" "
		beq  -
	+	ldx  #%00000111			; -rwx
		cmp  #"D"
		bne  +
		ldx  #%10000111			; drwx
	+	txa
		ldy  #1
		sta  dir_entry,y
		dey
		lda  #%00000011			; length and permissions are valid
		sta  dir_entry,y
		lda  byte
		beq  dir_line_end

		jsr  dir_get_char		; 2nd and 3rd character of the type
		beq  dir_line_end
		jsr  dir_get_char
		beq  dir_line_end
		jsr  dir_get_char
		beq  dir_line_end
		cmp  #"<"
		bne  +
		jsr  dir_protected
	+	jsr  dir_get_char
		beq  dir_line_end

		;; long format: " yyyy-mm-dd hh:mm:ss aa ssssssss "
		;; (attributes and size are hexadecimal, the date may be missing)
		cmp  #" "
		bne  dir_attr
		jsr  dir_get_dec		; century
		cmp  #20				; (c=1: 20xx)
		lda  #10
		bcs  +
		lda  #256-90
	+	pha
		jsr  dir_get_dec
		sta  byte_count
		pla
		clc
		adc  byte_count			; years since 1990
		ldy  #6
	-	sta  dir_entry,y
		iny
		sty  dir_index
		cpy  #12
		beq  +
		jsr  dir_get_char		; skip "-", " " or ":"
		jsr  dir_get_dec
		ldy  dir_index
		bne  -
	+	ldy  #0
		lda  #%00000111			; date is valid, too
		sta  dir_entry,y
		jsr  dir_get_char
		jsr  dir_get_char
dir_attr:
		jsr  dir_hex
		and  #1
		beq  +
		jsr  dir_protected
	+	jsr  dir_get_char
		ldy  #5
	-	sty  dir_index
		jsr  dir_get_hex
		ldy  dir_index
		sta  dir_entry,y
		dey
		cpy  #1
		bne  -
	-	jsr  dir_get_char		; skip rest of line
		bne  -
dir_line_end:
	+	clc
		rts

dir_error:
		txa
		and  #iecstatus_eof
		bne  dir_eof
		lda  #lerr_ioerror
		SKIP_WORD
dir_eof:
		lda  #lerr_eof
		sec
		rts

dir_protected:
		ldy  #1
		lda  dir_entry,y
		and  #%11111101
		sta  dir_entry,y
		rts

		;; get a number, two digits
dir_get_dec:
		jsr  dir_get_hex
		pha
		lsr  a
		lsr  a
		lsr  a
		lsr  a
		sta  byte_count
		asl  a
		adc  byte_count
		asl  a
		sta  byte_count			; 6*tens
		pla
		sec
		sbc  byte_count
		rts

dir_get_hex:
		jsr  dir_get_char
dir_hex:						; (A=first digit)
		jsr  +
		asl  a
		asl  a
		asl  a
		asl  a
		sta  byte_count
		jsr  dir_get_char
		jsr  +
		ora  byte_count
		rts
	+	cmp  #"A"
		bcc  +
		adc  #8					; (c=1)
	+	and  #$0f
		rts

		;; get next byte of the directory. "status" is set together with the
		;; last one
dir_get_byte:
		ldy  dir_bufpos
		cpy  dir_bufend
		bne  +
		jsr  read_dirbuf_iec
		ldy  #0
	+	lda  dir_buf,y
		sta  byte
		iny
		sty  dir_bufpos
		cpy  dir_bufend
		bne  +
		lda  dir_bufstat
		sta  status
	+	lda  byte
		clc
		rts

		;; get character of a line, zero at the end (or on error)
dir_get_char:
		lda  status
		bne  +
		jsr  dir_get_byte
		cmp  #0
		rts
	+	lda  #0
		sta  byte
		rts



		;; character conversions
		;; if you want to share files between LNG and other
		;; programms, you have to translate the chacacter encoding
		;;  UNIX: a=97, A=65
		;;  CBM:  a=65, A=193

		;; (the X16 is in ISO mode, no conversion needed)
unix2cbm:
cbm2unix:
		cmp  #0					; (callers expect the Z flag)
		rts

;;; ----------------------------- variables -------------------------------

;;; ZEROpage: ch_state 1
;;; ZEROpage: ch_secadr 1
;;; ZEROpage: ch_device 1
;;; ZEROpage: EOI 1
;;; ZEROpage: buffer 1
;;; ZEROpage: buffer_status 1
;;; ZEROpage: filename_length 1
;;; ZEROpage: fopen_flags 1
;ch_state:	.byte 0	; state of channel (idle/listen/talk)
dir_index:	.byte 0
dir_entry:	.buf DIRSTRUCT_LEN
dir_len:	.byte 0			; length of "$" or "$=L"
dir_device:	.byte 8
dir_path:	.buf FILENAME_MAX+1	; directory, that is being read
dos_cwd:	.byte 1			; 0: DOS is in the root directory
name_sep:	.byte 0
name_base:	.byte 0
name_cnt:	.byte 0
cbm_error:	.byte 0
cbm_tail:	.buf 7			; end of the last message
adrmap:		.byte 0,0,0,0, 0,0,0,0	; 8 possible sec-adrs per device (8..15)

;ch_secadr:	.buf 1	; secondary address
;ch_device:	.buf 1	; device number
;EOI:		.buf 1	; bmi: end of transmission

;buffer:					.buf 1	; last byte sent
;buffer_status:			.buf 1	; bne: buffer valid

filename:		        .buf FILENAME_MAX+FILENAME_MAX+8 ; buffer for name of file (+",p,w")
;filename_length:		.but 1	; length of filename

;fopen_flags:	.buf 1			; mostly used by opendir/readdir

CBMerr_tab:
		.byte 1			; "file deleted" is no error
		.byte 26		; disc with write protection
		.byte 34		; file doesn't exist
		.byte 60		; file already opened for writing
		.byte 62		; file not found
		.byte 63		; file exists
		.byte 65		; no more blocks available 
		.byte 72		; disc or directory full
		.byte 73		; DOS version (no error)
		.byte 70		; no channel available (too many files)
		.byte 67		; illegal track or sector (disc full?)

CBMerr2lng:	
		.byte 0, lerr_readonlyfs, lerr_nosuchfile, lerr_filelocked
		.byte lerr_nosuchfile, lerr_fileexists, lerr_discfull, lerr_discfull
		.byte 0, lerr_toomanyfiles, lerr_discfull

