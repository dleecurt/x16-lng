		;; for emacs: -*- MODE: asm; tab-width: 4; -*-

		;; vi - small full screen editor with the commands of vi
		;; (see help/vi.html)

		;; The text is kept in up to 7 RAM banks (8K each), which belong to
		;; this process in addition to the one of the program. It's used like
		;; a single block of memory with addresses $0000-$dfff. Use get_pp,
		;; get_cur, store and copy_... to access it:
		;;
		;;  buf      tend           ystart      ustart      bend
		;;   | text   |  (free)      | yanked    | undo      |
		;;
		;; Every line ends with $0a, also the last one. There's always at
		;; least one line.
		;;
		;; A change of the text is always "n bytes at upos are replaced by
		;; m other bytes", so to undo it, the deleted bytes (undo buffer) and
		;; the number of new bytes (uins) is all that is needed.

#include <system.h>
#include <stdio.h>
#include <fs.h>
#include <kerrors.h>

		start_of_code equ $1000

		args   equ userzp		; argc/argv, later pointer to filename
		buf    equ userzp+2
		tend   equ userzp+4
		ystart equ userzp+6
		ustart equ userzp+8
		bend   equ userzp+10
		cur    equ userzp+12	; cursor
		top    equ userzp+14	; first line on screen
		ls     equ userzp+16	; start of line with cursor (after refresh)
		sptr   equ userzp+18	; used by copy_up/copy_down
		dptr   equ userzp+20
		cnt    equ userzp+22
		pos    equ userzp+24	; arguments of the edit functions
		len    equ userzp+26
		src    equ userzp+28
		pp     equ userzp+30	; general purpose pointer
		qq     equ userzp+32
		count  equ userzp+34	; repeat count of a command
		cur0   equ userzp+36	; cursor before motion
		vcol   equ userzp+38	; column on (infinitely wide) screen
		bp     equ userzp+40	; 7 bytes, parameters of lkf_bank_copy
		rstart equ userzp+48	; range of an operator
		rend   equ userzp+50
		tmp    equ userzp+52
		key    equ userzp+54
		row    equ userzp+55
		mtype  equ userzp+56	; motion 0=exclusive, 1=inclusive, 2=lines
		op     equ userzp+57	; pending operator (d,c,y) or 0
		cset   equ userzp+58	; count has been given

		ZPSIZE equ 59
		MAXNAME equ 79
		MAXLINE equ 60
		KEYMAX  equ 16

#begindef MOVW(from,into)
		lda  from
		sta  into
		lda  from+1
		sta  into+1
#enddef

		;; c=1, if left >= right
#begindef CMPW(left,right)
		lda  left
		cmp  right
		lda  left+1
		sbc  right+1
#enddef

#begindef INCW(var)
		inc  var
		bne  iw%%next,pcur%%
		inc  var+1
iw%%pcur%%:
#enddef

#begindef DECW(var)
		lda  var
		bne  dw%%next,pcur%%
		dec  var+1
dw%%pcur%%:
		dec  var
#enddef

		;; sum = left + right
#begindef ADDW(left,right,sum)
		clc
		lda  left
		adc  right
		sta  sum
		lda  left+1
		adc  right+1
		sta  sum+1
#enddef

		;; diff = left - right
#begindef SUBW(left,right,diff)
		sec
		lda  left
		sbc  right
		sta  diff
		lda  left+1
		sbc  right+1
		sta  diff+1
#enddef

#begindef SAY(text)
		ldx  #stdout
		bit  text
		jsr  lkf_strout
#enddef

#begindef STATUS(text)
		jsr  clear_status
		SAY(text)
#enddef

		.org start_of_code

		.byte >LNG_MAGIC,   <LNG_MAGIC
		.byte >LNG_VERSION, <LNG_VERSION
		.byte >(end_of_code-start_of_code+255)
		.byte >start_of_code

		lda  #ZPSIZE
		jsr  lkf_set_zpsize
		jsr  lkf_break_key		; CTRL+c is a normal key

		lda  args
		cmp  #3
		bcc  args_ok

		ldx  #stderr
		bit  txt_howto
		jsr  lkf_strout
		lda  #1
		rts

args_ok:
		ldx  #0
		stx  name
		cmp  #2
		bne  no_name
		ldy  #0
		sty  args
get_name1:
		iny						; skip command name
		lda  (args),y
		bne  get_name1
		iny
get_name2:
		lda  (args),y
		sta  name,x
		beq  no_name
		iny
		inx
		cpx  #MAXNAME
		bne  get_name2
		lda  #0
		sta  name,x

no_name:
		ldx  args+1
		jsr  lkf_free

		ldy  #tsp_termwx
		lda  (lk_tsp),y
		sta  wx
		iny
		lda  (lk_tsp),y
		sta  wy
		sec
		sbc  #1
		sta  rows

		ldx  #stdin
		jsr  lkf_fgetdevice
		sty  input_major

		lda  #1
		jsr  lkf_palloc
		nop						; exit on error
		stx  vpage

		;; get memory for the text, up to 7 RAM banks

		ldy  #0
alloc1:	sty  tmp
		jsr  lkf_bank_alloc
		bcs  alloc2
		ldy  tmp
		txa
		sta  banks,y
		iny
		cpy  #7
		bne  alloc1
		sty  tmp
alloc2:	lda  tmp
		bne  alloc3
		lda  #lerr_outofmem
		jmp  lkf_suicerrout
alloc3:	asl  a
		asl  a
		asl  a
		asl  a
		asl  a
		sta  bend+1
		sta  ustart+1
		sta  ystart+1
		lda  #0
		sta  buf
		sta  buf+1
		sta  bend
		sta  ustart
		sta  ystart
		MOVW(buf,tend)

		jsr  load_file

		MOVW(buf,cur)
		MOVW(buf,top)
		lda  #0
		sta  hoffs
		sta  hoffs+1
		sta  wcol
		sta  wcol+1
		lda  #3
		sta  dirty

		SAY(txt_clear)
		lda  rows
		jsr  set_region
		jsr  show_info

;----------------------------------------------------------------------------
; command mode
;----------------------------------------------------------------------------

main:
		jsr  fix_cursor
		jsr  refresh
		jsr  clear_count
		sta  op
main_key:
		jsr  getkey
		jsr  get_digit
		bcs  main_key
		MOVW(cur,cur0)

		lda  key
		cmp  #$7f				; DEL = x
		bne  main_key2
		lda  #"x"
		sta  key
main_key2:
		cmp  #"d"
		beq  to_operator
		cmp  #"c"
		beq  to_operator
		cmp  #"y"
		beq  to_operator

		;; abbreviations of operators and motions
		ldx  #0
short1:	lda  short_tab,x
		beq  short3
		cmp  key
		beq  short2
		inx
		inx
		inx
		bne  short1
short2:	lda  short_tab+2,x
		sta  pushed				; read motion from here
		lda  short_tab+1,x
		sta  key
to_operator:
		jmp  operator

short3:	lda  key
		cmp  #"i"
		beq  c_insert
		cmp  #"a"
		beq  c_append
		cmp  #"I"
		beq  c_insert_bol
		cmp  #"A"
		beq  c_append_eol
		cmp  #"o"
		beq  c_open
		cmp  #"O"
		beq  c_open_above
		cmp  #"p"
		beq  c_put
		cmp  #"P"
		beq  c_put
		cmp  #"r"
		beq  c_replace
		cmp  #"J"
		beq  c_join
		cmp  #"u"
		beq  c_undo
		cmp  #"Z"
		beq  c_zz
		cmp  #":"
		beq  c_ex
		cmp  #7					; CTRL+g
		beq  c_info
		cmp  #12				; CTRL+l
		beq  c_redraw
		cmp  #27
		beq  c_escape

		jsr  do_motion
		bcc  to_main
		MOVW(cur0,cur)
unknown:
		lda  #7					; beep
		jsr  out
to_main:
		jmp  main

c_escape:
		jsr  clear_status
		jmp  main

c_redraw:
		SAY(txt_clear)
		lda  #3
		jsr  set_dirty
		jmp  main

c_info:
		jsr  show_info
		jmp  main

c_insert_bol:
		jsr  m_first_nonblank
		jmp  c_insert

c_append_eol:
		MOVW(cur,pp)
		jsr  line_end
		MOVW(pp,cur)
		jmp  c_insert

c_append:
		jsr  get_cur
		cmp  #10
		beq  c_insert			; empty line
		INCW(cur)
c_insert:
		jsr  begin_change
		jmp  insert_mode

c_open:
		MOVW(cur,pp)
		jsr  line_end
		MOVW(pp,cur)
		jsr  begin_change
		lda  #10
		jsr  insert_char		; (cursor is on the new line afterwards)
		jmp  insert_mode

c_open_above:
		jsr  m_bol
		jsr  begin_change
		lda  #10
		jsr  insert_char
		DECW(cur)
		lda  #0
		sta  dirty_prev
		jmp  insert_mode

c_zz:	jsr  getkey
		cmp  #"Z"
		bne  unknown
		lda  modified
		beq  c_zz1
		jsr  save_own
		bcs  to_main
c_zz1:	jmp  leave

c_ex:	jsr  ex_command
		jmp  main

		;; replace "count" characters by the next one that is typed

c_replace:
		jsr  getkey
		cmp  #27
		beq  c_escape
		cmp  #10
		beq  repl0
		cmp  #9
		beq  repl0
		cmp  #32
		bcc  unknown
repl0:	jsr  default_count
		MOVW(cur,pp)
		MOVW(count,len)
repl1:	jsr  get_pp
		cmp  #10
		beq  unknown			; not enough characters in this line
		INCW(pp)
		jsr  dec_count
		bne  repl1
		MOVW(cur,pos)
		jsr  delete_range
		bcs  to_main
		lda  key
		cmp  #10
		bne  repl2
		jsr  insert_char		; just one newline
		jmp  repl4
repl2:	lda  key
		jsr  insert_char
		DECW(len)
		lda  len
		ora  len+1
		bne  repl2
		DECW(cur)
repl4:	jmp  main

		;; append next line to current line

c_join:
		MOVW(cur,pp)
		jsr  line_end
		MOVW(pp,pos)
		INCW(pp)
		jsr  at_end
		bcs  unknown			; there's no next line
join1:	jsr  get_pp
		cmp  #32
		beq  join2
		cmp  #9
		bne  join3
join2:	INCW(pp)
		jmp  join1
join3:	sta  key				; first character of the next line
		SUBW(pp,pos,len)
		jsr  delete_range
		MOVW(pos,cur)
		bcs  to_main
		lda  key				; need a space in between ?
		cmp  #10
		beq  join4
		cmp  #41				; ")"
		beq  join4
		MOVW(cur,pp)
		jsr  is_bol
		beq  join4				; first line was empty
		DECW(pp)
		jsr  get_pp
		cmp  #32
		beq  join4
		cmp  #9
		beq  join4
		lda  #32
		jsr  insert_char
		DECW(cur)
join4:	lda  #2
		jsr  set_dirty
		jmp  main

		;; put yanked text

c_put:
		SUBW(ustart,ystart,tmp)
		lda  tmp
		ora  tmp+1
		beq  unknown			; nothing to put
		lda  yank_lines
		beq  put2
		lda  key
		cmp  #"P"
		beq  put1
		MOVW(cur,pp)
		jsr  line_end
		MOVW(pp,cur)
		INCW(cur)
		jmp  put3
put1:	jsr  m_bol
		jmp  put3
put2:	lda  key
		cmp  #"P"
		beq  put3
		jsr  get_cur
		cmp  #10
		beq  put3				; empty line
		INCW(cur)
put3:	jsr  begin_change
		jsr  default_count
put4:	MOVW(cur,pos)
		SUBW(ustart,ystart,len)
		jsr  open_gap
		bcs  put5
		MOVW(ystart,sptr)
		MOVW(pos,dptr)
		MOVW(len,cnt)
		jsr  copy_down
		ADDW(uins,len,uins)
		lda  #1
		sta  modified
		jsr  dec_count
		bne  put4
		jmp  put6
put5:	jsr  no_memory
put6:	lda  #2
		jsr  set_dirty
		lda  yank_lines
		beq  put7
		CMPW(cur,tend)
		bcc  put8
		jmp  put9				; (out of memory at the end of the file)
put8:	jsr  m_first_nonblank
put9:	jmp  main

		;; single line: cursor on last new character, else on the first one
put7:	lda  uins
		ora  uins+1
		beq  put9
		MOVW(cur,pp)
		jsr  line_end
		ADDW(cur,uins,tmp)
		CMPW(pp,tmp)
		bcc  put9
		MOVW(tmp,cur)
		DECW(cur)
		jmp  main

		;; undo last change (or undo the last undo)

c_undo:
		lda  undo_valid
		beq  undo_none
		SUBW(bend,ustart,len)
		ADDW(len,uins,tmp)		; is there enough memory ?
		ADDW(tmp,tend,tmp)
		bcs  undo_nomem
		CMPW(ystart,tmp)
		bcs  undo1
undo_nomem:
		jsr  no_memory
		jmp  main
undo_none:
		STATUS(txt_noundo)
		jmp  main

undo1:	MOVW(upos,pos)
		jsr  check_top
		jsr  open_gap
		MOVW(ustart,sptr)
		MOVW(pos,dptr)
		MOVW(len,cnt)
		jsr  copy_down			; reinsert old text
		MOVW(len,tmp)
		ADDW(pos,len,pos)
		MOVW(pos,src)
		MOVW(uins,len)
		jsr  set_undo			; new text goes to the undo buffer
		jsr  close_gap
		MOVW(tmp,uins)
		MOVW(upos,cur)
		lda  #1
		sta  modified
		lda  #3
		jsr  set_dirty
		jmp  main

;----------------------------------------------------------------------------
; operators
;----------------------------------------------------------------------------

		;; < key = d,c or y

operator:
		lda  key
		sta  op
		MOVW(count,count1)
		lda  cset
		sta  cset1
		jsr  clear_count
oper1:	jsr  getkey
		jsr  get_digit
		bcs  oper1

		lda  cset1				; 2d3w = d6w
		beq  oper4
		lda  cset
		bne  oper2
		MOVW(count1,count)
		jmp  oper3
oper2:	MOVW(count,tmp)
		lda  #0
		sta  count
		sta  count+1
oper2b:	ADDW(count,tmp,count)
		DECW(count1)
		lda  count1
		ora  count1+1
		bne  oper2b
oper3:	lda  #1
		sta  cset
oper4:
		lda  key
		cmp  #27
		beq  oper_cancel
		cmp  op
		beq  oper_lines

		;; "cw" doesn't change the space behind a word
		lda  op
		cmp  #"c"
		bne  oper5
		lda  key
		and  #$df				; "W" or "w"
		cmp  #"W"
		bne  oper5
		jsr  set_bigword
		MOVW(cur,pp)
		jsr  class
		cmp  #0
		beq  oper5
		jsr  default_count
		jsr  m_change_word
		jmp  oper6

oper5:	lda  key
		jsr  do_motion
		bcc  oper6
		MOVW(cur0,cur)
		jmp  unknown
oper_cancel:
		jmp  main

		;; dd, cc, yy
oper_lines:
		jsr  default_count
		MOVW(cur,pp)
		jsr  line_start
		MOVW(pp,rstart)
		jsr  line_end
		INCW(pp)
		jsr  dec_count
		beq  oper8
		jsr  at_end
		bcc  oper7
		jmp  unknown			; more than one line wanted, but it's the last
oper7:	jsr  line_end
		INCW(pp)
		jsr  at_end
		bcs  oper8
		jsr  dec_count
		bne  oper7
oper8:	MOVW(pp,rend)
		lda  #2
		sta  mtype
		jmp  oper_apply

		;; put both ends of the range into the right order
oper6:	CMPW(cur,cur0)
		bcs  oper9
		MOVW(cur,rstart)
		MOVW(cur0,rend)
		jmp  oper10
oper9:	MOVW(cur0,rstart)
		MOVW(cur,rend)
oper10:	lda  mtype
		beq  oper_excl
		cmp  #2
		beq  oper_lw
		INCW(rend)
		jmp  oper_apply

oper_lw:
		MOVW(rstart,pp)
		jsr  line_start
		MOVW(pp,rstart)
		MOVW(rend,pp)
		jsr  line_end
		INCW(pp)
		MOVW(pp,rend)
		jmp  oper_apply

		;; exclusive motion, that ends at the beginning of a line:
		;; don't include the last newline. And if there are only blanks
		;; before the start of the range, then use whole lines
oper_excl:
		CMPW(rstart,rend)
		bcs  oper_apply			; (empty range)
		MOVW(rend,pp)
		jsr  is_bol
		bne  oper_apply
		MOVW(rstart,pp)
oper11:	jsr  is_bol
		beq  oper12
		DECW(pp)
		jsr  get_pp
		cmp  #32
		beq  oper11
		cmp  #9
		beq  oper11
		DECW(rend)
		jmp  oper_apply
oper12:	MOVW(pp,rstart)
		lda  #2
		sta  mtype

oper_apply:
		lda  #0
		sta  keep_wcol
		SUBW(rend,rstart,len)
		lda  op
		cmp  #"c"
		beq  oper13
		lda  len
		ora  len+1
		bne  oper13
		MOVW(cur0,cur)
		jmp  main				; nothing to do

oper13:	MOVW(rstart,src)
		lda  len
		ora  len+1
		beq  oper20				; (keep yanked text, if nothing is deleted)
		jsr  set_yank
		bcc  oper14
		jsr  no_memory
		MOVW(cur0,cur)
		jmp  main
oper14:	lda  #0
		ldx  mtype
		cpx  #2
		bne  oper15
		lda  #1
oper15:	sta  yank_lines

		lda  op
		cmp  #"y"
		bne  oper20

		;; yank only, go to beginning of range
		CMPW(cur,cur0)
		bcc  oper16
		MOVW(cur0,cur)
oper16:	jmp  main

oper20:	lda  mtype
		cmp  #2
		bne  oper22
		lda  op
		cmp  #"c"
		bne  oper22
		DECW(len)				; "cc" keeps an empty line
oper22:	MOVW(rstart,pos)
		MOVW(rstart,cur)
		MOVW(rstart,pp)			; more than one line ?
		jsr  line_end
		ldx  #1
		CMPW(pp,rend)
		bcs  oper23
		ldx  #2
oper23:	txa
		jsr  set_dirty
		jsr  delete_range
		bcc  oper24
		MOVW(cur0,cur)
		jmp  main
oper24:	lda  op
		cmp  #"c"
		bne  oper25
		jmp  insert_mode

oper25:	lda  mtype
		cmp  #2
		bne  oper26
		CMPW(cur,tend)
		bcc  oper27
		jsr  m_last_line		; last line has been deleted
oper27:	jsr  m_first_nonblank
oper26:	jmp  main

;----------------------------------------------------------------------------
; insert mode
;----------------------------------------------------------------------------

insert_mode:
		STATUS(txt_insert)
ins_loop:
		jsr  refresh
		jsr  getkey
		cmp  #27
		beq  ins_leave
		cmp  #8
		beq  ins_backspace
		cmp  #$7f
		beq  ins_delete
		cmp  #10
		beq  ins_char
		cmp  #9
		beq  ins_char
		cmp  #$13				; HOME, END
		beq  ins_arrow
		cmp  #$05
		beq  ins_arrow
		cmp  #32
		bcc  ins_loop
		cmp  #$81
		bcc  ins_char
		cmp  #$85
		bcc  ins_arrow

ins_char:
		;; insert everything that has been typed already at once, because it
		;; takes some time to move the rest of a long text
		ldx  #0
		stx  nkeys
ins_more:
		ldx  nkeys
		sta  keybuf,x
		inc  nkeys
		cmp  #10
		beq  ins_all			; (only as the last one)
		cpx  #KEYMAX-1
		beq  ins_all
		clc						; non blocking
		ldx  #stdin
		jsr  fgetc
		bcs  ins_all
		cmp  #9
		beq  ins_more
		cmp  #10
		beq  ins_more
		cmp  #32
		bcc  ins_other
		cmp  #$7f
		bcc  ins_more
		cmp  #$a0
		bcs  ins_more
ins_other:
		sta  rawkey				; for getkey
ins_all:
		jsr  insert_keys
		jmp  ins_loop

ins_backspace:
		lda  uins				; only what has been typed just now
		ora  uins+1
		beq  ins_loop
		DECW(uins)
		DECW(cur)
		ldx  #1
		jsr  get_cur
		cmp  #10
		bne  ins_bs1
		ldx  #2
ins_bs1:
		txa
		jsr  set_dirty
		MOVW(cur,pos)
		lda  #1
		sta  len
		lda  #0
		sta  len+1
		jsr  close_gap
		jmp  ins_loop

		;; delete the character under the cursor (this starts a new change)
ins_delete:
		MOVW(cur,pos)
		ldx  #1
		jsr  get_cur
		cmp  #10
		bne  ins_del1
		MOVW(cur,pp)			; (not the newline at the end of the text)
		INCW(pp)
		jsr  at_end
		bcs  ins_loop
		ldx  #2
ins_del1:
		stx  ins_dirty
		lda  #1
		sta  len
		lda  #0
		sta  len+1
		jsr  delete_range
		lda  ins_dirty
		jsr  set_dirty
		jmp  ins_loop

ins_arrow:
		jsr  clear_count
		sta  op
		lda  key
		cmp  #$83
		bcs  ins_arr1
		jsr  get_column			; up or down
		MOVW(vcol,wcol)
ins_arr1:
		MOVW(cur,cur0)
		lda  key
		jsr  do_motion
		bcc  ins_arr2
		MOVW(cur0,cur)
ins_arr2:
		jsr  begin_change
		jmp  ins_loop

ins_leave:
		MOVW(cur,pp)
		jsr  is_bol
		beq  ins_leave1
		DECW(cur)
ins_leave1:
		jsr  clear_status
		jmp  main

;----------------------------------------------------------------------------
; motions
;----------------------------------------------------------------------------

		;; < A=key, count, cset
		;; > c=0: cur, mtype
		;; > c=1: unknown key or not possible

do_motion:
		ldx  #0
		stx  mtype
		cmp  #"0"
		beq  m_bol
		cmp  #$13				; HOME
		beq  m_bol
		cmp  #$05				; END
		beq  m_eol
		cmp  #"^"
		beq  m_first_nonblank
		cmp  #"$"
		beq  m_eol
		cmp  #"G"
		beq  m_goto
		cmp  #"g"
		beq  m_gg
		cmp  #"/"
		beq  m_search
		cmp  #"n"
		beq  m_next
		cmp  #"N"
		beq  m_previous
		cmp  #6					; CTRL+f
		beq  m_page_down
		cmp  #2					; CTRL+b
		beq  m_page_up
		cmp  #4					; CTRL+d
		beq  m_half_down
		cmp  #21				; CTRL+u
		beq  m_half_up
		pha
		jsr  default_count
		pla
		cmp  #"h"
		beq  m_left
		cmp  #$84
		beq  m_left
		cmp  #8
		beq  m_left
		cmp  #"l"
		beq  m_right
		cmp  #$83
		beq  m_right
		cmp  #32
		beq  m_right
		cmp  #"j"
		beq  m_down
		cmp  #$82
		beq  m_down
		cmp  #"k"
		beq  m_up
		cmp  #$81
		beq  m_up
		cmp  #10
		beq  m_down_nb
		cmp  #"+"
		beq  m_down_nb
		cmp  #"-"
		beq  m_up_nb
		jsr  set_bigword
		and  #$df
		cmp  #"W"
		beq  m_word
		cmp  #"B"
		beq  m_back
		cmp  #"E"
		beq  m_word_end
m_fail:	sec
		rts

m_bol:
		MOVW(cur,pp)
		jsr  line_start
		MOVW(pp,cur)
		clc
		rts

m_first_nonblank:
		jsr  m_bol
mfn1:	jsr  get_cur
		cmp  #32
		beq  mfn2
		cmp  #9
		bne  m_ok
mfn2:	INCW(cur)
		jmp  mfn1

m_eol:
		jsr  default_count
meol1:	jsr  dec_count
		beq  meol2
		jsr  next_line
		bcc  meol1
meol2:	MOVW(cur,pp)
		jsr  line_end
		MOVW(pp,cur)
		lda  #$ff
		sta  wcol
		sta  wcol+1
		sta  keep_wcol
m_ok:	clc
		rts

m_left:
		MOVW(cur,pp)
		jsr  is_bol
		beq  m_ok
		DECW(cur)
		jsr  dec_count
		bne  m_left
		clc
		rts

m_right:
		jsr  get_cur
		cmp  #10
		beq  m_ok
		INCW(cur)
		jsr  dec_count
		bne  m_right
		clc
		rts

m_half_down:
		jsr  half_page
		jmp  m_down
m_page_down:
		lda  op
		bne  mpdown1
		MOVW(top,cur)			; last two lines stay visible
		jsr  mpdown1
		jmp  mpage1
mpdown1:
		jsr  full_page
m_down:
		jsr  next_line
		bcs  m_fail				; already on last line
mdown1:	jsr  dec_count
		beq  m_vertical
		jsr  next_line
		bcc  mdown1

m_vertical:
		lda  #2
		sta  mtype
		lda  #1
		sta  keep_wcol

		;; go to column "wcol"
		lda  #0
		sta  vcol
		sta  vcol+1
mvert1:	jsr  get_cur
		cmp  #10
		beq  m_ok
		jsr  next_column
		CMPW(wcol,vcol)
		bcc  m_ok
		INCW(cur)
		jmp  mvert1

m_half_up:
		jsr  half_page
		jmp  m_up
m_page_up:
		lda  op
		bne  mpup1
		MOVW(top,cur)
		jsr  mpup1
