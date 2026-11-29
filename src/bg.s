;
; bg.s - transfers in the background: a process with its own
;        connection to the server fetches and sends what the window
;        queues, so the window goes on browsing with its connection
;
; The process runs the same transfer code as the window (xfer.s) on a
; copy of the global block (a4), with its own session (sessions belong
; to the task that made them).  The window's block holds the queue,
; the jobs done and the progress text; the process reaches them through
; g_Main, under Forbid, and signals the window (g_BgMask).  A server
; that allows no second connection gets its jobs back: the window does
; them on its own connection, as before (JR_NOCONN, FgJob in gui.s).
;

	include	"prog.i"
	include	"dos/dostags.i"

	xdef	BgInit,BgQueue,BgStop,BgEnd,BgSigs,BgIdle,BgCount,StrSame

	xref	G,StrCopy,StrLen,StrICmp,FmtNum,DoneText,ProgText,XferStart
	xref	GetFile,PutFile,GetTree,PutTree
	xref	DrawXfer,DrawBar,StopState,Log,FgJob,Again

	section	code,code

	IFNE	j_Next
	FAIL	"the queues walk j_Next at offset 0"
	ENDC

;====================================================================
; The window's side
;====================================================================

;--------------------------------------------------------------------
; BgInit - the signal the process gives the window
; Out: d0 = its mask (0: none, transfers are made by the window)
;--------------------------------------------------------------------
BgInit:
	suba.l	a1,a1
	EXEC	FindTask
	move.l	d0,g_BgTask(a4)
	moveq	#-1,d0
	EXEC	AllocSignal
	moveq	#0,d1
	tst.l	d0
	bmi.s	.x
	bset	d0,d1
.x:	move.l	d1,g_BgMask(a4)
	move.l	d1,d0
	rts

;--------------------------------------------------------------------
; BgQueue - a transfer for the process: the entry a0 in the remote
; directory g_RPath, the local file or drawer g_Local
; In:  d0 = JK_GET or JK_PUT, a0 = the entry (a dir.s record)
; Out: d0 = 1 if queued; 0: the window makes it (no signal, a site
;      that allows one connection, no directory known, no memory)
;--------------------------------------------------------------------
BgQueue:
	movem.l	d2/a2-a3,-(sp)
	move.l	d0,d2
	move.l	a0,a2
	tst.l	g_BgMask(a4)
	beq	.no
	tst.l	g_OneConn(a4)
	bne	.no
	tst.b	g_RPath(a4)
	beq	.no
	move.l	#J_SIZEOF,d0
	move.l	#MEMF_ANY!MEMF_CLEAR,d1
	EXEC	AllocVec
	tst.l	d0
	beq	.no
	move.l	d0,a3
	move.l	d2,j_Kind(a3)
	cmp.b	#VXE_DIR,dr_Type(a2)
	seq	d0
	and.l	#1,d0
	move.l	d0,j_Tree(a3)
	move.l	g_Resume(a4),j_Resume(a3)
	move.l	g_Sess(a4),a0
	move.l	vxs_Flags(a0),d0
	and.l	#VXF_ASCII!VXF_ACTIVE,d0
	move.l	d0,j_VxFlags(a3)
	lea	g_Url(a4),a0
	lea	j_Url(a3),a1
	move.l	#VXU_SIZEOF,d0
	EXEC	CopyMem
	lea	g_RPath(a4),a0
	lea	j_RDir(a3),a1
	jsr	StrCopy
	lea	dr_Name(a2),a0
	lea	j_Name(a3),a1
	jsr	StrCopy
	lea	g_Local(a4),a0
	lea	j_Local(a3),a1
	jsr	StrCopy
	EXEC	Forbid
	lea	g_BgHead(a4),a0		; at the end of the queue
.e:	tst.l	(a0)
	beq.s	.add
	move.l	(a0),a0
	bra.s	.e
.add:	move.l	a3,(a0)
	addq.l	#1,g_BgQueued(a4)
	move.l	g_BgProc(a4),d2
	EXEC	Permit
	lea	LQueued(pc),a0
	lea	j_Name(a3),a1
	jsr	Log
	tst.l	d2
	bne.s	.ok
	bsr	BgStart
	bne.s	.ok
	EXEC	Forbid			; not started: the window makes it
	clr.l	g_BgHead(a4)		; (the queue had only it)
	clr.l	g_BgQueued(a4)
	EXEC	Permit
	move.l	a3,a1
	EXEC	FreeVec
	bra.s	.no
.ok:	jsr	StopState
	moveq	#1,d0
	bra.s	.x
.no:	moveq	#0,d0
.x:	movem.l	(sp)+,d2/a2-a3
	rts

LQueued:	dc.b	"queued",0
	even

;--------------------------------------------------------------------
; BgStart - the process, with a copy of this block
; Out: d0 = 1 if it was started
;--------------------------------------------------------------------
BgStart:
	movem.l	a2,-(sp)
	move.l	#g_SIZEOF,d0
	moveq	#MEMF_ANY,d1
	EXEC	AllocVec
	tst.l	d0
	beq	.x
	move.l	d0,a2
	move.l	a4,a0
	move.l	a2,a1
	move.l	#g_SIZEOF,d0
	EXEC	CopyMem
	move.l	a4,g_Main(a2)
	clr.l	g_Window(a2)		; (it draws nothing, logs nothing)
	clr.l	g_LogFH(a2)
	clr.l	g_Sess(a2)
	clr.l	g_Pattern(a2)
	clr.l	g_Dir(a2)
	clr.b	g_Url+vxu_Host(a2)	; (not connected)
	lea	BgProg(pc),a0
	move.l	a0,g_ProgFn(a2)
	move.l	a2,g_BgNew(a4)
	moveq	#1,d0			; (being started: it may end before
	move.l	d0,g_BgProc(a4)		; CreateNewProc returns)
	clr.l	-(sp)
	pea	BgName(pc)
	pea	NP_Name
	pea	16384.w
	pea	NP_StackSize
	pea	BgEntry(pc)
	pea	NP_Entry
	move.l	sp,d1
	DOS	CreateNewProc
	lea	28(sp),sp
	tst.l	d0
	beq.s	.fail
	move.l	d0,a2
	EXEC	Forbid
	cmp.l	#1,g_BgProc(a4)		; (0 if it has ended already)
	bne.s	.gone
	move.l	a2,g_BgProc(a4)
.gone:	EXEC	Permit
	moveq	#1,d0
	bra.s	.x
.fail:	clr.l	g_BgProc(a4)
	move.l	a2,a1
	EXEC	FreeVec
	moveq	#0,d0
.x:	movem.l	(sp)+,a2
	rts

BgName:	dc.b	"Vecto transfers",0
	even

;--------------------------------------------------------------------
; BgCount - transfers waiting or under way?  Out: d0 = 0 if none
;--------------------------------------------------------------------
BgCount:
	move.l	g_BgProc(a4),d0
	or.l	g_BgHead(a4),d0
	or.l	g_BgFall(a4),d0
	rts

;--------------------------------------------------------------------
; BgStop - the transfers stopped: those waiting dropped, the one under
; way stopped (Ctrl-C to the process)
;--------------------------------------------------------------------
BgStop:
	movem.l	d2/a2,-(sp)
	EXEC	Forbid
	move.l	g_BgHead(a4),a2
	clr.l	g_BgHead(a4)
	clr.l	g_BgQueued(a4)
	move.l	g_BgProc(a4),d2
	EXEC	Permit
	move.l	a2,a0
	bsr	FreeJobs
	move.l	g_BgFall(a4),a0
	clr.l	g_BgFall(a4)
	bsr	FreeJobs
	cmp.l	#1,d2
	bls.s	.x
	move.l	d2,a1
	move.l	#SIGBREAKF_CTRL_C,d0
	EXEC	Signal
.x:	movem.l	(sp)+,d2/a2
	rts

; FreeJobs - a0 = a list of jobs: freed
FreeJobs:
	movem.l	a2,-(sp)
	move.l	a0,a2
.l:	move.l	a2,d0
	beq.s	.x
	move.l	d0,a1
	move.l	j_Next(a2),a2
	EXEC	FreeVec
	bra.s	.l
.x:	movem.l	(sp)+,a2
	rts

;--------------------------------------------------------------------
; BgEnd - before the window closes: the transfers stopped, the process
; waited for, the signal freed
;--------------------------------------------------------------------
BgEnd:
	tst.l	g_BgMask(a4)
	beq.s	.x
	bsr.s	BgStop
.w:	tst.l	g_BgProc(a4)
	beq.s	.gone
	move.l	g_BgMask(a4),d0
	EXEC	Wait
	bsr.s	BgSigs
	bra.s	.w
.gone:	bsr.s	BgSigs			; (what it left)
	move.l	g_BgFall(a4),a0
	clr.l	g_BgFall(a4)
	bsr.s	FreeJobs
	move.l	g_BgMask(a4),d1		; its number
	moveq	#-1,d0
.b:	addq.l	#1,d0
	lsr.l	#1,d1
	bne.s	.b
	EXEC	FreeSignal
	clr.l	g_BgMask(a4)
.x:	rts

;--------------------------------------------------------------------
; BgSigs - the process signalled: its progress shown, the jobs it
; finished taken (the lists to read again: g_DirtyL, g_DirtyR; those
; without a connection to g_BgFall, for BgIdle).  No network work: it
; also runs in the session's signal hook, during the window's waits.
;--------------------------------------------------------------------
BgSigs:
	movem.l	d2-d4/a2,-(sp)
	EXEC	Forbid
	move.l	g_BgEvents(a4),d2
	clr.l	g_BgEvents(a4)
	btst	#0,d2			; (EV_PROG)
	beq.s	.np
	lea	g_BgText(a4),a0
	lea	g_XText(a4),a1
	jsr	StrCopy
.np:	move.l	g_BgPct(a4),d3
	move.l	g_BgQueued(a4),d4
	move.l	g_BgDone(a4),a2
	clr.l	g_BgDone(a4)
	EXEC	Permit
	btst	#0,d2
	beq.s	.done
	tst.l	d4			; ", 2 more"
	beq.s	.show
	lea	g_XText(a4),a0
	jsr	StrLen
	add.l	d0,a0
	move.b	#',',(a0)+
	move.b	#' ',(a0)+
	move.l	d4,d0
	jsr	FmtNum
	lea	SMore(pc),a1
.c:	move.b	(a1)+,(a0)+
	bne.s	.c
.show:	moveq	#1,d0			; (progress: not logged)
	jsr	DrawXfer
	move.l	d3,d0
	jsr	DrawBar
.done:	move.l	a2,d0			; the jobs finished, in order
	beq.s	.end
	move.l	j_Next(a2),d4
	cmp.l	#JR_NOCONN,j_Result(a2)
	bne.s	.fin
	clr.l	j_Next(a2)		; for the window's connection
	lea	g_BgFall(a4),a0
.e:	tst.l	(a0)
	beq.s	.add
	move.l	(a0),a0
	bra.s	.e
.add:	move.l	a2,(a0)
	bra.s	.nx
.fin:	lea	j_Text(a2),a0
	lea	g_XText(a4),a1
	jsr	StrCopy
	moveq	#0,d0
	jsr	DrawXfer
	tst.l	j_Result(a2)
	beq.s	.ok
	move.l	g_Screen(a4),a0
	INTUI	DisplayBeep
.ok:	moveq	#1,d0
	lea	g_DirtyL(a4),a0		; a fetch: the drawer read again
	tst.l	j_Kind(a2)
	beq.s	.d
	lea	g_DirtyR(a4),a0		; a send: the server's directory
.d:	move.l	d0,(a0)
	move.l	a2,a1
	EXEC	FreeVec
.nx:	move.l	d4,a2
	bra.s	.done
.end:	tst.l	g_BgProc(a4)		; ended: the bar empty, Stop off
	bne.s	.x
	moveq	#-1,d0
	jsr	DrawBar
	jsr	StopState
.x:	movem.l	(sp)+,d2-d4/a2
	rts

