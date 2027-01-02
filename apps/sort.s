		;; for emacs: -*- MODE: asm; tab-width: 4; -*-

		;; sort lines
		;;
		;; The text is read into the memory in parts of up to 4K and 255 lines.
		;; These are sorted and written to two "tapes" in RAM banks as sorted
		;; runs. Then the runs are merged, always two into one, until there are
		;; only two left. These are merged into the output.
		;; tape = run, run, ..., 0,0,0
		;; run  = line, line, ..., 0

#include <system.h>
#include <kerrors.h>
#include <stdio.h>
#include <fs.h>

		CPAGES  equ 16			; size of the parts
		LPAGES  equ 4			; maximal length of a line (with newline)
		MAXBANKS equ 64			; for each tape

		start_of_code equ $1000

		.org start_of_code

		.byte >LNG_MAGIC,   <LNG_MAGIC
		.byte >LNG_VERSION, <LNG_VERSION
		.byte >(end_of_code-start_of_code+255)
		.byte >start_of_code

#include "lines.h"
		flags  equ LNZP			; (see below)
		field  equ LNZP+1		; number of fields to skip
		cptr   equ LNZP+2		; pointer into the current part
		nlines equ LNZP+4		; number of lines in it
		nruns  equ LNZP+5		; number of runs (16 bit)
		tp     equ LNZP+7		; pointer to the buffer of a tape
		src    equ LNZP+9
		cp     equ LNZP+11		; parameters of bank_copy (7 bytes)
		p1     equ LNZP+18		; compare: lines and current positions
		p2     equ LNZP+20
		q1     equ LNZP+22
		q2     equ LNZP+24		; (must follow q1)
		tmp    equ LNZP+26
		gap    equ LNZP+27
		idx    equ LNZP+28
		jdx    equ LNZP+29
		have1  equ LNZP+30		; $80: there's a line from the first tape
		have2  equ LNZP+31
		intape equ LNZP+32		; 0 or 2
		outtape equ LNZP+33		; 0..3 or $ff=stdout
		neg    equ LNZP+34		; (+0 and +2, see numeric)
		digits equ LNZP+35		; (same)
		ZPEND  equ LNZP+38

		F_FOLD   equ $80
		F_NUM    equ $40
		F_REV    equ $20
		F_UNIQUE equ $10

		lda  #ZPEND-userzp
		jsr  lkf_set_zpsize
		lda  #0
		sta  flags
		sta  field
		sta  nruns
		sta  nruns+1
		sta  nlines
		jsr  ln_init
		lda  #CPAGES
		jsr  lkf_palloc
		nop
		stx  chunk
		lda  #1					; list of banks
		jsr  lkf_palloc
		nop
		stx  banktab
		lda  #4					; buffers of the tapes
		jsr  lkf_palloc
		nop
		txa
		ldx  #0
	-	sta  t_buf,x
		clc
		adc  #1
		inx
		cpx  #4
		bne  -
		jsr  ln_buffer
		jsr  new_part

		;; ---------------------------------------------------------------
		;; read all files
next_file:
		jsr  ln_open
		bcs  read_done
next_line:
		jsr  ln_get
		bcs  file_end
		jsr  add_line
		bcc  next_line
		lda  line				; no room left, try again
		pha
		lda  line+1
		pha
		jsr  write_part
		pla
		sta  line+1
		pla
		sta  line
		jsr  new_part
		jsr  add_line
		bcc  next_line
		ldx  #stderr
		bit  txt_toolong
		jsr  lkf_strout
		lda  #1
		jmp  lkf_suicide
file_end:
		jsr  ln_close
		jmp  next_file

read_done:
		lda  nruns
		ora  nruns+1
		bne  +

		;; everything is in the memory, tapes aren't needed
		lda  #$ff
		sta  outtape
		jsr  sort_part
		jsr  put_part
		jmp  finish

	+	lda  nlines
		beq  +
		jsr  write_part
	+	ldx  #0
		stx  intape
		jsr  close_tape
		ldx  #1
		jsr  close_tape

		lda  #0					; the part isn't needed any more, use the
		sta  p1					; memory for a line of each tape
		sta  p2
		lda  chunk
		sta  p1+1
		clc
		adc  #LPAGES
		sta  p2+1

