		;; IEC bus routines
		;; (serial kind of IEC, only using the signals
		;;  DATA, CLOCK and ATN)

#include <config.h>

#include MACHINE_H
#include <system.h>
#include <kerrors.h>
#include <fs.h>
#include <zp.h>

# define FILENAME_MAX 24		; (room for a short path, see HAVE_PATH)

		.global fs_iec_fopen
		.global fs_iec_fopendir
		.global fs_iec_fclose
		.global fs_iec_fgetc
		.global fs_iec_fputc
		.global fs_iec_fcmd
		.global fs_iec_freaddir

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

		;; print error message
		jsr  get_byte
	-	jsr  get_byte
		bcs  +
		lda  status
		beq  -

	+
		;; read until the end, otherwise the next message won't start with
		;; its first byte
	-	lda  status
		bne  +
		jsr  get_byte
		jmp  -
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
		jsr  enter_atomic

		ldy  #0
		sty  fopen_flags		; clear all fopen-flags

	-	lda  (syszp),y
		jsr  unix2cbm
		cmp  #0
		sta  filename,y
		beq  +
		iny
		cpy  #FILENAME_MAX
		bne  -
		lda  (syszp),y
		beq  +
name_too_long:					; (cut off it might be another file)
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
		lda  dir_open
		bne  toomanyf			; (only one at a time)
		inc  dir_open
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
		jsr  leave_atomic
		lda  byte_count			; (error code)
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
leave_all:
		jsr  leave_atomic

		;; we're ready for get_byte

	-	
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

fs_iec_fclose:
		jsr  enter_atomic
		jsr  disable_nmi
		SPEED_1MHZ				; switch to 1MHz
		jsr  close_channel
		ldy  #fsmb_flags
		lda  (syszp),y
		and  #fflags_write
		beq  +
		jsr  write_behind
	+
		ldy  #iecsmb_secadr
		lda  (syszp),y
		sta  ch_secadr
		ldy  #fsmb_minor
		lda  (syszp),y
		sta  ch_device		
		jsr check_64net2_flag
		jsr  close_iec_file
		SPEED_MAX				; switch to fast mode
		jsr  enable_nmi
		lda  ch_secadr
		and  #$0f
		tay
		ldx  ch_device
		jsr  free_secadr
		jsr  leave_atomic
		jmp  -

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
		bne  +
		sty  dir_open
		rts
	+
		lda  btab2r-2,y
		eor  #$ff
		and  adrmap-8,x
		sta  adrmap-8,x
		rts

		;; pass local semaphore
enter_atomic:
		sec						; blocking
		ldx  #lsem_iec
		jmp  lock

		;; release local semaphore
leave_atomic:
		ldx  #lsem_iec
		jmp  unlock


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
		lda  syszp+2
		cmp  #fcmd_del
		beq  +
		cmp  #fcmd_chdir
		bne  -

	+	pha
		stx  syszp+3
		jsr  enter_atomic
		ldy  #0
	-	lda  (syszp),y
		beq  +
		iny
		cpy  #FILENAME_MAX+1
		bne  -
		pla
		jmp  name_too_long
	+
		jsr  disable_nmi
		SPEED_1MHZ				; switch to 1MHz mode
		jsr  close_channel

		ldx  syszp+3
		stx  ch_device
		jsr check_64net2_flag

		;; open-name is command

		pla
		cmp  #fcmd_chdir
		beq  _chdir

_del:		lda  #83				; "s"
		sta  filename
		ldx  #1
		bne  +
_chdir:		lda  #67				; "c"
		sta  filename
		lda  #68				; "d"
		sta  filename+1
		ldx  #2
	+	lda  #58				; ":"
		sta  filename,x
		inx
		ldy  #0
	-	lda  (syszp),y
		jsr  unix2cbm
		cmp  #0
		sta  filename,x
		beq  +
		iny
		inx
		cpy  #FILENAME_MAX
		bne  -
	+	txa
		tay
		jsr  readout_errchannel+2
		pha
		jsr  leave_atomic
		SPEED_MAX				; switch to fast mode
		jsr  enable_nmi
		pla
		bne  +
		clc
		rts

	+	lda  byte_count
		SKIP_WORD
	-	lda  #lerr_deverror
		SKIP_WORD
	-	lda  #lerr_nosuchdir
_jtocatcherr:
		jmp  catcherr

		;; iec_opendir
		;;  open directory on iec-device

		;; syszp=dirname
		;; X=minor (device number)
