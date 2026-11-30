;
; xfer.s - transfers for both front ends: a file, files matching a
;          pattern, whole directory trees, both ways; progress
;

	include	"prog.i"
	include	"dos/dosasl.i"

	xdef	GetFile,PutFile,GetTree,PutTree,GetPattern,PutPattern
	xdef	ProgHook,Ticks,BaseName,RemoteJoin,LocalJoin,UDiv32
	xdef	CheckBreak,IsPattern,XferStart,Rate,StarPattern,Percent
	xdef	ProgText,DoneText,Revive,Fresh,Used

	xref	ReadRemoteDir,ReadLocalDir,FreeDir,DirNext,StrCopy,StrLen
	xref	FmtNum,FmtSize,ErrorMsg

	xref	G

	section	code,code

;--------------------------------------------------------------------
; XferStart - the session's progress hook (its user data: this block,
; for the hooks)
;--------------------------------------------------------------------
XferStart:
	move.l	g_Sess(a4),a0
	move.l	a4,vxs_UserData(a0)
	lea	ProgHook(pc),a1
	move.l	a1,vxs_ProgressHook(a0)
	rts

;--------------------------------------------------------------------
; GetFile - fetch a file, with progress
; In:  a0 = remote path, a1 = local file
; Out: d0 = 1 if ok
;--------------------------------------------------------------------
GetFile:
	movem.l	a2-a3,-(sp)
	move.l	a0,a2
	move.l	a1,a3
	bsr	Begin
	move.l	g_Sess(a4),a0
	move.l	a2,a1
	move.l	a3,a2
	moveq	#0,d0
	tst.l	g_Resume(a4)
	beq.s	.g
	moveq	#VXG_RESUME,d0
.g:	VX	VxGetFile
	bsr	Finish
	movem.l	(sp)+,a2-a3
	rts

;--------------------------------------------------------------------
; PutFile - send a file, with progress
; In:  a0 = local file, a1 = remote path
; Out: d0 = 1 if ok
;--------------------------------------------------------------------
PutFile:
	movem.l	a2-a3,-(sp)
	move.l	a0,a2
	move.l	a1,a3
	bsr	Begin
	move.l	g_Sess(a4),a0
	move.l	a2,a1
	move.l	a3,a2
	moveq	#VXS_STOR,d0
	tst.l	g_Resume(a4)
	beq.s	.p
	moveq	#VXS_RESUME,d0
.p:	VX	VxPutFile
	bsr	Finish
	movem.l	(sp)+,a2-a3
	rts

; Begin - a transfer of a2 begins: its name, the clock
Begin:	move.l	a2,a0
	bsr	BaseName
	move.l	a0,g_ProgName(a4)
	bsr	Ticks
	move.l	d0,g_ProgStart(a4)
	move.l	d0,g_ProgLast(a4)
	rts

; Finish - d0 = the transfer's result: counted, shown.  Out: d0 = 1 or 0
Finish:	move.l	d2,-(sp)
	move.l	d0,d2
	addq.l	#1,g_Files(a4)
	move.l	g_Sess(a4),a0
	tst.l	d2
	bne.s	.ok
	addq.l	#1,g_Failed(a4)
	cmp.l	#VXERR_ABORT,vxs_Error(a0)	; stopped: the rest too
	bne.s	.ok
	moveq	#1,d0
	move.l	d0,g_Break(a4)
.ok:	move.l	vxs_Bytes(a0),d0
	sub.l	vxs_Offset(a0),d0
	add.l	d0,g_BatchBytes(a4)
	move.l	g_ProgFn(a4),d0
	beq.s	.x
	move.l	d0,a1
	moveq	#2,d0			; 1 done, 2 failed
	tst.l	d2
	beq.s	.c
	moveq	#1,d0
.c:	jsr	(a1)
.x:	moveq	#0,d0
	tst.l	d2
	beq.s	.r
	moveq	#1,d0
.r:	movem.l	(sp)+,d2
	tst.l	d0
	rts

;--------------------------------------------------------------------
; ProgHook - the library's progress hook (a0 = session): the front
; end's routine (g_ProgFn, d0 = 0) at most every half second
;--------------------------------------------------------------------
ProgHook:
	movem.l	d2/a4,-(sp)
	move.l	vxs_UserData(a0),a4	; (the window's block or the process's)
	tst.l	g_ProgFn(a4)
	beq.s	.x
	bsr	Ticks
	move.l	d0,d2
	sub.l	g_ProgLast(a4),d0
	bmi.s	.show			; (midnight)
	cmp.l	#25,d0
	blo.s	.x
.show:	move.l	d2,g_ProgLast(a4)
	move.l	g_ProgFn(a4),a1
	moveq	#0,d0
	jsr	(a1)
.x:	movem.l	(sp)+,d2/a4
	rts

; Ticks - the time of day in ticks (1/50 s)
Ticks:	lea	-12(sp),sp
	move.l	sp,d1
	DOS	DateStamp
	move.l	4(sp),d0
	mulu.w	#3000,d0
	add.l	8(sp),d0
	lea	12(sp),sp
	rts

;--------------------------------------------------------------------
; Revive - before a remote action of the user: the connection checked,
; and made again if the server closed it (servers close idle ones).
; One unused for IDLE_CHECK seconds is asked first (NOOP: a 421, an
; error or no reply within NOOP_WAIT seconds closes it).  A closed one,
; if the user had connected (g_Linked), is connected again: logged in
; as before (g_Url) and back in its directory (g_SayFn says so first)
; In:  a0 = the remote directory to go back to ("": g_Url's)
; Out: d0 = 1 if connected, else 0 (vxs_Error: VXERR_NOCONN if the
;      user had not connected)
;--------------------------------------------------------------------
Revive:
	movem.l	a2-a3,-(sp)
	move.l	a0,a3
	move.l	g_Sess(a4),a2
	bsr	Fresh
	bne	.ok
	tst.l	vxs_Connected(a2)
	beq.s	.lost
	move.l	vxs_Timeout(a2),-(sp)	; (gone without a word: no long wait)
	moveq	#NOOP_WAIT,d0
	move.l	d0,vxs_Timeout(a2)
	move.l	a2,a0
	lea	SNoop(pc),a1
	VX	VxCommand
	move.l	(sp)+,vxs_Timeout(a2)
	tst.l	vxs_Connected(a2)
	bne.s	.ok
	cmp.l	#VXERR_ABORT,vxs_Error(a2)
	beq.s	.no
.lost:	tst.l	g_Linked(a4)
	bne.s	.again
	move.l	#VXERR_NOCONN,vxs_Error(a2)
	bra.s	.no
.again:	lea	g_Tmp(a4),a1		; "Reconnecting to host..."
	lea	MsgRecon(pc),a0
	jsr	StrCopy
	lea	g_Url+vxu_Host(a4),a0
	jsr	StrCopy
	lea	SDots(pc),a0
	jsr	StrCopy
	move.l	g_SayFn(a4),d0
	beq.s	.conn
	move.l	d0,a1
	lea	g_Tmp(a4),a0
	jsr	(a1)
.conn:	move.l	a2,a0
	lea	g_Url+vxu_Host(a4),a1
	move.l	g_Url+vxu_Port(a4),d0
	VX	VxConnect
	tst.l	d0
	beq.s	.no
	move.l	a2,a0
	move.l	a2,-(sp)
	lea	g_Url+vxu_User(a4),a1
	lea	g_Url+vxu_Pass(a4),a2
	VX	VxLogin
	move.l	(sp)+,a2
	tst.l	d0
	beq.s	.half
	tst.b	(a3)			; its directory
	bne.s	.cwd
	lea	g_Url+vxu_Path(a4),a3
	tst.b	(a3)
	beq.s	.ok
.cwd:	lea	g_Tmp(a4),a1
	lea	SCwd(pc),a0
	jsr	StrCopy
	move.l	a3,a0
	jsr	StrCopy
	move.l	a2,a0
	lea	g_Tmp(a4),a1
	VX	VxCommand
	tst.l	d0
	beq.s	.no
	cmp.l	#400,d0
	blo.s	.ok
	move.l	#VXERR_REFUSED,vxs_Error(a2)
	bra.s	.no
.half:	move.l	vxs_Error(a2),-(sp)	; (not logged in: closed)
	move.l	a2,a0
	VX	VxQuit
	move.l	(sp)+,vxs_Error(a2)
.no:	moveq	#0,d0
	bra.s	.x
.ok:	bsr.s	Used
	moveq	#1,d0
.x:	movem.l	(sp)+,a2-a3
	rts

SNoop:		dc.b	"NOOP",0
SCwd:		dc.b	"CWD ",0
MsgRecon:	dc.b	"Reconnecting to ",0
SDots:		dc.b	"...",0
	even

; Fresh - connected, and checked or connected less than IDLE_CHECK
; seconds ago?  Out: d0 = 1 if so (no need to ask the server)
Fresh:	move.l	g_Sess(a4),a0
	tst.l	vxs_Connected(a0)
	beq.s	.no
	bsr	Ticks
	sub.l	g_Used(a4),d0
	bmi.s	.no			; (midnight)
	cmp.l	#IDLE_CHECK*50,d0
	bhs.s	.no
	moveq	#1,d0
	rts
.no:	moveq	#0,d0
	rts

; Used - the connection checked (or made) now
Used:	bsr	Ticks
	move.l	d0,g_Used(a4)
	rts

;--------------------------------------------------------------------
; Rate - bytes a second of the transfer under way (0 if not known)
;--------------------------------------------------------------------
Rate:	movem.l	d2-d3,-(sp)
	bsr.s	Ticks
	sub.l	g_ProgStart(a4),d0
	bpl.s	.t
	add.l	#24*60*60*50,d0
.t:	move.l	d0,d3			; ticks
	beq.s	.zero
	move.l	g_Sess(a4),a0
	move.l	vxs_Bytes(a0),d0
	sub.l	vxs_Offset(a0),d0
	cmp.l	#$4000000,d0
	bhs.s	.big
	add.l	d0,d0			; * 50 = 2 + 16 + 32
	move.l	d0,d2
	lsl.l	#3,d0
	add.l	d0,d2
	add.l	d0,d0
	add.l	d2,d0
	move.l	d3,d1
	bsr.s	UDiv32
	bra.s	.x
.big:	move.l	d3,d1			; / ticks * 50
	bsr.s	UDiv32
	moveq	#50,d1
	move.l	d0,d2
	mulu.w	d1,d0
	swap	d2
	mulu.w	d1,d2
	swap	d2
	clr.w	d2
	add.l	d2,d0
	bra.s	.x
.zero:	moveq	#0,d0
.x:	movem.l	(sp)+,d2-d3
	rts

;--------------------------------------------------------------------
; Percent - the share of the transfer under way done
; Out: d0 = 0-100, -1 if its size is not known
;--------------------------------------------------------------------
Percent:
	move.l	d2,-(sp)
	move.l	g_Sess(a4),a0
	move.l	vxs_Total(a0),d1
	ble.s	.unk
	move.l	vxs_Bytes(a0),d0
	cmp.l	d1,d0
	bhs.s	.full
	cmp.l	#$1000000,d1
	blo.s	.mul
	lsr.l	#7,d0			; (16 MB and more: in 128 bytes)
	lsr.l	#7,d1
.mul:	move.l	d0,d2			; * 100
	lsl.l	#2,d0
	add.l	d2,d0
	lsl.l	#2,d0
	move.l	d0,d2
	lsl.l	#2,d0
	add.l	d2,d0
	bsr.s	UDiv32
	bra.s	.x
.full:	moveq	#100,d0
	bra.s	.x
.unk:	moveq	#-1,d0
.x:	movem.l	(sp)+,d2
	tst.l	d0
	rts

;--------------------------------------------------------------------
; ProgText - the transfer under way: "name: 45% of 2.7 MB, 12.3 KB/s"
; In:  a0 = buffer (STATUS_MAX)
; Out: d0 = the percent done, -1 if not known
;--------------------------------------------------------------------
ProgText:
	movem.l	d2/a2,-(sp)
	move.l	a0,a1
	move.l	g_ProgName(a4),a0
	moveq	#STATUS_MAX-60-1,d0	; (room for the numbers)
.n:	move.b	(a0)+,(a1)+
	dbeq	d0,.n
	bne.s	.cut
	subq.l	#1,a1
.cut:	move.b	#':',(a1)+
	move.b	#' ',(a1)+
	move.l	a1,a2
	bsr	Percent
	move.l	d0,d2
	bmi.s	.sz
	move.l	a2,a0
	jsr	FmtNum
	lea	SPctOf(pc),a1
.c:	move.b	(a1)+,(a0)+
	bne.s	.c
	subq.l	#1,a0
	move.l	g_Sess(a4),a1
	move.l	vxs_Total(a1),d0
	jsr	FmtSize
	bra.s	.rate
.sz:	move.l	g_Sess(a4),a1
	move.l	vxs_Bytes(a1),d0
	move.l	a2,a0
	jsr	FmtSize
.rate:	move.b	#',',(a0)+
	move.b	#' ',(a0)+
	move.l	a0,a2
	bsr	Rate
	move.l	a2,a0
	jsr	FmtSize
	move.b	#'/',(a0)+
	move.b	#'s',(a0)+
	clr.b	(a0)
	move.l	d2,d0
	movem.l	(sp)+,d2/a2
	rts

SPctOf:	dc.b	"% of ",0
	even

;--------------------------------------------------------------------
; DoneText - after a batch: "3 files fetched, 1.2 MB", or "name:
; the error" when one failed
; In:  a0 = buffer (STATUS_MAX), a1 = " fetched, " or " sent, "
; Out: d0 = 1 if all went well
;--------------------------------------------------------------------
DoneText:
	movem.l	a2-a3,-(sp)
	move.l	a0,a3
	move.l	a1,a2
	tst.l	g_Failed(a4)
	bne.s	.err
	move.l	a3,a0
	move.l	g_Files(a4),d0
	jsr	FmtNum
	move.l	a0,a1
	lea	MsgFiles(pc),a0
	cmp.l	#1,g_Files(a4)
	bne.s	.p
	lea	MsgFile(pc),a0
.p:	jsr	StrCopy
	move.l	a2,a0
	jsr	StrCopy
	move.l	a1,a0
	move.l	g_BatchBytes(a4),d0
	jsr	FmtSize
	moveq	#1,d0
	bra.s	.x
.err:	move.l	g_ProgName(a4),a0	; "name: the error"
	move.l	a3,a1
	moveq	#STATUS_MAX-100-1,d0	; (room for the error)
.n:	move.b	(a0)+,(a1)+
	dbeq	d0,.n
	bne.s	.cut
	subq.l	#1,a1
.cut:	move.b	#':',(a1)+
	move.b	#' ',(a1)+
	move.l	a1,a2
	lea	g_Tmp(a4),a0		; (a reply can be long: what fits)
	jsr	ErrorMsg
	lea	g_Tmp(a4),a0
	moveq	#100-4,d0
.e:	move.b	(a0)+,(a2)+
	dbeq	d0,.e
	beq.s	.t
	clr.b	(a2)
.t:	moveq	#0,d0
.x:	movem.l	(sp)+,a2-a3
	rts

MsgFiles:	dc.b	" files",0
MsgFile:	dc.b	" file",0
	even

;--------------------------------------------------------------------
; UDiv32 - d0 / d1 (unsigned, 32 bits).  Out: d0 = quotient, d1 = rest
;--------------------------------------------------------------------
UDiv32:	movem.l	d2-d3,-(sp)
	moveq	#0,d2			; the rest
	moveq	#31,d3
.l:	add.l	d0,d0
	addx.l	d2,d2
	cmp.l	d1,d2
	blo.s	.n
	sub.l	d1,d2
	addq.l	#1,d0
.n:	dbf	d3,.l
	move.l	d2,d1
	movem.l	(sp)+,d2-d3
	rts

;--------------------------------------------------------------------
; CheckBreak - Ctrl-C (or Stop in the GUI) since the batch began?
; Out: d0 = 1 if so (g_Break set)
;--------------------------------------------------------------------
CheckBreak:
	moveq	#0,d0
	move.l	#SIGBREAKF_CTRL_C,d1
	EXEC	SetSignal
	and.l	#SIGBREAKF_CTRL_C,d0
	beq.s	.n
	moveq	#1,d0
	move.l	d0,g_Break(a4)
.n:	move.l	g_Break(a4),d0
	or.l	g_Stop(a4),d0
	rts

;--------------------------------------------------------------------
; Paths
;--------------------------------------------------------------------
; BaseName - a0 = path: the part after the last '/' or ':' (Out: a0)
BaseName:
	move.l	a0,a1
.l:	move.b	(a0)+,d0
	beq.s	.x
	cmp.b	#'/',d0
	beq.s	.s
	cmp.b	#':',d0
	bne.s	.l
.s:	move.l	a0,a1
	bra.s	.l
.x:	move.l	a1,a0
	rts

; RemoteJoin - a0 = directory ("" or "a/b" or "a/b/"), a1 = name,
; d0 = the buffer for "dir/name" (PATH_MAX).  Out: d0 = 0 too long
RemoteJoin:
	movem.l	d2/a2,-(sp)
	move.l	d0,a2
	move.w	#PATH_MAX-2,d2
.d:	move.b	(a0)+,(a2)+
	dbeq	d2,.d
	bne.s	.long
	subq.l	#1,a2
	cmp.l	d0,a2			; something there, not ending with /
	beq.s	.n
	cmp.b	#'/',-1(a2)
	beq.s	.n
	move.b	#'/',(a2)+
	subq.w	#1,d2
	bmi.s	.long
.n:	move.b	(a1)+,(a2)+
	dbeq	d2,.n
	bne.s	.long
	moveq	#1,d0
	bra.s	.x
.long:	moveq	#0,d0
.x:	movem.l	(sp)+,d2/a2
	rts

; LocalJoin - a0 = drawer, a1 = name, d0 = the buffer (PATH_MAX; it may
; be a0) for the path (AddPart).  Out: d0 = 0 too long
LocalJoin:
	movem.l	d2-d3/a2,-(sp)
	move.l	d0,a2
	move.l	a1,-(sp)
	cmp.l	a0,a2
	beq.s	.add
	move.l	a2,a1
	move.w	#PATH_MAX-2,d0
.c:	move.b	(a0)+,(a1)+
	dbeq	d0,.c
	clr.b	(a1)
.add:	move.l	a2,d1
	movem.l	(sp)+,d2
	move.l	#PATH_MAX,d3
	DOS	AddPart
	movem.l	(sp)+,d2-d3/a2
	tst.l	d0
	rts

;--------------------------------------------------------------------
; Patterns
;--------------------------------------------------------------------
; IsPattern - a0 = string: wildcards in it?  Out: d0 = 1 if so
IsPattern:
.l:	move.b	(a0)+,d0
	beq.s	.x
	cmp.b	#'*',d0
	beq.s	.y
	cmp.b	#'?',d0
	beq.s	.y
	cmp.b	#'#',d0
	bne.s	.l
.y:	moveq	#1,d0
.x:	rts

; StarPattern - a0 = pattern to a1 with '*' made "#?" (PATH_MAX)
StarPattern:
	move.w	#PATH_MAX-3,d1
.l:	move.b	(a0)+,d0
	cmp.b	#'*',d0
	bne.s	.c
	move.b	#'#',(a1)+
	moveq	#'?',d0
	subq.w	#1,d1
.c:	move.b	d0,(a1)+
	beq.s	.x
	dbf	d1,.l
	clr.b	(a1)
.x:	rts

; ParsePat - a0 = pattern: g_Pattern (parsed, no case).  Out: d0 = 0 failed
ParsePat:
	movem.l	d2-d3/a2,-(sp)
	lea	-PATH_MAX(sp),sp
	move.l	sp,a1
	bsr.s	StarPattern
	move.l	sp,a0
	bsr	StrLen
	add.l	d0,d0
	addq.l	#2,d0
	move.l	d0,d3
	moveq	#MEMF_ANY,d1
	EXEC	AllocVec
	move.l	d0,g_Pattern(a4)
	beq.s	.x
	move.l	sp,d1
	move.l	d0,d2
	DOS	ParsePatternNoCase
	addq.l	#1,d0			; -1: a bad pattern
	bne.s	.ok
	bsr.s	FreePat
	moveq	#0,d0
	bra.s	.x
.ok:	moveq	#1,d0
.x:	lea	PATH_MAX(sp),sp
	movem.l	(sp)+,d2-d3/a2
	rts

FreePat:
	move.l	g_Pattern(a4),d0
	beq.s	.x
	clr.l	g_Pattern(a4)
	move.l	d0,a1
	EXEC	FreeVec
.x:	rts

; Bufs - three path buffers: a2 = remote, a3 = local, a2+2*PATH_MAX
; free.  Out: d0 = 0 when out of memory (Z set)
Bufs:	move.l	#3*PATH_MAX,d0
	moveq	#MEMF_ANY,d1
	EXEC	AllocVec
	move.l	d0,a2
	lea	PATH_MAX(a2),a3
	tst.l	d0
	rts

FreeBufs:
	move.l	a2,a1
	EXEC	FreeVec
	rts

;--------------------------------------------------------------------
; GetPattern - fetch the files matching a pattern ("pub/#?.lha",
; "*.txt"); with d0 = 1 the drawers too, with their trees
; In:  a0 = pattern (a directory may come before its last /),
;      a1 = the local drawer, d0 = 1 for trees
; Out: d0 = files fetched (failures counted in g_Failed)
;--------------------------------------------------------------------
GetPattern:
	movem.l	d2-d7/a2-a3/a5,-(sp)
	move.l	d0,d7
	move.l	a1,a5
	moveq	#0,d4			; fetched
	move.l	a0,-(sp)
	bsr	Bufs
	move.l	(sp)+,a0
	beq	.x
	lea	2*PATH_MAX(a2),a1	; the pattern's directory part
	bsr	StrCopy
	lea	2*PATH_MAX(a2),a0
	bsr	BaseName
	move.l	a0,d3
	bsr	ParsePat
	beq	.free
	move.l	d3,a0
	clr.b	(a0)
	lea	2*PATH_MAX(a2),a0
	tst.b	(a0)
	bne.s	.rd
	suba.l	a0,a0
.rd:	bsr	ReadRemoteDir
	move.l	d0,d3
	beq.s	.nodir
	move.l	d0,a0
	move.l	db_Count(a0),d5
	lea	db_Data(a0),a0
	move.l	a0,d6
	bra.s	.next
.e:	bsr	CheckBreak
	bne.s	.done
	move.l	d6,a0			; a match?
	lea	dr_Name(a0),a0
	move.l	a0,d2
	move.l	g_Pattern(a4),d1
	DOS	MatchPatternNoCase
	tst.l	d0
	beq.s	.skip
	move.l	d6,a1
	lea	dr_Name(a1),a1
	bsr	JoinBoth		; a2 = remote, a3 = local
	beq.s	.skip
	move.l	d6,a0
	cmp.b	#VXE_DIR,dr_Type(a0)
	beq.s	.tree
	move.l	a2,a0
	move.l	a3,a1
	bsr	GetFile
	add.l	d0,d4
	bra.s	.skip
.tree:	tst.l	d7
	beq.s	.skip
	move.l	a2,a0
	move.l	a3,a1
	bsr	GetTree
	add.l	d0,d4
.skip:	move.l	d6,a0
	bsr	DirNext
	move.l	a0,d6
.next:	subq.l	#1,d5
	bpl.s	.e
.done:	move.l	d3,a0
	bsr	FreeDir
.nodir:	bsr	FreePat
.free:	bsr	FreeBufs
.x:	move.l	d4,d0
	movem.l	(sp)+,d2-d7/a2-a3/a5
	rts

; JoinBoth - a1 = name: a2 = remote dir (2*PATH_MAX(a2)) / name,
; a3 = local drawer (a5) / name.  Out: d0 = 0 too long
JoinBoth:
	move.l	a1,-(sp)
	lea	2*PATH_MAX(a2),a0
	move.l	a2,d0
	bsr	RemoteJoin
	move.l	(sp)+,a1
	beq.s	.x
	move.l	a5,a0
	move.l	a3,d0
	bra	LocalJoin
.x:	rts

;--------------------------------------------------------------------
; GetTree - fetch a remote directory and all in it into a local drawer
; (made if not there)
; In:  a0 = remote directory, a1 = local drawer
; Out: d0 = files fetched
;--------------------------------------------------------------------
GetTree:
	movem.l	d2-d7/a2-a3/a5,-(sp)
	move.l	a1,a5
	moveq	#0,d4
	move.l	a0,-(sp)
	move.l	a5,d1			; the drawer
	DOS	CreateDir
	move.l	d0,d1
	beq.s	.there
	DOS	UnLock
.there:	bsr	Bufs
	move.l	(sp)+,a0
	beq	.x
	lea	2*PATH_MAX(a2),a1	; (the directory, for JoinBoth)
	bsr	StrCopy
	lea	2*PATH_MAX(a2),a0
	bsr	ReadRemoteDir
	move.l	d0,d2
	beq.s	.free
	move.l	d0,a0
	move.l	db_Count(a0),d5
	lea	db_Data(a0),a0
	move.l	a0,d6
	bra.s	.next
.e:	bsr	CheckBreak
	bne.s	.done
	move.l	d6,a1
	lea	dr_Name(a1),a1
	bsr	JoinBoth
	beq.s	.skip
	move.l	d6,a6
	move.l	a2,a0
	move.l	a3,a1
	cmp.b	#VXE_DIR,dr_Type(a6)
	beq.s	.dir
	bsr	GetFile
	add.l	d0,d4
	bra.s	.skip
.dir:	bsr	GetTree
	add.l	d0,d4
.skip:	move.l	d6,a0
	bsr	DirNext
	move.l	a0,d6
.next:	subq.l	#1,d5
	bpl.s	.e
.done:	move.l	d2,a0
	bsr	FreeDir
.free:	bsr	FreeBufs
.x:	move.l	d4,d0
	movem.l	(sp)+,d2-d7/a2-a3/a5
	rts

;--------------------------------------------------------------------
; PutTree - send a local drawer and all in it into a remote directory
; (MKD: it may be there)
; In:  a0 = local drawer, a1 = remote directory
; Out: d0 = files sent
;--------------------------------------------------------------------
PutTree:
	movem.l	d2-d7/a2-a3/a5,-(sp)
	moveq	#0,d4
	move.l	a0,a5
	move.l	a1,-(sp)
	bsr	Bufs
	move.l	(sp)+,a0
	beq	.x
	lea	2*PATH_MAX(a2),a1	; the directory, for JoinBoth
	bsr	StrCopy
	lea	SMkd(pc),a0		; "MKD dir"
	move.l	a2,a1
	bsr	StrCopy
	lea	2*PATH_MAX(a2),a0
	bsr	StrCopy
	move.l	g_Sess(a4),a0
	move.l	a2,a1
	VX	VxCommand
	move.l	a5,a0
	bsr	ReadLocalDir
	move.l	d0,d2
	beq.s	.free
	move.l	d0,a0
	move.l	db_Count(a0),d5
	lea	db_Data(a0),a0
	move.l	a0,d6
	bra.s	.next
.e:	bsr	CheckBreak
	bne.s	.done
	move.l	d6,a1
	lea	dr_Name(a1),a1
	bsr	JoinBoth
	beq.s	.skip
	move.l	a3,a0
	move.l	a2,a1
	move.l	d6,a6
	cmp.b	#VXE_DIR,dr_Type(a6)
	beq.s	.dir
	bsr	PutFile
	add.l	d0,d4
	bra.s	.skip
.dir:	bsr	PutTree
	add.l	d0,d4
.skip:	move.l	d6,a0
	bsr	DirNext
	move.l	a0,d6
.next:	subq.l	#1,d5
	bpl.s	.e
.done:	move.l	d2,a0
	bsr	FreeDir
.free:	bsr	FreeBufs
.x:	move.l	d4,d0
	movem.l	(sp)+,d2-d7/a2-a3/a5
	rts

SMkd:	dc.b	"MKD ",0
	even

;--------------------------------------------------------------------
; PutPattern - send the local files matching a pattern; with d0 = 1
; the drawers too, with their trees
; In:  a0 = local pattern ("Work:new/#?.lha", "file"), a1 = remote
;      directory ("" = the current one), d0 = 1 for trees
; Out: d0 = files sent; -1 if nothing matched
;--------------------------------------------------------------------
PutPattern:
	movem.l	d2-d7/a2-a3/a5,-(sp)
	move.l	d0,d7
	moveq	#0,d4
	moveq	#-1,d6			; (nothing matched yet)
	move.l	a0,-(sp)
	move.l	a1,-(sp)
	bsr	Bufs
	movem.l	(sp)+,a0-a1		; a0 = remote, a1 = pattern
	beq	.x
	move.l	a1,-(sp)
	lea	2*PATH_MAX(a2),a1
	bsr	StrCopy
	move.l	(sp)+,a0
	move.l	a3,a1			; ('*' made "#?")
	bsr	StarPattern
	move.l	#ap_SIZEOF+PATH_MAX,d0
	move.l	#MEMF_ANY!MEMF_CLEAR,d1
	EXEC	AllocVec
	move.l	d0,a5
	tst.l	d0
	beq	.free
	move.w	#PATH_MAX,ap_Strlen(a5)
	move.l	#SIGBREAKF_CTRL_C,ap_BreakBits(a5)
	move.l	a3,d1
	move.l	a5,d2
	DOS	MatchFirst
.loop:	tst.l	d0
	bne.s	.end
	moveq	#0,d6
	bsr	CheckBreak
	bne.s	.end
	lea	ap_Info+fib_FileName(a5),a1	; remote: dir/name
	lea	2*PATH_MAX(a2),a0
	move.l	a2,d0
	bsr	RemoteJoin
	beq.s	.nx
	lea	ap_Buf(a5),a0
	move.l	a2,a1
	tst.l	ap_Info+fib_DirEntryType(a5)
	bmi.s	.file
	tst.l	d7
	beq.s	.nx
	bsr	PutTree
	add.l	d0,d4
	bra.s	.nx
.file:	bsr	PutFile
	add.l	d0,d4
.nx:	move.l	a5,d1
	DOS	MatchNext
	bra.s	.loop
.end:	move.l	a5,d1
	DOS	MatchEnd
	move.l	a5,a1
	EXEC	FreeVec
.free:	bsr	FreeBufs
.x:	move.l	d4,d0
	tst.l	d6
	bpl.s	.r
	move.l	d6,d0
.r:	movem.l	(sp)+,d2-d7/a2-a3/a5
	rts
