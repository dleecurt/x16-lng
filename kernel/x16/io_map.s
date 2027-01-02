		;; memory map
		;; tells mpalloc and spalloc which pages are not available in
		;; "no I/O" mode
		;; (no RAM is hidden below the I/O area of the X16, here it means: not
		;; in the window for RAM banks, which is different for every task)

io_map:	.byte $ff,$ff,$ff,$ff	; $0000-$1fff
		.byte $ff,$ff,$ff,$ff	; $2000-$3fff
		.byte $ff,$ff,$ff,$ff	; $4000-$5fff
		.byte $ff,$ff,$ff,$ff	; $6000-$7fff
		.byte $ff,$ff,$ff,$fe	; $8000-$9fff ($9f00-$9fff is I/O)
		.byte $00,$00,$00,$00	; $a000-$bfff (RAM bank)
		.byte $00,$00,$00,$00	; $c000-$dfff (ROM)
		.byte $00,$00,$00,$00	; $e000-$ffff (ROM)
