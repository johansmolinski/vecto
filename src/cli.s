;
; cli.s - Vecto as a Shell command: one command line does a job
;         (fetch, send, list, mirror), or an interactive session with
;         the commands of a classic ftp client
;

	include	"prog.i"

	xdef	CliMain,OpenUrl,RunLine
	xref	OpenVectoLib,PutStr,PutChar,PutNum,PutNL,FlushOut,PutSize
	xref	PutError,FmtSize,StrCopy,PutPad,StrICmp
	xref	GetFile,PutFile,GetTree,PutTree,GetPattern,PutPattern
	xref	BaseName,RemoteJoin,LocalJoin,IsPattern,XferStart,Rate,Percent
	xref	ReadLocalDir,FreeDir,DirIndex,CheckBreak,Revive,Used

CSI	equ	-101		; $9b (a byte for moveq)

	xref	G

	section	code,code

;--------------------------------------------------------------------
; CliMain - Out: d0 = the return code
;--------------------------------------------------------------------
CliMain:
	movem.l	d2-d3/a2,-(sp)
	move.l	g_Args+ARG_QUIET(a4),g_Quiet(a4)
	move.l	g_Args+ARG_VERBOSE(a4),g_Verbose(a4)
	move.l	g_Args+ARG_RESUME(a4),g_Resume(a4)
	move.l	g_StdOut(a4),d1
	DOS	IsInteractive
	move.l	d0,g_Tty(a4)
	beq.s	.notty
	tst.l	g_Quiet(a4)
	seq	d0
	and.l	#1,d0
	move.l	d0,g_Progress(a4)
.notty:	move.l	g_StdIn(a4),d1
	DOS	IsInteractive
	move.l	d0,g_Prompt(a4)
	seq	d0
	and.l	#1,d0
	move.l	d0,g_Script(a4)
	moveq	#0,d1			; the Shell's directory (lcd changes
	DOS	CurrentDir		; ours; it comes back at the end)
	move.l	d0,g_OrigDir(a4)
	move.l	d0,d1
	DOS	CurrentDir
	moveq	#RC_FAIL,d2
	jsr	OpenVectoLib
	bne.s	.lib
	lea	MsgNoLib(pc),a0
	jsr	PutStr
	bra	.x
.lib:	moveq	#0,d0
	VX	VxNewSession
	move.l	d0,g_Sess(a4)
	bne.s	.sess
	lea	MsgNoTcp(pc),a0
	jsr	PutStr
	bra	.x
.sess:	move.l	d0,a2
	moveq	#0,d0
	tst.l	g_Args+ARG_ASCII(a4)
	beq.s	.fa
	bset	#VXB_ASCII,d0
.fa:	tst.l	g_Args+ARG_ACTIVE(a4)
	beq.s	.fb
	bset	#VXB_ACTIVE,d0
.fb:	move.l	d0,vxs_Flags(a2)
	lea	ReplyHook(pc),a0
	move.l	a0,vxs_ReplyHook(a2)
	lea	CliProg(pc),a0
	move.l	a0,g_ProgFn(a4)
	lea	CliSay(pc),a0
	move.l	a0,g_SayFn(a4)
	jsr	XferStart
	clr.l	g_Rc(a4)
	move.l	g_Args+ARG_URL(a4),d0
	beq.s	.inter
	bsr	OneShot			; a job on the command line
	bra.s	.end
.inter:	tst.l	g_Quiet(a4)		; a session: the server's words
	bne.s	.q			; shown (not all: "verbose")
	moveq	#1,d0
	move.l	d0,g_Chatty(a4)
.q:	move.l	g_Args+ARG_CMD(a4),d0
	beq.s	.loop
	move.l	d0,a0
	bsr	RunCmds
	bra.s	.end
.loop:	bsr	Interactive
.end:	move.l	g_Sess(a4),a0
	VX	VxQuit
	move.l	g_Sess(a4),a0
	VX	VxFreeSession
	move.l	g_Rc(a4),d2
.x:	move.l	g_OrigDir(a4),d1	; the Shell's directory back
	DOS	CurrentDir
	tst.l	d0
	beq.s	.nd
	cmp.l	g_OrigDir(a4),d0
	beq.s	.nd
	move.l	d0,d1
	DOS	UnLock
.nd:	move.l	d2,d0
	movem.l	(sp)+,d2-d3/a2
	rts

MsgNoLib:	dc.b	"Vecto: vecto.library is needed (copy it from "
		dc.b	"Vecto/Libs to LIBS:)",10,0
MsgNoTcp:	dc.b	"Vecto: no TCP/IP stack (bsdsocket.library)",10,0
	even

; CFail - an operation failed: the return code
CFail:	moveq	#RC_ERROR,d0
	cmp.l	g_Rc(a4),d0
	ble.s	.x
	move.l	d0,g_Rc(a4)
.x:	moveq	#0,d0
	rts

;--------------------------------------------------------------------
; OpenUrl - connect and log in to g_Url (anonymous without a user; a
; user without a password is asked for it)
; In:  d0 = 1 to go into its directory
; Out: d0 = 1 if ok (errors shown)
;--------------------------------------------------------------------
OpenUrl:
	movem.l	d2/a2-a3,-(sp)
	move.l	d0,d2
	move.l	g_Chatty(a4),g_Echo(a4)
	clr.l	g_Linked(a4)
	clr.b	g_RPath(a4)
	move.l	g_Sess(a4),a3
	tst.l	vxs_Connected(a3)
	beq.s	.c
	move.l	a3,a0
	VX	VxQuit
.c:	move.l	a3,a0
	lea	g_Url+vxu_Host(a4),a1
	move.l	g_Url+vxu_Port(a4),d0
	VX	VxConnect
	tst.l	d0
	bne.s	.conn
	lea	g_Url+vxu_Host(a4),a0
	jsr	PutError
	bra.s	.fail
.conn:	lea	g_Url+vxu_User(a4),a1
	lea	g_Url+vxu_Pass(a4),a2
	tst.b	(a1)
	beq.s	.login
	tst.b	(a2)
	bne.s	.login
	move.l	a2,a0
	bsr	ReadPassword
	lea	g_Url+vxu_User(a4),a1
	lea	g_Url+vxu_Pass(a4),a2
.login:	move.l	a3,a0
	VX	VxLogin
	tst.l	d0
	bne.s	.in
	suba.l	a0,a0
	jsr	PutError
	move.l	a3,a0
	VX	VxQuit
	bra.s	.fail
.in:	moveq	#1,d0			; (lost later: made again)
	move.l	d0,g_Linked(a4)
	jsr	Used
	tst.l	d2			; its directory
	beq.s	.ok
	lea	g_Url+vxu_Path(a4),a1
	tst.b	(a1)
	beq.s	.ok
	lea	SCwd(pc),a0
	bsr	Simple
	beq.s	.fail
.ok:	moveq	#1,d0
	bra.s	.x
.fail:	bsr	CFail
.x:	clr.l	g_Echo(a4)
	movem.l	(sp)+,d2/a2-a3
	tst.l	d0
	rts

