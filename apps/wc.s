#include <system.h>
#include <kerrors.h>
#include <stdio.h>

		BUFPAGES equ 8

		start_of_code equ $1000

		.org start_of_code
		
		.byte >LNG_MAGIC,   <LNG_MAGIC
		.byte >LNG_VERSION, <LNG_VERSION
		.byte >(end_of_code-start_of_code+255)
		.byte >start_of_code

		chars equ userzp
		words equ userzp+2
		lines equ userzp+4
		wflag equ userzp+6
		hlp   equ userzp+7
		args  equ userzp+9
		argc  equ userzp+11
		blk   equ userzp+12		; parameters of fread (7 bytes)
		pos   equ userzp+19		; next character
		left  equ userzp+21		; number of characters left
		
		;; wc counts chars, words and lines

		lda  userzp+1
		pha
		lda  userzp
		pha
		lda  #23
		jsr  lkf_set_zpsize
		pla
		sta  argc
		pla
		sta  args+1

		lda  #BUFPAGES
		jsr  lkf_palloc
		nop						; exit on error
		stx  bufpage

		ldx  #5
		lda  #0
		sta  args
	-	sta  total,x
		dex
		bpl  -

		dec  argc
		bne  files
		jsr  count				; no arguments, read stdin
		lda  #$0a
		jsr  putc
		lda  #0
		rts

files:
		lda  argc
		sta  nfiles
		ldx  #stdin
		jsr  fclose				; close old stdin-channel
		nop
file_loop:
		ldy  #0
	-	lda  (args),y			; next argument
		beq  +
		iny
		bne  -
	+	tya
		sec						; (+1)
		adc  args
		sta  args

		ldy  args+1
		ldx  #fmode_ro
		jsr  fopen
		nop						; will use old stdin-channel, as it is the
								; first available fd
		jsr  count
		ldx  #stdin
		jsr  fclose
		nop

		ldy  #0
	-	lda  (args),y
		beq  +
		jsr  putc
		iny
		bne  -
	+	lda  #$0a
		jsr  putc

		ldx  #0					; sum
		ldy  #3
		clc
	-	lda  total,x
		adc  chars,x
		sta  total,x
		inx
		lda  total,x
		adc  chars,x
		sta  total,x
		inx
		clc
		dey
		bne  -

		dec  argc
		bne  file_loop

		lda  nfiles
		cmp  #2
		bcc  +
		ldx  #5
	-	lda  total,x
		sta  chars,x
		dex
		bpl  -
		jsr  print_report
		ldx  #stdout
		bit  txt_total
		jsr  lkf_strout
	+	lda  #0					; return with exitcode=0
		rts

		;; count stdin and print result
count:
		lda  #0
		ldx  #6
	-	sta  chars,x
		dex
		bpl  -

		sta  left
		sta  left+1

loop:	lda  left
		ora  left+1
		bne  next_char
		sta  blk
		sta  blk+2
		sta  blk+3
		sta  pos
		lda  bufpage
		sta  blk+1
		sta  pos+1
		lda  #BUFPAGES
		sta  blk+4
		lda  #stdin
		ldx  #blk
		jsr  fread
		bcs  loop_end
		sec
		lda  #0
		sbc  blk+3
		sta  left
		lda  #BUFPAGES
		sbc  blk+4
		sta  left+1
next_char:
		lda  left
		bne  +
		dec  left+1
	+	dec  left
		ldy  #0
		lda  (pos),y
		inc  pos
		bne  +
		inc  pos+1
	+
		inc  chars
		bne  +
		inc  chars+1
	+	cmp  #$20
		beq  isspace
		cmp  #$08
		beq  isspace
		cmp  #$0a
		bne  not_white_space
		inc  lines
		bne  isspace
		inc  lines+1
isspace:
		bit  wflag
		bpl  wskip
		inc  words
		bne  +
		inc  words+1
	+	lda  #$00
		sta  wflag
wskip:	
		jmp  loop

not_white_space:		
		lda  wflag
		bmi  loop
		lda  #$80
		sta  wflag
		jmp  loop

loop_end:
		cmp  #lerr_eof
		beq  loop_end2
		jmp  lkf_suicerrout

loop_end2:
		bit  wflag				; (last word without newline)
		bpl  print_report
		inc  words
		bne  print_report
		inc  words+1
print_report:
		ldx  lines
		ldy  lines+1
		jsr  print_decimal
		ldx  words
		ldy  words+1
		jsr  print_decimal
		ldx  chars
		ldy  chars+1
		;; (falls through)

print_decimal:
		stx  hlp
		sty  hlp+1
		
		ldx  #4
		ldy  #0

	-	sec
		lda  hlp
		sbc  d_tab_lo,x
		lda  hlp+1
		sbc  d_tab_hi,x
		bcc  +

		sta  hlp+1
		lda  hlp
		sbc  d_tab_lo,x
		sta  hlp
		iny
		jmp  -

	+	tya
		beq  +
		ora  #"0"
		jsr  putc
		ldy  #"0"

	+	dex
		bne  -
		lda  hlp
		ora  #"0"
		jsr  putc
		lda  #$20		
putc:	sec						; forced (non blocking)
		stx  wflag
		ldx  #stdout
		jsr  lkf_fputc
		nop
		ldx  wflag
		rts
			
		RELO_END ; no more code to relocate
				
txt_total:
		.text "total"
		.byte $0a,$00

d_tab_lo: .byte <1, <10, <100, <1000, <10000
d_tab_hi: .byte >1, >10, >100, >1000, >10000

total:	.buf 6
nfiles:	.buf 1
bufpage: .buf 1

end_of_code:

