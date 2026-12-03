;
; data.s - data connections (PASV, EPSV, PORT) and transfers: listings,
;          files to and from hooks or local files, resuming, ASCII
;

	include	"vxlib.i"

	xdef	DataList,DataRetr,DataStor,DataGetFile,DataPutFile
	xref	Cmd,SendCmd,ReadReply,SetType,SesSize,SesTime,SesClose
	xref	SockConnect,NetListen,NetAccept,WaitSock,SendAll,CloseSock
	xref	ParseNum,ParseLine,NowSeconds,SecsToStamp,Div10

	section	code,code

;--------------------------------------------------------------------
; DataList - list a directory
; In:  a1 = path or 0, d0 = VXL_ mode, a2 = hook
; Out: d0 = 1 if ok
;--------------------------------------------------------------------
DataList:
	move.l	a1,-(sp)
	move.l	d0,vxs_Mode(a4)
	move.l	a2,vxs_Hook(a4)
	clr.l	vxs_LPos(a4)
	clr.l	vxs_Offset(a4)
	moveq	#-1,d1
	move.l	d1,vxs_Total(a4)
	lea	ListSink(pc),a0
	move.l	a0,vxs_Sink(a4)
	move.l	vxs_DOSBase(a4),a0
	jsr	NowSeconds
	move.l	d0,vxs_Now(a4)
	move.l	(sp)+,a1
	move.l	a1,d0			; "" is no argument
	beq.s	.v
	tst.b	(a1)
	bne.s	.v
	suba.l	a1,a1
.v:	lea	CList(pc),a0
	move.l	vxs_Mode(a4),d0
	cmp.l	#VXL_NAMES,d0
	bne.s	.e
	lea	CNlst(pc),a0
.e:	cmp.l	#VXL_ENTRIES,d0
	bne.s	.go
	moveq	#VXC_MLSD,d0
	and.l	vxs_Features(a4),d0
	beq.s	.go
	lea	CMlsd(pc),a0
.go:	moveq	#0,d0
	bra	Xfer

; ListSink - listing data: whole lines to the hook (d0 = 0: the end)
ListSink:
	movem.l	d2/a2,-(sp)
	move.l	a1,a2
	move.l	d0,d2
	bne.s	.l
	tst.l	vxs_LPos(a4)		; the end: a last line without LF
	beq.s	.ok
	bsr.s	ListLine
	bra.s	.x
.l:	subq.l	#1,d2
	bmi.s	.ok
	move.b	(a2)+,d0
	cmp.b	#10,d0
	beq.s	.eol
	cmp.b	#13,d0
	beq.s	.l
	move.l	vxs_LPos(a4),d1
	cmp.l	#LINE_MAX-1,d1
	bhs.s	.l
	lea	vxs_LBuf(a4),a0
	move.b	d0,(a0,d1.l)
	addq.l	#1,vxs_LPos(a4)
	bra.s	.l
.eol:	bsr.s	ListLine
	bne.s	.l
	bra.s	.x
.ok:	moveq	#1,d0
.x:	movem.l	(sp)+,d2/a2
	rts

; ListLine - give the line in vxs_LBuf to the hook.  Out: d0 = 0 to stop
ListLine:
	lea	vxs_LBuf(a4),a1
	move.l	vxs_LPos(a4),d0
	clr.b	(a1,d0.l)
	clr.l	vxs_LPos(a4)
	tst.b	(a1)
	beq.s	.ok
	cmp.l	#VXL_ENTRIES,vxs_Mode(a4)
	bne.s	.call
	move.l	a1,a0
	lea	vxs_Entry(a4),a1
	move.l	vxs_Now(a4),d0
	jsr	ParseLine
	beq.s	.ok
	lea	vxs_Entry(a4),a1
.call:	move.l	vxs_Hook(a4),a6
	move.l	a4,a0
	jsr	(a6)
	tst.l	d0
	rts
.ok:	moveq	#1,d0
	rts

;--------------------------------------------------------------------
; DataRetr - fetch a file into a hook
; In:  a1 = path, d0 = offset, a2 = hook
; Out: d0 = 1 if ok
;--------------------------------------------------------------------
DataRetr:
	move.l	a3,-(sp)
	move.l	a1,a3
	move.l	d0,vxs_Offset(a4)
	move.l	a2,vxs_Hook(a4)
	lea	HookSink(pc),a0
	move.l	a0,vxs_Sink(a4)
	bsr	PrepGet
	beq.s	.x
	lea	CRetr(pc),a0
	move.l	a3,a1
	moveq	#0,d0
	bsr	Xfer
.x:	move.l	(sp)+,a3
	rts

; HookSink - data to the program's hook (not the end call)
HookSink:
	tst.l	d0
	beq.s	.ok
	move.l	vxs_Hook(a4),a6
	move.l	a4,a0
	jsr	(a6)
	tst.l	d0
	rts
.ok:	moveq	#1,d0
	rts

; HookSource - data from the program's hook
HookSource:
	move.l	vxs_Hook(a4),a6
	move.l	a4,a0
	jsr	(a6)
	tst.l	d0
	rts

; PrepGet - before fetching a1: the type, the size (SIZE, if the server
; has it).  Out: d0 = 0 if the connection failed
PrepGet:
	moveq	#-1,d0
	move.l	d0,vxs_Total(a4)
	btst	#VXB_ASCII,vxs_Flags+3(a4)
	bne.s	.a
	moveq	#VXC_SIZE,d0
	and.l	vxs_Features(a4),d0
	beq.s	.i
	jsr	SesSize
	move.l	d0,vxs_Total(a4)
	move.l	vxs_Connected(a4),d0
	rts
.i:	moveq	#'I',d0
	jmp	SetType
.a:	moveq	#'A',d0
	jmp	SetType

;--------------------------------------------------------------------
; DataStor - send a file from a hook
; In:  a1 = path, d0 = VXS_ mode, a2 = hook
; Out: d0 = 1 if ok
;--------------------------------------------------------------------
DataStor:
	move.l	a3,-(sp)
	move.l	a1,a3
	move.l	a2,vxs_Hook(a4)
	lea	HookSource(pc),a0
	move.l	a0,vxs_Sink(a4)
	moveq	#-1,d1
	move.l	d1,vxs_Total(a4)
	bsr	PrepPut
	beq.s	.x
	move.l	a3,a1
	moveq	#1,d0
	bsr	Xfer
.x:	move.l	(sp)+,a3
	rts

; PrepPut - before sending to a3: the type, where to begin (VXS_RESUME)
; In:  d0 = VXS_ mode, a3 = path
; Out: d0 = 0 if failed, else a0 = the command (STOR, APPE);
;      vxs_Offset set
PrepPut:
	move.l	d2,-(sp)
	move.l	d0,d2
	clr.l	vxs_Offset(a4)
	cmp.l	#VXS_RESUME,d2
	bne.s	.t
	move.l	a3,a1			; from its size there
	jsr	SesSize
	tst.l	d0
	bmi.s	.t0
	move.l	d0,vxs_Offset(a4)
	moveq	#VXS_APPEND,d2
.t0:	tst.l	vxs_Connected(a4)
	beq.s	.fail
.t:	moveq	#'I',d0
	btst	#VXB_ASCII,vxs_Flags+3(a4)
	beq.s	.st
	moveq	#'A',d0
.st:	jsr	SetType
	beq.s	.fail
	lea	CStor(pc),a0
	cmp.l	#VXS_APPEND,d2
	bne.s	.ok
	lea	CAppe(pc),a0
.ok:	moveq	#1,d0
.x:	movem.l	(sp)+,d2
	tst.l	d0
	rts
.fail:	moveq	#0,d0
	bra.s	.x