SMore:	dc.b	" more",0
	even

;--------------------------------------------------------------------
; BgIdle - when the window is idle: the jobs the process had no
; connection for, made on the window's own; the lists read again
;--------------------------------------------------------------------
BgIdle:
	movem.l	a2,-(sp)
.fall:	move.l	g_BgFall(a4),d0
	beq.s	.dirty
	move.l	d0,a2
	move.l	j_Next(a2),g_BgFall(a4)
	move.l	a2,a0
	jsr	FgJob
	move.l	a2,a1
	EXEC	FreeVec
	tst.l	g_Stop(a4)		; stopped: the rest too
	beq.s	.q
	move.l	g_BgFall(a4),a0
	clr.l	g_BgFall(a4)
	bsr	FreeJobs
.q:	tst.l	g_QuitReq(a4)
	bne.s	.x
	bra.s	.fall
.dirty:	tst.l	g_DirtyL(a4)
	beq.s	.r
	clr.l	g_DirtyL(a4)
	moveq	#0,d0
	jsr	Again
.r:	tst.l	g_DirtyR(a4)
	beq.s	.x
	clr.l	g_DirtyR(a4)
	move.l	g_Sess(a4),a0
	tst.l	vxs_Connected(a0)
	beq.s	.x
	moveq	#1,d0
	jsr	Again
.x:	movem.l	(sp)+,a2
	rts

;====================================================================
; The process
;====================================================================

;--------------------------------------------------------------------
; BgEntry - the jobs, one after the other, until none waits
;--------------------------------------------------------------------
BgEntry:
	movem.l	d2-d7/a2-a6,-(sp)
	lea	G,a0
	move.l	g_BgNew(a0),a4
.next:	bsr	Take
	beq.s	.none
	move.l	d0,a2
	move.l	a2,a0
	bsr	BgRun
	move.l	j_Result(a2),d2
	move.l	a2,a0
	bsr	Give
	cmp.l	#JR_NOCONN,d2		; the others need one too
	bne.s	.next
	bsr	GiveBack
	bra.s	.next
.none:	bsr	Hangup
	EXEC	Forbid
	move.l	g_Main(a4),a3
	tst.l	g_BgHead(a3)		; (one came meanwhile)
	beq.s	.end
	EXEC	Permit
	bra.s	.next
.end:	clr.l	g_BgProc(a3)
	bsr	Wake
	move.l	a4,a1			; (the block goes: SysBase first)
	move.l	g_SysBase(a4),a6
	jsr	_LVOFreeVec(a6)
	movem.l	(sp)+,d2-d7/a2-a6
	moveq	#0,d0
	rts				; (in Forbid: the process ends first)

; Take - the next job from the window's queue.  Out: d0 = it, 0 none
Take:	EXEC	Forbid
	move.l	g_Main(a4),a0
	move.l	g_BgHead(a0),d0
	beq.s	.x
	move.l	d0,a1
	move.l	j_Next(a1),g_BgHead(a0)
	subq.l	#1,g_BgQueued(a0)
	clr.l	j_Next(a1)
.x:	move.l	d0,-(sp)
	EXEC	Permit
	move.l	(sp)+,d0
	rts

; Give - job a0 done: to the window
Give:	move.l	a0,-(sp)
	EXEC	Forbid
	move.l	(sp)+,a1
	clr.l	j_Next(a1)
	move.l	g_Main(a4),a0
	lea	g_BgDone(a0),a0
.e:	tst.l	(a0)
	beq.s	.add
	move.l	(a0),a0
	bra.s	.e
.add:	move.l	a1,(a0)
	bsr.s	Wake
	EXEC	Permit
	rts

; GiveBack - no connection: the jobs waiting go to the window too
GiveBack:
.l:	bsr.s	Take
	beq.s	.x
	move.l	d0,a0
	move.l	#JR_NOCONN,j_Result(a0)
	bsr.s	Give
	bra.s	.l
.x:	rts

; Wake - the window signalled
Wake:	move.l	g_Main(a4),a0
	move.l	g_BgTask(a0),a1
	move.l	g_BgMask(a0),d0
	EXEC	Signal
	rts

;--------------------------------------------------------------------
; BgPost - a progress text (and the bar) for the window
; In:  a0 = text, d0 = percent (-1 none)
;--------------------------------------------------------------------
BgPost:	movem.l	d2/a2,-(sp)
	move.l	a0,a2
	move.l	d0,d2
	EXEC	Forbid
	move.l	g_Main(a4),a1
	move.l	d2,g_BgPct(a1)
	or.l	#EV_PROG,g_BgEvents(a1)
	lea	g_BgText(a1),a1
	move.l	a2,a0
	move.w	#STATUS_MAX-2,d0
.c:	move.b	(a0)+,(a1)+
	dbeq	d0,.c
	clr.b	(a1)
	bsr.s	Wake
	EXEC	Permit
	movem.l	(sp)+,d2/a2
	rts

; BgProg - the process's g_ProgFn: the progress to the window
BgProg:	tst.l	d0
	bne.s	.x
	lea	g_Status(a4),a0
	jsr	ProgText
	lea	g_Status(a4),a0
	bra.s	BgPost
.x:	rts

;--------------------------------------------------------------------
; BgRun - a job: connected to its site, in its directory, the transfer;
; the outcome in j_Result and j_Text
; In:  a0 = the job
;--------------------------------------------------------------------
BgRun:	movem.l	a2,-(sp)
	move.l	a0,a2
	lea	j_Name(a2),a0
	move.l	a0,g_ProgName(a4)
	clr.l	g_Files(a4)
	clr.l	g_Failed(a4)
	clr.l	g_BatchBytes(a4)
	clr.l	g_Break(a4)
	moveq	#0,d0			; (a stop meant for the job before)
	move.l	#SIGBREAKF_CTRL_C,d1
	EXEC	SetSignal
	bsr	Online
	bne.s	.on
	move.l	g_Sess(a4),d0		; stopped while connecting: failed
	beq.s	.nc
	move.l	d0,a0
	cmp.l	#VXERR_ABORT,vxs_Error(a0)
	beq.s	.fail
.nc:	move.l	#JR_NOCONN,j_Result(a2)	; else: the window's connection
	bra	.x
.on:	move.l	g_Sess(a4),a0
	move.l	j_VxFlags(a2),vxs_Flags(a0)
	move.l	j_Resume(a2),g_Resume(a4)
	lea	SCwd(pc),a0		; to its directory
	lea	g_Tmp(a4),a1
	jsr	StrCopy
	lea	j_RDir(a2),a0
	jsr	StrCopy
	move.l	g_Sess(a4),a0
	lea	g_Tmp(a4),a1
	VX	VxCommand
	tst.l	d0
	beq.s	.cwdf
	cmp.l	#400,d0
	blo.s	.go
	move.l	g_Sess(a4),a0
	move.l	#VXERR_REFUSED,vxs_Error(a0)
.cwdf:	lea	j_RDir(a2),a0
	move.l	a0,g_ProgName(a4)
.fail:	moveq	#1,d0
	move.l	d0,g_Failed(a4)
	bra.s	.got
.go:	tst.l	j_Kind(a2)
	bne.s	.put
	lea	j_Name(a2),a0
	lea	j_Local(a2),a1
	tst.l	j_Tree(a2)
	bne.s	.gt
	jsr	GetFile
	bra.s	.got
.gt:	jsr	GetTree
.got:	lea	MsgFetched(pc),a1
	bra.s	.text
.put:	lea	j_Local(a2),a0
	lea	j_Name(a2),a1
	tst.l	j_Tree(a2)
	bne.s	.pt
	jsr	PutFile
	bra.s	.pd
.pt:	jsr	PutTree
.pd:	lea	MsgSent(pc),a1
.text:	lea	j_Text(a2),a0
	jsr	DoneText
	moveq	#JR_OK,d1
	tst.l	d0
	bne.s	.r
	moveq	#JR_FAILED,d1
.r:	move.l	d1,j_Result(a2)
.x:	movem.l	(sp)+,a2
	rts

SCwd:		dc.b	"CWD ",0
MsgFetched:	dc.b	" fetched, ",0
MsgSent:	dc.b	" sent, ",0
	even

;--------------------------------------------------------------------
; Online - connected to the site of job a2?  Else connected and logged
; in now ("Connecting to host..." for the window)
; In:  a2 = the job
; Out: d0 = 0 if that failed
;--------------------------------------------------------------------
Online:	move.l	g_Sess(a4),d0
	beq.s	.new
	move.l	d0,a0
	tst.l	vxs_Connected(a0)
	beq.s	.conn
	bsr	Same
	bne	.yes
	move.l	g_Sess(a4),a0
	VX	VxQuit
	bra.s	.conn
.new:	moveq	#0,d0
	VX	VxNewSession
	move.l	d0,g_Sess(a4)
	beq	.no
	jsr	XferStart		; (its hooks find this block)
.conn:	clr.b	g_Url+vxu_Host(a4)	; (connected when logged in)
	lea	g_Status(a4),a1
	lea	MsgConnecting(pc),a0
	jsr	StrCopy
	lea	j_Url+vxu_Host(a2),a0
	moveq	#STATUS_MAX-40,d0
.h:	move.b	(a0)+,(a1)+
	dbeq	d0,.h
	subq.l	#1,a1
	lea	SDots(pc),a0
	jsr	StrCopy
	lea	g_Status(a4),a0
	moveq	#-1,d0
	bsr	BgPost
	move.l	g_Sess(a4),a0
	lea	j_Url+vxu_Host(a2),a1
	move.l	j_Url+vxu_Port(a2),d0
	VX	VxConnect
	tst.l	d0
	beq.s	.no
	move.l	g_Sess(a4),a0
	lea	j_Url+vxu_User(a2),a1
	move.l	a2,-(sp)
	lea	j_Url+vxu_Pass(a2),a2
	VX	VxLogin
	move.l	(sp)+,a2
	tst.l	d0
	beq.s	.no
	lea	j_Url(a2),a0
	lea	g_Url(a4),a1
	move.l	#VXU_SIZEOF,d0
	EXEC	CopyMem
.yes:	moveq	#1,d0
	rts
.no:	move.l	g_Sess(a4),d0		; (a connection half made: closed)
	beq.s	.n0
	move.l	d0,a0
	move.l	vxs_Error(a0),-(sp)
	VX	VxQuit
	move.l	g_Sess(a4),a0
	move.l	(sp)+,vxs_Error(a0)
.n0:	moveq	#0,d0
	rts

MsgConnecting:	dc.b	"Connecting to ",0
SDots:		dc.b	"...",0
	even

; Same - is this block connected to the site of job a2?  Out: d0 = 1
Same:	move.l	g_Url+vxu_Port(a4),d0
	cmp.l	j_Url+vxu_Port(a2),d0
	bne.s	.no
	lea	g_Url+vxu_Host(a4),a0
	lea	j_Url+vxu_Host(a2),a1
	jsr	StrICmp
	bne.s	.no
	lea	g_Url+vxu_User(a4),a0	; the user and password the same
	lea	j_Url+vxu_User(a2),a1
	bsr.s	StrSame
	beq.s	.no
	lea	g_Url+vxu_Pass(a4),a0
	lea	j_Url+vxu_Pass(a2),a1
	bsr.s	StrSame
	beq.s	.no
	moveq	#1,d0
	rts
.no:	moveq	#0,d0
	rts

; StrSame - a0 and a1 the same (case counts)?  Out: d0 = 1 if so
StrSame:
.c:	move.b	(a0)+,d0
	cmp.b	(a1)+,d0
	bne.s	.no
	tst.b	d0
	bne.s	.c
	moveq	#1,d0
	rts
.no:	moveq	#0,d0
	rts

; Hangup - QUIT, the session freed
Hangup:	move.l	g_Sess(a4),d0
	beq.s	.x
	move.l	d0,a0
	VX	VxQuit
	move.l	g_Sess(a4),a0
	VX	VxFreeSession
	clr.l	g_Sess(a4)
	clr.b	g_Url+vxu_Host(a4)
.x:	rts
