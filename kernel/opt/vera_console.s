		;; For emacs: -*- MODE: asm; tab-width: 4; -*-

		;; console driver for VERA, the video chip of the Commander X16
		;; 80x60 characters, 6 virtual consoles
		;; structure and escape codes are the same as in vdc_console.s

		;; Every console has its own text map of 128x64 cells in video RAM,
		;; console n starts at n*$4000. A cell is a character followed by
		;; its color, so a line is exactly 256 bytes long:
		;;   address = n*$4000 + line*$100 + column*2
		;;
		;; The 64 lines are used as a ring. Scrolling the whole screen only
		;; increments "scrl_top" (the line of the map that is displayed at
		;; the top of the screen), nothing is copied.

		;; console_toggle is called by the IRQ handler, it must not touch
		;; the VERA_ADDR/VERA_CTRL registers!

#include <console.h>

	;; additional globals that are needed
	;; by the initialisation code
	;; vera_console_init.s

	.global cons_home
	.global cons_clear
	.global cons_select
	.global cons_showcsr

		;; layout of the status of a console, see end of file
		STATE_TOP  equ 6		; offset of scrl_top
		STATE_SIZE equ 12

	;; switch to next virtual console
	;; A: $00 - next console, $01-$7f - set number, >$80 - previous console

console_toggle:
		beq  do_next
		bpl  do_set

do_prev:
		ldx  cons_visible
		dex						; (previous of 0 is $ff -> ignored)
		jmp  +
do_next:
		ldx  cons_visible
		inx
		jmp  +
do_set:
		tax
		dex
	+	cpx  lk_consmax
		bcs  +
		php
		sei
		stx  cons_visible
		jsr  show_console
		plp
	+	rts

		;; make VERA display the current console (IRQ must be disabled)
show_console:
		lda  cons_visible
		asl  a					; map base register holds address/512
		asl  a
		asl  a
		asl  a
		tax						; (= offset to saved status)
		asl  a
		sta  VERA_L1_MAPBASE
		lda  cons_state+STATE_TOP,x
		ldx  cons_visible
		cpx  current_output		; is the status swapped in ?
		bne  +
		lda  scrl_top
	+	pha						; vertical scroll = line*8
		asl  a
		asl  a
		asl  a
		sta  VERA_L1_VSCRL_L
		pla
		lsr  a
		lsr  a
		lsr  a
		lsr  a
		lsr  a
		sta  VERA_L1_VSCRL_H
		rts

		;; swap in status of console X
cons_select:
		php
		sei						; (show_console is called by IRQ)
		txa
		pha
		lda  current_output
		cmp  #MAX_CONSOLES		; (nothing to save after startup)
		bcs  +
		jsr  state_offset
	-	lda  csrx,y
		sta  cons_state,x
		inx
		iny
		cpy  #STATE_SIZE
		bne  -

	+	pla
		sta  current_output
		jsr  state_offset
	-	lda  cons_state,x
		sta  csrx,y
		inx
		iny
		cpy  #STATE_SIZE
		bne  -

		lda  current_output		; calculate VRAM address
		lsr  a
		lsr  a
		sta  sbaseh				; address bit 16
		lda  current_output
		lsr  a
		ror  a
		ror  a
		and  #%11000000
		sta  sbase				; address bit 15,14
		plp
		rts

state_offset:
		asl  a
		asl  a
		asl  a
		asl  a
		tax
		ldy  #0
		rts

		;; set address of data port 0 to cell X/Y (column/line)
		;; with auto increment 1
		;; changes: A
set_addr:
		tya
		clc
		adc  scrl_top
		and  #%00111111
		ora  sbase
		sta  VERA_ADDR_M
		txa
		asl  a
		sta  VERA_ADDR_L
		lda  sbaseh
		ora  #$10
		sta  VERA_ADDR_H
		rts

		;; clear line Y from column X to the end
		;; changes: A,X
clear_line:
		jsr  set_addr
	-	lda  #32
		sta  VERA_DATA0
		lda  rvs_flag
		sta  VERA_DATA0
		inx
		cpx  #size_x
		bne  -
		rts

cons_clear:
		ldy  #size_y-1
	-	ldx  #0
		jsr  clear_line
		dey
		bpl  -
		rts

cons_home:
		ldx  #0
		ldy  #0

cons_setpos:
		cpx  #size_x
		bcs  +
		cpy  #size_y
		bcs  +					; ignore invalid settings
		stx  csrx
		sty  csry
	+	rts

cons_csrup:
		lda  csry
		beq  +
		dec  csry
	+	rts

