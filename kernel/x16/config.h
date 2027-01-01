;// main configuration file

#ifndef _CONFIG_H
#define _CONFIG_H

# define X16
# define MACHINE_H <x16.h>
# define MACHINE(file) "x16/file"

;// Kernel error messages
;// ---------------------
;//   The functions "lkf_printerror" and "lkf_suicerrout" print a short
;//   message via printk. Normally just the error code is reported.
;//   If you want to have textual error messages add the following to
;//   the compile-flags (costs 444 bytes)

#define VERBOSE_ERROR


;// .o65 file format support
;// ------------------------
;// .o65 is a relocatable file format different than LNG native one.
;// Enable this if you want to execute applications built using cc65.
;// (costs ~900 bytes)

#define HAVE_O65


;// Init shell script support
;// -------------------------
;// this forces kernel to load sh and execute lunixrc script upon boot
;// instead of executing built-in microshell

#define HAVE_INITSCRIPT


;// Search path for commands
;// ------------------------
;// If a program isn't found in the current directory, forkto tries again
;// with the value of the environment variable PATH in front of the name
;// (a single directory, not a list). This is the default, the root directory
;// of the disc in the syntax of CMDR-DOS.

#define HAVE_PATH "/disk8///:"


;// Misc stuff
;// ----------
;// always_szu may save some memory (around 265 bytes), but usually
;// slows taskswitching down

;#define ALWAYS_SZU


;//---------------------------------------------------------------------------
;// end of configurable section

;// 80x60 text console, text is stored in the memory of the video chip
#define VERA_CONSOLE
#define MULTIPLE_CONSOLES

;// disc access with the KERNAL (SD card, HostFS of the emulator)
#define HAVE_KERNAL_IEC

;// the X16 always runs at full speed
#define SPEED_MAX
#define SPEED_1MHZ

#endif
