# Vecto

An FTP client for classic AmigaOS in pure 68k assembly: `Vecto` (the
Shell command, the interactive session and the Workbench GUI in one
program) and `vecto.library` (the FTP engine, shared with Velox's
`ftp://` pages). Read `docs/DESIGN.md` for the decisions.

## Layout

- `include/vecto.i`: the library's interface (LVOs, VxSession,
  VxEntry, VxUrl). Programs copy it; Velox has a copy in
  `../velox/src/vecto.i`, which must be kept the same (copy it after
  every change). Its names have `vx` prefixes (`vxs_`, `vxe_`, `vxu_`)
  so they do not meet a program's own.
- `lib/`: vecto.library. `lib.s` (resident tag, entry points), `net.s`
  (sockets, waits, the control connection's reading; after Velox's
  conn.s), `session.s` (commands, replies, login, FEAT), `data.s`
  (PASV/EPSV/PORT, transfers, listings), `parse.s` (LIST/MLSD lines,
  URLs, dates: pure, also linked into the unit tests).
- `src/`: Vecto. `main.s` (startup), `cli.s` (Shell command and
  session), `gui.s` (the window), `bg.s` (the window's transfers in a
  process with its own connection), `xfer.s` (transfers, patterns,
  trees for both), `dir.s` (directories read into memory, sorted),
  `out.s` (output, numbers, sizes, dates, error texts). Code that the
  process runs (xfer.s, dir.s, out.s) keeps its state behind a4 and
  never `lea G,a4`: hooks take their block from `vxs_UserData`.
- `gfx/icon-mwb.png`: the icon (MagicWB's 8 colours), drawn by
  `tools/vecticon.py`: a cart carrying a page and a disk, on its way
  (vecto is Latin for "I carry": Vecto carries files). Change the
  script, not the picture.
- `test/`: `vxtest.s` + `unit/*.vt` (vamos), `amiga/` (emulator
  tests), `ftpserver.py` (the test FTP server), `ftproot/` + `mkroot.py`
  (its files).

## Build

- The toolchain is Velox's (`VELOX`, default `../velox`; its
  `tools/bootstrap.sh` builds it). Its Workbench copy (unpacked by its
  `test/emu.sh`) is copied into `build/` for the emulator tests.
- `make`: `build/Vecto` and `build/vecto.library` (68000 code:
  `-m68000`; no 68020 instructions or addressing modes).
- `make test`: the parsers under vamos (`test/unit/*.vt` against
  `.expected`). Fast: use it for parse.s.
- `make lint`: Velox's `tools/lint.py` on lib/ and src/. Keep it clean.
- `make size`: against the targets (library 12 KB, program 24 KB);
  raise them when a feature needs it.
- `test/emu.sh --auto [TEST...]`: FS-UAE (A1200, Kickstart and
  Workbench 3.1, `build/` as `VECTO:`), with test FTP servers on 2121
  (modern), 2122 (old: DOS LIST, no FEAT, PASV refused), 2123 (slow,
  20 KB/s), 2124 (one connection at a time) and 2125 (closes idle
  connections after 3 s). `TEST.prep` makes files first, `TEST.host` drives the GUI
  with keys (Velox's `test/xdrive.py`), `TEST.check` checks. Vecto's
  `LOG=` writes the GUI's events (status lines, paths, selections).
  Velox's emulator tests use port 2121 too: never run both at once.
  `MODEL=A600` runs them on a 68000 (the A600's Kickstart 3.1, in
  `~/amiga/a600.rom`): do so after changes that could bring in 68020
  code. `aminet` (manual) runs against the real main.aminet.net.
- `vamos` runs Vecto itself (its bsdsocket is a stub): handy to check
  the session's commands without the emulator
  (`printf 'help\nlls\n' | vamos -C 68000 build/Vecto`).

## Assembly conventions (as in Velox)

- vasm Motorola syntax, `-x` (undefined symbols are errors).
- **a4 always points to the global block**: `G` in Vecto (`g_Xxx(a4)`,
  `src/prog.i`), the session in the library (`vxs_Xxx(a4)`). Library
  entry points set it (`VXENTRY` in lib.s). Hooks the library calls
  get the library's a4: they `lea G,a4` and put it back.
- Scratch: d0-d1/a0-a1/a6. Every routine keeps d2-d7/a2-a3/a5.
- Results in d0 with the CCR set from it, unless the header says
  otherwise. Failure is 0 (`vxs_Error` / the session's error).
- Restore data registers with `movem.l (sp)+,dN`, never `move.l`, which
  sets the CCR from the restored value (this bug happened here too).
  A `clr.l` of a flag just before `rts` changes the CCR as well: test
  d0 again.
- Library calls use the macros (`EXEC`, `DOS`, `SOCK`, `VX`, `INTUI`,
  `GT`, `GFX`, `ASLC`), which load a6: never keep a value in a6.
- Tag lists are pushed on the stack: count the longs when popping them
  (a wrong count crashed the GUI).
- vasm directives are reserved: no labels or macros named `Fail`,
  `List`, `Entry`, `ASL` ... (`ASL` as a macro replaced the `asl`
  instruction).
- `vlink` puts the objects in the order given: `main.o` first.
- Each routine gets a header comment with In/Out. Cleanup routines are
  safe when the resource was never acquired.

## The library

- A session belongs to the task that made it (its bsdsocket base is
  that task's, or the one the program gives: Velox gives its own, so
  its WaitSelect knows the sockets).
- Waits: `vxs_WaitHook` (the program waits: Velox's loader yields), or
  WaitSelect with `vxs_SigMask` and Ctrl-C; signals go to `vxs_SigHook`
  (Vecto's window is served there during transfers). A hook that
  returns 0 stops the transfer: the data connection is closed, ABOR
  sent, the replies read.
- `VxParseUrl`: no `#fragment` (ftp has none; `#?` is an Amiga
  pattern). Paths are relative to the login directory.
- Commands with CR or LF in them are refused (no command injection
  through an address).