fs_iec_fopendir:
		cpx  #8
		bcc  --
		cpx  #16
		bcs  --

		;; only the current directory can be opened (empty name). The name
		;; "=L" is for the long format of the DOS, this takes longer, but has
		;; got the exact length and the date
		ldy  #0
		lda  (syszp),y
		beq  +
		cmp  #"="
		bne  -
	+
		stx  syszp+3
		jsr  enter_atomic

		lda  #$80
		sta  fopen_flags
		lda  #fmode_ro
		sta  syszp+2

		lda  #"$"
		sta  filename
		ldy  #0
	-	lda  (syszp),y
		beq  +
		iny
		sta  filename,y
		cpy  #3
		bne  -
	+	iny
		tya
		jmp  _raw_fopen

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

	-	jmp  readdir_eof
to_dir_error:	
		jmp  dir_error

fs_iec_freaddir:
		ldy  #iecsmb_dirstate
		lda  (syszp),y
		bpl  -					; (can not readdir from normal file)
		ldx  syszp+5
		ldy  syszp+6
		stx  syszp+2
		sty  syszp+3			; pointer to dir-structure
		jsr  prep_inchannel
		bcs  _jtocatcherr

		;; formatted directory (as displayed by BASIC), every line is
		;;   .buf 2    - link (0 after the last line)
		;;   .buf 2    - length in blocks of 256 bytes
		;;   .text     - "name" in quotes, type, "<" if write protected
		;;   .byte 0
		;; the first line is the name of the disc, the last one (without
		;; quotes) tells the free space

		ldy  #iecsmb_dirstate
		lda  (syszp),y
		and  #$40
		bne  next_entry

		lda  #$c0				; header is skipped only once
		sta  (syszp),y
		jsr  get_byte			; skip load address
		jsr  get_byte
		ldx  status
		bne  to_dir_error
		jsr  dir_skip_bytes		; skip link and number
		jsr  dir_skip_line

next_entry:
		ldx  status
		bne  to_dir_error
		jsr  get_byte
		sta  byte_count
		jsr  get_byte
		ora  byte_count
		beq  to_readdir_eof		; no more lines
		ldx  status
		bne  to_dir_error

		ldy  #2
		lda  #0
	-	sta  (syszp+2),y		; clear length and date
		iny
		cpy  #12
		bne  -
		jsr  get_byte
		ldy  #3
		sta  (syszp+2),y
		jsr  get_byte
		ldy  #4
		sta  (syszp+2),y

	-	jsr  dir_get_char		; search for beginning of name
		beq  to_readdir_eof		; no name, it's the last line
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
		sta  (syszp+2),y
		inc  byte_count
		bne  -
	+	ldy  byte_count
		lda  #0
		sta  (syszp+2),y		; terminate with $00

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
		sta  (syszp+2),y
		dey
		lda  #%00000011			; length and permissions are valid
		sta  (syszp+2),y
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
	-	sta  (syszp+2),y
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
		sta  (syszp+2),y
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
		sta  (syszp+2),y
		dey
		cpy  #1
		bne  -
	-	jsr  dir_get_char		; skip rest of line
		bne  -
dir_line_end:
	+	jmp  leave_all

to_readdir_eof:
		ldy  #iecsmb_status
		lda  #iecstatus_eof
		sta  (syszp),y
		jmp  readdir_eof

dir_protected:
		ldy  #1
		lda  (syszp+2),y
		and  #%11111101
		sta  (syszp+2),y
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

dir_skip_bytes:					; skip 4 bytes
		jsr  +
	+	jsr  +
	+	jmp  get_byte

dir_skip_line:
		jsr  dir_get_char
		bne  dir_skip_line
		rts

		;; get character of a line, zero at the end (or on error)
dir_get_char:
		lda  status
		bne  +
		jsr  get_byte
		cmp  #0
		rts
	+	lda  #0
		sta  byte
		rts


dir_error:
		txa
		and  #iecstatus_eof
		bne  readdir_eof		
readdir_ioerr:
		lda  #lerr_ioerror
		SKIP_WORD
readdir_eof:
		lda  #lerr_eof
		pha
		jsr  leave_all
		pla
		jmp  catcherr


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
dir_open:	.byte 0			; channel 0 is in use
dir_index:	.byte 0
adrmap:		.byte 0,0,0,0, 0,0,0,0	; 8 possible sec-adrs per device (8..15)

;ch_secadr:	.buf 1	; secondary address
;ch_device:	.buf 1	; device number
;EOI:		.buf 1	; bmi: end of transmission

;buffer:					.buf 1	; last byte sent
;buffer_status:			.buf 1	; bne: buffer valid

filename:		        .buf FILENAME_MAX+4 ; buffer for name of file (+",p,w")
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