; ReadPassword - read a password into a0 (VXU_USER bytes), not shown
ReadPassword:
	movem.l	d2-d4/a2,-(sp)
	move.l	a0,a2
	clr.b	(a2)
	tst.l	g_Prompt(a4)
	beq.s	.x
	lea	MsgPass(pc),a0
	jsr	PutStr
	jsr	FlushOut
	move.l	g_StdIn(a4),d1		; raw: no echo
	moveq	#1,d2
	DOS	SetMode
	moveq	#0,d4			; length
.l:	clr.l	-(sp)
	move.l	g_StdIn(a4),d1
	move.l	sp,d2
	moveq	#1,d3
	DOS	Read
	move.l	(sp)+,d1
	tst.l	d0
	ble.s	.end
	rol.l	#8,d1
	cmp.b	#13,d1
	beq.s	.end
	cmp.b	#10,d1
	beq.s	.end
	cmp.b	#3,d1			; Ctrl-C
	beq.s	.end
	cmp.b	#8,d1			; Backspace
	bne.s	.ch
	tst.l	d4
	beq.s	.l
	subq.l	#1,d4
	bra.s	.l
.ch:	cmp.b	#' ',d1
	blo.s	.l
	cmp.b	#CSI,d1
	beq.s	.l
	cmp.l	#VXU_USER-1,d4
	bhs.s	.l
	move.b	d1,(a2,d4.l)
	addq.l	#1,d4
	bra.s	.l
.end:	clr.b	(a2,d4.l)
	move.l	g_StdIn(a4),d1
	moveq	#0,d2
	DOS	SetMode
	jsr	PutNL
.x:	movem.l	(sp)+,d2-d4/a2
	rts

MsgPass:	dc.b	"Password: ",0
	even

;--------------------------------------------------------------------
; OneShot - the job of the command line: d0 = the URL
;--------------------------------------------------------------------
OneShot:
	movem.l	d2-d3/a2-a3,-(sp)
	move.l	d0,a0
	lea	g_Url(a4),a1
	VX	VxParseUrl
	tst.l	d0
	bne.s	.url
	lea	MsgBadUrl(pc),a0
	jsr	PutStr
	moveq	#RC_ERROR,d0
	move.l	d0,g_Rc(a4)
	bra	.x
.url:	move.l	g_Args+ARG_USER(a4),d0	; USER=, PASSWORD=
	beq.s	.nu
	move.l	d0,a0
	lea	g_Url+vxu_User(a4),a1
	bsr	CopyUser
.nu:	move.l	g_Args+ARG_PASSWORD(a4),d0
	beq.s	.np
	move.l	d0,a0
	lea	g_Url+vxu_Pass(a4),a1
	bsr	CopyUser
.np:	moveq	#0,d0
	tst.l	g_Args+ARG_CMD(a4)	; CMD: commands in its directory,
	beq.s	.o			; the server's words shown
	tst.l	g_Quiet(a4)
	bne.s	.o1
	move.l	#1,g_Chatty(a4)
.o1:	moveq	#1,d0
.o:	bsr	OpenUrl
	beq	.x
	move.l	g_Args+ARG_CMD(a4),d0
	beq.s	.nc
	move.l	d0,a0
	bsr	RunCmds
	bra	.x
.nc:	move.l	g_Sess(a4),a0		; ;type=a, ;type=i
	move.l	g_Url+vxu_Type(a4),d0
	cmp.b	#'a',d0
	bne.s	.ti
	bset	#VXB_ASCII,vxs_Flags+3(a0)
.ti:	cmp.b	#'i',d0
	bne.s	.td
	bclr	#VXB_ASCII,vxs_Flags+3(a0)
.td:	cmp.b	#'d',d0			; ;type=d: a directory, listed
	bne.s	.tn
	move.l	#1,g_Args+ARG_LIST(a4)
.tn:	lea	g_Url+vxu_Path(a4),a2	; a2 = the path
	tst.l	g_Args+ARG_PUT(a4)
	bne	.put
	tst.l	g_Args+ARG_LIST(a4)
	bne.s	.list
	move.l	g_Args+ARG_FILES(a4),d0	; files named in that directory
	bne	.files
	tst.l	g_Url+vxu_Dir(a4)
	beq.s	.file
	tst.l	g_Args+ARG_ALL(a4)	; a directory: listed, or all of it
	bne	.tree
.list:	move.l	a2,a0
	moveq	#VXL_RAW,d0
	bsr	DoList
	bra	.x
.file:	move.l	a2,a0			; a pattern: the matching files
	jsr	IsPattern
	beq.s	.one
	move.l	a2,a0
	bsr	ToDir
	move.l	g_Args+ARG_ALL(a4),d0
	jsr	GetPattern
	bra	.count
.one:	lea	SCwd(pc),a0		; a directory after all?
	move.l	a2,a1
	bsr	SimpleQuiet
	bne.s	.isdir
	clr.l	g_Rc(a4)
	move.l	a2,a0			; one file: into TO (a drawer or
	bsr	LocalFor		; a name) or here
	move.l	a2,a0
	lea	g_Local(a4),a1
	jsr	GetFile
	bne	.x
	bsr	CFail
	bra	.x
.isdir:	tst.l	g_Args+ARG_ALL(a4)	; (now in it)
	bne.s	.cdtree
	suba.l	a0,a0
	moveq	#VXL_RAW,d0
	bsr	DoList
	bra	.x
.cdtree:
	move.l	a2,a0
	bsr	TreeLocal
	lea	SEmpty(pc),a0
	lea	g_Local(a4),a1
	jsr	GetTree
	bra	.count
.tree:	move.l	a2,a0			; into TO, or a drawer named after it
	bsr	TreeLocal
	move.l	a2,a0
	lea	g_Local(a4),a1
	jsr	GetTree
	bra	.count
.files:	move.l	d0,a3			; FILES: each in the URL's directory
.fl:	move.l	(a3)+,d0
	beq	.count
	move.l	d0,a1
	move.l	a2,a0
	move.l	a4,d0
	add.l	#g_Remote,d0
	jsr	RemoteJoin
	lea	g_Remote(a4),a0
	bsr	ToDir
	move.l	g_Args+ARG_ALL(a4),d0
	jsr	GetPattern
	jsr	CheckBreak
	beq.s	.fl
	bra	.count
.put:	move.l	g_Args+ARG_FILES(a4),d0
	bne.s	.pf
	lea	MsgNoFiles(pc),a0
	jsr	PutStr
	moveq	#RC_ERROR,d0
	move.l	d0,g_Rc(a4)
	bra.s	.x
.pf:	move.l	d0,a3
	tst.l	g_Url+vxu_Dir(a4)	; one file to a name?
	bne.s	.pl
	tst.l	4(a3)
	bne.s	.pl
	move.l	(a3),a0
	jsr	IsPattern
	bne.s	.pl
	move.l	(a3),a0
	move.l	a2,a1
	jsr	PutFile
	bra.s	.count
