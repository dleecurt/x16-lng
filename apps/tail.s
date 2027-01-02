		;; for emacs: -*- MODE: asm; tab-width: 4; -*-

		;; tail, print last lines of files
		;;
		;; The end of the file is kept in up to 8 RAM banks (64K). If the file is
		;; larger, then they are used as a ring buffer

#include <system.h>
#include <kerrors.h>
#include <stdio.h>
#include <fs.h>

		BANKS equ 8

		start_of_code equ $1000

		.org start_of_code

		.byte >LNG_MAGIC,   <LNG_MAGIC
		.byte >LNG_VERSION, <LNG_VERSION
		.byte >(end_of_code-start_of_code+255)
		.byte >start_of_code

#include "lines.h"
		count  equ LNZP			; lines left
		lines  equ LNZP+2
		cur    equ LNZP+4		; number of current bank (index of banks)
		nbanks equ LNZP+5
		wrapped equ LNZP+6		; $80: all banks are in use
		epos   equ LNZP+7		; end of the text: address and bank
		ecur   equ LNZP+9
		cp     equ LNZP+10		; parameters of bank_copy (7 bytes)
		page   equ LNZP+17		; pointer to the page buffer

		lda  #42
		jsr  lkf_set_zpsize
		lda  #10
		sta  lines
		lda  #0
		sta  lines+1
		sta  nbanks
		jsr  ln_init
		jsr  ln_files
		lda  #1
		jsr  lkf_palloc
		nop
		stx  page+1
		lda  #0
		sta  page
		jsr  new_bank
		nop

next_file:
		jsr  ln_open
		bcs  done
		lda  manyf
		beq  no_title
		jsr  title
no_title:
		jsr  read_all
		jsr  ln_close
		jsr  ln_flush
		jsr  find_start
		jsr  write_all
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

		;; allocate another bank
		;; > c=1: A=error
new_bank:
		jsr  lkf_bank_alloc
		bcs  nb_ret
		txa
		ldx  nbanks
		sta  banks,x
		inc  nbanks
nb_ret:	rts

		;; read until end of file
read_all:
		lda  #0
		sta  cur
		sta  wrapped
		sta  blk
		lda  #$a0
		sta  blk+1
ra_loop:
		ldx  cur				; rest of the bank
		lda  banks,x
		sta  blk+2
		sec
		lda  #0
		sbc  blk
		sta  blk+3
		lda  #$c0
		sbc  blk+1
		sta  blk+4
		lda  #stdin
		ldx  #blk
		jsr  fread
		bcs  ra_end
		lda  blk+1
		cmp  #$c0
		bcc  ra_loop
		lda  #$a0				; bank is full, next one
		sta  blk+1
		inc  cur
		lda  cur
		cmp  nbanks
		bcc  ra_loop
		cmp  #BANKS
		bcs  ra_wrap
		jsr  new_bank
		bcc  ra_loop
ra_wrap:
		lda  #0
		sta  cur
		lda  #$80
		sta  wrapped
		bmi  ra_loop
ra_end:
		cmp  #lerr_eof
		beq  +
		jmp  lkf_suicerrout
	+	lda  blk
		sta  epos
		lda  blk+1
		sta  epos+1
		lda  cur
		sta  ecur
		rts

		;; search the begin of the first line to print
		;; > pos, cur
find_start:
		lda  epos
		sta  pos
		lda  epos+1
		sta  pos+1
		lda  lines
		sta  count
		lda  lines+1
		sta  count+1
		ora  count
		beq  fs_ret				; no lines

		jsr  get_page
		jsr  back				; newline at the end of the file doesn't count
		bcs  fs_ret				; (empty)
fs_loop:
		jsr  back
		bcs  fs_ret
		cmp  #$0a
		bne  fs_loop
		lda  count
		bne  +
		dec  count+1
	+	dec  count
		lda  count
		ora  count+1
		bne  fs_loop
		inc  pos				; start behind the newline
		bne  fs_ret
		inc  pos+1
		lda  pos+1
		cmp  #$c0
		bcc  fs_ret
		lda  #$a0
		sta  pos+1
		inc  cur
		lda  cur
		cmp  nbanks				; (wrapped)
		bcc  fs_ret
		lda  #0
		sta  cur
fs_ret:	rts

		;; previous character
		;; > c=0: A=character, c=1: begin of the text
back:
		ldy  pos
		bne  bk_same
		lda  pos+1				; previous page
		cmp  #$a0
		bne  bk_page
		lda  cur				; previous bank
		bne  bk_bank
		bit  wrapped
		bpl  bk_begin
		lda  nbanks
bk_bank:
		sec
		sbc  #1
		sta  cur
		lda  #$c0
		sta  pos+1
bk_page:
		dec  pos+1
		bit  wrapped			; begin of the ring buffer ?
		bpl  bk_get				; (this page isn't used)
		lda  pos+1
		cmp  epos+1
		bne  bk_get
		lda  cur
		cmp  ecur
		bne  bk_get
		inc  pos+1
		lda  pos+1
		cmp  #$c0
		bcc  bk_begin
		lda  #$a0
		sta  pos+1
		inc  cur
		lda  cur
		cmp  nbanks
		bcc  bk_begin
		lda  #0
		sta  cur
bk_begin:
		sec
		rts
bk_get:
		jsr  get_page
		ldy  #0
bk_same:
		dey
		sty  pos
		lda  (page),y
		clc
		rts

		;; copy page to the buffer
get_page:
		lda  #0
		sta  cp
		sta  cp+3
		sta  cp+5				; (own memory)
		sta  cp+6				; 256 bytes
		lda  pos+1
		sta  cp+1
		ldx  cur
		lda  banks,x
		sta  cp+2
		lda  page+1
		sta  cp+4
		ldx  #cp
		clc
		jmp  lkf_bank_copy

		;; write everything from pos/cur to epos/ecur
write_all:
		lda  pos
		sta  blk
		lda  pos+1
		sta  blk+1
wa_loop:
		ldx  cur
		lda  banks,x
		sta  blk+2
		cpx  ecur
		bne  wa_bank
		lda  epos+1				; same bank: behind the end ? (ring buffer)
		cmp  blk+1
		bne  +
		lda  epos
		cmp  blk
	+	bcc  wa_bank
		sec						; last part
		lda  epos
		sbc  blk
		sta  blk+3
		lda  epos+1
		sbc  blk+1
		sta  blk+4
		ora  blk+3
		beq  wa_ret
		jsr  wa_write
wa_ret:	rts
wa_bank:
		sec						; until the end of the bank
		lda  #0
		sbc  blk
		sta  blk+3
		lda  #$c0
		sbc  blk+1
		sta  blk+4
		jsr  wa_write
		lda  #0
		sta  blk
		lda  #$a0
		sta  blk+1
		inc  cur
		lda  cur
		cmp  nbanks
		bcc  wa_loop
		lda  #0
		sta  cur
		beq  wa_loop
wa_write:
		lda  #stdout
		ldx  #blk
		jsr  fwrite
		nop						; exit on error
		rts

#include "title.inc"
#include "lines.inc"

		RELO_END ; no more code to relocate

txt_usage:
		.text "usage: tail [-n lines] [file ...]",$0a,0
txt_noopen:
		.text ": can't open",$0a,0
titles:	.byte 0
banks:	.buf BANKS

end_of_code:
