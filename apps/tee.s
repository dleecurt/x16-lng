		;; tee - v1.0
		;; (c) 1999 Piotr Roszatycki <dexter@fnet.pl>
		
#include <system.h>
#include <kerrors.h>
#include <stdio.h>

		start_of_code equ $1000

		.org start_of_code
		
		.byte >LNG_MAGIC,   <LNG_MAGIC
		.byte >LNG_VERSION, <LNG_VERSION
		.byte >(end_of_code-start_of_code+255)
		.byte >start_of_code

		tee_argv equ userzp
		tee_file equ userzp+2
		blk      equ userzp+3	; parameters of fread and fwrite (7 bytes)

		BUFPAGES equ 4

		lda #10					; allocate 10 bytes of zeropage
		jsr lkf_set_zpsize			; (2 is default)
		
		ldx #stdout				; write to stdout if no argument
		stx tee_file

		lda tee_argv				; get number of arguments submitted
		cmp #1
		beq tee_fread
		cmp #2
		bne tee_help 				; no argument - print help

		;; read file name
		ldy #0
		sty tee_argv				; now (userzp) points to first argument
	-	iny
		lda (tee_argv),y
		bne -					; skip first argument
		iny
		
		tya					; (userzp) -> A/Y
		clc
		adc tee_argv
		ldy tee_argv+1
		bcc +
		iny
	+	sec
		ldx #fmode_wo				; (write only)
		jsr fopen				; open file
		bcc +
		jmp lkf_suicerrout
	+	stx tee_file
		
tee_fread:
		lda #BUFPAGES
		jsr lkf_palloc
		nop						; exit on error
		stx bufpage
tee_loop:
		jsr init_block
		lda #BUFPAGES
		sta blk+4
		lda #stdin
		ldx #blk
		jsr fread
		bcs tee_ferror

		sec						; number of bytes
		lda #0
		sbc blk+3
		tay
		lda #BUFPAGES
		sbc blk+4
		tax
		jsr init_block
		sty blk+3
		stx blk+4
		lda tee_file
		ldx #blk
		jsr fwrite
		nop						; exit on error
		jmp tee_loop

init_block:
		lda #0
		sta blk
		sta blk+2				; (own memory)
		sta blk+3
		lda bufpage
		sta blk+1
		rts

tee_ferror:	
		cmp #lerr_eof
		beq tee_feof
		jmp lkf_suicerrout
tee_feof:
		ldx userzp+2
		jsr fclose
		lda #$00
		rts						; exit(0)

tee_help:
		ldx #stdout
		bit tee_helptext
		jsr lkf_strout
		nop
		lda #1
		jmp lkf_suicide

		RELO_END ; no more code to relocate
		
bufpage:	.buf 1
tee_helptext:
		.text "Usage: tee [file]"
		.byte $0a,$00
		
end_of_code:
