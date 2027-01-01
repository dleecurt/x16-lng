		;; for emacs: -*- MODE: asm; tab-width: 4; -*-

		;; color - set default colors of the console (Commander X16)

#include <system.h>
#include <stdio.h>

		start_of_code equ $1000

		.org start_of_code

		.byte >LNG_MAGIC,   <LNG_MAGIC
		.byte >LNG_VERSION, <LNG_VERSION
		.byte >(end_of_code-start_of_code+255)
		.byte >start_of_code

		lda  userzp				; number of arguments
		sta  argc
		cmp  #1
		beq  show_colors
		cmp  #4
		bcs  howto

		;; get arguments

		ldy  #0
		sty  userzp
	-	iny						; skip command name
		lda  (userzp),y
		bne  -
		iny
		jsr  find_color
		sta  fg
		lda  argc
		cmp  #3
		bne  +
		iny
		jsr  find_color
		clc
		adc  #10
		sta  bg
	+
		;; set colors and make them the default

		lda  fg
		jsr  set_color
		lda  bg
		beq  +					; no background given
		jsr  set_color
	+	ldx  #stdout
		bit  txt_store
		jsr  lkf_strout
		nop
		lda  bg
		beq  +
		ldx  #stdout			; show new background
		bit  txt_clear
		jsr  lkf_strout
		nop
	+	lda  #0
		rts

howto:	ldx  #stderr
		bit  txt_howto
		jsr  lkf_strout
		lda  #1
		rts

		;; print names of all colors

show_colors:
		ldx  #0
		stx  index
		stx  pos
	-	ldx  index
		lda  codes,x
		beq  ++
		clc
		adc  #10
		jsr  set_color
		lda  #32
		jsr  putc
		jsr  putc
		lda  #0
		jsr  set_color
		lda  #32
		jsr  putc
		ldx  index
		lda  codes,x
		jsr  set_color
	-	ldx  pos
		inc  pos
		lda  names,x
		beq  +
		jsr  putc
		jmp  -
	+	jsr  set_color			; (A=0)
		lda  #10
		jsr  putc
		inc  index
		bne  --
	+	lda  #0
		rts

		;; get number of color
		;; < Y=offset of name
		;; > A=code for text color, Y=offset of end of name

find_color:
		sty  pos
		ldx  #0
		stx  index
	-	ldy  pos
	-	lda  names,x
		cmp  (userzp),y
		bne  +
		cmp  #0
		beq  ++
		inx
		iny
		bne  -

	+ -	lda  names,x			; skip rest of name
		inx
		cmp  #0
		bne  -
		inc  index
		ldy  index
		lda  codes,y
		bne  ---
		pla						; unknown name
		pla
		jmp  howto

	+	ldx  index
		lda  codes,x
		rts

		;; print <ESC>[Am

set_color:
		pha
		lda  #27
		jsr  putc
		lda  #"["
		jsr  putc
		pla
		ldy  #"0"-1				; decimal, up to 3 digits
		sec
	-	iny
		sbc  #100
		bcs  -
		adc  #100
		cpy  #"0"
		beq  +
		jsr  putc_y
	+	ldy  #"0"-1
		sec
	-	iny
		sbc  #10
		bcs  -
		adc  #10
		jsr  putc_y
		ora  #"0"
		jsr  putc
		lda  #"m"

putc:	sta  char
		sec
		ldx  #stdout
		jsr  fputc
		nop
		lda  char
		rts

putc_y:	pha
		tya
		jsr  putc
		pla
		rts

		RELO_END ; no more code to relocate

txt_store:
		.text 27,"[8]",0
txt_clear:
		.text 27,"[2J",27,"[H",0

txt_howto:
		.text "usage: color [text [background]]",$0a
		.text " set default colors of this console",$0a
		.text " (without argument: show colors)",$0a,0

names:
		.text "black",0,"red",0,"green",0,"orange",0,"blue",0
		.text "purple",0,"cyan",0,"lightgrey",0,"darkgrey",0
		.text "lightred",0,"lightgreen",0,"yellow",0,"lightblue",0
		.text "white",0
codes:	.byte 30,31,32,33,34,35,36,37,90,91,92,93,94,97,0

fg:		.byte 0
bg:		.byte 0
argc:	.buf 1
index:	.buf 1
pos:	.buf 1
char:	.buf 1

end_of_code:
