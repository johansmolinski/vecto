;
; vxtest.s - headless tests of vectro.library's parsers (runs under
; vamos).  Reads a script; each line is "command argument" and the
; result is printed after the echoed line.  Empty lines and lines
; starting with '#' are echoed unchanged.
;
;   list LINE    VxParseLine (now = 29.11.2026 12:00): type size date
;                mode name [-> link], or "no"
;   url URL      VxParseUrl: the parts, or "bad"
;   mdtm TEXT    ParseMdtm: the date
;

	include	"vxlib.i"

	xref	ParseLine,ParseUrl,ParseMdtm,StrIPrefix,Div10

NOW	equ	17864*86400+12*3600	; 29.11.2026 12:00

	section	code,code

Start:	movem.l	d2-d7/a2-a6,-(sp)
	move.l	4.w,a6
	lea	DosName(pc),a1
	moveq	#36,d0
	jsr	_LVOOpenLibrary(a6)
	move.l	d0,DosBase
	beq	.x
	move.l	d0,a6
	jsr	_LVOOutput(a6)
	move.l	d0,StdOut
	lea	Template(pc),a0
	move.l	a0,d1
	move.l	#Args,d2
	moveq	#0,d3
	jsr	_LVOReadArgs(a6)
	move.l	d0,RdArgs
	beq.s	.close
	move.l	Args,d1			; the whole script
	move.l	#MODE_OLDFILE,d2
	jsr	_LVOOpen(a6)
	move.l	d0,d4
	beq.s	.free
	move.l	d4,d1
	move.l	#Script,d2
	move.l	#SCRIPT_MAX-1,d3
	jsr	_LVORead(a6)
	move.l	d0,d5
	move.l	d4,d1
	jsr	_LVOClose(a6)
	tst.l	d5
	bmi.s	.free
	lea	Script,a2
	clr.b	(a2,d5.l)
.line:	tst.b	(a2)
	beq.s	.free
	lea	Line,a1			; the next line
.c:	move.b	(a2)+,d0
	beq.s	.eol0
	cmp.b	#10,d0
	beq.s	.eol
	move.b	d0,(a1)+
	bra.s	.c
.eol0:	subq.l	#1,a2
.eol:	clr.b	(a1)
	bsr	DoLine
	bra.s	.line
.free:	move.l	RdArgs,d1
	beq.s	.close
	move.l	DosBase,a6
	jsr	_LVOFreeArgs(a6)
.close:	bsr	Flush
	move.l	DosBase,a1
	move.l	4.w,a6
	jsr	_LVOCloseLibrary(a6)
.x:	moveq	#0,d0
	movem.l	(sp)+,d2-d7/a2-a6
	rts

DoLine:	movem.l	d2-d3/a2,-(sp)
	lea	Line,a0
	bsr	PutStr
	bsr	PutNl
	lea	Line,a0
	move.b	(a0),d0
	beq	.x
	cmp.b	#'#',d0
	beq	.x
	lea	CList(pc),a1
	jsr	StrIPrefix
	bne.s	.list
	lea	CUrl(pc),a1
	jsr	StrIPrefix
	bne	.url
	lea	CMdtm(pc),a1
	jsr	StrIPrefix
	beq	.x
	jsr	ParseMdtm
	bsr	PutDate
	bra	.nl
.list:	lea	TEntry,a1
	move.l	#NOW,d0
	jsr	ParseLine
	bne.s	.lok
	lea	SNo(pc),a0
	bsr	PutStr
	bra	.nl
.lok:	lea	TEntry,a2
	lea	Types(pc),a0
	move.l	vxe_Type(a2),d0
	mulu.w	#5,d0
	add.l	d0,a0
	bsr	PutStr
	move.l	vxe_Size(a2),d0
	bsr	PutNum
	bsr	PutSp
	move.l	vxe_Date(a2),d0
	bsr	PutDate
	bsr	PutSp
	move.l	vxe_Mode(a2),d0
	bmi.s	.nomode
	moveq	#2,d2
.oct:	move.l	d0,d1			; 3 octal digits
	move.w	d2,d3
	mulu.w	#3,d3
	lsr.l	d3,d1
	and.l	#7,d1
	add.b	#'0',d1
	movem.l	d0,-(sp)
	move.b	d1,d0
	bsr	PutChar
	movem.l	(sp)+,d0
	dbf	d2,.oct
	bra.s	.m
.nomode:
	moveq	#'-',d0
	bsr	PutChar
.m:	bsr	PutSp
	moveq	#'[',d0
	bsr	PutChar
	move.l	vxe_Name(a2),a0
	bsr	PutStr
	moveq	#']',d0
	bsr	PutChar
	move.l	vxe_Link(a2),d0
	beq	.nl
	lea	SArrow(pc),a0
	bsr	PutStr
	move.l	vxe_Link(a2),a0
	bsr	PutStr
	moveq	#']',d0
	bsr	PutChar
	bra	.nl
.url:	lea	Url,a1
	jsr	ParseUrl
	bne.s	.uok
	lea	SBad(pc),a0
	bsr	PutStr
	bra.s	.nl
.uok:	lea	Url,a2
	lea	SHost(pc),a0
	bsr	PutStr
	lea	vxu_Host(a2),a0
	bsr	PutStr
	lea	SPort(pc),a0
	bsr	PutStr
	move.l	vxu_Port(a2),d0
	bsr	PutNum
	lea	SUser(pc),a0
	bsr	PutStr
	lea	vxu_User(a2),a0
	bsr	PutStr
	lea	SPass(pc),a0
	bsr	PutStr
	lea	vxu_Pass(a2),a0
	bsr	PutStr
	lea	SPath(pc),a0
	bsr	PutStr
	lea	vxu_Path(a2),a0
	bsr	PutStr
	lea	SDir(pc),a0
	bsr	PutStr
	move.l	vxu_Dir(a2),d0
	bsr	PutNum
	move.l	vxu_Type(a2),d0
	beq.s	.nl
	lea	SType(pc),a0
	bsr	PutStr
	move.l	vxu_Type(a2),d0
	bsr	PutChar
.nl:	bsr	PutNl
.x:	movem.l	(sp)+,d2-d3/a2
	rts

; PutDate - d0 = seconds since 1978 as YYYY-MM-DD HH:MM ("-" if 0)
PutDate:
	tst.l	d0
	bne.s	.d
	moveq	#'-',d0
	bra	PutChar
.d:	movem.l	d2-d5,-(sp)
	move.l	d0,d1
	lsr.l	#7,d1
	divu.w	#675,d1
	and.l	#$ffff,d1		; days
	move.l	d1,d2
	mulu.w	#675,d1
	lsl.l	#7,d1
	sub.l	d1,d0			; seconds of the day
	move.l	d0,d5
	move.l	#1978,d3		; the year
.y:	move.l	#365,d4
	moveq	#3,d0
	and.l	d3,d0
	bne.s	.c
	addq.l	#1,d4
.c:	cmp.l	d4,d2
	blo.s	.m
	sub.l	d4,d2
	addq.l	#1,d3
	bra.s	.y
.m:	move.l	d3,d0
	bsr	PutNum
	moveq	#1,d4			; the month
	lea	MLen(pc),a0
.ml:	moveq	#0,d1
	move.b	(a0)+,d1
	cmp.l	#2,d4
	bne.s	.nf
	moveq	#3,d0
	and.l	d3,d0
	bne.s	.nf
	addq.l	#1,d1
.nf:	cmp.l	d1,d2
	blo.s	.md
	sub.l	d1,d2
	addq.l	#1,d4
	bra.s	.ml
.md:	moveq	#'-',d0
	bsr	PutChar
	move.l	d4,d0
	bsr	Put2
	moveq	#'-',d0
	bsr	PutChar
	move.l	d2,d0
	addq.l	#1,d0
	bsr	Put2
	bsr	PutSp
	move.l	d5,d0
	divu.w	#3600,d0
	moveq	#0,d1
	move.w	d0,d1
	swap	d0
	and.l	#$ffff,d0
	move.l	d0,d5
	move.l	d1,d0
	bsr	Put2
	moveq	#':',d0
	bsr	PutChar
	move.l	d5,d0
	divu.w	#60,d0
	and.l	#$ffff,d0
	bsr	Put2
	movem.l	(sp)+,d2-d5
	rts

MLen:	dc.b	31,28,31,30,31,30,31,31,30,31,30,31

Put2:	cmp.l	#10,d0
	bhs	PutNum
	move.l	d0,-(sp)
	moveq	#'0',d0
	bsr	PutChar
	move.l	(sp)+,d0
	bra	PutNum

PutNum:	movem.l	d2,-(sp)
	moveq	#0,d2
.l:	jsr	Div10
	add.b	#'0',d1
	move.w	d1,-(sp)
	addq.l	#1,d2
	tst.l	d0
	bne.s	.l
.p:	move.w	(sp)+,d0
	bsr	PutChar
	subq.l	#1,d2
	bne.s	.p
	movem.l	(sp)+,d2
	rts

PutSp:	moveq	#' ',d0
	bra.s	PutChar
PutNl:	moveq	#10,d0
PutChar:
	move.l	OutPos,a1
	move.b	d0,(a1)+
	move.l	a1,OutPos
	cmp.l	#OutBuf+4000,a1
	bhs.s	Flush
	rts
PutStr:	move.b	(a0)+,d0
	beq.s	.x
	move.l	a0,-(sp)
	bsr.s	PutChar
	move.l	(sp)+,a0
	bra.s	PutStr
.x:	rts
Flush:	movem.l	d2-d3/a6,-(sp)
	move.l	StdOut,d1
	move.l	#OutBuf,d2
	move.l	OutPos,d3
	sub.l	d2,d3
	beq.s	.x
	move.l	DosBase,a6
	jsr	_LVOWrite(a6)
	move.l	#OutBuf,OutPos
.x:	movem.l	(sp)+,d2-d3/a6
	rts

DosName:	dc.b	"dos.library",0
Template:	dc.b	"SCRIPT/A",0
CList:		dc.b	"list ",0
CUrl:		dc.b	"url ",0
CMdtm:		dc.b	"mdtm ",0
SNo:		dc.b	"  no",0
SBad:		dc.b	"  bad",0
Types:		dc.b	"  f ",0,"  d ",0,"  l ",0
SArrow:		dc.b	" -> [",0
SHost:		dc.b	"  host=",0
SPort:		dc.b	" port=",0
SUser:		dc.b	" user=",0
SPass:		dc.b	" pass=",0
SPath:		dc.b	" path=",0
SDir:		dc.b	" dir=",0
SType:		dc.b	" type=",0
	even

	section	data,data
OutPos:	dc.l	OutBuf

	section	bss,bss
SCRIPT_MAX	equ	32768
DosBase:	ds.l	1
StdOut:		ds.l	1
RdArgs:		ds.l	1
Args:		ds.l	2
TEntry:		ds.b	VXE_SIZEOF
Url:		ds.b	VXU_SIZEOF
Line:		ds.b	1024
OutBuf:		ds.b	4096
Script:		ds.b	SCRIPT_MAX
