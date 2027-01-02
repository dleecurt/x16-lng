		;; for emacs: -*- MODE: asm; tab-width: 4; -*-

		;; grep, print lines that match a pattern

#include <system.h>
#include <kerrors.h>
#include <stdio.h>
#include <fs.h>

		start_of_code equ $1000

		.org start_of_code

		.byte >LNG_MAGIC,   <LNG_MAGIC
		.byte >LNG_VERSION, <LNG_VERSION
		.byte >(end_of_code-start_of_code+255)
		.byte >start_of_code

#include "lines.h"
		flags  equ LNZP			; (see below)
		prog   equ LNZP+1		; pointer to the compiled pattern (1 page)
		tp     equ LNZP+3		; current character
		tok    equ LNZP+5		; current token (position in the program)
		sp     equ LNZP+6		; number of entries on the stack
		char   equ LNZP+7
		start  equ LNZP+8		; begin of the match
		pat    equ LNZP+10		; (compiler) pattern
		first  equ LNZP+12		; first token
		number equ LNZP+13		; 24 bit
		count  equ LNZP+16		; 24 bit
		tmp    equ LNZP+19
		tmp2   equ LNZP+20
		prev   equ LNZP+21
		class  equ LNZP+22

		F_ICASE  equ $80
		F_INVERT equ $40
		F_NUMBER equ $20
		F_COUNT  equ $10
		F_LIST   equ $08
		F_BOL    equ $04		; pattern starts with "^"

		;; the program is a list of tokens, bit 7 means "*"
		T_END    equ 0
		T_CHAR   equ 1			; +character
		T_ANY    equ 2
		T_EOL    equ 3
		T_CLASS  equ 4			; +32 bytes, one bit for each character

		lda  #LNZP-userzp+23
		jsr  lkf_set_zpsize
		lda  #0
		sta  flags
		jsr  ln_init
		lda  argc				; the pattern
		bne  +
		jmp  ln_usage
	+	dec  argc
		jsr  ln_next
		lda  #1
		jsr  lkf_palloc
		nop
		stx  prog+1
		lda  #0
		sta  prog
		jsr  compile
		bcc  +
		ldx  #stderr
		bit  txt_pattern
		jsr  lkf_strout
		lda  #1
		jmp  lkf_suicide
	+	jsr  ln_buffer
		lda  argc
		sta  class				; $ff=stdin

next_file:
		jsr  ln_open
		bcs  done
		lda  #0
		ldx  #2
	-	sta  number,x
		sta  count,x
		dex
		bpl  -
next_line:
		jsr  ln_get
		bcs  file_end
		inc  number
		bne  +
		inc  number+1
		bne  +
		inc  number+2
	+	jsr  match				; > c=0: found
		lda  #0
		rol  a
		bit  flags
		bvc  +
		eor  #1
	+	lsr  a
		bcs  next_line
		inc  count
		bne  +
		inc  count+1
		bne  +
		inc  count+2
	+	lda  flags
		and  #F_LIST
		bne  file_end			; one is enough
		lda  flags
		and  #F_COUNT
		bne  next_line
		jsr  print_name
		lda  flags
		and  #F_NUMBER
		beq  +
		ldx  #number
		jsr  print_number
		lda  #":"
		jsr  ln_putc
	+	jsr  ln_put
		jmp  next_line
file_end:
		jsr  ln_close
		lda  flags
		and  #F_LIST
		beq  +
		lda  count
		ora  count+1
		ora  count+2
		beq  next_file
		jsr  put_name
		lda  #$0a
		jsr  ln_putc
		jmp  next_file
	+	lda  flags
		and  #F_COUNT
		beq  next_file
		jsr  print_name
		ldx  #count
		jsr  print_number
		lda  #$0a
		jsr  ln_putc
		jmp  next_file

done:
		jsr  ln_flush
		lda  #0
		rts

ln_option:
		ldx  #5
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

