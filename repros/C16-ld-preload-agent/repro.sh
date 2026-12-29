#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# C16: LD_PRELOAD of a library that is not in the store. Cloud deployments preload allocators
# (jemalloc/tcmalloc), APM/OpenTelemetry/profiling agents, libfaketime, etc. via LD_PRELOAD or
# /etc/ld.so.preload. prewarm follows DT_NEEDED and manifests, not LD_PRELOAD: deny -> exit 127 at
# start-up for every process of the service (and for every child that inherits LD_PRELOAD).
# (jemalloc itself happened to be in my store already: Varnish links it.)
source ~/bincfi-eval/repros/common.sh
# A minimal "agent": wraps getpid() like a tracing shim would hook libc calls (built fresh, so not in any store)
cat > $T/agent.c <<'EOC'
#define _GNU_SOURCE
#include <dlfcn.h>
#include <unistd.h>
static int calls;
pid_t getpid(void) { static pid_t (*real)(void); if (!real) real = (pid_t (*)(void))dlsym(RTLD_NEXT, "getpid"); calls++; return real(); }
__attribute__((constructor)) static void hello(void) { write(2, "[agent loaded]\n", 15); }
EOC
gcc -w -shared -fPIC -O2 -o $T/libagent.so $T/agent.c -ldl
JE=$T/libagent.so
P='import os; print("pid ok", os.getpid() > 0)'
hdr "original + LD_PRELOAD=agent";  LD_PRELOAD=$JE /usr/bin/python3.12 -c "$P"; echo "exit $?"
hdr "protected + LD_PRELOAD=agent"; LD_PRELOAD=$JE bc_run /usr/bin/python3.12 -c "$P"; echo "exit $?"
hdr "protected + LD_PRELOAD, after 'bincfi prewarm --manifest <the preload>' (operator workaround)"
echo $JE > $T/m; mkdir -p $T/s; cp -r $BINCFI_STORE/. $T/s/ 2>/dev/null
BINCFI_STORE=$T/s $B prewarm --loader $LDR --store $T/s --manifest $T/m /usr/bin/python3.12 > /dev/null 2>&1
LD_PRELOAD=$JE BINCFI_STORE=$T/s $B run --loader $LDR --store $T/s /usr/bin/python3.12 -c "$P"; echo "exit $?"
