#!/usr/bin/env python3
"""pty_ops.py - mini-commander in a pseudo-terminal does file operations, the result
is checked on disk.  In a fresh temporary directory with the file a.txt ("hello"):

  1. Home, Down, F4 (editor), "X", F2 + Enter (save), F10  => a.txt is "Xhello"
  2. F7, "newdir", Enter                             => directory newdir exists
  3. F10                                             => mc exits with status 0

Only the Python standard library is used.

    python3 -I mini-commander/tests/pty_ops.py ./mc-cmini.bin
"""
import fcntl
import os
import pty
import select
import shutil
import signal
import struct
import sys
import tempfile
import termios
import time

binary = os.path.abspath(sys.argv[1])
work = tempfile.mkdtemp(prefix="mc-pty-ops-")
with open(os.path.join(work, "a.txt"), "w") as f:
    f.write("hello\n")

pid, fd = pty.fork()
if pid == 0:
    os.chdir(work)
    os.environ["TERM"] = "xterm"
    os.environ["LANG"] = "C"
    os.environ["PWD"] = work
    os.execv(binary, [binary])
fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 30, 100, 0, 0))
out = b""


def drain(seconds):
    global out
    end = time.time() + seconds
    while time.time() < end:
        r, _, _ = select.select([fd], [], [], 0.1)
        if r:
            try:
                out += os.read(fd, 65536)
            except OSError:
                return


def key(data, seconds=0.5):
    os.write(fd, data)
    drain(seconds)


HOME, DOWN, ENTER = b"\x1bOH", b"\x1bOB", b"\r"   # keypad (application) mode of xterm
F2, F4, F7, F10 = b"\x1bOQ", b"\x1bOS", b"\x1b[18~", b"\x1b[21~"

failures = []
drain(2.0)

# 1. edit a.txt and save it (Home = "..", Down = a.txt)
key(HOME)
key(DOWN)
key(F4, 1.0)
key(b"X")
key(F2)
key(ENTER)
key(F10, 1.0)
with open(os.path.join(work, "a.txt")) as f:
    text = f.read()
if text.rstrip("\n") == "Xhello":
    print("mc: F4 edit + F2 save: OK")
else:
    failures.append("F4 edit + F2 save: a.txt is %r" % text)

# 2. create a directory
key(F7)
key(b"newdir")
key(ENTER, 1.0)
if os.path.isdir(os.path.join(work, "newdir")):
    print("mc: F7 create directory: OK")
else:
    failures.append("F7 create directory: newdir missing (%s)" % sorted(os.listdir(work)))

# 3. exit
key(F10, 2.0)
done, status = os.waitpid(pid, os.WNOHANG)
if done == 0:
    os.kill(pid, signal.SIGKILL)
    os.waitpid(pid, 0)
    failures.append("mc still running after F10")
else:
    rc = os.waitstatus_to_exitcode(status)
    if rc == 0:
        print("mc: F10 exit: OK")
    else:
        failures.append("F10 exit: status %d" % rc)

shutil.rmtree(work, ignore_errors=True)
for msg in failures:
    print("mc: FAILED: " + msg)
sys.exit(1 if failures else 0)
