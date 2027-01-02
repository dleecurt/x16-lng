		;; for emacs: -*- MODE: asm; tab-width: 4; -*-

		;; get absolute path of a file without "." and ".."
		;; (included by sh, cp and mv. These have to provide
		;;    pth        2 bytes of zeropage
		;;    path       .buf PATHLEN
		;;    txt_pwd    .text "PWD",0)

		;; < A/Y=name
		;; > path, X=length, c=1: too long

abs_path:
		sta  pth
		sty  pth+1
		ldx  #0
		ldy  #0
		lda  (pth),y
		cmp  #"/"
		beq  ap_add

		lda  pth				; relative path, start with PWD
		pha
		lda  pth+1
		pha
		bit  txt_pwd
ap_pwd equ *-2
		lda  ap_pwd
		ldy  ap_pwd+1
		jsr  lkf_getenv
		ldx  #0
		cmp  #0
		beq  +
		sta  pth
		sty  pth+1
		jsr  ap_add
	+	pla
		sta  pth+1
		pla
		sta  pth

ap_add:	ldy  #0
ap_next:
		lda  (pth),y
		beq  ap_end
		iny
		cmp  #"/"
		beq  ap_next
		cmp  #"."
		bne  ap_comp
		lda  (pth),y
		beq  ap_next			; "."
		cmp  #"/"
		beq  ap_next
		cmp  #"."
		bne  ap_comp
		iny
		lda  (pth),y
		beq  ap_up				; ".."
		cmp  #"/"
		beq  ap_up
		dey
ap_comp:
		dey						; (first character)
		lda  #"/"
	-	sta  path,x
		inx
		cpx  #PATHLEN-1
		bcs  ap_long
		lda  (pth),y
		beq  ap_end
		iny
		cmp  #"/"
		bne  -
		beq  ap_next

ap_up:	txa
		beq  ap_next
		dex
		lda  path,x
		cmp  #"/"
		bne  ap_up
		beq  ap_next

ap_end:	txa
		bne  +
		lda  #"/"
		sta  path,x
		inx
	+	lda  #0
		sta  path,x
		clc
ap_long:
		rts
