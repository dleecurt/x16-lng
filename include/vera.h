;// VERA (Versatile Embedded Retro Adapter), Commander X16 video chip

#ifndef _VERA_H
#define _VERA_H

#define VERA_ADDR_L	$9f20	; VRAM address of the selected data port
#define VERA_ADDR_M	$9f21
#define VERA_ADDR_H	$9f22	; bit 0=address bit 16, bits 4-7=increment
#define VERA_DATA0	$9f23	; data port 0
#define VERA_DATA1	$9f24	; data port 1
#define VERA_CTRL	$9f25	; bit 0 selects the port that VERA_ADDR_* set
#define VERA_IEN	$9f26	; interrupt enable
#define VERA_ISR	$9f27	; interrupt status (write 1 to acknowledge)
#define VERA_SCANLINE	$9f28	; (read) current scanline, low byte
#define VERA_DC_VIDEO	$9f29	; (if DCSEL=0)
#define VERA_L1_CONFIG	$9f34
#define VERA_L1_MAPBASE	$9f35	; bits 9-16 of the address of the text map
#define VERA_L1_TILEBASE $9f36
#define VERA_L1_HSCRL_L	$9f37
#define VERA_L1_HSCRL_H	$9f38
#define VERA_L1_VSCRL_L	$9f39
#define VERA_L1_VSCRL_H	$9f3a

#endif
