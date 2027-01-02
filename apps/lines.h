		;; for emacs: -*- MODE: asm; tab-width: 4; -*-

		;; zeropage of programs that are using lines.inc

		args   equ userzp		; current argument (at the start: argc/argv)
		argc   equ userzp+2		; number of arguments left, $ff=stdin
		blk    equ userzp+3		; parameters of fread and fwrite (5 bytes)
		pos    equ userzp+8		; next line in the buffer
		end    equ userzp+10	; end of the data in the buffer
		line   equ userzp+12	; current line, ends with $0a
		lp     equ userzp+14	; (temporary)
		obuf   equ userzp+16	; output buffer (1 page)
		opos   equ userzp+18	; number of bytes in the output buffer
		ibuf   equ userzp+19	; first page of the input buffer
		ineof  equ userzp+20	; $80: no more data for the input buffer
		optpos equ userzp+21	; position in current argument (options)
		manyf  equ userzp+22	; >0: more than one file
		LNZP   equ userzp+23	; first address for other purposes

		INPAGES equ 8			; (longer lines are cut into pieces)
