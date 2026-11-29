;
; gui.s - the Workbench program (stub)
;
	include	"prog.i"
	xdef	GuiMain
	xref	G

	section	code,code
GuiMain:
	moveq	#RC_FAIL,d0
	rts
