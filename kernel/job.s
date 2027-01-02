		;; For emacs: -*- MODE: asm; tab-width: 4; -*-

		;; jobs and CTRL+c
		;;
		;; A job is everything that has been started by a single commandline of
		;; an interactive shell: all commands of a pipe, and if it is a script,
		;; also the commands that are started by the script. So a new task
		;; inherits the job from its parent. The number of the job is the IPID+1
		;; of the shell, 0 means: doesn't belong to a job (shells, background).
		;;
		;; The shell tells the kernel which job is in the foreground of its
		;; console. If there is one, then CTRL+c isn't passed to the task that
		;; reads the keyboard. Instead the shell, which is waiting for its child,
		;; terminates all tasks of the job. (The interrupt handler can't do that,
		;; because the current task might have disabled taskswitching)

#include <config.h>
#include <system.h>
#include <kerrors.h>
#include <fs.h>

		.global set_job
		.global break_key
		.global job_inherit
		.global job_exit
		.global job_break
		.global job_check
		.global cons_job
		.global job_brk

		;; number of the console that is stdin of the current task
		;; > c=0: X=number, IRQ is disabled
		;; > c=1: stdin is something else
get_console:
		ldx  #0
		jsr  resolve_fileno		; (sets tstatus_szu, if c=0 or c=1)
		sei
		php
		pha
		ldx  #$ff
		bcs  +
		cpy  #MAJOR_CONSOLE+MAJOR_CONSOLE
		bne  +
		ldy  #fsmb_minor
		lda  (syszp),y
		tax
	+
#ifndef ALWAYS_SZU
		ldy  lk_ipid
		lda  #$ff-tstatus_szu
		and  lk_tstatus,y
		sta  lk_tstatus,y
#endif
		pla
		plp
		sei
		cpx  #8
		rts

		;; function: set_job
		;; for shells: start or stop a foreground job
		;; < A=0: no job. Following children don't belong to a job
		;; < A=1: following children belong to a new foreground job
		;; Does nothing if stdin isn't a console, or if the shell itself is a
		;; part of a job (script)

set_job:
		pha
		jsr  get_console
		pla
		bcs  sj_ret
		ldy  lk_ipid
		cmp  #0
		beq  +
		tya
		clc
		adc  #1
	+	pha
		lda  task_job,y
		beq  +
		lda  task_raw,y			; (interactive shell in a job)
		bne  +
		pla
		jmp  sj_ret
	+	pla
		sta  cons_job,x
		sta  child_job,y
		lda  #0
		sta  job_brk,y			; (forget old CTRL+c)
sj_ret:
		cli
		clc
		rts

		;; function: break_key
		;; for programs that want to read CTRL+c as a normal key (code 3)
		;; Nothing else can stop the job with CTRL+c until the program ends

break_key:
		jsr  get_console
		bcs  sj_ret
		ldy  lk_ipid
		lda  task_job,y
		beq  sj_ret
		cmp  cons_job,x
		bne  sj_ret
		lda  #0
		sta  cons_job,x
		sta  child_job,y
		inx
		txa
		sta  task_raw,y			; (console+1)
		bne  sj_ret

		;; new task X inherits the job of the current one (IRQ is disabled)
job_inherit:
		lda  #0
		sta  task_raw,x
		sta  job_brk,x
		sta  kill_pend,x
		sta  task_busy,x
		ldy  lk_ipid
		bmi  +					; (first task)
		lda  child_job,y
	+	sta  task_job,x
		sta  child_job,x
		rts

		;; current task terminates
job_exit:
		sei
		ldy  lk_ipid
		iny
		tya
		ldx  #31				; was it a shell with a job ?
	-	cmp  task_job,x
		bne  +
		lda  #0
		sta  task_job,x
		sta  child_job,x
		tya
	+	dex
		bpl  -
		ldx  #7
	-	cmp  cons_job,x
		bne  +
		lda  #0
		sta  cons_job,x
		tya
	+	dex
		bpl  -
		dey
		ldx  task_raw,y
		beq  +
		lda  task_job,y			; CTRL+c works again
		sta  cons_job-1,x
	+	cli
		rts

		;; CTRL+c has been pressed (called by the interrupt handler)
		;; < X=number of job
job_break:
		lda  #$80
		sta  job_brk-1,x
		lda  #waitc_wait		; wake up the shell
		ldx  #0
		jmp  mun_block

		;; terminate the job of the current task, if CTRL+c has been pressed
		;; (IRQ is disabled, X and Y don't change)
job_check:
		txa
		pha
		tya
		pha
		ldx  lk_ipid
		lda  job_brk,x
		beq  jc_ret
		lda  #0
		sta  job_brk,x
jc_again:						; (until there are no new tasks)
		ldx  #31
		lda  #0
jc_loop:
		pha
		lda  lk_tstatus,x
		beq  jc_next
		ldy  lk_ipid
		iny
		tya
		cmp  task_job,x
		bne  jc_next
		lda  kill_pend,x		; (is dying already)
		bne  jc_next
		txa
		pha
		lda  #lerr_break
		jsr  _kill_code			; (does "cli")
		sei
		pla
		tax
		pla
		lda  #1
		pha
jc_next:
		pla
		dex
		bpl  jc_loop
		cmp  #0
		bne  jc_again
jc_ret:	pla
		tay
		pla
		tax
		rts

task_job:	.buf 32				; job of a task or 0
child_job:	.buf 32				; job for its children
task_raw:	.buf 32				; console+1, if the task has called break_key
job_brk:	.buf 32				; $80: job must be terminated
cons_job:	.buf 8				; foreground job of a console or 0