;--------------------------------------------------------------------
; DataGetFile - fetch a file into a local file
; In:  a1 = remote path, a2 = local file, d0 = VXG_ flags
; Out: d0 = 1 if ok
;--------------------------------------------------------------------
DataGetFile:
	movem.l	d2-d4/a3/a5,-(sp)
	move.l	a1,a3
	move.l	a2,a5
	move.l	d0,d4
	clr.l	vxs_Offset(a4)
	clr.l	vxs_Bytes(a4)
	clr.l	vxs_CR(a4)
	clr.l	vxs_FileDate(a4)
	clr.l	vxs_File(a4)
	bsr	PrepGet
	beq	.fail
	moveq	#VXC_MDTM,d0		; its date, for the local file
	and.l	vxs_Features(a4),d0
	beq.s	.nodate
	move.l	a3,a1
	jsr	SesTime
	move.l	d0,vxs_FileDate(a4)
.nodate:
	btst	#0,d4			; VXG_RESUME: from the local size
	beq.s	.new
	move.l	a5,d1
	move.l	#MODE_OLDFILE,d2
	DOS	Open
	move.l	d0,vxs_File(a4)
	beq.s	.new
	bsr	FileSize
	bmi.s	.renew
	move.l	d0,vxs_Offset(a4)
	move.l	d0,vxs_Bytes(a4)
	move.l	vxs_Total(a4),d1
	bmi.s	.go
	cmp.l	d1,d0
	beq	.close			; complete already
	blo.s	.go
.renew:	clr.l	vxs_Offset(a4)		; bigger here: again from 0
	clr.l	vxs_Bytes(a4)
	move.l	vxs_File(a4),d1
	DOS	Close
.new:	move.l	a5,d1
	move.l	#MODE_NEWFILE,d2
	DOS	Open
	move.l	d0,vxs_File(a4)
	beq.s	.ferr
.go:	lea	FileSink(pc),a0
	move.l	a0,vxs_Sink(a4)
	lea	CRetr(pc),a0
	move.l	a3,a1
	moveq	#0,d0
	bsr	Xfer
	move.l	d0,d2
	move.l	vxs_File(a4),d1
	clr.l	vxs_File(a4)
	DOS	Close
	tst.l	d2
	beq.s	.failed
	move.l	vxs_FileDate(a4),d0	; the remote file's date
	beq.s	.ok
	lea	-12(sp),sp
	move.l	sp,a0
	jsr	SecsToStamp
	move.l	a5,d1
	move.l	sp,d2
	DOS	SetFileDate
	lea	12(sp),sp
	bra.s	.ok
.close:	move.l	vxs_File(a4),d1		; (complete: nothing to fetch)
	clr.l	vxs_File(a4)
	DOS	Close
.ok:	moveq	#1,d0
	bra.s	.x
.failed:
	tst.l	vxs_Offset(a4)		; nothing came: no empty file left
	bne.s	.fail
	tst.l	vxs_Bytes(a4)
	bne.s	.fail
	move.l	a5,d1
	DOS	DeleteFile
	bra.s	.fail
.ferr:	SETERR	VXERR_FILE
.fail:	moveq	#0,d0
.x:	movem.l	(sp)+,d2-d4/a3/a5
	rts

; FileSize - the size of vxs_File (left at its end).  Out: d0, -1 (N)
FileSize:
	movem.l	d2-d3,-(sp)
	move.l	vxs_File(a4),d1
	moveq	#0,d2
	moveq	#OFFSET_END,d3
	DOS	Seek
	move.l	vxs_File(a4),d1
	moveq	#0,d2
	moveq	#OFFSET_CURRENT,d3
	DOS	Seek
	movem.l	(sp)+,d2-d3
	tst.l	d0
	rts

; FileSink - data into vxs_File; in ASCII, CR LF made LF (a CR at the end
; of a block is held back, vxs_CR).  d0 = 0: the end.  Out: d0 = 0 failed
FileSink:
	movem.l	d2-d3/a2,-(sp)
	move.l	a1,a2
	move.l	d0,d3
	btst	#VXB_ASCII,vxs_Flags+3(a4)
	beq.s	.write
	tst.l	d3
	bne.s	.conv
	tst.l	vxs_CR(a4)		; the end: a CR held back
	beq.s	.ok
	clr.l	vxs_CR(a4)
	bsr.s	WriteCR
	bra.s	.x
.conv:	tst.l	vxs_CR(a4)		; one held back: written unless LF
	beq.s	.c0			; follows
	clr.l	vxs_CR(a4)
	cmp.b	#10,(a2)
	beq.s	.c0
	bsr.s	WriteCR
	beq.s	.x
.c0:	move.l	a2,a0
	move.l	a2,a1
	move.l	d3,d1
.cl:	subq.l	#1,d1
	bmi.s	.cend
	move.b	(a0)+,d0
	cmp.b	#13,d0
	bne.s	.cput
	tst.l	d1
	beq.s	.hold
	cmp.b	#10,(a0)
	beq.s	.cl
.cput:	move.b	d0,(a1)+
	bra.s	.cl
.hold:	moveq	#1,d0
	move.l	d0,vxs_CR(a4)
	bra.s	.cl
.cend:	move.l	a1,d3
	sub.l	a2,d3
.write:	tst.l	d3
	beq.s	.ok
	move.l	vxs_File(a4),d1
	move.l	a2,d2
	DOS	Write
	cmp.l	d3,d0
	bne.s	.err
.ok:	moveq	#1,d0
.x:	movem.l	(sp)+,d2-d3/a2
	rts
.err:	SETERR	VXERR_FILE
	moveq	#0,d0
	bra.s	.x

; WriteCR - a CR into vxs_File.  Out: d0 = 0 failed (d2/d3 changed)
WriteCR:
	move.w	#$0d00,-(sp)
	move.l	vxs_File(a4),d1
	move.l	sp,d2
	moveq	#1,d3
	DOS	Write
	addq.l	#2,sp
	subq.l	#1,d0
	bne.s	.err
	moveq	#1,d0
	rts
.err:	SETERR	VXERR_FILE
	moveq	#0,d0
	rts

;--------------------------------------------------------------------
; DataPutFile - send a local file
; In:  a1 = local file, a2 = remote path, d0 = VXS_ mode
; Out: d0 = 1 if ok
;--------------------------------------------------------------------
DataPutFile:
	movem.l	d2-d4/a3,-(sp)
	move.l	a2,a3
	move.l	d0,d4
	move.l	a1,d1
	move.l	#MODE_OLDFILE,d2
	DOS	Open
	move.l	d0,vxs_File(a4)
	beq.s	.ferr
	bsr	FileSize
	move.l	d0,vxs_Total(a4)
	move.l	d4,d0
	bsr	PrepPut
	beq.s	.close
	move.l	a0,-(sp)
	move.l	vxs_Offset(a4),d2	; resuming: from there (complete:
	beq.s	.seek			; nothing to send)
	move.l	vxs_Total(a4),d0
	cmp.l	d0,d2
	beq.s	.done
	bls.s	.seek
	moveq	#0,d2			; bigger there: all of it, anew
	clr.l	vxs_Offset(a4)
	move.l	(sp),a0
	lea	CStor(pc),a1
	move.l	a1,(sp)
.seek:	move.l	vxs_File(a4),d1
	moveq	#OFFSET_BEGINNING,d3
	DOS	Seek
	lea	FileSource(pc),a0
	move.l	a0,vxs_Sink(a4)
	move.l	(sp)+,a0
	move.l	a3,a1
	moveq	#1,d0
	bsr	Xfer
	move.l	d0,d2
	bra.s	.cl
.done:	addq.l	#4,sp
	moveq	#1,d2
	bra.s	.cl
.close:	moveq	#0,d2
.cl:	move.l	vxs_File(a4),d1
	clr.l	vxs_File(a4)
	DOS	Close
	move.l	d2,d0
	bra.s	.x
.ferr:	SETERR	VXERR_FILE
	moveq	#0,d0
.x:	movem.l	(sp)+,d2-d4/a3
	rts

