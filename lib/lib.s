;
; lib.s - vectro.library: the resident tag, opening and closing, the
;         function table and the entry points (they set a4 = the
;         session and keep the caller's registers)
;

	include	"vxlib.i"

	xref	SesConnect,SesLogin,SesCommand,SesQuit,SesClose
	xref	DataList,DataRetr,DataStor,DataGetFile,DataPutFile
	xref	SesSize,SesPwd,SesTime
	xref	ParseLine,ParseUrl,ErrorText,NowSeconds

	section	code,code

; run as a program: do nothing
	moveq	#-1,d0
	rts

RomTag:	dc.w	RTC_MATCHWORD
	dc.l	RomTag
	dc.l	EndCode
	dc.b	RTF_AUTOINIT
	dc.b	VX_VERSION
	dc.b	NT_LIBRARY
	dc.b	0
	dc.l	LibName
	dc.l	IdString
	dc.l	InitTable

LibName:	VECTRONAME
IdString:	dc.b	"vectro.library "
	VERSION_STR
	dc.b	" ("
	VERSION_DATE
	dc.b	")",13,10,0
	dc.b	"$VER: vectro.library "
	VERSION_STR
	dc.b	" ("
	VERSION_DATE
	dc.b	")",0
DosName:	dc.b	"dos.library",0
SockName:	dc.b	"bsdsocket.library",0
	even

InitTable:
	dc.l	VB_SIZEOF
	dc.l	FuncTable
	dc.l	0
	dc.l	LibInit

FuncTable:
	dc.w	-1
	dc.w	LibOpen-FuncTable
	dc.w	LibClose-FuncTable
	dc.w	LibExpunge-FuncTable
	dc.w	LibNull-FuncTable
	dc.w	LVxNewSession-FuncTable
	dc.w	LVxFreeSession-FuncTable
	dc.w	LVxConnect-FuncTable
	dc.w	LVxLogin-FuncTable
	dc.w	LVxCommand-FuncTable
	dc.w	LVxQuit-FuncTable
	dc.w	LVxList-FuncTable
	dc.w	LVxRetr-FuncTable
	dc.w	LVxStor-FuncTable
	dc.w	LVxParseLine-FuncTable
	dc.w	LVxParseUrl-FuncTable
	dc.w	LVxErrorText-FuncTable
	dc.w	LVxGetFile-FuncTable
	dc.w	LVxPutFile-FuncTable
	dc.w	LVxSize-FuncTable
	dc.w	LVxPwd-FuncTable
	dc.w	LVxTime-FuncTable
	dc.w	-1

;--------------------------------------------------------------------
; LibInit - d0 = the library base, a0 = the segment list, a6 = SysBase
;--------------------------------------------------------------------
LibInit:
	movem.l	a2/a5,-(sp)
	move.l	d0,a5
	move.l	a6,vb_SysBase(a5)
	move.l	a0,vb_SegList(a5)
	move.b	#NT_LIBRARY,LN_TYPE(a5)
	lea	LibName(pc),a0
	move.l	a0,LN_NAME(a5)
	move.b	#LIBF_SUMUSED!LIBF_CHANGED,LIB_FLAGS(a5)
	move.w	#VX_VERSION,LIB_VERSION(a5)
	move.w	#VX_REVISION,LIB_REVISION(a5)
	lea	IdString(pc),a0
	move.l	a0,LIB_IDSTRING(a5)
	lea	DosName(pc),a1
	moveq	#37,d0
	jsr	_LVOOpenLibrary(a6)
	move.l	d0,vb_DOSBase(a5)
	bne.s	.ok
	moveq	#0,d0			; (the library is not added: free it)
	move.l	a5,a1
	move.w	LIB_NEGSIZE(a5),d0
	sub.l	d0,a1
	add.w	LIB_POSSIZE(a5),d0
	jsr	_LVOFreeMem(a6)
	moveq	#0,d0
	bra.s	.x
.ok:	move.l	a5,d0
.x:	movem.l	(sp)+,a2/a5
	rts

LibOpen:
	addq.w	#1,LIB_OPENCNT(a6)
	bclr	#LIBB_DELEXP,LIB_FLAGS(a6)
	move.l	a6,d0
	rts

LibClose:
	moveq	#0,d0
	subq.w	#1,LIB_OPENCNT(a6)
	bne.s	.x
	btst	#LIBB_DELEXP,LIB_FLAGS(a6)
	bne.s	LibExpunge
.x:	rts

LibExpunge:
	tst.w	LIB_OPENCNT(a6)
	beq.s	.go
	bset	#LIBB_DELEXP,LIB_FLAGS(a6)
	moveq	#0,d0
	rts
.go:	movem.l	d2/a5-a6,-(sp)
	move.l	a6,a5
	move.l	vb_SegList(a5),d2
	move.l	a5,a1
	move.l	vb_SysBase(a5),a6
	jsr	_LVORemove(a6)
	move.l	vb_DOSBase(a5),a1
	jsr	_LVOCloseLibrary(a6)
	moveq	#0,d0
	move.l	a5,a1
	move.w	LIB_NEGSIZE(a5),d0
	sub.l	d0,a1
	add.w	LIB_POSSIZE(a5),d0
	jsr	_LVOFreeMem(a6)
	move.l	d2,d0
	movem.l	(sp)+,d2/a5-a6
	rts

LibNull:
	moveq	#0,d0
	rts

;--------------------------------------------------------------------
; Entry points
;--------------------------------------------------------------------
; VXENTRY routine: a4 = the session (a0), the caller's registers kept
VXENTRY	MACRO
	movem.l	d2-d7/a2-a6,-(sp)
	move.l	a0,a4
	jsr	\1
	movem.l	(sp)+,d2-d7/a2-a6
	tst.l	d0
	rts
	ENDM

; VxNewSession(d0 = SocketBase or 0) -> d0 = session or 0
LVxNewSession:
	movem.l	d2/a4-a6,-(sp)
	move.l	a6,a5
	move.l	d0,d2
	move.l	#VXS_SIZEOF,d0
	move.l	#MEMF_ANY!MEMF_CLEAR,d1
	move.l	vb_SysBase(a5),a6
	jsr	_LVOAllocVec(a6)
	tst.l	d0
	beq.s	.x
	move.l	d0,a4
	move.l	vb_SysBase(a5),vxs_SysBase(a4)
	move.l	vb_DOSBase(a5),vxs_DOSBase(a4)
	moveq	#-1,d0
	move.l	d0,vxs_Ctrl(a4)
	move.l	d0,vxs_Data(a4)
	move.l	d0,vxs_Listen(a4)
	move.l	d0,vxs_Total(a4)
	moveq	#DEF_TIMEOUT,d0
	move.l	d0,vxs_Timeout(a4)
	move.l	d2,vxs_SocketBase(a4)
	bne.s	.ok
	lea	SockName(pc),a1
	moveq	#4,d0
	jsr	_LVOOpenLibrary(a6)
	move.l	d0,vxs_SocketBase(a4)
	beq.s	.fail
	moveq	#1,d0
	move.l	d0,vxs_OwnSock(a4)
.ok:	move.l	a4,d0
.x:	movem.l	(sp)+,d2/a4-a6
	rts
.fail:	move.l	a4,a1
	jsr	_LVOFreeVec(a6)
	moveq	#0,d0
	bra.s	.x

; VxFreeSession(a0 = session or 0)
LVxFreeSession:
	move.l	a0,d0
	beq.s	.x
	movem.l	d2-d7/a2-a6,-(sp)
	move.l	a0,a4
	jsr	SesClose
	move.l	vxs_DBuf(a4),d0
	beq.s	.nb
	move.l	d0,a1
	EXEC	FreeVec
.nb:	tst.l	vxs_OwnSock(a4)
	beq.s	.ns
	move.l	vxs_SocketBase(a4),a1
	EXEC	CloseLibrary
.ns:	move.l	a4,a1
	EXEC	FreeVec
	movem.l	(sp)+,d2-d7/a2-a6
.x:	rts

LVxConnect:	VXENTRY	SesConnect
LVxLogin:	VXENTRY	SesLogin
LVxCommand:	VXENTRY	SesCommand
LVxQuit:	VXENTRY	SesQuit
LVxList:	VXENTRY	DataList
LVxRetr:	VXENTRY	DataRetr
LVxStor:	VXENTRY	DataStor
LVxGetFile:	VXENTRY	DataGetFile
LVxPutFile:	VXENTRY	DataPutFile
LVxSize:	VXENTRY	SesSize
LVxPwd:	VXENTRY	SesPwd
LVxTime:	VXENTRY	SesTime

; VxParseLine(a0 = line, a1 = VxEntry) -> d0 = 1 if parsed
LVxParseLine:
	movem.l	d2-d7/a2-a6,-(sp)
	movem.l	a0-a1,-(sp)
	move.l	vb_DOSBase(a6),a0
	jsr	NowSeconds
	movem.l	(sp)+,a0-a1
	jsr	ParseLine
	movem.l	(sp)+,d2-d7/a2-a6
	tst.l	d0
	rts

; VxParseUrl(a0 = URL, a1 = VxUrl) -> d0 = 1 if ok
LVxParseUrl:
	movem.l	d2-d7/a2-a6,-(sp)
	jsr	ParseUrl
	movem.l	(sp)+,d2-d7/a2-a6
	tst.l	d0
	rts

; VxErrorText(d0 = code) -> d0 = text
LVxErrorText:
	jsr	ErrorText
	move.l	a0,d0
	rts

EndCode:
