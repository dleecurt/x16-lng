#ifndef _X16_H
#define _X16_H

;// Commander X16
;//
;//  $0000        RAM bank visible at $a000-$bfff
;//  $0001        ROM bank visible at $c000-$ffff
;//  $0002-$9eff  fixed RAM
;//  $9f00-$9fff  I/O
;//  $a000-$bfff  banked RAM
;//  $c000-$ffff  banked ROM (bank 0 is the KERNAL)
;//
;// The X16 KERNAL stays resident: it provides the interrupt entry points,
;// the keyboard and (later) disc access.

;// loading/changing/activating memory configurations
;// The "memory configuration" is the number of the RAM bank. Like this the
;// bank is saved and restored together with the context of a task. Bank 0
;// belongs to the KERNAL, bank 1 to LNG (interrupts and tasks without an
;// own bank, see kernel/bank.s).

#define GETMEMCONF   lda 0
#define SETMEMCONF   sta 0
#define MEMCONF_SYS  1
#define MEMCONF_USER 1

;// KERNAL vectors in RAM
#define KERNAL_CINV  $0314	; IRQ
#define KERNAL_CBINV $0316	; BRK
#define KERNAL_NMINV $0318	; NMI

;// KERNAL calls
#define KERNAL_SCREEN_MODE $ff5f
#define KERNAL_CHROUT      $ffd2
#define KERNAL_GETIN       $ffe4
#define KERNAL_MEMTOP      $ff99   ;// (c=1) A=number of RAM banks, 0=256
#define KERNAL_MODIFIERS $fec0   ;// state of shift (1), alt (2), ctrl (4)... keys

;// LNG gives $80-$bf to its tasks, but the KERNAL, its DOS and its audio
;// code keep variables in $80-$a8. So these must be swapped around every
;// call of the KERNAL.
#define KZP          $80
#define KZP_SIZE     $29
#define KZP_KERNAL   $0780	; the KERNAL's version, while LNG is running
#define KZP_TASK     $07c0	; the task's version, while the KERNAL is running

#define HAVE_VIA
#include <via.h>

#define HAVE_VERA
#include <vera.h>

#endif
