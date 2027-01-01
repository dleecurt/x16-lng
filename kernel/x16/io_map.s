		;; memory map
		;; tells mpalloc and spalloc which pages are not available in
		;; "no I/O" mode
		;; (no RAM is hidden below the I/O area of the X16)

io_map:	.byte $ff,$ff,$ff,$ff	; $0000-$1fff
		.byte $ff,$ff,$ff,$ff	; $2000-$3fff
		.byte $ff,$ff,$ff,$ff	; $4000-$5fff
		.byte $ff,$ff,$ff,$ff	; $6000-$7fff
		.byte $ff,$ff,$ff,$fe	; $8000-$9fff ($9f00-$9fff is I/O)
		.byte $ff,$ff,$ff,$ff	; $a000-$bfff (RAM bank 1)
		.byte $00,$00,$00,$00	; $c000-$dfff (ROM)
		.byte $00,$00,$00,$00	; $e000-$ffff (ROM)
