#ifndef _CONSOLE_H
#define _CONSOLE_H

#include <config.h>
#include <system.h>
#include MACHINE_H
#include <zp.h>
		

;// defines for VERA console (Commander X16)
#  define size_x	80
#  define size_y	60
#  define MAX_CONSOLES		6
#  define color_normal	$61	; white on blue (high nibble is background)

#endif
