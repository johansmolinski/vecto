;
; dir.s - directories read into memory (remote: VxList; local: ExNext),
;         a sorted index of them.  For mget, trees and the GUI.
;

	include	"prog.i"

	xdef	ReadRemoteDir,ReadLocalDir,FreeDir,DirIndex,DirAdd,DirNext

	xref	StrICmp

	xref	G

	section	code,code

;--------------------------------------------------------------------
; ReadRemoteDir - a remote directory into a block
; In:  a0 = path or 0 (the current directory)
; Out: d0 = the block or 0 (the session's vxs_Error)
;--------------------------------------------------------------------
ReadRemoteDir:
	move.l	a2,-(sp)
	move.l	a0,-(sp)
	bsr	NewBlock
	move.l	(sp)+,a1
	beq.s	.x
	move.l	g_Sess(a4),a0
	moveq	#VXL_ENTRIES,d0
	lea	DirHook(pc),a2
	VX	VxList
	tst.l	d0
	bne.s	.ok
	move.l	g_Dir(a4),a0
	bsr	FreeDir
	moveq	#0,d0
	bra.s	.x
.ok:	move.l	g_Dir(a4),d0
.x:	clr.l	g_Dir(a4)
	move.l	(sp)+,a2
	rts

; DirHook - VxList's hook: a1 = VxEntry.  Out: d0 = 0 when out of memory
DirHook:
	movem.l	d2/a4,-(sp)
	move.l	vxs_UserData(a0),a4	; (the window's block or the process's)
	move.l	vxe_Name(a1),a0
	move.l	vxe_Size(a1),d0
	move.l	vxe_Date(a1),d1
	move.l	vxe_Type(a1),d2
	bsr.s	DirAdd
	movem.l	(sp)+,d2/a4
	rts

;--------------------------------------------------------------------
; DirAdd - a record into g_Dir (it grows)
; In:  a0 = name, d0 = size, d1 = date, d2 = type
; Out: d0 = 0 when out of memory
;--------------------------------------------------------------------
DirAdd:
	movem.l	d2-d5/a2-a3,-(sp)
	move.l	a0,a2
	move.l	d0,d3
	move.l	d1,d4
	move.l	a0,a1			; the room needed
.l:	tst.b	(a1)+
	bne.s	.l
	sub.l	a0,a1
	move.l	a1,d5
	add.l	#dr_Name+1,d5
	and.b	#$fe,d5
	move.l	g_Dir(a4),a3
	move.l	db_Used(a3),d0
	add.l	d5,d0
	cmp.l	db_Cap(a3),d0
	bls.s	.room
	move.l	db_Cap(a3),d0		; twice as big
	add.l	d0,d0
	add.l	d5,d0
	move.l	d0,-(sp)
	add.l	#db_Data,d0
	moveq	#MEMF_ANY,d1
	EXEC	AllocVec
	move.l	(sp)+,d1
	tst.l	d0
	beq.s	.fail
	move.l	d0,a1
	move.l	a3,a0
	move.l	d1,-(sp)
	move.l	db_Used(a3),d0
	add.l	#db_Data,d0
	move.l	a1,a3
	EXEC	CopyMem
	move.l	(sp)+,db_Cap(a3)
	move.l	g_Dir(a4),a1
	EXEC	FreeVec
	move.l	a3,g_Dir(a4)
.room:	lea	db_Data(a3),a0
	add.l	db_Used(a3),a0
	add.l	d5,db_Used(a3)
	addq.l	#1,db_Count(a3)
	move.l	d3,(a0)+
	move.l	d4,(a0)+
	move.b	d2,(a0)+
.c:	move.b	(a2)+,(a0)+
	bne.s	.c
	moveq	#1,d0
.x:	movem.l	(sp)+,d2-d5/a2-a3
	rts
.fail:	moveq	#0,d0
	bra.s	.x

; NewBlock - an empty block in g_Dir.  Out: d0 = it or 0
NewBlock:
	move.l	#4096+db_Data,d0
	moveq	#MEMF_ANY,d1
	EXEC	AllocVec
	move.l	d0,g_Dir(a4)
	beq.s	.x
	move.l	d0,a0
	clr.l	(a0)+
	clr.l	(a0)+
	move.l	#4096,(a0)
	tst.l	d0
.x:	rts

; FreeDir - a0 = block or 0
FreeDir:
	move.l	a0,d0
	beq.s	.x
	move.l	a0,a1
	EXEC	FreeVec
.x:	rts

; DirNext - a0 = a record: the next one (Out: a0; d1/a1 kept)
DirNext:
	lea	dr_Name(a0),a0
.l:	tst.b	(a0)+
	bne.s	.l
	move.l	a0,d0
	addq.l	#1,d0
	and.b	#$fe,d0
	move.l	d0,a0
	rts

;--------------------------------------------------------------------
; ReadLocalDir - a local directory into a block
; In:  a0 = path
; Out: d0 = the block or 0
;--------------------------------------------------------------------
ReadLocalDir:
	movem.l	d2-d4/a2,-(sp)
	move.l	a0,d1
	moveq	#ACCESS_READ,d2
	DOS	Lock
	move.l	d0,d4
	beq	.fail
	moveq	#DOS_FIB,d1
	moveq	#0,d2
	DOS	AllocDosObject
	move.l	d0,a2
	tst.l	d0
	beq.s	.unlock
	bsr	NewBlock
	beq.s	.freefib
	move.l	d4,d1
	move.l	a2,d2
	DOS	Examine
	tst.l	d0
	beq.s	.done
.next:	move.l	d4,d1
	move.l	a2,d2
	DOS	ExNext
	tst.l	d0
	beq.s	.done
	moveq	#VXE_FILE,d2
	tst.l	fib_DirEntryType(a2)
	bmi.s	.f
	moveq	#VXE_DIR,d2
.f:	move.l	fib_DateStamp(a2),d1		; the date in seconds
	mulu.w	#675,d1
	lsl.l	#7,d1
	move.l	fib_DateStamp+4(a2),d0
	mulu.w	#60,d0
	add.l	d0,d1
	move.l	fib_DateStamp+8(a2),d0
	divu.w	#50,d0
	and.l	#$ffff,d0
	add.l	d0,d1
	move.l	fib_Size(a2),d0
	lea	fib_FileName(a2),a0
	bsr	DirAdd
	bne.s	.next
	move.l	g_Dir(a4),a0
	bsr	FreeDir
	clr.l	g_Dir(a4)
.done:
.freefib:
	moveq	#DOS_FIB,d1
	move.l	a2,d2
	DOS	FreeDosObject
.unlock:
	move.l	d4,d1
	DOS	UnLock
	move.l	g_Dir(a4),d0
	clr.l	g_Dir(a4)
	bra.s	.x
.fail:	moveq	#0,d0
.x:	movem.l	(sp)+,d2-d4/a2
	tst.l	d0
	rts

;--------------------------------------------------------------------
; DirIndex - the records of a block, sorted: drawers first, then by
; name (ignoring case)
; In:  a0 = block
; Out: d0 = an array of record pointers, 0 at its end (FreeVec it),
;      or 0 when out of memory
;--------------------------------------------------------------------
DirIndex:
	movem.l	d2-d7/a2-a3/a5,-(sp)
	move.l	a0,a2
	move.l	db_Count(a2),d7
	move.l	d7,d0
	addq.l	#1,d0
	lsl.l	#2,d0
	moveq	#MEMF_ANY,d1
	EXEC	AllocVec
	tst.l	d0
	beq	.x
	move.l	d0,a3
	move.l	a3,a1			; the pointers
	lea	db_Data(a2),a0
	move.l	d7,d2
	bra.s	.f1
.f:	move.l	a0,(a1)+
	bsr	DirNext
.f1:	subq.l	#1,d2
	bpl.s	.f
	clr.l	(a1)
	; shell sort (gaps n/2, n/4 ... 1; fast enough for a few
	; thousand entries on a 68000)
	move.l	d7,d6			; the gap
.gap:	lsr.l	#1,d6
	beq.s	.done
	move.l	d6,d5			; i = gap .. n-1
.i:	cmp.l	d7,d5
	bhs.s	.gap
	move.l	d5,d0
	lsl.l	#2,d0
	move.l	(a3,d0.l),a5		; the one to place
	move.l	d5,d4			; j = i
.j:	cmp.l	d6,d4
	blo.s	.put
	move.l	d4,d0
	sub.l	d6,d0
	lsl.l	#2,d0
	move.l	(a3,d0.l),a0		; [j - gap]
	move.l	a5,a1
	bsr.s	Compare
	ble.s	.put
	move.l	d4,d0
	sub.l	d6,d0
	lsl.l	#2,d0
	move.l	(a3,d0.l),d1
	move.l	d4,d0
	lsl.l	#2,d0
	move.l	d1,(a3,d0.l)
	sub.l	d6,d4
	bra.s	.j
.put:	move.l	d4,d0
	lsl.l	#2,d0
	move.l	a5,(a3,d0.l)
	addq.l	#1,d5
	bra.s	.i
.done:	move.l	a3,d0
.x:	movem.l	(sp)+,d2-d7/a2-a3/a5
	rts

; Compare - records a0, a1.  Out: d0 > 0 if a0 goes after a1
Compare:
	moveq	#0,d0			; drawers (and links) first
	moveq	#0,d1
	cmp.b	#VXE_FILE,dr_Type(a0)
	seq	d0
	cmp.b	#VXE_FILE,dr_Type(a1)
	seq	d1
	sub.b	d1,d0
	beq.s	.name
	ext.w	d0
	ext.l	d0
	neg.l	d0
	tst.l	d0
	rts
.name:	lea	dr_Name(a0),a0
	lea	dr_Name(a1),a1
	jmp	StrICmp