cons_csrdown:
		lda  csry
		cmp  #size_y-1
		beq  +
		inc  csry
	+	rts

cons_csrleft:
		lda  csrx
		beq  +
		dec  csrx
	+	rts

cons_csrright:
		lda  csrx
		cmp  #size_x-1
		beq  +
		inc  csrx
	+	rts

cons_scroll_up:
		lda  scrl_y1
		bne  scroll_region
		lda  scrl_y2
		cmp  #size_y-1
		bne  scroll_region

		;; whole screen, just move the window
		lda  scrl_top
		clc
		adc  #1
		and  #%00111111
		sta  scrl_top
		ldy  #size_y-1
		ldx  #0
		jsr  clear_line			; (not visible yet)
		lda  current_output
		cmp  cons_visible
		bne  +
		php
		sei
		jsr  show_console
		plp
	+	rts

		;; scroll down (reverse), always has to copy
cons_scroll_down:
		ldy  scrl_y2
	-	lda  #1
		sta  VERA_CTRL			; select port 1 (destination)
		ldx  #0
		jsr  set_addr
		lda  #0
		sta  VERA_CTRL			; select port 0 (source)
		dey
		jsr  set_addr
		ldx  #size_x
	-	lda  VERA_DATA0
		sta  VERA_DATA1
		lda  VERA_DATA0
		sta  VERA_DATA1
		dex
		bne  -
		cpy  scrl_y1
		bne  --
		ldx  #0
		jmp  clear_line

		;; only a part of the screen, have to copy
scroll_region:
		ldy  scrl_y1
	-	lda  #1
		sta  VERA_CTRL			; select port 1 (destination)
		ldx  #0
		jsr  set_addr
		lda  #0
		sta  VERA_CTRL			; select port 0 (source)
		iny
		jsr  set_addr
		ldx  #size_x
	-	lda  VERA_DATA0
		sta  VERA_DATA1
		lda  VERA_DATA0
		sta  VERA_DATA1
		dex
		bne  -
		cpy  scrl_y2
		bne  --
		ldx  #0
		jmp  clear_line

		;; the cursor is a cell with swapped colors
cons_showcsr:
		bit  cflag
		bvs  +					; already shown
		bpl  +					; cursor disabled
		jsr  swap_color
		lda  #$c0
		sta  cflag
	+	rts

cons_hidecsr:
		bit  cflag
		bvc  +					; no cursor there
		jsr  swap_color
		lda  #$80
		sta  cflag
	+	rts

swap_color:
		ldx  csrx
		ldy  csry
		jsr  set_addr
		inc  VERA_ADDR_L		; color follows the character
		lda  sbaseh
		sta  VERA_ADDR_H		; no increment
		lda  VERA_DATA0
		jsr  swap_nibbles
		sta  VERA_DATA0
		rts

swap_nibbles:
		asl  a
		adc  #0
		asl  a
		adc  #0
		asl  a
		adc  #0
		asl  a
		adc  #0
	-	rts

		;; print char to console, X=number of console
cons_out:
		cpx  lk_consmax
		bcs  -					; (silently ignore character)
		jsr  locktsw			; (this code isn't reentrant!!)
		sta  cchar

		cpx  current_output		; do we have variables now?
		beq  +
		jsr  cons_select
	+	jsr  cons_hidecsr
		jsr  process_char
		jsr  cons_showcsr
		jmp  unlocktsw

process_char:
		ldx  esc_flag
		beq  +
		jmp  do_escapes

	+	lda  cchar
		cmp  #32
		bcc  special_chars

		;; print normal character
		ldx  csrx
		ldy  csry
		jsr  set_addr
		lda  cchar
		sta  VERA_DATA0
		lda  rvs_flag
		sta  VERA_DATA0
		jmp  cons_csrright

special_chars:
		;; UNIX ascii (default)
		cmp  #10
		beq  _crlf
		cmp  #13
		beq  _cr
		cmp  #27				; escape
		beq  _esc
		cmp  #9
		beq  _tab
		cmp  #8
		beq  _del
		cmp  #7
		bne  +
		jmp  beep
	+	rts

_crlf:
		lda  csry
		cmp  scrl_y2
		bne  +
		jsr  cons_scroll_up
		jmp  _cr
	+	jsr  cons_csrdown
_cr:
		lda  #0
		sta  csrx
		rts

_esc:
		lda  #1
		sta  esc_flag
		rts

_tab:
		lda  csrx				; tab-width=4
		and  #%11111100
		clc
		adc  #4
		tax
		ldy  csry
		jmp  cons_setpos		; (only done, if position is valid)

_del:
		lda  csrx
		beq  +					; skip if already on left border
		dec  csrx
		ldx  csrx
		ldy  csry
		jsr  set_addr
		lda  #32
		sta  VERA_DATA0
	+	rts

do_escapes:
		cpx  #2
		beq  do_esc2			; state2
		lda  cchar

		;; waiting for escape command (character)
		cmp  #91
		bne  +

		;; <ESC>[...
		lda  #2
		sta  esc_flag
		lda  #0
		sta  esc_parcnt
		lda  #$ff
		sta  esc_par
		rts

	+	cmp  #77
		bne  ++

		;; <ESC>M
		lda  csry
		cmp  scrl_y1
		beq  +
		jsr  cons_csrup
		jmp  leave_esc
	+	jsr  cons_scroll_down
		jmp  leave_esc

	+	cmp  #68
		bne  leave_esc

		;; <ESC>D
		lda  csry
		cmp  scrl_y2
		beq  +
		jsr  cons_csrdown
		jmp  leave_esc
	+	jsr  cons_scroll_up

		;; ignore unknown escapes

leave_esc:
		lda  #0
		sta  esc_flag
		rts

		;; digit -> add to current parameter
		;; ";"   -> step to next parameter
		;; else  -> command!
do_esc2:
		lda  cchar
		cmp  #";"				; equal to "9"+2 !
		beq  do_esc_nextpar
		bcs  do_esc_command		; most likely a command
		;; most likely a digit
		and  #15
		sta  cchar
		ldx  esc_parcnt
		lda  esc_par,x
		bpl  +
		lda  #0
		beq  ++					; note, that c=0 !
	+	asl  a
		asl  a
		adc  esc_par,x
		asl  a
	+	adc  cchar
		sta  esc_par,x
		rts						; state doesn't change

do_esc_nextpar:
		ldx  esc_parcnt			; increase par-counter (if possible)
		cpx  #7
		beq  +
		inx
		stx  esc_parcnt
	+	lda  #255				; initialize parameter
		sta  esc_par,x
		rts						; state doesn't change again

do_esc_command:
		jsr  esc_command
		jmp  leave_esc

esc_command:
		cmp  #72
		beq  esc_position
		cmp  #74
		beq  esc_clear
		cmp  #75
		beq  esc_cleareol
		cmp  #114
		beq  esc_scrollregion
		cmp  #109
		beq  esc_attributes
		cmp  #93
		beq  esc_store
		ldx  esc_par			; (only steps of one are supported)
		cpx  #255
		bne  +
		cmp  #$41
		beq  esc_up
		cmp  #$42
		beq  esc_down
		cmp  #$43
		beq  esc_right
		cmp  #$44
		beq  esc_left
	+	rts						; unknown sequence, just ignore

esc_up:		jmp  cons_csrup		; <ESC>[A
esc_down:	jmp  cons_csrdown	; <ESC>[B
esc_right:	jmp  cons_csrright	; <ESC>[C
esc_left:	jmp  cons_csrleft	; <ESC>[D

		;; cursor positioning <ESC>[#y;#xH
esc_position:
		ldy  esc_par
		bpl  +					; parameter defaults to 1
		ldy  #1
	+	dey
		lda  esc_parcnt
		beq  +
		ldx  esc_par+1
		bpl  ++					; parameter defaults to 1
	+	ldx  #1
	+	dex
		jmp  cons_setpos

		;; clear screen <ESC>[2J
esc_clear:
		lda  esc_par
		cmp  #2
		bne  +
		jmp  cons_clear
	+	rts

		;; erase rest of line <ESC>[K
esc_cleareol:
		lda  esc_par
		cmp  #255
		bne  +
		ldx  csrx
		ldy  csry
		jmp  clear_line
	+	rts

		;; change scroll-region <ESC>[#y1;#y2r
esc_scrollregion:
		lda  esc_parcnt
		cmp  #1
		bne  +					; skip (illegal parameter)
		ldx  esc_par
		bmi  +
		beq  +
		cpx  #size_y
		bcs  +
		dex
		ldy  esc_par+1
		bmi  +
		cpy  #size_y+1
		bcs  +
		dey
		sty  cchar
		cpx  cchar
		bcs  +
		stx  scrl_y1			; valid !
		sty  scrl_y2
	+	rts

		;; change attributes <ESC>[#a1;...m
		;;   0 - default colors, 7 - reverse, 27 - not reverse
		;;   30-37, 90-97 - text color,  39 - default text color
		;;   40-47,100-107 - background, 49 - default background
esc_attributes:
		ldy  #$ff
_attr_next:
		iny
		lda  esc_par,y
		bmi  +					; no parameter
		bne  ++
	+	lda  defcolor
		sta  color
		lda  #0
		sta  reverse
		beq  _attr_done

	+	cmp  #7
		bne  +
		lda  #$80
		sta  reverse
		bne  _attr_done
	+	cmp  #27
		bne  +
		lda  #0
		sta  reverse
		beq  _attr_done

	+	cmp  #38				; 256 colors or RGB, not supported
		beq  _attr_end			; (would mistake the rest for commands)
		cmp  #48
		beq  _attr_end

		cmp  #39
		bne  +
		lda  defcolor
		jmp  _attr_fg
	+	cmp  #49
		bne  +
		lda  defcolor
		jmp  _attr_bg

	+	ldx  #3
	-	lda  esc_par,y
		sec
		sbc  _attr_base,x
		cmp  #8
		bcc  +
		dex
		bpl  -
		bmi  _attr_done			; unknown, ignore

	+	cpx  #2					; c=1, if 90-97 or 100-107
		bcc  +
		ora  #8
	+	pha
		txa
		lsr  a					; c=1, if background
		pla
		tax
		lda  _ansi_colors,x
		bcc  _attr_fg
		asl  a
		asl  a
		asl  a
		asl  a

_attr_bg:						; set background to A (bits 4-7)
		eor  color
		and  #$f0
		jmp  +
_attr_fg:						; set text color to A (bits 0-3)
		eor  color
		and  #$0f
	+	eor  color
		sta  color

_attr_done:
		cpy  esc_parcnt
		bne  _attr_next
_attr_end:
		lda  color
		bit  reverse
		bpl  +
		jsr  swap_nibbles
	+	sta  rvs_flag
		rts

_attr_base:	.byte 30,40,90,100

		;; ANSI colors 0-15 -> palette of VERA
		;; (there's just one cyan and one purple)
_ansi_colors:
		.byte 0,2,5,8,6,4,3,15
		.byte 11,10,13,7,14,4,3,1

		;; make current colors the default <ESC>[8]
		;; (same as in the console of Linux)
esc_store:
		lda  esc_par
		cmp  #8
		bne  +
		lda  color
		sta  defcolor
	+	rts

;----------------------------------------------------------------------------
;
; console driver status

;;; ZEROpage: sbase 1
;;; ZEROpage: sbaseh 1
;;; ZEROpage: cchar 1
;;; ZEROpage: current_output 1
;;; ZEROpage: cons_visible 1

;sbase:				; VRAM address of current console (bits 14,15)
;sbaseh:			; VRAM address of current console (bit 16)
;cchar:				; character to print
;current_output:	; number of console that is swapped in
;cons_visible:		; number of console on screen

		;; variables to store, when switching consoles
		;; (STATE_SIZE bytes, don't change the order)

;;; ZEROpage: csrx 1
;;; ZEROpage: csry 1
;;; ZEROpage: cflag 1
;;; ZEROpage: rvs_flag 1
;;; ZEROpage: scrl_y1 1
;;; ZEROpage: scrl_y2 1
;;; ZEROpage: scrl_top 1
;;; ZEROpage: esc_flag 1
;;; ZEROpage: esc_parcnt 1
;;; ZEROpage: color 1
;;; ZEROpage: defcolor 1
;;; ZEROpage: reverse 1

;csrx, csry:		; position of cursor
;cflag:				; cursor flag (bit7=enabled, bit6=drawn)
;rvs_flag:			; current color (after applying reverse)
;scrl_y1, scrl_y2:	; first and last line of scroll region
;scrl_top:			; line of the map at the top of the screen
;esc_flag:			; escape-statemachine-flag
;esc_parcnt:		; number of parameters read
;color:				; colors, bit 0-3=text, 4-7=background
;defcolor:			; same, default colors
;reverse:			; bit 7=reverse

esc_par:	.buf 8				; room for up to 8 parameters

		;; status of the consoles that are not swapped in,
		;; 16 bytes each (also used at startup)
#begindef INITIAL_STATE
		.byte 0,0,$80,color_normal,0,size_y-1,0,0,0
		.byte color_normal,color_normal,0,0,0,0,0
#enddef

cons_state:
		INITIAL_STATE
		INITIAL_STATE
		INITIAL_STATE
		INITIAL_STATE
		INITIAL_STATE
		INITIAL_STATE
