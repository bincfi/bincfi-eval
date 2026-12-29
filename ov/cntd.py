#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
"""cntd.py CMD... -- run CMD (e.g. ov/bench.sh cnt BENCH cnt) as a descendant of this process and serve counter
snapshots for it. Why: with kernel.yama.ptrace_scope=1 only an ancestor may read /proc/PID/mem, and cnt.py run
from bench.sh is a sibling of the servers. This process sets PR_SET_CHILD_SUBREAPER, so daemonized servers
(orphans) are re-parented to it and stay its descendants.
Protocol: CMD gets CNTD_FIFO in its environment; it writes "OUTFILE PID PID ..." lines to it; cntd writes the
cnt.py JSON of those pids to OUTFILE and then creates OUTFILE.done."""
import ctypes, json, os, subprocess, sys, tempfile, threading, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cnt  # noqa: E402

PR_SET_CHILD_SUBREAPER = 36
libc = ctypes.CDLL(None, use_errno=True)
if libc.prctl(PR_SET_CHILD_SUBREAPER, 1, 0, 0, 0) != 0:
    sys.exit("cntd: prctl(PR_SET_CHILD_SUBREAPER) failed")
d = tempfile.mkdtemp(prefix="cntd-")
fifo = os.path.join(d, "req")
os.mkfifo(fifo)
child = subprocess.Popen(sys.argv[1:], env=dict(os.environ, CNTD_FIFO=fifo))


def serve():
    while True:
        with open(fifo) as fh:          # blocks until a writer opens it; EOF when that writer closes
            for line in fh:
                f = line.split()
                if not f:
                    continue
                if f[0] == "QUIT":
                    return
                out, pids = f[0], f[1:]
                tmp = out + ".tmp"
                res = {}
                for p in pids:
                    try:
                        res[p] = cnt.read_pid(p)
                    except Exception as e:  # noqa: BLE001 -- never leave the requester waiting
                        print(f"cntd: {p}: {e!r}", file=sys.stderr)
                with open(tmp, "w") as o:
                    json.dump(res, o)
                os.replace(tmp, out)
                open(out + ".done", "w").close()


threading.Thread(target=serve, daemon=True).start()
status = None
while status is None:       # reap the command and every orphan re-parented to us
    try:
        pid, st = os.waitpid(-1, 0)
    except ChildProcessError:
        time.sleep(0.2)
        continue
    if pid == child.pid:
        status = os.waitstatus_to_exitcode(st)
child.returncode = status
try:
    os.unlink(fifo); os.rmdir(d)
except OSError:
    pass
sys.exit(status if status >= 0 else 1)
