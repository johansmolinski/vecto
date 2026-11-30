;
; gui.s - Vecto on Workbench: a window with the server's files on the
;         left and a local drawer on the right (GadTools, the screen's
;         font, any size).  Fetching and sending go to a process with
;         its own connection (bg.s), so the window browses meanwhile;
;         a server that allows one connection gets them on the
;         window's.  The window answers during its own waits: the
;         library passes its messages here (GuiSig), so Stop works.
;

	include	"prog.i"
	include	"intuition/gadgetclass.i"
	include	"intuition/screens.i"
	include	"workbench/workbench.i"
	include	"dos/var.i"
	include	"lvo/icon_lib.i"

	xdef	GuiMain,DrawXfer,DrawBar,StopState,Log,FgJob,Again
	xref	G,OpenVectoLib,StrCopy,StrLen,FmtNum,FmtSize,ErrorMsg
	xref	ReadRemoteDir,ReadLocalDir,FreeDir,DirIndex,StrICmp
	xref	GetFile,PutFile,GetTree,PutTree,XferStart,ProgText,DoneText
	xref	RemoteJoin,LocalJoin,BaseName
	xref	BgInit,BgQueue,BgStop,BgEnd,BgSigs,BgIdle,BgCount,StrSame
	xref	Revive,Fresh,Used

MI_CONNECT	equ	1
MI_DISCONNECT	equ	2
MI_RELOAD	equ	3
MI_ABOUT	equ	4
MI_QUIT		equ	5
MI_GET		equ	6
MI_PUT		equ	7
MI_RESUME	equ	8
MI_ASCII	equ	9
MI_ACTIVE	equ	10
MI_ADDSITE	equ	11
MI_SITE		equ	100		; + the site's number

IDCMPS	equ	IDCMP_RAWKEY!IDCMP_CLOSEWINDOW!IDCMP_NEWSIZE!IDCMP_REFRESHWINDOW!IDCMP_MENUPICK!IDCMP_VANILLAKEY!LISTVIEWIDCMP!IDCMP_INTUITICKS

	section	code,code

;--------------------------------------------------------------------
; GuiMain - Out: d0 = the return code
;--------------------------------------------------------------------
GuiMain:
	movem.l	d2-d3/a2,-(sp)
	moveq	#1,d0
	move.l	d0,g_Gui(a4)
	moveq	#RC_FAIL,d2
	lea	IntuiName(pc),a1
	moveq	#37,d0
	EXEC	OpenLibrary
	move.l	d0,g_IntuitionBase(a4)
	beq	.x
	lea	GfxName(pc),a1
	moveq	#37,d0
	EXEC	OpenLibrary
	move.l	d0,g_GfxBase(a4)
	beq	.libs
	lea	GtName(pc),a1
	moveq	#37,d0
	EXEC	OpenLibrary
	move.l	d0,g_GadToolsBase(a4)
	beq	.libs
	lea	AslName(pc),a1		; (only for the drawer requester)
	moveq	#37,d0
	EXEC	OpenLibrary
	move.l	d0,g_AslBase(a4)
	jsr	OpenVectoLib
	bne.s	.lib
	lea	MsgNoLib(pc),a0
	bsr	Alert
	bra	.libs
.lib:	moveq	#0,d0
	VX	VxNewSession
	move.l	d0,g_Sess(a4)
	bne.s	.sess
	lea	MsgNoTcp(pc),a0
	bsr	Alert
	bra	.libs
.sess:	jsr	XferStart		; (its hooks find this block)
	moveq	#-1,d0
	move.l	d0,g_BarPct(a4)
	move.l	d0,g_RSide+sd_Sel(a4)
	move.l	d0,g_LSide+sd_Sel(a4)
	moveq	#GID_RLIST,d0
	move.l	d0,g_RSide+sd_Gad(a4)
	moveq	#GID_LLIST,d0
	move.l	d0,g_LSide+sd_Gad(a4)
	lea	g_RSide+sd_List(a4),a0
	bsr	NewList
	lea	g_LSide+sd_List(a4),a0
	bsr	NewList
	bsr	Settings		; the drawer, the site, the sites
	move.l	g_Args+ARG_LOG(a4),d1	; LOG=: events, for tests
	beq.s	.nolog
	move.l	#MODE_NEWFILE,d2
	DOS	Open
	move.l	d0,g_LogFH(a4)
.nolog:	moveq	#RC_FAIL,d2
	bsr	OpenWin
	beq.s	.close
	jsr	BgInit			; (the transfer process's signal)
	or.l	g_WinSig(a4),d0
	move.l	g_Sess(a4),a0		; the window answers during waits
	move.l	d0,vxs_SigMask(a0)
	lea	GuiSig(pc),a1
	move.l	a1,vxs_SigHook(a0)
	jsr	XferStart
	lea	GuiProg(pc),a0
	move.l	a0,g_ProgFn(a4)
	lea	Status(pc),a0
	move.l	a0,g_SayFn(a4)
	bsr	LocalRead
	lea	MsgHello(pc),a0
	bsr	Status
	tst.l	g_Busy(a4)		; (Settings: an address to open)
	beq.s	.loop
	clr.l	g_Busy(a4)
	bsr	Connect
.loop:	bsr	EventLoop
	jsr	BgCount			; transfers under way: quit anyway?
	beq.s	.end
	lea	MsgQuitXfer(pc),a0
	lea	SQuitCancel(pc),a1
	bsr	Ask
	bne.s	.end
	clr.l	g_QuitReq(a4)
	bra.s	.loop
.end:	jsr	BgEnd			; (stopped, the process waited for)
	bsr	SaveSettings
	moveq	#RC_OK,d2
.close:	move.l	g_Sess(a4),a0
	VX	VxQuit
	bsr	CloseWin
	move.l	g_Sess(a4),a0
	VX	VxFreeSession
	lea	g_RSide(a4),a0
	bsr	SideFree
	lea	g_LSide(a4),a0
	bsr	SideFree
	move.l	g_Sites(a4),d0
	beq.s	.nos
	move.l	d0,a1
	EXEC	FreeVec
.nos:	move.l	g_LogFH(a4),d1
	beq.s	.libs
	DOS	Close
.libs:	lea	g_AslBase(a4),a2
	moveq	#3,d3			; asl, gadtools, graphics, intuition
.cl:	move.l	(a2),d0
	beq.s	.n
	move.l	d0,a1
	EXEC	CloseLibrary
.n:	subq.l	#4,a2
	dbf	d3,.cl
.x:	move.l	d2,d0
	movem.l	(sp)+,d2-d3/a2
	rts

IntuiName:	dc.b	"intuition.library",0
GfxName:	dc.b	"graphics.library",0
GtName:		dc.b	"gadtools.library",0
AslName:	dc.b	"asl.library",0
IconName:	dc.b	"icon.library",0
MsgQuitXfer:	dc.b	"Files are being transferred.",10
		dc.b	"Stop them and quit?",0
SQuitCancel:	dc.b	"Quit|Cancel",0
MsgNoLib:	dc.b	"Vecto needs vecto.library.",10
		dc.b	"Copy it from Vecto/Libs to LIBS:.",0
MsgNoTcp:	dc.b	"Vecto needs a TCP/IP stack",10
		dc.b	"(bsdsocket.library: Roadshow, AmiTCP, Miami).",0
MsgHello:	dc.b	"Type an address (ftp://host/path) and press Return",0
	even

	IFNE	g_GadToolsBase-g_GfxBase-4
	FAIL	"GuiMain closes the libraries from g_AslBase down"
	ENDC
	IFNE	g_AslBase-g_GadToolsBase-4
	FAIL	"GuiMain closes the libraries from g_AslBase down"
	ENDC
	IFNE	g_GfxBase-g_IntuitionBase-4
	FAIL	"GuiMain closes the libraries from g_AslBase down"
	ENDC

;--------------------------------------------------------------------
; Log - "<a0> <a1>" as a line in the LOG= file (a1 may be 0)
;--------------------------------------------------------------------
Log:	movem.l	d2-d3/a2,-(sp)
	move.l	g_LogFH(a4),d3
	beq.s	.x
	move.l	a1,a2
	move.l	d3,d1
	move.l	a0,d2
	DOS	FPuts
	move.l	a2,d0
	beq.s	.nl
	move.l	d3,d1
	moveq	#' ',d2
	DOS	FPutC
	move.l	d3,d1
	move.l	a2,d2
	DOS	FPuts
.nl:	move.l	d3,d1
	moveq	#10,d2
	DOS	FPutC
	move.l	d3,d1
	DOS	Flush
.x:	movem.l	(sp)+,d2-d3/a2
	rts

; NewList - a0 = list header
NewList:
	move.l	a0,LH_TAILPRED(a0)
	addq.l	#LH_TAIL,a0
	clr.l	(a0)
	move.l	a0,-(a0)
	rts

;--------------------------------------------------------------------
; Alert - a requester with text a0 and OK (no window needed)
;--------------------------------------------------------------------
Alert:	lea	SOk(pc),a1
; Ask - text a0, buttons a1 ("Yes|No").  Out: d0 = 1 first, 0 last
Ask:	movem.l	a2-a3,-(sp)
	lea	-EasyStruct_SIZEOF(sp),sp
	move.l	#EasyStruct_SIZEOF,(sp)
	clr.l	4(sp)
	move.l	a0,12(sp)
	move.l	a1,16(sp)
	lea	SVecto(pc),a0
	move.l	a0,8(sp)
	move.l	g_Window(a4),a0
	move.l	sp,a1
	suba.l	a2,a2
	suba.l	a3,a3
	INTUI	EasyRequestArgs
	lea	EasyStruct_SIZEOF(sp),sp
	movem.l	(sp)+,a2-a3
	tst.l	d0
	rts

SOk:		dc.b	"OK",0
SVecto:	dc.b	"Vecto",0
	even

;--------------------------------------------------------------------
; Settings - the tool types (URL, DRAWER, PUBSCREEN) or the command
; line's URL, else ENV:Vecto/Drawer and Vecto/Site; the sites
; (ENV:Vecto/Sites).  g_Busy = 1: connect at once.
;--------------------------------------------------------------------
Settings:
	movem.l	d2-d4/a2-a3,-(sp)
	lea	SRam(pc),a0		; defaults
	lea	g_LPath(a4),a1
	jsr	StrCopy
	lea	VarDrawer(pc),a0
	lea	g_LPath(a4),a1
	bsr	GetEnv
	lea	VarSite(pc),a0
	lea	g_Site(a4),a1
	bsr	GetEnv
	move.l	g_Args+ARG_URL(a4),d0	; GUI with a URL from the Shell
	beq.s	.wb
	move.l	d0,a0
	lea	g_Site(a4),a1
	jsr	StrCopy
	moveq	#1,d0
	move.l	d0,g_Busy(a4)
.wb:	move.l	g_WBMsg(a4),d0		; Workbench: the icon's tool types
	beq	.sites
	move.l	d0,a0
	move.l	sm_ArgList(a0),a2
	lea	IconName(pc),a1
	moveq	#37,d0
	EXEC	OpenLibrary
	move.l	d0,g_IconBase(a4)
	beq	.sites
	move.l	wa_Lock(a2),d1
	DOS	CurrentDir
	move.l	d0,d4
	move.l	wa_Name(a2),a0
	move.l	g_IconBase(a4),a6
	jsr	_LVOGetDiskObject(a6)
	move.l	d0,d3
	beq.s	.noicon
	move.l	d0,a3
	move.l	do_ToolTypes(a3),a0
	lea	TtUrl(pc),a1
	move.l	g_IconBase(a4),a6
	jsr	_LVOFindToolType(a6)
	tst.l	d0
	beq.s	.t1
	move.l	d0,a0
	lea	g_Site(a4),a1
	jsr	StrCopy
	moveq	#1,d0
	move.l	d0,g_Busy(a4)
.t1:	move.l	do_ToolTypes(a3),a0
	lea	TtDrawer(pc),a1
	move.l	g_IconBase(a4),a6
	jsr	_LVOFindToolType(a6)
	tst.l	d0
	beq.s	.t2
	move.l	d0,a0
	lea	g_LPath(a4),a1
	jsr	StrCopy
.t2:	move.l	do_ToolTypes(a3),a0
	lea	TtScreen(pc),a1
	move.l	g_IconBase(a4),a6
	jsr	_LVOFindToolType(a6)
	tst.l	d0
	beq.s	.t3
	move.l	d0,a0
	lea	g_Title(a4),a1		; (kept until the screen is locked)
	jsr	StrCopy
.t3:	move.l	do_ToolTypes(a3),a0	; LOG (tests)
	lea	TtLog(pc),a1
	move.l	g_IconBase(a4),a6
	jsr	_LVOFindToolType(a6)
	tst.l	d0
	beq.s	.t4
	move.l	d0,a0
	lea	g_Ask(a4),a1
	jsr	StrCopy
	lea	g_Ask(a4),a0
	move.l	a0,g_Args+ARG_LOG(a4)
.t4:	move.l	d3,a0
	move.l	g_IconBase(a4),a6
	jsr	_LVOFreeDiskObject(a6)
.noicon:
	move.l	d4,d1
	DOS	CurrentDir
	move.l	g_IconBase(a4),a1
	EXEC	CloseLibrary
	clr.l	g_IconBase(a4)
.sites:	bsr	LoadSites
	movem.l	(sp)+,d2-d4/a2-a3
	rts

SRam:		dc.b	"RAM:",0
VarDrawer:	dc.b	"Vecto/Drawer",0
VarSite:	dc.b	"Vecto/Site",0
VarSites:	dc.b	"Vecto/Sites",0
TtUrl:		dc.b	"URL",0
TtDrawer:	dc.b	"DRAWER",0
TtScreen:	dc.b	"PUBSCREEN",0
TtLog:		dc.b	"LOG",0
	even

; GetEnv - variable a0 into a1 (PATH_MAX), if it is set
GetEnv:	movem.l	d2-d4,-(sp)
	move.l	a0,d1
	move.l	a1,d2
	move.l	#PATH_MAX,d3
	move.l	#GVF_GLOBAL_ONLY,d4
	DOS	GetVar
	movem.l	(sp)+,d2-d4
	rts

; SaveSettings - the drawer and the site, for the next time
SaveSettings:
	lea	VarDrawer(pc),a0
	lea	g_LPath(a4),a1
	bsr.s	SetEnv
	lea	VarSite(pc),a0
	lea	g_Site(a4),a1
SetEnv:	movem.l	d2-d4,-(sp)
	move.l	a0,d1
	move.l	a1,d2
	moveq	#-1,d3
	move.l	#GVF_GLOBAL_ONLY!GVF_SAVE_VAR,d4
	DOS	SetVar
	movem.l	(sp)+,d2-d4
	rts

; LoadSites - ENV:Vecto/Sites (an address a line) into g_Sites
LoadSites:
	movem.l	d2-d4/a2,-(sp)
	move.l	g_Sites(a4),d0
	beq.s	.n
	move.l	d0,a1
	EXEC	FreeVec
.n:	clr.l	g_SiteN(a4)
	move.l	#4096,d0
	moveq	#MEMF_ANY,d1
	EXEC	AllocVec
	move.l	d0,g_Sites(a4)
	beq.s	.x
	move.l	d0,a2
	clr.b	(a2)
	lea	VarSites(pc),a0
	move.l	a0,d1
	move.l	a2,d2
	move.l	#4096,d3
	move.l	#GVF_GLOBAL_ONLY!GVF_BINARY_VAR,d4
	DOS	GetVar
	tst.l	d0
	bmi.s	.x
	clr.b	(a2,d0.l)
	lea	g_SiteUrl(a4),a1	; the lines
.l:	cmp.l	#SITES_MAX,g_SiteN(a4)
	beq.s	.x
.sp:	move.b	(a2),d0
	beq.s	.x
	cmp.b	#' ',d0
	bhi.s	.line
	addq.l	#1,a2
	bra.s	.sp
.line:	move.l	a2,(a1)+
	addq.l	#1,g_SiteN(a4)
.e:	move.b	(a2)+,d0
	beq.s	.x
	cmp.b	#10,d0
	bne.s	.e
	clr.b	-1(a2)
	bra.s	.l
.x:	movem.l	(sp)+,d2-d4/a2
	rts

; AddSite - the address typed, as a site (ENV: and ENVARC:)
AddSite:
	movem.l	d2-d4/a2,-(sp)
	lea	g_Site(a4),a0
	tst.b	(a0)
	beq.s	.x
	move.l	#4096+PATH_MAX,d0
	moveq	#MEMF_ANY,d1
	EXEC	AllocVec
	tst.l	d0
	beq.s	.x
	move.l	d0,a2
	move.l	a2,a1			; the sites, then this one
	lea	g_SiteUrl(a4),a0
	move.l	g_SiteN(a4),d2
	bra.s	.s1
.s:	move.l	a0,-(sp)
	move.l	(a0),a0
	jsr	StrCopy
	move.b	#10,(a1)+
	move.l	(sp)+,a0
	addq.l	#4,a0
.s1:	dbf	d2,.s
	lea	g_Site(a4),a0
	jsr	StrCopy
	move.b	#10,(a1)+
	clr.b	(a1)
	lea	VarSites(pc),a0
	move.l	a0,d1
	move.l	a2,d2
	moveq	#-1,d3
	move.l	#GVF_GLOBAL_ONLY!GVF_SAVE_VAR,d4
	DOS	SetVar
	move.l	a2,a1
	EXEC	FreeVec
	bsr	LoadSites
	bsr	MakeMenus
	lea	MsgSiteAdded(pc),a0
	bsr	Status
.x:	movem.l	(sp)+,d2-d4/a2
	rts

MsgSiteAdded:	dc.b	"Added to the Sites menu",0
	even

;--------------------------------------------------------------------
; OpenWin - the window on the public screen, its gadgets and menus
; Out: d0 = 0 if it could not open
;--------------------------------------------------------------------
OpenWin:
	movem.l	d2-d5/a2,-(sp)
	lea	g_Title(a4),a0		; PUBSCREEN, else the default
	tst.b	(a0)
	bne.s	.lk
	suba.l	a0,a0
.lk:	INTUI	LockPubScreen
	move.l	d0,g_Screen(a4)
	bne.s	.scr
	suba.l	a0,a0
	INTUI	LockPubScreen
	move.l	d0,g_Screen(a4)
	beq	.fail
.scr:	move.l	d0,a2
	clr.b	g_Title(a4)
	move.l	sc_Font(a2),g_Font(a4)
	move.l	sc_RastPort+rp_Font(a2),a0
	moveq	#0,d0
	move.w	tf_YSize(a0),d0
	move.l	d0,g_FontY(a4)
	move.w	tf_XSize(a0),d0
	move.l	d0,g_FontX(a4)
	move.w	tf_Baseline(a0),d0
	move.l	d0,g_Baseline(a4)
	move.l	a2,a0
	suba.l	a1,a1
	GT	GetVisualInfoA
	move.l	d0,g_VisualInfo(a4)
	beq	.fail
	move.l	a2,a0
	INTUI	GetScreenDrawInfo
	move.l	d0,g_DrawInfo(a4)
	beq	.fail
	move.l	d0,a0
	move.l	dri_Pens(a0),g_Pens(a4)
	moveq	#0,d2			; the size: most of the screen
	move.w	sc_Width(a2),d2
	move.l	d2,d4
	mulu.w	#9,d4
	divu.w	#10,d4
	and.l	#$ffff,d4
	cmp.l	#720,d4
	bls.s	.w
	move.l	#720,d4
.w:	moveq	#0,d3
	move.w	sc_Height(a2),d3
	move.l	d3,d5
	mulu.w	#9,d5
	divu.w	#10,d5
	and.l	#$ffff,d5
	cmp.l	#480,d5
	bls.s	.h
	move.l	#480,d5
.h:	sub.l	d4,d2			; centred
	lsr.l	#1,d2
	moveq	#0,d3
	move.b	sc_BarHeight(a2),d3
	addq.l	#1,d3
	clr.l	-(sp)
	pea	1.w
	pea	WA_NewLookMenus
	pea	1.w
	pea	WA_AutoAdjust
	pea	-1.w
	pea	WA_MaxHeight
	pea	-1.w
	pea	WA_MaxWidth
	pea	IDCMPS
	pea	WA_IDCMP
	pea	WFLG_DRAGBAR!WFLG_DEPTHGADGET!WFLG_CLOSEGADGET!WFLG_SIZEGADGET!WFLG_SIZEBBOTTOM!WFLG_ACTIVATE!WFLG_SMART_REFRESH
	pea	WA_Flags
	pea	STitle(pc)
	pea	WA_Title
	move.l	a2,-(sp)
	pea	WA_PubScreen
	move.l	d5,-(sp)
	pea	WA_Height
	move.l	d4,-(sp)
	pea	WA_Width
	move.l	d3,-(sp)
	pea	WA_Top
	move.l	d2,-(sp)
	pea	WA_Left
	suba.l	a0,a0
	move.l	sp,a1
	INTUI	OpenWindowTagList
	lea	25*4(sp),sp
	move.l	d0,g_Window(a4)
	beq.s	.fail
	move.l	d0,a0
	move.l	wd_UserPort(a0),a1
	moveq	#0,d1
	move.b	MP_SIGBIT(a1),d1
	moveq	#0,d0
	bset	d1,d0
	move.l	d0,g_WinSig(a4)
	bsr	Limits
	bsr	MakeGads
	beq.s	.fail
	bsr	MakeMenus
	moveq	#1,d0
	bra.s	.x
.fail:	moveq	#0,d0
.x:	movem.l	(sp)+,d2-d5/a2
	rts

STitle:	dc.b	"Vecto",0
	even

; Limits - the smallest window the gadgets fit in
Limits:	movem.l	d2-d3,-(sp)
	move.l	g_Window(a4),a0
	move.l	g_FontY(a4),d1		; 5 rows of gadgets, 3 lines listed
	addq.l	#6,d1
	move.l	d1,d0
	lsl.l	#2,d1
	add.l	d0,d1
	move.l	g_FontY(a4),d0
	mulu.w	#3,d0
	add.l	d0,d1
	add.l	#44,d1
	moveq	#0,d0
	move.b	wd_BorderTop(a0),d0
	add.l	d0,d1
	move.b	wd_BorderBottom(a0),d0
	add.l	d0,d1
	move.l	g_FontX(a4),d0		; 9 buttons of 7 letters
	mulu.w	#9*7+16,d0
	cmp.l	#400,d0
	bhs.s	.w
	move.w	#400,d0
.w:	moveq	#-1,d2
	moveq	#-1,d3
	INTUI	WindowLimits
	movem.l	(sp)+,d2-d3
	rts

;--------------------------------------------------------------------
; MakeGads - the gadgets for the window's size (again after a new size)
; Out: d0 = 0 if they could not be made
;--------------------------------------------------------------------
L_X	equ	0			; the layout, on the stack
L_Y	equ	4
L_W	equ	8
L_HW	equ	12			; a column's width
L_RX	equ	16			; the right column
L_GH	equ	20			; a gadget's height
L_LY	equ	24			; the lists
L_LH	equ	28
L_BY	equ	32			; the buttons
L_SY	equ	36			; the status line
L_TY	equ	40			; the transfer line (above it)
L_SIZE	equ	44

MakeGads:
	movem.l	d2-d7/a2-a3/a5,-(sp)
	lea	-L_SIZE(sp),sp
	move.l	sp,a5
	move.l	g_Window(a4),a3
	clr.l	g_GadFail(a4)
	lea	g_GadList(a4),a0
	GT	CreateContext
	move.l	d0,g_LastGad(a4)
	beq	.fail
	moveq	#0,d0			; the inner area
	move.b	wd_BorderLeft(a3),d0
	addq.l	#4,d0
	move.l	d0,L_X(a5)
	moveq	#0,d1
	move.b	wd_BorderTop(a3),d1
	addq.l	#3,d1
	move.l	d1,L_Y(a5)
	moveq	#0,d2
	move.w	wd_Width(a3),d2
	moveq	#0,d3
	move.b	wd_BorderRight(a3),d3
	sub.l	d3,d2
	sub.l	d0,d2
	subq.l	#4,d2
	move.l	d2,L_W(a5)
	subq.l	#8,d2
	lsr.l	#1,d2
	move.l	d2,L_HW(a5)
	add.l	d0,d2
	addq.l	#8,d2
	move.l	d2,L_RX(a5)
	move.l	g_FontY(a4),d0
	addq.l	#6,d0
	move.l	d0,L_GH(a5)
	moveq	#0,d1			; from the bottom: status, transfers,
	move.w	wd_Height(a3),d1	; buttons
	moveq	#0,d2
	move.b	wd_BorderBottom(a3),d2
	sub.l	d2,d1
	subq.l	#3,d1
	sub.l	d0,d1
	move.l	d1,L_SY(a5)
	sub.l	d0,d1
	subq.l	#4,d1
	move.l	d1,L_TY(a5)
	sub.l	d0,d1
	subq.l	#4,d1
	move.l	d1,L_BY(a5)
	move.l	L_Y(a5),d2		; the lists: under two rows
	add.l	d0,d2
	add.l	d0,d2
	addq.l	#8,d2
	move.l	d2,L_LY(a5)
	subq.l	#4,d1
	sub.l	d2,d1
	move.l	d1,L_LH(a5)

	; row 1: the address and Connect
	move.l	g_FontX(a4),d4		; Connect: 7 letters
	mulu.w	#7,d4
	add.l	#16,d4
	move.l	L_X(a5),d2
	add.l	L_W(a5),d2
	sub.l	d4,d2
	move.l	L_Y(a5),d3
	move.l	L_GH(a5),d5
	moveq	#BUTTON_KIND,d0
	moveq	#GID_CONNECT,d1
	lea	LConnect(pc),a0
	suba.l	a1,a1
	bsr	Gad
	move.l	L_X(a5),d2
	move.l	L_W(a5),d0
	sub.l	d4,d0
	subq.l	#6,d0
	move.l	d0,d4
	lea	g_Site(a4),a0
	bsr	StrGad
	moveq	#GID_URL,d1
	bsr	StrGadMake

	; row 2: the paths
	move.l	L_Y(a5),d3
	add.l	L_GH(a5),d3
	addq.l	#4,d3
	move.l	L_X(a5),d2
	move.l	L_HW(a5),d4
	lea	g_RPath(a4),a0
	bsr	StrGad
	moveq	#GID_RPATH,d1
	bsr	StrGadMake
	move.l	L_RX(a5),d2
	lea	g_LPath(a4),a0
	bsr	StrGad
	moveq	#GID_LPATH,d1
	bsr	StrGadMake

	; the lists
	move.l	L_LY(a5),d3
	move.l	L_LH(a5),d5
	move.l	L_X(a5),d2
	lea	g_RSide(a4),a2
	moveq	#GID_RLIST,d1
	bsr	ListGad
	move.l	L_RX(a5),d2
	lea	g_LSide(a4),a2
	moveq	#GID_LLIST,d1
	bsr	ListGad

	; the buttons: 5 under the server's files, 4 under the drawer's
	move.l	L_BY(a5),d3
	move.l	L_GH(a5),d5
	move.l	L_HW(a5),d4
	sub.l	#4*4,d4
	divu.w	#5,d4
	and.l	#$ffff,d4
	move.l	L_X(a5),d2
	lea	RButtons(pc),a2
	moveq	#4,d6
	bsr	Buttons
	move.l	L_HW(a5),d4
	sub.l	#3*4,d4
	lsr.l	#2,d4
	move.l	L_RX(a5),d2
	lea	LButtons(pc),a2
	moveq	#3,d6
	bsr	Buttons

	; the transfer line: its text, the progress bar, Stop
	jsr	BgCount			; Stop: off unless busy or transferring
	or.l	g_Busy(a4),d0
	seq	d7
	and.l	#1,d7
	move.l	L_TY(a5),d3
	move.l	g_FontX(a4),d4		; Stop: 4 letters
	lsl.l	#2,d4
	add.l	#16,d4
	move.l	L_X(a5),d2
	add.l	L_W(a5),d2
	sub.l	d4,d2
	moveq	#BUTTON_KIND,d0
	moveq	#GID_STOP,d1
	lea	LStop(pc),a0
	clr.l	-(sp)
	move.l	d7,-(sp)
	pea	GA_Disabled
	move.l	sp,a1
	bsr	Gad
	lea	12(sp),sp
	move.l	L_W(a5),d0		; the bar: a fifth
	divu.w	#5,d0
	and.l	#$ffff,d0
	move.l	d0,g_BarW(a4)
	sub.l	d0,d2
	subq.l	#6,d2
	move.l	d2,g_BarX(a4)
	move.l	d3,g_BarY(a4)
	move.l	L_GH(a5),g_BarH(a4)
	move.l	L_X(a5),d0
	move.l	d0,g_XferX(a4)
	move.l	d3,g_XferY(a4)
	sub.l	d0,d2
	subq.l	#6,d2
	move.l	d2,g_XferW(a4)
	move.l	d0,g_StatX(a4)		; the status line under it
	move.l	L_SY(a5),g_StatY(a4)
	move.l	L_W(a5),g_StatW(a4)
	tst.l	g_GadFail(a4)
	bne.s	.fail
	move.l	a3,a0			; into the window
	move.l	g_GadList(a4),a1
	moveq	#-1,d0
	moveq	#-1,d1
	suba.l	a2,a2
	INTUI	AddGList
	move.l	g_GadList(a4),a0
	move.l	a3,a1
	suba.l	a2,a2
	moveq	#-1,d0
	INTUI	RefreshGList
	move.l	a3,a0
	suba.l	a1,a1
	GT	GT_RefreshWindow
	bsr	DrawStatus
	moveq	#1,d0			; (drawn again: not logged)
	bsr	DrawXfer
	move.l	g_BarPct(a4),d0
	bsr	DrawBar
	moveq	#1,d0
	bra.s	.x
.fail:	bsr	FreeGads
	moveq	#0,d0
.x:	lea	L_SIZE(sp),sp
	movem.l	(sp)+,d2-d7/a2-a3/a5
	rts

LConnect:	dc.b	"Connect",0
LStop:		dc.b	"Stop",0
RButtons:	dc.b	GID_RPARENT,"Parent",0
		dc.b	GID_GET,"Get",0
		dc.b	GID_DELETE,"Delete",0
		dc.b	GID_MKDIR,"MkDir",0
		dc.b	GID_RENAME,"Rename",0
LButtons:	dc.b	GID_LPARENT,"Parent",0
		dc.b	GID_PUT,"Put",0
		dc.b	GID_DRAWER,"Drawer",0
		dc.b	GID_RELOAD,"Reload",0
	even

; Buttons - d6+1 buttons from a2 (id, label) at d2, d3; d4 wide, d5 high
Buttons:
.l:	moveq	#0,d1
	move.b	(a2)+,d1
	move.l	a2,a0
.e:	tst.b	(a2)+
	bne.s	.e
	moveq	#BUTTON_KIND,d0
	suba.l	a1,a1
	bsr	Gad
	add.l	d4,d2
	addq.l	#4,d2
	dbf	d6,.l
	rts

; StrGad - a string gadget's tags for buffer a0 (pushed: the caller
; pops them in StrGadMake).  d2-d5: its place
StrGad:	move.l	(sp)+,a1		; (the return address)
	clr.l	-(sp)
	pea	PATH_MAX-1
	pea	GTST_MaxChars
	move.l	a0,-(sp)
	pea	GTST_String
	jmp	(a1)
; StrGadMake - d1 = its ID: made, the tags popped
StrGadMake:
	move.l	(sp)+,a0
	move.l	sp,a1
	move.l	a0,-(sp)
	moveq	#STRING_KIND,d0
	suba.l	a0,a0
	bsr	Gad
	move.l	(sp)+,a0
	lea	20(sp),sp
	jmp	(a0)

; ListGad - the list of side a2 (ID d1) at d2, d3; L_HW(a5) wide, d5 high
ListGad:
	move.l	L_HW(a5),d4
	clr.l	-(sp)
	move.l	sd_Sel(a2),-(sp)
	pea	GTLV_Selected
	clr.l	-(sp)
	pea	GTLV_ShowSelected
	pea	sd_List(a2)
	pea	GTLV_Labels
	move.l	sp,a1
	moveq	#LISTVIEW_KIND,d0
	suba.l	a0,a0
	bsr	Gad
	lea	28(sp),sp
	rts

;--------------------------------------------------------------------
; Gad - make a gadget (g_LastGad, g_Gads; g_GadFail if it fails)
; In:  d0 = kind, d1 = ID, d2-d5 = left, top, width, height,
;      a0 = label or 0, a1 = tags or 0
;--------------------------------------------------------------------
Gad:	movem.l	a2-a3,-(sp)
	lea	g_NewGad(a4),a3
	move.w	d2,gng_LeftEdge(a3)
	move.w	d3,gng_TopEdge(a3)
	move.w	d4,gng_Width(a3)
	move.w	d5,gng_Height(a3)
	move.l	a0,gng_GadgetText(a3)
	move.l	g_Font(a4),gng_TextAttr(a3)
	move.w	d1,gng_GadgetID(a3)
	clr.l	gng_Flags(a3)
	move.l	g_VisualInfo(a4),gng_VisualInfo(a3)
	clr.l	gng_UserData(a3)
	move.l	d1,-(sp)
	move.l	a1,a2
	move.l	g_LastGad(a4),a0
	move.l	a3,a1
	GT	CreateGadgetA
	move.l	(sp)+,d1
	move.l	d0,g_LastGad(a4)
	bne.s	.ok
	st	g_GadFail+3(a4)
	bra.s	.x
.ok:	lsl.l	#2,d1
	lea	g_Gads(a4),a0
	move.l	d0,(a0,d1.l)
.x:	movem.l	(sp)+,a2-a3
	rts

; FreeGads - out of the window and freed (safe without them)
FreeGads:
	move.l	g_GadList(a4),d0
	beq.s	.x
	move.l	g_Window(a4),d1
	beq.s	.free
	move.l	d1,a0
	move.l	d0,a1
	moveq	#-1,d0
	INTUI	RemoveGList
.free:	move.l	g_GadList(a4),a0
	GT	FreeGadgets
	clr.l	g_GadList(a4)
.x:	rts

; GadPtr - d0 = ID: its gadget in a0
GadPtr:	lsl.l	#2,d0
	lea	g_Gads(a4),a0
	move.l	(a0,d0.l),a0
	rts

; SetGad - gadget d0: one tag d1 = value a1
SetGad:	movem.l	a2-a3,-(sp)
	clr.l	-(sp)
	move.l	a1,-(sp)
	move.l	d1,-(sp)
	bsr.s	GadPtr
	move.l	g_Window(a4),a1
	suba.l	a2,a2
	move.l	sp,a3
	GT	GT_SetGadgetAttrsA
	lea	12(sp),sp
	movem.l	(sp)+,a2-a3
	rts

; GadText - the text of string gadget d0 (Out: a0)
GadText:
	bsr.s	GadPtr
	move.l	gg_SpecialInfo(a0),a0
	move.l	si_Buffer(a0),a0
	rts

; Relayout - the window has a new size: the gadgets again
Relayout:
	moveq	#GID_URL,d0		; (what was typed stays)
	bsr.s	GadText
	lea	g_Site(a4),a1
	jsr	StrCopy
	bsr	FreeGads
	move.l	g_Window(a4),a0		; the inner area cleared
	move.l	wd_RPort(a0),a1
	moveq	#0,d0
	moveq	#0,d1
	move.b	wd_BorderLeft(a0),d0
	move.b	wd_BorderTop(a0),d1
	movem.l	d2-d3,-(sp)
	moveq	#0,d2
	move.w	wd_Width(a0),d2
	moveq	#0,d3
	move.b	wd_BorderRight(a0),d3
	sub.l	d3,d2
	subq.l	#1,d2
	moveq	#0,d3
	move.w	wd_Height(a0),d3
	sub.b	wd_BorderBottom(a0),d3
	subq.l	#1,d3
	GFX	EraseRect
	movem.l	(sp)+,d2-d3
	bsr	MakeGads
	move.l	g_Window(a4),a0
	INTUI	RefreshWindowFrame
	rts

;--------------------------------------------------------------------
; MakeMenus - the menus (again when the sites change)
;--------------------------------------------------------------------
MakeMenus:
	movem.l	d2/a2-a3,-(sp)
	bsr	FreeMenus
	move.l	g_SiteN(a4),d0		; the template, the sites, the end
	add.l	#MenuItems+1,d0
	mulu.w	#gnm_SIZEOF,d0
	move.l	#MEMF_ANY!MEMF_CLEAR,d1
	EXEC	AllocVec
	move.l	d0,g_NewMenus(a4)
	beq	.x
	move.l	d0,a2
	lea	Menus(pc),a0		; the template: type, label, key,
	moveq	#MenuItems-1,d2		; flags, ID (as words and offsets)
.t:	move.b	(a0)+,gnm_Type(a2)
	moveq	#0,d0
	move.b	(a0)+,d0
	move.w	(a0)+,d1		; label (offset from Menus; -1 bar)
	bmi.s	.bar
	lea	Menus(pc),a1
	add.w	d1,a1
	move.l	a1,gnm_Label(a2)
	bra.s	.k
.bar:	move.l	#NM_BARLABEL,gnm_Label(a2)
.k:	move.w	(a0)+,d1		; key
	beq.s	.f
	lea	Menus(pc),a1
	add.w	d1,a1
	move.l	a1,gnm_CommKey(a2)
.f:	move.w	(a0)+,gnm_Flags(a2)
	move.l	d0,gnm_UserData(a2)
	lea	gnm_SIZEOF(a2),a2
	dbf	d2,.t
	lea	g_SiteUrl(a4),a3	; the sites
	moveq	#0,d2
.s:	cmp.l	g_SiteN(a4),d2
	beq.s	.end
	move.b	#NM_ITEM,gnm_Type(a2)
	move.l	(a3)+,gnm_Label(a2)
	moveq	#MI_SITE,d0
	add.l	d2,d0
	move.l	d0,gnm_UserData(a2)
	lea	gnm_SIZEOF(a2),a2
	addq.l	#1,d2
	bra.s	.s
.end:	move.b	#NM_END,gnm_Type(a2)
	move.l	g_NewMenus(a4),a0	; the checkmarks as they are
	bsr	MenuChecks
	move.l	g_NewMenus(a4),a0
	suba.l	a1,a1
	GT	CreateMenusA
	move.l	d0,g_Menu(a4)
	beq.s	.x
	clr.l	-(sp)
	pea	1.w
	pea	GTMN_NewLookMenus
	move.l	d0,a0
	move.l	g_VisualInfo(a4),a1
	move.l	sp,a2
	GT	LayoutMenusA
	lea	12(sp),sp
	tst.l	d0
	beq.s	.x
	move.l	g_Window(a4),a0
	move.l	g_Menu(a4),a1
	INTUI	SetMenuStrip
.x:	movem.l	(sp)+,d2/a2-a3
	rts

; MenuChecks - a0 = NewMenus: the toggles checked as the session is
MenuChecks:
	move.l	g_Sess(a4),a1
	move.l	vxs_Flags(a1),d1
.l:	tst.b	gnm_Type(a0)
	beq.s	.x
	move.l	gnm_UserData(a0),d0
	cmp.l	#MI_RESUME,d0
	bne.s	.a
	tst.l	g_Resume(a4)
	bra.s	.set
.a:	cmp.l	#MI_ASCII,d0
	bne.s	.b
	btst	#VXB_ASCII,d1
	bra.s	.set
.b:	cmp.l	#MI_ACTIVE,d0
	bne.s	.n
	btst	#VXB_ACTIVE,d1
.set:	beq.s	.n
	or.w	#CHECKED,gnm_Flags(a0)
.n:	lea	gnm_SIZEOF(a0),a0
	bra.s	.l
.x:	rts

; FreeMenus - off the window and freed (safe without them)
FreeMenus:
	move.l	g_Menu(a4),d0
	beq.s	.nm
	move.l	g_Window(a4),a0
	INTUI	ClearMenuStrip
	move.l	g_Menu(a4),a0
	GT	FreeMenus
	clr.l	g_Menu(a4)
.nm:	move.l	g_NewMenus(a4),d0
	beq.s	.x
	move.l	d0,a1
	EXEC	FreeVec
	clr.l	g_NewMenus(a4)
.x:	rts

MENU	MACRO	; type, id, label, key, flags
	dc.b	\1,\2
	IFC	'\3','-'
	dc.w	-1
	ELSE
	dc.w	\3-Menus
	ENDC
	IFC	'\4','-'
	dc.w	0
	ELSE
	dc.w	\4-Menus
	ENDC
	dc.w	\5
	ENDM

TOGGLE	equ	CHECKIT!MENUTOGGLE
Menus:	MENU	NM_TITLE,0,MProject,-,0
	MENU	NM_ITEM,MI_CONNECT,MConnect,KO,0
	MENU	NM_ITEM,MI_DISCONNECT,MDisconnect,KD,0
	MENU	NM_ITEM,0,-,-,0
	MENU	NM_ITEM,MI_RELOAD,MReload,KR,0
	MENU	NM_ITEM,0,-,-,0
	MENU	NM_ITEM,MI_ABOUT,MAbout,-,0
	MENU	NM_ITEM,0,-,-,0
	MENU	NM_ITEM,MI_QUIT,MQuit,KQ,0
	MENU	NM_TITLE,0,MTransfer,-,0
	MENU	NM_ITEM,MI_GET,MGet,KG,0
	MENU	NM_ITEM,MI_PUT,MPut,KP,0
	MENU	NM_ITEM,0,-,-,0
	MENU	NM_ITEM,MI_RESUME,MResume,-,TOGGLE
	MENU	NM_ITEM,MI_ASCII,MAscii,-,TOGGLE
	MENU	NM_ITEM,MI_ACTIVE,MActive,-,TOGGLE
	MENU	NM_TITLE,0,MSites,-,0
	MENU	NM_ITEM,MI_ADDSITE,MAddSite,KA,0
	MENU	NM_ITEM,0,-,-,0
MenuItems	equ	19

MProject:	dc.b	"Project",0
MConnect:	dc.b	"Connect",0
MDisconnect:	dc.b	"Disconnect",0
MReload:	dc.b	"Reload",0
MAbout:		dc.b	"About...",0
MQuit:		dc.b	"Quit",0
MTransfer:	dc.b	"Transfer",0
MGet:		dc.b	"Get",0
MPut:		dc.b	"Put",0
MResume:	dc.b	"Resume files",0
MAscii:		dc.b	"ASCII (text)",0
MActive:	dc.b	"Active mode (PORT)",0
MSites:		dc.b	"Sites",0
MAddSite:	dc.b	"Add this site",0
KO:	dc.b	"O",0
KD:	dc.b	"D",0
KR:	dc.b	"R",0
KQ:	dc.b	"Q",0
KG:	dc.b	"G",0
KP:	dc.b	"P",0
KA:	dc.b	"A",0
	even

;--------------------------------------------------------------------
; CloseWin - the window and all it has (safe if not open)
;--------------------------------------------------------------------
CloseWin:
	tst.l	g_Window(a4)
	beq.s	.nw
	bsr	FreeMenus
	bsr	FreeGads
	move.l	g_Window(a4),a0
	INTUI	CloseWindow
	clr.l	g_Window(a4)
.nw:	bsr	FreeGads
	move.l	g_DrawInfo(a4),d0
	beq.s	.nd
	move.l	d0,a1
	move.l	g_Screen(a4),a0
	INTUI	FreeScreenDrawInfo
	clr.l	g_DrawInfo(a4)
.nd:	move.l	g_VisualInfo(a4),d0
	beq.s	.nv
	move.l	d0,a0
	GT	FreeVisualInfo
	clr.l	g_VisualInfo(a4)
.nv:	move.l	g_Screen(a4),d0
	beq.s	.x
	move.l	d0,a1
	suba.l	a0,a0
	INTUI	UnlockPubScreen
	clr.l	g_Screen(a4)
.x:	rts

;--------------------------------------------------------------------
; The status line and the progress bar
;--------------------------------------------------------------------
; Status - show text a0
Status:	lea	g_Status(a4),a1
	move.w	#STATUS_MAX-2,d0
.c:	move.b	(a0)+,(a1)+
	dbeq	d0,.c
	clr.b	(a1)
	bra.s	DrawStatus

; StatusError - "<a0>: <the session's error>" (a0 may be 0), a beep
StatusError:
	lea	g_Status(a4),a1
	move.l	a0,d0
	beq.s	.e
	jsr	StrCopy
	move.b	#':',(a1)+
	move.b	#' ',(a1)+
.e:	move.l	a1,a0
	jsr	ErrorMsg
	move.l	g_Screen(a4),a0
	INTUI	DisplayBeep
; DrawStatus - g_Status at the bottom
DrawStatus:
	lea	LStatus(pc),a0
	lea	g_Status(a4),a1
	bsr	Log
	lea	g_Status(a4),a0
	move.l	g_StatX(a4),d0
	move.l	g_StatY(a4),d1
	move.l	g_StatW(a4),d2
	bra.s	DrawLine

; DrawXfer - g_XText in the transfer line.  In: d0 = 1 for progress
; (not logged)
DrawXfer:
	tst.l	d0
	bne.s	.d
	lea	LXfer(pc),a0
	lea	g_XText(a4),a1
	bsr	Log
.d:	lea	g_XText(a4),a0
	move.l	g_XferX(a4),d0
	move.l	g_XferY(a4),d1
	move.l	g_XferW(a4),d2
; DrawLine - text a0 in the line at d0, d1, d2 wide (cleared, cut to
; fit)
DrawLine:
	movem.l	d2-d7/a2-a3/a5,-(sp)
	move.l	a0,a5
	move.l	d0,d5
	move.l	d1,d6
	move.l	d2,d7
	move.l	g_Window(a4),d0
	beq	.x
	move.l	d0,a0
	move.l	wd_RPort(a0),a2
	move.l	a2,a1			; cleared
	move.l	g_Pens(a4),a0
	moveq	#0,d0
	move.w	BACKGROUNDPEN*2(a0),d0
	GFX	SetAPen
	move.l	a2,a1
	move.l	d5,d0
	move.l	d6,d1
	move.l	d5,d2
	add.l	d7,d2
	move.l	d6,d3
	add.l	g_BarH(a4),d3
	subq.l	#1,d3
	GFX	RectFill
	move.l	a2,a1
	move.l	g_Pens(a4),a0
	moveq	#0,d0
	move.w	TEXTPEN*2(a0),d0
	GFX	SetAPen
	move.l	a5,a0			; how much fits
	jsr	StrLen
	move.l	d0,d4
	beq.s	.x
	lea	-te_SIZEOF(sp),sp
	move.l	a2,a1
	move.l	a5,a0
	move.l	d4,d0
	move.l	sp,a2
	suba.l	a3,a3
	moveq	#1,d1
	move.l	d7,d2
	move.l	g_FontY(a4),d3
	GFX	TextFit
	lea	te_SIZEOF(sp),sp
	move.l	d0,d4
	move.l	g_Window(a4),a0
	move.l	wd_RPort(a0),a1
	move.l	a1,a2
	move.l	d5,d0
	move.l	d6,d1
	addq.l	#3,d1
	add.l	g_Baseline(a4),d1
	GFX	Move
	move.l	a2,a1
	move.l	a5,a0
	move.l	d4,d0
	GFX	Text
.x:	movem.l	(sp)+,d2-d7/a2-a3/a5
	rts

LXfer:		dc.b	"xfer",0
LStatus:	dc.b	"status",0
LRPath:		dc.b	"rpath",0
LLPath:		dc.b	"lpath",0
LSel:		dc.b	"sel",0
	even

; DrawBar - the progress bar at d0 percent (-1: empty, no frame)
DrawBar:
	movem.l	d2-d5/a2,-(sp)
	move.l	d0,d5
	move.l	d0,g_BarPct(a4)
	move.l	g_Window(a4),d0
	beq	.x
	move.l	d0,a0
	move.l	wd_RPort(a0),a2
	move.l	g_BarX(a4),d0		; the frame
	move.l	g_BarY(a4),d1
	move.l	g_BarW(a4),d2
	move.l	g_BarH(a4),d3
	tst.l	d5
	bpl.s	.frame
	move.l	a2,a1			; none: cleared
	move.l	g_Pens(a4),a0
	moveq	#0,d0
	move.w	BACKGROUNDPEN*2(a0),d0
	GFX	SetAPen
	move.l	a2,a1
	move.l	g_BarX(a4),d0
	move.l	g_BarY(a4),d1
	add.l	d0,d2
	subq.l	#1,d2
	add.l	d1,d3
	subq.l	#1,d3
	GFX	RectFill
	bra	.x
.frame:	clr.l	-(sp)
	pea	1.w
	pea	GTBB_Recessed
	move.l	g_VisualInfo(a4),-(sp)
	pea	GT_VisualInfo
	move.l	a2,a0
	move.l	sp,a1
	GT	DrawBevelBoxA
	lea	20(sp),sp
	move.l	g_BarW(a4),d4		; the part done
	subq.l	#4,d4
	mulu.w	d5,d4
	divu.w	#100,d4
	and.l	#$ffff,d4
	move.l	a2,a1
	move.l	g_Pens(a4),a0
	moveq	#0,d0
	move.w	FILLPEN*2(a0),d0
	GFX	SetAPen
	move.l	g_BarX(a4),d0
	addq.l	#2,d0
	move.l	g_BarY(a4),d1
	addq.l	#1,d1
	move.l	d0,d2
	add.l	d4,d2
	move.l	d1,d3
	add.l	g_BarH(a4),d3
	subq.l	#3,d3
	tst.l	d4
	beq.s	.rest
	subq.l	#1,d2
	move.l	a2,a1
	GFX	RectFill
	addq.l	#1,d2
.rest:	move.l	g_BarX(a4),d0		; the rest
	add.l	g_BarW(a4),d0
	subq.l	#3,d0
	cmp.l	d0,d2
	bhi.s	.x
	move.l	d2,-(sp)
	move.l	a2,a1
	move.l	g_Pens(a4),a0
	moveq	#0,d0
	move.w	BACKGROUNDPEN*2(a0),d0
	GFX	SetAPen
	move.l	(sp)+,d0
	move.l	g_BarY(a4),d1
	addq.l	#1,d1
	move.l	g_BarX(a4),d2
	add.l	g_BarW(a4),d2
	subq.l	#3,d2
	move.l	a2,a1
	GFX	RectFill
.x:	movem.l	(sp)+,d2-d5/a2
	rts

