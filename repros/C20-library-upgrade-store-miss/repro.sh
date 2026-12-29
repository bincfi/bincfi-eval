#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# C20: a library upgrade turns every protected program that uses the library into a store miss.
# The store is keyed by build-id; an upgraded library has a new one, so in deny mode the program is stopped
# (exit 127) until someone re-runs `bincfi prewarm` for it. binCFI's apt hook refreshes only the loader.
# Observed for real on 2026-12-24: unattended apt upgraded glibc 2.39-0ubuntu8.13 -> 8.14 (/var/log/dpkg.log);
# every protected binary then failed: first "loader is stale" (exit 127), and after `install-loader`,
# "denied: not instrumented: /lib/x86_64-linux-gnu/libm.so.6" (exit 127), until a full re-prewarm.
# This repro shows the same mechanism without root, with a private library "upgraded" in place.
source ~/bincfi-eval/repros/common.sh
cd "$T"
cat > lib.c <<'EOC'
#include <stdio.h>
void hello(void) { printf("libdemo %s\n", VERSION); }
EOC
cat > main.c <<'EOC'
void hello(void);
int main(void) { hello(); return 0; }
EOC
gcc -shared -fPIC -DVERSION='"1.0"' -o libdemo.so.1 lib.c -Wl,-soname,libdemo.so.1 -Wl,--build-id
gcc -o app main.c -L. -l:libdemo.so.1 -Wl,-rpath,"$T"
bc_rewrite "$T/app" -o "$T/app.cfi" --prewarm -q 2>&1 | grep -v "not in the store"   # absolute path: a bare name hits C21
hdr "protected app, library 1.0 (prewarmed)";      ./app.cfi; echo "exit status $?"
gcc -shared -fPIC -DVERSION='"1.1"' -o libdemo.so.1.new lib.c -Wl,-soname,libdemo.so.1 -Wl,--build-id && mv libdemo.so.1.new libdemo.so.1
hdr "same app after the library is upgraded to 1.1 (new build-id), nothing else done"; ./app.cfi; echo "exit status $?"
hdr "after the operator re-runs prewarm";           bc_prewarm "$T/app.cfi" -q 2>&1 | grep -v "not in the store"; ./app.cfi; echo "exit status $?"
hdr "this machine now: system ld.so vs loader";   echo "libc6 $(dpkg-query -W -f='${Version}' libc6)"; "$PHP_CFI" -n -r 'echo "protected php starts\n";' 2>&1 | head -2
