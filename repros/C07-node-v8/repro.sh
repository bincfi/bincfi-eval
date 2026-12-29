#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# C07: Node.js 18 (V8). Two independent failures:
#  (a) default: V8 needs executable memory for its JIT and regexp compiler -> denied -> V8 aborts
#      with a misleading "Fatal javascript OOM in MemoryChunk allocation failed during deserialization".
#  (b) --jitless (no runtime code generation at all): false CFI violation at start-up. V8 enters
#      JS through embedded builtins (JSEntry etc.) located in libnode's .text; their addresses are
#      computed at run time as embedded_blob_code_start + offset-from-table, so no pointer to them
#      exists for binCFI's target discovery; the first indirect call to JSEntry is rejected.
# Node's JS library lives in /usr/share/nodejs (absolute path); ns.sh overlays my extracted copy there
# inside a private user+mount namespace (read-only, nothing installed).
source ~/bincfi-eval/repros/common.sh
NS=$W/node/ns.sh
hdr original;                $NS $R/usr/bin/node -e 'console.log("node", process.version, 6*7)'
hdr "protected (default JIT)"; $NS $NODE_CFI -e 'console.log(6*7)' 2>&1 | grep -E "binCFI|Fatal"; echo "exit status ${PIPESTATUS[0]}"
hdr "original --jitless";    $NS $R/usr/bin/node --jitless -e 'console.log(6*7)'
hdr "protected --jitless";   $NS $NODE_CFI --jitless -e 'console.log(6*7)' 2>&1 | head -4; echo "exit status ${PIPESTATUS[0]}"