mpage1:	bcs  mpage2
		MOVW(cur,pp)
		jsr  line_start
		MOVW(pp,top)
		lda  #3
		jsr  set_dirty
mpage2:	rts
mpup1:	jsr  full_page
m_up:
		jsr  prev_line
		bcs  m_fail				; already on first line
mup1:	jsr  dec_count
		beq  m_vertical
		jsr  prev_line
		bcc  mup1
		bcs  m_vertical

m_down_nb:
		jsr  m_down
		bcs  m_end
		bcc  mnb1
m_up_nb:
		jsr  m_up
		bcs  m_end
mnb1:	lda  #0
		sta  keep_wcol
		jsr  m_first_nonblank
m_end:	rts

half_page:
		lda  rows
		lsr  a
		bne  page1
full_page:
		lda  rows
		sec
		sbc  #2
page1:	sta  count
		lda  #0
		sta  count+1
		rts

		;; go to beginning of next/previous line, c=1 if there's none
next_line:
		MOVW(cur,pp)
		jsr  line_end
		INCW(pp)
		jsr  at_end
		bcs  nline1
		MOVW(pp,cur)
nline1:	rts

prev_line:
		MOVW(cur,pp)
		jsr  line_start
		jsr  is_start
		beq  pline1
		DECW(pp)
		jsr  line_start
		MOVW(pp,cur)
		clc
		rts
pline1:	sec
		rts

m_gg:
		jsr  getkey
		cmp  #"g"
		bne  m_fail
		jsr  default_count
		jmp  mgoto1
m_goto:
		lda  cset
		bne  mgoto1
		jsr  m_last_line
		jmp  mgoto3
mgoto1:	MOVW(buf,cur)
mgoto2:	lda  count
		ora  count+1
		beq  mgoto3				; (":0")
		jsr  dec_count
		beq  mgoto3
		jsr  next_line
		bcc  mgoto2
mgoto3:	lda  #2
		sta  mtype
		jmp  m_first_nonblank

m_last_line:
		MOVW(tend,cur)
		DECW(cur)
		jmp  m_bol

		;; next word

m_word:
		MOVW(cur,pp)
mword1:	MOVW(pp,tmp)			; start of this step
		jsr  class
		cmp  #0
		beq  mword3
		sta  wclass
mword2:	INCW(pp)
		jsr  at_end
		bcs  mword_end
		jsr  class
		cmp  wclass
		beq  mword2

mword3:	jsr  class				; skip blanks
		cmp  #0
		bne  mword5
		jsr  get_pp
		cmp  #10
		bne  mword4
		lda  pp
		cmp  tmp
		bne  mword3b
		lda  pp+1
		cmp  tmp+1
		beq  mword4
mword3b:
		jsr  is_bol
		beq  mword5				; an empty line is a word, too
mword4:	INCW(pp)
		jsr  at_end
		bcc  mword3

mword_end:						; end of file
		MOVW(tend,pp)
		DECW(pp)
		jmp  mword6

mword5:	jsr  dec_count
		bne  mword1

mword6:	lda  op
		beq  mword7
		;; with an operator: don't go beyond the end of the line
		MOVW(pp,cur)
		MOVW(tmp,pp)
		jsr  line_end
		lda  pp
		cmp  tmp
		bne  mword6b
		lda  pp+1
		cmp  tmp+1
		bne  mword6b
		INCW(pp)				; (an empty line is removed completely)
mword6b:
		CMPW(pp,cur)
		bcs  mword8
mword7:	MOVW(pp,cur)
mword8:	clc
		rts

		;; end of word

m_word_end:
		MOVW(cur,pp)
mend1:	INCW(pp)
		jsr  at_end
		bcs  mend_limit
		jsr  class
		cmp  #0
		beq  mend1
mend2:	sta  wclass
mend3:	MOVW(pp,cur)
		INCW(pp)
		jsr  at_end
		bcs  mend4
		jsr  class
		cmp  wclass
		beq  mend3
		MOVW(cur,pp)
		jsr  dec_count
		bne  mend1
mend4:	lda  #1
		sta  mtype
		clc
		rts
mend_limit:
		MOVW(tend,cur)
		DECW(cur)				; (newline, not included)
		clc
		rts

		;; (count is valid, cur=pp is not a blank, A=class)
m_change_word:
		jsr  class
		jmp  mend2

		;; previous word

m_back:
		MOVW(cur,pp)
		jsr  is_start
		beq  m_fail
mback1:	jsr  is_start
		beq  mback6
		DECW(pp)
mback2:	jsr  class
		cmp  #0
		bne  mback3
		jsr  get_pp
		cmp  #10
		bne  mback2b
		jsr  is_bol
		beq  mback5				; empty line
mback2b:
		jsr  is_start
		beq  mback5
		DECW(pp)
		jmp  mback2
mback3:	sta  wclass
mback4:	jsr  is_start
		beq  mback5
		DECW(pp)
		jsr  class
		cmp  wclass
		beq  mback4
		INCW(pp)
mback5:	jsr  dec_count
		bne  mback1
mback6:	MOVW(pp,cur)
		clc
		rts

set_bigword:
		lda  key
		ldx  #0
		cmp  #"Z"+1
		bcs  sbig1
		inx
sbig1:	stx  bigword
		rts

		;; class of character (pp): 0=blank, 1=letters and digits, 2=others
		;; > y=0

class:
		jsr  get_pp
		cmp  #33
		bcc  class0
		ldx  bigword
		bne  class1
		cmp  #"0"
		bcc  class2
		cmp  #"9"+1
		bcc  class1
		cmp  #"_"
		beq  class1
		cmp  #$80
		bcs  class1
		and  #$df
		cmp  #"A"
		bcc  class2
		cmp  #"Z"+1
		bcs  class2
class1:	lda  #1
		rts
class2:	lda  #2
		rts
class0:	lda  #0
		rts

		;; search

m_search:
		lda  #"/"
		jsr  prompt
		bcs  msearch_cancel
		lda  linebuf
		beq  m_next				; use old pattern
		ldx  #MAXLINE
msearch1:
		lda  linebuf,x
		sta  pattern,x
		dex
		bpl  msearch1

m_next:
		jsr  have_pattern
		MOVW(cur,pp)
mnext1:	INCW(pp)
		jsr  at_end
		bcc  mnext2
		MOVW(buf,pp)
mnext2:	jsr  match
		bcs  found
		jsr  is_cursor
		bne  mnext1

not_found:
		STATUS(txt_notfound)
msearch_cancel:
		sec
		rts

m_previous:
		jsr  have_pattern
		MOVW(cur,pp)
mprev1:	jsr  is_start
		bne  mprev2
		MOVW(tend,pp)
mprev2:	DECW(pp)
		jsr  match
		bcs  found
		jsr  is_cursor
		bne  mprev1
		jmp  not_found

found:	MOVW(pp,cur)
		clc
		rts

have_pattern:
		lda  pattern
		bne  hpat1
		pla						; leave caller, too
		pla
		STATUS(txt_nopattern)
		sec
hpat1:	rts

		;; does the pattern match at pp? c=1: yes
		;; (never looks behind the text, as that ends with a newline)
match:	jsr  get_pp
		cmp  pattern
		bne  match3
		ldy  #0
match1:	iny
		lda  pattern,y
		beq  match2
		sta  mchar
		tya
		pha
		clc
		adc  pp
		tay
		lda  pp+1
		adc  #0
		cmp  cpage
		beq  match1b
		jsr  load_page
match1b:
		lda  cache,y
		tax
		pla
		tay
		cpx  mchar
		beq  match1
match3:	clc
		rts
match2:	sec
		rts

is_cursor:
		lda  pp
		cmp  cur
		bne  iscur1
		lda  pp+1
		cmp  cur+1
iscur1:	rts

;----------------------------------------------------------------------------
; helpers for navigation
;----------------------------------------------------------------------------

		;; move pp to the newline at the end of its line
line_end:
		ldy  pp
lend1:	lda  pp+1
		cmp  cpage
		beq  lend2
		jsr  load_page
lend2:	lda  cache,y
		cmp  #10
		beq  lend3
		iny
		bne  lend2
		inc  pp+1
		jmp  lend1
lend3:	sty  pp
		rts

		;; move pp to the beginning of its line
line_start:
		jsr  is_bol
		beq  lstart1
		DECW(pp)
		jmp  line_start
lstart1:
		rts

		;; z=1, if pp is the beginning of a line
is_bol:
		jsr  is_start
		beq  isbol1
		ldy  pp
		beq  isbol2
		lda  pp+1
isbol0:	dey
		cmp  cpage
		beq  isbol3
		jsr  load_page
isbol3:	lda  cache,y
		cmp  #10
isbol1:	rts
isbol2:	lda  pp+1				; (last byte of the page before)
		sec
		sbc  #1
		jmp  isbol0

		;; z=1, if pp is the beginning of the text
is_start:
		lda  pp
		cmp  buf
		bne  isst1
		lda  pp+1
		cmp  buf+1
isst1:	rts

		;; c=1, if pp is behind the end of the text
at_end:
		CMPW(pp,tend)
		rts

		;; update vcol, A=character
next_column:
		cmp  #9
		bne  ncol1
		lda  vcol
		ora  #3					; tab-width=4
		sta  vcol
ncol1:	INCW(vcol)
		rts

		;; vcol=column of cursor
get_column:
		MOVW(cur,pp)
		jsr  line_start
		lda  #0
		sta  vcol
		sta  vcol+1
gcol1:	CMPW(pp,cur)
		bcs  gcol2
		jsr  get_pp
		jsr  next_column
		INCW(pp)
		jmp  gcol1
gcol2:	rts

		;; command mode: the cursor must be on a character
fix_cursor:
		CMPW(cur,tend)
		bcc  fixc1
		MOVW(tend,cur)
		DECW(cur)
fixc1:	jsr  get_cur
		cmp  #10
		bne  fixc2
		MOVW(cur,pp)
		jsr  is_bol
		beq  fixc2
		DECW(cur)
fixc2:	lda  keep_wcol
		bne  fixc3
		jsr  get_column
		MOVW(vcol,wcol)
fixc3:	lda  #0
		sta  keep_wcol
		rts

clear_count:
		lda  #0
		sta  count
		sta  count+1
		sta  cset
		rts

		;; count defaults to 1 (keeps A)
default_count:
		pha
		lda  cset
		bne  defc1
		sta  count+1
		lda  #1
		sta  count
defc1:	lda  count
		ora  count+1
		bne  defc2
		inc  count
defc2:	pla
		rts

		;; z=1, if count has reached 0
dec_count:
		DECW(count)
		lda  count
		ora  count+1
		rts

		;; if key is a digit, then add it to count and return with c=1
get_digit:
		lda  key
		cmp  #"9"+1
		bcs  gdig2
		cmp  #"1"
		bcs  gdig1
		cmp  #"0"
		bne  gdig2
		lda  cset				; "0" alone is a motion
		beq  gdig2
gdig1:	lda  key
		jsr  add_digit
		sec
		rts
gdig2:	clc
		rts

		;; count=count*10+digit
add_digit:
		and  #15
		pha
		lda  #1
		sta  cset
		MOVW(count,tmp)
		asl  count
		rol  count+1
		asl  count
		rol  count+1
		ADDW(count,tmp,count)
		asl  count
		rol  count+1
		pla
		clc
		adc  count
		sta  count
		bcc  addd1
		inc  count+1
addd1:	rts

;----------------------------------------------------------------------------
; changing the text
;----------------------------------------------------------------------------

		;; copy cnt bytes from sptr to dptr, to a lower address (or no overlap)
copy_down:
		lda  cnt
		ora  cnt+1
		beq  cdown4
		jsr  copy_size
		lda  sptr+1				; don't go beyond the end of a bank
		and  #$1f
		cmp  #$1f
		bne  cdown1
		lda  sptr
		eor  #$ff
		jsr  copy_limit
cdown1:	lda  dptr+1
		and  #$1f
		cmp  #$1f
		bne  cdown2
		lda  dptr
		eor  #$ff
		jsr  copy_limit
cdown2:	clc
		jsr  copy_block
		sec
		lda  sptr
		adc  csize
		sta  sptr
		bcc  cdown3
		inc  sptr+1
cdown3:	sec
		lda  dptr
		adc  csize
		sta  dptr
		bcc  copy_down
		inc  dptr+1
		jmp  copy_down
cdown4:	rts

		;; same, to a higher address
copy_up:
		ADDW(sptr,cnt,sptr)
		DECW(sptr)				; last byte
		ADDW(dptr,cnt,dptr)
		DECW(dptr)
cup1:	lda  cnt
		ora  cnt+1
		beq  cdown4
		jsr  copy_size
		lda  sptr+1
		and  #$1f
		bne  cup2
		lda  sptr
		jsr  copy_limit
cup2:	lda  dptr+1
		and  #$1f
		bne  cup3
		lda  dptr
		jsr  copy_limit
cup3:	lda  sptr				; first byte of this block
		sec
		sbc  csize
		sta  sptr
		bcs  cup4
		dec  sptr+1
cup4:	lda  dptr
		sec
		sbc  csize
		sta  dptr
		bcs  cup5
		dec  dptr+1
cup5:	sec
		jsr  copy_block
		DECW(sptr)
		DECW(dptr)
		jmp  cup1

		;; csize = number of bytes - 1
copy_size:
		ldx  #$ff
		lda  cnt+1
		bne  csize1
		ldx  cnt
		dex
csize1:	stx  csize
		rts
copy_limit:
		cmp  csize
		bcs  csize2
		sta  csize
csize2:	rts

		;; copy csize+1 bytes and subtract them from cnt, c=1: last byte first
copy_block:
		php
		lda  sptr
		sta  bp
		lda  sptr+1
		jsr  map_page
		sta  bp+1
		sty  bp+2
		lda  dptr
		sta  bp+3
		lda  dptr+1
		jsr  map_page
		sta  bp+4
		sty  bp+5
		ldx  csize
		inx
		stx  bp+6
		lda  #$ff
		sta  cpage				; (cache isn't valid any more)
		clc
		lda  cnt
		sbc  csize
		sta  cnt
		bcs  cblk1
		dec  cnt+1
cblk1:	plp
		ldx  #bp
		jmp  lkf_bank_copy

		;; address of page A of the text
		;; > A=page in the window, Y=bank
map_page:
		pha
		lsr  a
		lsr  a
		lsr  a
		lsr  a
		lsr  a
		tay
		lda  banks,y
		tay
		pla
		and  #$1f
		ora  #$a0
		rts

		;; get character at pp or cur
		;; > y=0 (X unchanged)
get_pp:	lda  pp+1
		cmp  cpage
		beq  getpp1
		jsr  load_page
getpp1:	ldy  pp
		lda  cache,y
		ldy  #0
		rts

get_cur:
		lda  cur+1
		cmp  cpage
		beq  getcur1
		jsr  load_page
getcur1:
		ldy  cur
		lda  cache,y
		ldy  #0
		rts

		;; store character A at (X), X=address of pointer
store:
		sta  sbyte
		lda  1,x
		cmp  cpage
		bne  store1
		ldy  0,x
		lda  sbyte
		sta  cache,y
store1:	lda  0,x
		sta  bp+3
		lda  1,x
		jsr  map_page
		sta  bp+4
		sty  bp+5
		bit  sbyte
sbyte_ref equ *-2
		lda  sbyte_ref
		sta  bp
		lda  sbyte_ref+1
		sta  bp+1
		lda  #0
		sta  bp+2
		lda  #1
		sta  bp+6
		ldx  #bp
		clc
		jmp  lkf_bank_copy

		;; read page A of the text into the cache (X,Y unchanged)
load_page:
		sta  cpage
		stx  lpx
		sty  lpy
		jsr  map_page
		sta  bp+1
		sty  bp+2
		bit  cache
cache_ref equ *-2
		lda  cache_ref
		sta  bp+3
		lda  cache_ref+1
		sta  bp+4
		lda  #0
		sta  bp
		sta  bp+5
		sta  bp+6
		ldx  #bp
		clc
		jsr  lkf_bank_copy
		ldx  lpx
		ldy  lpy
		rts

		;; make room for len bytes at pos (c=1: not enough memory)
open_gap:
		ADDW(tend,len,dptr)
		bcs  ogap1
		CMPW(ystart,dptr)
		bcs  ogap2
ogap1:	sec
		rts
ogap2:	SUBW(tend,pos,cnt)
		MOVW(dptr,tend)
		MOVW(pos,sptr)
		ADDW(pos,len,dptr)
		jsr  copy_up
		clc
		rts

		;; remove len bytes at pos
close_gap:
		ADDW(pos,len,sptr)
		SUBW(tend,sptr,cnt)
		MOVW(pos,dptr)
		SUBW(tend,len,tend)
		jmp  copy_down

		;; put len bytes from src into the yank buffer (c=1: no memory)
set_yank:
		SUBW(ustart,len,dptr)
		bcc  syank1
		CMPW(dptr,tend)
		bcc  syank1
		MOVW(dptr,ystart)
		MOVW(src,sptr)
		MOVW(len,cnt)
		jsr  copy_down
		clc
		rts
syank1:	sec
		rts

		;; put len bytes from src into the undo buffer (c=1: no memory)
		;; the yank buffer has to be moved
set_undo:
		SUBW(ustart,ystart,cnt)	; size of yank buffer
		SUBW(bend,len,qq)		; new ustart
		bcc  syank1
		SUBW(qq,cnt,dptr)		; new ystart
		bcc  syank1
		CMPW(dptr,tend)
		bcc  syank1
		MOVW(ystart,sptr)
		MOVW(dptr,ystart)
		CMPW(sptr,dptr)
		MOVW(qq,ustart)			; (doesn't change c)
		bcs  sundo1
		jsr  copy_up
		jmp  sundo2
sundo1:	jsr  copy_down
sundo2:	MOVW(src,sptr)
		MOVW(ustart,dptr)
		MOVW(len,cnt)
		jsr  copy_down
		clc
		rts

		;; start a new change at the cursor, nothing deleted yet
begin_change:
		lda  #0
		sta  len
		sta  len+1
		jsr  set_undo			; (can't fail, buffer gets smaller)
		MOVW(cur,upos)
bchg1:	lda  #0
		sta  uins
		sta  uins+1
		lda  #1
		sta  undo_valid
		rts

		;; delete len bytes at pos as a new change (c=1: no memory)
		;; (insert_char may be used to continue this change)
delete_range:
		MOVW(pos,src)
		jsr  set_undo
		bcs  no_memory
		MOVW(pos,upos)
		jsr  bchg1
		jsr  check_top
		jsr  close_gap
		lda  #1
		sta  modified
		jsr  set_dirty
		lda  tend
		cmp  buf
		bne  delr1
		lda  tend+1
		cmp  buf+1
		bne  delr1
		;; no text left, add an empty line
		ldy  #0
		lda  #10
		ldx  #buf
		jsr  store
		INCW(tend)
		inc  uins
delr1:	clc
		rts

no_memory:
		STATUS(txt_nomem)
		sec
		rts

		;; text above the screen is going to be changed ?
check_top:
		CMPW(pos,top)
		bcs  ctop1
		MOVW(pos,pp)
		jsr  line_start
		MOVW(pp,top)
		lda  #3
		jsr  set_dirty
ctop1:	rts

		;; insert A at the cursor, part of the current change
insert_char:
		sta  keybuf
		lda  #1
		sta  nkeys

		;; insert nkeys characters from keybuf (newline only as the last one)
insert_keys:
		MOVW(len,ilen)
		MOVW(cur,pos)
		lda  nkeys
		sta  len
		lda  #0
		sta  len+1
		jsr  open_gap
		bcc  insc1
		MOVW(ilen,len)
		jmp  no_memory
insc1:	MOVW(ilen,len)
		lda  #0
		sta  ikey
insc1b:	ldx  ikey
		lda  keybuf,x
		ldx  #cur
		jsr  store
		INCW(cur)
		INCW(uins)
		inc  ikey
		lda  ikey
		cmp  nkeys
		bne  insc1b
		ldx  #1
		stx  modified
		ldy  ikey
		lda  keybuf-1,y
		cmp  #10
		bne  insc2
		stx  dirty_prev			; line above the cursor has changed, too
		inx
insc2:	txa

		;; what has to be redrawn: 1=line of cursor, 2=all lines starting at
		;; the cursor, 3=everything
set_dirty:
		cmp  dirty
		bcc  sdirt1
		sta  dirty
sdirt1:	clc
		rts

;----------------------------------------------------------------------------
; screen output
;----------------------------------------------------------------------------

		;; update screen and set cursor

refresh:
		MOVW(cur,pp)
		jsr  line_start
		MOVW(pp,ls)

		CMPW(ls,top)
		bcs  refr4
		;; cursor is above the screen
		lda  dirty
		bne  refr1
		jsr  line_end
		INCW(pp)
		lda  pp
		cmp  top
		bne  refr1
		lda  pp+1
		cmp  top+1
		bne  refr1
		MOVW(ls,top)			; just a single line, scroll
		lda  #0
		sta  crow
		sta  row
		ldx  #0
		jsr  goto
		SAY(txt_scrolldown)
		jmp  refr_line

refr1:	;; show line of cursor in the middle of the screen
		MOVW(ls,pp)
		lda  #0
		sta  crow
refr2:	jsr  is_start
		beq  refr3
		DECW(pp)
		jsr  line_start
		inc  crow
		lda  rows
		lsr  a
		cmp  crow
		bne  refr2
refr3:	MOVW(pp,top)
		lda  #3
		sta  dirty
		jmp  refr_col

refr4:	;; search line of cursor
		MOVW(top,pp)
		ldx  #0
		stx  crow
refr5:	CMPW(pp,ls)
		bcs  refr_col			; found
		jsr  line_end
		INCW(pp)
		inc  crow
		lda  crow
		cmp  rows
		bne  refr5
		dec  crow
		lda  pp
		cmp  ls
		bne  refr1
		lda  pp+1
		cmp  ls+1
		bne  refr1
		;; it's the line below the screen
		MOVW(top,pp)
		jsr  line_end
		INCW(pp)
		MOVW(pp,top)
		lda  dirty
		cmp  #3
		beq  refr_col
		lda  crow
		sta  row
		ldx  #0
		jsr  goto
		SAY(txt_scrollup)
refr_line:
		MOVW(ls,pp)
		jsr  draw_line

refr_col:						; check column
		jsr  get_column
		SUBW(vcol,hoffs,tmp)
		bcc  refr7
		bne  refr7				; (high byte)
		lda  tmp
		cmp  wx
		bcc  refr9
refr7:	lda  #3					; have to scroll left or right
		sta  dirty
		lda  #0
		sta  hoffs
		sta  hoffs+1
		lda  vcol+1
		bne  refr8
		lda  vcol
		sta  tmp
		cmp  wx
		bcc  refr9
refr8:	lda  wx
		lsr  a
		sta  tmp
		sec
		lda  vcol
		sbc  tmp
		sta  hoffs
		lda  vcol+1
		sbc  #0
		sta  hoffs+1
refr9:	lda  tmp
		sta  ccol

		lda  dirty
		beq  refr_end
		cmp  #3
		beq  refr12
		MOVW(ls,pp)
		ldx  crow
		lda  dirty_prev
		beq  refr10
		txa
		beq  refr10
		DECW(pp)
		jsr  line_start
		ldx  crow
		dex
refr10:	stx  row
		lda  dirty
		cmp  #1
		bne  refr13
		jsr  draw_line
		jmp  refr_end

refr12:	MOVW(top,pp)
		lda  #0
		sta  row
refr13:	jsr  draw_line
		inc  row
		lda  row
		cmp  rows
		bne  refr13

refr_end:
		lda  #0
		sta  dirty
		sta  dirty_prev
		lda  crow
		ldx  ccol

		;; set cursor to line A, column X (0=first)
goto:
		stx  gcol
		pha
		SAY(txt_esc)
		pla
		clc
		adc  #1
		jsr  print_byte
		lda  #";"
		jsr  out
		lda  gcol
		clc
		adc  #1
		jsr  print_byte
		lda  #"H"

		;; print a character
out:
		sec
		ldx  #stdout
		jsr  fputc
		nop
		rts

		;; draw line pp to "row", pp=next line
draw_line:
		lda  row
		ldx  #0
		jsr  goto
		jsr  at_end
		bcc  draw1
		lda  #"~"
		jsr  out
		jmp  clear_eol

draw1:	lda  #0
		sta  vcol
		sta  vcol+1
draw2:	jsr  get_pp
		pha
		INCW(pp)
		pla
		cmp  #10
		beq  draw_end
		cmp  #9
		beq  draw_tab
		cmp  #32
		bcc  draw3
		cmp  #$7f
		bcc  draw4
		cmp  #$a0
		bcs  draw4
draw3:	lda  #"?"				; not printable
draw4:	jsr  draw_char
		jmp  draw2
draw_tab:
		lda  #32
		jsr  draw_char
		lda  vcol
		and  #3
		bne  draw_tab
		jmp  draw2
draw_end:
		jsr  is_visible
		bcc  clear_eol
		CMPW(vcol,hoffs)
		bcs  draw5				; line is full
clear_eol:
		SAY(txt_eol)
draw5:	rts

draw_char:
		sta  ichar
		jsr  is_visible
		bcs  drawc1
		lda  ichar
		jsr  out
drawc1:	INCW(vcol)
		rts

		;; c=0, if vcol is on the screen
is_visible:
		SUBW(vcol,hoffs,tmp)
		bcc  isvis1				; too far left
		cmp  #0
		bne  isvis1
		lda  tmp
		cmp  wx
		rts
isvis1:	sec
		rts

clear_status:
		lda  rows
		ldx  #0
		jsr  goto
		jmp  clear_eol

		;; set scroll region to line 1-A
set_region:
		pha
		SAY(txt_region)
		pla
		jsr  print_byte
		lda  #"r"
		jmp  out

		;; print decimal number
print_byte:
		sta  num
		lda  #0
		sta  num+1
print_num:
		ldx  #4
		lda  #0
		sta  digits
pnum1:	ldy  #0
pnum2:	lda  num
		cmp  dec_lo,x
		lda  num+1
		sbc  dec_hi,x
		bcc  pnum3
		sta  num+1
		lda  num
		sbc  dec_lo,x
		sta  num
		iny
		bne  pnum2
pnum3:	tya
		ora  digits
		beq  pnum4				; leading zero
		sta  digits
		txa
		pha
		tya
		ora  #"0"
		jsr  out
		pla
		tax
pnum4:	dex
		bne  pnum1
		lda  num
		ora  #"0"
		jmp  out

		;; print filename, number of lines and bytes, line of cursor
show_info:
		jsr  clear_status
		lda  name
		bne  sinfo1
		SAY(txt_noname)
		jmp  sinfo2
sinfo1:	SAY(name)
sinfo2:	lda  new_file
		beq  sinfo3
		SAY(txt_new)
sinfo3:	lda  modified
		beq  sinfo4
		SAY(txt_modified)
sinfo4:	SAY(txt_line)
		MOVW(cur,qq)
		jsr  count_lines
		INCW(num)
		jsr  print_num
		SAY(txt_of)
		jsr  show_size
		SAY(txt_bytes)
		rts

		;; print "<lines>, <bytes>"
show_size:
		MOVW(tend,qq)
		jsr  count_lines
		jsr  print_num
		SAY(txt_comma)
		SUBW(tend,buf,num)
		jmp  print_num

		;; num=number of newlines before qq
count_lines:
		lda  #0
		sta  clin_cmp
		sta  num
		sta  num+1
		MOVW(buf,pp)
clin1:	lda  pp+1
		cmp  qq+1
		bne  clin2
		lda  qq
		beq  clin3
		sta  clin_cmp			; last page, only up to qq
clin2:	lda  pp+1
		jsr  load_page
		ldy  #0
clin4:	lda  cache,y
		cmp  #10
		bne  clin5
		INCW(num)
clin5:	iny
		cpy  clin_cmp
		bne  clin4
		lda  pp+1
		inc  pp+1
		cmp  qq+1
		bne  clin1
clin3:	rts

;----------------------------------------------------------------------------
; input
;----------------------------------------------------------------------------

		;; > A=key=code of key, $81-$84=cursor up,down,right,left

getkey:
		lda  pushed
		beq  gkey1
		ldx  #0
		stx  pushed
		beq  gkey_end
gkey1:	lda  rawkey
		beq  gkey1b
		ldx  #0
		stx  rawkey
		beq  gkey1c
gkey1b:	sec
		ldx  #stdin
		jsr  fgetc
		bcs  gkey_err
gkey1c:
		cmp  #27
		bne  gkey_end
		clc						; single <ESC> or a cursor key ?
		ldx  #stdin
		jsr  fgetc
		bcs  gkey2
		cmp  #"["
		beq  gkey3
		sta  pushed
gkey2:	lda  #27
		bne  gkey_end
gkey3:	sec
		ldx  #stdin
		jsr  fgetc
		bcs  gkey_err
		and  #$0f
		ora  #$80
gkey_end:
		sta  key
		rts

gkey_err:
		cmp  #lerr_eof
		bne  gkey4
		ldx  input_major
		cpx  #MAJOR_CONSOLE
		bne  gkey4
		lda  #4					; CTRL+d after return
		bne  gkey_end
gkey4:	pla
		pla
		jmp  leave

		;; read a line into linebuf, A=first character (prompt)
		;; > c=1: cancelled
prompt:
		pha
		jsr  clear_status
		pla
		jsr  out
		lda  #0
		sta  llen
prom1:	jsr  getkey
		cmp  #27
		beq  prom_cancel
		cmp  #10
		beq  prom_end
		cmp  #8
		beq  prom_bs
		cmp  #32
		bcc  prom1
		cmp  #$81
		bcc  prom2
		cmp  #$85
		bcc  prom1
prom2:	ldx  llen
		cpx  #MAXLINE
		beq  prom1
		sta  linebuf,x
		inc  llen
		jsr  out
		jmp  prom1
prom_bs:
		lda  llen
		beq  prom_cancel
		dec  llen
		lda  #8
		jsr  out
		jmp  prom1
prom_end:
		ldx  llen
		lda  #0
		sta  linebuf,x
		clc
		rts
prom_cancel:
		jsr  clear_status
		sec
		rts

;----------------------------------------------------------------------------
; commands after ":"
;----------------------------------------------------------------------------

ex_command:
		lda  #":"
		jsr  prompt
		bcc  ex1
		rts
ex1:	ldx  #0
		stx  ex_force
		stx  ex_quit
		lda  linebuf
		beq  ex_end
		cmp  #"w"
		beq  ex_write
		cmp  #"q"
		beq  ex_q
		cmp  #"x"
		beq  ex_x
		cmp  #"$"
		beq  ex_last

		;; line number ?
		jsr  clear_count
		tax
ex2:	lda  linebuf,x
		beq  ex3
		cmp  #"0"
		bcc  ex_bad
		cmp  #"9"+1
		bcs  ex_bad
		stx  tmp+1
		pha
		lda  tmp+1
		sta  llen
		pla
		jsr  add_digit
		ldx  llen
		inx
		bne  ex2
ex3:	jsr  clear_status
		jmp  m_goto

ex_last:
		lda  linebuf+1
		bne  ex_bad
		jsr  clear_status
		jsr  m_last_line
		jmp  m_first_nonblank

ex_bad:	STATUS(txt_badcmd)
ex_end:	rts

ex_q:	inx
		jsr  ex_parse_force
		lda  linebuf,x
		bne  ex_bad
		lda  modified
		beq  ex_leave
		lda  ex_force
		bne  ex_leave
		STATUS(txt_notsaved)
		rts

ex_x:	lda  linebuf+1
		bne  ex_bad
		lda  modified
		beq  ex_leave
		jsr  save_own
		bcs  ex_end
ex_leave:
		pla						; (return address)
		pla
		jmp  leave

		;; w, w!, wq, w name, w! name

ex_write:
		inx
		lda  linebuf,x
		cmp  #"q"
		bne  exw1
		inx
		inc  ex_quit
exw1:	jsr  ex_parse_force
		lda  linebuf,x
		beq  exw_own
		cmp  #32
		bne  ex_bad
exw2:	inx
		lda  linebuf,x
		cmp  #32
		beq  exw2
		cmp  #0
		beq  exw_own

		ldy  #0
exw3:	lda  linebuf,x
		sta  sname,y
		beq  exw4
		inx
		iny
		cpy  #MAXNAME
		bne  exw3
		lda  #0
		sta  sname,y
exw4:	lda  name
		bne  exw6
		ldy  #MAXNAME			; text has got a name now
exw5:	lda  sname,y
		sta  name,y
		dey
		bpl  exw5
		lda  #1
		sta  new_file
exw6:	jsr  save
		jmp  exw7
exw_own:
		jsr  save_own
exw7:	bcs  ex_end
		lda  ex_quit
		bne  ex_leave
		rts

ex_parse_force:
		lda  linebuf,x
		cmp  #"!"
		bne  exf1
		sta  ex_force
		inx
exf1:	rts

		;; restore console and exit
leave:
		lda  wy
		jsr  set_region
		jsr  clear_status
		lda  #0
		jmp  lkf_suicide

;----------------------------------------------------------------------------
; files
;----------------------------------------------------------------------------

load_file:
		lda  name
		beq  load_none
		bit  name
name_ref equ *-2
		lda  name_ref
		ldy  name_ref+1
		ldx  #fmode_ro
		jsr  fopen
		bcs  load_err
		stx  fd

		;; read directly into the RAM banks (8K each)
load1:	lda  tend+1
		sta  tbase
		jsr  set_block
		clc
		lda  tbase
		adc  #$20
		cmp  bend+1
		lda  #$20
		bcc  load1b
		lda  #$1e				; last bank, leave some bytes free
load1b:	sta  bp+4
load1c:	lda  fd
		ldx  #bp
		jsr  fread
		bcs  load2
		lda  bp
		sta  tend
		lda  bp+1
		sec
		sbc  #$a0
		clc
		adc  tbase
		sta  tend+1
		lda  bp+3
		ora  bp+4
		bne  load1c
		clc
		lda  tbase
		adc  #$20
		cmp  bend+1
		bcc  load1
		ldx  fd					; no space left, must be the end
		sec
		jsr  fgetc
		bcc  load_toobig

load2:	cmp  #lerr_eof
		bne  load_fail
		ldx  fd
		jsr  fclose

		;; the last line must end with a newline, too
load_none:
		lda  tend
		cmp  buf
		bne  load3
		lda  tend+1
		cmp  buf+1
		beq  load4
load3:	MOVW(tend,pp)
		jsr  is_bol
		beq  load5
load4:	ldy  #0
		lda  #10
		ldx  #tend
		jsr  store
		INCW(tend)
load5:	rts

load_err:
		cmp  #lerr_nosuchfile
		bne  load_fail
		lda  #1
		sta  new_file
		bne  load_none
load_fail:
		jmp  lkf_suicerrout

load_toobig:
		ldx  #stderr
		bit  txt_toobig
		jsr  lkf_strout
		lda  #1
		jmp  lkf_suicide

		;; save text, c=1: error

save_own:
		lda  name
		bne  saveo1
		STATUS(txt_noname)
		sec
		rts
saveo1:	ldy  #MAXNAME
saveo2:	lda  name,y
		sta  sname,y
		dey
		bpl  saveo2

		;; save to "sname"
save:
		;; Is it the file, that is being edited? Others are only overwritten,
		;; if that is requested.
		ldy  #0
save1:	lda  sname,y
		cmp  name,y
		bne  save2
		iny
		cmp  #0
		bne  save1
		lda  new_file			; (1, if it shouldn't exist)
		eor  #1
		jmp  save3
save2:	lda  #0
save3:	sta  own_file

		jsr  clear_status
		lda  #0
		sta  retry
save4:	bit  sname
sname_ref equ *-2
		lda  sname_ref
		ldy  sname_ref+1
		ldx  #fmode_wo
		jsr  fopen
		bcc  save6

		;; existing files can't be overwritten, must be deleted first
		cmp  #lerr_fileexists
		bne  save_err
		ldx  retry
		bne  save_err
		inc  retry
		lda  own_file
		ora  ex_force
		bne  save5
		STATUS(txt_exists)
		sec
		rts
save5:	lda  sname_ref
		ldy  sname_ref+1
		ldx  #fcmd_del
		jsr  fcmd
		jmp  save4

save6:	stx  fd
		SAY(txt_saving)
		lda  #0
save7:	sta  tbase
		jsr  set_block
		lda  tend				; number of bytes in this bank
		sta  bp+3
		lda  tend+1
		sec
		sbc  tbase
		sta  bp+4
		cmp  #$20
		bcc  save7b
		lda  #0
		sta  bp+3
		lda  #$20
		sta  bp+4
save7b:	lda  bp+3
		ora  bp+4
		beq  save7c
		lda  fd
		ldx  #bp
		jsr  fwrite
		bcs  save_close_err
		lda  tbase
		adc  #$20				; (c=0)
		cmp  tend+1
		bcc  save7
		beq  save7
save7c:	ldx  fd
		jsr  fclose

		;; Data is written delayed, so this is the only way to make sure,
		;; that everything has reached the disc
		lda  sname_ref
		ldy  sname_ref+1
		ldx  #fmode_ro
		jsr  fopen
		bcs  save_err
		stx  fd
		lda  #0
		sta  qq
save8:	sta  tbase				; compare page by page
		ldx  #0
		stx  bp
		stx  bp+2
		stx  bp+3
		inx
		stx  bp+4
		cmp  tend+1
		bne  save8b
		dec  bp+4
		lda  tend
		beq  save8e
		sta  bp+3
save8b:	lda  bp+3
		sta  clin_cmp
		lda  vpage
		sta  bp+1
		sta  qq+1
save8c:	lda  fd
		ldx  #bp
		jsr  fread
		bcs  save_close_err
		lda  bp+3
		ora  bp+4
		bne  save8c
		lda  tbase
		jsr  load_page
		ldy  #0
save8d:	lda  (qq),y
		cmp  cache,y
		bne  save_verify
		iny
		cpy  clin_cmp
		bne  save8d
		ldx  tbase
		inx
		txa
		cpx  tend+1
		bcc  save8
		beq  save8
save8e:	ldx  fd
		jsr  fclose

		jsr  clear_status
		SAY(sname)
		SAY(txt_written)
		jsr  show_size
		SAY(txt_bytes)

		ldy  #0					; unchanged, if it's another file
save9:	lda  sname,y
		cmp  name,y
		bne  save10
		iny
		cmp  #0
		bne  save9
		lda  #0
		sta  modified
		sta  new_file
save10:	clc
		rts

save_verify:
		lda  #lerr_ioerror
save_close_err:
		pha
		ldx  fd
		jsr  fclose
		pla
save_err:
		pha
		STATUS(txt_cantwrite)
		pla
		pha
		lsr  a
		lsr  a
		lsr  a
		lsr  a
		jsr  print_nibble
		pla
		and  #$0f
		jsr  print_nibble
		sec
		rts

		;; parameters to read or write page A of the text
set_block:
		jsr  map_page
		sta  bp+1
		sty  bp+2
		lda  #0
		sta  bp
		sta  bp+3
		rts

print_nibble:
		tax
		lda  hex_tab,x
		jmp  out

		RELO_END ; no more code to relocate

		;; command, operator, motion
short_tab:
		.byte "x","d","l"
		.byte "X","d","h"
		.byte "D","d","$"
		.byte "C","c","$"
		.byte "s","c","l"
		.byte "S","c","c"
		.byte "Y","y","y"
		.byte 0

dec_lo:	.byte <1, <10, <100, <1000, <10000
dec_hi:	.byte >1, >10, >100, >1000, >10000
hex_tab:
		.text "0123456789ABCDEF"

txt_esc:		.text 27,"[",0
txt_eol:		.text 27,"[K",0
txt_region:		.text 27,"[1;",0
txt_clear:		.text 27,"[2J",0
txt_scrollup:	.text 27,"D",0
txt_scrolldown:	.text 27,"M",0

txt_insert:		.text "-- INSERT --",0
txt_noname:		.text "No file name",0
txt_saving:		.text "Saving...",0
txt_new:		.text " [new file]",0
txt_modified:	.text " [modified]",0
txt_line:		.text ": line ",0
txt_of:			.text " of ",0
txt_comma:		.text ", ",0
txt_bytes:		.text " bytes",0
txt_written:	.text " written, lines: ",0
txt_noundo:		.text "Nothing to undo",0
txt_nomem:		.text "Not enough memory",0
txt_notfound:	.text "Pattern not found",0
txt_nopattern:	.text "No pattern",0
txt_badcmd:		.text "Unknown command",0
txt_notsaved:	.text "Not saved since last change (:q! overrides)",0
txt_exists:		.text "File exists (:w! overrides)",0
txt_cantwrite:	.text "NOT SAVED, error $",0
txt_toobig:		.text "vi: file is too big",$0a,0
txt_howto:
		.text "usage: vi [file]",$0a,0

name:		.buf MAXNAME+1
sname:		.buf MAXNAME+1
linebuf:	.buf MAXLINE+1
pattern:	.buf MAXLINE+1

modified:	.byte 0
new_file:	.byte 0
undo_valid:	.byte 0
yank_lines:	.byte 0				; yank buffer contains whole lines
keep_wcol:	.byte 0
dirty:		.byte 0
dirty_prev:	.byte 0
pushed:		.byte 0
bigword:	.byte 0
ex_force:	.byte 0
ex_quit:	.byte 0
own_file:	.byte 0
retry:		.byte 0
input_major:	.byte 0
banks:		.buf 8				; RAM banks with the text
vpage:		.byte 0				; page to compare a file
tbase:		.byte 0				; current page, while loading or saving
cpage:		.byte $ff			; page of the text, that is in the cache
csize:		.byte 0
sbyte:		.byte 0
mchar:		.byte 0
lpx:		.byte 0
lpy:		.byte 0
clin_cmp:	.byte 0
fd:			.byte 0
wx:			.byte 0
wy:			.byte 0
rows:		.byte 0				; number of lines for text
crow:		.byte 0				; position of cursor on screen
ccol:		.byte 0
gcol:		.byte 0
llen:		.byte 0
wclass:		.byte 0
ichar:		.byte 0
rawkey:		.byte 0				; key read in advance or 0
nkeys:		.byte 0
ikey:		.byte 0
keybuf:		.buf KEYMAX
ins_dirty:	.byte 0
digits:		.byte 0
cset1:		.byte 0
ilen:		.word 0
num:		.word 0
count1:		.word 0
hoffs:		.word 0				; first visible column
wcol:		.word 0				; column, where j and k want to go to
upos:		.word 0				; (see above)
uins:		.word 0
cache:		.buf 256			; copy of one page of the text

end_of_code:
