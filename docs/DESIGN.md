# Vecto design

## Targets and fixed decisions

| Decision    | Choice                                                         |
|-------------|----------------------------------------------------------------|
| OS          | Kickstart 2.04 (V37) or newer; V39 features used when there    |
| CPU         | 68000 or better (`-m68000`): FTP is useful on an A500 too      |
| Networking  | bsdsocket.library (Roadshow, AmiTCP, Miami)                    |
| Programs    | one executable for the Shell and Workbench, one shared library |
| Size        | as small as is realistic: ~20 KB program, ~8 KB library        |
| Speed       | 32 KB data buffer, big socket buffers, no copying per byte     |

## Why a library

The FTP engine (connections, replies, data connections, transfers,
listings, addresses) is `vecto.library`:

- Velox gets `ftp://` with 3 KB of its own code (pages made from the
  listings, its waits, its error texts), and works without the library
  (the page then says where to get it).
- Vecto's Shell command and GUI are one program on top of it.
- Other programs can use it: the interface is `include/vecto.i`.

The program and the library share nothing at run time but the
interface. Both use Velox's conventions (a4 = the global block), so
code moves between them and Velox: `net.s` is Velox's conn.s without
TLS, with the session in a4.

## The session and its waits

Everything happens in the task that made the session. Sockets are
non-blocking; every wait goes through `WaitSock`:

- with `vxs_WaitHook`, the program waits (Velox: `WaitSocket`, which in
  a loader yields to the event loop until the socket is ready, so the
  window is served and other tabs load);
- else WaitSelect with the timeout, Ctrl-C and `vxs_SigMask`. Signals of
  the mask go to `vxs_SigHook` (Vecto's GUI reads its window there:
  Stop, Esc, refresh, a new size), which says whether to stop.

A stopped transfer closes the data connection, sends ABOR and NOOP,
and reads the replies up to NOOP's 200, keeping the error. How many
come before it depends on when the server saw ABOR: 426 and 226 during
the transfer, but 226 and another 225/226 when the transfer had just
ended (its reply, then ABOR's), so counting them would leave the
session one reply behind. If the
control connection fails (a send or a read fails, or the server says
421, as it does after an idle timeout), the session is closed and can
connect again.

## Data connections

Passive by default: PASV, using the control connection's address (the
one in the reply is often wrong behind NAT); a server that refuses
PASV (5xx) gets EPSV from then on. Active: a listening socket on our
address (from the control connection), PORT, accept after the 1xx
reply.

Transfers go through a "sink" (receive) or "source" (send) routine:
the program's hook (VxRetr, VxStor), a DOS file (VxGetFile, VxPutFile:
ASCII line ends converted, the remote date set with MDTM, resuming
from the local or remote size), or the listing's line splitter.
`vxs_ProgressHook` is called per block; the program decides how often
it shows it (Vecto: twice a second).

## Listings

MLSD when FEAT says so, else LIST, parsed by `VxParseLine`:

- MLSD facts (type, size, modify, UNIX.mode; cdir/pdir dropped);
- Unix `ls -l`, also without a group, with ACL marks, `Nov 28 22:19`
  (this year or the last), `Nov 28  2025`, `28 Nov`, `2026-11-28
  22:19`, links (`name -> target`): the size is the field before the
  date, wherever that is;
- DOS/IIS: `11-28-26  10:19PM  <DIR>  name`, sizes with separators.

Dates are seconds since 1.1.1978 (the Amiga's epoch). `test/unit`
covers the formats.

## Vecto

- The Shell command parses its arguments with ReadArgs. One job a
  command line, or a session (interactive with a prompt, or from a
  file: then the first failure stops it, as in `CMD=`).
- `xfer.s` has the transfers both front ends use: a file, the files
  matching a pattern (`*` made `#?`; the remote directory read, the
  names matched with MatchPatternNoCase), and trees both ways. Paths
  are built in buffers allocated per level, so deep trees need little
  stack.
- `dir.s` reads directories into a block of records and sorts an index
  of them (drawers first, then by name; Shell sort, quick enough on a
  68000 for a few thousand entries).
- The GUI: GadTools gadgets made for the window's size (made again on
  a new size), the screen's font, listviews fed from the blocks, a
  transfer line with a progress bar and a status line drawn by hand,
  menus made from a template and the sites. During network work `Busy`
  enables Stop and sets the busy pointer; the library's signal hook
  serves the window.
- Transfers in the background (`bg.s`): Get and Put queue a job (the
  site, the remote directory from PWD, the name, the local path) for a
  process with its own session (sessions belong to their task) and a
  copy of the global block, so it runs the same `xfer.s` code; the
  hooks find their block through `vxs_UserData`. The window's block
  holds the queue, the jobs done and the progress text, which the
  process changes under Forbid before signalling the window. Ctrl-C to
  the process stops it. It ends when the queue is empty (QUIT first),
  in Forbid, so the window can wait for it before quitting.
- Lost connections (`Revive`, xfer.s): servers close idle control
  connections (421, or silently). Before a remote action of the user
  (the session's `Need`, the window's `Online`), a connection unused
  for 5 s is asked with NOOP (10 s for the reply); one found closed is
  made again if the user had connected (`g_Linked`): the same login
  (`g_Url`, a password asked once is kept), then back to `g_RPath`
  (the window's from its listings, the session's from PWD after each
  cd). Checking first rather than retrying after a failure keeps a
  transfer or RNFR/RNTO from starting on a dead connection.
- A server that refuses the second connection (a limit per address
  is common) gets the job back: the window makes it on its own
  connection (going to the job's directory and back), and makes the
  site's next transfers there at once.

## Velox's ftp://

`../velox/src/ftp.s`: HttpGet hands ftp:// addresses to FtpGet, which
fills `g_Resp` as an HTTP response would be: a file with a type from
its name (HTML, text, pictures, else a file to save), a directory as a
page (a `<pre>` listing: quick to lay out even for thousands of
entries), a directory named without its `/` as a 301 to it. The
session is kept for the next page (like keep-alive) and made again if
the server closed it; tabs take turns with it (`g_FtpLock`). Its
buffers are allocated (Velox's global block has little room left
below 32 KB).
