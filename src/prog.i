;
; prog.i - common include for every module of Vecto (the program)
;
; Register conventions (as in Velox, see CLAUDE.md):
;   a4        = the global block G, never changed
;   d0-d1/a0-a1/a6 = scratch
;   d2-d7/a2-a3/a5 = kept by every routine
;   Results in d0, the CCR set from d0 unless the header says otherwise.
;

	IFND	VECTO_PROG_I
VECTO_PROG_I	SET	1

	include	"exec/types.i"
	include	"exec/memory.i"
	include	"exec/lists.i"
	include	"exec/nodes.i"
	include	"dos/dos.i"
	include	"dos/dosextens.i"
	include	"dos/rdargs.i"
	include	"intuition/intuition.i"
	include	"graphics/rastport.i"
	include	"graphics/text.i"
	include	"workbench/startup.i"
	include	"utility/tagitem.i"
	include	"libraries/gadtools.i"
	include	"libraries/asl.i"
	include	"lvo/exec_lib.i"
	include	"lvo/dos_lib.i"
	include	"lvo/intuition_lib.i"
	include	"lvo/graphics_lib.i"
	include	"lvo/gadtools_lib.i"
	include	"lvo/asl_lib.i"
	include	"vecto.i"

VERSION_STR	MACRO
	dc.b	"0.1.1"
	ENDM
VERSION_DATE	MACRO
	dc.b	"30.11.2026"
	ENDM

PATH_MAX	equ	1024
LINE_MAX	equ	1024
OUT_SIZE	equ	1024
ARGV_MAX	equ	8		; words of an interactive command
STATUS_MAX	equ	160
IDLE_CHECK	equ	5		; s idle: NOOP before the next command
NOOP_WAIT	equ	10		; s for its reply (else: gone)

RC_OK		equ	0
RC_WARN		equ	5
RC_ERROR	equ	10
RC_FAIL		equ	20

; a directory read into memory (dir.s): a block of records
	RSRESET
db_Count	rs.l	1
db_Used		rs.l	1		; bytes, from db_Data
db_Cap		rs.l	1
db_Data		rs.b	0
	RSRESET
dr_Size		rs.l	1
dr_Date		rs.l	1
dr_Type		rs.b	1		; VXE_
dr_Name		rs.b	0		; NUL terminated, then even

; ReadArgs (main.s)
	RSRESET
ARG_URL		rs.l	1
ARG_FILES	rs.l	1
ARG_TO		rs.l	1
ARG_PUT		rs.l	1
ARG_LIST	rs.l	1
ARG_ALL		rs.l	1
ARG_RESUME	rs.l	1
ARG_ASCII	rs.l	1
ARG_ACTIVE	rs.l	1
ARG_QUIET	rs.l	1
ARG_VERBOSE	rs.l	1
ARG_USER	rs.l	1
ARG_PASSWORD	rs.l	1
ARG_CMD		rs.l	1
ARG_GUI		rs.l	1
ARG_LOG		rs.l	1
ARG_COUNT	rs.b	0

; the GUI's gadgets
GID_URL		equ	0
GID_CONNECT	equ	1
GID_RPATH	equ	2
GID_LPATH	equ	3
GID_RLIST	equ	4
GID_LLIST	equ	5
GID_RPARENT	equ	6
GID_GET		equ	7
GID_DELETE	equ	8
GID_MKDIR	equ	9
GID_RENAME	equ	10
GID_LPARENT	equ	11
GID_PUT		equ	12
GID_DRAWER	equ	13
GID_RELOAD	equ	14
GID_STOP	equ	15
GID_COUNT	equ	16
SITES_MAX	equ	20

; a list in the GUI (remote, local)
	RSRESET
sd_Dir		rs.l	1		; the directory read (dir.s)
sd_Index	rs.l	1		; its records, as listed
sd_Nodes	rs.l	1		; the list's nodes
sd_Sel		rs.l	1		; selected, -1 none
sd_Secs		rs.l	1		; the last click
sd_Micros	rs.l	1
sd_Gad		rs.l	1		; GID_RLIST or GID_LLIST
sd_List		rs.b	LH_SIZE
		rs.w	1
SD_SIZEOF	rs.b	0

; a transfer for the transfer process (bg.s): what the window asked for
JK_GET		equ	0
JK_PUT		equ	1
JR_OK		equ	0		; j_Result
JR_FAILED	equ	1
JR_NOCONN	equ	2		; no second connection: the window's
	RSRESET
j_Next		rs.l	1
j_Kind		rs.l	1		; JK_
j_Tree		rs.l	1		; a directory, with all in it
j_Resume	rs.l	1
j_VxFlags	rs.l	1		; VXF_ASCII, VXF_ACTIVE
j_Result	rs.l	1		; JR_
j_Url		rs.b	VXU_SIZEOF	; the site (host, port, user, password)
j_RDir		rs.b	PATH_MAX	; the remote directory
j_Name		rs.b	PATH_MAX	; the entry in it
j_Local		rs.b	PATH_MAX	; the local file or drawer
j_Text		rs.b	STATUS_MAX	; the outcome ("1 file fetched, 2 KB")
J_SIZEOF	rs.b	0

; g_BgEvents
EV_PROG		equ	1		; g_BgText, g_BgPct are new

;--------------------------------------------------------------------
; The global block
;--------------------------------------------------------------------
	RSRESET
g_SysBase	rs.l	1
g_DOSBase	rs.l	1
g_VxBase	rs.l	1
g_IntuitionBase	rs.l	1
g_GfxBase	rs.l	1
g_GadToolsBase	rs.l	1
g_AslBase	rs.l	1
g_IconBase	rs.l	1
g_WBMsg		rs.l	1
g_StdOut	rs.l	1
g_StdIn		rs.l	1
g_RDArgs	rs.l	1
g_Args		rs.l	ARG_COUNT/4
g_Sess		rs.l	1		; the library's session
g_Rc		rs.l	1		; the return code
g_Gui		rs.l	1		; the GUI runs (not the Shell)
g_Tty		rs.l	1		; the output is a console
g_Prompt	rs.l	1		; the input is a console: prompt
g_Quiet		rs.l	1
g_Verbose	rs.l	1		; show all the server's replies
g_Chatty	rs.l	1		; an interactive session or CMD=
g_Echo		rs.l	1		; show the replies now (g_Chatty)
g_Resume	rs.l	1
g_Progress	rs.l	1		; progress lines (a console, not QUIET)
g_Break		rs.l	1		; Ctrl-C seen: stop the batch
g_OutPos	rs.l	1
g_ProgStart	rs.l	1		; the transfer's start (ticks)
g_ProgLast	rs.l	1		; the last progress shown (ticks)
g_ProgName	rs.l	1		; the file being transferred
g_ProgFn	rs.l	1		; the front end's progress routine
g_SayFn		rs.l	1		; ... its routine for a line (a0)
g_Linked	rs.l	1		; connected by the user: Revive
g_Used		rs.l	1		; the connection's last check (Ticks)
g_Files		rs.l	1		; files transferred in a batch
g_Failed	rs.l	1		; ... and those that failed
g_BatchBytes	rs.l	1		; bytes in a batch
g_Dir		rs.l	1		; dir.s: the block being filled
g_Pattern	rs.l	1		; a parsed pattern (mget)
g_Argc		rs.l	1
g_Rest		rs.l	1		; the command line after its first word
g_QuitReq	rs.l	1		; quit the interactive loop
g_OrigDir	rs.l	1		; the Shell's current directory
g_Script	rs.l	1		; commands not typed: stop at an error
g_Argv		rs.l	ARGV_MAX
g_StackSwap	rs.l	3
g_Url		rs.b	VXU_SIZEOF
g_Line		rs.b	LINE_MAX	; an interactive command
g_Raw		rs.b	LINE_MAX	; ... as typed
g_Remote	rs.b	PATH_MAX
g_Local		rs.b	PATH_MAX
g_Tmp		rs.b	PATH_MAX
g_Status	rs.b	STATUS_MAX
g_OutBuf	rs.b	OUT_SIZE
; the GUI (gui.s)
g_Screen	rs.l	1
g_VisualInfo	rs.l	1
g_DrawInfo	rs.l	1
g_Pens		rs.l	1		; its pens
g_Window	rs.l	1
g_WinSig	rs.l	1
g_GadList	rs.l	1
g_LastGad	rs.l	1
g_GadFail	rs.l	1
g_AskGads	rs.l	1		; AskString's gadgets
g_Focus		rs.l	1		; the list the keys move in: 0 remote
g_LogFH		rs.l	1		; LOG=: events (tests)
g_BarPct	rs.l	1		; the bar shown (-1 none)
g_Gads		rs.l	GID_COUNT
g_Menu		rs.l	1
g_NewMenus	rs.l	1
g_Font		rs.l	1		; the screen's TextAttr
g_FontY		rs.l	1
g_FontX		rs.l	1
g_Baseline	rs.l	1
g_StatX		rs.l	1		; the status line
g_StatY		rs.l	1
g_StatW		rs.l	1
g_BarX		rs.l	1		; the progress bar
g_BarY		rs.l	1
g_BarW		rs.l	1
g_BarH		rs.l	1
g_Stop		rs.l	1		; Stop pressed during a transfer
g_Busy		rs.l	1		; a transfer or listing runs
g_Sites		rs.l	1		; the sites' text (AllocVec)
g_SiteN		rs.l	1
g_SiteUrl	rs.l	SITES_MAX
g_RSide		rs.b	SD_SIZEOF	; the remote list
g_LSide		rs.b	SD_SIZEOF	; the local list
g_NewGad	rs.b	gng_SIZEOF
g_LPath		rs.b	PATH_MAX	; the local drawer
g_RPath		rs.b	PATH_MAX	; the remote directory (Revive's)
g_Site		rs.b	PATH_MAX	; the address typed
g_Ask		rs.b	PATH_MAX	; AskString's text
g_Title		rs.b	STATUS_MAX
; transfers in the background (bg.s): a process with its own copy of
; this block and its own session.  The window's block holds the queue;
; the process reaches it through g_Main, under Forbid.
g_Main		rs.l	1		; (the process's block) the window's
g_BgProc	rs.l	1		; the process (1: being started), or 0
g_BgTask	rs.l	1		; the window's task, signalled
g_BgMask	rs.l	1		; ... with this signal (0: none)
g_BgNew		rs.l	1		; the block of the process started
g_BgHead	rs.l	1		; the jobs waiting
g_BgQueued	rs.l	1		; ... how many
g_BgDone	rs.l	1		; jobs finished, for the window
g_BgEvents	rs.l	1		; EV_
g_BgPct		rs.l	1		; the progress bar, -1 none
g_BgFall	rs.l	1		; jobs for the window's own connection
g_OneConn	rs.l	1		; the site allows one connection
g_DirtyL	rs.l	1		; the local list to read again
g_DirtyR	rs.l	1		; the remote list to read again
g_XferX		rs.l	1		; the transfer line
g_XferY		rs.l	1
g_XferW		rs.l	1
g_XText		rs.b	STATUS_MAX	; its text
g_BgText	rs.b	STATUS_MAX	; the process's progress text
g_SIZEOF	rs.b	0

;--------------------------------------------------------------------
; Library call macros (they load a6, so a6 is always scratch)
;--------------------------------------------------------------------
EXEC	MACRO
	move.l	g_SysBase(a4),a6
	jsr	_LVO\1(a6)
	ENDM
DOS	MACRO
	move.l	g_DOSBase(a4),a6
	jsr	_LVO\1(a6)
	ENDM
VX	MACRO
	move.l	g_VxBase(a4),a6
	jsr	_LVO\1(a6)
	ENDM
INTUI	MACRO
	move.l	g_IntuitionBase(a4),a6
	jsr	_LVO\1(a6)
	ENDM
GFX	MACRO
	move.l	g_GfxBase(a4),a6
	jsr	_LVO\1(a6)
	ENDM
GT	MACRO
	move.l	g_GadToolsBase(a4),a6
	jsr	_LVO\1(a6)
	ENDM
ASLC	MACRO
	move.l	g_AslBase(a4),a6
	jsr	_LVO\1(a6)
	ENDM

	ENDC	; VECTO_PROG_I
