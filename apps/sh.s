
		;; LNG Shell - first version
		;; (signal stuff is missing)

		;; derived from lunix shell, which is derived from
		;; sh0 (minimal lunix shell)

#include <system.h>
#include <stdio.h>
#include <kerrors.h>
#include <fs.h>

SHOPT_NOMSG	    equ	 $80  	 ; no startup message
SHOPT_NOECHO    equ  $40     ; dont echo input
SHOPT_NOPROMPT  equ  $20     ; dont print a prompt
SHOPT_NOQUIT    equ  $10     ; dont quit shell after executing script
SHOPT_DOVERSION equ  $08     ; print shell version _after_ EOF

ARGS	 equ userzp
ARGC	 equ userzp+2
fd_stdin equ userzp+3
pat      equ userzp+4	; pattern (see expand)

MAXCMD   equ 240		; max length of a commandline


		start_of_code equ $1000

		.org start_of_code

		.byte >LNG_MAGIC,   <LNG_MAGIC
		.byte >LNG_VERSION, <LNG_VERSION
		.byte >(end_of_code-start_of_code+255)
		.byte >start_of_code

		; Get more zero page

		lda #6
		jsr lkf_set_zpsize

		ldx #stdin
		stx fd_stdin

		ldx  #0
		stx  exitflag
		stx  childcnt			; no child processes jet
		stx  hist_wr
		stx  options

		lda  #1
	-	sta  histbuf,x			; clear historybuffer
		inx
		bne  -
		stx  histbuf

; Process cmd line options

		ldx ARGS
		stx ARGC
		ldy #0
		sty ARGS

	-	inc ARGS		; Skip cmd name
		lda (ARGS),y
		bne -

; Loop thro arguments

loop:
		inc ARGS		; Skip null
		dec ARGC
		beq finished
		ldy #0
		lda (ARGS),y
		cmp #"-"
		beq +           ; switch?

		;;from_file:
		lda ARGS
		ldy ARGS+1
		sec
		ldx #fmode_ro
		jsr fopen		; open file
		;;nop			; exit on error
		bcs nofile
		stx fd_stdin

		ldy #0
	-	inc ARGS		; Skip filename
		lda (ARGS),y
		bne -
		beq loop

    +

	 	inc ARGS		; yes
		lda (ARGS),y
		beq loop		; no more switches (single "-")

	 	inc ARGS

		cmp #"s"
		bne +			; -s?
		           		; yes
		lda  options
		ora  #SHOPT_NOMSG
		ora  #SHOPT_NOPROMPT
		ora  #SHOPT_NOECHO
		sta  options
		bne  loop

    +
		cmp #"v"
		bne +			; -v?
		           		; yes
		lda  options
		ora  #SHOPT_DOVERSION
		sta  options

		bne  loop
    +

		cmp #"r"
		bne +			; -s?
		           		; yes
		lda  options
		ora  #SHOPT_NOQUIT
		sta  options
		bne  loop
	+
		bne show_usage

finished:

		lda  options
		and  #SHOPT_NOMSG
		bne  +
                            
		; shell version
		ldx  #stdout
		bit  txt_welcome
		jsr  lkf_strout
		nop
	+

		;;ldx  userzp+1
		;;jsr  lkf_free			; free argument page (argumets are ignored)

		;;lda  #3
		;;jsr  lkf_set_zpsize		; allocate 3 zp bytes

		;; re-entered after completed commandlines

start:	lda  #0					; reset status
		sta  stat
		sta  stat2
		sta  bgrflag
		sta  escape_flag
		sta  quote_flag

		lda  exitflag
		cmp  #$ff
		beq  exit0

		jsr  scan_childs

		jsr  print_prompt

		ldy  #tsp_termwx		; visible part of the commandline
		lda  (lk_tsp),y
		sta  termwx
		sec
		sbc  #3
		sta  width
		lda  #0					; reset length of command line
		sta  cmdlen
		sta  curpos
		sta  hoffs
		sta  tabflag
		lda  hist_wr
		sta  hist_rd

		;; read a single commandline

in_loop:
								; forced (blocking) getc
		;;ldx  #stdin
		ldx  fd_stdin
		sec
		jsr  fgetc
		bcc  proc_inp

		cmp  #lerr_eof
		beq  file_end

		pha
		jsr close_file
		pla
		jmp  lkf_suicerrout

nofile:

file_end:

		lda  options
		and  #SHOPT_DOVERSION
		beq  +

		; shell version
		ldx  #stdout
		bit  txt_welcome
		jsr  lkf_strout
		nop

	+
    	lda  options
		and  #SHOPT_NOQUIT
		beq  exit0

		jsr close_file

		ldx  #stdin
		stx  fd_stdin
		;;ldx  #$00	;; we know stdin==0
		stx  options

		jmp start

close_file:
		ldx fd_stdin
		cpx #stdin
		beq _close_file

		jsr fclose
		nop

_close_file:
		rts

show_usage:
		ldx  #stdout
		bit  usage
		jsr  lkf_strout
		nop
exit0:
		jsr  close_file
		lda  #0
		jmp  lkf_suicide			; exit with exitcode 0

got_tab:
		jsr  complete
		jmp  in_loop

proc_inp:
		cmp  #9					; TAB (completion)
		bne  +
		tax
		lda  options
		and  #SHOPT_NOECHO
		beq  got_tab
		ldx  #" "				; (just a space in scripts)
		txa
	+	ldx  #0
		stx  tabflag

		bit  escape_flag
		bmi  do_escape

		cmp  #$7f				; DEL
		beq  key_del
		cmp  #$20
		bcs  got_char
		cmp  #10
		beq  got_return
		cmp  #8
		beq  key_backspace
		cmp  #$1b				; <ESC> ?
		beq  got_escape
		cmp  #$13				; HOME
		beq  key_home
		cmp  #$01				; CTRL+a
		beq  key_home
		cmp  #$05				; END, CTRL+e
		beq  key_end
		cmp  #$04				; CTRL+d
		beq  key_ctrld
		cmp  #$0b				; CTRL+k
		beq  key_kill_end
		cmp  #$15				; CTRL+u
		beq  key_kill_start
		cmp  #$0c				; CTRL+l
		beq  key_clear
		cmp  #$03				; CTRL+c
		beq  key_cancel
to_in_loop:
		jmp  in_loop

got_escape:
		lda  #$80
		sta  escape_flag
		jmp  in_loop

do_escape:
		bvs  +					; stage2
		ldx  #$c0
		stx  escape_flag
		cmp  #"["
		bne  exit_escape
		jmp  in_loop

	+	ldx  #0
		stx  escape_flag
		cmp  #"A"				; csr up
		bne  +
		jmp  up_hist
	+	cmp  #"B"				; csr down
		bne  +
		jmp  down_hist
	+	cmp  #"C"				; csr right
		beq  cursor_right
		cmp  #"D"				; csr left
		bne  exit_escape

		ldx  curpos
		beq  to_in_loop
		dec  curpos
		jmp  redraw_loop

cursor_right:
		ldx  curpos
		cpx  cmdlen
		beq  to_in_loop
		inc  curpos
		jmp  redraw_loop

exit_escape:
		lda  #0
		sta  escape_flag
		jmp  in_loop

got_char:
		jsr  insert_char
		bcs  to_in_loop			; line is too long
		ldx  curpos
		cpx  cmdlen
		bne  redraw_loop
		txa						; just one more character at the end, if
		sec						; there's space left
		sbc  hoffs
		cmp  width
		bcs  redraw_loop
		lda  cmdbuf-1,x
		jsr  putc
		jmp  in_loop

key_home:
		lda  #0
		sta  curpos
		beq  redraw_loop

key_end:
		lda  cmdlen
		sta  curpos
redraw_loop:
		jsr  redraw
		jmp  in_loop

key_backspace:
		ldx  curpos
		beq  to_in_loop
		dec  curpos
		cpx  cmdlen
		bne  key_delete
		dec  cmdlen
		lda  hoffs
		bne  redraw_loop
		lda  #8
		jsr  putc
		jmp  in_loop

key_ctrld:
		lda  cmdlen
		beq  to_file_end		; (empty line, eof)
		bne  key_delete