print_name:
		lda  manyf
		beq  pn_ret
		jsr  put_name
		lda  #":"
		jmp  ln_putc
put_name:
		bit  class
		bpl  pn_arg
		ldx  #0
		beq  pn_stdin
pn_arg:
		ldx  args
pn_loop:
		stx  lp
		lda  args+1
		sta  lp+1
		ldy  #0
		lda  (lp),y
		beq  pn_ret
		jsr  ln_putc
		inx
		bne  pn_loop
pn_ret:	rts
pn_stdin:
		lda  txt_stdin,x
		beq  pn_ret
		jsr  ln_putc
		inx
		bne  pn_stdin

		;; print 24 bit number, X=address in zeropage (number is destroyed if
		;; it isn't copied)
print_number:
		lda  0,x
		sta  tp
		lda  1,x
		sta  tp+1
		lda  2,x
		sta  tmp
		ldx  #6
		lda  #0
		sta  prev				; (no leading zeros)
pr_digit:
		ldy  #0
pr_sub:
		sec
		lda  tp
		sbc  dec_lo,x
		pha
		lda  tp+1
		sbc  dec_mid,x
		pha
		lda  tmp
		sbc  dec_hi,x
		bcc  pr_done
		sta  tmp
		pla
		sta  tp+1
		pla
		sta  tp
		iny
		bne  pr_sub
pr_done:
		pla
		pla
		tya
		ora  prev
		bne  pr_out
		txa
		bne  pr_next
pr_out:	sty  prev
		tya
		ora  #"0"
		jsr  ln_putc
		lda  #$80				; (not a digit)
		sta  prev
pr_next:
		dex
		bpl  pr_digit
		rts

		;; ---------------------------------------------------------------
		;; compile pattern (args)
		;; > c=1: error

compile:
		lda  args
		sta  pat
		lda  args+1
		sta  pat+1
		lda  #0
		sta  tok
		lda  #$ff
		sta  prev				; no previous token
		ldy  #0
		lda  (pat),y
		cmp  #"^"
		bne  cm_loop
		lda  flags
		ora  #F_BOL
		sta  flags
		jsr  pat_next
cm_loop:
		jsr  pat_get
		beq  cm_end
		cmp  #"*"
		bne  cm_nostar
		ldy  prev
		cpy  #$ff
		beq  cm_char			; "*" is the first character
		lda  (prog),y
		ora  #$80
		sta  (prog),y
		bne  cm_loop
cm_nostar:
		cmp  #"."
		beq  cm_any
		cmp  #"["
		beq  cm_class
		cmp  #"$"
		beq  cm_eol
		cmp  #92
		bne  cm_char
		jsr  pat_get
		bne  cm_char
		lda  #92				; (at the end of the pattern)
cm_char:
		jsr  fold
		pha
		lda  #T_CHAR
		jsr  emit_token
		pla
		jsr  emit
		jmp  cm_loop
cm_any:
		lda  #T_ANY
		jsr  emit_token
		jmp  cm_loop
cm_eol:
		tax
		ldy  #0					; only special at the end
		lda  (pat),y
		bne  cm_dollar
		lda  #T_EOL
		jsr  emit_token
cm_end:
		lda  #T_END
		jsr  emit_token
		clc
		rts
cm_dollar:
		txa
		bne  cm_char
cm_error:
		sec
		rts

		;; [abc], [a-z], [^abc]
cm_class:
		lda  #T_CLASS
		jsr  emit_token
		ldx  #32				; empty set
	-	lda  #0
		jsr  emit
		dex
		bne  -
		stx  class				; $80: inverted
		jsr  pat_get
		beq  cm_error
		cmp  #"^"
		bne  cc_first
		lda  #$80
		sta  class
		jsr  pat_get
		beq  cm_error
cc_first:						; (a "]" at the begin is a normal character)
		sta  tmp				; begin of the range
		ldy  #0
		lda  (pat),y
		cmp  #"-"
		bne  cc_single
		iny
		lda  (pat),y
		beq  cm_error
		cmp  #"]"				; "-" at the end is a normal character
		beq  cc_single
		jsr  pat_next
		jsr  pat_get
		jmp  cc_range
cc_single:
		lda  tmp
cc_range:
		sta  tmp2				; end of the range
cc_add:
		lda  tmp
		cmp  tmp2
		beq  cc_add2
		bcs  cc_added
cc_add2:
		jsr  set_char
		bit  flags
		bpl  cc_add3
		lda  tmp				; ignore case: add the other one, too
		jsr  other_case
		jsr  set_char
cc_add3:
		inc  tmp
		bne  cc_add
cc_added:
		jsr  pat_get
		beq  cm_error
		cmp  #"]"
		bne  cc_first

		bit  class
		bpl  cc_done
		ldx  #32
		ldy  prev
	-	iny
		lda  (prog),y
		eor  #$ff
		sta  (prog),y
		dex
		bne  -
cc_done:
		lda  #$0a				; never matches the end of the line
		jsr  char_bit
		eor  #$ff
		and  (prog),y
		sta  (prog),y
		jmp  cm_loop

		;; add A to the set
set_char:
		jsr  char_bit
		ora  (prog),y
		sta  (prog),y
		rts

		;; > Y=position of the byte, A=bit
char_bit:
		pha
		lsr  a
		lsr  a
		lsr  a
		sec
		adc  prev
		tay
		pla
		and  #7
		tax
		lda  bits,x
		rts

		;; get next character of the pattern, Z=1: end
pat_get:
		ldy  #0
		lda  (pat),y
		beq  +
pat_next:
		inc  pat
		cmp  #0
	+	rts

		;; (remembers position for "*")
emit_token:
		ldy  tok
		sty  prev
emit:
		ldy  tok
		sta  (prog),y
		inc  tok
		beq  emit_err
		rts
emit_err:
		ldx  #stderr
		bit  txt_toolong
		jsr  lkf_strout
		lda  #1
		jmp  lkf_suicide

		;; if case is ignored: upper -> lower case
fold:
		bit  flags
		bpl  +
		cmp  #$41
		bcc  +
		cmp  #$5b
		bcs  +
		ora  #$20
	+	rts

other_case:
		pha
		and  #$df
		cmp  #$41
		bcc  +
		cmp  #$5b
		bcs  +
		pla
		eor  #$20
		rts
	+	pla
		rts

		;; ---------------------------------------------------------------
		;; search for the pattern in the current line
		;; > c=0: found

match:
		lda  line
		sta  start
		lda  line+1
		sta  start+1
		ldy  #0
		lda  (prog),y
		sta  first
		lda  flags
		and  #F_BOL
		bne  match_here
		lda  first
		cmp  #T_CHAR
		bne  ma_slow

		;; fast search for the first character
		iny
		lda  (prog),y
		sta  char
		ldy  start
		lda  #0
		sta  start
ma_fast:
		lda  (start),y
		iny
		beq  ma_page
ma_fast2:
		bit  flags
		bpl  +
		jsr  fold
	+	cmp  char
		beq  ma_found
		cmp  #$0a
		bne  ma_fast
		sec
		rts
ma_page:
		inc  start+1
		bne  ma_fast2
ma_found:						; (Y=position+1)
		sty  start
		tya
		bne  +
		dec  start+1
	+	dec  start
		jsr  match_here
		bcc  ma_ret
		ldy  start
		lda  #0
		sta  start
		iny
		bne  ma_fast
		inc  start+1
		bne  ma_fast

ma_slow:
		jsr  match_here
		bcc  ma_ret
		ldy  #0
		lda  (start),y
		cmp  #$0a
		beq  ma_ret				; (c=1)
		inc  start
		bne  ma_slow
		inc  start+1
		bne  ma_slow
ma_ret:	rts

		;; does the pattern match here ? (> c=0: yes)
		;; There is one entry on the stack for each "*", it's the alternative
		;; that one more character belongs to it
match_here:
		lda  start
		sta  tp
		lda  start+1
		sta  tp+1
		ldy  #0
		sty  sp
mh_loop:						; Y=token
		sty  tok
		lda  (prog),y
		beq  mh_yes
		bmi  mh_star
		jsr  match_char
		bcs  mh_back
		lda  (prog),y
		jsr  skip_token
		inc  tp
		bne  mh_loop
		inc  tp+1
		bne  mh_loop

mh_star:
		jsr  push
		ldy  tok
		lda  (prog),y
		jsr  skip_token
		jmp  mh_loop

mh_back:
		ldx  sp
		beq  mh_no
		dex
		stx  sp
		lda  st_lo,x
		sta  tp
		lda  st_hi,x
		sta  tp+1
		ldy  st_tok,x
		sty  tok
		lda  (prog),y
		jsr  match_char
		bcs  mh_back
		inc  tp
		bne  mh_star
		inc  tp+1
		bne  mh_star
mh_yes:
		clc
		rts
mh_no:
		sec
		rts

push:
		ldx  sp
		lda  tp
		sta  st_lo,x
		lda  tp+1
		sta  st_hi,x
		lda  tok
		sta  st_tok,x
		inc  sp
		rts

		;; < A=token, Y=position, > Y=next one
skip_token:
		and  #$7f
		cmp  #T_CHAR
		beq  sk_2
		cmp  #T_CLASS
		bne  sk_1
		tya
		clc
		adc  #33
		tay
		rts
sk_2:	iny
sk_1:	iny
		rts

		;; does the character (tp) match token A (at position Y) ?
		;; > c=0: yes, Y=position of the token
match_char:
		and  #$7f
		tax
		ldy  #0
		lda  (tp),y
		cpx  #T_EOL
		beq  mc_eol
		cmp  #$0a
		beq  mc_no
		cpx  #T_ANY
		beq  mc_yes
		cpx  #T_CLASS
		beq  mc_class
		jsr  fold
		ldy  tok
		iny
		cmp  (prog),y
		bne  mc_no
mc_yes:
		ldy  tok
		clc
		rts
mc_eol:
		cmp  #$0a
		bne  mc_no
		;; the newline isn't part of the match: must be the last token
		clc
		pla
		pla
		jmp  mh_yes
mc_class:
		pha
		lsr  a
		lsr  a
		lsr  a
		sec
		adc  tok
		tay
		pla
		and  #7
		tax
		lda  bits,x
		and  (prog),y
		bne  mc_yes
mc_no:
		sec
		rts

#include "lines.inc"

		RELO_END ; no more code to relocate

txt_usage:
		.text "usage: grep [-cilnv] pattern [file ...]",$0a
		.text "  -i ignore case    -v lines that don't match",$0a
		.text "  -n line numbers   -c just count them   -l names of files",$0a
		.text "pattern: . any character, [a-z] one of, * repeat, ^ begin, $ end",$0a,0
txt_noopen:
		.text ": can't open",$0a,0
txt_stdin:
		.text "(stdin)",0
txt_pattern:
		.text "grep: illegal pattern",$0a,0
txt_toolong:
		.text "grep: pattern is too long",$0a,0

opt_char:	.byte "i","v","n","c","l"
opt_flag:	.byte F_ICASE, F_INVERT, F_NUMBER, F_COUNT, F_LIST
bits:		.byte 1,2,4,8,16,32,64,128

dec_lo:		.byte <1, <10, <100, <1000, <10000, <34464, <16960
dec_mid:	.byte >1, >10, >100, >1000, >10000, >34464, >16960
dec_hi:		.byte  0,   0,    0,     0,      0,      1,     15

st_lo:		.buf 256
st_hi:		.buf 256
st_tok:		.buf 256

end_of_code:
