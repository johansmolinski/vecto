;
; session.s - the control connection: commands and replies, connecting,
;             logging in, what the server can do (FEAT)
;

	include	"vxlib.i"

	xdef	SesConnect,SesLogin,SesCommand,SesQuit,SesClose
	xdef	SesSize,SesPwd,SesTime,Cmd,SendCmd,ReadReply,SetType
	xref	NetConnect,CloseSock,CtrlReadLine,ParseNum,ParseMdtm
	xref	StrIPrefix,SkipSp

	section	code,code

;--------------------------------------------------------------------
; SesConnect - connect and read the greeting
; In:  a1 = host, d0 = port (0: 21)
; Out: d0 = 1 if ok (vxs_Error)
;--------------------------------------------------------------------
SesConnect:
	movem.l	d2/a2,-(sp)
	move.l	a1,a2
	move.l	d0,d2
	bne.s	.p
	moveq	#21,d2
.p:	bsr	SesClose
	clr.l	vxs_Error(a4)
	clr.l	vxs_Features(a4)
	clr.l	vxs_Type(a4)
	move.l	d2,vxs_Port(a4)
	move.l	a2,a0			; the host, for the program
	lea	vxs_Host(a4),a1
	move.w	#254,d0
.c:	move.b	(a0)+,(a1)+
	dbeq	d0,.c
	clr.b	(a1)
	move.l	a2,a0
	move.l	d2,d0
	jsr	NetConnect
	move.l	d0,vxs_Ctrl(a4)
	bmi.s	.fail
	moveq	#16,d0			; our address (for PORT)
	move.l	d0,vxs_AddrLen(a4)
	move.l	vxs_Ctrl(a4),d0
	lea	vxs_SockAddr(a4),a0
	lea	vxs_AddrLen(a4),a1
	SOCK	getsockname
	move.l	vxs_SockAddr+4(a4),vxs_Local(a4)
	moveq	#1,d0
	move.l	d0,vxs_Connected(a4)
.greet:	bsr	ReadReply
	beq.s	.close
	cmp.l	#120,d0			; "ready in a moment"
	beq.s	.greet
	cmp.l	#220,d0
	beq.s	.ok
	SETERR	VXERR_REFUSED
.close:	bsr	SesClose
.fail:	moveq	#0,d0
	bra.s	.x
.ok:	moveq	#1,d0
.x:	movem.l	(sp)+,d2/a2
	rts

;--------------------------------------------------------------------
; SesLogin - log in, then FEAT
; In:  a1 = user or 0 (anonymous), a2 = password or 0
; Out: d0 = 1 if ok
;--------------------------------------------------------------------
SesLogin:
	movem.l	a2-a3,-(sp)
	move.l	a1,d0
	beq.s	.anon
	tst.b	(a1)
	bne.s	.user
.anon:	lea	SAnon(pc),a1
	move.l	a2,d0
	beq.s	.apw
	tst.b	(a2)
	bne.s	.user
.apw:	lea	SAnonPw(pc),a2
.user:	move.l	a2,a3
	lea	CUser(pc),a0
	bsr	Cmd
	beq.s	.fail
	cmp.l	#230,d0			; no password needed
	beq.s	.in
	cmp.l	#331,d0
	bne.s	.refused
	lea	CPass(pc),a0
	move.l	a3,a1
	move.l	a1,d0
	bne.s	.pw
	lea	SEmpty(pc),a1
.pw:	bsr	Cmd
	beq.s	.fail
	cmp.l	#230,d0
	beq.s	.in
	cmp.l	#202,d0
	beq.s	.in
.refused:
	SETERR	VXERR_LOGIN
.fail:	moveq	#0,d0
	bra.s	.x
.in:	moveq	#1,d0			; what it can do
	move.l	d0,vxs_InFeat(a4)
	lea	CFeat(pc),a0
	suba.l	a1,a1
	bsr	Cmd
	clr.l	vxs_InFeat(a4)
	tst.l	vxs_Connected(a4)
	beq.s	.fail
	clr.l	vxs_Error(a4)
	moveq	#1,d0
.x:	movem.l	(sp)+,a2-a3
	rts

SAnon:		dc.b	"anonymous",0
SAnonPw:	dc.b	"vecto@",0
SEmpty:		dc.b	0
CUser:		dc.b	"USER",0
CPass:		dc.b	"PASS",0
CFeat:		dc.b	"FEAT",0
CQuit:		dc.b	"QUIT",0
CSize:		dc.b	"SIZE",0
CPwd:		dc.b	"PWD",0
CMdtm:		dc.b	"MDTM",0
CType:		dc.b	"TYPE",0
	even

;--------------------------------------------------------------------
; SesCommand - send a command line, read the reply
; In:  a1 = the line
; Out: d0 = the reply code, 0 if the connection failed
;--------------------------------------------------------------------
SesCommand:
	move.l	a1,a0
	suba.l	a1,a1
	bra	Cmd

;--------------------------------------------------------------------
; SesQuit - QUIT and close
;--------------------------------------------------------------------
SesQuit:
	tst.l	vxs_Connected(a4)
	beq.s	.x
	lea	CQuit(pc),a0
	suba.l	a1,a1
	bsr	Cmd
.x:	bsr.s	SesClose
	moveq	#1,d0
	rts

; SesClose - close every socket (safe when there are none)
SesClose:
	lea	vxs_Data(a4),a0
	jsr	CloseSock
	lea	vxs_Listen(a4),a0
	jsr	CloseSock
	lea	vxs_Ctrl(a4),a0
	jsr	CloseSock
	clr.l	vxs_Connected(a4)
	clr.l	vxs_CPos(a4)
	clr.l	vxs_CEnd(a4)
	rts

;--------------------------------------------------------------------
; SesSize - the size of a remote file (SIZE, in TYPE I)
; In:  a1 = path
; Out: d0 = size, -1 if not known
;--------------------------------------------------------------------
SesSize:
	move.l	a1,-(sp)
	moveq	#'I',d0
	bsr	SetType
	move.l	(sp)+,a1
	lea	CSize(pc),a0
	bsr	Cmd
	cmp.l	#213,d0
	bne.s	.no
	lea	vxs_Reply+4(a4),a0
	jsr	ParseNum
	tst.l	d1
	bne.s	.x
.no:	moveq	#-1,d0
.x:	rts

;--------------------------------------------------------------------
; SesTime - when a remote file was changed (MDTM)
; In:  a1 = path
; Out: d0 = seconds since 1978, 0 if not known
;--------------------------------------------------------------------
SesTime:
	lea	CMdtm(pc),a0
	bsr	Cmd
	cmp.l	#213,d0
	bne.s	.no
	lea	vxs_Reply+4(a4),a0
	jmp	ParseMdtm
.no:	moveq	#0,d0
	rts

;--------------------------------------------------------------------
; SesPwd - the current directory (PWD) into vxs_Pwd
; Out: d0 = vxs_Pwd or 0
;--------------------------------------------------------------------
SesPwd:
	lea	CPwd(pc),a0
	suba.l	a1,a1
	bsr	Cmd
	cmp.l	#257,d0
	bne.s	.no
	lea	vxs_Reply+4(a4),a0	; 257 "/the/path" is current
.q:	move.b	(a0)+,d0
	beq.s	.no
	cmp.b	#'"',d0
	bne.s	.q
	lea	vxs_Pwd(a4),a1
	move.w	#1022,d1
.c:	move.b	(a0)+,d0
	beq.s	.end
	cmp.b	#'"',d0
	bne.s	.put
	cmp.b	#'"',(a0)+		; "" is a quote
	bne.s	.end
.put:	move.b	d0,(a1)+
	dbf	d1,.c
.end:	clr.b	(a1)
	lea	vxs_Pwd(a4),a0
	move.l	a0,d0
	rts
.no:	moveq	#0,d0
	rts

;--------------------------------------------------------------------
; SetType - TYPE A or I, unless that is already the type
; In:  d0 = 'A' or 'I'
; Out: d0 = 1 if ok
;--------------------------------------------------------------------
SetType:
	cmp.l	vxs_Type(a4),d0
	beq.s	.ok
	move.l	d0,-(sp)
	move.b	d0,-(sp)		; the argument: "A" or "I"
	clr.b	1(sp)
	lea	CType(pc),a0
	move.l	sp,a1
	bsr	Cmd
	addq.l	#2,sp
	move.l	(sp)+,d1
	cmp.l	#200,d0
	bne.s	.no
	move.l	d1,vxs_Type(a4)
.ok:	moveq	#1,d0
	rts
.no:	SETERR	VXERR_REFUSED
	moveq	#0,d0
	rts

;--------------------------------------------------------------------
; Cmd - send a command and read its reply
; In:  a0 = the command, a1 = its argument or 0
; Out: d0 = the reply code, 0 if the connection failed (vxs_Error)
;--------------------------------------------------------------------
Cmd:
	bsr.s	SendCmd
	beq.s	.x
	bra	ReadReply
.x:	moveq	#0,d0
	rts

;--------------------------------------------------------------------
; SendCmd - send "command argument" CR LF
; In:  a0 = the command, a1 = its argument or 0
; Out: d0 = 1 if sent (vxs_Error; if sending failed, the connection is
;      closed)
;--------------------------------------------------------------------
SendCmd:
	tst.l	vxs_Connected(a4)
	beq.s	.noconn
	movem.l	a2-a3,-(sp)
	move.l	a1,a3
	lea	vxs_Cmd(a4),a2
	move.w	#LINE_MAX-1,d1
	bsr.s	CopyCmd
	move.l	a3,d0
	beq.s	.end
	move.b	#' ',(a2)+
	move.l	a3,a0
	bsr.s	CopyCmd
.end:	movem.l	(sp)+,a2-a3
	tst.w	d1
	bmi.s	.bad
	move.b	#13,(a1)+		; (a1: the end)
	move.b	#10,(a1)+
	lea	vxs_Cmd(a4),a0
	move.l	a1,d1
	sub.l	a0,d1
	move.l	vxs_Ctrl(a4),d0
	jsr	SendAll
	tst.l	d0
	bne.s	.sent
	bsr	SesClose		; (gone, or the line half sent)
	moveq	#0,d0
.sent:	rts
.bad:	SETERR	VXERR_URL		; (CR/LF in it, or too long)
	moveq	#0,d0
	rts
.noconn:
	SETERR	VXERR_NOCONN
	moveq	#0,d0
	rts

; CopyCmd - copy a0 to a2; d1 = room left, -1 when out of room or CR/LF
; met.  Out: a1 = a2 = the end (d0 changed)
CopyCmd:
	move.b	(a0)+,d0
	beq.s	.x
	cmp.b	#13,d0
	beq.s	.bad
	cmp.b	#10,d0
	beq.s	.bad
	subq.w	#1,d1
	bmi.s	.x
	move.b	d0,(a2)+
	bra.s	CopyCmd
.bad:	moveq	#-1,d1
.x:	move.l	a2,a1
	rts

	xref	SendAll

;--------------------------------------------------------------------
; ReadReply - read a reply (all its lines)
; Out: d0 = its code (vxs_Code), 0 if the connection failed (vxs_Error,
;      and the connection is closed).  421 (the server closes the
;      connection: an idle timeout, too many users) is such a failure:
;      VXERR_REFUSED, the server's words in vxs_Reply, vxs_Code 421.
;--------------------------------------------------------------------
ReadReply:
	move.l	d2,-(sp)
.first:	bsr	GetLine
	bmi.s	.fail
	lea	vxs_Line(a4),a0		; "nnn " or "nnn-"
	bsr	Code3
	beq.s	.first			; (not a reply line: skip it)
	move.l	d0,d2
	cmp.b	#'-',3(a0)
	bne.s	.done
.more:	bsr	GetLine			; until "nnn " with the same code
	bmi.s	.fail
	lea	vxs_Line(a4),a0
	bsr	Code3
	cmp.l	d2,d0
	bne.s	.more
	cmp.b	#'-',3(a0)
	beq.s	.more
.done:	move.l	d2,vxs_Code(a4)
	cmp.l	#421,d2			; closing the connection
	beq.s	.gone
	cmp.l	#150,d2			; "(12345 bytes)": the size
	bne.s	.ok
	bsr	BytesInReply
.ok:	move.l	d2,d0
.x:	movem.l	(sp)+,d2
	rts
.fail:	bsr	SesClose
	clr.l	vxs_Code(a4)
	moveq	#0,d0
	bra.s	.x
.gone:	bsr	SesClose
	SETERR	VXERR_REFUSED
	moveq	#0,d0
	bra.s	.x

; Code3 - a0 = line: d0 = its code (3 digits, then a blank, '-' or the
; end), 0 if none (a0 kept)
Code3:	move.l	d2,-(sp)
	moveq	#0,d0
	moveq	#0,d1
.l:	moveq	#0,d2
	move.b	(a0,d1.w),d2
	sub.b	#'0',d2
	cmp.b	#9,d2
	bhi.s	.no
	mulu.w	#10,d0
	add.l	d2,d0
	addq.w	#1,d1
	cmp.w	#3,d1
	blo.s	.l
	move.b	3(a0),d2
	beq.s	.x
	cmp.b	#' ',d2
	beq.s	.x
	cmp.b	#'-',d2
	beq.s	.x
.no:	moveq	#0,d0
.x:	movem.l	(sp)+,d2
	tst.l	d0
	rts

; GetLine - the next line into vxs_Line (and vxs_Reply, and to the
; program's hook).  Out: d0 = length, -1 if the connection ended
GetLine:
	lea	vxs_Line(a4),a1
	move.l	#LINE_MAX,d0
	jsr	CtrlReadLine
	tst.l	d0
	bmi.s	.x
	move.l	d0,-(sp)
	lea	vxs_Line(a4),a0
	lea	vxs_Reply(a4),a1
	move.w	#510,d0
.c:	move.b	(a0)+,(a1)+
	dbeq	d0,.c
	clr.b	(a1)
	tst.l	vxs_InFeat(a4)
	beq.s	.nf
	bsr	FeatLine
.nf:	move.l	vxs_ReplyHook(a4),d0
	beq.s	.nh
	move.l	d0,a6
	move.l	a4,a0
	lea	vxs_Line(a4),a1
	jsr	(a6)
.nh:	move.l	(sp)+,d0
.x:	rts

; FeatLine - a line of FEAT's reply: " MLST type*;size*;", " SIZE" ...
FeatLine:
	movem.l	d2/a2,-(sp)
	lea	vxs_Line(a4),a0
	cmp.b	#' ',(a0)
	bne.s	.x
	jsr	SkipSp
	move.l	a0,a2
	lea	FeatTab(pc),a1
.f:	moveq	#0,d2
	move.b	(a1)+,d2		; its bit
	beq.s	.x
	move.l	a2,a0
	move.l	a1,-(sp)
	jsr	StrIPrefix
	move.l	(sp)+,a1
	tst.l	d0
	beq.s	.n
	or.l	d2,vxs_Features(a4)
.n:	tst.b	(a1)+
	bne.s	.n
	bra.s	.f
.x:	movem.l	(sp)+,d2/a2
	rts

FeatTab:	dc.b	VXC_MLSD,"MLST",0
		dc.b	VXC_SIZE,"SIZE",0
		dc.b	VXC_REST,"REST STREAM",0
		dc.b	VXC_MDTM,"MDTM",0
		dc.b	VXC_EPSV,"EPSV",0
		dc.b	VXC_UTF8,"UTF8",0
		dc.b	0
	even

; BytesInReply - "150 ... (12345 bytes)": vxs_Total, if not known
BytesInReply:
	tst.l	vxs_Total(a4)
	bpl.s	.x
	lea	vxs_Reply(a4),a0
.l:	move.b	(a0)+,d0
	beq.s	.x
	cmp.b	#'(',d0
	bne.s	.l
	jsr	ParseNum
	tst.l	d1
	beq.s	.l
	cmp.b	#' ',(a0)
	bne.s	.l
	move.l	d0,vxs_Total(a4)
.x:	rts
