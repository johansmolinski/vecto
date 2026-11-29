;
; vxlib.i - common include for the modules of vectro.library
;
; Register conventions (as in Velox, see CLAUDE.md):
;   a4        = the session (VxSession), never changed inside a call
;   d0-d1/a0-a1/a6 = scratch
;   d2-d7/a2-a3/a5 = kept by every routine
;   Results in d0, the CCR set from d0; failure is 0 (vs_Error set).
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
	RSSET	VS_PUBLIC
vs_SysBase	rs.l	1
vs_DOSBase	rs.l	1
vs_OwnSock	rs.l	1		; we opened vs_SocketBase
vs_Ctrl		rs.l	1		; control socket, -1 none
vs_Data		rs.l	1		; data socket, -1 none
vs_Listen	rs.l	1		; PORT: listening socket, -1 none
vs_Addr		rs.l	1		; the server's IPv4 address
vs_Local	rs.l	1		; ours (on the control connection)
vs_Type		rs.l	1		; TYPE sent: 'A', 'I' or 0
vs_CPos		rs.l	1		; control read buffer: position,
vs_CEnd		rs.l	1		; end of the data
vs_DBuf		rs.l	1		; data buffer (DBUF_SIZE), 0 until used
vs_LPos		rs.l	1		; listing lines: position in vs_DBuf,
vs_LEnd		rs.l	1		; end
vs_Hook		rs.l	1		; the data hook of the transfer
vs_File		rs.l	1		; VxGetFile/VxPutFile: the DOS file
vs_CR		rs.l	1		; ASCII fetch: a CR held back
vs_Mode		rs.l	1		; VxList mode
vs_Tick		rs.l	1		; progress: last call (ticks)
vs_FileDate	rs.l	1		; VxGetFile: the remote file's date
vs_InFeat	rs.l	1		; FEAT's reply being read
vs_Sink		rs.l	1		; Xfer: the data's routine
vs_Now		rs.l	1		; VxList: the time (dates without year)
vs_SockAddr	rs.b	16
vs_AddrLen	rs.l	1
vs_FdSet	rs.l	8		; 256 sockets
vs_Timeval	rs.l	2
vs_Entry	rs.b	VE_SIZEOF
vs_Cmd		rs.b	LINE_MAX+16	; a command being sent
vs_Line		rs.b	LINE_MAX	; a reply / listing line read
vs_CBuf		rs.b	CBUF_SIZE
vs_LBuf		rs.b	LINE_MAX	; a listing line
VS_SIZEOF	rs.b	0

; library calls (a6 loaded from the session)
EXEC	MACRO
	move.l	vs_SysBase(a4),a6
	jsr	_LVO\1(a6)
	ENDM
DOS	MACRO
	move.l	vs_DOSBase(a4),a6
	jsr	_LVO\1(a6)
	ENDM
SOCK	MACRO
	move.l	vs_SocketBase(a4),a6
	jsr	_LVO\1(a6)
	ENDM
SETERR	MACRO
	move.l	#\1,vs_Error(a4)
	ENDM

	ENDC	; VXLIB_I
