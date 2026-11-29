#!/usr/bin/env python3
"""Generated files in the test FTP root (argv[1]), and fixed dates."""
import os
import sys
import time

root = sys.argv[1]


def data(n, k=7):
    return bytes((i * k + 13) % 251 for i in range(n))


open(os.path.join(root, "pub", "big.bin"), "wb").write(data(300000))
open(os.path.join(root, "pub", "aminet", "tool.lha"), "wb").write(data(20000, 11))
open(os.path.join(root, "pub", "aminet", "util", "arc.lha"), "wb").write(data(5000, 3))
open(os.path.join(root, "pub", "aminet", "game.lha"), "wb").write(data(1234, 5))
open(os.path.join(root, "slow.bin"), "wb").write(data(400000, 13))
os.remove(os.path.join(root, "incoming", ".keep"))
os.remove(os.path.join(root, "pub", "empty", ".keep"))
# every file 28.11.2026 22:19 UTC, drawers too
t = time.mktime((2026, 11, 28, 22, 19, 0, 0, 0, 0)) - time.timezone
for d, dirs, files in os.walk(root):
    for f in files + dirs:
        os.utime(os.path.join(d, f), (t, t))
