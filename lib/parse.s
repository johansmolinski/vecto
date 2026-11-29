;
; parse.s - listing lines (Unix ls, DOS/Windows, MLSD), ftp:// URLs,
;           dates, error texts.  Pure code: no session, no library
;           base (it is linked into the unit tests too).
;

	include	"vxlib.i"

	xdef	ParseLine,ParseUrl,ErrorText,NowSeconds,DaysFrom,ParseNum
	xdef	ParseMdtm,StrIPrefix,ToLower,SkipSp,SecsToStamp,Div10

	section	code,code

;--------------------------------------------------------------------
; ParseLine - parse a listing line
; In:  a0 = line (changed: the name and link target are cut out),
;      a1 = VxEntry, d0 = now (seconds since 1978: the year of dates
;      given without one)
; Out: d0 = 1 if parsed, 0 if not an entry ("total 12", "." and "..",
;      MLSD's cdir/pdir, anything else)
;--------------------------------------------------------------------
ParseLine:
	movem.l	d2-d7/a2-a3/a5,-(sp)
	move.l	a0,a2
	move.l	a1,a3
	move.l	d0,d7			; now
	clr.l	vxe_Name(a3)
	clr.l	vxe_Link(a3)
	clr.l	vxe_Type(a3)
	clr.l	vxe_Size(a3)
	clr.l	vxe_Date(a3)
	moveq	#-1,d0
	move.l	d0,vxe_Mode(a3)
	; MLSD: "fact=value;fact=value; name" (a ';' before the first blank)
	move.l	a2,a0
.ml:	move.b	(a0)+,d0
	beq.s	.notml
	cmp.b	#' ',d0
	bne.s	.ml
	lea	1(a2),a1
	cmp.l	a1,a0
	beq.s	.notml
	cmp.b	#';',-2(a0)
	bne.s	.notml
	bsr	ParseMlsd
	bra	.x
.notml:	move.b	(a2),d0
	sub.b	#'0',d0
	cmp.b	#9,d0
	bhi.s	.unix
	bsr	ParseDos
	bra	.x
.unix:	bsr	ParseUnix
.x:	tst.l	d0
	beq.s	.out
	move.l	vxe_Name(a3),a0		; "." and ".." are not entries
	cmp.b	#'.',(a0)+
	bne.s	.ok
	tst.b	(a0)
	beq.s	.no
	cmp.b	#'.',(a0)+
	bne.s	.ok
	tst.b	(a0)
	bne.s	.ok
.no:	moveq	#0,d0
	bra.s	.out
.ok:	moveq	#1,d0
.out:	movem.l	(sp)+,d2-d7/a2-a3/a5
	rts

;--------------------------------------------------------------------
; ParseMlsd - a2 = line, a3 = entry, d7 = now.  Out: d0 = 1 if an entry
; (ParseLine's registers)
;--------------------------------------------------------------------
ParseMlsd:
	moveq	#-1,d6			; type not seen yet
.fact:	move.b	(a2),d0
	beq	.no
	cmp.b	#' ',d0			; "; name": the facts end
	beq	.name
	move.l	a2,a0
	lea	FType(pc),a1
	bsr	StrIPrefix
	beq.s	.nt
	move.l	a0,a2
	lea	VDir(pc),a1
	bsr	StrIPrefix
	beq.s	.t1
	moveq	#VXE_DIR,d6
	bra.s	.skip
.t1:	lea	VFile(pc),a1
	bsr	StrIPrefix
	beq.s	.t2
	moveq	#VXE_FILE,d6
	bra.s	.skip
.t2:	lea	VLink(pc),a1		; "OS.unix=symlink", "OS.unix=slink:x"
	bsr	StrIPrefix
	beq.s	.t3
	moveq	#VXE_LINK,d6
	bra.s	.skip
.t3:	moveq	#-2,d6			; cdir, pdir: not entries
	bra.s	.skip
.nt:	lea	FSize(pc),a1
	bsr	StrIPrefix
	beq.s	.ns
	bsr	ParseNum
	move.l	d0,vxe_Size(a3)
	move.l	a0,a2
	bra.s	.skip
.ns:	lea	FModify(pc),a1
	bsr	StrIPrefix
	beq.s	.nm
	bsr	ParseMdtm
	move.l	d0,vxe_Date(a3)
	move.l	a0,a2
	bra.s	.skip
.nm:	lea	FMode(pc),a1		; UNIX.mode=0755 (octal)
	bsr	StrIPrefix
	beq.s	.skip
	moveq	#0,d1
.oct:	move.b	(a0)+,d0
	sub.b	#'0',d0
	cmp.b	#7,d0
	bhi.s	.oe
	lsl.l	#3,d1
	or.b	d0,d1
	bra.s	.oct
.oe:	and.l	#$1ff,d1
	move.l	d1,vxe_Mode(a3)
	subq.l	#1,a0
	move.l	a0,a2
.skip:	move.b	(a2),d0			; to the next fact
	beq.s	.no
	cmp.b	#' ',d0
	beq.s	.name
	addq.l	#1,a2
	cmp.b	#';',d0
	bne.s	.skip
	bra	.fact
.name:	addq.l	#1,a2
	tst.b	(a2)
	beq.s	.no
	move.l	a2,vxe_Name(a3)
	tst.l	d6
	bmi.s	.unk
	move.l	d6,vxe_Type(a3)
	moveq	#1,d0
	rts
.unk:	cmp.l	#-2,d6
	beq.s	.no
	moveq	#1,d0			; no type fact: a file
	rts
.no:	moveq	#0,d0
	rts

FType:		dc.b	"type=",0
FSize:		dc.b	"size=",0
FModify:	dc.b	"modify=",0
FMode:		dc.b	"unix.mode=",0
VDir:		dc.b	"dir;",0
VFile:		dc.b	"file;",0
VLink:		dc.b	"os.unix=s",0
	even

;--------------------------------------------------------------------
; ParseDos - "11-28-26  10:19PM  <DIR>  name" or "... 1234 name"
; (ParseLine's registers)  Out: d0 = 1 if an entry
;--------------------------------------------------------------------
ParseDos:
	move.l	a2,a0
	bsr	Num2			; month
	cmp.b	#'-',(a0)+
	bne	.no
	move.l	d0,d3
	bsr	Num2			; day
	move.l	d0,d4
	cmp.b	#'-',(a0)+
	bne	.no
	bsr	ParseNum		; year
	cmp.l	#100,d0
	bhs.s	.y4
	add.l	#1900,d0
	cmp.l	#1970,d0
	bhs.s	.y4
	add.l	#100,d0
.y4:	move.l	d0,d2
	bsr	SkipSp
	bsr	ParseNum		; hour
	move.l	d0,d5
	cmp.b	#':',(a0)+
	bne	.no
	bsr	Num2
	move.l	d0,d6			; minute
	move.b	(a0),d0
	or.b	#$20,d0
	cmp.b	#'a',d0
	beq.s	.am
	cmp.b	#'p',d0
	bne.s	.time
	cmp.l	#12,d5
	beq.s	.ampm
	add.l	#12,d5
	bra.s	.ampm
.am:	cmp.l	#12,d5			; 12:30AM is 0:30
	bne.s	.ampm
	moveq	#0,d5
.ampm:	addq.l	#2,a0
.time:	move.l	a0,-(sp)
	move.l	d2,d0
	move.l	d3,d1
	move.l	d4,a0
	bsr	DaysFrom
	bmi.s	.nodate
	bsr	DateSecs
	move.l	d0,vxe_Date(a3)
.nodate:
	move.l	(sp)+,a0
	bsr	SkipSp
	cmp.b	#'<',(a0)
	bne.s	.size
	moveq	#VXE_DIR,d0
	move.l	d0,vxe_Type(a3)
.dir:	move.b	(a0)+,d0		; past "<DIR>"
	beq.s	.no
	cmp.b	#'>',d0
	bne.s	.dir
	bra.s	.nm
.size:	moveq	#0,d1			; digits with "," or "."
.sd:	move.b	(a0)+,d0
	cmp.b	#',',d0
	beq.s	.sd
	cmp.b	#'.',d0
	beq.s	.sd
	sub.b	#'0',d0
	cmp.b	#9,d0
	bhi.s	.se
	and.l	#15,d0
	cmp.l	#429496729,d1
	bhi.s	.big
	move.l	d1,d3			; * 10
	lsl.l	#2,d1
	add.l	d3,d1
	add.l	d1,d1
	add.l	d0,d1
	bcc.s	.sd
.big:	moveq	#-1,d1
	bra.s	.sd
.se:	subq.l	#1,a0
	move.l	d1,vxe_Size(a3)
.nm:	cmp.b	#' ',(a0)+		; one or more blanks, then the name
	bne.s	.no
	bsr	SkipSp
	tst.b	(a0)
	beq.s	.no
	move.l	a0,vxe_Name(a3)
	moveq	#1,d0
	rts
.no:	moveq	#0,d0
	rts

;--------------------------------------------------------------------
; ParseUnix - "drwxr-xr-x 2 user group 4096 Nov 28 22:19 name"; the
; group (or more) may be missing: the size is the field before the
; month.  Also "2026-11-28 22:19" dates.  (ParseLine's registers)
; Out: d0 = 1 if an entry
;--------------------------------------------------------------------
ParseUnix:
	move.b	(a2),d0
	moveq	#VXE_DIR,d1
	cmp.b	#'d',d0
	beq.s	.type
	moveq	#VXE_LINK,d1
	cmp.b	#'l',d0
	beq.s	.type
	moveq	#VXE_FILE,d1
	lea	UnixTypes(pc),a0	; a known type letter?
.ty:	move.b	(a0)+,d2
	beq	.no
	cmp.b	d2,d0
	bne.s	.ty
.type:	move.l	d1,vxe_Type(a3)
	; the permissions: 9 letters of rwxsStTl-
	lea	1(a2),a0
	moveq	#0,d2			; the mode
	moveq	#8,d3
.perm:	move.b	(a0)+,d0
	beq	.no
	add.l	d2,d2
	cmp.b	#'-',d0
	beq.s	.pn
	cmp.b	#'S',d0			; set-id without x
	beq.s	.pn
	cmp.b	#'T',d0
	beq.s	.pn
	cmp.b	#' ',d0
	beq	.no
	addq.l	#1,d2
.pn:	dbf	d3,.perm
	move.l	d2,vxe_Mode(a3)
	; the fields: find the date
	move.l	a0,a2
	suba.l	a5,a5			; the field before
.fld:	move.l	a2,a0
	bsr	SkipSp
	tst.b	(a0)
	beq	.no
	move.l	a0,a2			; a field starts here
	bsr	DateField
	tst.l	d0
	bne.s	.date
	move.l	a2,a5
.nf:	move.b	(a2),d0			; past it
	beq	.no
	cmp.b	#' ',d0
	beq.s	.fld
	addq.l	#1,a2
	bra.s	.nf
.date:	; a0 = after the date's last field and one blank: the name
	cmp.l	#1,d0			; (no year: this or the last year)
	bne.s	.dok
	bsr	YearOf
	move.l	d0,d2
	movem.l	a0,-(sp)
	move.l	d4,a0
	move.l	d3,d1
	move.l	d2,d0
	bsr	DaysFrom
	bmi.s	.nod
	bsr	DateSecs
	move.l	d7,d1
	add.l	#2*86400,d1		; in the future: the year before
	cmp.l	d1,d0
	bls.s	.dset
	subq.l	#1,d2
	move.l	d4,a0
	move.l	d3,d1
	move.l	d2,d0
	bsr	DaysFrom
	bmi.s	.nod
	bsr	DateSecs
.dset:	move.l	d0,vxe_Date(a3)
.nod:	movem.l	(sp)+,a0
	bra.s	.size
.dok:	movem.l	a0,-(sp)
	move.l	d4,a0
	move.l	d3,d1
	move.l	d2,d0
	bsr	DaysFrom
	bmi.s	.nod2
	bsr	DateSecs
	move.l	d0,vxe_Date(a3)
.nod2:	movem.l	(sp)+,a0
.size:	move.l	a0,-(sp)
	move.l	a5,d0			; the field before the date
	beq.s	.nosz
	move.l	d0,a0
	bsr	ParseNum
	move.l	d0,vxe_Size(a3)
.nosz:	move.l	(sp)+,a0
	tst.b	(a0)
	beq.s	.no
	move.l	a0,vxe_Name(a3)
	cmp.l	#VXE_LINK,vxe_Type(a3)	; "name -> target"
	bne.s	.yes
.lk:	move.b	(a0)+,d0
	beq.s	.yes
	cmp.b	#' ',d0
	bne.s	.lk
	cmp.b	#'-',(a0)
	bne.s	.lk
	cmp.b	#'>',1(a0)
	bne.s	.lk
	cmp.b	#' ',2(a0)
	bne.s	.lk
	clr.b	-1(a0)
	addq.l	#3,a0
	move.l	a0,vxe_Link(a3)
.yes:	moveq	#1,d0
	rts
.no:	moveq	#0,d0
	rts

UnixTypes:	dc.b	"-bcpsDn",0
	even

; DateField - is a0 the start of a date (and then the name)?
; "Nov 28 22:19 ", "Nov 28  2025 ", "28 Nov 22:19 ", "2026-11-28 22:19 "
; Out: d0 = 0 no; 1 a date without year (d3 = month, d4 = day, d5/d6 =
;      hour/minute), 2 with a year in d2; a0 = the name's start
;      (d5/d6 = 0 if no time).  d2-d6 changed (ParseUnix's scratch).
DateField:
	movem.l	a0,-(sp)
	move.b	(a0),d0
	sub.b	#'0',d0
	cmp.b	#9,d0
	bls.s	.num
	bsr	MonthOf			; "Nov 28"
	beq.s	.no
	move.l	d0,d3
	addq.l	#3,a0
	cmp.b	#' ',(a0)
	bne.s	.no
	bsr	SkipSp
	bsr	Num2
	tst.l	d1
	beq.s	.no
	move.l	d0,d4
	bra.s	.ty
.num:	bsr	ParseNum
	cmp.l	#4,d1			; "2026-11-28"
	beq.s	.iso
	cmp.b	#' ',(a0)		; "28 Nov" (some European servers)
	bne.s	.no
	move.l	d0,d4
	bsr	SkipSp
	bsr	MonthOf
	beq.s	.no
	move.l	d0,d3
	addq.l	#3,a0
	cmp.b	#' ',(a0)
	bne.s	.no
.ty:	bsr	SkipSp			; "22:19" or "2025"
	bsr	ParseNum
	tst.l	d1
	beq.s	.no
	cmp.b	#':',(a0)
	beq.s	.time
	cmp.l	#4,d1
	bne.s	.no
	move.l	d0,d2
	moveq	#0,d5
	moveq	#0,d6
	moveq	#2,d0
	bra.s	.end
.time:	move.l	d0,d5
	addq.l	#1,a0
	bsr	Num2
	move.l	d0,d6
	moveq	#1,d0
.end:	cmp.b	#' ',(a0)+		; one blank before the name
	bne.s	.no
	addq.l	#4,sp
	rts
.iso:	move.l	d0,d2
	cmp.b	#'-',(a0)+
	bne.s	.no
	bsr	Num2
	move.l	d0,d3
	cmp.b	#'-',(a0)+
	bne.s	.no
	bsr	Num2
	move.l	d0,d4
	cmp.b	#' ',(a0)
	bne.s	.no
	bsr	SkipSp
	bsr	ParseNum
	cmp.b	#':',(a0)+
	bne.s	.no
	move.l	d0,d5
	bsr	Num2
	move.l	d0,d6
	moveq	#2,d0
	bra.s	.end
.no:	movem.l	(sp)+,a0
	moveq	#0,d0
	rts

; MonthOf - month name at a0 (3 letters, any case)?
; Out: d0 = 1-12 or 0 (a0 kept)
MonthOf:
	move.b	(a0),d0
	beq.s	.no
	move.b	1(a0),d1
	beq.s	.no
	movem.l	d2-d3/a1,-(sp)
	move.b	2(a0),d2
	or.b	#$20,d0
	or.b	#$20,d1
	or.b	#$20,d2
	lea	Months(pc),a1
	moveq	#1,d3
.m:	cmp.b	(a1),d0
	bne.s	.n
	cmp.b	1(a1),d1
	bne.s	.n
	cmp.b	2(a1),d2
	beq.s	.y
.n:	addq.l	#3,a1
	addq.l	#1,d3
	cmp.l	#12,d3
	bls.s	.m
	moveq	#0,d3
.y:	move.l	d3,d0
	movem.l	(sp)+,d2-d3/a1
	rts
.no:	moveq	#0,d0
	rts

Months:	dc.b	"janfebmaraprmayjunjulaugsepoctnovdec"
	even

; Num2 - up to two digits at a0.  Out: d0 = value, d1 = digits, a0 past
Num2:	move.l	d2,-(sp)
	moveq	#0,d0
	moveq	#0,d1
.l:	cmp.w	#2,d1
	beq.s	.x
	moveq	#0,d2
	move.b	(a0),d2
	sub.b	#'0',d2
	cmp.b	#9,d2
	bhi.s	.x
	addq.l	#1,a0
	addq.l	#1,d1
	mulu.w	#10,d0
	add.l	d2,d0
	bra.s	.l
.x:	movem.l	(sp)+,d2
	rts

;--------------------------------------------------------------------
; ParseNum - an unsigned decimal number at a0 (4 GB and more: $ffffffff)
; Out: d0 = value, d1 = digits, a0 past it
;--------------------------------------------------------------------
ParseNum:
	movem.l	d2-d3,-(sp)
	moveq	#0,d0
	moveq	#0,d1
.l:	moveq	#0,d2
	move.b	(a0),d2
	sub.b	#'0',d2
	cmp.b	#9,d2
	bhi.s	.x
	addq.l	#1,a0
	addq.l	#1,d1
	cmp.l	#-1,d0
	beq.s	.l
	cmp.l	#429496729,d0
	bhi.s	.big
	move.l	d0,d3			; * 10
	lsl.l	#2,d0
	add.l	d3,d0
	add.l	d0,d0
	add.l	d2,d0
	bcc.s	.l
.big:	moveq	#-1,d0
	bra.s	.l
.x:	movem.l	(sp)+,d2-d3
	rts

; SkipSp - a0 past blanks and tabs (d0/d1 kept)
SkipSp:
.l:	cmp.b	#' ',(a0)
	beq.s	.n
	cmp.b	#9,(a0)
	bne.s	.x
.n:	addq.l	#1,a0
	bra.s	.l
.x:	rts

;--------------------------------------------------------------------
; ParseMdtm - "YYYYMMDDHHMMSS" (MDTM, MLSD modify=) at a0
; Out: d0 = seconds since 1978 or 0, a0 past the digits
;--------------------------------------------------------------------
ParseMdtm:
	movem.l	d2-d6,-(sp)
	bsr.s	Num2a
	mulu.w	#100,d0
	move.l	d0,d2
	bsr.s	Num2a
	add.l	d0,d2			; year
	bsr.s	Num2a
	move.l	d0,d3			; month
	bsr.s	Num2a
	move.l	d0,d4			; day
	bsr.s	Num2a
	move.l	d0,d5			; hour
	bsr.s	Num2a
	move.l	d0,d6			; minute
	bsr.s	Num2a
	move.l	d0,-(sp)		; second
.skip:	move.b	(a0),d0			; (".123" fractions)
	cmp.b	#'.',d0
	beq.s	.s
	sub.b	#'0',d0
	cmp.b	#9,d0
	bhi.s	.e
.s:	addq.l	#1,a0
	bra.s	.skip
.e:	move.l	a0,-(sp)
	move.l	d2,d0
	move.l	d3,d1
	move.l	d4,a0
	bsr	DaysFrom
	bmi.s	.bad
	bsr	DateSecs
	add.l	4(sp),d0
	bra.s	.x
.bad:	moveq	#0,d0
.x:	move.l	(sp)+,a0
	addq.l	#4,sp
	movem.l	(sp)+,d2-d6
	rts

; Num2a - exactly two digits at a0.  Out: d0 = value (-1 if not
; digits), a0 past them
Num2a:	moveq	#0,d0
	moveq	#0,d1
	move.b	(a0),d1
	sub.b	#'0',d1
	cmp.b	#9,d1
	bhi.s	.bad
	move.b	1(a0),d0
	sub.b	#'0',d0
	cmp.b	#9,d0
	bhi.s	.bad
	addq.l	#2,a0
	mulu.w	#10,d1
	add.l	d1,d0
	rts
.bad:	moveq	#-1,d0
	rts

;--------------------------------------------------------------------
; DaysFrom - the days from 1.1.1978 to a date
; In:  d0 = year, d1 = month (1-12), a0 = day (1-31)
; Out: d0 = days, -1 if not a date from 1978 to 2105
;--------------------------------------------------------------------
DaysFrom:
	movem.l	d2-d3,-(sp)
	cmp.l	#1978,d0
	blo.s	.bad
	cmp.l	#2105,d0
	bhi.s	.bad
	subq.l	#1,d1
	cmp.l	#11,d1
	bhi.s	.bad
	move.l	a0,d2
	subq.l	#1,d2
	cmp.l	#30,d2
	bhi.s	.bad
	lea	Cum(pc),a1
	move.l	d1,d3
	add.w	d3,d3
	move.w	(a1,d3.w),d3
	and.l	#$ffff,d3
	add.l	d3,d2
	cmp.l	#2,d1			; March or later in a leap year
	blo.s	.nl
	moveq	#3,d3
	and.l	d0,d3
	bne.s	.nl
	cmp.l	#2100,d0
	beq.s	.nl
	addq.l	#1,d2
.nl:	move.l	d0,d3			; 365 a year
	sub.l	#1978,d3
	mulu.w	#365,d3
	add.l	d3,d2
	move.l	d0,d3			; and the leap days before
	subq.l	#1,d3
	lsr.l	#2,d3
	sub.l	#494,d3
	add.l	d3,d2
	cmp.l	#2100,d0
	bls.s	.ok
	subq.l	#1,d2
.ok:	move.l	d2,d0
	bra.s	.x
.bad:	moveq	#-1,d0
.x:	movem.l	(sp)+,d2-d3
	tst.l	d0
	rts

Cum:	dc.w	0,31,59,90,120,151,181,212,243,273,304,334

; DateSecs - d0 = days, d5 = hour, d6 = minute.  Out: d0 = seconds
DateSecs:
	mulu.w	#675,d0			; * 86400 (days: 16 bits)
	lsl.l	#7,d0
	move.l	d5,d1
	mulu.w	#3600,d1
	add.l	d1,d0
	move.l	d6,d1
	mulu.w	#60,d1
	add.l	d1,d0
	rts

; YearOf - the year of d7 (seconds since 1978).  Out: d0
YearOf:
	move.l	d2,-(sp)
	move.l	d7,d1			; days: / 86400
	lsr.l	#7,d1
	divu.w	#675,d1
	and.l	#$ffff,d1
	move.l	#1978,d0
.y:	move.l	#365,d2
	btst	#0,d0
	bne.s	.c
	btst	#1,d0
	bne.s	.c
	cmp.l	#2100,d0
	beq.s	.c
	addq.l	#1,d2
.c:	cmp.l	d2,d1
	blo.s	.x
	sub.l	d2,d1
	addq.l	#1,d0
	bra.s	.y
.x:	movem.l	(sp)+,d2
	rts

;--------------------------------------------------------------------
; NowSeconds - the time now
; In:  a0 = DOSBase
; Out: d0 = seconds since 1.1.1978
;--------------------------------------------------------------------
NowSeconds:
	lea	-12(sp),sp
	move.l	sp,d1
	move.l	a0,a6
	jsr	_LVODateStamp(a6)
	move.l	(sp),d0
	mulu.w	#675,d0
	lsl.l	#7,d0
	move.l	4(sp),d1
	mulu.w	#60,d1
	add.l	d1,d0
	move.l	8(sp),d1
	divu.w	#50,d1
	and.l	#$ffff,d1
	add.l	d1,d0
	lea	12(sp),sp
	rts

;--------------------------------------------------------------------
; ParseUrl - split an ftp:// URL
; In:  a0 = URL, a1 = VxUrl
; Out: d0 = 1 if ok, 0 if malformed or another scheme
;--------------------------------------------------------------------
ParseUrl:
	movem.l	d2-d3/a2-a3/a5,-(sp)
	move.l	a0,a2
	move.l	a1,a3
	move.w	#VXU_SIZEOF/4-1,d0
.clr:	clr.l	(a1)+
	dbf	d0,.clr
	moveq	#21,d0
	move.l	d0,vxu_Port(a3)
	move.l	a2,a0
	bsr	SkipSp
	lea	SFtp(pc),a1
	bsr	StrIPrefix
	bne.s	.auth
	move.l	a0,a1			; another "scheme://"?
.sc:	move.b	(a1)+,d0
	beq.s	.auth
	cmp.b	#'/',d0
	beq.s	.auth
	cmp.b	#':',d0
	bne.s	.sc
	cmp.b	#'/',(a1)
	bne.s	.auth
	cmp.b	#'/',1(a1)
	beq	.bad
.auth:	move.l	a0,a2			; the authority: its end (a5) and
	moveq	#0,d3			; its last '@' (d3)
	move.l	a0,a1
.ae:	move.b	(a1),d0
	beq.s	.aend
	cmp.b	#'/',d0
	beq.s	.aend
	cmp.b	#'@',d0
	bne.s	.an
	move.l	a1,d3
.an:	addq.l	#1,a1
	bra.s	.ae
.aend:	move.l	a1,a5
	tst.l	d3
	beq.s	.host
	move.l	a2,a0			; "user:password@"
	lea	vxu_User(a3),a1
	move.l	#VXU_USER,d0
	move.l	d3,d1
	moveq	#':',d2
	bsr	Decode
	beq	.bad
	cmp.b	#':',(a0)
	bne.s	.nopw
	addq.l	#1,a0
	lea	vxu_Pass(a3),a1
	move.l	#VXU_USER,d0
	move.l	d3,d1
	moveq	#0,d2
	bsr	Decode
	beq	.bad
.nopw:	move.l	d3,a2
	addq.l	#1,a2
.host:	lea	vxu_Host(a3),a1
	move.w	#VXU_HOST-2,d2
.h:	cmp.l	a5,a2
	beq.s	.hend
	move.b	(a2)+,d0
	cmp.b	#':',d0
	beq.s	.port
	bsr	ToLower
	move.b	d0,(a1)+
	dbf	d2,.h
	bra	.bad
.port:	move.l	a2,a0
	bsr	ParseNum
	cmp.l	a5,a0			; nothing but digits
	bne	.bad
	tst.l	d1			; ("host:": the default port)
	beq.s	.hend
	tst.l	d0
	beq	.bad
	cmp.l	#65535,d0
	bhi	.bad
	move.l	d0,vxu_Port(a3)
.hend:	clr.b	(a1)
	tst.b	vxu_Host(a3)
	beq	.bad
	move.l	a5,a0			; the path (after the first /)
	cmp.b	#'/',(a0)
	bne.s	.dir
	addq.l	#1,a0
	move.l	a0,a1
.pe:	tst.b	(a1)+			; (no #fragment: ftp has none, and
	bne.s	.pe			;  # begins Amiga patterns)
	subq.l	#1,a1
.pend:	move.l	a1,d1			; ";type=X" at its end
	sub.l	a0,d1
	cmp.l	#7,d1
	blo.s	.nt
	move.l	a0,-(sp)
	lea	-7(a1),a0
	move.l	a1,-(sp)
	lea	SType(pc),a1
	bsr	StrIPrefix
	move.l	(sp)+,a1
	beq.s	.nt0
	move.b	(a0),d0
	bsr	ToLower
	and.l	#$ff,d0
	move.l	d0,vxu_Type(a3)
	subq.l	#7,a1
.nt0:	move.l	(sp)+,a0
.nt:	move.l	a1,d1
	lea	vxu_Path(a3),a1
	move.l	#VXU_PATH,d0
	moveq	#0,d2
	bsr	Decode
	beq.s	.bad
	lea	vxu_Path(a3),a0
	tst.b	(a0)
	beq.s	.dir
.pl:	tst.b	(a0)+
	bne.s	.pl
	cmp.b	#'/',-2(a0)
	bne.s	.ok
.dir:	moveq	#1,d0
	move.l	d0,vxu_Dir(a3)
.ok:	moveq	#1,d0
.x:	movem.l	(sp)+,d2-d3/a2-a3/a5
	rts
.bad:	moveq	#0,d0
	bra.s	.x

SFtp:	dc.b	"ftp://",0
SType:	dc.b	";type=",0
	even

; Decode - copy with %XX decoded
; In:  a0 = source, d1 = its end, d2 = a character that ends it too (0:
;      none), a1 = destination, d0 = its size
; Out: d0 = 1 ok, 0 too long or CR/LF/NUL in it; a0 = where it stopped
Decode:
	movem.l	d3-d4,-(sp)
	move.l	d0,d3
	subq.l	#1,d3			; (the NUL)
.l:	cmp.l	d1,a0
	bhs.s	.end
	move.b	(a0),d0
	tst.b	d2
	beq.s	.c
	cmp.b	d2,d0
	beq.s	.end
.c:	addq.l	#1,a0
	cmp.b	#'%',d0
	bne.s	.put
	move.b	(a0),d0
	bsr.s	Hex
	bmi.s	.pct
	move.l	d0,d4
	move.b	1(a0),d0
	bsr.s	Hex
	bmi.s	.pct
	lsl.b	#4,d4
	or.b	d4,d0
	addq.l	#2,a0
	cmp.b	#13,d0
	beq.s	.bad
	cmp.b	#10,d0
	beq.s	.bad
	tst.b	d0
	beq.s	.bad
	bra.s	.put
.pct:	moveq	#'%',d0
.put:	subq.l	#1,d3
	bmi.s	.bad
	move.b	d0,(a1)+
	bra.s	.l
.end:	clr.b	(a1)
	moveq	#1,d0
.x:	movem.l	(sp)+,d3-d4
	rts
.bad:	clr.b	(a1)
	moveq	#0,d0
	bra.s	.x

; Hex - d0.b a hex digit?  Out: d0 = 0-15, -1 if not (N set)
Hex:	sub.b	#'0',d0
	cmp.b	#9,d0
	bls.s	.ok
	or.b	#$20,d0
	sub.b	#'a'-'0',d0
	cmp.b	#5,d0
	bhi.s	.no
	add.b	#10,d0
.ok:	and.l	#15,d0
	rts
.no:	moveq	#-1,d0
	rts

;--------------------------------------------------------------------
; StrIPrefix - does a0 start with a1 (ignoring case)?
; Out: d0 = 1 and a0 past the prefix if yes, else d0 = 0 (a0 kept)
;--------------------------------------------------------------------
StrIPrefix:
	movem.l	d2/a2,-(sp)
	move.l	a0,a2
.l:	move.b	(a1)+,d0
	beq.s	.yes
	bsr.s	ToLower
	move.b	d0,d2
	move.b	(a2)+,d0
	bsr.s	ToLower
	cmp.b	d0,d2
	beq.s	.l
	moveq	#0,d0
	bra.s	.x
.yes:	move.l	a2,a0
	moveq	#1,d0
.x:	movem.l	(sp)+,d2/a2
	rts

; ToLower - d0.b to lower case (ASCII and Latin-1); d1/a0/a1 kept
ToLower:
	cmp.b	#'A',d0
	blo.s	.x
	cmp.b	#'Z',d0
	bls.s	.l
	cmp.b	#$c0,d0
	blo.s	.x
	cmp.b	#$de,d0
	bhi.s	.x
	cmp.b	#$d7,d0
	beq.s	.x
.l:	add.b	#32,d0
.x:	rts

;--------------------------------------------------------------------
; ErrorText - the text of VXERR_ code d0.  Out: a0 (d0 kept)
;--------------------------------------------------------------------
ErrorText:
	cmp.l	#VXERR_COUNT,d0
	blo.s	.ok
	moveq	#0,d0
.ok:	lea	Errors(pc),a0
	move.l	d0,d1
	bra.s	.n
.s:	tst.b	(a0)+
	bne.s	.s
.n:	dbf	d1,.s
	rts

Errors:	dc.b	"No error",0
	dc.b	"Out of memory",0
	dc.b	"No TCP/IP stack (bsdsocket.library)",0
	dc.b	"Host not found",0
	dc.b	"Connection failed",0
	dc.b	"Send failed",0
	dc.b	"Receive failed",0
	dc.b	"Connection timed out",0
	dc.b	"Stopped",0
	dc.b	"Not an FTP server",0
	dc.b	"The server refused",0
	dc.b	"File error",0
	dc.b	"Invalid FTP address",0
	dc.b	"Login failed",0
	dc.b	"Not connected",0
	even

;--------------------------------------------------------------------
; SecsToStamp - seconds since 1978 to a DateStamp
; In:  d0 = seconds, a0 = DateStamp (3 longs)
;--------------------------------------------------------------------
SecsToStamp:
	move.l	d2,-(sp)
	move.l	d0,d2
	move.l	d0,d1			; days: / 86400
	lsr.l	#7,d1
	divu.w	#675,d1
	and.l	#$ffff,d1
	move.l	d1,(a0)
	mulu.w	#675,d1			; the rest of the day
	lsl.l	#7,d1
	sub.l	d1,d2
	divu.w	#60,d2			; minutes, seconds
	moveq	#0,d1
	move.w	d2,d1
	move.l	d1,4(a0)
	swap	d2
	mulu.w	#50,d2
	move.l	d2,8(a0)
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
