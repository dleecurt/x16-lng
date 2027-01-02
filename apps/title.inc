		;; for emacs: -*- MODE: asm; tab-width: 4; -*-

		;; print name of current file (head and tail)
title:
		lda  titles				; empty line between the files
		beq  title1
		lda  #$0a
		jsr  ln_putc
title1:
		inc  titles
		jsr  title_mark
		lda  #" "
		jsr  ln_putc
		ldx  args
title2:
		stx  lp
		lda  args+1
		sta  lp+1
		ldy  #0
		lda  (lp),y
		beq  title3
		jsr  ln_putc
		inx
		bne  title2
title3:
		lda  #" "
		jsr  ln_putc
		lda  #"<"
		jsr  title_mark2
		lda  #$0a
		jmp  ln_putc
title_mark:
		lda  #"="
		jsr  ln_putc
		jsr  ln_putc
		lda  #">"
		jmp  ln_putc
title_mark2:
		jsr  ln_putc
		lda  #"="
		jsr  ln_putc
		jmp  ln_putc
