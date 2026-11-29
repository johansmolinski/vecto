;
; net.s - sockets: connecting (non-blocking), waiting through
;         WaitSelect (or the program's hook), sending, the control
;         connection's buffered reading.  After Velox's conn.s.
;

	include	"vxlib.i"

	xdef	NetConnect,SockConnect,WaitSock,SendAll,CloseSock
	xdef	CtrlReadLine,CtrlGetByte,SockSetup,NetListen,NetAccept

AF_INET		equ	2
SOCK_STREAM	equ	1
INADDR_NONE	equ	-1
FIONBIO		equ	$8004667e
SOL_SOCKET	equ	$ffff
SO_ERROR	equ	$1007
SO_RCVBUF	equ	$1002
SO_SNDBUF	equ	$1001

	section	code,code

;--------------------------------------------------------------------
; NetConnect - look up a host and connect to it
; In:  a0 = host name or dotted IP, d0 = port
; Out: d0 = socket, -1 on failure (vxs_Error); vxs_Addr = the address
;--------------------------------------------------------------------
NetConnect:
	movem.l	d2/a2,-(sp)
	move.l	a0,a2
	move.l	d0,d2
	SOCK	inet_addr
	cmp.l	#INADDR_NONE,d0
	bne.s	.addr
	move.l	a2,a0			; (this blocks)
	SOCK	gethostbyname
	tst.l	d0
	beq.s	.nores
	move.l	d0,a0
	move.l	16(a0),a0		; h_addr_list
	move.l	(a0),d0
	beq.s	.nores
	move.l	d0,a0
	move.l	(a0),d0
.addr:	move.l	d0,vxs_Addr(a4)
	move.l	d2,d1
	bsr.s	SockConnect
.x:	movem.l	(sp)+,d2/a2
	rts
.nores:	SETERR	VXERR_RESOLVE
	moveq	#-1,d0
	bra.s	.x

;--------------------------------------------------------------------
; SockConnect - connect a new socket (non-blocking)
; In:  d0 = IPv4 address, d1 = port
; Out: d0 = socket, -1 on failure (vxs_Error)
;--------------------------------------------------------------------
SockConnect:
	movem.l	d2-d3,-(sp)
	lea	vxs_SockAddr(a4),a0
	move.b	#16,(a0)		; sin_len
	move.b	#AF_INET,1(a0)
	move.w	d1,2(a0)
	move.l	d0,4(a0)
	clr.l	8(a0)
	clr.l	12(a0)
	bsr	NewSocket
	move.l	d0,d3
	bmi.s	.fail
	lea	vxs_SockAddr(a4),a0
	moveq	#16,d1
	SOCK	connect
	tst.l	d0
	bpl.s	.ok			; at once (EINPROGRESS otherwise)
	move.l	d3,d0			; writable: connected or failed
	moveq	#1,d1
	bsr	WaitSock
	beq.s	.close
	clr.l	-(sp)			; SO_ERROR says which
	pea	4.w
	move.l	d3,d0
	move.l	#SOL_SOCKET,d1
	move.l	#SO_ERROR,d2
	lea	4(sp),a0
	move.l	sp,a1
	SOCK	getsockopt
	addq.l	#4,sp
	move.l	(sp)+,d1
	tst.l	d0
	bmi.s	.refused
	tst.l	d1
	bne.s	.refused
.ok:	move.l	d3,d0
.x:	movem.l	(sp)+,d2-d3
	rts
.refused:
	SETERR	VXERR_CONNECT
.close:	move.l	d3,d0
	SOCK	CloseSocket
.fail:	moveq	#-1,d0
	bra.s	.x

; NewSocket - a non-blocking TCP socket.  Out: d0 = socket, -1 (vxs_Error)
NewSocket:
	move.l	d2,-(sp)
	moveq	#AF_INET,d0
	moveq	#SOCK_STREAM,d1
	moveq	#0,d2
	SOCK	socket
	move.l	d0,d2
	bmi.s	.fail
	bsr.s	SockSetup
	move.l	d2,d0
.x:	movem.l	(sp)+,d2
	rts
.fail:	SETERR	VXERR_CONNECT
	moveq	#-1,d0
	bra.s	.x

; SockSetup - socket d0: non-blocking, a big receive buffer (d0 kept)
SockSetup:
	movem.l	d0/d2-d4,-(sp)
	move.l	d0,d4
	pea	1.w
	move.l	sp,a0
	move.l	#FIONBIO,d1
	SOCK	IoctlSocket
	move.l	#DBUF_SIZE,(sp)		; (fewer, bigger reads)
	move.l	d4,d0
	move.l	#SOL_SOCKET,d1
	move.l	#SO_RCVBUF,d2
	move.l	sp,a0
	moveq	#4,d3
	SOCK	setsockopt
	addq.l	#4,sp
	movem.l	(sp)+,d0/d2-d4
	rts

;--------------------------------------------------------------------
; WaitSock - wait until a socket is readable (d1 = 0) or writable (1)
; In:  d0 = socket, d1 = direction
; Out: d0 = 1 ready, 0 on a timeout, a stop or an error (vxs_Error)
;--------------------------------------------------------------------
WaitSock:
	movem.l	d2-d4/a2-a3,-(sp)
	move.l	vxs_WaitHook(a4),a1
	cmp.w	#0,a1
	beq.s	.own
	clr.l	vxs_Error(a4)		; (the hook may say why it failed)
	move.l	a4,a0
	jsr	(a1)
	tst.l	d0
	bne.s	.ready
	tst.l	vxs_Error(a4)
	bne.s	.fail
	SETERR	VXERR_ABORT
	bra.s	.fail
.own:	move.l	d0,d2			; socket
	move.l	d1,d4
.again:	lea	vxs_FdSet(a4),a0
	moveq	#7,d1
.clr:	clr.l	(a0)+
	dbf	d1,.clr
	lea	vxs_FdSet(a4),a0
	move.l	d2,d1
	lsr.l	#5,d1			; long index
	lsl.l	#2,d1
	add.l	d1,a0
	move.l	(a0),d1
	bset	d2,d1			; bit = socket & 31
	move.l	d1,(a0)
	lea	vxs_Timeval(a4),a3
	move.l	vxs_Timeout(a4),(a3)
	clr.l	4(a3)
	move.l	vxs_SigMask(a4),d0	; in: the signals to wait for
	or.l	#SIGBREAKF_CTRL_C,d0
	move.l	d0,-(sp)
	move.l	sp,d1			; out: those received
	move.l	d2,d0
	addq.l	#1,d0			; nfds
	lea	vxs_FdSet(a4),a0		; read set ...
	suba.l	a1,a1
	tst.l	d4
	beq.s	.rd
	move.l	a0,a1			; ... or write set
	suba.l	a0,a0
.rd:	suba.l	a2,a2
	SOCK	WaitSelect
	move.l	(sp)+,d3		; signals received
	tst.l	d0
	bgt.s	.ready
	bmi.s	.err
	tst.l	d3			; 0: a timeout or a signal
	beq.s	.timeout
	move.l	d3,d0
	and.l	#SIGBREAKF_CTRL_C,d0
	bne.s	.abort
	move.l	vxs_SigHook(a4),d1
	beq.s	.abort
	move.l	d1,a1
	move.l	a4,a0
	move.l	d3,d0
	jsr	(a1)
	tst.l	d0
	beq.s	.again			; handled: wait on
.abort:	SETERR	VXERR_ABORT
	bra.s	.fail
.timeout:
	SETERR	VXERR_TIMEOUT
	bra.s	.fail
.err:	SETERR	VXERR_RECV
.fail:	moveq	#0,d0
	bra.s	.x
.ready:	moveq	#1,d0
.x:	movem.l	(sp)+,d2-d4/a2-a3
	rts

;--------------------------------------------------------------------
; SendAll - send all bytes
; In:  d0 = socket, a0 = data, d1 = length
; Out: d0 = 1, 0 on failure (vxs_Error)
;--------------------------------------------------------------------
SendAll:
	movem.l	d2-d4/a2,-(sp)
	move.l	d0,d4
	move.l	a0,a2
	move.l	d1,d3
.l:	tst.l	d3
	beq.s	.ok
	move.l	d4,d0
	moveq	#1,d1
	bsr	WaitSock
	beq.s	.fail
	move.l	d4,d0
	move.l	a2,a0
	move.l	d3,d1
	moveq	#0,d2
	SOCK	send
	tst.l	d0
	ble.s	.err
	add.l	d0,a2
	sub.l	d0,d3
	bra.s	.l
.ok:	moveq	#1,d0
.x:	movem.l	(sp)+,d2-d4/a2
	rts
.err:	SETERR	VXERR_SEND
.fail:	moveq	#0,d0
	bra.s	.x

; CloseSock - close the socket in the long at a0 (if any), set it to -1
CloseSock:
	move.l	(a0),d0
	bmi.s	.x
	moveq	#-1,d1
	move.l	d1,(a0)
	SOCK	CloseSocket
.x:	rts

;--------------------------------------------------------------------
; CtrlGetByte - a byte from the control connection
; Out: d0 = byte (0-255), -1 at its end or on an error (vxs_Error)
;--------------------------------------------------------------------
CtrlGetByte:
	move.l	vxs_CPos(a4),d0
	cmp.l	vxs_CEnd(a4),d0
	blo.s	.have
	move.l	d2,-(sp)
	clr.l	vxs_CPos(a4)
	clr.l	vxs_CEnd(a4)
	move.l	vxs_Ctrl(a4),d0
	bmi.s	.eof
	moveq	#0,d1
	bsr	WaitSock
	beq.s	.eof
	move.l	vxs_Ctrl(a4),d0
	lea	vxs_CBuf(a4),a0
	move.l	#CBUF_SIZE,d1
	moveq	#0,d2
	SOCK	recv
	tst.l	d0
	bgt.s	.got
	bmi.s	.err
	SETERR	VXERR_RECV		; closed by the server
	bra.s	.eof
.err:	SETERR	VXERR_RECV
.eof:	movem.l	(sp)+,d2
	moveq	#-1,d0
	rts
.got:	move.l	d0,vxs_CEnd(a4)
	movem.l	(sp)+,d2
	moveq	#0,d0
.have:	moveq	#0,d1
	lea	vxs_CBuf(a4),a0
	move.b	(a0,d0.l),d1
	addq.l	#1,d0
	move.l	d0,vxs_CPos(a4)
	move.l	d1,d0
	rts

;--------------------------------------------------------------------
; CtrlReadLine - a line from the control connection, without CR/LF
; (the rest of an over-long line is dropped)
; In:  a1 = destination, d0 = its size
; Out: d0 = the line's length, -1 if the connection ended (vxs_Error)
;--------------------------------------------------------------------
CtrlReadLine:
	movem.l	d2-d3/a2-a3,-(sp)
	move.l	a1,a3
	move.l	a1,a2
	move.l	d0,d3
	subq.l	#1,d3			; room for the NUL
.l:	bsr	CtrlGetByte
	tst.l	d0
	bmi.s	.eof
	cmp.b	#10,d0
	beq.s	.end
	cmp.b	#13,d0
	beq.s	.l
	tst.l	d3
	beq.s	.l
	move.b	d0,(a2)+
	subq.l	#1,d3
	bra.s	.l
.eof:	clr.b	(a2)
	moveq	#-1,d0
	bra.s	.x
.end:	clr.b	(a2)
	move.l	a2,d0
	sub.l	a3,d0
.x:	movem.l	(sp)+,d2-d3/a2-a3
	rts

;--------------------------------------------------------------------
; NetListen - a socket listening on our address (vxs_Local), any port
; Out: d0 = socket, -1 on failure (vxs_Error); d1 = its port
;--------------------------------------------------------------------
NetListen:
	movem.l	d2-d3,-(sp)
	bsr	NewSocket
	move.l	d0,d3
	bmi.s	.fail
	lea	vxs_SockAddr(a4),a0
	move.b	#16,(a0)
	move.b	#AF_INET,1(a0)
	clr.w	2(a0)
	move.l	vxs_Local(a4),4(a0)
	clr.l	8(a0)
	clr.l	12(a0)
	move.l	d3,d0
	moveq	#16,d1
	SOCK	bind
	tst.l	d0
	bmi.s	.close
	move.l	d3,d0
	moveq	#1,d1
	SOCK	listen
	tst.l	d0
	bmi.s	.close
	moveq	#16,d0
	move.l	d0,vxs_AddrLen(a4)
	move.l	d3,d0
	lea	vxs_SockAddr(a4),a0
	lea	vxs_AddrLen(a4),a1
	SOCK	getsockname
	tst.l	d0
	bmi.s	.close
	moveq	#0,d1
	move.w	vxs_SockAddr+2(a4),d1
	move.l	d3,d0
	bra.s	.x
.close:	SETERR	VXERR_CONNECT
	move.l	d3,d0
	SOCK	CloseSocket
.fail:	moveq	#-1,d0
.x:	movem.l	(sp)+,d2-d3
	rts

;--------------------------------------------------------------------
; NetAccept - wait for a connection to listening socket d0, take it
; Out: d0 = the new socket, -1 on failure (vxs_Error)
;--------------------------------------------------------------------
NetAccept:
	move.l	d2,-(sp)
	move.l	d0,d2
	moveq	#0,d1
	bsr	WaitSock
	beq.s	.fail
	moveq	#16,d0
	move.l	d0,vxs_AddrLen(a4)
	move.l	d2,d0
	lea	vxs_SockAddr(a4),a0
	lea	vxs_AddrLen(a4),a1
	SOCK	accept
	tst.l	d0
	bmi.s	.err
	bsr	SockSetup
	bra.s	.x
.err:	SETERR	VXERR_CONNECT
.fail:	moveq	#-1,d0
.x:	movem.l	(sp)+,d2
	rts
