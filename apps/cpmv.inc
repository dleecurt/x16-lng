		;; for emacs: -*- MODE: asm; tab-width: 4; -*-

		;; cp and mv (MOVE is defined)

#include <system.h>
#include <kerrors.h>
#include <stdio.h>
#include <fs.h>

		start_of_code equ $1000

		args   equ userzp		; argc/argv, later pointer to current argument
		dest   equ userzp+2		; last argument (low byte)
		count  equ userzp+3		; number of files left
		pth    equ userzp+4		; (see path.inc)
		src    equ userzp+6		; fd
		dst    equ userzp+7		; fd
		blk    equ userzp+8		; parameters of fread and fwrite (cp only)

		PATHLEN equ 100

#begindef ERROR(text)
		jsr  print_arg
		ldx  #stderr
		bit  text
		jsr  lkf_strout
		jmp  failed
#enddef

		.org start_of_code

		.byte >LNG_MAGIC,   <LNG_MAGIC
		.byte >LNG_VERSION, <LNG_VERSION
		.byte >(end_of_code-start_of_code+255)
		.byte >start_of_code

#ifdef MOVE
		lda  #8
		jsr  lkf_set_zpsize
#else
		lda  #15
		jsr  lkf_set_zpsize

		lda  #16				; get a large buffer, if possible
	-	sta  bufpages
		jsr  lkf_palloc
		bcc  +
		lsr  bufpages
		lda  bufpages
		bne  -
		lda  #lerr_outofmem
		jmp  lkf_suicerrout
	+	stx  bufpage
#endif

		ldy  #0
		ldx  args				; (argc)
		sty  args
		dex						; skip name of command
		jsr  next_arg
option:
		lda  (args),y
		cmp  #"-"
		bne  opt_end
		iny
		lda  (args),y
		cmp  #"f"
		bne  howto
		sta  force
		iny
		lda  (args),y
		bne  howto
		iny
		dex
		jmp  option
howto:
		ldx  #stderr
		bit  howto_txt
		jsr  lkf_strout
		lda  #1
		rts

opt_end:
		cpx  #2					; need at least two names
		bcc  howto
		dex
		stx  count
		tya
		pha
	-	jsr  next_arg
		dex
		bne  -
		sty  dest
		pla
		sta  args				; first source

		;; is the last one a directory ?
		tya
		ldy  args+1
		jsr  is_dir
		lda  #0
		bcs  +
		lda  #$80
	+	sta  to_dir
		bmi  file_loop
		lda  count
		cmp  #2
		bcc  file_loop
		lda  dest
		sta  args
		lda  #1					; (nothing else to do)
		sta  count
		ERROR(txt_nodir)

file_loop:
		;; absolute path of the destination

		lda  dest
		ldy  args+1
		jsr  abs_path
		bcs  toolong
		cpx  #2					; ("/")
		bcc  copy_dest
		bit  to_dir
		bpl  copy_dest
		ldy  #0					; search last component of the source
		sty  tmp
	-	lda  (args),y
		beq  ++
		iny
		cmp  #"/"
		bne  -
		lda  (args),y			; ("dir/" -> "dir")
		beq  +
		sty  tmp
		jmp  -
	+ +	ldy  tmp
		lda  #"/"
	-	sta  path,x
		inx
		cpx  #PATHLEN-1
		bcs  toolong
		lda  (args),y
		beq  +
		iny
		cmp  #"/"
		bne  -
	+	lda  #0
		sta  path,x
copy_dest:
		ldx  #PATHLEN-1
	-	lda  path,x
		sta  dest_path,x
		dex
		bpl  -

		;; and of the source

		lda  args
		ldy  args+1
		jsr  abs_path
		bcc  +
toolong:
		ERROR(txt_toolong)
	+
		;; The disc ignores upper and lower case

		ldx  #$ff
	-	inx
		lda  path,x
		jsr  to_lower
		sta  tmp
		lda  dest_path,x
		jsr  to_lower
		cmp  tmp
		bne  +
		cmp  #0
		bne  -
		ERROR(txt_same)
	+
		;; is the source a directory ?

		lda  path_ref
		ldy  path_ref+1
		jsr  is_dir

#ifdef MOVE
		bcs  move_file

		;; The DOS can't move directories, just rename them. So everything
		;; in front of the last component must be the same

		ldx  #0
		stx  tmp
	-	lda  path,x
		beq  +
		inx
		cmp  #"/"
		bne  -
		stx  tmp				; (start of last component)
		jmp  -
	+	ldx  #0
	-	cpx  tmp
		beq  +
		lda  path,x
		cmp  dest_path,x
		bne  ++
		inx
		bne  -
	+ -	lda  dest_path,x
		beq  move_file
		inx
		cmp  #"/"
		bne  -
	+	ERROR(txt_movedir)

move_file:
		;; "/disk8/dest=source"
		;; (must be the same device)

		ldx  #0
	-	lda  path,x
		beq  move_err
		cmp  dest_path,x
		bne  move_dev
		sta  rename,x
		inx
		cmp  #"/"
		bne  -
		cpx  #1
		beq  -
		stx  tmp
		ldy  tmp
	-	lda  dest_path,x
		beq  +
		cmp  #"="
		beq  move_err
		sta  rename,y
		inx
		iny
		bne  -
	+	lda  #"="
		sta  rename,y
		iny
		ldx  tmp
	-	lda  path,x
		sta  rename,y
		beq  +
		cmp  #"="
		beq  move_err
		inx
		iny
		bne  -
	+
		lda  rename_ref
		ldy  rename_ref+1
		ldx  #fcmd_rename
		jsr  fcmd
		bcc  next_file
		cmp  #lerr_fileexists
		bne  move_err
		lda  force
		beq  exists
		jsr  remove_dest
		lda  rename_ref
		ldy  rename_ref+1
		ldx  #fcmd_rename
		jsr  fcmd
		bcc  next_file
move_err:
		ERROR(txt_moveerr)
move_dev:
		ERROR(txt_device)

		bit  rename
rename_ref equ *-2

#else
		bcs  +
		ERROR(txt_isdir)
	+
		lda  path_ref
		ldy  path_ref+1
		ldx  #fmode_ro
		jsr  fopen
		bcc  +
		ERROR(txt_read)
	+	stx  src
		jsr  open_dest
		bcc  +
		cmp  #lerr_fileexists
		bne  copy_nodest
		lda  force
		beq  copy_exists
		jsr  remove_dest
		jsr  open_dest
		bcc  +
copy_nodest:
		ldx  src
		jsr  fclose
		ERROR(txt_write)
copy_exists:
		ldx  src
		jsr  fclose
		jmp  exists
	+	stx  dst

copy_loop:
		jsr  init_block
		lda  bufpages
		sta  blk+4
		lda  src
		ldx  #blk
		jsr  fread
		bcs  copy_end
		sec						; number of bytes that have been read
		lda  #0
		sbc  blk+3
		tay
		lda  bufpages
		sbc  blk+4
		jsr  init_block
		sty  blk+3
		sta  blk+4
		lda  dst
		ldx  #blk
		jsr  fwrite
		bcc  copy_loop
copy_failed:
		ldx  dst
		jsr  fclose
copy_failed2:
		ldx  src
		jsr  fclose
		jsr  remove_dest		; (not complete)
		ERROR(txt_ioerr)
copy_end:
		cmp  #lerr_eof
		bne  copy_failed
		ldx  dst
		jsr  fclose
		bcs  copy_failed2
		ldx  src
		jsr  fclose
		jmp  next_file

init_block:
		ldx  #0
		stx  blk
		stx  blk+2				; (own memory)
		stx  blk+3
		ldx  bufpage
		stx  blk+1
		rts

open_dest:
		lda  dest_ref
		ldy  dest_ref+1
		ldx  #fmode_wo
		jmp  fopen
#endif

exists:
		ERROR(txt_exists)

failed:	lda  #1
		sta  exitcode
next_file:
		ldy  #0
		jsr  next_arg
		tya
		clc
		adc  args
		sta  args
		dec  count
		bne  file_loop
		lda  exitcode
		rts

		;; move Y behind the argument at (args),y
next_arg:
	-	lda  (args),y
		beq  +
		iny
		bne  -
	+	iny
		rts

print_arg:
		ldy  #0
	-	lda  (args),y
		beq  +
		sec
		ldx  #stderr
		jsr  fputc
		iny
		bne  -
	+	rts

		;; c=0: A/Y is a directory
is_dir:
		jsr  fopendir
		bcs  +
		jsr  fclose
		clc
	+	rts

remove_dest:
		lda  dest_ref
		ldy  dest_ref+1
		ldx  #fcmd_del
		jmp  fcmd

to_lower:
		cmp  #"A"
		bcc  +
		cmp  #"Z"+1
		bcs  +
		ora  #$20
	+	rts

		bit  path
path_ref equ *-2
		bit  dest_path
dest_ref equ *-2

#include "path.inc"

		RELO_END ; no more code to relocate

txt_pwd:
		.text "PWD",0
txt_nodir:
		.text ": not a directory"
		.byte $0a,$00
txt_toolong:
		.text ": path is too long"
		.byte $0a,$00
txt_same:
		.text ": source and destination are the same"
		.byte $0a,$00
txt_exists:
		.text ": destination exists (-f overwrites)"
		.byte $0a,$00
#ifdef MOVE
txt_movedir:
		.text ": can't move a directory to another one"
		.byte $0a,$00
txt_moveerr:
		.text ": can't move"
		.byte $0a,$00
txt_device:
		.text ": can't move to another device"
		.byte $0a,$00
howto_txt:
		.text "Usage: mv [-f] source destination",$0a
		.text "       mv [-f] source ... directory"
		.byte $0a,$00
#else
txt_isdir:
		.text ": is a directory, not copied"
		.byte $0a,$00
txt_read:
		.text ": can't read"
		.byte $0a,$00
txt_write:
		.text ": can't create destination"
		.byte $0a,$00
txt_ioerr:
		.text ": i/o error, not copied (disc full?)"
		.byte $0a,$00
howto_txt:
		.text "Usage: cp [-f] source destination",$0a
		.text "       cp [-f] source ... directory"
		.byte $0a,$00
#endif

bufpage:	.buf 1
bufpages:	.buf 1
force:		.byte 0
exitcode:	.byte 0
to_dir:		.byte 0
tmp:		.byte 0
path:		.buf PATHLEN
dest_path:	.buf PATHLEN
#ifdef MOVE
rename:		.buf PATHLEN+PATHLEN
#endif

end_of_code:
