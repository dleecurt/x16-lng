		;; for emacs: -*- MODE: asm; tab-width: 4; -*-

		;; head, print first lines of files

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
		count  equ LNZP			; lines left
		lines  equ LNZP+2

		lda  #27
		jsr  lkf_set_zpsize
		lda  #10
		sta  lines
		lda  #0
		sta  lines+1
		jsr  ln_init
		jsr  ln_buffer

next_file:
		jsr  ln_open
		bcs  done
		lda  manyf
		beq  no_title
		jsr  title
no_title:
		lda  lines
		sta  count
		lda  lines+1
		sta  count+1
next_line:
		lda  count
		ora  count+1
		beq  file_end
		jsr  ln_get
		bcs  file_end
		jsr  ln_put
		lda  count
		bne  +
		dec  count+1
	+	dec  count
		jmp  next_line
file_end:
		jsr  ln_close
		jmp  next_file
done:
		jsr  ln_flush
		lda  #0
		rts

ln_option:
		cmp  #"n"
		beq  get_lines
		cmp  #"0"
		bcc  bad_option
		cmp  #"9"+1
		bcs  bad_option
		dec  optpos				; "-20" is like "-n 20"
get_lines:
		jsr  ln_number
		bcs  bad_option
		lda  lp
		sta  lines
		lda  lp+1
		sta  lines+1
		rts						; (c=0)
bad_option:
		sec
		rts

#include "title.inc"
#include "lines.inc"

		RELO_END ; no more code to relocate

txt_usage:
		.text "usage: head [-n lines] [file ...]",$0a,0
txt_noopen:
		.text ": can't open",$0a,0
titles:	.byte 0

end_of_code:
