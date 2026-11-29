;
; vxlib.i - common include for the modules of vectro.library
;
; Register conventions (as in Velox, see CLAUDE.md):
;   a4        = the session (VxSession), never changed inside a call
;   d0-d1/a0-a1/a6 = scratch
;   d2-d7/a2-a3/a5 = kept by every routine
;   Results in d0, the CCR set from d0; failure is 0 (vxs_Error set).
;

	IFND	VXLIB_I
VXLIB_I	SET	1

	include	"exec/types.i"
	include	"exec/libraries.i"
	include	"exec/initializers.i"
	include	"exec/resident.i"
	include	"exec/memory.i"
	include	"dos/dos.i"
	include	"dos/dosextens.i"
	include	"lvo/exec_lib.i"
	include	"lvo/dos_lib.i"
	include	"lvo_bsdsocket.i"
	include	"vectro.i"

VX_VERSION	equ	1
VX_REVISION	equ	0
VERSION_STR	MACRO
	dc.b	"1.0"
	ENDM
VERSION_DATE	MACRO
	dc.b	"29.11.2026"
	ENDM

CBUF_SIZE	equ	1024		; the control connection's read buffer
LINE_MAX	equ	1024		; a reply or listing line kept
DBUF_SIZE	equ	32768		; data transfers
DEF_TIMEOUT	equ	60

; the library base
	RSRESET
vb_Lib		rs.b	LIB_SIZE
vb_SysBase	rs.l	1
vb_DOSBase	rs.l	1
vb_SegList	rs.l	1
VB_SIZEOF	rs.b	0

; the session's private part
	RSSET	VXS_PUBLIC
vxs_SysBase	rs.l	1
vxs_DOSBase	rs.l	1
vxs_OwnSock	rs.l	1		; we opened vxs_SocketBase
vxs_Ctrl		rs.l	1		; control socket, -1 none
vxs_Data		rs.l	1		; data socket, -1 none
vxs_Listen	rs.l	1		; PORT: listening socket, -1 none
vxs_Addr		rs.l	1		; the server's IPv4 address
vxs_Local	rs.l	1		; ours (on the control connection)
vxs_Type		rs.l	1		; TYPE sent: 'A', 'I' or 0
vxs_CPos		rs.l	1		; control read buffer: position,
vxs_CEnd		rs.l	1		; end of the data
vxs_DBuf		rs.l	1		; data buffer (DBUF_SIZE), 0 until used
vxs_LPos		rs.l	1		; listing lines: position in vxs_DBuf,
vxs_LEnd		rs.l	1		; end
vxs_Hook		rs.l	1		; the data hook of the transfer
vxs_File		rs.l	1		; VxGetFile/VxPutFile: the DOS file
vxs_CR		rs.l	1		; ASCII fetch: a CR held back
vxs_Mode		rs.l	1		; VxList mode
vxs_Tick		rs.l	1		; progress: last call (ticks)
vxs_FileDate	rs.l	1		; VxGetFile: the remote file's date
vxs_InFeat	rs.l	1		; FEAT's reply being read
vxs_Sink		rs.l	1		; Xfer: the data's routine
vxs_Now		rs.l	1		; VxList: the time (dates without year)
vxs_SockAddr	rs.b	16
vxs_AddrLen	rs.l	1
vxs_FdSet	rs.l	8		; 256 sockets
vxs_Timeval	rs.l	2
vxs_Entry	rs.b	VXE_SIZEOF
vxs_Cmd		rs.b	LINE_MAX+16	; a command being sent
vxs_Line		rs.b	LINE_MAX	; a reply / listing line read
vxs_CBuf		rs.b	CBUF_SIZE
vxs_LBuf		rs.b	LINE_MAX	; a listing line
VXS_SIZEOF	rs.b	0

; library calls (a6 loaded from the session)
EXEC	MACRO
	move.l	vxs_SysBase(a4),a6
	jsr	_LVO\1(a6)
	ENDM
DOS	MACRO
	move.l	vxs_DOSBase(a4),a6
	jsr	_LVO\1(a6)
	ENDM
SOCK	MACRO
	move.l	vxs_SocketBase(a4),a6
	jsr	_LVO\1(a6)
	ENDM
SETERR	MACRO
	move.l	#\1,vxs_Error(a4)
	ENDM

	ENDC	; VXLIB_I
