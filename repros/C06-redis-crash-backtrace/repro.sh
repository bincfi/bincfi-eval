#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# C06: Redis' diagnostics (watchdog / crash report) call backtrace() from inside a signal handler.
# Under binCFI the unwinder stops at the signal frame: the interrupted PC is an address in the
# translated segment (.bincfi.text), which has no .eh_frame entry, so the frames of the code that
# was running (debugCommand, call(), processCommand, ...) are missing from the log.
source ~/bincfi-eval/repros/common.sh
run() {  # $1=label $2=redis-server $3=port
  local d=$T/$1; mkdir -p $d
  $2 --port $3 --dir $d --logfile $d/log --daemonize yes --save "" --crash-memcheck-enabled no --enable-debug-command yes
  sleep 0.5; local C="$R/usr/bin/redis-cli -p $3"
  $C config set watchdog-period 200 > /dev/null
  $C debug sleep 1 > /dev/null
  sleep 0.3
  echo "-- watchdog report (stack frames printed):"
  sed -n '/WATCHDOG TIMER EXPIRED/,/^.*--------$/p' $d/log | grep -vE 'WATCHDOG|EIP:|^\s*$' | sed -E 's/^[0-9]+:[A-Z] [^#]*# ?//' | head -14
  echo "-- contains debugCommand: $(grep -c debugCommand $d/log)"
  $C shutdown nosave 2>/dev/null
}
hdr original;  run orig $R/usr/bin/redis-server 29379
hdr protected; run cfi  $REDIS_CFI 29380

# Post-mortem view: gdb backtrace at a crash (DEBUG SEGFAULT -> SIGSEGV inside debugCommand)
gdbbt() {  # $1=label $2=redis-server $3=port
  hdr "$1: gdb 'bt' at SIGSEGV raised by DEBUG SEGFAULT"
  ( sleep 1.5; $R/usr/bin/redis-cli -p $3 debug segfault > /dev/null 2>&1 ) &
  gdb -q -batch -iex "set debuginfod enabled off" -ex "handle SIGPIPE nostop" -ex run -ex "bt 8" \
      --args $2 --port $3 --save "" --enable-debug-command yes --dir $T 2>&1 | grep -E "^#[0-9]" | head -8
  wait
}
gdbbt original  $R/usr/bin/redis-server 29381
gdbbt protected $REDIS_CFI 29382

# Why tools cannot name translated frames: where unwind info and symbols live in the rewritten file
hdr "symbolization of translated code (section names, symbols covering the executable segment)"
readelf -SW $REDIS_CFI | grep -E "\.eh_frame|\.bincfi\.text|\.debug_frame" | awk '{print "  section", $2, $3}'
X=$(readelf -SW $REDIS_CFI | awk '$2==".bincfi.text"{print $4}')
echo "  FUNC symbols inside .bincfi.text: $(readelf -sW $REDIS_CFI | awk -v x=$((16#$X)) '$4=="FUNC" && strtonum("0x"$2)>=x' | wc -l) (of $(readelf -sW $REDIS_CFI | awk '$4=="FUNC"' | wc -l) FUNC symbols)"
echo "  gdb 'info symbol' at .bincfi.text+0x1000: $(gdb -q -batch -iex 'set debuginfod enabled off' -ex "info symbol $((16#$X + 0x1000))" $REDIS_CFI 2>&1 | tail -1)"

# In-process sampling profilers and crash handlers: a SIGPROF handler records the interrupted PC from the
# ucontext and names it with dladdr() (gperftools CPU profiler, pprof-style profilers, crash reporters).
hdr "in-process PC sampling + dladdr (src/pcsample.c)"
gcc -O1 -rdynamic -o $T/pcsample $(dirname $(readlink -f $0))/src/pcsample.c
bc_rewrite $T/pcsample -o $T/pcsample.cfi > $T/rw.log 2>&1 || tail -3 $T/rw.log
echo "original : $($T/pcsample)"
echo "protected: $($T/pcsample.cfi 2>&1)"