pass:
		lda  nruns+1
		bne  +
		lda  nruns
		cmp  #3
		bcs  +
		ldx  #$ff				; last pass
		stx  outtape
		jsr  merge
finish:
		jsr  ln_flush
		lda  #0
		rts
	+
		lda  intape				; other two tapes for the output
		eor  #2
		tax
		stx  outtape
		jsr  open_tape
		inx
		jsr  open_tape
		jsr  merge
		lda  outtape
		and  #2
		sta  intape
		tax
		jsr  close_tape
		inx
		jsr  close_tape
		jmp  pass

ln_option:
		cmp  #"k"
		beq  get_field
		ldx  #4
	-	cmp  opt_char-1,x
		beq  +
		dex
		bne  -
		sec
		rts
	+	lda  opt_flag-1,x
		ora  flags
		sta  flags
		clc
		rts
get_field:
		jsr  ln_number
		bcs  +
		ldx  lp+1
		bne  +
		ldx  lp
		beq  +
		dex
		stx  field
		clc
		rts
	+	sec
		rts

		;; ---------------------------------------------------------------
		;; lines in the memory

new_part:
		lda  #0
		sta  nlines
		sta  cptr
		lda  chunk
		sta  cptr+1
		rts

		;; add current line
		;; > c=1: no room (lines with more than LPAGES pages never fit)
add_line:
		ldx  nlines
		inx
		beq  al_full
		lda  cptr
		sta  ptr_lo,x			; (number 1...)
		sta  q1
		lda  cptr+1
		sta  ptr_hi,x
		sta  q1+1
		lda  line
		sta  src
		lda  line+1
		sta  src+1
		lda  chunk
		clc
		adc  #CPAGES
		sta  tmp				; end of the memory
		lda  cptr+1
		cmp  tmp
		bcs  al_full
		lda  #0
		sta  idx				; length
		sta  idx+1
		ldy  #0
al_loop:
		lda  (src),y
		beq  al_skip			; (0 is used as a mark on the tapes)
		sta  (q1),y
		cmp  #$0a
		beq  al_end
		inc  q1
		bne  +
		inc  q1+1
		lda  q1+1
		cmp  tmp
		bcs  al_full
	+	inc  idx
		bne  al_skip
		inc  idx+1
		lda  idx+1
		cmp  #LPAGES
		bcs  al_toolong
al_skip:
		inc  src
		bne  al_loop
		inc  src+1
		bne  al_loop
al_end:
		inc  q1
		bne  +
		inc  q1+1
	+	lda  q1
		sta  cptr
		lda  q1+1
		sta  cptr+1
		inc  nlines
		clc
		rts
al_toolong:
		lda  #0					; (so it doesn't fit next time)
		sta  nlines
al_full:
		sec
		rts

		;; sort the pointers 1..nlines (shellsort)
sort_part:
		ldx  #5
		stx  passnum
so_gap:
		ldx  passnum
		lda  gaps-1,x
		sta  gap
		sta  idx
so_next:
		lda  idx
		cmp  nlines
		bcs  so_gap_done
		inc  idx
		ldx  idx
		stx  jdx
		lda  ptr_lo,x
		sta  p2
		lda  ptr_hi,x
		sta  p2+1
so_shift:
		sec						; while (j>gap && line[j-gap]>x)
		lda  jdx
		sbc  gap
		beq  so_insert
		bcc  so_insert
		tax
		lda  ptr_lo,x
		sta  p1
		lda  ptr_hi,x
		sta  p1+1
		jsr  compare			;   line[j]=line[j-gap]
		beq  so_same
		bcc  so_insert
so_move:
		ldx  jdx
		lda  p1
		sta  ptr_lo,x
		lda  p1+1
		sta  ptr_hi,x
		txa
		sec
		sbc  gap
		sta  jdx
		jmp  so_shift
so_same:
		lda  p2					; keep the original order
		cmp  p1
		lda  p2+1
		sbc  p1+1
		bcc  so_move
so_insert:
		ldx  jdx
		lda  p2
		sta  ptr_lo,x
		lda  p2+1
		sta  ptr_hi,x
		jmp  so_next
