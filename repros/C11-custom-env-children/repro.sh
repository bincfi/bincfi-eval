#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# C11: binCFI's whole configuration travels in environment variables (BINCFI_STORE, or HOME/XDG_CACHE_HOME
# to find the default store, and BINCFI_UNINSTRUMENTED). Programs that start children with an
# environment of their own drop them. Two outcomes:
#  (a) the child is a rewritten copy (bincfi rewrite -o ...): no store -> its libraries are originals
#      -> SIGSEGV at the first call into them (documented in usage.md for `env -i`).
#  (b) the child is an ordinary program that the PARENT's store holds, so the parent's execve hook
#      redirects it to the binCFI loader; but the loader reads the CHILD's environment, finds no store,
#      falls back to warn mode, maps the original modules, and the child also dies with SIGSEGV
#      at its first library call (format 6: original code is never executable under the loader).
# Common real-world sources: nginx binary upgrade (C01), PHP proc_open($cmd,..,$env), Python
# subprocess(env=...), sudo/su (env_reset), cron, systemd units, Apache suexec, Go exec.Cmd.Env.
source ~/bincfi-eval/repros/common.sh
PHPC=$PHP_CFI
hdr "(a) rewritten php.cfi started with an empty environment"
env -i LD_LIBRARY_PATH=$LD_LIBRARY_PATH $PHPC -r 'echo "child ok\n";' 2>&1 | tail -1; echo "exit status ${PIPESTATUS[0]} (139 = SIGSEGV)"
hdr "(a') same thing from a protected PHP script: proc_open with an explicit env"
cat > $T/p.php <<'EOP'
<?php
$p = proc_open([PHP_BINARY, '-r', 'echo "child says hi\n";'], [1 => ['pipe','w'], 2 => ['pipe','w']], $pipes, null, ['APP_ENV' => 'prod']);
$out = stream_get_contents($pipes[1]); $err = stream_get_contents($pipes[2]);
echo "child stdout: [", trim($out), "]  exit code: ", proc_close($p), "\n";
EOP
echo "original:  $($R/usr/bin/php8.3 -n $T/p.php)"
echo "protected: $($PHPC -n $T/p.php)"
hdr "(b) protected python starts a child python with env={'PATH':...}"
cat > $T/c.py <<'EOP'
import subprocess, sys, os
st = os.environ['BINCFI_STORE']
probe = "print('child store mappings:', sum(%r in l for l in open('/proc/self/maps')))" % st
print("parent store mappings:", sum(st in l for l in open('/proc/self/maps')))
r = subprocess.run([sys.executable, '-c', probe], env={'PATH': '/usr/bin:/bin'}, capture_output=True, text=True)
print("child exit:", r.returncode, "| stdout:", repr(r.stdout.strip()), "| stderr lines:", len(r.stderr.splitlines()), "| first:", (r.stderr.splitlines() or [''])[0][:90])
r = subprocess.run([sys.executable, '-c', probe], capture_output=True, text=True)
print("same child with inherited env -> exit", r.returncode, "|", r.stdout.strip())
EOP
bc_run /usr/bin/python3.12 $T/c.py

hdr "(c) does a scrubbed environment keep deny mode? (deny refuses PROT_EXEC memory; warn allows it)"
cat > $T/m.py <<'EOP'
import subprocess, sys
probe = ("import mmap\ntry:\n m = mmap.mmap(-1, 4096, prot=mmap.PROT_READ|mmap.PROT_WRITE|mmap.PROT_EXEC); print('RWX mapping ALLOWED')\n"
         "except OSError as e:\n print('RWX mapping refused:', e)")
for label, env in (("inherited env", None), ("env={'PATH':...}", {'PATH': '/usr/bin:/bin'})):
    r = subprocess.run([sys.executable, '-c', probe], env=env, capture_output=True, text=True)
    print(f"  child with {label:18s}: exit {r.returncode}: {r.stdout.strip()} | stderr: {r.stderr.strip()[:110]}")
EOP
bc_run /usr/bin/python3.12 $T/m.py
