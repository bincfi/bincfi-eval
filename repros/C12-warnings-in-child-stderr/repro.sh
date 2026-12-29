#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# C12: when a protected process execs a program that has no store copy, binCFI runs it unprotected
# (by design, every mode incl. deny) and writes "binCFI: WARNING: exec not followed, CFI not enforced: ..."
# to the CHILD's fd 2. Anything that captures a child's stderr as data (2>&1, proc_open pipes,
# subprocess stderr=STDOUT, cron mail, CGI) sees an extra line. Only BINCFI_UNINSTRUMENTED=quiet
# silences it, and quiet also gives up deny for libraries.
source ~/bincfi-eval/repros/common.sh
S='$y = trim(shell_exec("date -u -d @0 +%Y 2>&1")); var_dump($y, $y === "1970");'
hdr original;  $R/usr/bin/php8.3 -n -r "$S"
hdr protected; $PHP_CFI -n -r "$S"
hdr "python: subprocess.check_output(..., stderr=STDOUT)"
P='import subprocess; print(repr(subprocess.check_output(["date","-u","-d","@0","+%Y"], stderr=subprocess.STDOUT, text=True)))'
printf "original:  "; /usr/bin/python3.12 -c "$P"
printf "protected: "; bc_run /usr/bin/python3.12 -c "$P"
