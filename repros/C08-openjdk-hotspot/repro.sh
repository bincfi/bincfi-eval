#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# C08: OpenJDK 21 HotSpot. The VM generates its interpreter, call stubs and adapters at start-up into
# an executable code cache, even with -Xint. binCFI denies executable memory -> VM init fails.
# warn mode lets the mapping through but returning from generated code into rewritten code faults.
# The JVM was prewarmed into the store (bincfi prewarm .../bin/java: 41 modules incl. libjvm.so).
source ~/bincfi-eval/repros/common.sh
J=$R/usr/lib/jvm/java-21-openjdk-amd64/bin/java
hdr original;                    $J -Xint -version 2>&1 | head -1
hdr "protected (deny), -Xint";   bc_run $J -Xint -version 2>&1 | grep -vE "^\s*$|^#\s*$" | head -4; echo "exit status ${PIPESTATUS[0]}"
hdr "protected (deny), default"; bc_run $J -version 2>&1 | grep -vE "^\s*$" | head -3
hdr "protected (warn), -Xint";   (cd $T; BINCFI_UNINSTRUMENTED=warn bc_run $J -Xint -version 2>&1 | grep -E "binCFI|SIGSEGV|problematic" | head -4)