.pl:	move.l	(a3)+,d0		; into the directory
	beq.s	.count
	move.l	d0,a0
	move.l	a2,a1
	move.l	g_Args+ARG_ALL(a4),d0
	jsr	PutPattern
	tst.l	d0
	bpl.s	.pn
	move.l	-4(a3),a0
	bsr	NoMatch
.pn:	bsr	CheckBreak
	beq.s	.pl
.count:	tst.l	g_Failed(a4)		; the batch: any failures?
	beq.s	.sum
	bsr	CFail
.sum:	bsr	Summary
.x:	movem.l	(sp)+,d2-d3/a2-a3
	rts

MsgBadUrl:	dc.b	"Vecto: invalid FTP address",10,0
MsgNoFiles:	dc.b	"Vecto: PUT needs the files to send",10,0
	even

; CopyUser - a0 to a1, VXU_USER bytes at most
CopyUser:
	move.w	#VXU_USER-2,d0
.c:	move.b	(a0)+,(a1)+
	dbeq	d0,.c
	clr.b	(a1)
	rts

; ToDir - a1 = TO (a drawer) or "" (here) for patterns (a0 kept)
ToDir:	move.l	g_Args+ARG_TO(a4),d0
	bne.s	.t
	lea	SEmpty(pc),a1
	rts
.t:	move.l	d0,a1
	rts

; LocalFor - g_Local = where remote file a0 goes: TO/name if TO is a
; drawer, TO if given, else its name here
LocalFor:
	movem.l	a2,-(sp)
	jsr	BaseName
	move.l	a0,a2
	move.l	g_Args+ARG_TO(a4),d0
	beq.s	.here
	move.l	d0,a0
	bsr	IsDrawer
	beq.s	.name
	move.l	g_Args+ARG_TO(a4),a0
	move.l	a2,a1
	lea	g_Local(a4),a6
	move.l	a6,d0
	jsr	LocalJoin
	bra.s	.x
.name:	move.l	g_Args+ARG_TO(a4),a0
	bra.s	.cp
.here:	move.l	a2,a0
.cp:	lea	g_Local(a4),a1
	jsr	StrCopy
.x:	movem.l	(sp)+,a2
	rts

; TreeLocal - g_Local = the drawer for remote directory a0: TO, or its
; name (here); the login directory: here
TreeLocal:
	move.l	g_Args+ARG_TO(a4),d0
	beq.s	TreeName
	move.l	d0,a0
	lea	g_Local(a4),a1
	jmp	StrCopy

; TreeName - g_Local = the last part of remote path a0 (without its /;
; "" for "." or the login directory)
TreeName:
.name:	lea	g_Local(a4),a1
	move.l	a1,d1
.c:	move.b	(a0)+,d0
	beq.s	.e
	cmp.b	#'/',d0
	bne.s	.p
	tst.b	(a0)
	beq.s	.e
	move.l	d1,a1
	bra.s	.c
.p:	move.b	d0,(a1)+
	bra.s	.c
.e:	clr.b	(a1)
	lea	g_Local(a4),a0
	cmp.b	#'.',(a0)+
	bne.s	.x
	tst.b	(a0)
	bne.s	.x
	clr.b	-(a0)
.x:	rts

; IsDrawer - is a0 a drawer?  Out: d0 = 1 if so
IsDrawer:
	movem.l	d2-d3,-(sp)
	move.l	a0,d1
	moveq	#ACCESS_READ,d2
	DOS	Lock
	move.l	d0,d3
	beq.s	.x
	lea	-fib_SIZEOF-4(sp),sp	; (longword aligned)
	move.l	sp,d2
	addq.l	#3,d2
	and.b	#$fc,d2
	move.l	d3,d1
	DOS	Examine
	move.l	d2,a0
	moveq	#0,d2
	tst.l	d0
	beq.s	.n
	tst.l	fib_DirEntryType(a0)
	smi	d2
	addq.b	#1,d2			; dir: 1
.n:	lea	fib_SIZEOF+4(sp),sp
	move.l	d3,d1
	DOS	UnLock
	move.l	d2,d0
.x:	movem.l	(sp)+,d2-d3
	and.l	#1,d0
	rts

; NoMatch - "Vecto: <a0>: no match"
NoMatch:
	move.l	a0,-(sp)
	lea	SVecto(pc),a0
	jsr	PutStr
	move.l	(sp)+,a0
	jsr	PutStr
	lea	MsgNoMatch(pc),a0
	jsr	PutStr
	bra	CFail

MsgNoMatch:	dc.b	": no match",10,0
SVecto:	dc.b	"Vecto: ",0
	even

; Summary - after a batch of more than one file: how many, how much
Summary:
	tst.l	g_Quiet(a4)
	bne.s	.x
	cmp.l	#1,g_Files(a4)
	bls.s	.x
	move.l	g_Files(a4),d0
	sub.l	g_Failed(a4),d0
	jsr	PutNum
	lea	MsgFiles(pc),a0
	jsr	PutStr
	move.l	g_BatchBytes(a4),d0
	jsr	PutSize
	move.l	g_Failed(a4),d0
	beq.s	.nl
	lea	MsgFailed(pc),a0
	jsr	PutStr
	move.l	g_Failed(a4),d0
	jsr	PutNum
	lea	MsgFailed2(pc),a0
	jsr	PutStr
.nl:	jsr	PutNL
.x:	clr.l	g_Files(a4)
	clr.l	g_Failed(a4)
	clr.l	g_BatchBytes(a4)
	clr.l	g_Break(a4)
	rts

MsgFiles:	dc.b	" files, ",0
MsgFailed:	dc.b	" (",0
MsgFailed2:	dc.b	" failed)",0
	even

;--------------------------------------------------------------------
; CliProg - g_ProgFn: d0 = 0 under way, 1 done, 2 failed
;--------------------------------------------------------------------
CliProg:
	movem.l	d2-d3/a2-a3,-(sp)
	move.l	d0,d2
	move.l	g_Sess(a4),a3
	cmp.l	#2,d2
	beq	.failed
	tst.l	d2
	bne.s	.done
	tst.l	g_Progress(a4)
	beq	.x
	moveq	#13,d0
	jsr	PutChar
	moveq	#0,d0
	bsr	ProgLine
	moveq	#CSI,d0			; (the rest of the line cleared)
	jsr	PutChar
	moveq	#'K',d0
	jsr	PutChar
	jsr	FlushOut
	bra	.x
.done:	tst.l	g_Quiet(a4)
	bne	.x
	tst.l	g_Progress(a4)
	beq.s	.d
	moveq	#13,d0
	jsr	PutChar
.d:	moveq	#1,d0
	bsr	ProgLine
	tst.l	g_Progress(a4)
	beq.s	.d2
	moveq	#CSI,d0
	jsr	PutChar
	moveq	#'K',d0
	jsr	PutChar
.d2:	jsr	PutNL
	bra.s	.x
.failed:
	tst.l	g_Progress(a4)
	beq.s	.f
	moveq	#13,d0
	jsr	PutChar
	moveq	#CSI,d0
	jsr	PutChar
	moveq	#'K',d0
	jsr	PutChar
.f:	move.l	g_ProgName(a4),a0
	jsr	PutError
.x:	movem.l	(sp)+,d2-d3/a2-a3
	rts

; ProgLine - d0 = 0 under way: "name  45%  1.2 MB of 2.7 MB  12.3 KB/s";
; 1 done: "name  2.7 MB  12.3 KB/s" (a3 = the session)
ProgLine:
	movem.l	d2-d3,-(sp)
	move.l	d0,d3
	move.l	g_ProgName(a4),a0
	jsr	PutStr
	lea	SSep(pc),a0
	jsr	PutStr
	tst.l	d3			; done: the size only
	bne.s	.size
	move.l	vxs_Total(a3),d2
	jsr	Percent
	bmi.s	.size
.pct:	jsr	PutNum
	lea	SPct(pc),a0
	jsr	PutStr
	move.l	vxs_Bytes(a3),d0
	jsr	PutSize
	lea	SOf(pc),a0
	jsr	PutStr
	move.l	d2,d0
	jsr	PutSize
	bra.s	.rate
.size:	move.l	vxs_Bytes(a3),d0
	jsr	PutSize
.rate:	lea	SSep(pc),a0
	jsr	PutStr
	jsr	Rate
	jsr	PutSize
	lea	SPerS(pc),a0
	jsr	PutStr
	movem.l	(sp)+,d2-d3
	rts

SSep:	dc.b	"  ",0
SPct:	dc.b	"%  ",0
SOf:	dc.b	" of ",0
SPerS:	dc.b	"/s",0
	even

; ReplyHook - the server's lines, shown when verbose (a1 = line)
ReplyHook:
	move.l	a4,-(sp)
	lea	G,a4
	tst.l	g_Verbose(a4)
	bne.s	.show
	tst.l	g_Echo(a4)		; (not FEAT's list)
	beq.s	.x
	cmp.b	#' ',(a1)
	beq.s	.x
	cmp.b	#'2',(a1)
	bne.s	.show
	cmp.b	#'1',1(a1)
	bne.s	.show
	cmp.b	#'1',2(a1)
	beq.s	.x
.show:	move.l	a1,a0
	jsr	PutStr
	jsr	PutNL
.x:	move.l	(sp)+,a4
	rts

; LineHook - VxList's hook (raw lines): printed
LineHook:
	move.l	a4,-(sp)
	lea	G,a4
	move.l	a1,a0
	jsr	PutStr
	jsr	PutNL
	bsr	CheckBreak
	seq	d0
	and.l	#1,d0
	move.l	(sp)+,a4
	rts

; DoList - list path a0 (or 0) in mode d0, the lines printed.  Out: d0
DoList:	move.l	a2,-(sp)
	move.l	a0,a1
	move.l	g_Sess(a4),a0
	lea	LineHook(pc),a2
	VX	VxList
	move.l	(sp)+,a2
	tst.l	d0
	bne.s	.x
	suba.l	a0,a0
	jsr	PutError
	bra	CFail
.x:	rts

;--------------------------------------------------------------------
; Simple - send "<a0><a1>" (a command and its argument), check the
; reply (2xx or 3xx).  SimpleQuiet: no message.
; Out: d0 = 1 if ok (else the server's words shown, the return code set)
;--------------------------------------------------------------------
Simple:	moveq	#1,d1
	bra.s	Simp
SimpleQuiet:
	moveq	#0,d1
Simp:	movem.l	d2/a2,-(sp)
	move.l	d1,d2
	move.l	a1,a2
	tst.l	d2
	beq.s	.ne
	move.l	g_Chatty(a4),g_Echo(a4)
.ne:
	lea	g_Tmp(a4),a1
	jsr	StrCopy
	move.l	a2,d0
	beq.s	.s
	move.l	a2,a0
	jsr	StrCopy
.s:	move.l	g_Sess(a4),a0
	lea	g_Tmp(a4),a1
	VX	VxCommand
	tst.l	d0
	beq.s	.dead
	cmp.l	#400,d0
	blo.s	.ok
	tst.l	d2
	beq.s	.f
	tst.l	g_Verbose(a4)		; (the reply was shown)
	bne.s	.f
	tst.l	g_Echo(a4)
	bne.s	.f
	lea	SVecto(pc),a0
	jsr	PutStr
	move.l	g_Sess(a4),a0
	lea	vxs_Reply(a0),a0
	jsr	PutStr
	jsr	PutNL
.f:	bsr	CFail
	bra.s	.x
.dead:	tst.l	d2
	beq.s	.f
	suba.l	a0,a0
	jsr	PutError
	bra.s	.f
.ok:	moveq	#1,d0
.x:	clr.l	g_Echo(a4)
	movem.l	(sp)+,d2/a2
	tst.l	d0
	rts

;--------------------------------------------------------------------
; RunCmds - commands separated by ';' (CMD=); the first failure stops
; In:  a0 = the commands
;--------------------------------------------------------------------
RunCmds:
	move.l	a2,-(sp)
	move.l	a0,a2
.l:	tst.b	(a2)
	beq.s	.x
	lea	g_Line(a4),a1
	move.w	#LINE_MAX-2,d1
.c:	move.b	(a2),d0
	beq.s	.e
	addq.l	#1,a2
	cmp.b	#';',d0
	beq.s	.e
	move.b	d0,(a1)+
	dbf	d1,.c
.e:	clr.b	(a1)
	bsr	RunLine
	tst.l	g_QuitReq(a4)
	bne.s	.x
	tst.l	d0
	bne.s	.l
.x:	move.l	(sp)+,a2
	rts

;--------------------------------------------------------------------
; Interactive - read commands until quit or the end of the input; not
; typed (a script), the first failure stops
;--------------------------------------------------------------------
Interactive:
	movem.l	d2-d3,-(sp)
	tst.l	g_Prompt(a4)
	beq.s	.l
	lea	MsgHello(pc),a0
	jsr	PutStr
.l:	tst.l	g_Prompt(a4)
	beq.s	.r
	lea	SPrompt(pc),a0
	jsr	PutStr
	jsr	FlushOut
.r:	move.l	g_StdIn(a4),d1
	lea	g_Line(a4),a0
	move.l	a0,d2
	move.l	#LINE_MAX,d3
	DOS	FGets
	tst.l	d0
	beq.s	.x
	lea	g_Line(a4),a0		; without the line end
.e:	move.b	(a0)+,d0
	beq.s	.run
	cmp.b	#10,d0
	beq.s	.cut
	cmp.b	#13,d0
	bne.s	.e
.cut:	clr.b	-(a0)
.run:	clr.l	g_Break(a4)
	moveq	#0,d0			; (Ctrl-C typed meanwhile: forgotten)
	move.l	#SIGBREAKF_CTRL_C,d1
	EXEC	SetSignal
	bsr	RunLine
	tst.l	g_QuitReq(a4)
	bne.s	.x
	tst.l	d0
	bne.s	.l
	tst.l	g_Script(a4)
	beq.s	.l
.x:	movem.l	(sp)+,d2-d3
	rts

MsgHello:	dc.b	"Vecto "
		VERSION_STR
		dc.b	" - type help for the commands",10,0
SPrompt:	dc.b	"Vecto> ",0
	even

;--------------------------------------------------------------------
; RunLine - run the command in g_Line
; Out: d0 = 1 if ok (or empty), 0 if it failed
;--------------------------------------------------------------------
RunLine:
	movem.l	d2/a2,-(sp)
	lea	g_Line(a4),a0		; as typed, for quote/site/!
	lea	g_Raw(a4),a1
	jsr	StrCopy
	bsr	Words
	tst.l	g_Argc(a4)
	beq.s	.ok
	move.l	g_Argv(a4),a2		; the command
	cmp.b	#'!',(a2)		; "!cmd": a Shell command
	bne.s	.find
	lea	CmdShell(pc),a0
	bra.s	.run
.find:	lea	Cmds(pc),a1
.t:	move.w	(a1)+,d2		; the handler's offset
	beq.s	.unknown
	move.l	a1,-(sp)
	move.l	a2,a0
	jsr	StrICmp
	move.l	(sp)+,a1
	beq.s	.hit
.n:	tst.b	(a1)+
	bne.s	.n
	move.l	a1,d0
	addq.l	#1,d0
	and.b	#$fe,d0
	move.l	d0,a1
	bra.s	.t
.hit:	lea	Cmds(pc),a0
	add.w	d2,a0
.run:	jsr	(a0)
	tst.l	d0
	bne.s	.ok
	bsr	CFail
	bra.s	.x
.unknown:
	lea	MsgUnknown(pc),a0
	jsr	PutStr
	move.l	a2,a0
	jsr	PutStr
	lea	MsgUnknown2(pc),a0
	jsr	PutStr
	bsr	CFail
	bra.s	.x
.ok:	moveq	#1,d0
.x:	movem.l	(sp)+,d2/a2
	rts

MsgUnknown:	dc.b	"Unknown command: ",0
MsgUnknown2:	dc.b	" (help lists them)",10,0
	even

; Words - g_Line into words (g_Argc, g_Argv; "quoted words"); g_Rest =
; what follows the first word in g_Raw
Words:	movem.l	d2/a2-a3,-(sp)
	lea	g_Line(a4),a0
	lea	g_Argv(a4),a1
	moveq	#0,d2
.w:	move.b	(a0),d0			; blanks
	beq.s	.x
	cmp.b	#' ',d0
	beq.s	.b
	cmp.b	#9,d0
	bne.s	.word
.b:	addq.l	#1,a0
	bra.s	.w
.word:	cmp.l	#1,d2			; (the rest of the line, as typed)
	bne.s	.nr
	move.l	a0,d0
	lea	g_Line(a4),a2
	sub.l	a2,d0
	lea	g_Raw(a4),a2
	add.l	d0,a2
	move.l	a2,g_Rest(a4)
.nr:	cmp.l	#ARGV_MAX,d2
	beq.s	.x
	cmp.b	#'"',(a0)
	bne.s	.plain
	addq.l	#1,a0
	move.l	a0,(a1)+
	addq.l	#1,d2
.q:	move.b	(a0)+,d0
	beq.s	.x
	cmp.b	#'"',d0
	bne.s	.q
	clr.b	-1(a0)
	bra.s	.w
.plain:	move.l	a0,(a1)+
	addq.l	#1,d2
.p:	move.b	(a0)+,d0
	beq.s	.x
	cmp.b	#' ',d0
	beq.s	.pe
	cmp.b	#9,d0
	bne.s	.p
.pe:	clr.b	-1(a0)
	bra.s	.w
.x:	move.l	d2,g_Argc(a4)
	cmp.l	#1,d2
	bhi.s	.r
	lea	SEmpty(pc),a0
	move.l	a0,g_Rest(a4)
.r:	movem.l	(sp)+,d2/a2-a3
	rts

;--------------------------------------------------------------------
; The commands.  Each: Out: d0 = 1 if ok (else a message shown)
;--------------------------------------------------------------------
CMD	MACRO
	dc.w	\2-Cmds
	dc.b	\1,0
	even
	ENDM

Cmds:	CMD	"open",CmdOpen
	CMD	"close",CmdClose
	CMD	"disconnect",CmdClose
	CMD	"quit",CmdQuit
	CMD	"bye",CmdQuit
	CMD	"exit",CmdQuit
	CMD	"user",CmdUser
	CMD	"ls",CmdLs
	CMD	"dir",CmdLs
	CMD	"nls",CmdNls
	CMD	"cd",CmdCd
	CMD	"cwd",CmdCd
	CMD	"cdup",CmdCdup
	CMD	"..",CmdCdup
	CMD	"pwd",CmdPwd
	CMD	"lcd",CmdLcd
	CMD	"lls",CmdLls
	CMD	"get",CmdGet
	CMD	"recv",CmdGet
	CMD	"reget",CmdReget
	CMD	"mget",CmdMget
	CMD	"mirror",CmdMirror
	CMD	"getdir",CmdMirror
	CMD	"put",CmdPut
	CMD	"send",CmdPut
	CMD	"reput",CmdReput
	CMD	"mput",CmdMput
	CMD	"putdir",CmdPutdir
	CMD	"delete",CmdDelete
	CMD	"del",CmdDelete
	CMD	"rm",CmdDelete
	CMD	"mkdir",CmdMkdir
	CMD	"rmdir",CmdRmdir
	CMD	"rename",CmdRename
	CMD	"size",CmdSize
	CMD	"binary",CmdBinary
	CMD	"bin",CmdBinary
	CMD	"ascii",CmdAscii
	CMD	"passive",CmdPassive
	CMD	"active",CmdActive
	CMD	"verbose",CmdVerbose
	CMD	"quote",CmdQuote
	CMD	"site",CmdSite
	CMD	"status",CmdStatus
	CMD	"help",CmdHelp
	CMD	"?",CmdHelp
	dc.w	0

; Need - a connection, and d0 arguments at least (after the command).
; A connection the server closed meanwhile (an idle timeout) is made
; again (Revive).
; Out: d0 = 1 if so (else a message, d0 = 0)
Need:	cmp.l	g_Argc(a4),d0
	bhs.s	.usage
	lea	g_RPath(a4),a0
	jsr	Revive
	bne.s	.x
	tst.l	g_Linked(a4)
	beq.s	.noconn
	suba.l	a0,a0
	jsr	PutError
	moveq	#0,d0
.x:	rts
.usage:	lea	MsgArgs(pc),a0
	bra.s	.m
.noconn:
	lea	MsgNotConn(pc),a0
.m:	jsr	PutStr
	moveq	#0,d0
	rts

; CliSay - g_SayFn: line a0 (not with QUIET)
CliSay:	tst.l	g_Quiet(a4)
	bne.s	.x
	jsr	PutStr
	jsr	PutNL
	jsr	FlushOut
.x:	rts

; Where - after a directory change: the directory (PWD) into g_RPath,
; for Revive.  Out: d0 = 1
Where:	clr.b	g_RPath(a4)
	move.l	g_Sess(a4),a0
	VX	VxPwd
	tst.l	d0
	beq.s	.x
	move.l	d0,a0
	lea	g_RPath(a4),a1
	jsr	StrCopy
.x:	moveq	#1,d0
	rts

; NeedArgs - d0 arguments at least (no connection needed)
NeedArgs:
	cmp.l	g_Argc(a4),d0
	bhs.s	.usage
	moveq	#1,d0
	rts
.usage:	lea	MsgArgs(pc),a0
	jsr	PutStr
	moveq	#0,d0
	rts

MsgArgs:	dc.b	"Missing argument (help lists the commands)",10,0
MsgNotConn:	dc.b	"Not connected (open a server first)",10,0
	even

CmdOpen:
	moveq	#1,d0
	bsr	NeedArgs
	beq.s	.x
	move.l	g_Argv+4(a4),a0
	lea	g_Url(a4),a1
	VX	VxParseUrl
	tst.l	d0
	bne.s	.ok
	lea	MsgBadUrl(pc),a0
	jsr	PutStr
	moveq	#0,d0
	rts
.ok:	cmp.l	#3,g_Argc(a4)		; "open host port"
	blo.s	.go
	move.l	g_Argv+8(a4),a0
	bsr	Num
	beq.s	.go
	move.l	d0,g_Url+vxu_Port(a4)
.go:	moveq	#1,d0
	bra	OpenUrl
.x:	rts

; Num - a0 = decimal number.  Out: d0 = it, 0 if not a number
Num:	moveq	#0,d0
	moveq	#0,d1
.l:	move.b	(a0)+,d1
	beq.s	.x
	sub.b	#'0',d1
	cmp.b	#9,d1
	bhi.s	.no
	mulu.w	#10,d0
	add.l	d1,d0
	bra.s	.l
.no:	moveq	#0,d0
.x:	tst.l	d0
	rts

CmdClose:
	clr.l	g_Linked(a4)
	move.l	g_Sess(a4),a0
	VX	VxQuit
	moveq	#1,d0
	rts

CmdQuit:
	moveq	#1,d0
	move.l	d0,g_QuitReq(a4)
	rts

CmdUser:
	moveq	#1,d0
	bsr	Need
	beq.s	.x
	move.l	g_Argv+4(a4),a0
	lea	g_Url+vxu_User(a4),a1
	bsr	CopyUser
	clr.b	g_Url+vxu_Pass(a4)
	cmp.l	#3,g_Argc(a4)
	blo.s	.ask
	move.l	g_Argv+8(a4),a0
	lea	g_Url+vxu_Pass(a4),a1
	bsr	CopyUser
	bra.s	.login
.ask:	lea	g_Url+vxu_Pass(a4),a0
	bsr	ReadPassword
.login:	move.l	a2,-(sp)
	move.l	g_Sess(a4),a0
	lea	g_Url+vxu_User(a4),a1
	lea	g_Url+vxu_Pass(a4),a2
	VX	VxLogin
	move.l	(sp)+,a2
	tst.l	d0
	bne.s	.x
	suba.l	a0,a0
	jsr	PutError
	moveq	#0,d0
.x:	rts

CmdLs:	moveq	#VXL_RAW,d1
	bra.s	Ls
CmdNls:	moveq	#VXL_NAMES,d1
Ls:	move.l	d1,-(sp)
	moveq	#0,d0
	bsr	Need
	move.l	(sp)+,d1
	tst.l	d0
	beq.s	.x
	suba.l	a0,a0
	cmp.l	#2,g_Argc(a4)
	blo.s	.l
	move.l	g_Rest(a4),a0		; (all of it: "ls -l pub")
.l:	move.l	d1,d0
	bra	DoList
.x:	rts

CmdCd:	moveq	#1,d0
	bsr	Need
	beq.s	.x
	lea	SCwd(pc),a0
	move.l	g_Argv+4(a4),a1
	bsr	Simple
	bne	Where
.x:	rts

CmdCdup:
	moveq	#0,d0
	bsr	Need
	beq.s	.x
	lea	SCdup(pc),a0
	suba.l	a1,a1
	bsr	Simple
	bne	Where
.x:	rts

CmdPwd:	moveq	#0,d0
	bsr	Need
	beq.s	.x
	move.l	g_Sess(a4),a0
	VX	VxPwd
	tst.l	d0
	beq.s	.f
	move.l	d0,a0
	jsr	PutStr
	jsr	PutNL
	moveq	#1,d0
.x:	rts
.f:	suba.l	a0,a0
	jsr	PutError
	moveq	#0,d0
	rts

CmdLcd:	movem.l	d2-d3,-(sp)
	cmp.l	#2,g_Argc(a4)
	blo.s	.show
	move.l	g_Argv+4(a4),d1
	moveq	#ACCESS_READ,d2
	DOS	Lock
	tst.l	d0
	beq.s	.err
	move.l	d0,d1
	DOS	CurrentDir
	cmp.l	g_OrigDir(a4),d0	; (the Shell's stays)
	beq.s	.show
	move.l	d0,d1
	DOS	UnLock
.show:	lea	MsgLocal(pc),a0
	jsr	PutStr
	moveq	#0,d1			; (the current drawer's lock)
	DOS	CurrentDir
	move.l	d0,d1
	move.l	d0,-(sp)
	DOS	CurrentDir
	move.l	(sp)+,d1
	lea	g_Tmp(a4),a0
	move.l	a0,d2
	move.l	#PATH_MAX,d3
	DOS	NameFromLock
	lea	g_Tmp(a4),a0
	jsr	PutStr
	jsr	PutNL
	moveq	#1,d0
	bra.s	.x
.err:	lea	MsgNoDrawer(pc),a0
	jsr	PutStr
	move.l	g_Argv+4(a4),a0
	jsr	PutStr
	jsr	PutNL
	moveq	#0,d0
.x:	movem.l	(sp)+,d2-d3
	rts

MsgLocal:	dc.b	"Local drawer: ",0
MsgNoDrawer:	dc.b	"No such drawer: ",0
	even

CmdLls:	movem.l	d2-d3/a2-a3,-(sp)
	lea	SEmpty(pc),a0
	cmp.l	#2,g_Argc(a4)
	blo.s	.r
	move.l	g_Argv+4(a4),a0
.r:	jsr	ReadLocalDir
	move.l	d0,d2
	beq.s	.err
	move.l	d0,a0
	jsr	DirIndex
	move.l	d0,d3
	beq.s	.free
	move.l	d0,a2
.l:	move.l	(a2)+,d0
	beq.s	.end
	move.l	d0,a3
	lea	-24(sp),sp		; "     12.3 KB  name"
	move.l	sp,a0
	cmp.b	#VXE_FILE,dr_Type(a3)
	beq.s	.f
	lea	SDrawer(pc),a1
.dc:	move.b	(a1)+,(a0)+
	bne.s	.dc
	bra.s	.p
.f:	move.l	dr_Size(a3),d0
	jsr	FmtSize
.p:	move.l	sp,a0
	moveq	#10,d0
	jsr	PutPad
	lea	24(sp),sp
	lea	SSep(pc),a0
	jsr	PutStr
	lea	dr_Name(a3),a0
	jsr	PutStr
	jsr	PutNL
	bra.s	.l
.end:	move.l	d3,a1
	EXEC	FreeVec
.free:	move.l	d2,a0
	jsr	FreeDir
	moveq	#1,d0
	bra.s	.x
.err:	lea	MsgNoDrawer(pc),a0
	jsr	PutStr
	jsr	PutNL
	moveq	#0,d0
.x:	movem.l	(sp)+,d2-d3/a2-a3
	rts

SDrawer:	dc.b	"(drawer)",0
	even

CmdReget:
	moveq	#1,d0
	move.l	d0,g_Resume(a4)
	bsr.s	CmdGet
	clr.l	g_Resume(a4)
	tst.l	d0
	rts

CmdGet:	moveq	#1,d0
	bsr	Need
	beq.s	.x
	move.l	g_Argv+4(a4),a0
	jsr	IsPattern
	bne.s	.pat
	move.l	g_Argv+4(a4),a0		; the local name: given or its own
	jsr	BaseName
	cmp.l	#3,g_Argc(a4)
	blo.s	.n
	move.l	g_Argv+8(a4),a0
.n:	lea	g_Local(a4),a1
	jsr	StrCopy
	move.l	g_Argv+4(a4),a0
	lea	g_Local(a4),a1
	jmp	GetFile
.pat:	move.l	g_Argv+4(a4),a0
	lea	SEmpty(pc),a1
	moveq	#0,d0
	bra	Batch
.x:	rts

; Batch - GetPattern a0 into a1 (d0 = trees), then the summary.
; Out: d0 = 1 if all went well
Batch:	clr.l	g_Files(a4)
	clr.l	g_Failed(a4)
	clr.l	g_BatchBytes(a4)
	jsr	GetPattern
BatchEnd:
	tst.l	g_Files(a4)
	bne.s	.some
	tst.l	g_Failed(a4)
	bne.s	.some
	lea	MsgNoFile(pc),a0
	jsr	PutStr
.some:	move.l	g_Failed(a4),-(sp)
	bsr	Summary
	move.l	(sp)+,d0
	seq	d0
	and.l	#1,d0
	rts

MsgNoFile:	dc.b	"No files matched",10,0
	even

CmdMget:
	move.l	a2,-(sp)
	moveq	#1,d0
	bsr	Need
	beq.s	.x
	clr.l	g_Files(a4)
	clr.l	g_Failed(a4)
	clr.l	g_BatchBytes(a4)
	lea	g_Argv+4(a4),a2
	move.l	g_Argc(a4),d0
	subq.l	#1,d0
	move.l	d0,-(sp)
.l:	move.l	(a2)+,a0
	lea	SEmpty(pc),a1
	moveq	#0,d0
	jsr	GetPattern
	jsr	CheckBreak
	bne.s	.e
	subq.l	#1,(sp)
	bne.s	.l
.e:	addq.l	#4,sp
	bsr	BatchEnd
.x:	move.l	(sp)+,a2
	rts

CmdMirror:
	moveq	#1,d0
	bsr	Need
	beq.s	.x
	clr.l	g_Files(a4)
	clr.l	g_Failed(a4)
	clr.l	g_BatchBytes(a4)
	move.l	g_Argv+4(a4),a0		; into the drawer given, or one
	cmp.l	#3,g_Argc(a4)		; named after it
	blo.s	.n
	move.l	g_Argv+8(a4),a0
	lea	g_Local(a4),a1
	jsr	StrCopy
	bra.s	.go
.n:	bsr	TreeName
.go:	move.l	g_Argv+4(a4),a0
	lea	g_Local(a4),a1
	jsr	GetTree
	bra	BatchEnd
.x:	rts

CmdReput:
	moveq	#1,d0
	move.l	d0,g_Resume(a4)
	bsr.s	CmdPut
	clr.l	g_Resume(a4)
	tst.l	d0
	rts

CmdPut:	moveq	#1,d0
	bsr	Need
	beq.s	.x
	move.l	g_Argv+4(a4),a0
	jsr	IsPattern
	bne.s	.pat
	move.l	g_Argv+4(a4),a0		; the remote name: given or its own
	jsr	BaseName
	cmp.l	#3,g_Argc(a4)
	blo.s	.n
	move.l	g_Argv+8(a4),a0
.n:	lea	g_Remote(a4),a1
	jsr	StrCopy
	move.l	g_Argv+4(a4),a0
	lea	g_Remote(a4),a1
	jmp	PutFile
.pat:	clr.l	g_Files(a4)
	clr.l	g_Failed(a4)
	clr.l	g_BatchBytes(a4)
	move.l	g_Argv+4(a4),a0
	lea	SEmpty(pc),a1
	moveq	#0,d0
	jsr	PutPattern
	bra	BatchEnd
.x:	rts

CmdMput:
	move.l	a2,-(sp)
	moveq	#1,d0
	bsr	Need
	beq.s	.x
	clr.l	g_Files(a4)
	clr.l	g_Failed(a4)
	clr.l	g_BatchBytes(a4)
	lea	g_Argv+4(a4),a2
	move.l	g_Argc(a4),d0
	subq.l	#1,d0
	move.l	d0,-(sp)
.l:	move.l	(a2)+,a0
	lea	SEmpty(pc),a1
	moveq	#0,d0
	jsr	PutPattern
	jsr	CheckBreak
	bne.s	.e
	subq.l	#1,(sp)
	bne.s	.l
.e:	addq.l	#4,sp
	bsr	BatchEnd
.x:	move.l	(sp)+,a2
	rts

CmdPutdir:
	moveq	#1,d0
	bsr	Need
	beq.s	.x
	clr.l	g_Files(a4)
	clr.l	g_Failed(a4)
	clr.l	g_BatchBytes(a4)
	move.l	g_Argv+4(a4),a0		; into the directory given, or one
	jsr	BaseName		; named after the drawer
	cmp.l	#3,g_Argc(a4)
	blo.s	.n
	move.l	g_Argv+8(a4),a0
.n:	lea	g_Remote(a4),a1
	jsr	StrCopy
	move.l	g_Argv+4(a4),a0
	lea	g_Remote(a4),a1
	jsr	PutTree
	bra	BatchEnd
.x:	rts

CmdDelete:
	lea	SDele(pc),a0
	bra.s	OneArg
CmdMkdir:
	lea	SMkd(pc),a0
	bra.s	OneArg
CmdRmdir:
	lea	SRmd(pc),a0
OneArg:	move.l	a0,-(sp)
	moveq	#1,d0
	bsr	Need
	move.l	(sp)+,a0
	beq.s	.x
	move.l	g_Argv+4(a4),a1
	bra	Simple
.x:	rts

CmdRename:
	moveq	#2,d0
	bsr	Need
	beq.s	.x
	lea	SRnfr(pc),a0
	move.l	g_Argv+4(a4),a1
	bsr	Simple
	beq.s	.x
	lea	SRnto(pc),a0
	move.l	g_Argv+8(a4),a1
	bra	Simple
.x:	rts

CmdSize:
	moveq	#1,d0
	bsr	Need
	beq.s	.x
	move.l	g_Sess(a4),a0
	move.l	g_Argv+4(a4),a1
	VX	VxSize
	cmp.l	#-1,d0
	beq.s	.f
	move.l	d0,-(sp)
	jsr	PutNum
	lea	MsgBytes(pc),a0
	jsr	PutStr
	move.l	(sp)+,d0
	jsr	PutSize
	lea	MsgBytes2(pc),a0
	jsr	PutStr
	moveq	#1,d0
.x:	rts
.f:	lea	MsgNoSize(pc),a0
	jsr	PutStr
	moveq	#0,d0
	rts

MsgBytes:	dc.b	" bytes (",0
MsgBytes2:	dc.b	")",10,0
MsgNoSize:	dc.b	"Size not known",10,0
	even

CmdBinary:
	move.l	g_Sess(a4),a0
	bclr	#VXB_ASCII,vxs_Flags+3(a0)
	lea	MsgBinary(pc),a0
	bra.s	Say
CmdAscii:
	move.l	g_Sess(a4),a0
	bset	#VXB_ASCII,vxs_Flags+3(a0)
	lea	MsgAscii(pc),a0
	bra.s	Say
CmdPassive:
	move.l	g_Sess(a4),a0
	bclr	#VXB_ACTIVE,vxs_Flags+3(a0)
	lea	MsgPassive(pc),a0
	bra.s	Say
CmdActive:
	move.l	g_Sess(a4),a0
	bset	#VXB_ACTIVE,vxs_Flags+3(a0)
	lea	MsgActive(pc),a0
	bra.s	Say
CmdVerbose:
	not.l	g_Verbose(a4)
	lea	MsgVerbOn(pc),a0
	tst.l	g_Verbose(a4)
	bne.s	Say
	lea	MsgVerbOff(pc),a0
Say:	jsr	PutStr
	moveq	#1,d0
	rts

MsgBinary:	dc.b	"Binary transfers",10,0
MsgAscii:	dc.b	"ASCII transfers (line ends converted)",10,0
MsgPassive:	dc.b	"Passive mode (PASV)",10,0
MsgActive:	dc.b	"Active mode (PORT)",10,0
MsgVerbOn:	dc.b	"The server's replies are shown",10,0
MsgVerbOff:	dc.b	"The server's replies are not shown",10,0
	even

CmdQuote:
	moveq	#1,d0
	bsr	Need
	beq.s	.x
	move.l	g_Rest(a4),a0
	suba.l	a1,a1
	bra	Simple
.x:	rts

CmdSite:
	moveq	#1,d0
	bsr	Need
	beq.s	.x
	lea	SSite(pc),a0
	move.l	g_Rest(a4),a1
	bra	Simple
.x:	rts

CmdShell:
	movem.l	d2-d3,-(sp)
	lea	g_Raw(a4),a0		; after the '!'
.s:	cmp.b	#'!',(a0)+
	bne.s	.s
	move.l	a0,-(sp)
	jsr	FlushOut		; (it changes d1)
	move.l	(sp)+,d1
	moveq	#0,d2
	move.l	g_StdOut(a4),d3
	DOS	Execute
	movem.l	(sp)+,d2-d3
	moveq	#1,d0
	rts

CmdStatus:
	move.l	a2,-(sp)
	move.l	g_Sess(a4),a2
	tst.l	vxs_Connected(a2)
	bne.s	.c
	lea	MsgNotConn(pc),a0
	jsr	PutStr
	bra.s	.m
.c:	lea	MsgConnTo(pc),a0
	jsr	PutStr
	lea	vxs_Host(a2),a0
	jsr	PutStr
	moveq	#':',d0
	jsr	PutChar
	move.l	vxs_Port(a2),d0
	jsr	PutNum
	jsr	PutNL
.m:	lea	MsgBinary(pc),a0
	btst	#VXB_ASCII,vxs_Flags+3(a2)
	beq.s	.t
	lea	MsgAscii(pc),a0
.t:	jsr	PutStr
	lea	MsgPassive(pc),a0
	btst	#VXB_ACTIVE,vxs_Flags+3(a2)
	beq.s	.a
	lea	MsgActive(pc),a0
.a:	jsr	PutStr
	move.l	(sp)+,a2
	moveq	#1,d0
	rts

MsgConnTo:	dc.b	"Connected to ",0
	even

CmdHelp:
	lea	MsgHelp(pc),a0
	jsr	PutStr
	moveq	#1,d0
	rts

MsgHelp:
	dc.b	"open HOST|URL [PORT]   connect (anonymous unless the URL has a user)",10
	dc.b	"user NAME [PASSWORD]   log in as NAME",10
	dc.b	"close, quit            disconnect; leave Vecto",10
	dc.b	"ls [PATH], nls [PATH]  list a directory (long, names only)",10
	dc.b	"cd DIR, cdup, pwd      change, go up, show the remote directory",10
	dc.b	"lcd [DRAWER], lls      change, list the local drawer",10
	dc.b	"get FILE [LOCAL]       fetch a file (reget: resume)",10
	dc.b	"mget PATTERN...        fetch the files matching (#? or *)",10
	dc.b	"mirror DIR [DRAWER]    fetch a directory and all in it",10
	dc.b	"put FILE [REMOTE]      send a file (reput: resume)",10
	dc.b	"mput PATTERN...        send the files matching",10
	dc.b	"putdir DRAWER [DIR]    send a drawer and all in it",10
	dc.b	"delete, mkdir, rmdir   remove a file, make, remove a directory",10
	dc.b	"rename FROM TO, size   rename; the size of a file",10
	dc.b	"binary, ascii          the transfer type",10
	dc.b	"passive, active        PASV or PORT data connections",10
	dc.b	"verbose                show the server's replies or not",10
	dc.b	"quote LINE, site ARGS  send a raw command, a SITE command",10
	dc.b	"status, !COMMAND       the connection; run a Shell command",10
	dc.b	0

SCwd:	dc.b	"CWD ",0
SCdup:	dc.b	"CDUP",0
SDele:	dc.b	"DELE ",0
SMkd:	dc.b	"MKD ",0
SRmd:	dc.b	"RMD ",0
SRnfr:	dc.b	"RNFR ",0
SRnto:	dc.b	"RNTO ",0
SSite:	dc.b	"SITE ",0
SEmpty:	dc.b	0
	even
