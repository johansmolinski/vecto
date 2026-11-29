;
; out.s - buffered output to the Shell, numbers, sizes, dates, errors
;

	include	"prog.i"

	xdef	PutStr,PutChar,PutNum,PutNL,FlushOut,PutSize,PutError
	xdef	FmtNum,FmtSize,FmtDate,StrCopy,StrLen,Div10,StrCat,PutPad
	xdef	ErrorMsg,StrICmp

	xref	G

	section	code,code

;--------------------------------------------------------------------
; PutStr - a0 = string.  PutChar - d0 = a character (d1/a1 changed)
;--------------------------------------------------------------------
PutStr:
.l:	move.b	(a0)+,d0
	beq.s	.x
	move.l	a0,-(sp)
	bsr.s	PutChar
	move.l	(sp)+,a0
	bra.s	.l
.x:	rts

PutNL:	moveq	#10,d0
PutChar:
	move.l	g_OutPos(a4),a1
	move.b	d0,(a1)+
	move.l	a1,g_OutPos(a4)
	lea	g_OutBuf+OUT_SIZE(a4),a0
	cmp.l	a0,a1
	bhs.s	FlushOut
	cmp.b	#10,d0			; (lines at once on a console)
	bne.s	.x
	tst.l	g_Tty(a4)
	bne.s	FlushOut
.x:	rts

;--------------------------------------------------------------------
; FlushOut - write what is buffered
;--------------------------------------------------------------------
FlushOut:
	movem.l	d2-d3,-(sp)
	lea	g_OutBuf(a4),a0
	move.l	a0,d2
	move.l	g_OutPos(a4),d3
	sub.l	d2,d3
	beq.s	.x
	move.l	a0,g_OutPos(a4)
	move.l	g_StdOut(a4),d1
	beq.s	.x
	DOS	Write
.x:	movem.l	(sp)+,d2-d3
	rts

; PutNum - d0 (unsigned) in decimal
PutNum:	lea	-16(sp),sp
	move.l	sp,a0
	bsr.s	FmtNum
	move.l	sp,a0
	bsr.s	PutStr
	lea	16(sp),sp
	rts

; PutPad - a0 = string, d0 = width: right-aligned in that many columns
PutPad:	movem.l	d2/a2,-(sp)
	move.l	a0,a2
	move.l	d0,d2
	bsr	StrLen
	sub.l	d0,d2
	ble.s	.s
.b:	moveq	#' ',d0
	bsr.s	PutChar
	subq.l	#1,d2
	bgt.s	.b
.s:	move.l	a2,a0
	bsr.s	PutStr
	movem.l	(sp)+,d2/a2
	rts

; PutSize - d0 bytes, as "12.3 KB"
PutSize:
	lea	-16(sp),sp
	move.l	sp,a0
	bsr	FmtSize
	move.l	sp,a0
	bsr	PutStr
	lea	16(sp),sp
	rts

;--------------------------------------------------------------------
; FmtNum - d0 (unsigned) in decimal at a0
; Out: a0 at the NUL written
;--------------------------------------------------------------------
FmtNum:
	move.l	d2,-(sp)
	moveq	#0,d2
.l:	bsr.s	Div10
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

; Div10 - d0 / 10.  Out: d0 = quotient, d1 = remainder
Div10:	moveq	#0,d1
	swap	d0
	move.w	d0,d1
	divu.w	#10,d1
	move.w	d1,d0
	swap	d0
	move.w	d0,d1
	divu.w	#10,d1
	move.w	d1,d0
	swap	d1
	and.l	#$ffff,d1
	rts

;--------------------------------------------------------------------
; FmtSize - d0 bytes as "999 B", "12.3 KB", "4.5 MB", "1.2 GB" at a0
; Out: a0 at the NUL
;--------------------------------------------------------------------
FmtSize:
	movem.l	d2-d3,-(sp)
	lea	Units(pc),a1
	moveq	#0,d2			; tenths
	cmp.l	#1024,d0
	blo.s	.int
.u:	addq.l	#3,a1
	move.l	d0,d2			; tenths of the next unit
	and.l	#1023,d2
	mulu.w	#10,d2
	lsr.l	#8,d2
	lsr.l	#2,d2
	moveq	#10,d1
	lsr.l	d1,d0
	cmp.l	#1024,d0
	bhs.s	.u
	cmp.l	#100,d0			; (100 KB and more: no tenths)
	bhs.s	.int
	bsr.s	FmtNum
	move.b	#'.',(a0)+
	move.l	d2,d0
	bsr.s	FmtNum
	bra.s	.unit
.int:	bsr.s	FmtNum
.unit:	move.b	#' ',(a0)+
	move.b	(a1)+,(a0)+
	move.b	(a1)+,(a0)+
	clr.b	(a0)
	cmp.b	#' ',-1(a0)
	bne.s	.x
	clr.b	-(a0)
.x:	movem.l	(sp)+,d2-d3
	rts

Units:	dc.b	"B ",0,"KB",0,"MB",0,"GB",0
	even

;--------------------------------------------------------------------
; FmtDate - d0 = seconds since 1978 as "28-Nov-26 22:19" at a0 (the
; system's format: dos.library, localised by locale.library)
; Out: a0 at the NUL
;--------------------------------------------------------------------
FmtDate:
	movem.l	d2/a2,-(sp)
	move.l	a0,a2
	lea	-48(sp),sp		; a DateTime, then the time's text
	move.l	d0,d2			; days, minutes, ticks
	move.l	d0,d1
	lsr.l	#7,d1
	divu.w	#675,d1
	and.l	#$ffff,d1
	move.l	d1,(sp)
	mulu.w	#675,d1
	lsl.l	#7,d1
	sub.l	d1,d2
	divu.w	#60,d2
	moveq	#0,d1
	move.w	d2,d1
	move.l	d1,4(sp)
	clr.l	8(sp)
	clr.w	12(sp)			; FORMAT_DOS, no flags
	clr.l	14(sp)			; no day name
	move.l	a2,18(sp)		; the date
	lea	30(sp),a0
	move.l	a0,22(sp)		; the time
	move.l	sp,d1
	DOS	DateToStr
	move.l	a2,a0
.e:	tst.b	(a0)+
	bne.s	.e
	move.b	#' ',-1(a0)
	lea	30(sp),a1		; "22:19:00": without the seconds
	moveq	#4,d0
.t:	move.b	(a1)+,(a0)+
	dbf	d0,.t
	clr.b	(a0)
	lea	48(sp),sp
	movem.l	(sp)+,d2/a2
	rts

;--------------------------------------------------------------------
; Strings
;--------------------------------------------------------------------
; StrLen - a0.  Out: d0 = length (a0 kept)
StrLen:	move.l	a0,d0
.l:	tst.b	(a0)+
	bne.s	.l
	subq.l	#1,a0
	exg	d0,a0
	sub.l	a0,d0
	rts

; StrCopy - a0 to a1.  Out: a1 at the NUL
StrCopy:
.l:	move.b	(a0)+,(a1)+
	bne.s	.l
	subq.l	#1,a1
	rts

; StrCat - a0 after the string at a1.  Out: a1 at the NUL
StrCat:
.e:	tst.b	(a1)+
	bne.s	.e
	subq.l	#1,a1
	bra.s	StrCopy

; StrICmp - compare a0 and a1, ignoring case.  Out: d0 <0, 0, >0
StrICmp:
	move.l	d2,-(sp)
.l:	move.b	(a0)+,d0
	move.b	(a1)+,d2
	bsr.s	.low
	exg	d0,d2
	bsr.s	.low
	exg	d0,d2
	cmp.b	d2,d0
	bne.s	.d
	tst.b	d0
	bne.s	.l
	moveq	#0,d0
	bra.s	.x
.d:	moveq	#0,d1
	move.b	d0,d1
	and.l	#$ff,d2
	sub.l	d2,d1
	move.l	d1,d0
.x:	movem.l	(sp)+,d2
	tst.l	d0
	rts
.low:	cmp.b	#'A',d0
	blo.s	.lx
	cmp.b	#'Z',d0
	bhi.s	.lx
	add.b	#32,d0
.lx:	rts

;--------------------------------------------------------------------
; ErrorMsg - the session's error as text into a0 ("Host not found",
; "The server refused: 550 No such file")
; Out: a0 at the NUL
;--------------------------------------------------------------------
ErrorMsg:
	movem.l	a2-a3,-(sp)
	move.l	a0,a2
	move.l	g_Sess(a4),a3
	moveq	#VXERR_NOCONN,d0
	move.l	a3,d1
	beq.s	.t
	move.l	vxs_Error(a3),d0
	cmp.l	#VXERR_REFUSED,d0	; the server's words say more
	beq.s	.r
	cmp.l	#VXERR_LOGIN,d0
	bne.s	.t
.r:	lea	vxs_Reply(a3),a0
	tst.b	(a0)
	beq.s	.t
	move.l	a2,a1
	bsr	StrCopy
	move.l	a1,a0
	bra.s	.x
.t:	VX	VxErrorText
	move.l	d0,a0
	move.l	a2,a1
	bsr	StrCopy
	move.l	a1,a0
.x:	movem.l	(sp)+,a2-a3
	rts

;--------------------------------------------------------------------
; PutError - "Vectro: <a0>: <the session's error>" on a line
; In:  a0 = what failed (or 0)
;--------------------------------------------------------------------
PutError:
	move.l	a0,-(sp)
	lea	SVectro(pc),a0
	bsr	PutStr
	move.l	(sp)+,d0
	beq.s	.e
	move.l	d0,a0
	bsr	PutStr
	lea	SColon(pc),a0
	bsr	PutStr
.e:	lea	g_Tmp(a4),a0
	bsr	ErrorMsg
	lea	g_Tmp(a4),a0
	bsr	PutStr
	bra	PutNL

SVectro:	dc.b	"Vectro: ",0
SColon:		dc.b	": ",0
	even
