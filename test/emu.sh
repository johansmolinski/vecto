#!/bin/sh
# Run Vecto in FS-UAE (A1200, Kickstart 3.1, Workbench 3.1), with
# build/ mounted as VECTO: and FS-UAE's bsdsocket.library emulation
# using the host network.  The Workbench is Velox's (VELOX, default
# ../velox: its test/emu.sh unpacks it), copied once.
#
#   test/emu.sh                    boot Workbench interactively
#   test/emu.sh --auto [TEST...]   run test/amiga/TEST.script for each TEST
#                                  (default: all but "(manual)" ones) in
#                                  one boot, then test/amiga/TEST.check
#
# FTP servers (test/ftpserver.py) serve build/ftproot (a fresh copy of
# test/ftproot, plus generated files) for the duration:
#   2121  a modern server (FEAT, MLSD, SIZE, MDTM, REST, EPSV)
#   2122  an old one: DOS-style LIST, no FEAT, PASV refused
#   2123  a slow one (20 KB/s), for progress and stopping
#   2124  one that allows one connection at a time (transfers then go
#         on the window's connection)
#   2125  one that closes connections idle for 3 s (421), as servers
#         do after a while: Vecto connects again
# MODEL=A600 runs the tests on a 68000 (Vecto is 68000 code), with the
# A600's Kickstart 3.1 (AMIGA_DIR/a600.rom).
set -eu

ROOT=$(cd "$(dirname "$0")/.." && pwd)
VELOX=$(cd "${VELOX:-$ROOT/../velox}" && pwd)
AMIGA_DIR=${AMIGA_DIR:-$HOME/amiga}
MODEL=${MODEL:-A1200/020}
case "$MODEL" in
	A600)	ROM=$AMIGA_DIR/a600.rom ;;
	*)	ROM=$AMIGA_DIR/a1200.rom ;;
esac
SYS=$ROOT/build/Workbench3.1
B=$ROOT/build
AUTO=0
if [ "${1:-}" = "--auto" ]; then
	AUTO=1
	shift
fi
TESTS=${*:-$(cd "$ROOT/test/amiga" && for f in *.script; do
	head -1 "$f" | grep -q '(manual)' || basename "$f" .script; done)}
set -- $TESTS
TIMEOUT=${TIMEOUT:-$(( $# * 60 > 300 ? $# * 60 : 300 ))}

make -s -C "$ROOT"
make -s -C "$VELOX" >/dev/null 2>&1 || true

if [ ! -d "$SYS" ]; then
	if [ ! -d "$VELOX/tools/amiga/Workbench3.1" ]; then
		echo "run $VELOX/test/emu.sh once first (it unpacks Workbench 3.1)"; exit 2
	fi
	cp -r "$VELOX/tools/amiga/Workbench3.1" "$SYS"
	for f in "$SYS"/S/Startup-[Ss]equence; do
		sed -i 's/VELOX:autotest/VECTO:autotest/g' "$f"
	done
fi

# wbrun (Velox's): starts a program as Workbench does
cp "$VELOX/build/wbrun" "$B/wbrun"

# the FTP root: a fresh copy, generated files, fixed dates
rm -rf "$B/ftproot"
cp -r "$ROOT/test/ftproot" "$B/ftproot"
python3 "$ROOT/test/mkroot.py" "$B/ftproot"

rm -rf "$B/r" "$B/t" "$B/autotest" "$B/alldone" "$B/screenshot.png" "$B"/ftp21*.log
if [ $AUTO = 1 ]; then
	mkdir -p "$B/r" "$B/t"
	{
		echo "FailAt 21"
		echo "Wait 2"
		for t in $TESTS; do
			cp "$ROOT/test/amiga/$t.script" "$B/t/$t"
			[ -x "$ROOT/test/amiga/$t.prep" ] && "$ROOT/test/amiga/$t.prep" "$B/t"
			echo "Execute VECTO:t/$t"
		done
		echo 'Echo >VECTO:alldone ""'
	} >"$B/autotest"
fi

mkdir -p "$B/fs-uae"
cat >"$B/vecto.fs-uae" <<EOT
[fs-uae]
base_dir = $B/fs-uae
amiga_model = $MODEL
kickstart_file = $ROM
fast_memory = 8192
hard_drive_0 = $SYS
hard_drive_0_label = Workbench3.1
hard_drive_1 = $B
hard_drive_1_label = VECTO
bsdsocket_library = 1
joystick_port_0 = mouse
joystick_port_1 = none
uae_cpu_speed = max
accuracy = -1
automatic_input_grab = 0
floppy_drive_volume = 0
volume = 0
window_width = 960
window_height = 600
EOT

python3 "$ROOT/test/ftpserver.py" 2121 "$B/ftproot" --log "$B/ftp2121.log" 2>"$B/ftp2121.err" &
SRV=$!
python3 "$ROOT/test/ftpserver.py" 2122 "$B/ftproot" --dos --no-feat --no-pasv --log "$B/ftp2122.log" 2>"$B/ftp2122.err" &
SRV="$SRV $!"
python3 "$ROOT/test/ftpserver.py" 2123 "$B/ftproot" --slow 20000 --log "$B/ftp2123.log" 2>"$B/ftp2123.err" &
SRV="$SRV $!"
python3 "$ROOT/test/ftpserver.py" 2124 "$B/ftproot" --one --log "$B/ftp2124.log" 2>"$B/ftp2124.err" &
SRV="$SRV $!"
python3 "$ROOT/test/ftpserver.py" 2125 "$B/ftproot" --idle 3 --log "$B/ftp2125.log" 2>"$B/ftp2125.err" &
SRV="$SRV $!"
XVFB=""
if [ $AUTO = 1 ]; then
	Xvfb :92 -screen 0 1280x1024x24 -nolisten tcp >"$B/xvfb.log" 2>&1 &
	XVFB=$!
	export DISPLAY=:92
	sleep 1
fi
fs-uae "$B/vecto.fs-uae" >"$B/fs-uae.log" 2>&1 &
EMU=$!
trap 'kill $EMU $SRV $XVFB 2>/dev/null || true' EXIT INT TERM

if [ $AUTO = 0 ]; then
	wait $EMU
	exit 0
fi

t=0
started=""
DRIVERS=""
while [ $t -lt "$TIMEOUT" ] && [ ! -e "$B/alldone" ]; do
	for n in $TESTS; do
		if [ -e "$B/r/$n.start" ] && [ -x "$ROOT/test/amiga/$n.host" ]; then
			case " $started " in *" $n "*) ;; *)
				started="$started $n"
				"$VELOX/tools/venv/bin/python" "$ROOT/test/amiga/$n.host" "$B/r" \
					>"$B/r/$n.host.log" 2>&1 &
				DRIVERS="$DRIVERS $!"
			esac
		fi
	done
	if [ -e "$B/shot.req" ] && [ ! -e "$B/screenshot.png" ]; then
		win=$(xwininfo -root -tree | grep -i 'fs-uae' | grep -v 'has no name' | head -1 | awk '{print $1}')
		[ -n "$win" ] && import -window "$win" "$B/screenshot.png" || true
	fi
	sleep 1
	t=$((t + 1))
done
if [ ! -e "$B/alldone" ]; then
	echo "TIMEOUT after ${TIMEOUT}s (screen: $B/timeout.png)"
	win=$(xwininfo -root -tree | grep -i 'fs-uae' | grep -v 'has no name' | head -1 | awk '{print $1}')
	[ -n "$win" ] && import -window "$win" "$B/timeout.png"
fi
for p in $DRIVERS; do
	n=0
	while kill -0 "$p" 2>/dev/null && [ $n -lt 30 ]; do sleep 1; n=$((n + 1)); done
	kill "$p" 2>/dev/null || true
done

fail=0
for t in $TESTS; do
	r="$B/r/$t.txt"
	if ! grep -q '^done' "$r" 2>/dev/null; then
		echo "FAIL $t: did not finish"
		[ -e "$r" ] && sed 's/^/  | /' "$r"
		fail=1
	elif "$ROOT/test/amiga/$t.check" "$r" >"$B/r/$t.check.log" 2>&1; then
		echo "PASS $t"
		sed 's/^/  /' "$B/r/$t.check.log"
	else
		echo "FAIL $t"
		sed 's/^/  /' "$B/r/$t.check.log"
		fail=1
	fi
done
[ -e "$B/screenshot.png" ] && echo "screenshot: $B/screenshot.png"
exit $fail
