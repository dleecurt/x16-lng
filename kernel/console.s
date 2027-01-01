		;; for emacs: -*- MODE: asm; tab-width: 4; -*-
		;; simple console driver

#include <config.h>
#include MACHINE_H

#define BEEP_FREQ $3000		; beep frequency

.global	console_toggle

		;; function: beep
		;; no parameters
		;; do beep (the same as in C128 rom)
		;; changes: A
.global beep

#ifdef HAVE_VERA
# include "opt/vera_beep.s"
#else
beep:
		rts
#endif

		;; function: printk
		;; < A=char
		;; print (kernel) messages to console directly all registers
		;; (A, X and Y) are unchanged !!
		;; calls: cons_out
.global printk

printk:
		pha
		sta  dirty
		txa
		pha
		tya
		pha
dirty equ *+1
		lda  #0					; (self modifying code)
		ldx  #0		
		jsr  cons_out
		pla
		tay
		pla
		tax
		pla
		rts

		;; function: cons_out
		;; < A=char, X=number of console
		;; print character to console
		;; calls: locktsw
		;; calls: untocktsw
		;; changes:	tmpzp(0,1)
.global cons_out

		;; default is to use VIC for console output



# include "opt/vera_console.s"
