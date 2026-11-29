# Vecto

An FTP client for classic AmigaOS, written entirely in 68k assembly: a
Shell command for scripts and quick jobs, an interactive session like
the classic `ftp`, and a Workbench program with the server's files and
a local drawer side by side. The FTP engine is a shared library,
`vecto.library`, which the web browser [Velox](../velox) uses for its
`ftp://` pages too.

## What you need

- A 68000 or better, Kickstart 2.04 or newer (tested on 3.1, on an
  emulated A1200 and A600)
- A TCP/IP stack with bsdsocket.library (Roadshow, AmiTCP, Miami)

## Installing

Copy the `Vecto` drawer anywhere. Vecto finds `vecto.library` in its
`Libs` drawer; copy it to `LIBS:` so that Velox finds it too.

## The Shell command

```
Vecto [URL] [FILES...] [TO=drawer|file] [PUT] [LS] [ALL] [RESUME]
      [ASCII] [ACTIVE] [QUIET] [VERBOSE] [USER=name] [PASSWORD=pw]
      [CMD="command; command"] [GUI] [LOG=file]
```

An address is `ftp://user:password@host:port/path`. Without a user the
login is anonymous; with a user and no password, Vecto asks for it
(not shown as it is typed). `ftp://` may be left out. Paths are relative
to the login directory; a second `/` (or `%2F`) makes one absolute.

| Command line                                          | Does                                   |
|-------------------------------------------------------|----------------------------------------|
| `Vecto ftp://main.aminet.net/comm/tcp/`         | lists the directory                    |
| `Vecto ftp://host/pub/file.lha`                      | fetches the file into the current drawer |
| `Vecto ftp://host/pub/file.lha TO=RAM:`              | ... into RAM: (or to the name given)   |
| `Vecto ftp://host/pub/#?.lha` or `.../*.lha`         | fetches the matching files             |
| `Vecto ftp://host/pub/ a.lha b.readme`               | fetches those files from the directory |
| `Vecto ftp://host/pub/dir/ ALL TO=Work:`             | fetches the directory and all in it    |
| `Vecto ftp://host/incoming/ PUT Work:new/#?.lha`     | sends the matching files               |
| `Vecto ftp://host/incoming/ PUT ALL Work:project`    | sends a drawer and all in it           |
| `Vecto ftp://host/big.lha RESUME`                    | goes on with a file fetched in part    |
| `Vecto ftp://host/ CMD="cd pub; get x.lha; ls"`      | runs session commands, then quits      |
| `Vecto`                                              | an interactive session                 |
| `Vecto <script`                                      | the commands in a file                 |
| `Vecto GUI ftp://host/`                              | the window                             |

On a console, a transfer shows a progress line (`big.lha  45%  1.2 MB
of 2.7 MB  34.1 KB/s`) and ends with its size and speed; `QUIET` shows
nothing but errors. Files keep their date on the server. Ctrl-C stops
the transfer under way (and the rest of a batch).

The return code is 0 when all went well, 10 when something failed (a
file of a batch, a command), 20 when Vecto could not run (no
`vecto.library`, no TCP/IP stack). Commands from `CMD=` or from a file
stop at the first failure, so `cd x; delete y` never deletes in the
wrong directory.

### The interactive session

```
1.Work:> Vecto
Vecto 0.1.0 - type help for the commands
Vecto> open main.aminet.net
Vecto> cd comm/tcp
Vecto> mget vecto#?
Vecto> quit
```

| Command                          | Does                                      |
|----------------------------------|-------------------------------------------|
| `open HOST [PORT]`, `open URL`   | connect (anonymous unless the URL has a user) |
| `user NAME [PASSWORD]`           | log in as NAME                            |
| `close`, `quit` (`bye`, `exit`)  | disconnect; leave Vecto                  |
| `ls [PATH]`, `dir`, `nls`        | list (long, names only)                   |
| `cd DIR`, `cdup`, `pwd`          | the remote directory                      |
| `lcd [DRAWER]`, `lls [DRAWER]`   | the local drawer                          |
| `get FILE [LOCAL]`, `reget`      | fetch a file (reget: resume)              |
| `mget PATTERN...`                | fetch the files matching (`#?` or `*`)    |
| `mirror DIR [DRAWER]`            | fetch a directory and all in it           |
| `put FILE [REMOTE]`, `reput`     | send a file (reput: resume)               |
| `mput PATTERN...`                | send the files matching                   |
| `putdir DRAWER [DIR]`            | send a drawer and all in it               |
| `delete`, `mkdir`, `rmdir`       | remove a file, make, remove a directory   |
| `rename FROM TO`, `size FILE`    | rename; the size of a file                |
| `binary`, `ascii`                | the transfer type                         |
| `passive`, `active`              | PASV or PORT data connections             |
| `verbose`                        | show all the server's replies, or not     |
| `quote LINE`, `site ARGS`        | a raw command, a SITE command             |
| `status`, `!COMMAND`, `help`     | the connection; a Shell command; the list |

Names with blanks go in quotes: `get "read me.txt"`.

## The Workbench program

Double-click the icon, or `Vecto GUI` from the Shell. The window shows
the server's files on the left and a local drawer on the right; it can
have any size and uses the screen's font.

- Type an address and press Return (or Connect). The Sites menu keeps
  addresses (Add this site); they live in `ENVARC:Vecto/Sites`, one a
  line, so any editor can change them.
- Double-click a directory to enter it, a file to transfer it to the
  other side. Get and Put do the same for the entry selected, and take
  a whole directory with all in it.
- Transfers run in the background on a second connection, so you go
  on browsing meanwhile (more transfers wait their turn). The transfer
  line shows the file, how much is done and the speed, with a bar;
  Stop (or Esc) stops it and drops those waiting. A server that allows
  one connection gets them on the window's own connection, as before.
  Quitting while files come asks first.
- Delete (it asks first), MkDir, Rename; Parent; Drawer (a requester);
  Reload. The Transfer menu has Resume, ASCII and Active mode.
- Keys: cursor up and down select in a list, left and right go to the
  other list, Return opens, Backspace goes up, Del deletes, Tab goes to
  the address. Amiga-G/P get/put, Amiga-R reloads, Amiga-Q quits.

Tool types: `URL=` (connect at once), `DRAWER=` (the local drawer),
`PUBSCREEN=`. The drawer and the last address are kept in
`ENVARC:Vecto/Drawer` and `ENVARC:Vecto/Site`.

## vecto.library

The FTP engine, for any program (Velox's `ftp://` pages use it):
connections and logins, commands and their replies, data connections
(passive with an EPSV fallback, or active), transfers to and from hooks
or files with resuming and ASCII line ends, directory listings parsed
from MLSD or LIST (Unix, DOS/IIS, ISO dates), `ftp://` addresses. Its
waits can go through the program's own (Velox's loader yields there),
or watch the program's signals (Vecto's window). `include/vecto.i`
documents it; programs copy that file.

## Building

Vecto uses Velox's toolchain (vasm, vlink, the NDK 3.1, amitools): set
`VELOX` to a Velox checkout (default `../velox`) where
`tools/bootstrap.sh` has run.

- `make`: `build/Vecto` and `build/vecto.library`
- `make test`: the parsers' tests under vamos
- `test/emu.sh --auto`: the emulator tests (FS-UAE, Workbench 3.1,
  three test FTP servers on the host)
- `make lint`, `make size`, `make dist`, `make release`, `make aminet`

## License

Copyright © 2026 Johan Smolinski. Vecto is free software: you can
redistribute it and/or modify it under the terms of the GNU General
Public License version 3, as published by the Free Software Foundation.
It comes with no warranty.
