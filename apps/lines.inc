		;; for emacs: -*- MODE: asm; tab-width: 4; -*-

		;; text tools: options, input files, reading and writing lines
		;; (included by grep, head, sort and partly by tail)
		;;
		;; The program must have "ln_option", it gets every option letter in A
		;; and returns with c=1 if there is no such option, and the texts
		;; "txt_usage" and "txt_noopen"

		;; (call lkf_set_zpsize first)
ln_init:
		ldx  userzp				; argc (args+1 is the page of the arguments)
		dex
		stx  argc
		lda  #0
		sta  args
		sta  obuf
		sta  opos
		lda  #1
		jsr  lkf_palloc
		nop						; exit on error
		stx  obuf+1

		;; get options
ln_opts:
		lda  argc
		beq  ln_start
		lda  args
		pha
		jsr  ln_next
		ldy  #0
		lda  (args),y
		cmp  #"-"
		bne  ln_noopt
		iny
		lda  (args),y
		beq  ln_noopt			; (single "-")
		pla
		sty  optpos
		dec  argc
ln_optloop:
		ldy  optpos
		lda  (args),y
		beq  ln_opts
		inc  optpos
		jsr  ln_option
		bcc  ln_optloop
ln_usage:
		ldx  #stderr
		bit  txt_usage
		jsr  lkf_strout
		lda  #1
		jmp  lkf_suicide
ln_noopt:
		pla
		sta  args
ln_start:
		rts

		;; next argument
ln_next:
		ldy  #0
ln_next1:
		lda  (args),y
		iny
		cmp  #0
		bne  ln_next1
		tya
		clc
		adc  args
		sta  args
		rts

		;; get value of an option (rest of the argument or next argument)
		;; > c=0: lp=number, c=1: no number
ln_number:
		ldy  optpos
		lda  (args),y
		bne  ln_num1
		lda  argc
		beq  ln_numerr
		dec  argc
		jsr  ln_next
		lda  #0
		sta  optpos
ln_num1:
		lda  #0
		sta  lp
		sta  lp+1
ln_num2:
		ldy  optpos
		lda  (args),y
		beq  ln_numok
		inc  optpos
		sec
		sbc  #"0"
		bcc  ln_numerr
		cmp  #10
		bcs  ln_numerr
		pha
		lda  lp+1				; lp=lp*10+A
		pha
		lda  lp
		asl  a
		rol  lp+1
		asl  a
		rol  lp+1
		adc  lp
		sta  lp
		pla
		adc  lp+1
		sta  lp+1
		asl  lp
		rol  lp+1
		pla
		adc  lp
		sta  lp
		bcc  ln_num2
		inc  lp+1
		jmp  ln_num2
ln_numok:
		clc
		rts
ln_numerr:
		sec
		rts

		;; to be called once after ln_init: allocates the input buffer
ln_buffer:
		lda  #INPAGES
		jsr  lkf_palloc
		nop
		stx  ibuf
		;; or instead: no input buffer (no files means stdin)
ln_files:
		lda  #0
		sta  manyf
		lda  argc
		beq  ln_stdin
		cmp  #2
		bcc  ln_onefile
		inc  manyf
ln_onefile:
		ldx  #stdin
		jmp  fclose				; (files will get this number)
ln_stdin:
		dec  argc
		rts

		;; open next file
		;; > c=1: no more files
ln_open:
		lda  argc
		beq  ln_numerr			; (c=1)
		bpl  ln_open1
		inc  argc
		jmp  ln_reset
ln_open1:
		dec  argc
		jsr  ln_next
		lda  args
		ldy  args+1
		ldx  #fmode_ro
		jsr  fopen
		bcc  ln_reset
		jsr  ln_flush			; try the next one
		ldy  #0
ln_open2:
		lda  (args),y
		beq  ln_open3
		ldx  #stderr
		sec
		jsr  fputc
		iny
		bne  ln_open2
ln_open3:
		ldx  #stderr
		bit  txt_noopen
		jsr  lkf_strout
		jmp  ln_open
ln_reset:
		lda  #0
		sta  pos
		sta  end
		sta  ineof
		lda  ibuf
		sta  pos+1
		sta  end+1
		clc
		rts

		;; current file isn't needed any more
ln_close:
		ldx  #stdin
		jmp  fclose

		;; get next line
		;; > c=0: line=address, ends with $0a (also if it's missing in the file)
		;; > c=1: end of file
ln_get:
		lda  pos
		sta  line
		sta  lp
		lda  pos+1
		sta  line+1
		sta  lp+1
lg_scan:
		ldy  lp
		lda  #0
		sta  lp
lg_loop:
		cpy  end
		bne  lg_next
		lda  lp+1
		cmp  end+1
		beq  lg_more
lg_next:
		lda  (lp),y
		iny
		bne  lg_same
		inc  lp+1
lg_same:
		cmp  #$0a
		bne  lg_loop
		sty  pos
		lda  lp+1
		sta  pos+1
		clc
		rts

lg_more:
		bit  ineof
		bmi  lg_eof
		lda  #0					; move begin of the line to the begin of the
		sta  blk				; buffer
		tay
		lda  ibuf
		sta  blk+1
		cmp  line+1
		bne  lg_move
		lda  line
		beq  lg_moved
lg_move:
		lda  line
		cmp  end
		bne  lg_move1
		lda  line+1
		cmp  end+1
		beq  lg_move2
lg_move1:
		lda  (line),y
		sta  (blk),y
		inc  line
		bne  lg_move3
		inc  line+1
lg_move3:
		inc  blk
		bne  lg_move
		inc  blk+1
		bne  lg_move
lg_move2:
		lda  blk
		sta  end
		lda  blk+1
		sta  end+1
		lda  #0
		sta  line
		lda  ibuf
		sta  line+1
lg_moved:
		sec						; space left (keep 1 byte)
		lda  #$ff
		sbc  end
		sta  blk+3
		lda  ibuf
		clc
		adc  #INPAGES-1
		sec
		sbc  end+1
		sta  blk+4
		ora  blk+3
		beq  lg_cut				; line is too long
		jsr  ln_flush_io		; (so the output isn't late)
		lda  end
		sta  blk
		sta  lp
		lda  end+1
		sta  blk+1
		sta  lp+1
		lda  #0
		sta  blk+2
		lda  #stdin
		ldx  #blk
		jsr  fread
		bcs  lg_err
		lda  blk
		sta  end
		lda  blk+1
		sta  end+1
		jmp  lg_scan
lg_err:
		cmp  #lerr_eof
		beq  lg_err1
		jmp  lkf_suicerrout
lg_err1:
		lda  #$80
		sta  ineof
lg_eof:
		lda  line
		cmp  end
		bne  lg_cut
		lda  line+1
		cmp  end+1
		beq  lg_end				; (c=1)
lg_cut:
		ldy  #0					; there is always room for 1 byte
		lda  #$0a
		sta  (end),y
		lda  end
		sta  pos
		lda  end+1
		sta  pos+1
		clc
lg_end:
		rts

		;; write current line (including $0a)
ln_put:
		sec
		lda  line
		sbc  opos
		sta  lp
		lda  line+1
		sbc  #0
		sta  lp+1
		ldy  opos
lp_loop:
		lda  (lp),y
		sta  (obuf),y
		iny
		beq  lp_full
		cmp  #$0a
		bne  lp_loop
		sty  opos
		rts
lp_full:
		inc  lp+1
		pha
		jsr  ln_flush256
		ldy  #0
		pla
		cmp  #$0a
		bne  lp_loop
		rts

		;; write single character (A and X don't change)
ln_putc:
		ldy  opos
		sta  (obuf),y
		inc  opos
		bne  ln_ret
		pha
		txa
		pha
		jsr  ln_flush256
		pla
		tax
		pla
ln_ret:	rts

		;; keep number of bytes for fread
ln_flush_io:
		lda  blk+3
		pha
		lda  blk+4
		pha
		jsr  ln_flush
		pla
		sta  blk+4
		pla
		sta  blk+3
		rts

		;; write the output buffer
ln_flush:
		lda  opos
		beq  ln_ret
		sta  blk+3
		lda  #0
		beq  ln_flush1
ln_flush256:
		lda  #0
		sta  blk+3
		lda  #1
ln_flush1:
		sta  blk+4
		lda  #0
		sta  blk
		sta  blk+2
		sta  opos
		lda  obuf+1
		sta  blk+1
		lda  #stdout
		ldx  #blk
		jsr  fwrite
		nop						; exit on error
		rts
