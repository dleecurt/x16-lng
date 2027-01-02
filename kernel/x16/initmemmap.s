_initmemmap:
		.byte $0f,$ff,$ff,$ff	; $0000-$1fff  (pages 0-3: zp, stack, KERNAL)
		.byte $ff,$ff,$ff,$ff	; $2000-$3fff
		.byte $ff,$ff,$ff,$ff	; $4000-$5fff
		.byte $ff,$ff,$ff,$ff	; $6000-$7fff
		.byte $ff,$ff,$ff,$fe	; $8000-$9fff  (page $9f is I/O)
		.byte $00,$00,$00,$00	; $a000-$bfff  (RAM bank, see bank.s)
		.byte $00,$00,$00,$00	; $c000-$dfff  (ROM)
		.byte $00,$00,$00,$00	; $e000-$ffff  (ROM)

		;; pages 4-7 are allocated for kernel data by bootstrap.s