so_gap_done:
		dec  passnum
		bne  so_gap
		rts

		;; write sorted lines
put_part:
		lda  #0
		sta  idx
pp_loop:
		lda  idx
		cmp  nlines
		beq  pp_done
		inc  idx
		ldx  idx
		lda  ptr_lo,x
		sta  p2
		lda  ptr_hi,x
		sta  p2+1
		lda  flags
		and  #F_UNIQUE
		beq  pp_put
		lda  idx
		cmp  #1
		beq  pp_put
		lda  prev				; same as previous one ?
		sta  p1
		lda  prev+1
		sta  p1+1
		jsr  compare
		beq  pp_loop
pp_put:
		lda  p2
		sta  prev
		sta  line
		lda  p2+1
		sta  prev+1
		sta  line+1
		jsr  put_line
		jmp  pp_loop
pp_done:
		rts

		;; sort part and write it as a run to the next tape
write_part:
		jsr  sort_part
		lda  nruns
		ora  nruns+1
		bne  +
		tax
		jsr  open_tape			; first run: start the tapes
		inx
		jsr  open_tape
	+	lda  nruns
		and  #1
		sta  outtape
		jsr  put_part
		jsr  put_mark
		inc  nruns
		bne  +
		inc  nruns+1
	+	rts

		;; ---------------------------------------------------------------
		;; merge the runs of tape intape and intape+1

merge:
		lda  #0
		sta  nruns
		sta  nruns+1
		ldx  intape
		jsr  rewind_tape
		inx
		jsr  rewind_tape
mg_run:
		jsr  get_first
		jsr  get_second
		lda  have1
		ora  have2
		bpl  mg_done
mg_loop:
		bit  have1
		bpl  mg_only2
		bit  have2
		bpl  mg_first
		jsr  compare
		beq  mg_equal
		bcc  mg_first
mg_second:
		lda  p2
		sta  line
		lda  p2+1
		sta  line+1
		jsr  put_line
		jsr  get_second
		jmp  mg_loop
mg_equal:
		lda  flags
		and  #F_UNIQUE
		beq  mg_first
		jsr  get_second			; (forget it)
mg_first:
		lda  p1
		sta  line
		lda  p1+1
		sta  line+1
		jsr  put_line
		jsr  get_first
		jmp  mg_loop
mg_only2:
		bit  have2
		bmi  mg_second

		inc  nruns				; end of both runs
		bne  +
		inc  nruns+1
	+	lda  outtape
		bmi  mg_run
		jsr  put_mark
		lda  outtape
		eor  #1
		sta  outtape
		jmp  mg_run
mg_done:
		ldx  intape
		jsr  free_tape
		inx
		jmp  free_tape

get_first:
		lda  p1
		sta  q1
		lda  p1+1
		sta  q1+1
		ldx  intape
		jsr  get_line
		ror  have1
		rts
get_second:
		lda  p2
		sta  q1
		lda  p2+1
		sta  q1+1
		ldx  intape
		inx
		jsr  get_line
		ror  have2
		rts

		;; ---------------------------------------------------------------
		;; tapes. X=number of tape (0..3, unchanged)

		;; start writing
open_tape:
		lda  #$ff
		sta  t_bank,x
		lda  #0
		sta  t_pos,x
		;; (falls through)

		;; append a bank to the tape
next_bank:
		inc  t_bank,x
		lda  t_bank,x
		cmp  #MAXBANKS
		bcs  no_memory
		txa
		pha
		jsr  lkf_bank_alloc
		bcs  no_memory
		stx  tmp
		pla
		tax
		jsr  bank_ptr
		lda  tmp
		sta  (tp),y
		lda  #$a0
		sta  t_page,x
		rts
no_memory:
		lda  #lerr_outofmem
		jmp  lkf_suicerrout

		;; > (tp),y = entry of current bank
bank_ptr:
		lda  #0
		sta  tp
		lda  banktab
		sta  tp+1
		txa
		asl  a
		asl  a
		asl  a
		asl  a
		asl  a
		asl  a
		ora  t_bank,x
		tay
		rts

		;; end of writing
close_tape:
		lda  #0
		jsr  put_byte
		lda  #0
		jsr  put_byte
		lda  #0
		jsr  put_byte
		lda  t_pos,x			; write rest of the buffer
		beq  +
		jsr  write_buffer
	+	lda  t_bank,x
		sta  t_last,x
		lda  t_page,x			; (bank hasn't been used)
		cmp  #$a0
		bne  +
		jsr  bank_ptr
		txa
		pha
		lda  (tp),y
		tax
		jsr  lkf_bank_free
		pla
		tax
		dec  t_last,x
	+	rts

		;; start reading
rewind_tape:
		lda  #0
		sta  t_bank,x
		sta  t_pos,x
		lda  #$a0
		sta  t_page,x
		jmp  read_buffer

		;; release the rest
free_tape:
		lda  t_last,x
		cmp  t_bank,x
		bcc  +
		jsr  bank_ptr
		txa
		pha
		lda  (tp),y
		tax
		jsr  lkf_bank_free
		pla
		tax
		inc  t_bank,x
		jmp  free_tape
	+	rts

put_mark:						; end of a run
		ldx  outtape
		lda  #0
put_byte:
		ldy  #0
		sty  tp
		ldy  t_buf,x
		sty  tp+1
		ldy  t_pos,x
		sta  (tp),y
		inc  t_pos,x
		bne  +
		jmp  write_buffer
	+	rts

		;; write current line to outtape
put_line:
		ldx  outtape
		bpl  +
		jmp  ln_put
	+	sec
		lda  line
		sbc  t_pos,x
		sta  src
		lda  line+1
		sbc  #0
		sta  src+1
		lda  #0
		sta  tp
		lda  t_buf,x
		sta  tp+1
		ldy  t_pos,x
pl_loop:
		lda  (src),y
		sta  (tp),y
		iny
		beq  pl_full
		cmp  #$0a
		bne  pl_loop
		tya
		sta  t_pos,x
		rts
pl_full:
		inc  src+1
		pha
		jsr  write_buffer
		lda  #0
		sta  tp
		sta  t_pos,x
		tay
		lda  t_buf,x
		sta  tp+1
		pla
		cmp  #$0a
		bne  pl_loop
		rts

		;; read line to (q1)
		;; > c=1: ok, c=0: end of the run
get_line:
		lda  #0
		sta  tp
		lda  t_buf,x
		sta  tp+1
		sec
		lda  q1
		sbc  t_pos,x
		sta  q1
		bcs  +
		dec  q1+1
	+	ldy  t_pos,x
		lda  (tp),y
		beq  gl_mark
gl_loop:
		lda  (tp),y
		sta  (q1),y
		iny
		beq  gl_page
		cmp  #$0a
		bne  gl_loop
gl_done:
		tya
		sta  t_pos,x
		sec
		rts
gl_mark:
		inc  t_pos,x
		bne  +
		jsr  read_buffer
	+	clc
		rts
gl_page:
		inc  q1+1
		pha
		jsr  read_buffer
		lda  #0
		sta  tp
		tay
		lda  t_buf,x
		sta  tp+1
		pla
		cmp  #$0a
		bne  gl_loop
		beq  gl_done

		;; buffer -> bank
write_buffer:
		jsr  prepare
		sta  cp+5				; bank
		lda  t_buf,x
		sta  cp+1
		lda  t_page,x
		sta  cp+4
		lda  #0
		sta  cp+2
		jsr  copy_page
		bcs  +
		jmp  next_bank
	+	rts

		;; bank -> buffer
read_buffer:
		lda  t_last,x
		cmp  t_bank,x
		bcc  rb_ret				; (that was all)
		jsr  prepare
		sta  cp+2				; bank
		lda  t_page,x
		sta  cp+1
		lda  t_buf,x
		sta  cp+4
		lda  #0
		sta  cp+5
		jsr  copy_page
		bcs  rb_ret
		jsr  bank_ptr			; bank is empty now
		txa
		pha
		lda  (tp),y
		tax
		jsr  lkf_bank_free
		pla
		tax
		inc  t_bank,x
		lda  #$a0
		sta  t_page,x
rb_ret:	rts

prepare:
		lda  #0
		sta  cp
		sta  cp+3
		sta  cp+6				; 256 bytes
		jsr  bank_ptr
		lda  (tp),y
		rts

		;; > c=0: this was the last page of the bank
copy_page:
		txa
		pha
		ldx  #cp
		clc
		jsr  lkf_bank_copy
		pla
		tax
		inc  t_page,x
		lda  #$bf
		cmp  t_page,x
		rts

		;; ---------------------------------------------------------------
		;; compare lines (p1) and (p2)
		;; > Z=1: equal, c=1: (p1) is behind (p2)

compare:
		lda  p1
		sta  q1
		lda  p1+1
		sta  q1+1
		lda  p2
		sta  q2
		lda  p2+1
		sta  q2+1
		lda  flags
		and  #F_FOLD+F_NUM
		ora  field
		beq  co_text			; the simple case
		lda  field
		beq  +
		ldx  #0
		jsr  skip_fields
		ldx  #q2-q1
		jsr  skip_fields
	+	bit  flags
		bvc  co_fold
		jsr  numeric
		jmp  co_key
co_fold:
		jsr  text_fold
co_key:
		bne  co_result
		lda  flags				; same key
		and  #F_UNIQUE
		bne  co_equal
		lda  p1					; then compare the whole line
		sta  q1
		lda  p1+1
		sta  q1+1
		lda  p2
		sta  q2
		lda  p2+1
		sta  q2+1
co_text:
		ldy  #0
ct_loop:
		lda  (q1),y
		cmp  (q2),y
		bne  ct_diff
		cmp  #$0a
		beq  co_equal
		iny
		bne  ct_loop
		inc  q1+1
		inc  q2+1
		bne  ct_loop
co_equal:
		lda  #0					; (Z=1)
		rts
ct_diff:						; end of the line is the smallest character
		cmp  #$0a
		beq  ct_less
		lda  (q2),y
		cmp  #$0a
		beq  co_result			; (c=1)
		lda  (q1),y
		cmp  (q2),y
		jmp  co_result
ct_less:
		clc
co_result:						; c=1: greater, never equal
		lda  flags
		and  #F_REV
		beq  co_ret
		rol  a					; (reverse c)
		eor  #1
		lsr  a
co_ret:	lda  #1					; (Z=0)
		rts

		;; text, upper case = lower case
text_fold:
		ldy  #0
tf_loop:
		lda  (q2),y
		jsr  fold
		sta  tmp
		lda  (q1),y
		jsr  fold
		cmp  tmp
		bne  tf_diff
		cmp  #$0a
		beq  co_equal
		iny
		bne  tf_loop
		inc  q1+1
		inc  q2+1
		bne  tf_loop
tf_diff:
		cmp  #$0a
		clc
		beq  tf_ret1
		ldx  tmp
		cpx  #$0a
		beq  tf_ret1			; (c=1)
		cmp  tmp
tf_ret1:
		php
		pla
		and  #$fd				; (Z=0)
		pha
		plp
		rts

fold:
		bit  flags
		bpl  +
		cmp  #$61
		bcc  +
		cmp  #$7b
		bcs  +
		and  #$df
	+	rts

		;; (q1,x): skip "field" fields and the spaces behind them
skip_fields:
		lda  field
		sta  tmp
		beq  skip_blanks
	-	jsr  skip_blanks
		cmp  #$0a
		beq  sf_ret
	-	jsr  next_char
		jsr  is_blank
		bcc  +
		bne  -
	+	dec  tmp
		bne  --
skip_blanks:
		lda  (q1,x)
		jsr  is_blank
		bne  sf_ret
		bcc  sf_ret
		jsr  next_char
		jmp  skip_blanks
sf_ret:	rts

next_char:
		inc  q1,x
		bne  +
		inc  q1+1,x
	+	lda  (q1,x)
		rts

		;; > Z=1: space or tab, c=0: end of line
is_blank:
		cmp  #" "
		beq  +
		cmp  #9
		beq  +
		cmp  #$0a
		bne  +
		clc
		rts						; (Z=1, so check c first)
	+	sec
		rts

		;; compare numbers at (q1) and (q2)
		;; > Z=1: equal, c=1: (q1) is greater
numeric:
		ldx  #0
		jsr  parse
		ldx  #q2-q1
		jsr  parse
		lda  neg
		cmp  neg+2
		beq  nu_same
		lda  neg+2				; positive number is greater
		asl  a					; (c=1: second one is negative)
		lda  #1
		rts
nu_same:
		lda  digits				; more digits: greater
		cmp  digits+2
		bne  nu_diff
		ldx  digits
		beq  nu_fraction
	-	lda  (q2),y
		sta  tmp
		lda  (q1),y
		cmp  tmp
		bne  nu_diff
		iny
		dex
		bne  -
nu_fraction:
		tya						; q1=q1+y, q2=q2+y
		clc
		adc  q1
		sta  q1
		bcc  +
		inc  q1+1
		clc
	+	tya
		adc  q2
		sta  q2
		bcc  +
		inc  q2+1
	+	ldx  #0					; missing digits are zeros
		jsr  point
		ldx  #q2-q1
		jsr  point
nf_loop:
		ldx  #q2-q1
		jsr  fraction
		sta  tmp
		ldx  #0
		jsr  fraction
		cmp  tmp
		bne  nu_diff
		cmp  #0
		bne  nf_loop
		lda  (q1,x)				; end of both ?
		jsr  is_digit
		bcc  nf_loop
		ldx  #q2-q1
		lda  (q1,x)
		jsr  is_digit
		bcc  nf_loop
		lda  #0					; equal
		rts
nu_diff:						; (c=1: greater)
		lda  neg
		bpl  +
		rol  a					; both are negative: reverse it
		eor  #1
		lsr  a
	+	lda  #1
		rts

		;; skip ".", if there is one
point:
		lda  (q1,x)
		cmp  #"."
		beq  next_char
		lda  #$0a				; no fraction
		rts

		;; > A=digit 0..9 (0 if there are no more digits)
fraction:
		lda  (q1,x)
		jsr  is_digit
		bcs  +
		pha
		jsr  next_char
		pla
		and  #15
		rts
	+	lda  #0
		rts

		;; (q1,x) -> first digit that isn't zero, digits,x=number of digits
		;; > Y=0
parse:
		jsr  skip_blanks
		ldy  #0
		sty  neg,x
		sty  digits,x
		cmp  #"-"
		bne  +
		ror  neg,x				; (c=1)
		jsr  next_char
	+ -	cmp  #"0"
		bne  +
		jsr  next_char
		jmp  -
	+	lda  q1,x
		pha
		lda  q1+1,x
		pha
	-	lda  (q1,x)
		jsr  is_digit
		bcs  +
		inc  digits,x
		jsr  next_char
		jmp  -
	+	lda  digits,x
		bne  +
		lda  (q1,x)				; "-0" is zero
		cmp  #"."
		beq  +
		sty  neg,x
	+	pla
		sta  q1+1,x
		pla
		sta  q1,x
		rts

		;; > c=0: yes
is_digit:
		cmp  #"0"
		bcc  +
		cmp  #"9"+1
		rts
	+	sec
		rts

#include "lines.inc"

		RELO_END ; no more code to relocate

txt_usage:
		.text "usage: sort [-fnru] [-k field] [file ...]",$0a
		.text "  -n numbers   -r reverse   -f ignore case",$0a
		.text "  -u only one of equal lines   -k compare from this field on",$0a,0
txt_noopen:
		.text ": can't open",$0a,0
txt_toolong:
		.text "sort: line is too long",$0a,0

opt_char:	.byte "f","n","r","u"
opt_flag:	.byte F_FOLD, F_NUM, F_REV, F_UNIQUE
gaps:		.byte 1,4,13,40,121

passnum:	.buf 1
chunk:		.buf 1
banktab:	.buf 1
prev:		.buf 2
t_buf:		.buf 4				; page
t_pos:		.buf 4				; position in the buffer
t_page:		.buf 4				; next page of the bank ($a0..$bf)
t_bank:		.buf 4				; current bank (index of banktab)
t_last:		.buf 4				; last one (reading)
ptr_lo:		.buf 256
ptr_hi:		.buf 256

end_of_code:
