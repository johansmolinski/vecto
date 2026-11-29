#!/bin/sh
# Headless tests: run each test/unit/*.vt through build/vxtest under
# vamos and compare with the matching .expected file.  vamos also
# reports memory that was not freed ("orphan"), which counts as a failure.
set -u
cd "$(dirname "$0")/.."
VELOX=${VELOX:-../velox}
fail=0
for t in test/unit/*.vt; do
	name=$(basename "$t" .vt)
	out=build/$name.out
	err=build/$name.err
	"$VELOX/tools/venv/bin/vamos" -C 68000 -m 2048 build/vxtest "$t" >"$out" 2>"$err"
	rc=$?
	if [ $rc -ne 0 ]; then
		echo "FAIL $name: vamos exit code $rc"; cat "$err"; fail=1
	elif ! diff -u "test/unit/$name.expected" "$out"; then
		echo "FAIL $name"; fail=1
	elif grep -q orphan "$err"; then
		echo "FAIL $name: memory leak"; grep orphan "$err"; fail=1
	else
		echo "PASS $name"
	fi
done
exit $fail
