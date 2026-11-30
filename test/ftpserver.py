#!/usr/bin/env python3
"""A small FTP server for Vecto's tests (RFC 959 and the usual
extensions: FEAT, SIZE, MDTM, REST, MLSD, EPSV).

    ftpserver.py PORT ROOT [options]

Logins: "anonymous" (any password) and "test" / "secret".  Everyone may
write.  Options make it behave like other servers:

    --no-feat     no FEAT, SIZE, MDTM, MLSD (an old server)
    --dos         LIST in the DOS/IIS style
    --no-pasv     PASV refused (500): EPSV only
    --slow N      data connections send N bytes a second
    --one         one connection at a time: a second one gets 421
    --idle N      after N seconds without a command: 421, closed
    --log FILE    the commands received, one a line
"""
import os
import socket
import stat
import sys
import threading
import time

ARGS = sys.argv[1:]
PORT = int(ARGS[0])
ROOT = os.path.realpath(ARGS[1])
OPT = set(a for a in ARGS[2:] if a.startswith("--"))
SLOW = 0
IDLE = None
LOG = None
if "--slow" in ARGS:
    SLOW = int(ARGS[ARGS.index("--slow") + 1])
if "--idle" in ARGS:
    IDLE = int(ARGS[ARGS.index("--idle") + 1])
if "--log" in ARGS:
    LOG = open(ARGS[ARGS.index("--log") + 1], "a", buffering=1)
ACTIVE = [0]
ACTIVE_LOCK = threading.Lock()
MONTHS = "Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec".split()


class Session(threading.Thread):
    def __init__(self, conn):
        super().__init__(daemon=True)
        self.c = conn
        self.f = conn.makefile("rb")
        self.cwd = "/"
        self.user = None
        self.logged = False
        self.binary = False
        self.pasv = None
        self.port = None
        self.rest = 0
        self.rnfr = None

    def reply(self, text):
        self.c.sendall((text + "\r\n").encode("latin-1"))

    def path(self, arg):
        """the real path of an FTP path (never outside ROOT)"""
        p = arg if arg.startswith("/") else self.cwd.rstrip("/") + "/" + arg
        parts = []
        for s in p.split("/"):
            if s in ("", "."):
                continue
            if s == "..":
                if parts:
                    parts.pop()
            else:
                parts.append(s)
        return os.path.join(ROOT, *parts), "/" + "/".join(parts)

    def data(self):
        if self.pasv:
            s, _ = self.pasv.accept()
            self.pasv.close()
            self.pasv = None
            return s
        if self.port:
            s = socket.create_connection(self.port)
            self.port = None
            return s
        return None

    def send_data(self, payload):
        s = self.data()
        if s is None:
            self.reply("425 Use PORT or PASV first")
            return
        try:
            if SLOW:
                for i in range(0, len(payload), max(1, SLOW // 10)):
                    s.sendall(payload[i:i + max(1, SLOW // 10)])
                    time.sleep(0.1)
            else:
                s.sendall(payload)
        except OSError:
            s.close()
            self.reply("426 Transfer aborted")
            return
        s.close()
        self.reply("226 Transfer complete")

    def listing(self, real, mode):
        names = sorted(os.listdir(real)) if os.path.isdir(real) else [os.path.basename(real)]
        base = real if os.path.isdir(real) else os.path.dirname(real)
        out = []
        if mode == "MLSD":
            out.append("type=cdir;modify=%s; ." % mtime(base))
        for n in names:
            st = os.lstat(os.path.join(base, n))
            if mode == "NLST":
                out.append(n)
            elif mode == "MLSD":
                t = "dir" if stat.S_ISDIR(st.st_mode) else "file"
                out.append("type=%s;size=%d;modify=%s;UNIX.mode=0%o; %s"
                           % (t, st.st_size, mtime(os.path.join(base, n)),
                              st.st_mode & 0o777, n))
            elif "--dos" in OPT:
                tm = time.gmtime(st.st_mtime)
                h = tm.tm_hour % 12 or 12
                d = "<DIR>         " if stat.S_ISDIR(st.st_mode) else "%14d" % st.st_size
                out.append("%02d-%02d-%02d  %02d:%02d%s       %s %s" % (
                    tm.tm_mon, tm.tm_mday, tm.tm_year % 100, h, tm.tm_min,
                    "PM" if tm.tm_hour >= 12 else "AM", d, n))
            else:
                tm = time.gmtime(st.st_mtime)
                if time.time() - st.st_mtime > 180 * 86400:
                    when = "%s %2d  %d" % (MONTHS[tm.tm_mon - 1], tm.tm_mday, tm.tm_year)
                else:
                    when = "%s %2d %02d:%02d" % (MONTHS[tm.tm_mon - 1], tm.tm_mday,
                                                tm.tm_hour, tm.tm_min)
                out.append("%s %3d ftp      ftp %12d %s %s" % (
                    stat.filemode(st.st_mode), st.st_nlink, st.st_size, when, n))
        if mode == "LIST" and "--dos" not in OPT:
            out.insert(0, "total %d" % len(names))
        return ("".join(l + "\r\n" for l in out)).encode("latin-1")

    def run(self):
        with ACTIVE_LOCK:
            busy = "--one" in OPT and ACTIVE[0] > 0
            if not busy:
                ACTIVE[0] += 1
        if busy:
            if LOG:
                LOG.write("(refused: one connection)\n")
            try:
                self.reply("421 One connection at a time")
            except OSError:
                pass
            self.c.close()
            return
        try:
            self.serve()
        finally:
            with ACTIVE_LOCK:
                ACTIVE[0] -= 1

    def serve(self):
        self.reply("220 Vecto test server ready")
        self.c.settimeout(IDLE)
        try:
            while True:
                try:
                    line = self.f.readline()
                except TimeoutError:
                    if LOG:
                        LOG.write("(idle: closed)\n")
                    self.reply("421 Timeout.")
                    break
                if not line:
                    break
                line = line.decode("latin-1").rstrip("\r\n")
                if LOG:
                    LOG.write(("PASS ****" if line.upper().startswith("PASS") else line) + "\n")
                cmd, _, arg = line.partition(" ")
                cmd = cmd.upper()
                if not self.command(cmd, arg):
                    break
        except (OSError, ConnectionError):
            pass
        self.c.close()

    def command(self, cmd, arg):
        feat = "--no-feat" not in OPT
        if cmd == "USER":
            self.user = arg
            self.logged = False
            self.reply("331 Password required for " + arg)
        elif cmd == "PASS":
            if self.user == "anonymous" or (self.user == "test" and arg == "secret"):
                self.logged = True
                self.reply("230-Welcome to the test server.\r\n230 Logged in")
            else:
                self.reply("530 Login incorrect")
        elif cmd == "QUIT":
            self.reply("221 Goodbye")
            return False
        elif cmd == "NOOP":
            self.reply("200 NOOP ok")
        elif cmd == "SYST":
            self.reply("215 UNIX Type: L8")
        elif cmd == "FEAT" and feat:
            self.reply("211-Features:\r\n MDTM\r\n MLST type*;size*;modify*;\r\n"
                       " REST STREAM\r\n SIZE\r\n EPSV\r\n UTF8\r\n211 End")
        elif not self.logged:
            self.reply("530 Please login with USER and PASS")
        elif cmd in ("PWD", "XPWD"):
            self.reply('257 "%s" is the current directory' % self.cwd.replace('"', '""'))
        elif cmd in ("CWD", "CDUP"):
            real, p = self.path(".." if cmd == "CDUP" else arg)
            if os.path.isdir(real):
                self.cwd = p
                self.reply("250 Directory changed to " + p)
            else:
                self.reply("550 " + arg + ": No such directory")
        elif cmd == "TYPE":
            self.binary = arg.upper().startswith("I")
            self.reply("200 Type set to " + arg)
        elif cmd == "PASV":
            if "--no-pasv" in OPT:
                self.reply("500 PASV not understood")
                return True
            self.pasv = socket.socket()
            self.pasv.bind(("127.0.0.1", 0))
            self.pasv.listen(1)
            p = self.pasv.getsockname()[1]
            # an address that is wrong on purpose: Vecto uses the control
            # connection's (as behind a NAT router)
            self.reply("227 Entering Passive Mode (10,9,8,7,%d,%d)" % (p >> 8, p & 255))
        elif cmd == "EPSV":
            self.pasv = socket.socket()
            self.pasv.bind(("127.0.0.1", 0))
            self.pasv.listen(1)
            self.reply("229 Entering Extended Passive Mode (|||%d|)" % self.pasv.getsockname()[1])
        elif cmd == "PORT":
            n = [int(x) for x in arg.split(",")]
            self.port = ("%d.%d.%d.%d" % tuple(n[:4]), n[4] * 256 + n[5])
            self.reply("200 PORT ok")
        elif cmd in ("LIST", "NLST", "MLSD"):
            if cmd == "MLSD" and not feat:
                self.reply("500 MLSD not understood")
                return True
            a = " ".join(w for w in arg.split() if not w.startswith("-"))
            real, _ = self.path(a or ".")
            if not os.path.exists(real):
                self.reply("550 No such file or directory")
                return True
            self.reply("150 Here comes the listing")
            self.send_data(self.listing(real, cmd))
        elif cmd == "RETR":
            real, _ = self.path(arg)
            if not os.path.isfile(real):
                self.reply("550 " + arg + ": No such file")
                self.rest = 0
                return True
            data = open(real, "rb").read()[self.rest:]
            if not self.binary:
                data = data.replace(b"\r\n", b"\n").replace(b"\n", b"\r\n")
            self.rest = 0
            self.reply("150 Opening %s mode data connection for %s (%d bytes)"
                       % ("BINARY" if self.binary else "ASCII", arg, len(data)))
            self.send_data(data)
        elif cmd in ("STOR", "APPE"):
            real, _ = self.path(arg)
            self.reply("150 Ok to send data")
            s = self.data()
            buf = b""
            while True:
                b = s.recv(65536)
                if not b:
                    break
                buf += b
            s.close()
            if not self.binary:
                buf = buf.replace(b"\r\n", b"\n")
            with open(real, "ab" if cmd == "APPE" else "wb") as fh:
                fh.write(buf)
            self.reply("226 Transfer complete")
        elif cmd == "REST":
            self.rest = int(arg)
            self.reply("350 Restarting at %d" % self.rest)
        elif cmd == "SIZE" and feat:
            real, _ = self.path(arg)
            if os.path.isfile(real):
                self.reply("213 %d" % os.path.getsize(real))
            else:
                self.reply("550 Could not get file size")
        elif cmd == "MDTM" and feat:
            real, _ = self.path(arg)
            if os.path.exists(real):
                self.reply("213 " + mtime(real))
            else:
                self.reply("550 No such file")
        elif cmd == "DELE":
            real, _ = self.path(arg)
            try:
                os.remove(real)
                self.reply("250 Deleted")
            except OSError:
                self.reply("550 Delete failed")
        elif cmd in ("MKD", "XMKD"):
            real, p = self.path(arg)
            try:
                os.mkdir(real)
                self.reply('257 "%s" created' % p)
            except OSError:
                self.reply("550 Create directory failed")
        elif cmd in ("RMD", "XRMD"):
            real, _ = self.path(arg)
            try:
                os.rmdir(real)
                self.reply("250 Removed")
            except OSError:
                self.reply("550 Remove directory failed")
        elif cmd == "RNFR":
            self.rnfr, _ = self.path(arg)
            self.reply("350 Ready for RNTO" if os.path.exists(self.rnfr) else "550 No such file")
        elif cmd == "RNTO":
            real, _ = self.path(arg)
            try:
                os.rename(self.rnfr, real)
                self.reply("250 Renamed")
            except (OSError, TypeError):
                self.reply("550 Rename failed")
        elif cmd == "ABOR":
            self.reply("226 Nothing to abort")
        elif cmd == "SITE":
            self.reply("200 SITE " + arg + " ok")
        else:
            self.reply("502 " + cmd + " not implemented")
        return True


def mtime(p):
    return time.strftime("%Y%m%d%H%M%S", time.gmtime(os.stat(p).st_mtime))


def main():
    srv = socket.socket()
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind(("127.0.0.1", PORT))
    srv.listen(8)
    while True:
        c, _ = srv.accept()
        Session(c).start()


if __name__ == "__main__":
    main()
