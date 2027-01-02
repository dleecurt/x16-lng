		;; For emacs: -*- MODE: asm; tab-width: 4; -*-

		;; banked memory of the Commander X16
		;;
		;; The RAM banks (8K each) are visible at $a000-$bfff, the "window".
		;; Every task may have a bank of its own, where its program and its
		;; memory is. The number of the bank is part of the context of a
		;; task, so it is always selected, while the task or the kernel on
		;; behalf of the task is running.
		;;
		;; The entries $a0-$bf of lk_memnxt and lk_memown and the bytes 20-23
		;; of lk_memmap belong to the window of the task "win_task". They are
		;; exchanged when a task allocates or frees memory (win_sync), not
		;; with every taskswitch.
		;;
		;; Memory that is used by several tasks (SMBs, superpages, modules...)
		;; must not be in a window, mpalloc and spalloc don't use it in
		;; "no I/O" mode.
		;;
		;; bank 0: KERNAL
		;; bank 1: tables of LNG, window of tasks without a bank
		;; others: see bank_own

#include <config.h>
#include <system.h>
#include <kerrors.h>
#include MACHINE_H

		.global bank_init
		.global bank_alloc
		.global _bank_alloc
		.global bank_free
		.global _bank_free
		.global bank_exit
		.global bank_copy
		.global win_sync
		.global win_new
		.global task_bank

		;; tables in bank 1

		bank_own equ BANK_TABLE	; owner of bank (256 bytes)
		win_nxt  equ $a100		; lk_memnxt+$a0, 32 bytes for each task
		win_own  equ $a500		; lk_memown+$a0
		win_map  equ $a900		; lk_memmap+20, 4 bytes for each task

		;; function: bank_init
		;; called once by the boot code
		;; < A=number of RAM banks (0=256)

bank_init:
		sta  win_cnt
		lda  #MEMCONF_SYS
		sta  0
		ldx  #0
	-	lda  #memown_none
		sta  bank_own,x
		inx
		bne  -
		ldx  win_cnt
		beq  bi_all
	-	lda  #memown_nobank
		sta  bank_own,x
		inx
		bne  -
bi_all:
		lda  #memown_sys
		sta  bank_own+0
		sta  bank_own+1
		lda  #$ff
		sta  win_task
		rts

		;; function: bank_alloc
		;; allocate a RAM bank, it's released when the task terminates
		;; > c=0: X=number of bank
		;; > c=1: A=error

bank_alloc:
		jsr  _bank_alloc
		bcs  ba_err
		rts
ba_err:	jmp  catcherr

		;; (Y unchanged, I-flag is restored)
_bank_alloc:
		php
		sei
		lda  0
		pha
		lda  #MEMCONF_SYS
		sta  0
		ldx  #2
	-	lda  bank_own,x
		cmp  #memown_none
		beq  ba_found
		inx
		bne  -
		pla
		sta  0
		plp
		lda  #lerr_outofmem
		sec
		rts

ba_found:
		lda  lk_ipid
		sta  bank_own,x
		pla
		sta  0
		plp
		clc
		rts

		;; function: bank_free
		;; < X=number of bank

bank_free:
		ldy  lk_ipid
		txa
		cmp  task_bank,y		; (not the one, the program is running in)
		beq  bf_err
		php
		sei
		lda  0
		pha
		lda  #MEMCONF_SYS
		sta  0
		tya
		cmp  bank_own,x
		bne  bf_err
		beq  bf_free
bf_err:
		lda  #lerr_segfault
		jmp  suicerrout

_bank_free:
		php
		sei
		lda  0
		pha
		lda  #MEMCONF_SYS
		sta  0
bf_free:
		lda  #memown_none
		sta  bank_own,x
		pla
		sta  0
		plp
		rts

		;; release all banks of the current task (it's going to die)
bank_exit:
		php
		sei
		lda  0
		pha
		lda  #MEMCONF_SYS
		sta  0
		ldx  #2
	-	lda  bank_own,x
		cmp  lk_ipid
		bne  +
		lda  #memown_none
		sta  bank_own,x
	+	inx
		bne  -
		pla
		sta  0
		lda  lk_ipid
		cmp  win_task
		bne  +
		lda  #$ff				; don't save its tables any more
		sta  win_task
	+	plp
		rts

		;; function: bank_copy
		;; copy up to 256 bytes from one bank to another one
		;; < X=address of parameters (in the zeropage of the task)
		;;     +0/1 source address, +2 bank
		;;     +3/4 destination address, +5 bank
		;;     +6 number of bytes, 0=256
		;;   bank 0 is the one of the task itself
		;; < c=0: first byte is copied first, c=1: last byte first
		;; (X unchanged)
		;; changes: tmpzp(0,1,2,3,4,5,6)

bank_copy:
		php
		sei
		lda  0
		pha
		lda  0,x
		sta  tmpzp
		lda  1,x
		sta  tmpzp+1
		lda  3,x
		sta  tmpzp+2
		lda  4,x
		sta  tmpzp+3
		lda  2,x
		bne  +
		lda  0
	+	sta  tmpzp+4
		lda  5,x
		bne  +
		lda  0
	+	sta  tmpzp+5
		lda  6,x
		sta  tmpzp+6

		lda  tmpzp+4
		cmp  tmpzp+5
		beq  bc_same
		pla
		tay						; (own bank)
		pla
		pha						; flags
		lsr  a
		tya
		pha
		txa
		pha
		bcs  bc_down

		ldy  #0
	-	lda  tmpzp+4
		sta  0
		lda  (tmpzp),y
		ldx  tmpzp+5
		stx  0
		sta  (tmpzp+2),y
		iny
		cpy  tmpzp+6
		bne  -
		beq  bc_end2

bc_down:
		ldy  tmpzp+6
	-	dey
		lda  tmpzp+4
		sta  0
		lda  (tmpzp),y
		ldx  tmpzp+5
		stx  0
		sta  (tmpzp+2),y
		cpy  #0
		bne  -
bc_end2:
		pla
		tax
		pla
		sta  0
		plp
		clc
		rts

		;; source and destination in the same bank
bc_same:
		sta  0
		pla
		tay
		pla
		pha
		lsr  a
		tya
		pha
		bcs  bc_sdown

		ldy  #0
	-	lda  (tmpzp),y
		sta  (tmpzp+2),y
		iny
		cpy  tmpzp+6
		bne  -
		beq  bc_end

bc_sdown:
		ldy  tmpzp+6
		dey
		beq  bc_last
	-	lda  (tmpzp),y
		sta  (tmpzp+2),y
		dey
		bne  -
bc_last:
		lda  (tmpzp),y
		sta  (tmpzp+2),y
bc_end:
		pla
		sta  0
		plp
		clc
		rts

		;; Get the memory tables of the current task's window.
		;; They are valid as long as taskswitching is locked.
		;; (A,X,Y unchanged)

win_sync:
		pha
		lda  lk_ipid
		bmi  ws_ret				; (there's no task yet)
		cmp  win_task
		bne  ws_change
ws_ret:	pla
		rts

ws_change:
		txa
		pha
		tya
		pha
		jsr  win_save
		lda  0
		pha
		lda  #MEMCONF_SYS
		sta  0
		lda  lk_ipid
		sta  win_task
		jsr  win_adr
		ldy  #31
ws_loop:
ld_nxt:	lda  win_nxt,y
		sta  lk_memnxt+$a0,y
ld_own:	lda  win_own,y
		sta  lk_memown+$a0,y
		dey
		bpl  ws_loop
		ldy  #3
	-
ld_map:	lda  win_map,y
		sta  lk_memmap+20,y
		dey
		bpl  -
		pla
		sta  0
		pla
		tay
		pla
		tax
		pla
		rts

		;; save tables of win_task
win_save:
		lda  win_task
		bmi  wsv_ret
		jsr  win_adr
		lda  0
		pha
		lda  #MEMCONF_SYS
		sta  0
		ldy  #31
wsv_loop:
		lda  lk_memnxt+$a0,y
sv_nxt:	sta  win_nxt,y
		lda  lk_memown+$a0,y
sv_own:	sta  win_own,y
		dey
		bpl  wsv_loop
		ldy  #3
	-	lda  lk_memmap+20,y
sv_map:	sta  win_map,y
		dey
		bpl  -
		pla
		sta  0
wsv_ret:
		rts

		;; set addresses of the tables, A=IPID
win_adr:
		tax
		lsr  a
		lsr  a
		lsr  a
		clc
		adc  #>win_nxt			; (carry stays clear)
		sta  sv_nxt+2
		sta  ld_nxt+2
		adc  #4
		sta  sv_own+2
		sta  ld_own+2
		txa
		asl  a
		asl  a
		sta  sv_map+1
		sta  ld_map+1
		asl  a
		asl  a
		asl  a
		sta  sv_nxt+1
		sta  ld_nxt+1
		sta  sv_own+1
		sta  ld_own+1
		rts

		;; prepare the window of a new task (IRQ must be disabled)
		;; < X=IPID, Y=bank or 0, A=number of pages used by the program

win_new:
		sta  win_cnt
		txa
		pha
		tya
		pha
		jsr  win_save
		pla
		tay
		pla
		tax
		stx  win_task
		tya
		beq  wn_none
		sta  task_bank,x

		lda  0
		pha
		lda  #MEMCONF_SYS
		sta  0
		txa
		sta  bank_own,y			; bank belongs to the new task now
		pla
		sta  0

		ldy  #0
wn_loop:
		cpy  win_cnt			; c=1: free page
		rol  win_bits
		cpy  win_cnt
		lda  #memown_none
		ldx  #0
		bcs  wn_set
		tya
		adc  #$a1				; (c=0) next page
		tax
		iny
		cpy  win_cnt
		bne  +
		ldx  #0					; it's the last one
	+	dey
		lda  win_task
wn_set:
		sta  lk_memown+$a0,y
		txa
		sta  lk_memnxt+$a0,y
		iny
		tya
		and  #7
		bne  wn_loop
		tya
		lsr  a
		lsr  a
		lsr  a
		tax
		lda  win_bits
		sta  lk_memmap+19,x
		cpy  #32
		bne  wn_loop
		rts

wn_none:						; no window
		lda  #MEMCONF_SYS
		sta  task_bank,x
		ldy  #31
	-	lda  #memown_sys
		sta  lk_memown+$a0,y
		lda  #0
		sta  lk_memnxt+$a0,y
		dey
		bpl  -
		ldy  #3
	-	sta  lk_memmap+20,y
		dey
		bpl  -
		rts

win_task:	.byte $ff			; IPID or $ff
win_cnt:	.byte 0
win_bits:	.byte 0
task_bank:	.buf 32				; bank of every task