;--------------------------------------------------------------------
; GuiProg - g_ProgFn of transfers made here: d0 = 0 under way ("name:
; 45% of 2.7 MB, 12.3 KB/s" and the bar); 1, 2: the end of a file
;--------------------------------------------------------------------
GuiProg:
	tst.l	d0
	bne.s	.x
	lea	g_XText(a4),a0
	jsr	ProgText
	move.l	d0,-(sp)
	moveq	#1,d0
	bsr	DrawXfer
	move.l	(sp)+,d0
	bsr	DrawBar
.x:	rts


;--------------------------------------------------------------------
; GuiSig - the session's signal hook: window messages during a wait.
; Stop, Esc or the close box stop the transfer (d0 = 1 to stop).
;--------------------------------------------------------------------
GuiSig:	move.l	a4,-(sp)
	lea	G,a4
	and.l	g_BgMask(a4),d0		; the transfer process's news
	beq.s	.w
	jsr	BgSigs
.w:	bsr.s	BusyMsgs
	move.l	g_Stop(a4),d0
	move.l	(sp)+,a4
	rts

; BusyMsgs - the window's messages while busy
BusyMsgs:
	movem.l	d2-d3,-(sp)
.l:	move.l	g_Window(a4),a0
	move.l	wd_UserPort(a0),a0
	GT	GT_GetIMsg
	tst.l	d0
	beq.s	.x
	move.l	d0,a1
	move.l	im_Class(a1),d2
	moveq	#0,d3
	move.w	im_Code(a1),d3
	move.l	im_IAddress(a1),-(sp)
	GT	GT_ReplyIMsg
	move.l	(sp)+,a0
	cmp.l	#IDCMP_GADGETUP,d2
	bne.s	.n1
	cmp.w	#GID_STOP,gg_GadgetID(a0)
	beq.s	.stop
	bra.s	.l
.n1:	cmp.l	#IDCMP_VANILLAKEY,d2
	bne.s	.n2
	cmp.b	#27,d3
	beq.s	.stop
	bra.s	.l
.n2:	cmp.l	#IDCMP_CLOSEWINDOW,d2
	bne.s	.n3
	moveq	#1,d0
	move.l	d0,g_QuitReq(a4)
.stop:	moveq	#1,d0
	move.l	d0,g_Stop(a4)
	lea	MsgStopping(pc),a0
	bsr	Status
	bra.s	.l
.n3:	cmp.l	#IDCMP_REFRESHWINDOW,d2
	bne.s	.n4
	bsr	Refresh
	bra.s	.l
.n4:	cmp.l	#IDCMP_NEWSIZE,d2
	bne.s	.l
	bsr	Relayout
	bra.s	.l
.x:	movem.l	(sp)+,d2-d3
	rts

MsgStopping:	dc.b	"Stopping...",0
	even

; Refresh - IDCMP_REFRESHWINDOW
Refresh:
	move.l	g_Window(a4),a0
	GT	GT_BeginRefresh
	move.l	g_Window(a4),a0
	moveq	#1,d0
	GT	GT_EndRefresh
	rts

;--------------------------------------------------------------------
; Busy, Idle - around network work: Stop usable, the pointer busy
;--------------------------------------------------------------------
Busy:	moveq	#1,d0
	move.l	d0,g_Busy(a4)
	clr.l	g_Stop(a4)
	clr.l	g_Break(a4)
	clr.l	g_Files(a4)
	clr.l	g_Failed(a4)
	clr.l	g_BatchBytes(a4)
	moveq	#GID_STOP,d0
	move.l	#GA_Disabled,d1
	suba.l	a1,a1
	bsr	SetGad
	move.l	g_IntuitionBase(a4),a0
	cmp.w	#39,LIB_VERSION(a0)
	blo.s	.x
	clr.l	-(sp)
	pea	1.w
	pea	WA_BusyPointer
	move.l	g_Window(a4),a0
	move.l	sp,a1
	INTUI	SetWindowPointerA
	lea	12(sp),sp
.x:	rts

Idle:	clr.l	g_Busy(a4)
	bsr	StopState
	tst.l	g_BgProc(a4)		; (the bar: the process's, if it runs)
	bne.s	.p
	moveq	#-1,d0
	bsr	DrawBar
.p:	move.l	g_IntuitionBase(a4),a0
	cmp.w	#39,LIB_VERSION(a0)
	blo.s	.x
	clr.l	-(sp)
	move.l	g_Window(a4),a0
	move.l	sp,a1
	INTUI	SetWindowPointerA
	addq.l	#4,sp
.x:	rts

; StopState - Stop usable while busy or transfers run
StopState:
	jsr	BgCount
	or.l	g_Busy(a4),d0
	seq	d1
	and.l	#1,d1
	move.l	d1,a1
	moveq	#GID_STOP,d0
	move.l	#GA_Disabled,d1
	bra	SetGad

;--------------------------------------------------------------------
; EventLoop - until Quit or the close box
;--------------------------------------------------------------------
EventLoop:
	movem.l	d2-d5/a2,-(sp)
.wait:	tst.l	g_QuitReq(a4)
	bne	.x
	jsr	BgIdle			; (what transfers left to do here)
	tst.l	g_QuitReq(a4)
	bne	.x
	move.l	g_WinSig(a4),d0
	or.l	g_BgMask(a4),d0
	or.l	#SIGBREAKF_CTRL_C,d0
	EXEC	Wait
	move.l	d0,d2
	and.l	g_BgMask(a4),d0
	beq.s	.nb
	jsr	BgSigs
.nb:	and.l	#SIGBREAKF_CTRL_C,d2
	bne	.x
.msg:	tst.l	g_QuitReq(a4)
	bne	.x
	jsr	BgIdle			; (before the next message: a list
	tst.l	g_QuitReq(a4)		; read again before keys move in it)
	bne	.x
	move.l	g_Window(a4),a0
	move.l	wd_UserPort(a0),a0
	GT	GT_GetIMsg
	tst.l	d0
	beq.s	.wait
	move.l	d0,a1
	move.l	im_Class(a1),d2
	moveq	#0,d3
	move.w	im_Code(a1),d3
	move.l	im_IAddress(a1),a2
	move.l	im_Seconds(a1),d4
	move.l	im_Micros(a1),d5
	GT	GT_ReplyIMsg
	cmp.l	#IDCMP_GADGETUP,d2
	bne.s	.n1
	moveq	#0,d0
	move.w	gg_GadgetID(a2),d0
	move.l	d3,d1
	bsr	GadgetUp
	bra.s	.msg
.n1:	cmp.l	#IDCMP_MENUPICK,d2
	bne.s	.n2
	move.l	d3,d0
	bsr	MenuPick
	bra.s	.msg
.n2:	cmp.l	#IDCMP_CLOSEWINDOW,d2
	beq.s	.x
	cmp.l	#IDCMP_NEWSIZE,d2
	bne.s	.n3
	bsr	Relayout
	bra.s	.msg
.n3:	cmp.l	#IDCMP_REFRESHWINDOW,d2
	bne.s	.n4
	bsr	Refresh
	bra.s	.msg
.n4:	cmp.l	#IDCMP_RAWKEY,d2
	bne.s	.n5
	move.l	d3,d0
	bsr	RawKey
	bra	.msg
.n5:	cmp.l	#IDCMP_VANILLAKEY,d2
	bne	.msg
	move.l	d3,d0
	bsr	Key
	bra	.msg
.x:	movem.l	(sp)+,d2-d5/a2
	rts

; Key - d0 = a key: Tab to the address; Return opens the entry
; selected, Backspace goes up, Del deletes (in the list of g_Focus);
; Esc stops the transfers
Key:	cmp.b	#27,d0
	bne.s	.tab
	jmp	BgStop
.tab:	cmp.b	#9,d0
	bne.s	.ret
	move.l	a2,-(sp)
	moveq	#GID_URL,d0
	bsr	GadPtr
	move.l	g_Window(a4),a1
	suba.l	a2,a2
	INTUI	ActivateGadget
	move.l	(sp)+,a2
	rts
.ret:	tst.l	g_Focus(a4)
	bne.s	.local
	cmp.b	#13,d0
	beq	RemoteOpen
	cmp.b	#8,d0
	beq	RemoteParent
	cmp.b	#127,d0
	beq	DoDelete
	rts
.local:	cmp.b	#13,d0
	beq	LocalOpen
	cmp.b	#8,d0
	beq	LocalParent
	rts

; RawKey - d0 = a raw key: up and down move the selection, left and
; right go to the other list
RawKey:	cmp.b	#$4f,d0			; left
	bne.s	.r
	clr.l	g_Focus(a4)
	rts
.r:	cmp.b	#$4e,d0			; right
	bne.s	.ud
	move.l	#1,g_Focus(a4)
	rts
.ud:	moveq	#1,d1
	cmp.b	#$4d,d0			; down
	beq.s	.move
	moveq	#-1,d1
	cmp.b	#$4c,d0			; up
	bne.s	.x
.move:	movem.l	d2/a2-a3/a5,-(sp)
	lea	g_RSide(a4),a5
	tst.l	g_Focus(a4)
	beq.s	.s
	lea	g_LSide(a4),a5
.s:	move.l	sd_Dir(a5),d0
	beq.s	.done
	move.l	d0,a0
	move.l	db_Count(a0),d2
	beq.s	.done
	move.l	sd_Sel(a5),d0
	add.l	d1,d0
	bpl.s	.lo
	moveq	#0,d0
.lo:	cmp.l	d2,d0
	blo.s	.set
	move.l	d2,d0
	subq.l	#1,d0
.set:	move.l	d0,sd_Sel(a5)
	clr.l	sd_Secs(a5)
	clr.l	-(sp)			; selected, and in sight
	move.l	d0,-(sp)
	pea	GTLV_MakeVisible
	move.l	d0,-(sp)
	pea	GTLV_Selected
	move.l	g_GadToolsBase(a4),a0
	cmp.w	#39,LIB_VERSION(a0)
	bhs.s	.v39
	move.l	#GTLV_Top,8(sp)		; (V37: the top)
.v39:	move.l	sd_Gad(a5),d0
	bsr	GadPtr
	move.l	g_Window(a4),a1
	suba.l	a2,a2
	move.l	sp,a3
	GT	GT_SetGadgetAttrsA
	lea	20(sp),sp
	move.l	a5,a0
	bsr	Selected
	beq.s	.done
	lea	dr_Name(a0),a1
	lea	LSel(pc),a0
	bsr	Log
.done:	movem.l	(sp)+,d2/a2-a3/a5
.x:	rts

;--------------------------------------------------------------------
; GadgetUp - d0 = the gadget's ID, d1 = its code; d4/d5 = the time
; (EventLoop's registers)
;--------------------------------------------------------------------
GadgetUp:
	cmp.w	#GID_CONNECT,d0
	beq	Connect
	cmp.w	#GID_LPATH+1,d0		; strings: Return, not Tab
	bhs.s	.ns
	cmp.w	#9,d1
	beq.s	.x
	cmp.w	#GID_URL,d0
	beq	Connect
	cmp.w	#GID_RPATH,d0
	beq	RemoteGo
	bra	LocalGo
.ns:
	cmp.w	#GID_RLIST,d0
	beq.s	.rlist
	cmp.w	#GID_LLIST,d0
	beq.s	.llist
	cmp.w	#GID_RPARENT,d0
	beq	RemoteParent
	cmp.w	#GID_GET,d0
	beq	DoGet
	cmp.w	#GID_DELETE,d0
	beq	DoDelete
	cmp.w	#GID_MKDIR,d0
	beq	DoMkdir
	cmp.w	#GID_RENAME,d0
	beq	DoRename
	cmp.w	#GID_LPARENT,d0
	beq	LocalParent
	cmp.w	#GID_PUT,d0
	beq	DoPut
	cmp.w	#GID_DRAWER,d0
	beq	DoDrawer
	cmp.w	#GID_RELOAD,d0
	beq	LocalRead
	cmp.w	#GID_STOP,d0		; (not busy: the transfers)
	bne.s	.x
	jmp	BgStop
.rlist:	clr.l	g_Focus(a4)
	lea	g_RSide(a4),a0
	bsr.s	Click
	beq.s	.x
	bra	RemoteOpen
.llist:	move.l	#1,g_Focus(a4)
	lea	g_LSide(a4),a0
	bsr.s	Click
	beq.s	.x
	bra	LocalOpen
.x:	rts

; Click - a0 = side, d1 = the entry clicked, d4/d5 = when
; Out: d0 = 1 for a double click (the same entry)
Click:	movem.l	d2-d3/a2,-(sp)
	move.l	a0,a2
	moveq	#0,d2
	cmp.l	sd_Sel(a2),d1
	bne.s	.single
	move.l	sd_Secs(a2),d0
	move.l	sd_Micros(a2),d1
	move.l	d4,d2
	move.l	d5,d3
	INTUI	DoubleClick
	move.l	d0,d2
	moveq	#0,d1
	move.l	sd_Sel(a2),d1
.single:
	move.l	d1,sd_Sel(a2)
	move.l	d4,sd_Secs(a2)
	move.l	d5,sd_Micros(a2)
	tst.l	d2
	beq.s	.x
	clr.l	sd_Secs(a2)		; (a third click is a new one)
	moveq	#1,d2
.x:	move.l	d2,d0
	movem.l	(sp)+,d2-d3/a2
	tst.l	d0
	rts

;--------------------------------------------------------------------
; MenuPick - d0 = the menu code (and the next ones)
;--------------------------------------------------------------------
MenuPick:
	movem.l	d2/a2,-(sp)
	move.l	d0,d2
.l:	cmp.w	#MENUNULL,d2
	beq.s	.x
	move.l	g_Menu(a4),a0
	move.l	d2,d0
	INTUI	ItemAddress
	tst.l	d0
	beq.s	.x
	move.l	d0,a2
	moveq	#0,d2
	move.w	mi_NextSelect(a2),d2
	move.l	mi_SIZEOF(a2),d0	; (GadTools: the user data after it)
	move.w	mi_Flags(a2),d1
	bsr.s	MenuDo
	tst.l	g_QuitReq(a4)
	beq.s	.l
.x:	movem.l	(sp)+,d2/a2
	rts

; MenuDo - d0 = the item's ID, d1 = its flags
MenuDo:	cmp.l	#MI_CONNECT,d0
	beq	Connect
	cmp.l	#MI_DISCONNECT,d0
	beq	Disconnect
	cmp.l	#MI_RELOAD,d0
	beq	Reload
	cmp.l	#MI_ABOUT,d0
	beq	About
	cmp.l	#MI_QUIT,d0
	bne.s	.n1
	moveq	#1,d0
	move.l	d0,g_QuitReq(a4)
	rts
.n1:	cmp.l	#MI_GET,d0
	beq	DoGet
	cmp.l	#MI_PUT,d0
	beq	DoPut
	cmp.l	#MI_ADDSITE,d0
	beq	AddSite
	move.l	g_Sess(a4),a0
	cmp.l	#MI_RESUME,d0
	bne.s	.n2
	and.l	#CHECKED,d1
	sne	d1
	and.l	#1,d1
	move.l	d1,g_Resume(a4)
	rts
.n2:	cmp.l	#MI_ASCII,d0
	bne.s	.n3
	bclr	#VXB_ASCII,vxs_Flags+3(a0)
	and.w	#CHECKED,d1
	beq.s	.r
	bset	#VXB_ASCII,vxs_Flags+3(a0)
	rts
.n3:	cmp.l	#MI_ACTIVE,d0
	bne.s	.n4
	bclr	#VXB_ACTIVE,vxs_Flags+3(a0)
	and.w	#CHECKED,d1
	beq.s	.r
	bset	#VXB_ACTIVE,vxs_Flags+3(a0)
.r:	rts
.n4:	sub.l	#MI_SITE,d0		; a site: its address, opened
	bmi.s	.r
	cmp.l	g_SiteN(a4),d0
	bhs.s	.r
	lsl.l	#2,d0
	lea	g_SiteUrl(a4),a0
	move.l	(a0,d0.l),a0
	lea	g_Site(a4),a1
	jsr	StrCopy
	moveq	#GID_URL,d0
	move.l	#GTST_String,d1
	lea	g_Site(a4),a1
	bsr	SetGad
	bra	ConnectSite

About:	lea	MsgAbout(pc),a0
	bra	Alert

MsgAbout:
	dc.b	"Vecto "
	VERSION_STR
	dc.b	" ("
	VERSION_DATE
	dc.b	")",10,10
	dc.b	"An FTP client in 68k assembly,",10
	dc.b	"with vecto.library, its engine.",10,10
	dc.b	"Free software under the GNU GPL 3.",0
	even

;--------------------------------------------------------------------
; Connect - to the address typed: logged in, its directory listed
;--------------------------------------------------------------------
Connect:
	moveq	#GID_URL,d0
	bsr	GadText
	lea	g_Site(a4),a1
	jsr	StrCopy
ConnectSite:
	movem.l	a2-a3,-(sp)
	lea	g_Site(a4),a0
	tst.b	(a0)
	beq	.x
	lea	g_Url(a4),a1
	VX	VxParseUrl
	tst.l	d0
	bne.s	.ok
	lea	MsgBadUrl(pc),a0
	bsr	Status
	bra	.x
.ok:	clr.l	g_OneConn(a4)		; (a new site: two connections tried)
	clr.l	g_Linked(a4)
	clr.b	g_RPath(a4)
	bsr	Busy
	lea	g_Status(a4),a1		; "Connecting to host..."
	lea	MsgConnecting(pc),a0
	jsr	StrCopy
	lea	g_Url+vxu_Host(a4),a0
	jsr	StrCopy
	lea	SDots(pc),a0
	jsr	StrCopy
	bsr	DrawStatus
	move.l	g_Sess(a4),a0
	VX	VxQuit
	move.l	g_Sess(a4),a0
	lea	g_Url+vxu_Host(a4),a1
	move.l	g_Url+vxu_Port(a4),d0
	VX	VxConnect
	tst.l	d0
	beq.s	.err
	lea	g_Url+vxu_User(a4),a1	; a user without a password: asked
	lea	g_Url+vxu_Pass(a4),a2
	tst.b	(a1)
	beq.s	.login
	tst.b	(a2)
	bne.s	.login
	lea	MsgPassword(pc),a0
	move.l	a2,a1
	move.l	#VXU_USER-1,d0
	bsr	AskString
	lea	g_Url+vxu_User(a4),a1
	lea	g_Url+vxu_Pass(a4),a2
.login:	move.l	g_Sess(a4),a0
	VX	VxLogin
	tst.l	d0
	beq.s	.err
	moveq	#1,d0			; (lost later: made again)
	move.l	d0,g_Linked(a4)
	jsr	Used
	lea	g_Url+vxu_Path(a4),a0	; its directory
	tst.b	(a0)
	beq.s	.list
	move.l	a0,a1
	lea	SCwd(pc),a0
	bsr	Command
	beq.s	.err
.list:	bsr	Idle
	bsr	RemoteRead
	beq.s	.x
	lea	g_Title(a4),a1		; the window's title: the host
	lea	STitleSep(pc),a0
	jsr	StrCopy
	lea	g_Url+vxu_Host(a4),a0
	jsr	StrCopy
	move.l	g_Window(a4),a0
	lea	g_Title(a4),a1
	move.w	#-1,a2
	INTUI	SetWindowTitles
	bra.s	.x
.err:	bsr	Idle
	suba.l	a0,a0
	bsr	StatusError
.x:	movem.l	(sp)+,a2-a3
	rts

MsgBadUrl:	dc.b	"Not an FTP address: type ftp://host/path",0
MsgConnecting:	dc.b	"Connecting to ",0
SDots:		dc.b	"...",0
MsgPassword:	dc.b	"Password",0
STitleSep:	dc.b	"Vecto - ",0
SCwd:		dc.b	"CWD ",0
SCdup:		dc.b	"CDUP",0
SDele:		dc.b	"DELE ",0
SRmd:		dc.b	"RMD ",0
SMkd:		dc.b	"MKD ",0
SRnfr:		dc.b	"RNFR ",0
SRnto:		dc.b	"RNTO ",0
	even

; Disconnect - QUIT, the list emptied
Disconnect:
	clr.l	g_Linked(a4)
	move.l	g_Sess(a4),a0
	VX	VxQuit
	lea	g_RSide(a4),a0
	suba.l	a1,a1
	bsr	SideSet
	clr.b	g_RPath(a4)
	moveq	#GID_RPATH,d0
	move.l	#GTST_String,d1
	lea	g_RPath(a4),a1
	bsr	SetGad
	move.l	g_Window(a4),a0
	lea	STitle(pc),a1
	move.w	#-1,a2
	INTUI	SetWindowTitles
	lea	MsgDisconnected(pc),a0
	bra	Status

MsgDisconnected:	dc.b	"Disconnected",0
	even

; Reload - both lists again
Reload:	bsr	LocalRead
	tst.l	g_Linked(a4)
	beq.s	.x
	bsr	Online
	beq.s	.x
	bra	RemoteRead
.x:	rts

; Command - "<a0><a1>" to the server (a reply of 4xx, 5xx: an error)
; Out: d0 = 1 if ok
Command:
	move.l	a1,-(sp)
	lea	g_Tmp(a4),a1
	jsr	StrCopy
	move.l	(sp)+,d0
	beq.s	.s
	move.l	d0,a0
	jsr	StrCopy
.s:	move.l	g_Sess(a4),a0
	lea	g_Tmp(a4),a1
	VX	VxCommand
	tst.l	d0
	beq.s	.f
	cmp.l	#400,d0
	blo.s	.ok
	move.l	g_Sess(a4),a0
	move.l	#VXERR_REFUSED,vxs_Error(a0)
.f:	moveq	#0,d0
	rts
.ok:	moveq	#1,d0
	rts

;--------------------------------------------------------------------
; The remote list
;--------------------------------------------------------------------
; RemoteRead - the current directory listed.  Out: d0 = 1 if ok
RemoteRead:
	bsr	Busy
	lea	MsgListing(pc),a0
	bsr	Status
	move.l	g_Sess(a4),a0
	VX	VxPwd
	tst.l	d0
	beq.s	.nopwd
	move.l	d0,a0
	lea	g_RPath(a4),a1
	jsr	StrCopy
	moveq	#GID_RPATH,d0
	move.l	#GTST_String,d1
	lea	g_RPath(a4),a1
	bsr	SetGad
.nopwd:	suba.l	a0,a0
	jsr	ReadRemoteDir
	move.l	d0,-(sp)
	bsr	Idle
	move.l	(sp)+,d0
	beq.s	.err
	move.l	d0,a1
	lea	g_RSide(a4),a0
	bsr	SideSet
	lea	LRPath(pc),a0
	lea	g_RPath(a4),a1
	bsr	Log
	bsr	Counted
	moveq	#1,d0
	rts
.err:	suba.l	a0,a0
	bsr	StatusError
	moveq	#0,d0
	rts

MsgListing:	dc.b	"Listing...",0
	even

; Counted - the status: "12 entries" of the remote list
Counted:
	lea	g_Status(a4),a0
	move.l	g_RSide+sd_Dir(a4),a1
	move.l	db_Count(a1),d0
	jsr	FmtNum
	lea	MsgEntries(pc),a1
.c:	move.b	(a1)+,(a0)+
	bne.s	.c
	bra	DrawStatus

MsgEntries:	dc.b	" entries",0
	even

; RemoteGo - the directory typed
RemoteGo:
	moveq	#GID_RPATH,d0
	bsr	GadText
	move.l	a0,a1
	lea	SCwd(pc),a0
RemoteCmd:
	movem.l	a0-a1,-(sp)
	bsr	Online
	movem.l	(sp)+,a0-a1
	beq.s	.x
	bsr	Command
	beq.s	.err
	bra	RemoteRead
.err:	suba.l	a0,a0
	bra	StatusError
.x:	rts

RemoteParent:
	lea	SCdup(pc),a0
	suba.l	a1,a1
	bra.s	RemoteCmd

; RemoteOpen - the entry double-clicked: a directory entered, a file
; fetched
RemoteOpen:
	lea	g_RSide(a4),a0
	bsr	Selected
	beq.s	.x
	cmp.b	#VXE_FILE,dr_Type(a0)
	beq	DoGet
	lea	dr_Name(a0),a1		; (a link: tried as a directory)
	lea	SCwd(pc),a0
	bra.s	RemoteCmd
.x:	rts

; Selected - a0 = side: its selected record in a0.  Out: d0 = 0 none
Selected:
	move.l	sd_Sel(a0),d0
	bmi.s	.no
	move.l	sd_Index(a0),d1
	beq.s	.no
	move.l	d1,a1
	lsl.l	#2,d0
	move.l	(a1,d0.l),d0
	beq.s	.no
	move.l	d0,a0
	moveq	#1,d0
	rts
.no:	moveq	#0,d0
	rts

;--------------------------------------------------------------------
; The local list
;--------------------------------------------------------------------
; LocalRead - the drawer g_LPath listed
LocalRead:
	moveq	#GID_LPATH,d0
	move.l	#GTST_String,d1
	lea	g_LPath(a4),a1
	bsr	SetGad
	lea	g_LPath(a4),a0
	jsr	ReadLocalDir
	tst.l	d0
	bne.s	.ok
	lea	MsgNoDrawer(pc),a0
	bsr	Status
	moveq	#0,d0
.ok:	move.l	d0,a1
	lea	g_LSide(a4),a0
	bsr	SideSet
	lea	LLPath(pc),a0
	lea	g_LPath(a4),a1
	bra	Log

MsgNoDrawer:	dc.b	"That drawer cannot be read",0
	even

; LocalGo - the drawer typed
LocalGo:
	moveq	#GID_LPATH,d0
	bsr	GadText
	lea	g_LPath(a4),a1
	jsr	StrCopy
	bra.s	LocalRead

; LocalParent - the drawer's parent
LocalParent:
	movem.l	d2-d3,-(sp)
	lea	g_LPath(a4),a0
	move.l	a0,d1
	moveq	#ACCESS_READ,d2
	DOS	Lock
	move.l	d0,d3
	beq.s	.x
	move.l	d3,d1
	DOS	ParentDir
	move.l	d0,d2
	move.l	d3,d1
	DOS	UnLock
	tst.l	d2
	beq.s	.x
	bsr	NameOf
	movem.l	(sp)+,d2-d3
	bra.s	LocalRead
.x:	movem.l	(sp)+,d2-d3
	rts

; NameOf - lock d2 into g_LPath, unlocked (d2/d3 changed)
NameOf:	move.l	d2,d1
	lea	g_LPath(a4),a0
	move.l	a0,d2
	move.l	#PATH_MAX,d3
	move.l	d1,-(sp)
	DOS	NameFromLock
	move.l	(sp)+,d1
	DOS	UnLock
	rts

; LocalOpen - double-clicked: a drawer entered, a file sent
LocalOpen:
	lea	g_LSide(a4),a0
	bsr	Selected
	beq.s	.x
	cmp.b	#VXE_FILE,dr_Type(a0)
	beq	DoPut
	lea	dr_Name(a0),a1
	lea	g_LPath(a4),a0
	move.l	a0,d0
	jsr	LocalJoin
	bra	LocalRead
.x:	rts

; DoDrawer - the drawer chosen in a requester
DoDrawer:
	movem.l	a2,-(sp)
	tst.l	g_AslBase(a4)
	beq.s	.x
	clr.l	-(sp)
	pea	1.w
	pea	ASLFR_DrawersOnly
	pea	g_LPath(a4)
	pea	ASLFR_InitialDrawer
	pea	MsgChoose(pc)
	pea	ASLFR_TitleText
	move.l	g_Window(a4),-(sp)
	pea	ASLFR_Window
	moveq	#ASL_FileRequest,d0
	move.l	sp,a0
	ASLC	AllocAslRequest
	lea	36(sp),sp
	tst.l	d0
	beq.s	.x
	move.l	d0,a2
	move.l	a2,a0
	suba.l	a1,a1
	ASLC	AslRequest
	tst.l	d0
	beq.s	.free
	move.l	fr_Drawer(a2),a0
	lea	g_LPath(a4),a1
	jsr	StrCopy
	bsr	LocalRead
.free:	move.l	a2,a0
	ASLC	FreeAslRequest
.x:	movem.l	(sp)+,a2
	rts

MsgChoose:	dc.b	"Choose a drawer",0
	even

;--------------------------------------------------------------------
; Transfers
;--------------------------------------------------------------------
; DoGet - the remote entry selected into the drawer (a directory with
; all in it)
DoGet:	movem.l	d2/a2,-(sp)
	bsr	Online
	beq.s	.x
	lea	g_RSide(a4),a0
	bsr	Selected
	beq.s	.none
	move.l	a0,a2
	lea	dr_Name(a2),a1		; the local name
	lea	g_LPath(a4),a0
	move.l	a4,d0
	add.l	#g_Local,d0
	jsr	LocalJoin
	moveq	#JK_GET,d0		; in the background if it can be
	move.l	a2,a0
	jsr	BgQueue
	bne.s	.x
	bsr	Busy
	lea	dr_Name(a2),a0
	lea	g_Local(a4),a1
	cmp.b	#VXE_DIR,dr_Type(a2)
	beq.s	.tree
	jsr	GetFile
	bra.s	.done
.tree:	jsr	GetTree
.done:	bsr	Idle
	lea	MsgFetched(pc),a0
	bsr	Done
	bsr	LocalRead
	bra.s	.x
.none:	lea	MsgSelect(pc),a0
	bsr	Status
.x:	bsr	Quit
	movem.l	(sp)+,d2/a2
	rts

; DoPut - the local entry selected to the server's directory
DoPut:	movem.l	d2/a2,-(sp)
	bsr	Online
	beq.s	.x
	lea	g_LSide(a4),a0
	bsr	Selected
	beq.s	.none
	move.l	a0,a2
	lea	dr_Name(a2),a1
	lea	g_LPath(a4),a0
	move.l	a4,d0
	add.l	#g_Local,d0
	jsr	LocalJoin
	moveq	#JK_PUT,d0		; in the background if it can be
	move.l	a2,a0
	jsr	BgQueue
	bne.s	.x
	bsr	Busy
	lea	g_Local(a4),a0
	lea	dr_Name(a2),a1
	cmp.b	#VXE_DIR,dr_Type(a2)
	beq.s	.tree
	jsr	PutFile
	bra.s	.done
.tree:	jsr	PutTree
.done:	bsr	Idle
	lea	MsgSent(pc),a0
	bsr	Done
	move.l	g_Sess(a4),a0
	tst.l	vxs_Connected(a0)
	beq.s	.x
	bsr	RemoteRead
	bra.s	.x
.none:	lea	MsgSelect(pc),a0
	bsr	Status
.x:	bsr	Quit
	movem.l	(sp)+,d2/a2
	rts

MsgSelect:	dc.b	"Select a file or a drawer first",0
MsgFetched:	dc.b	" fetched, ",0
MsgSent:	dc.b	" sent, ",0
	even

; Online - connected?  A connection the server closed meanwhile (an
; idle timeout) is made again (Revive).  Else the status says why.
; Out: d0 = 1 if connected
Online:	jsr	Fresh			; (used a moment ago)
	bne.s	.yes
	tst.l	g_Linked(a4)
	beq.s	.off
	bsr	Busy
	lea	g_RPath(a4),a0
	jsr	Revive
	move.l	d0,-(sp)
	bsr	Idle
	move.l	(sp)+,d0
	bne.s	.yes
	suba.l	a0,a0
	bsr	StatusError
	moveq	#0,d0
	rts
.off:	lea	MsgOffline(pc),a0
	bsr	Status
	moveq	#0,d0
	rts
.yes:	moveq	#1,d0
	rts

MsgOffline:	dc.b	"Not connected: type an address and press Return",0
	even

; Quit - the close box was used during a transfer: quit now
Quit:	tst.l	g_QuitReq(a4)
	beq.s	.x
	moveq	#1,d0
.x:	rts

; Done - after a transfer made here: the transfer line says how it
; went ("3 files fetched, 1.2 MB", or the error, with a beep)
; In:  a0 = " fetched, " or " sent, "
Done:	move.l	a0,a1
	lea	g_XText(a4),a0
	jsr	DoneText
	bne.s	.ok
	move.l	g_Screen(a4),a0
	INTUI	DisplayBeep
.ok:	moveq	#0,d0
	bra	DrawXfer

;--------------------------------------------------------------------
; FgJob - a transfer the process had no connection for (the server
; allows one): made here, on the window's connection, in its directory
; (gone to and back), when it is the same site
; In:  a0 = the job
;--------------------------------------------------------------------
FgJob:	movem.l	d2/a2,-(sp)
	move.l	a0,a2
	tst.l	g_Linked(a4)
	beq	.other
	move.l	g_Url+vxu_Port(a4),d0
	cmp.l	j_Url+vxu_Port(a2),d0
	bne	.other
	lea	g_Url+vxu_Host(a4),a0
	lea	j_Url+vxu_Host(a2),a1
	jsr	StrICmp
	bne	.other
	moveq	#1,d0			; from now on: here
	move.l	d0,g_OneConn(a4)
	bsr	Online
	beq.s	.lost
	bsr	Busy
	moveq	#0,d2			; 1: gone to its directory
	lea	j_RDir(a2),a0
	lea	g_RPath(a4),a1
	jsr	StrSame
	bne.s	.here
	lea	SCwd(pc),a0
	lea	j_RDir(a2),a1
	bsr	Command
	beq.s	.cwdf
	moveq	#1,d2
.here:	tst.l	j_Kind(a2)
	bne.s	.put
	lea	j_Name(a2),a0
	lea	j_Local(a2),a1
	tst.l	j_Tree(a2)
	bne.s	.gt
	jsr	GetFile
	bra.s	.got
.gt:	jsr	GetTree
.got:	moveq	#1,d0
	move.l	d0,g_DirtyL(a4)
	lea	MsgFetched(pc),a0
	bra.s	.done
.put:	lea	j_Local(a2),a0
	lea	j_Name(a2),a1
	tst.l	j_Tree(a2)
	bne.s	.pt
	jsr	PutFile
	bra.s	.pd
.pt:	jsr	PutTree
.pd:	moveq	#1,d0
	move.l	d0,g_DirtyR(a4)
	lea	MsgSent(pc),a0
.done:	move.l	a0,-(sp)
	bsr	Idle
	move.l	(sp)+,a0
	bsr	Done
	tst.l	d2			; back to the directory shown
	beq.s	.x
	lea	SCwd(pc),a0
	lea	g_RPath(a4),a1
	bsr	Command
	bra.s	.x
.cwdf:	bsr	Idle
	lea	j_RDir(a2),a0
	bra.s	.fail
.other:	move.l	g_Sess(a4),a0		; "name: Not connected"
	move.l	#VXERR_NOCONN,vxs_Error(a0)
.lost:	lea	j_Name(a2),a0
.fail:	move.l	a0,g_ProgName(a4)
	moveq	#1,d0
	move.l	d0,g_Failed(a4)
	lea	MsgFetched(pc),a0
	bsr	Done
.x:	movem.l	(sp)+,d2/a2
	rts


; DoDelete - the remote entry selected, after asking
DoDelete:
	movem.l	a2,-(sp)
	bsr	Online
	beq.s	.x
	lea	g_RSide(a4),a0
	bsr	Selected
	beq.s	.x
	move.l	a0,a2
	lea	g_Tmp(a4),a1		; "Delete name?"
	lea	MsgDelete(pc),a0
	jsr	StrCopy
	lea	dr_Name(a2),a0
	jsr	StrCopy
	move.b	#'?',(a1)+
	clr.b	(a1)
	lea	g_Tmp(a4),a0
	lea	SDelCancel(pc),a1
	bsr	Ask
	beq.s	.x
	lea	SDele(pc),a0
	cmp.b	#VXE_DIR,dr_Type(a2)
	bne.s	.d
	lea	SRmd(pc),a0
.d:	lea	dr_Name(a2),a1
	bsr	RemoteCmd
.x:	movem.l	(sp)+,a2
	rts

MsgDelete:	dc.b	"Delete ",0
SDelCancel:	dc.b	"Delete|Cancel",0
	even

; DoMkdir - a new directory, its name asked
DoMkdir:
	bsr	Online
	beq.s	.x
	clr.b	g_Ask(a4)
	lea	MsgNewDir(pc),a0
	lea	g_Ask(a4),a1
	move.l	#PATH_MAX-1,d0
	bsr	AskString
	beq.s	.x
	lea	SMkd(pc),a0
	lea	g_Ask(a4),a1
	bra	RemoteCmd
.x:	rts

MsgNewDir:	dc.b	"New directory",0
	even

; DoRename - the remote entry selected, its new name asked
DoRename:
	movem.l	a2,-(sp)
	bsr	Online
	beq.s	.x
	lea	g_RSide(a4),a0
	bsr	Selected
	beq.s	.x
	move.l	a0,a2
	lea	dr_Name(a2),a0
	lea	g_Ask(a4),a1
	jsr	StrCopy
	lea	MsgRename(pc),a0
	lea	g_Ask(a4),a1
	move.l	#PATH_MAX-1,d0
	bsr	AskString
	beq.s	.x
	bsr	Online			; (asked a while: checked again)
	beq.s	.x
	lea	SRnfr(pc),a0		; (RNTO next: nothing between)
	lea	dr_Name(a2),a1
	bsr	Command
	beq.s	.err
	lea	SRnto(pc),a0
	lea	g_Ask(a4),a1
	bsr	Command
	beq.s	.err
	bsr	RemoteRead
	bra.s	.x
.err:	suba.l	a0,a0
	bsr	StatusError
.x:	movem.l	(sp)+,a2
	rts

MsgRename:	dc.b	"Rename to",0
	even

;--------------------------------------------------------------------
; AskString - a small window asking for a text
; In:  a0 = title, a1 = the text (shown, and the answer), d0 = its room
; Out: d0 = 1 if OK (Return), 0 cancelled
;--------------------------------------------------------------------
AskString:
	movem.l	d2-d7/a2-a3/a5,-(sp)
	move.l	a0,d6			; title
	move.l	a1,a5			; text
	move.l	d0,d7			; room
	moveq	#0,d2			; the answer
	clr.l	g_AskGads(a4)
	lea	g_AskGads(a4),a0
	GT	CreateContext
	tst.l	d0
	beq	.free
	move.l	d0,a3			; (the previous gadget)
	move.l	g_Window(a4),a0
	move.l	g_FontX(a4),d4		; 40 letters wide
	mulu.w	#40,d4
	lea	g_NewGad(a4),a1		; the string gadget
	moveq	#0,d0
	move.b	wd_BorderLeft(a0),d0
	addq.w	#8,d0
	move.w	d0,gng_LeftEdge(a1)
	moveq	#0,d0
	move.b	wd_BorderTop(a0),d0
	addq.w	#4,d0
	move.w	d0,gng_TopEdge(a1)
	move.w	d4,d0
	sub.w	#16,d0
	move.w	d0,gng_Width(a1)
	move.l	g_FontY(a4),d0
	addq.w	#6,d0
	move.w	d0,gng_Height(a1)
	clr.l	gng_GadgetText(a1)
	move.l	g_Font(a4),gng_TextAttr(a1)
	move.w	#1,gng_GadgetID(a1)
	clr.l	gng_Flags(a1)
	move.l	g_VisualInfo(a4),gng_VisualInfo(a1)
	clr.l	-(sp)
	move.l	d7,-(sp)
	pea	GTST_MaxChars
	move.l	a5,-(sp)
	pea	GTST_String
	move.l	sp,a2
	moveq	#STRING_KIND,d0
	move.l	a3,a0
	GT	CreateGadgetA
	lea	20(sp),sp
	move.l	d0,d3			; (the string gadget)
	beq	.free
	lea	g_NewGad(a4),a1		; OK and Cancel under it
	move.w	gng_Height(a1),d0
	addq.w	#4,d0
	add.w	d0,gng_TopEdge(a1)
	move.w	gng_TopEdge(a1),d5	; (the window's height from them)
	add.w	gng_Height(a1),d5
	addq.w	#4,d5
	and.l	#$ffff,d5
	move.w	gng_Width(a1),d0
	lsr.w	#2,d0
	move.w	d0,gng_Width(a1)
	lea	SOk(pc),a0
	move.l	a0,gng_GadgetText(a1)
	move.w	#2,gng_GadgetID(a1)
	move.l	d3,a0
	suba.l	a2,a2
	moveq	#BUTTON_KIND,d0
	GT	CreateGadgetA
	tst.l	d0
	beq	.free
	lea	g_NewGad(a4),a1
	move.w	d4,d1
	sub.w	gng_Width(a1),d1
	sub.w	#12,d1
	move.w	d1,gng_LeftEdge(a1)
	lea	SCancel(pc),a0
	move.l	a0,gng_GadgetText(a1)
	move.w	#3,gng_GadgetID(a1)
	move.l	d0,a0
	suba.l	a2,a2
	moveq	#BUTTON_KIND,d0
	GT	CreateGadgetA
	tst.l	d0
	beq	.free
	move.l	g_Window(a4),a0		; the window, over ours
	move.l	g_Screen(a4),a1
	moveq	#0,d0
	move.b	sc_WBorBottom(a1),d0
	add.l	d0,d5
	clr.l	-(sp)
	pea	IDCMP_GADGETUP!IDCMP_CLOSEWINDOW!IDCMP_REFRESHWINDOW!IDCMP_VANILLAKEY
	pea	WA_IDCMP
	pea	WFLG_DRAGBAR!WFLG_DEPTHGADGET!WFLG_CLOSEGADGET!WFLG_ACTIVATE!WFLG_SMART_REFRESH
	pea	WA_Flags
	move.l	d6,-(sp)
	pea	WA_Title
	move.l	g_AskGads(a4),-(sp)
	pea	WA_Gadgets
	move.l	d5,-(sp)
	pea	WA_Height
	move.l	d4,-(sp)
	pea	WA_Width
	move.l	a1,-(sp)
	pea	WA_PubScreen
	moveq	#0,d0
	move.w	wd_TopEdge(a0),d0
	add.l	#20,d0
	move.l	d0,-(sp)
	pea	WA_Top
	moveq	#0,d0
	move.w	wd_LeftEdge(a0),d0
	add.l	#20,d0
	move.l	d0,-(sp)
	pea	WA_Left
	suba.l	a0,a0
	move.l	sp,a1
	INTUI	OpenWindowTagList
	lea	19*4(sp),sp
	move.l	d0,a3			; a3 = its window
	tst.l	d0
	beq	.free
	move.l	a3,a0
	suba.l	a1,a1
	GT	GT_RefreshWindow
	move.l	d3,a0			; typing at once
	move.l	a3,a1
	suba.l	a2,a2
	INTUI	ActivateGadget
.wait:	move.l	wd_UserPort(a3),a0
	moveq	#0,d1
	move.b	MP_SIGBIT(a0),d1
	moveq	#0,d0
	bset	d1,d0
	EXEC	Wait
.msg:	move.l	wd_UserPort(a3),a0
	GT	GT_GetIMsg
	tst.l	d0
	beq.s	.wait
	move.l	d0,a1
	move.l	im_Class(a1),d4
	move.l	im_IAddress(a1),d5
	move.w	im_Code(a1),d6
	GT	GT_ReplyIMsg
	cmp.l	#IDCMP_CLOSEWINDOW,d4
	beq.s	.done
	cmp.l	#IDCMP_REFRESHWINDOW,d4
	bne.s	.k
	move.l	a3,a0
	GT	GT_BeginRefresh
	move.l	a3,a0
	moveq	#1,d0
	GT	GT_EndRefresh
	bra.s	.msg
.k:	cmp.l	#IDCMP_VANILLAKEY,d4
	bne.s	.g
	cmp.b	#27,d6			; Esc
	beq.s	.done
	bra.s	.msg
.g:	cmp.l	#IDCMP_GADGETUP,d4
	bne.s	.msg
	move.l	d5,a0
	move.w	gg_GadgetID(a0),d0
	cmp.w	#3,d0			; Cancel
	beq.s	.done
	cmp.w	#1,d0			; the string: Return, not Tab
	bne.s	.ok
	cmp.w	#9,d6
	beq.s	.msg
.ok:	moveq	#1,d2
	move.l	d3,a0
	move.l	gg_SpecialInfo(a0),a0
	move.l	si_Buffer(a0),a0
	move.l	a5,a1
	jsr	StrCopy
.done:	move.l	a3,a0
	INTUI	CloseWindow
.free:	move.l	g_AskGads(a4),a0
	GT	FreeGadgets
	clr.l	g_AskGads(a4)
	move.l	d2,d0
	movem.l	(sp)+,d2-d7/a2-a3/a5
	tst.l	d0
	rts

SCancel:	dc.b	"Cancel",0
	even

;--------------------------------------------------------------------
; The lists' contents
;--------------------------------------------------------------------
; SideSet - side a0 shows directory a1 (or nothing, a1 = 0); the one
; before is freed
SideSet:
	movem.l	d2-d4/a2-a3/a5,-(sp)
	move.l	a0,a5
	move.l	a1,a3
	move.l	sd_Gad(a5),d0		; the list off the gadget
	moveq	#-1,d1
	move.l	d1,a1
	move.l	#GTLV_Labels,d1
	tst.l	g_Window(a4)
	beq.s	.off
	bsr	SetGad
.off:	move.l	a5,a0
	bsr	SideFree
	move.l	a3,sd_Dir(a5)
	beq	.show
	move.l	a3,a0			; sorted
	jsr	DirIndex
	move.l	d0,sd_Index(a5)
	beq	.show
	move.l	d0,a2			; the room for the nodes
	moveq	#0,d2
.sz:	move.l	(a2)+,d0
	beq.s	.alloc
	move.l	d0,a0
	lea	dr_Name(a0),a0
	jsr	StrLen
	add.l	#LN_SIZE+2+20,d0
	and.b	#$fe,d0
	add.l	d0,d2
	bra.s	.sz
.alloc:	move.l	d2,d0
	addq.l	#4,d0
	moveq	#MEMF_ANY,d1
	EXEC	AllocVec
	move.l	d0,sd_Nodes(a5)
	beq.s	.show
	move.l	d0,a3			; the nodes: "name/" or "name  12 KB"
	move.l	sd_Index(a5),a2
.n:	move.l	(a2)+,d0
	beq.s	.show
	move.l	d0,a1
	lea	LN_SIZE(a3),a0
	move.l	a0,LN_NAME(a3)
	clr.b	LN_TYPE(a3)
	clr.b	LN_PRI(a3)
	movem.l	a1-a2,-(sp)
	lea	dr_Name(a1),a1
.c:	move.b	(a1)+,(a0)+
	bne.s	.c
	subq.l	#1,a0
	move.l	(sp),a1
	cmp.b	#VXE_FILE,dr_Type(a1)
	beq.s	.file
	move.b	#'/',(a0)+
	clr.b	(a0)+
	bra.s	.add
.file:	move.b	#' ',(a0)+
	move.b	#' ',(a0)+
	move.l	dr_Size(a1),d0
	jsr	FmtSize
	addq.l	#1,a0
.add:	move.l	a0,d4			; (the next node: even)
	addq.l	#1,d4
	and.b	#$fe,d4
	lea	sd_List(a5),a0
	move.l	a3,a1
	EXEC	AddTail
	move.l	d4,a3
	movem.l	(sp)+,a1-a2
	bra.s	.n
.show:	moveq	#-1,d0
	move.l	d0,sd_Sel(a5)
	tst.l	g_Window(a4)
	beq.s	.x
	clr.l	-(sp)			; the list back, nothing selected
	pea	0.w
	pea	GTLV_Top
	pea	-1.w
	pea	GTLV_Selected
	pea	sd_List(a5)
	pea	GTLV_Labels
	move.l	sd_Gad(a5),d0
	bsr	GadPtr
	move.l	g_Window(a4),a1
	suba.l	a2,a2
	move.l	sp,a3
	GT	GT_SetGadgetAttrsA
	lea	28(sp),sp
.x:	movem.l	(sp)+,d2-d4/a2-a3/a5
	rts

; Again - a list read again after a transfer (d0 = 0 the drawer's, 1
; the server's), keeping its selected entry (by name) and its top
Again:	movem.l	d2-d4/a2-a3,-(sp)
	lea	-256(sp),sp
	move.l	d0,d3
	lea	g_LSide(a4),a2
	tst.l	d3
	beq.s	.s
	lea	g_RSide(a4),a2
.s:	clr.b	(sp)			; the name selected
	move.l	a2,a0
	bsr	Selected
	beq.s	.top
	lea	dr_Name(a0),a0
	move.l	sp,a1
	move.w	#254,d0
.c:	move.b	(a0)+,(a1)+
	dbeq	d0,.c
	clr.b	(a1)
.top:	move.l	a2,a0
	bsr	ListTop
	move.l	d0,d2
	tst.l	d3
	bne.s	.r
	bsr	LocalRead
	bra.s	.find
.r:	bsr	Online
	beq	.x
	bsr	RemoteRead
.find:	moveq	#-1,d4			; that name again
	tst.b	(sp)
	beq.s	.set
	move.l	sd_Index(a2),d0
	beq.s	.set
	move.l	d0,a3
	moveq	#0,d3
.f:	move.l	(a3)+,d0
	beq.s	.set
	move.l	d0,a0
	lea	dr_Name(a0),a0
	move.l	sp,a1
	jsr	StrSame
	bne.s	.got
	addq.l	#1,d3
	bra.s	.f
.got:	move.l	d3,d4
.set:	move.l	d4,d0			; (nothing to keep: none selected,
	addq.l	#1,d0			; the top at 0)
	or.l	d2,d0
	beq.s	.x
	tst.l	sd_Index(a2)
	beq.s	.x
	move.l	d4,sd_Sel(a2)
	clr.l	-(sp)
	move.l	d2,-(sp)
	pea	GTLV_Top
	move.l	d4,-(sp)
	pea	GTLV_Selected
	move.l	sd_Gad(a2),d0
	bsr	GadPtr
	move.l	g_Window(a4),a1
	suba.l	a2,a2
	move.l	sp,a3
	GT	GT_SetGadgetAttrsA
	lea	20(sp),sp
.x:	lea	256(sp),sp
	movem.l	(sp)+,d2-d4/a2-a3
	rts

; ListTop - side a0's first line shown (0 before GadTools V39)
; Out: d0 = its number
ListTop:
	movem.l	a2-a3,-(sp)
	moveq	#0,d1
	move.l	g_GadToolsBase(a4),a1
	cmp.w	#39,LIB_VERSION(a1)
	blo.s	.x
	move.l	d1,-(sp)		; (the answer)
	move.l	sp,d1
	clr.l	-(sp)
	move.l	d1,-(sp)
	pea	GTLV_Top
	move.l	sd_Gad(a0),d0
	bsr	GadPtr
	move.l	g_Window(a4),a1
	suba.l	a2,a2
	move.l	sp,a3
	GT	GT_GetGadgetAttrsA
	lea	12(sp),sp
	move.l	(sp)+,d1
.x:	move.l	d1,d0
	movem.l	(sp)+,a2-a3
	rts

; SideFree - side a0's directory, index and nodes freed (its list
; emptied; it must be off the gadget)
SideFree:
	movem.l	a2,-(sp)
	move.l	a0,a2
	move.l	sd_Nodes(a2),d0
	beq.s	.n
	move.l	d0,a1
	EXEC	FreeVec
	clr.l	sd_Nodes(a2)
.n:	move.l	sd_Index(a2),d0
	beq.s	.i
	move.l	d0,a1
	EXEC	FreeVec
	clr.l	sd_Index(a2)
.i:	move.l	sd_Dir(a2),a0
	jsr	FreeDir
	clr.l	sd_Dir(a2)
	lea	sd_List(a2),a0
	bsr	NewList
	movem.l	(sp)+,a2
	rts