key_del:
		lda  options			; (not a key, if it's from a script)
		and  #SHOPT_NOECHO
		bne  to_in_loop2
key_delete:
		ldx  curpos
		cpx  cmdlen
		beq  to_in_loop2
		dec  cmdlen
	-	lda  cmdbuf+1,x
		sta  cmdbuf,x
		inx
		cpx  cmdlen
		bcc  -
		jmp  redraw_loop

key_kill_end:
		lda  curpos
		sta  cmdlen
		jmp  redraw_loop

key_kill_start:
		ldx  curpos
		ldy  #0
		sty  curpos
	-	cpx  cmdlen
		beq  +
		lda  cmdbuf,x
		sta  cmdbuf,y
		inx
		iny
		bne  -
	+	sty  cmdlen
		jmp  redraw_loop

key_clear:
		ldx  #stdout
		bit  txt_clear
		jsr  lkf_strout
		jmp  redraw_loop

key_cancel:
		lda  #$0a
		jsr  putc
		jmp  start

to_file_end:
		jmp  file_end
to_in_loop2:
		jmp  in_loop

got_return:
		jsr  putc

		jsr  add_hist
		jsr  intbef				; internal command ("exit") ?
		bcc  +					; no error, then goto prompt

		;; parse_line
		lda  #0					; else reset stopflag and
		sta  stopflg			; read-pointer
		sta  userzp+2
		ldx  cmdlen				; load length of commandline
		bne  dothework			; and start processing it.

	+	jmp  start				; no command, then skip


		;; get next non white space character
		;; from buffer
nexnex:
		jsr  getakt
		bcc  +
	-	cmp  #32
		bne  getakt
		jsr  getnex
		bcs  -
	+	rts

getnex:	inc  userzp+2
getakt:							; get current character from buffer
		ldx  userzp+2
		cpx  cmdlen
		bcs  get_eob			; end of buffer ?
		lda  cmdbuf,x
		tax

		cmp  #"\""
		bne  +             ; not quote
		lda  quote_flag
		eor  #$80
		sta  quote_flag
		;;bne  getnex
		jmp  getnex

	+	bit  quote_flag
		bmi  +             ; dont check special/whitespace when quoted

		cmp  #$20
		beq  got_whitespc		; reached white spaces
		cmp  #$09
		beq  got_whitespc
		cmp  #"!"
		beq  got_special
		cmp  #"&"
		beq  got_special

	+	clc
		txa
		rts

get_eob:
		lda  #0
		.byte $2c
got_whitespc:
		lda  #32
got_special:
		cmp  #0
		sec						; return with A=0 and c=1 if end of buffer
		rts

searched:
		jsr  getnex
		bcc  searched
		jmp  oeb


dothework:						; process commandline
		dex
		lda  cmdbuf,x			; read last character of commandline
		cmp  #"&"				; is it "&" ?
		bne  +

		dec  cmdlen
		beq  cmd_done
		lda  #$80
		sta  bgrflag			; set background-flag (...&)
		lda  #$ff				; NULL
		bne  ++					; yes, then command's stdin=NULL

cmd_done:
		jmp  start

	+
	    lda  #stdin
		;;lda fd_stdin
	+	sta  tmpinfd			; remember channel

next_com:
		ldy  #0					; reset command length
		sty  len
		sty  userzp
		lda  #1
		jsr  lkf_palloc			; allocate single page
		nop
		stx  userzp+1			; (userzp) room for appstruct
		jsr  nexnex
		ldy  #3
		bcs  oeb				; read command

	-	sta  (userzp),y
		iny
		beq  searched			; more then 18 chars, then skip
		jsr  getnex
		bcc  -

oeb:	lda  #0					; add $00 to filename
		sta  (userzp),y
		iny
		jsr  makparampage		; create parameter page
		bcs  param_failed
		tax						; (remember last char)
		lda  #0
		iny
		sta  (userzp),y			; end-marker
		ldy  #0
		lda  tmpinfd
		sta  (userzp),y         ; child stdin
		cpx  #"!"
		bne  +
		;; need more pipes
		jsr  lkf_popen
		nop
		stx  tmpinfd
		tya
		jmp  ++
	+	lda  #stdout
	+	ldy  #1
		sta  (userzp),y         ; child stdout
		lda  #stderr			; changed! always use stderr
		iny
		sta  (userzp),y         ; child stderr

		lda  userzp
		ldy  userzp+1
		jsr  lkf_forkto         ; fork to child

		ror  lasterr
		bpl  +
		jsr  lkf_print_error
	+	stx  lastPID
		sty  lastPID+1

		ldy  #0
		lda  (userzp),y
		cmp  #3
		bcc  +
		tax
		jsr  fclose

	+	ldy  #1
		lda  (userzp),y
		cmp  #3
		bcc  +
		tax
		jsr  fclose

	+	ldx  userzp+1			; release memory needed for app-struct
		jsr  lkf_pfree

		bit  lasterr
		bpl  +
		jmp  start				; skip, print prompt

	+	inc  childcnt
		bit  bgrflag           ; if not "&", then skip message
		bpl  +

		lda  childcnt          ; print " [nn]  PID\n"
		sta  hlp
		lda  #0
		sta  hlp+1
		lda  #91
		jsr  putc
		jsr  decout
		lda  #93
		jsr  putc
		lda  #32
		jsr  putc
		;; ldy  childcnt
		;; ldx  stat
		;; lda  cmdbuf-2,x
		;; sta  hlp
		;; sta  childpidtab_lo,y
		;; lda  cmdbuf-1,x
		;; sta  hlp+1
		;; sta  childpidtab_hi,y
		lda  lastPID
		sta  hlp
		lda  lastPID+1
		sta  hlp+1
		jsr  decout
		lda  #$0a
		jsr  putc

	+	lda  #0
		bit  stopflg
		bmi  toerrrout			; stop, if there was a userbreak
		jsr  getakt
		beq  +					; skip, if this is the last command
		cmp  #"!"
		bne  syntax_error
		inc  userzp+2			; pointer to next char in buffer
		jsr  nexnex				; (skip trailing white spaces)
		bcs  syntax_error
		jmp  next_com			; process next command

syntax_error:
          lda  #11
          jmp  toerrrout

	+	bit  bgrflag			; if not "&", then skip message
		bmi  skipwait			; set, then don't wait for completion

waitfortermempf:
		sec
		jsr  scan_childs+1		; blocking
		lda  lastPID
		ora  lastPID+1
		bne  waitfortermempf

		;; endwait
		lda  #0
		sta  stat2
		jmp  cmd_done

skipwait: jmp  start

toerrrout:
          pha
          sei
          ldx  stat            ; kill all started processes
          beq  killedrdy
          dex
          lda  cmdbuf,x
          tay
          dex
          lda  cmdbuf,x
          stx  stat
          jsr  lkf_getipid
          bcs  toerrrout+1
		;; jsr  kill
          jmp  toerrrout+1

killedrdy:
		ldx  #stderr       ; print error message
		bit  kiltext
		jsr  lkf_strout
		pla
		jsr  hexout
		lda  #$0a
		jsr  putc
		jmp  cmd_done  ; and return to prompt

hexout:
		pha
		lsr  a
		lsr  a
		lsr  a
		lsr  a
		jsr  +
		pla
		and  #15
	+	tax
		lda  hextab,x
		jmp  putc

		;; shell internal command ?

intbef:
          ; reset pointer
		  ldy  #0
          sty  userzp+2

		  ; get first non-space character
          jsr  nexnex
          bcs  noint		; end of buffer, space or special char
		  cmp  #"#"			; "#" starts EOL-Comment => ignore
		  beq  isint
		-
          cmp  beftab,y
          bne  noint
          iny
          jsr  getnex
          bcs  trenn		; end of buffer, space or special char
          jmp  -

		  ; not an internal command
noint:    lda  #0
          sta  exitflag
          sta  userzp+2
          sec
        - rts

          ; return from internal command
isint:
          clc
		  rts

trenn:    lda  beftab,y
          bne  noint

		  ; "exit"

          sei
          lda  childcnt
          beq  +               ; alone on stdout or 2nd try, then exit
          bit  exitflag
          bmi  +
          lda  #128
          sta  exitflag
          ldx  #stdout
          bit  txt0
          jsr  lkf_strout          ; "you have running jobs"
          bcc  -

        + jmp  exit0


		;; > c=0: A=character behind the parameters
		;; > c=1: A=number of error message
makparampage:
		lda  #0
		sta  globflag
		sty  argstart
		jsr  nexnex
		bcs  param_end

param_loop:
		sta  (userzp),y
		bit  quote_flag
		bmi  param_next
		cmp  #"*"
		beq  param_glob
		cmp  #"?"
		bne  param_next
param_glob:
		lda  #$80
		sta  globflag
param_next:
		iny
		cpy  #253
		bcs  param_long
		jsr  getnex
		bcc  param_loop

		pha						; (character behind the argument)
		lda  #0
		sta  (userzp),y
		iny
		bit  globflag
		bpl  +
		jsr  expand
		bcs  param_error
	+	pla
		cmp  #" "
		beq  makparampage

param_end:
		lda  #0
		sta  (userzp),y
		jsr  getakt
		clc
		rts

param_long:
		lda  #1
		rts						; (c=1)
param_error:
		tax
		pla
		txa
		rts						; (c=1)

		;; something's wrong with the arguments, don't start the command
param_failed:
		ldx  #stderr
		cmp  #1
		bcc  +
		beq  ++
		bit  txt_nodir
		jsr  lkf_strout
		jmp  +++
	+	bit  txt_nomatch
		jsr  lkf_strout
		jmp  ++
	+	bit  txt_toomany
		jsr  lkf_strout
	+	ldx  userzp+1
		jsr  lkf_pfree
		ldx  tmpinfd			; close pipe
		bmi  +
		cpx  #3
		bcc  +
		jsr  fclose
	+	jmp  start

decout:
          ldx  #4
          ldy  #0

        - lda  hlp
          cmp  d_tab_lo,x
          lda  hlp+1
          sbc  d_tab_hi,x
          bcc  +

          sta  hlp+1
          lda  hlp
          sbc  d_tab_lo,x
          sta  hlp
          iny
          jmp  -

        + tya
          beq  +
          ora  #"0"
          jsr  putc
          ldy  #"0"

        + dex
          bne  -
          lda  hlp
          ora  #"0"
          jmp  putc


		;; look for terminated childs and print appropriate messages

	-	bit wait_struct

scan_childs:
		clc						; non-blocking
		ldx  #<wait_struct
		ldy  [-]+2
		jsr  lkf_wait				; look for terminated child
		bcs  scan_done
		dec  childcnt
		cmp  #0
		beq  +

		pha
		lda  wait_struct+5		; PID lo
		sta  hlp
		lda  wait_struct+6		; PID hi
		sta  hlp+1
		jsr  decout
		ldx  #stdout
		bit  child_message_txt
		jsr  lkf_strout
		nop
		pla
		jsr  hexout
		lda  #$0a
		jsr  putc

	+	lda  wait_struct+5
		cmp  lastPID
		bne  +
		lda  wait_struct+6
		cmp  lastPID+1
		bne  +
		lda  #0					; last process has finished
		sta  lastPID
		sta  lastPID+1
	+	jmp  scan_childs

scan_done:
		rts

;
; history stuff
;

up_hist:
		ldx  hist_rd
		lda  histbuf,x
		cmp  #1
		beq  +

	-	dex
		lda  histbuf,x
		beq  ++
		cmp  #1
		bne  -

	+	jmp  in_loop			; found $01, then skip (end of buffer)

	+	stx  hist_rd

          ; replace line

hist_update:
		ldy  #0
		sty  hoffs
		ldx  hist_rd
		cpx  hist_wr
		beq  +

	-	inx
		lda  histbuf,x
		beq  +
		sta  cmdbuf,y
		iny
		bne  -

	+	sty  cmdlen
		sty  curpos
		jsr  redraw
	-	jmp  in_loop

down_hist:
		ldx  hist_rd
		cpx  hist_wr
		beq  -               ; end reached, then skip

	-	inx
		lda  histbuf,x
		bne  -

		stx  hist_rd
		jmp  hist_update

		;; add commandline to history
add_hist:
		ldx  hist_wr			; compare with latest commandline
		lda  histbuf,x
		cmp  #1
		beq  add_ok

	-	dex
		lda  histbuf,x
		beq  +
		cmp  #1
		bne  -
		beq  add_ok

	+	ldy  #0
	-	inx
		cpy  cmdlen
		beq  +
		lda  cmdbuf,y
		cmp  histbuf,x
		bne  add_ok
		iny
		bne  -

	+	lda  histbuf,x
		bne  add_ok
		rts						; no need to add same commandline twice
		
add_ok:
		ldx  hist_wr
		inx
		lda  cmdlen
		beq  +++
		ldy  #0

	-	lda  cmdbuf,y
		beq  +
		sta  histbuf,x
		inx
		iny
		cpy  cmdlen
		bne  -

	+	lda  #0
		sta  histbuf,x
		stx  hist_wr

	-	inx
		lda  histbuf,x
		beq  +
		cmp  #1
		bne  -

	+	lda  #1
		sta  histbuf,x
	+	rts

		;; insert A into the commandline, c=1: line is too long
insert_char:
		ldx  cmdlen
		cpx  #MAXCMD
		bcs  +
		pha
	-	cpx  curpos
		beq  ++
		lda  cmdbuf-1,x
		sta  cmdbuf,x
		dex
		jmp  -
	+	rts
	+	pla
		sta  cmdbuf,x
		inc  cmdlen
		inc  curpos
		clc
		rts

		;; print commandline again and set cursor

redraw:
		lda  curpos				; scroll to the side ?
		cmp  hoffs
		bcs  +
		sta  hoffs
	+	sec
		sbc  hoffs
		cmp  width
		bcc  +
		lda  curpos
		sbc  width				; (c=1)
		adc  #0					; (c=1)
		sta  hoffs
	+
		clc
		lda  hoffs
		adc  width
		cmp  cmdlen
		bcc  +
		lda  cmdlen
	+	jsr  print_part
		ldx  #stdout
		bit  txt_eol
		jsr  lkf_strout
		lda  curpos
		;; (falls through)

		;; print commandline from hoffs to A-1
print_part:
		sta  len
		lda  #$0d
		jsr  putc
		jsr  print_prompt
		ldy  hoffs
	-	cpy  len
		bcs  +
		lda  cmdbuf,y
		jsr  putc
		iny
		bne  -
	+	rts

		;; complete the name of a file

complete:
		ldx  curpos				; search start of word
	-	txa
		beq  +
		lda  cmdbuf-1,x
		cmp  #" "
		beq  +
		cmp  #"!"
		beq  +
		cmp  #"&"
		beq  +
		cmp  #"/"
		beq  compl_beep			; (only the current directory can be read)
		dex
		jmp  -
	+	stx  wstart

		lda  #0
		sta  matches
		jsr  open_dir
		bcs  compl_beep

compl_next:
		jsr  next_match
		bcs  compl_eof
		ldy  matches
		inc  matches
		tya
		bne  +
		ldy  #$ff				; first one, copy name
	-	iny
		lda  dir_struct+12,y
		sta  candidate,y
		bne  -
		beq  compl_next
	+	bpl  +
		dec  matches			; (more than 128, doesn't matter)
	+	ldy  #$ff				; remove everything that is different
	-	iny
		lda  candidate,y
		beq  compl_next
		cmp  dir_struct+12,y
		beq  -
		lda  #0
		sta  candidate,y
		beq  compl_next

compl_eof:
		lda  matches
		beq  compl_beep

		sec						; insert rest of the name
		lda  curpos
		sbc  wstart
		tay
		lda  candidate,y
		beq  compl_nothing
	-	lda  candidate,y
		beq  +
		jsr  insert_char
		iny
		bne  -
	+	lda  matches
		cmp  #1
		beq  compl_space
		jsr  redraw
		lda  #$80				; next TAB prints a list
		sta  tabflag
compl_beep:
		lda  #7
		jmp  putc

compl_nothing:
		lda  matches
		cmp  #1
		bne  +
compl_space:					; name is complete
		ldx  curpos
		cpx  cmdlen
		bne  compl_done
		lda  #" "
		jsr  insert_char
compl_done:
		jmp  redraw

	+	bit  tabflag
		bmi  +
		lda  #$80
		sta  tabflag
		bne  compl_beep

		;; list of all matches, in columns
	+	lda  #$0a
		jsr  putc
		lda  #0
		sta  column
		jsr  open_dir
		bcs  compl_list_end
compl_list:
		jsr  next_match
		bcs  compl_list_end
		ldy  #$ff				; enough space left in this line ?
	-	iny
		lda  dir_struct+12,y
		bne  -
		tya
		clc
		adc  column
		cmp  termwx
		bcc  +
		lda  #$0a
		jsr  putc
		lda  #0
		sta  column
	+	ldy  #0
	-	lda  dir_struct+12,y
		beq  +
		jsr  putc
		inc  column
		iny
		bne  -
	+	;; fill up with spaces
	-	lda  column
		cmp  termwx
		bcs  compl_list
		lda  #" "
		jsr  putc
		inc  column
		lda  column
	-	sec
		sbc  #20
		beq  compl_list
		bcs  -
		bcc  --

compl_list_end:
		lda  column
		beq  +
		lda  #$0a
		jsr  putc
	+	jmp  redraw

		;; get next directory entry, that begins with the word at the cursor
		;; > c=1: no more (directory is closed)
next_match:
		jsr  read_dir
		bcs  ++++
		ldx  wstart
		ldy  #0
		cpx  curpos
		bne  +
		lda  dir_struct+12		; (don't show hidden files)
		cmp  #"."
		beq  next_match
	+ -	cpx  curpos
		beq  +
		lda  dir_struct+12,y
		cmp  cmdbuf,x
		bne  next_match
		inx
		iny
		bne  -
	+ -	lda  dir_struct+12,y	; can't be used without quotes
		beq  +
		cmp  #" "
		beq  next_match
		iny
		bne  -
	+	lda  dir_struct+12+MAX_FILENAME-1
		bne  next_match			; name is too long for LNG
		clc
	+	rts

		;; directory functions

		bit  dir_struct
dir_struct_ref equ *-2
open_dir:
		lda  #0
		sta  empty_name
		bit  empty_name
empty_name_ref equ *-2
		lda  empty_name_ref
		ldy  empty_name_ref+1
		jsr  fopendir
		stx  fd_dir
		rts

		;; > c=1: no more entries (or error), directory is closed
read_dir:
		ldy  #MAX_FILENAME-1	; (see next_match)
		lda  #0
		sta  dir_struct+12,y
		lda  dir_struct_ref
		ldy  dir_struct_ref+1
		ldx  fd_dir
		sec
		jsr  freaddir
		bcc  +
		pha
		ldx  fd_dir
		jsr  fclose
		pla
		sec
	+	rts

		;; expand pattern, that starts at (userzp),argstart (terminated with
		;; 0). It's replaced by all names that match.
		;; > Y=position after the last name (and its 0)
		;; > c=1: error, A=number of message

expand:
		ldy  argstart
		ldx  #0
exp_copy:
		lda  (userzp),y
		sta  pattern,x
		beq  exp_start
		cmp  #"/"
		beq  exp_path
		iny
		inx
		cpx  #32
		bne  exp_copy
		beq  exp_nomatch

exp_path:						; only the current directory can be read, so
		lda  (userzp),y			; don't change it
		beq  +
		iny
		bne  exp_path
	+	iny
		clc
		rts

exp_start:
		lda  #0
		sta  matches
		bit  pattern
pattern_ref equ *-2
		lda  pattern_ref
		sta  pat
		lda  pattern_ref+1
		sta  pat+1
		jsr  open_dir
		bcs  exp_nodir

exp_next:
		jsr  read_dir
		bcs  exp_end
		lda  dir_struct+12
		cmp  #"."
		bne  +
		cmp  pattern			; hidden files only, if "." is given
		bne  exp_next
		lda  dir_struct+13		; never "." and ".."
		beq  exp_next
		cmp  #"."
		bne  +
		lda  dir_struct+14
		beq  exp_next
	+	jsr  checkfilename
		bcc  exp_next

		lda  #1
		sta  matches
		ldy  argstart
		ldx  #0
	-	lda  dir_struct+12,x
		sta  (userzp),y
		iny
		cpy  #253
		bcs  exp_toomany
		inx
		cmp  #0
		bne  -
		sty  argstart
		beq  exp_next

exp_end:
		cmp  #lerr_eof
		bne  exp_nodir
		lda  matches
		beq  exp_nomatch
		ldy  argstart
		clc
		rts

exp_toomany:
		ldx  fd_dir
		jsr  fclose
		lda  #1
		SKIP_WORD
exp_nodir:
		lda  #3					; (not 2, together with SKIP_WORD this
								; would look like a kernel call)
		SKIP_WORD
exp_nomatch:
		lda  #0
		sec
		rts

		;; does the name match pattern ? c=1: yes
		;; (backtracking: if there's a mismatch after a "*", then try again
		;; with the next character)
checkfilename:
		ldy  #0
		ldx  #0
		lda  #$ff
		sta  star
	-	lda  (pat),y
		cmp  #"*"
		beq  cf_star
		cmp  #0
		beq  cf_end
		cmp  dir_struct+12,x
		beq  +
		cmp  #"?"
		bne  cf_back
		lda  dir_struct+12,x
		beq  cf_no				; end of name
	+	iny
		inx
		bne  -
cf_end:
		lda  dir_struct+12,x
		beq  cf_yes
cf_back:
		lda  star
		cmp  #$ff
		beq  cf_no
		ldx  starname
		lda  dir_struct+12,x
		beq  cf_no
		inc  starname
		inx
		ldy  star
		jmp  -
cf_star:
		iny
		sty  star
		stx  starname
		jmp  -
cf_no:	clc
		rts
cf_yes:	sec
		rts

		;; added functions

print_prompt:	
		
		lda  options
		and  #SHOPT_NOPROMPT
		bne  +

		lda  #"#"
		jsr  putc
		lda  #" "

putc:
        tax
		lda  options
		and  #SHOPT_NOECHO
		bne  +

        txa
		sec						; forced (blocking) putc
		ldx  #stdout
		jsr  fputc
		nop
	+
		rts

 ;; stopanormal:
 ;; 		jmp  sendstop
 ;;
 ;; _sig.userbreak:					; catch break-signal and pass it to
 ;; 		pha						; running processes
 ;; 		bit  stat2
 ;; 		bmi  stopanormal		; if there are (!)
 ;; 		lda  #255				; else just remember
 ;; 		sta  stopflg			; (set stop-flag)
 ;; 		pla
 ;; 		rti
 ;;
 ;; sendstop: txa
 ;;           pha
 ;;           tya
 ;;           pha
 ;;           lda  #0
 ;;          sta  stat2
 ;;
 ;;         - ldx  stat2           ; sent signal 6 to all started processes
 ;;           cpx  stat            ; (6 = userbreak)
 ;;           beq  +
 ;;           lda  cmdbuf+1,x
 ;;           tay
 ;;           lda  cmdbuf,x
 ;;           inx
 ;;           inx
 ;;           stx  stat2
 ;;           jsr  lkf_getipid         ; get PID from IPID
 ;;           bcs  -
 ;;           ldx  #6
 ;; 		;; jsr  send_signal     ; send signal...
 ;;           jmp  -
 ;;
 ;;         + pla
 ;;           tay
 ;;           pla
 ;;           tax
 ;;           lda  #255
 ;;           sta  stat2
 ;;           pla
 ;;           rti
 ;; erroroutmin:
 ;; 		ldx  tmpoutfd
 ;; 		cpx  #stdout
 ;; 		beq  +
 ;; 		jsr  fclose				; close com's stdin channel
 ;; 		cli						; if it is a new opened channel
 ;; 	+	jmp  toerrrout


		RELO_END ; no more code to relocate

kiltext:
		.text  "exec-skiped/error $"
		.byte $00

hextab:
		.text  "0123456789ABCDEF"

d_tab_lo: .byte <1, <10, <100, <1000, <10000
d_tab_hi: .byte >1, >10, >100, >1000, >10000

;; table of internal commands
beftab:
		.text  "exit"
		.byte $00

txt_clear:
		.text 27,"[2J",27,"[1;1H",0
txt_eol:
		.text 27,"[K",0
txt_nomatch:
		.text "no matching file"
		.byte $0a,$00
txt_toomany:
		.text "too many or too long arguments"
		.byte $0a,$00
txt_nodir:
		.text "can't read directory"
		.byte $0a,$00

txt0:	.text  "you have running jobs"
		.byte $0a,$00

txt_welcome:
		.text  "LUnix Shell Version 2.3"
		.byte $0a,$00

usage:
		.text "Usage: sh [-sr] [file]"
		.byte $0a,$00

child_message_txt:
		.text " terminated with error $"
		.byte $00

options:	.buf 1	; flag for options given on commandline
lasterr:	.buf 1
lastPID:	.buf 2	; PID of last started process
cmdlen:		.buf 1   ; number of chars in commandline-buffer
stopflg:	.buf 1   ; userbreak-flag
stat2:		.buf 1
len:		.buf 1
stat:		.buf 1   ; counts activated processes (num*2)
tmpinfd:	.buf 1   ; command's stdout channel
exitflag:	.buf 1   ; exit-flag, set with "you have runnig..." message

childcnt:	.buf 1   ; counts child processes
hlp:		.buf 2   ; hold integer (for decout)
bgrflag:	.buf 1   ; set, if background process

hist_wr:	.buf 1   ; pointer into history-buffer (write)
hist_rd:	.buf 1   ;            ''               (read)

wait_struct:	.buf 7			; 7 bytes
escape_flag:	.buf 1
quote_flag:		.buf 1

termwx:		.buf 1	; width of the terminal
width:		.buf 1	; visible characters of the commandline
curpos:		.buf 1	; position of the cursor in cmdbuf
hoffs:		.buf 1	; first visible character
tabflag:	.buf 1	; bit 7: TAB has been pressed twice
wstart:		.buf 1	; start of the word, that should be completed
matches:	.buf 1
column:		.buf 1
argstart:	.buf 1
globflag:	.buf 1	; bit 7: argument has got "*" or "?"
star:		.buf 1
starname:	.buf 1
fd_dir:		.buf 1
empty_name:	.buf 1
candidate:	.buf MAX_FILENAME+1
pattern:	.buf 33
dir_struct:	.buf DIRSTRUCT_LEN

.newpage

histbuf:  .buf  256
cmdbuf:   .buf  256

end_of_code:
