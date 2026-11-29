;
; main.s - Vectro's entry: Workbench or Shell, the libraries, the
;          arguments; then the GUI (gui.s) or the Shell command (cli.s)
;

	include	"prog.i"

	xdef	G,OpenVectroLib
	xref	CliMain,GuiMain,FlushOut,PutStr

STACK_SIZE	equ	32768

	section	code,code

Start:
	movem.l	d2-d7/a2-a6,-(sp)
	lea	G,a4
	move.l	4.w,a6
	move.l	a6,g_SysBase(a4)
	suba.l	a1,a1			; from Workbench: its message first
	jsr	_LVOFindTask(a6)
	move.l	d0,a2
	tst.l	pr_CLI(a2)
	bne.s	.cli
	lea	pr_MsgPort(a2),a0
	jsr	_LVOWaitPort(a6)
	lea	pr_MsgPort(a2),a0
	jsr	_LVOGetMsg(a6)
	move.l	d0,g_WBMsg(a4)
.cli:	moveq	#RC_FAIL,d2
	cmp.w	#37,LIB_VERSION(a6)	; (StackSwap, and the DOS we use)
	blo.s	.done
	move.l	#STACK_SIZE,d0		; a stack of our own (directory trees
	moveq	#MEMF_ANY,d1		; recurse)
	jsr	_LVOAllocMem(a6)
	move.l	d0,d3
	beq.s	.done
	lea	g_StackSwap(a4),a0
	move.l	d3,(a0)			; stk_Lower
	add.l	#STACK_SIZE,d0
	move.l	d0,4(a0)		; stk_Upper
	move.l	d0,8(a0)		; stk_Pointer
	jsr	_LVOStackSwap(a6)
	bsr.s	Main
	move.l	d0,d2
	lea	g_StackSwap(a4),a0
	EXEC	StackSwap
	move.l	d3,a1
	move.l	#STACK_SIZE,d0
	jsr	_LVOFreeMem(a6)
.done:	tst.l	g_WBMsg(a4)
	beq.s	.exit
	EXEC	Forbid
	move.l	g_WBMsg(a4),a1
	jsr	_LVOReplyMsg(a6)
.exit:	move.l	d2,d0
	movem.l	(sp)+,d2-d7/a2-a6
	rts

	dc.b	"$VER: Vectro "
	VERSION_STR
	dc.b	" ("
	VERSION_DATE
	dc.b	")",0
	even

;--------------------------------------------------------------------
; Main - the libraries, then the GUI or the Shell command
; Out: d0 = the return code
;--------------------------------------------------------------------
Main:
	movem.l	d2-d3,-(sp)
	moveq	#RC_FAIL,d2
	lea	DosName(pc),a1
	moveq	#37,d0
	EXEC	OpenLibrary
	move.l	d0,g_DOSBase(a4)
	beq.s	.x
	lea	g_OutBuf(a4),a0
	move.l	a0,g_OutPos(a4)
	tst.l	g_WBMsg(a4)
	bne.s	.gui
	DOS	Output
	move.l	d0,g_StdOut(a4)
	DOS	Input
	move.l	d0,g_StdIn(a4)
	lea	Template(pc),a0
	move.l	a0,d1
	lea	g_Args(a4),a0
	move.l	a0,d2
	moveq	#0,d3
	DOS	ReadArgs
	move.l	d0,g_RDArgs(a4)
	bne.s	.args
	DOS	IoErr
	move.l	d0,d1
	lea	ProgName(pc),a0
	move.l	a0,d2
	DOS	PrintFault
	moveq	#RC_ERROR,d2
	bra.s	.close
.args:	tst.l	g_Args+ARG_GUI(a4)
	bne.s	.gui
	jsr	CliMain
	move.l	d0,d2
	bra.s	.free
.gui:	jsr	GuiMain
	move.l	d0,d2
.free:	jsr	FlushOut
	move.l	g_RDArgs(a4),d1
	beq.s	.nofree
	DOS	FreeArgs
.nofree:
	move.l	g_VxBase(a4),d0
	beq.s	.close
	move.l	d0,a1
	EXEC	CloseLibrary
.close:	move.l	g_DOSBase(a4),a1
	EXEC	CloseLibrary
.x:	move.l	d2,d0
	movem.l	(sp)+,d2-d3
	rts

;--------------------------------------------------------------------
; OpenVectroLib - vectro.library: from LIBS:, else from the program's
; drawer (Libs/ in it, as the archive has it)
; Out: d0 = its base or 0 (g_VxBase)
;--------------------------------------------------------------------
OpenVectroLib:
	move.l	a2,-(sp)
	lea	LibNames(pc),a2
.l:	tst.b	(a2)
	beq.s	.no
	move.l	a2,a1
	moveq	#VECTRO_VERSION,d0
	EXEC	OpenLibrary
	move.l	d0,g_VxBase(a4)
	bne.s	.x
.n:	tst.b	(a2)+
	bne.s	.n
	bra.s	.l
.no:	moveq	#0,d0
.x:	move.l	(sp)+,a2
	tst.l	d0
	rts

LibNames:	VECTRONAME
		dc.b	"PROGDIR:Libs/vectro.library",0
		dc.b	"PROGDIR:vectro.library",0
		dc.b	0
DosName:	dc.b	"dos.library",0
ProgName:	dc.b	"Vectro",0
Template:	dc.b	"URL,FILES/M,TO/K,PUT/S,LS=LIST/S,ALL/S,RESUME/S,ASCII/S,"
		dc.b	"ACTIVE/S,QUIET/S,VERBOSE/S,USER/K,PASSWORD/K,CMD/K,GUI/S,LOG/K",0
	even

	section	bss,bss
G:	ds.b	g_SIZEOF