; FileSource - data from vxs_File into a1 (d0 = room); in ASCII, LF made
; CR LF.  Out: d0 = bytes, 0 at the end, -1 on an error
FileSource:
	movem.l	d2-d3/a2,-(sp)
	move.l	a1,a2
	move.l	d0,d3
	btst	#VXB_ASCII,vxs_Flags+3(a4)
	beq.s	.bin
	lsr.l	#1,d3			; read into the upper half,
	move.l	vxs_File(a4),d1		; widened into the buffer
	lea	(a2,d3.l),a0
	move.l	a0,d2
	DOS	Read
	tst.l	d0
	bmi.s	.err
	beq.s	.x
	move.l	d0,d1
	lea	(a2,d3.l),a0
	move.l	a2,a1
.e:	subq.l	#1,d1
	bmi.s	.ee
	move.b	(a0)+,d0
	cmp.b	#10,d0
	bne.s	.ep
	move.b	#13,(a1)+
.ep:	move.b	d0,(a1)+
	bra.s	.e
.ee:	move.l	a1,d0
	sub.l	a2,d0
	bra.s	.x
.bin:	move.l	vxs_File(a4),d1
	move.l	a2,d2
	DOS	Read
	tst.l	d0
	bpl.s	.x
.err:	SETERR	VXERR_FILE
	moveq	#-1,d0
.x:	movem.l	(sp)+,d2-d3/a2
	tst.l	d0
	rts

;--------------------------------------------------------------------
; Xfer - a transfer on a data connection
; In:  a0 = the command, a1 = its argument or 0, d0 = 0 receive, 1 send;
;      vxs_Sink = the routine that takes the data (a1 = bytes, d0 =
;      count, 0 at the end; d0 = 0 to stop) or gives it (a1 = buffer,
;      d0 = its size; d0 = bytes, 0 at the end, -1 failed); vxs_Offset:
;      REST before a fetch
; Out: d0 = 1 if ok
;--------------------------------------------------------------------
Xfer:
	movem.l	d2-d4/a2-a3,-(sp)
	move.l	a0,a2
	move.l	a1,a3
	move.l	d0,d4
	clr.l	vxs_Error(a4)
	move.l	vxs_Offset(a4),vxs_Bytes(a4)
	tst.l	vxs_DBuf(a4)		; the buffer (once)
	bne.s	.buf
	move.l	#DBUF_SIZE,d0
	moveq	#MEMF_ANY,d1
	EXEC	AllocVec
	move.l	d0,vxs_DBuf(a4)
	bne.s	.buf
	SETERR	VXERR_NOMEM
	bra	.fail
.buf:	bsr	OpenData
	beq	.fail
	tst.l	d4			; REST (fetching from an offset)
	bne.s	.cmd
	move.l	vxs_Offset(a4),d0
	beq.s	.cmd
	lea	-16(sp),sp
	move.l	sp,a0
	bsr	FmtNum
	lea	CRest(pc),a0
	move.l	sp,a1
	jsr	Cmd
	lea	16(sp),sp
	tst.l	d0
	beq	.dead
	cmp.l	#350,d0
	bne	.refused
.cmd:	move.l	a2,a0
	move.l	a3,a1
	jsr	Cmd
	tst.l	d0
	beq	.dead
	cmp.l	#100,d0
	blo	.refused
	cmp.l	#200,d0
	bhs	.refused
	bsr	AcceptData
	beq	.abort
	bsr	Progress
	tst.l	d4
	bne.s	.send
.recv:	move.l	vxs_Data(a4),d0
	moveq	#0,d1
	jsr	WaitSock
	beq.s	.abort
	move.l	vxs_Data(a4),d0
	move.l	vxs_DBuf(a4),a0
	move.l	#DBUF_SIZE,d1
	moveq	#0,d2
	SOCK	recv
	tst.l	d0
	beq.s	.end
	bmi.s	.rerr
	add.l	d0,vxs_Bytes(a4)
	move.l	vxs_DBuf(a4),a1
	move.l	vxs_Sink(a4),a0
	jsr	(a0)
	beq.s	.abort
	bsr	Progress
	bra.s	.recv
.send:	move.l	vxs_DBuf(a4),a1
	move.l	#DBUF_SIZE,d0
	move.l	vxs_Sink(a4),a0
	jsr	(a0)
	beq.s	.close
	bmi.s	.abort
	move.l	d0,d3
	move.l	vxs_Data(a4),d0
	move.l	vxs_DBuf(a4),a0
	move.l	d3,d1
	jsr	SendAll
	beq.s	.abort
	add.l	d3,vxs_Bytes(a4)
	bsr	Progress
	bra.s	.send
.end:	moveq	#0,d0			; the end, to the sink
	move.l	vxs_DBuf(a4),a1
	move.l	vxs_Sink(a4),a0
	jsr	(a0)
	beq.s	.abort
.close:	lea	vxs_Data(a4),a0
	jsr	CloseSock
	jsr	ReadReply		; "226 Transfer complete"
	beq.s	.fail
	cmp.l	#200,d0
	blo.s	.refused
	cmp.l	#300,d0
	bhs.s	.refused
	moveq	#1,d0
	bra.s	.x
.rerr:	SETERR	VXERR_RECV
.abort:	bsr	Abort
	bra.s	.fail
.refused:
	SETERR	VXERR_REFUSED
.dead:	lea	vxs_Data(a4),a0
	jsr	CloseSock
	lea	vxs_Listen(a4),a0
	jsr	CloseSock
.fail:	moveq	#0,d0
.x:	movem.l	(sp)+,d2-d4/a2-a3
	rts

; Progress - tell the program (vxs_ProgressHook)
Progress:
	move.l	vxs_ProgressHook(a4),d0
	beq.s	.x
	move.l	d0,a6
	move.l	a4,a0
	jsr	(a6)
.x:	rts

; Abort - a transfer stopped: close the data connection, send ABOR and
; NOOP, and read the replies up to NOOP's 200.  How many come before it
; depends on when the server saw ABOR: 426 and 226 (during the
; transfer), 226 and 225/226 (the transfer had ended: its reply, then
; ABOR's), or one.  The session is closed if NOOP's never comes.
; vxs_Error is kept.
Abort:
	move.l	vxs_Error(a4),-(sp)
	move.l	d2,-(sp)
	lea	vxs_Data(a4),a0
	jsr	CloseSock
	lea	vxs_Listen(a4),a0
	jsr	CloseSock
	tst.l	vxs_Connected(a4)
	beq.s	.x
	lea	CAbor(pc),a0
	suba.l	a1,a1
	jsr	SendCmd
	beq.s	.x
	lea	CNoop(pc),a0
	suba.l	a1,a1
	jsr	SendCmd
	beq.s	.x
	moveq	#5,d2			; (6 replies at most)
.r:	jsr	ReadReply
	beq.s	.x
	cmp.l	#200,d0
	dbeq	d2,.r
	beq.s	.x
	jsr	SesClose		; out of step: start again
.x:	movem.l	(sp)+,d2
	move.l	(sp)+,vxs_Error(a4)
	rts

;--------------------------------------------------------------------
; OpenData - the data connection: passive (PASV, or EPSV when PASV was
; refused once), or active (PORT: a listening socket)
; Out: d0 = 1 if ok
;--------------------------------------------------------------------
OpenData:
	movem.l	d2-d3,-(sp)
	btst	#VXB_ACTIVE,vxs_Flags+3(a4)
	bne	.active
	btst	#0,vxs_Features+2(a4)	; VXC_NOPASV
	bne.s	.epsv
	lea	CPasv(pc),a0
	suba.l	a1,a1
	jsr	Cmd
	beq	.fail
	cmp.l	#227,d0
	bne.s	.nopasv
	lea	vxs_Reply+4(a4),a0	; "(h1,h2,h3,h4,p1,p2)": the port (the
.dig:	move.b	(a0),d0			; address is the control
	beq	.bad			; connection's: NAT routers get it wrong)
	sub.b	#'0',d0
	cmp.b	#9,d0
	bls.s	.num
	addq.l	#1,a0
	bra.s	.dig
.num:	moveq	#4,d2			; h1..h4, p1
.n:	jsr	ParseNum
	move.l	d0,d3
	cmp.b	#',',(a0)+
	bne	.bad
	dbf	d2,.n
	jsr	ParseNum
	tst.l	d1
	beq	.bad
	lsl.l	#8,d3
	add.l	d0,d3
	bra.s	.conn
.nopasv:
	cmp.l	#500,d0			; not known: EPSV from now on
	blo	.bad
	bset	#0,vxs_Features+2(a4)
.epsv:	lea	CEpsv(pc),a0
	suba.l	a1,a1
	jsr	Cmd
	beq	.fail
	cmp.l	#229,d0
	bne	.bad
	lea	vxs_Reply+4(a4),a0	; "(|||port|)"
.bar:	move.b	(a0)+,d0
	beq	.bad
	cmp.b	#'|',d0
	bne.s	.bar
	cmp.b	#'|',(a0)+
	bne.s	.bar
	cmp.b	#'|',(a0)+
	bne.s	.bar
	jsr	ParseNum
	tst.l	d1
	beq	.bad
	move.l	d0,d3
.conn:	and.l	#$ffff,d3
	move.l	vxs_Addr(a4),d0
	move.l	d3,d1
	jsr	SockConnect
	move.l	d0,vxs_Data(a4)
	bmi.s	.fail
	moveq	#1,d0
	bra.s	.x
.active:
	jsr	NetListen		; d1 = its port
	move.l	d0,vxs_Listen(a4)
	bmi.s	.fail
	move.l	d1,d3
	lea	vxs_LBuf(a4),a0		; "PORT h1,h2,h3,h4,p1,p2"
	lea	vxs_Local(a4),a1
	moveq	#3,d2
.h:	moveq	#0,d0
	move.b	(a1)+,d0
	bsr	FmtNum
	move.b	#',',(a0)+
	dbf	d2,.h
	move.l	d3,d0
	lsr.l	#8,d0
	bsr	FmtNum
	move.b	#',',(a0)+
	moveq	#0,d0
	move.b	d3,d0
	bsr	FmtNum
	lea	CPort(pc),a0
	lea	vxs_LBuf(a4),a1
	jsr	Cmd
	beq.s	.fail
	cmp.l	#200,d0
	beq.s	.ok
.bad:	SETERR	VXERR_REFUSED
.fail:	lea	vxs_Listen(a4),a0
	jsr	CloseSock
	moveq	#0,d0
	bra.s	.x
.ok:	moveq	#1,d0
.x:	movem.l	(sp)+,d2-d3
	rts

; AcceptData - active mode: the server's connection.  Out: d0 = 0 failed
AcceptData:
	move.l	vxs_Listen(a4),d0
	bmi.s	.ok
	jsr	NetAccept
	move.l	d0,vxs_Data(a4)
	lea	vxs_Listen(a4),a0
	jsr	CloseSock
	tst.l	vxs_Data(a4)
	bmi.s	.no
.ok:	moveq	#1,d0
	rts
.no:	moveq	#0,d0
	rts

; FmtNum - d0 in decimal at a0 (NUL written).  Out: a0 at the NUL
FmtNum:
	move.l	d2,-(sp)
	moveq	#0,d2			; digits pushed
.l:	jsr	Div10
	add.b	#'0',d1
	move.w	d1,-(sp)
	addq.l	#1,d2
	tst.l	d0
	bne.s	.l
.p:	move.w	(sp)+,d1
	move.b	d1,(a0)+
	subq.l	#1,d2
	bne.s	.p
	clr.b	(a0)
	movem.l	(sp)+,d2
	rts

CList:	dc.b	"LIST",0
CNlst:	dc.b	"NLST",0
CMlsd:	dc.b	"MLSD",0
CRetr:	dc.b	"RETR",0
CStor:	dc.b	"STOR",0
CAppe:	dc.b	"APPE",0
CRest:	dc.b	"REST",0
CAbor:	dc.b	"ABOR",0
CNoop:	dc.b	"NOOP",0
CPasv:	dc.b	"PASV",0
CEpsv:	dc.b	"EPSV",0
CPort:	dc.b	"PORT",0
	even
