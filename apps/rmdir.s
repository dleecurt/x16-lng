		;; for emacs: -*- MODE: asm; tab-width: 4; -*-
		;; rmdir - remove empty directories

#include <system.h>
#include <kerrors.h>
#include <stdio.h>
#include <fs.h>

		start_of_code equ $1000

		args   equ userzp
		count  equ userzp+2

		.org start_of_code

		.byte >LNG_MAGIC,   <LNG_MAGIC
		.byte >LNG_VERSION, <LNG_VERSION
		.byte >(end_of_code-start_of_code+255)
		.byte >start_of_code

		lda  #3
		jsr  lkf_set_zpsize
		ldx  args
		stx  count
		ldy  #0
		sty  args
		dec  count
		bne  next
		ldx  #stderr
		bit  howto_txt
		jsr  lkf_strout
		lda  #1
		rts

loop:
		lda  args
		ldy  args+1
		jsr  fopendir
		bcs  +
		jsr  fclose
		lda  args
		ldy  args+1
		ldx  #fcmd_rmdir
		jsr  fcmd
	+
		bcc  next_dir
		pha
		ldy  #0
	-	lda  (args),y
		beq  +
		sec
		ldx  #stderr
		jsr  fputc
		iny
		bne  -
	+	ldx  #stderr
		pla
		cmp  #lerr_fileexists
		beq  +
		bit  txt_error
		jsr  lkf_strout
		jmp  ++
	+	bit  txt_exists
		jsr  lkf_strout
	+	lda  #1
		sta  exitcode
next_dir:
		dec  count
		beq  done
next:							; next argument
		ldy  #0
	-	lda  (args),y
		beq  +
		iny
		bne  -
	+	tya
		sec						; (+1)
		adc  args
		sta  args
		jmp  loop
done:	lda  exitcode
		rts

		RELO_END ; no more code to relocate

txt_error:
		.text ": no such directory"
		.byte $0a,$00
txt_exists:
		.text ": directory is not empty"
		.byte $0a,$00
howto_txt:
		.text "Usage: rmdir directory ..."
		.byte $0a,$00
exitcode:	.byte 0

end_of_code:
