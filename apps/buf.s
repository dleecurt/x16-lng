		;; memory bufferd stream
		;; stdin is written into memory until EOF, then
		;; output to stdout
		
#include <system.h>
#include <stdio.h>
#include <kerrors.h>

		start_of_code equ $1000

		.org start_of_code
		
		.byte >LNG_MAGIC,   <LNG_MAGIC
		.byte >LNG_VERSION, <LNG_VERSION
		.byte >(end_of_code-start_of_code+255)
		.byte >start_of_code

		blk equ userzp+3		; parameters of fread and fwrite (7 bytes)

		lda  #10
		jsr  lkf_set_zpsize
		
		lda  userzp
		cmp  #1
		beq  +

		;; HowTo
		ldx  #stderr
		bit  howto_txt
		jsr  lkf_strout
		lda  #1
		jmp  lkf_suicide

	+	ldx  userzp+1
		jsr  lkf_free

		ldy  #0
		sty  userzp
		sty  userzp+1
		
read_loop:
		lda  #1
		jsr  lkf_palloc
		nop
		stx  userzp+1
		txa
		ldy  num_pages
		sta  pages,y
		inc  num_pages
		lda  #0
		sta  blk
		sta  blk+2				; (own memory)
		sta  blk+3
		stx  blk+1
		lda  #1
		sta  blk+4
	-	lda  #stdin
		ldx  #blk
		jsr  fread
		bcs  read_loop_end
		lda  blk+3
		ora  blk+4
		bne  -
		beq  read_loop

read_loop_end:
		cmp  #lerr_eof
		beq  +
		jmp lkf_suicerrout

	+	lda  blk				; number of bytes in the last page
		sta  userzp+2
		ldx  #stdin
		jsr  fclose
		ldy  #0
		sty  cur_page
write_loop:
		ldx  cur_page
		lda  pages,x
		sta  userzp+1
		inx
		stx  cur_page
		cpx  num_pages
		beq  write_last_page
		lda  #0
		ldx  #1
		jsr  write_block
		jmp  write_loop

write_last_page:
		lda  userzp+2
		beq  write_loop_end
		ldx  #0
		jsr  write_block

write_loop_end:
		lda  #0
		rts						; exit(0)
		
		;; write A+256*X bytes
write_block:
		sta  blk+3
		stx  blk+4
		lda  #0
		sta  blk
		sta  blk+2
		lda  userzp+1
		sta  blk+1
		lda  #stdout
		ldx  #blk
		jsr  fwrite
		nop
		rts

		RELO_END ; no more code to relocate

num_pages:		.byte 0
cur_page:		.byte 0
pages:			.buf 192
howto_txt:		.text "Usage: buf",$0a
				.text "  read stdin into memory until EOF,",$0a
				.text "  then pass to stdout.",$0a,0

end_of_code:


