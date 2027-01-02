		;; for emacs: -*- MODE: asm; tab-width: 4; -*-
		;; ls - list directory
		;;
		;; The directory is only read once, every entry is compared with all
		;; names given in the commandline. (names may contain wildcards)

		;; coauthor of the first version: bburns@wso.williams.edu

#include <system.h>
#include <kerrors.h>
#include <stdio.h>
#include <fs.h>

		start_of_code equ $1000

		args   equ userzp		; argc/argv, later pointer to current argument
		argno  equ userzp+2		; number of current argument (0=first)
		pos    equ userzp+3		; start of arguments (low byte)
		value  equ userzp+4		; 32bit
		digit  equ userzp+8
		star   equ userzp+9
		tmp    equ userzp+10

		ZPSIZE equ 11
		MAXARG equ 128

		.org start_of_code

		.byte >LNG_MAGIC,   <LNG_MAGIC
		.byte >LNG_VERSION, <LNG_VERSION
		.byte >(end_of_code-start_of_code+255)
		.byte >start_of_code

		lda  #ZPSIZE
		jsr  lkf_set_zpsize

		;; close stdin channel
		ldx  #stdin
		jsr  fclose
		nop

		ldx  #MAXARG-1
		lda  #0
	-	sta  found,x
		dex
		bpl  -

		;; parse commandline
		ldy  #0
		sty  args				; (args)=commandline
		jsr  next_arg			; skip name of command
option:
		lda  (args),y
		cmp  #"-"
		bne  opt_end
opt_next:
		iny
		lda  (args),y
		beq  opt_done
		ldx  #$80
		cmp  #"l"
		bne  +
		stx  long_flag
		beq  opt_next
	+	cmp  #"a"
		bne  +
		stx  list_all_flag
		beq  opt_next
	+	cmp  #"h"
		bne  howto
		stx  human_flag
		beq  opt_next
opt_done:
		iny
		bne  option

howto:
		ldx  #stderr
		bit  howto_txt
		jsr  lkf_strout
		lda  #1
		rts						; exit(1)

opt_end:
		sty  pos
		lda  (args),y
		bne  have_names

		;; no names, whole directory
		lda  #0
		sta  use_names
		jsr  open_default
		bcs  to_error
		jsr  list
		jmp  finish

to_error:
		jmp  lkf_suicerrout

		;; names of directories are listed at once ("/" or "/disk8")
have_names:
		lda  #0
		sta  use_names
		jsr  first_arg
dir_loop:
		ldx  argno
		cpx  #MAXARG
		bcs  howto
		jsr  open_named
		bcs  +
		ldx  argno
		lda  #1
		sta  found,x
		jsr  list
		jmp  ++
	+	lda  #1					; (at least one, that's not a directory)
		sta  use_names
	+	jsr  step_arg
		bne  dir_loop

		lda  use_names
		beq  finish

		;; search other names in the current directory
		jsr  open_default
		bcs  +
		jsr  list
	+
		;; what's left ?
		jsr  first_arg
rest_loop:
		ldx  argno
		lda  found,x
		bne  rest_next
		ldy  #0					; file in another directory ?
	-	lda  (args),y
		beq  +
		cmp  #"*"
		beq  rest_missing
		cmp  #"?"
		beq  rest_missing
		iny
		bne  -
	+	lda  args
		ldy  args+1
		ldx  #fmode_ro
		jsr  fopen
		bcs  rest_missing
		jsr  fclose
		ldx  #stdout
		jsr  print_arg
		jmp  rest_next
rest_missing:
		ldx  #stderr
		bit  no_such_txt
		jsr  lkf_strout
		ldx  #stderr
		jsr  print_arg
		lda  #1
		sta  exitcode
rest_next:
		jsr  step_arg
		bne  rest_loop

finish:
		lda  exitcode
		rts

		;; go to the argument behind the one at (args),y
next_arg:
	-	lda  (args),y
		beq  +
		iny
		bne  -
	+	iny
		rts

first_arg:
		lda  pos
		sta  args
		lda  #0
		sta  argno
		rts

		;; next argument, z=1 if there's none
step_arg:
		ldy  #0
		jsr  next_arg
		tya
		clc
		adc  args
		sta  args
		inc  argno
		ldy  #0
		lda  (args),y
		rts

		;; print argument to X
print_arg:
		ldy  #0
	-	lda  (args),y
		beq  +
		sec
		jsr  fputc
		nop
		iny
		bne  -
	+	lda  #10
		sec
		jsr  fputc
		nop
		rts

		;; open current directory, the long format is slower but has got the
		;; date and the length in bytes

open_default:
		bit  long_flag
		bpl  +
		lda  long_name_ref
		ldy  long_name_ref+1
		jsr  fopendir
		bcc  ++
	+	lda  empty_name_ref
		ldy  empty_name_ref+1
		jsr  fopendir
	+	stx  fd
		rts

		bit  long_name
long_name_ref equ *-2
		bit  empty_name
empty_name_ref equ *-2
		bit  path
path_ref equ *-2
		bit  dir_struct
dir_struct_ref equ *-2

		;; try to open (args) as directory
open_named:
		ldy  #0
		lda  (args),y
		cmp  #"="				; (reserved for the DOS)
		beq  open_fail
		bit  long_flag
		bpl  open_short
		cmp  #"/"
		bne  open_short

	-	lda  (args),y			; <name>/=L
		sta  path,y
		beq  +
		iny
		cpy  #24
		bne  -
		beq  open_short
	+	lda  path-1,y
		cmp  #"/"
		bne  +
		dey
	+	ldx  #0
	-	lda  long_suffix,x
		sta  path,y
		beq  +
		iny
		inx
		bne  -
	+	lda  path_ref
		ldy  path_ref+1
		jsr  fopendir
		bcc  open_ok

open_short:
		lda  args
		ldy  args+1
		jsr  fopendir
open_ok:
		stx  fd
		rts
open_fail:
		sec
		rts

		;; list directory fd, if use_names is set, then just the entries that
		;; match one of the arguments

list:
		lda  args
		pha
		lda  argno
		pha
list_loop:
		sec
		lda  dir_struct_ref
		ldy  dir_struct_ref+1
		ldx  fd
		jsr  freaddir
		bcs  list_end

		lda  use_names
		bne  list_names

		bit  list_all_flag
		bmi  list_print
		lda  dir_struct+12		; first char of filename
		cmp  #"."
		beq  list_loop			; hide files beginning with "."
		bne  list_print

list_names:
		lda  #0
		sta  tmp				; (matches)
		jsr  first_arg
	-	jsr  match
		bcc  +
		lda  #1
		sta  tmp
		ldx  argno
		sta  found,x
	+	jsr  step_arg
		bne  -
		lda  tmp
		beq  list_loop

list_print:
		bit  long_flag
		bpl  +
		jsr  print_perm
		jsr  print_size
		jsr  print_date
	+	ldx  #stdout
		bit  dir_struct+12		; position of filename
		jsr  lkf_strout
		nop
		lda  #$0a
		jsr  out
		jmp  list_loop

list_end:
		cmp  #lerr_eof
		beq  +
		jmp  lkf_suicerrout
	+	ldx  fd
		jsr  fclose
		nop
		pla
		sta  argno
		pla
		sta  args
		rts

		;; compare filename with (args), which may contain "*" and "?"
		;; > c=1: match
match:
		ldy  #0
		ldx  #0
		lda  dir_struct+12		; wildcards don't match hidden files
		cmp  #"."
		bne  +
		cmp  (args),y
		beq  +
		bit  list_all_flag
		bpl  match_no
	+	lda  #$ff
		sta  star
match_loop:
		lda  (args),y
		cmp  #"*"
		beq  match_star
		cmp  #0
		beq  match_end
		cmp  dir_struct+12,x
		beq  +
		cmp  #"?"
		bne  match_back
		lda  dir_struct+12,x
		beq  match_no			; end of name
	+	iny
		inx
		bne  match_loop
match_end:
		lda  dir_struct+12,x
		beq  match_yes
match_back:						; try again with next character behind "*"
		lda  star
		cmp  #$ff
		beq  match_no
		ldx  starname
		lda  dir_struct+12,x
		beq  match_no
		inc  starname
		inx
		ldy  star
		jmp  match_loop
match_star:
		iny
		sty  star
		stx  starname
		jmp  match_loop
match_no:
		clc
		rts
match_yes:
		sec
		rts

print_perm:
		lda  dir_struct
		and  #$01				; perm field valid ?
		bne  +
		ldx  #stdout
		bit  noperm_txt
		jsr  lkf_strout			; (don't replace with jmp!)
		rts
	+	ldx  #"d"
		lda  #$80
		jsr  mout
		ldx  #"r"
		lda  #$04
		jsr  mout
		ldx  #"w"
		lda  #$02
		jsr  mout
		ldx  #"x"
		lda  #$01
		jsr  mout
space:	lda  #" "

out:	sec
		ldx  #stdout
		jsr  fputc
		nop
		rts

mout:	and  dir_struct+1
		bne  +
		ldx  #"-"
	+	txa
		jmp  out

print_size:
		lda  dir_struct
		and  #$02				; size field valid ?
		bne  +
		ldx  #stdout
		bit  nosize_txt
		jsr  lkf_strout			; (don't replace with jmp!)
		rts

	+	ldx  #3
	-	lda  dir_struct+2,x
		sta  value,x
		dex
		bpl  -

		lda  #" "
		sta  unit
		bit  human_flag
		bpl  print_value
		ldx  #0
	-	lda  value+1			; less than 1024 ?
		and  #$fc
		ora  value+2
		ora  value+3
		beq  print_value
		inx
		lda  units-1,x
		sta  unit
		clc						; value=(value+1023)/1024
		lda  value
		adc  #$ff
		lda  value+1
		adc  #3
		sta  value
		lda  value+2
		adc  #0
		sta  value+1
		lda  value+3
		adc  #0
		sta  value+2
		lda  #0
		rol  a
		sta  value+3
		ldy  #2
	-	lsr  value+3
		ror  value+2
		ror  value+1
		ror  value
		dey
		bne  -
		beq  --

		;; print value (decimal, 32bit), 10 characters
print_value:
		ldy  #0					; (number of digits)
	-	lda  #0					; divide by 10
		ldx  #32
	-	asl  value
		rol  value+1
		rol  value+2
		rol  value+3
		rol  a
		cmp  #10
		bcc  +
		sbc  #10
		inc  value
	+	dex
		bne  -
		ora  #"0"
		sta  digits,y
		iny
		lda  value
		ora  value+1
		ora  value+2
		ora  value+3
		bne  --

		sty  digit
		ldy  #9
	-	cpy  digit
		bcc  +
		jsr  space
		dey
		bne  -
	+ -	lda  digits,y
		jsr  out
		dey
		bpl  -
		bit  human_flag
		bpl  +
		lda  unit
		jsr  out
	+	jmp  space

		;; yyyy-mm-dd hh:mm
print_date:
		lda  dir_struct
		and  #$04
		bne  +
		ldx  #stdout			; (long format isn't supported)
		bit  nodate_txt
		jsr  lkf_strout			; (don't replace with jmp!)
		rts

	+	ldx  #"1"
		ldy  #"9"
		lda  dir_struct+6		; year-1990
		clc
		adc  #90
		cmp  #100
		bcc  +
		sbc  #100
		ldx  #"2"
		ldy  #"0"
	+	pha
		txa
		jsr  out
		tya
		jsr  out
		pla
		jsr  out2
		lda  #"-"
		jsr  out
		lda  dir_struct+7
		jsr  out2
		lda  #"-"
		jsr  out
		lda  dir_struct+8
		jsr  out2
		jsr  space
		lda  dir_struct+9
		jsr  out2
		lda  #":"
		jsr  out
		lda  dir_struct+10
		jsr  out2
		jmp  space

		;; two digits
out2:	ldx  #"0"
	-	cmp  #10
		bcc  +
		sbc  #10
		inx
		bne  -
	+	pha
		txa
		jsr  out
		pla
		ora  #"0"
		jmp  out

		RELO_END ; no more code to relocate

units:	.text "KMG"

no_such_txt:
		.text "No such file or directory: "
		.byte $00

howto_txt:
		.text "Usage: ls [-alh] [file|dir ...]"
		.byte $0a,$00

noperm_txt:  ;"drwx "
		.text ".... ",0

nosize_txt:  ;"      1234 "
		.text "         . ",0

nodate_txt:  ;"2026-12-31 23:59 "
		.text "................ ",0

long_suffix:
		.text "/"
long_name:
		.text "=L"
empty_name:
		.byte 0

long_flag:		.byte 0		; short is default
list_all_flag:	.byte 0		; default is to hide files beginning with "."
human_flag:		.byte 0
exitcode:		.byte 0

use_names:	.buf 1
fd:			.buf 1
starname:	.buf 1
unit:		.buf 1
digits:		.buf 10
path:		.buf 30
found:		.buf MAXARG
dir_struct:
		.buf DIRSTRUCT_LEN

end_of_code:
