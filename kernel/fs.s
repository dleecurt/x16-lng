;; for emacs: -*- MODE: asm; tab-width: 4; -*-

		;; filesystem interface

#include <config.h>
#include <system.h>
#include <fs.h>
#include <kerrors.h>

		;; use one SMB for each opened file (lock into fs.h for details)
		;;  byte 0 - major
		;;  byte 1 - minor
		;;  byte 2 - reference counter (read)
		;;  byte 3 - reference counter (write)
		;;  byte 4 - flags
		;;  5..31  - undefined, device specific

		.global ref_increment
		.global io_return_error
		.global io_return
		.global alloc_pfd
		.global fdup

		.global fopen
		.global fputc
		.global fgetc
		.global fclose
		.global fcmd
		.global fopendir
		.global freaddir
		.global fread
		.global fwrite
		.global szu_release
		.global resolve_fileno
		.global fgetdevice

		.global pprefix

#define TEMP_SIZE 140

		;; function: resolve_dev
		;; resolve device from path prefix
		;; changes: syszp(0,1,2)

		;; < A/Y=filename (including path) X->syszp+2
		;; > X/Y=pdminor/pdmajor
resolve_dev:
#ifndef ALWAYS_SZU
		sei
		sta  syszp
		sty  syszp+1
		stx  syszp+2
		ldx  lk_ipid
		lda  #tstatus_szu
		ora  lk_tstatus,x
		sta  lk_tstatus,x
		cli
#else
		sta  syszp
		sty  syszp+1
		stx  syszp+2		
#endif

resolve_path:	ldy  #0
		lda  (syszp),y
		cmp  #"/"		; starts with '/' - full path
		beq  alter_dev
		lda  syszp
		pha
		lda  syszp+1
		pha
		lda  syszp+2		; (getenv changes syszp+2, but it's needed
		pha			; as open mode or command later)
		lda  #<pwd_name
		ldy  #>pwd_name
		jsr  getenv
		tax
		pla
		sta  syszp+2
		txa			; (A=0 if not found)
		beq  .rslv_loc		; no PWD - use the same as current process
		pha			; temp_name is used by all tasks
		tya			; (path_done does the unlock)
		pha
		sec
		ldx  #lsem_path
		jsr  lock
		pla
		tay
		pla
		sta  syszp
		sty  syszp+1
		ldy  #0
	-	lda  (syszp),y		; copy
		beq  +
		sta  temp_name,y
		iny
		bne  -
	+	lda  temp_name-1,y
		cmp  #"/"		; append '/' between path and filename
		beq  +
		lda  #"/"
		sta  temp_name,y
		iny
	+	pla			; restore filename
		sta  syszp+1
		pla
		sta  syszp
		tya
		tax
		ldy  #0
	-	lda  (syszp),y
		sta  temp_name,x
		beq  +
		iny
		inx
		cpx  #TEMP_SIZE
		bne  -
		ldx  #lsem_path		; name is too long
		jsr  unlock
		lda  #lerr_nosuchfile
		sec
		rts

	+	lda  #<temp_name
		ldy  #>temp_name
		sta  syszp
		sty  syszp+1
		bne  resolve_path

.rslv_loc:	pla
		sta  syszp+1
		pla
		sta  syszp

resolve_local:	ldy  #tsp_pdmajor
		lda  (lk_tsp),y
		beq  alter_dev+2
		pha
		iny
		lda  (lk_tsp),y			; load minor
		tax				; x=tsp_pdminor
		pla
		tay				; y=tsp_pdmajor
		clc
		rts

alter_dev:
		ldx  #0
		iny				; Y=1
		lda  (syszp),y			; single '/' in path?
		bne  +				; yes - it's MAJOR_SYS
		inx
		bne  found+1			; (don't skip the end of the name)

	+
	-	lda  pprefix,x
		beq  +
		cmp  (syszp),y
		bne  ++
		iny
		inx
		bne  -		

	+	lda  (syszp),y			; prefix only or terminated with
		beq  found+1			; "/" or ":"
		cmp  #"/"
		beq  found
		cmp  #":"
		beq  found

	-	lda  pprefix,x			; step to next possible prefix
		beq  ++
	+	inx
		bne  -

	+	inx				; skip termination
		inx				; skip major
		inx				; skip minor
		ldy  #1
		lda  pprefix,x
		bne  --

		;; unknown prefix, may be a root-file handled by fs_sys
		;; which is not implemented
		lda  #lerr_nosuchfile
		sec
		rts				; unknown prefix

found:		iny
		tya
		clc
		adc  syszp
		sta  syszp			; skip path prefix
		bcc  +
		inc  syszp+1
	+
		lda  pprefix+1,x		; get major
		tay  
		lda  pprefix+2,x
		tax
		clc
		rts	 ; return with Y=major, X=minor, c=0, [syszp]=file

		;; list of prefixes is hardcoded into the kernel for now
pprefix:
		.text "/"
		.byte 0, MAJOR_SYS,0
		.text "disk8"
		.byte 0, MAJOR_IEC,8
		.text "disk9"
		.byte 0, MAJOR_IEC,9
		.text "console"
		.byte 0, MAJOR_CONSOLE,0
		.text "pipe"
		.byte 0, MAJOR_PIPE,0
		.byte 0

;;; major tables
		;* fopen     - open file
		;fcmd      - do special commands on a file/device
		;fopendir  - open directory
		;fgetattr  - get file attributes
		;fsetattr  - set file attributes
		;* fclose    - close a file or directory
		;* fgetc     - get char
		;* fputc     - put char
		;fseek     - change read/write position
		;flock     - lock file (open it exclusive)
		;freaddir  - read one directory element

mtab_fopen equ [*]-2
		.word fs_pipe_fopen-1
		.word fs_cons_fopen-1
		.word err_notimp-1		; fs_sys
		.word err_notimp-1		; fs_user
		.word fs_iec_fopen-1
		.word err_notimp-1

mtab_fgetc equ [*]-2
		.word fs_pipe_fgetc-1
		.word fs_cons_fgetc-1
		.word err_notimp-1		; fs_sys
		.word fs_user_fgetc-1
		.word fs_iec_fgetc-1
		.word err_notimp-1

mtab_fputc equ [*]-2
		.word fs_pipe_fputc-1
		.word fs_cons_fputc-1
		.word err_notimp-1		; fs_sys
		.word fs_user_fputc-1
		.word fs_iec_fputc-1
		.word err_notimp-1

mtab_fclose equ [*]-2
		.word fs_pipe_fclose
		.word fs_cons_fclose
		.word fs_sys_fclose		; fs_sys
		.word fs_user_fclose
		.word fs_iec_fclose
		.word err_notimp-1

mtab_fcmd equ [*]-2
		.word err_notimp-1		; fs_pipe
		.word err_notimp-1		; fs_cons
		.word err_notimp-1		; fs_sys
		.word err_notimp-1		; fs_user
		.word fs_iec_fcmd-1
		.word err_notimp-1

mtab_fopendir equ [*]-2
		.word err_notimp-1		; fs_pipe
		.word err_notimp-1		; fs_cons
		.word fs_sys_fopendir-1		; fs_sys
		.word err_notimp-1		; fs_user
		.word fs_iec_fopendir-1
		.word err_notimp-1

mtab_freaddir equ [*]-2
		.word err_notimp-1		; fs_pipe
		.word err_notimp-1		; fs_cons
		.word fs_sys_freaddir-1		; fs_sys
		.word err_notimp-1		; fs_user
		.word fs_iec_freaddir-1
		.word err_notimp-1

		;; function: resolve_fileno
		;; get SMB that corresponds to a given fileno
		;;  < X=fileno
		;;  > syszp=SMB, syszp+2=SMB-ID, Y=major*2, X=minor
		;;  > syszp+3=fileno
		;;  > c=error (A=errorcode)
		;; changes: syszp(0,1,2,3)
		;; changes: tmpzp(0,1,2,3,4,5,6,7)

resolve_fileno:
#ifndef ALWAYS_SZU
		sei
		ldy  lk_ipid
		lda  #tstatus_szu
		ora  lk_tstatus,y
		sta  lk_tstatus,y
		cli
#endif
		stx  syszp+3
		cpx  #MAX_FILES
		bcs  err_illfileno
		txa
		adc  #tsp_ftab
		tay
		lda  (lk_tsp),y
		beq  err_illfileno
		sta  syszp+2
		tax
		jsr  get_smbptr
		bcs  err_illfileno		; shoud be kernel-panic
		ldy  #1
		lda  (syszp),y			; major number of used device
		tax
		dey
		lda  (syszp),y
		asl  a
		tay
		rts ; return with syszp=SMB, syszp+2=SMB-ID, Y=major*2, X=minor
		    ;             syszp+3=fileno

err_illfileno:
		sec
		lda  #lerr_illfileno
		rts

		;; function: alloc_pfd
		;; allocate slot in process' file-table
		;; < X = SMB-ID
		;; > X = fd
		;; changes: A,X,Y

alloc_pfd:		
		sei
		ldy  #tsp_ftab
	-	lda  (lk_tsp),y
		beq  +
		iny
		cpy  #tsp_ftab+MAX_FILES
		bne  -
		cli
		lda  #lerr_toomanyfiles
		jmp  catcherr

	+	txa
		sta  (lk_tsp),y
		cli
		tya
		sec
		sbc  #tsp_ftab
		tax
		clc
		rts

;;;******************************************************

		;; release buffer for path names (if in use by this task)
		;; and return the result of the device to the caller

path_done:
		php
		pha
		txa
		pha
		tya
		pha
		ldx  #lsem_path
		jsr  unlock
		jsr  busy_off
		pla
		tay
		pla
		tax
		pla
		plp
		bcs  +
		rts
	+	jmp  catcherr

		;; function: fopendir
		;; open directory for reading with freaddir
		;; < A/Y = filename
		;; > c=0 : X = fileno
		;; > c=1 : A = errno
		;; changes: tmpzp(0,1,2,3,4,5,6,7)
		;; calls: resolve_dev

fopendir:
		jsr  resolve_dev
		bcs  +
		tya
		asl  a
		tay
		jsr  busy_on
		jsr  call_fopendir
		jmp  path_done

call_fopendir:
		lda  mtab_fopendir+1,y
		pha
		lda  mtab_fopendir,y
		pha
		rts

		;; function: fopen
		;; open file 
		;; < A/Y = filename
		;; < X = mode (fmode_ro, fmode_wo, fmode_rw, fmode_a)
		;; > c=0 : X = fileno
		;; > c=1 : A = errno
		;; changes: tmpzp(0,1,2,3,4,5,6,7)
		;; calls: resolve_dev

fopen:
		cpx  #fmode_a+1
		bcs  err_notimp
		jsr  resolve_dev
		bcs  +
		tya
		asl  a
		tay
		jsr  busy_on
		jsr  call_fopen
		jmp  path_done

call_fopen:
		lda  mtab_fopen+1,y
		pha
		lda  mtab_fopen,y
		pha
		rts

err_notimp:
		lda  #lerr_notimp
	+ -	jmp  catcherr

		;; function: fdup
		;; duplicate fd
		;; < X = fileno
		;; > X = new fileno
		;; calls: ref_increment

fdup:
		jsr  resolve_fileno
		bcs  -
		ldx  syszp+2
		jsr  alloc_pfd
		bcs  -
		jsr  ref_increment
_clend:	
#ifndef ALWAYS_SZU
		sei
		ldy  lk_ipid
		lda  #$ff-tstatus_szu
		and  lk_tstatus,y
		sta  lk_tstatus,y
		cli
#endif
		jsr  busy_off
		clc
		rts

		;; function: fclose
		;; close file
		;; < X = fileno, c=error (A=code)
		;; calls: resolve_fileno
		;; calls: smb_free
		;; changes: syszp(0,1)
		;; changes: tmpzp(0,1,2,3,4,5,6,7)

fclose:
		jsr  resolve_fileno
		bcs  -
		jsr  busy_on
		sei				; another atomic section (Grrr..)
		lda  mtab_fclose,y
		sta  _cljmp+1
		lda  mtab_fclose+1,y
		sta  _cljmp+2
		lda  syszp+3			; fileno
		clc
		adc  #tsp_ftab
		tay
		lda  #0
		sta  (lk_tsp),y			; clear fs in process' fs-table

		ldy  #fsmb_flags		; decrease reference counter
		lda  (syszp),y
		and  #fflags_read
		beq  ++
		ldy  #fsmb_rdcnt
		lda  (syszp),y
		sec
		sbc  #1
		bpl  +
		lda  #0				; kernel panic ?
	+	sta  (syszp),y

		ldy  #fsmb_flags
	+	lda  (syszp),y
		and  #fflags_write
		beq  ++
		ldy  #fsmb_wrcnt
		lda  (syszp),y
		sec
		sbc  #1
		bpl  +
		lda  #0				; kernel panic ?
	+	sta  (syszp),y

	+	ldy  #fsmb_rdcnt
		lda  (syszp),y
		ldy  #fsmb_wrcnt
		ora  (syszp),y
		bne  _clend			; don't close this file yet

		lda  syszp+2
		pha				; remember SMB-ID (if it must be freed)
		ldy  #fsmb_major
		lda  (syszp),y
		pha

_cljmp:		jsr  $0000

		;; files: A=error code, if the last bytes couldn't be written
		tax
		pla
		cmp  #MAJOR_IEC
		beq  +
		ldx  #0
	+	pla				; SMB-ID
		tay
		txa
		pha
		tya
		beq  +
		tax
		jsr  smb_free
	+	jsr  _clend
		pla
		bne  +
		rts				; (c=0)
	+	jmp  catcherr

		;; function: fputc
		;; put single byte to stream
		;; < X = fileno, c=blocking
		;; > c=0 : A = byte
		;;   c=1 : A = errno
		;; calls: resolve_fileno

fputc:
		sei
		sta  syszp+5			; data byte
		ror  syszp+4			; flag -> syszp+4
		txa
		pha
		tya
		pha
		jsr  resolve_fileno
		bcs  io_return_error
		lda  mtab_fputc+1,y
		pha
		lda  mtab_fputc,y
		pha
		rts


		;; function: fgetc
		;; get single byte from stream
		;; < X = fileno
		;; > c=0 : A = byte, c=blocking
		;;   c=1 : A = errno
		;; calls: resolve_fileno

fgetc:
		txa
		pha
		tya
		pha
		sei
		ror  syszp+4			; flag -> syszp+4
		jsr  resolve_fileno
		bcs  io_return_error
		lda  mtab_fgetc+1,y
		pha
		lda  mtab_fgetc,y
		pha
		;; syszp: 0/1=SMB-ptr, 2=SMB-ID, 3=fileno, 4=blocking-flag
		;; must return with io_return
		rts

io_return_error:
		sec
		SKIP_BYTE
io_return:
		clc
		sei
		sta  tmpzp
#ifndef ALWAYS_SZU
		ldx  lk_ipid
		lda  lk_tstatus,x
		and  #$ff-tstatus_szu
		sta  lk_tstatus,x
#endif
		pla
		tay
		pla
		tax
		lda  tmpzp
		cli
		bcs  +
		rts

	+	jmp  catcherr

		;; function: fread
		;; read a block. For files this is much faster than fgetc.
		;; < A = fileno
		;; < X = address of parameters (in the zeropage of the task)
		;;       +0/1 address of memory
		;;       +2   RAM bank or 0 (own memory)
		;;       +3/4 number of bytes
		;;       (the block must not exceed the end of the RAM bank)
		;; > c=0 : address and number of bytes are updated. There may be less
		;;         data than wanted, but at least one byte (pipes, console:
		;;         everything that is available, end of a file)
		;;   c=1 : A = errno (lerr_eof..), nothing has been read
		;; changes: A,X,Y, tmpzp(0,1,2,3,4,5,6,7)
		;; calls: resolve_fileno

fread:
		jsr  _blk_start
		bcs  _blk_error
		bne  +
		jmp  fs_iec_fread
	+	lda  syszp+3			; other device, byte by byte
		pha						; fileno
		lda  syszp+4
		pha						; address of parameters
		jsr  szu_release
		ldy  #0					; nothing read yet
_fread_loop:
		pla
		tax
		pha
		lda  3,x
		ora  4,x
		beq  _blk_done
		tya
		eor  #1
		lsr  a					; only wait for the first byte
		tsx
		lda  $102,x
		tax
		jsr  fgetc
		bcs  _fread_end
		pha
		tsx
		lda  $102,x
		tax
		jsr  _blk_access
		pla
		ldy  #0
		sta  (tmpzp),y
		jsr  _blk_step
		ldy  #1
		bne  _fread_loop
_fread_end:
		cpy  #0
		beq  _blk_abort
_blk_done:
		pla
		pla
		clc
		rts
_blk_abort:
		tay
		pla
		pla
		tya
_blk_error:
		jmp  catcherr

		;; function: fwrite
		;; write a block
		;; < A = fileno, X = address of parameters (see fread)
		;; > c=0 : everything has been written, address and number of bytes (0)
		;;         are updated
		;;   c=1 : A = errno
		;; changes: A,X,Y, tmpzp(0,1,2,3,4,5,6,7)
		;; calls: resolve_fileno

fwrite:
		jsr  _blk_start
		bcs  _blk_error
		bne  +
		jmp  fs_iec_fwrite
	+	lda  syszp+3			; other device, byte by byte
		pha						; fileno
		lda  syszp+4
		pha						; address of parameters
		jsr  szu_release
_fwrite_loop:
		pla
		tax
		pha
		lda  3,x
		ora  4,x
		beq  _blk_done
		jsr  _blk_access
		ldy  #0
		lda  (tmpzp),y
		jsr  _blk_step
		tay
		tsx
		lda  $102,x
		tax
		tya
		sec
		jsr  fputc
		bcc  _fwrite_loop
		bcs  _blk_abort

		;; > Z=1: file on disc
_blk_start:
		sei
		stx  syszp+4
		tax
		jsr  resolve_fileno
		bcs  +
		cpy  #MAJOR_IEC+MAJOR_IEC
		clc
	+	rts

		;; prepare access to (tmpzp), X=address of parameters
		;; (IRQ is disabled until _blk_step)
_blk_access:
		sei
		lda  0,x
		sta  tmpzp
		lda  1,x
		sta  tmpzp+1
		lda  0
		sta  tmpzp+2
		lda  2,x
		beq  +
		sta  0
	+	rts

		;; (A unchanged)
_blk_step:
		pha
		lda  tmpzp+2
		sta  0
		cli
		inc  0,x
		bne  +
		inc  1,x
	+	lda  3,x
		bne  +
		dec  4,x
	+	dec  3,x
		pla
		rts

		;; syszp isn't used any more
szu_release:
#ifndef ALWAYS_SZU
		sei
		ldx  lk_ipid
		lda  lk_tstatus,x
		and  #$ff-tstatus_szu
		sta  lk_tstatus,x
		cli
#endif
		rts

		;; function: ref_increment
		;; increase reference counter of stream
		;; according to it's flags (readable/writeable)
		;; < syszp points to fs_smb
		;; changes: Y,A

ref_increment:	
		;; increase reference counter
		ldy  #fsmb_flags
		lda  (syszp),y
		and  #fflags_read
		beq  +
		ldy  #fsmb_rdcnt
		lda  (syszp),y
		adc  #1
		sta  (syszp),y
		ldy  #fsmb_flags

	+	lda  (syszp),y
		and  #fflags_write
		beq  +
		ldy  #fsmb_wrcnt
		lda  (syszp),y
		adc  #1
		sta  (syszp),y
	+	rts

	-	jmp  catcherr

		;; function: fcmd
		;; execute device specific command
		;; < A/Y = filename
		;;   X = command (fcmd_del)
		;; > c=0 : X = fileno
		;;   c=1 : A = errno
		;; changes: tmpzp(0,1,2,3,4,5,6,7)
		;; calls: resolve_dev

fcmd:	
		jsr  resolve_dev
		bcs  -
		tya
		asl  a
		tay
		jsr  busy_on
		jsr  call_fcmd
		jmp  path_done

call_fcmd:
		lda  mtab_fcmd+1,y
		pha
		lda  mtab_fcmd,y
		pha
		rts		

		;; function: freaddir
		;; read single directory entry
		;; < X = fileno, A/Y = dir strcut
		;; > c=0 : A = byte, c=blocking
		;;   c=1 : A = errno
		;; calls: resolve_fileno

freaddir:
		sei
		sta  syszp+5
		sty  syszp+6
		ror  syszp+4			; flag -> syszp+4
		jsr  resolve_fileno
		bcs  -
		lda  mtab_freaddir+1,y
		pha
		lda  mtab_freaddir,y
		pha
		;; syszp: 0/1=SMB-ptr, 2=SMB-ID, 3=fileno, 4=blocking-flag
		;; 5/6=address of struct
		rts

		;; function: fgetdevice
		;; get device (major and minor numbers) of the device
		;; that is responsible for a give stream
		;; < X=stream ID
		;; > X/Y=minor/major
fgetdevice:
		jsr  resolve_fileno
		bcs  -
		tya
		lsr  a
#ifndef ALWAYS_SZU
		pha
		sei
		ldy  lk_ipid
		lda  #$ff-tstatus_szu
		and  lk_tstatus,y
		sta  lk_tstatus,y
		cli
		pla
#endif
		tay
		clc
		rts

;;;******************************************************

pwd_name:	.text "PWD",0
temp_name:	.buf TEMP_SIZE		;; temporary buffer for name resolving
				;; protected by lsem_path
