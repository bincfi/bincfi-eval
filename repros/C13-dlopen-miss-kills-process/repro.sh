#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# C13: in deny mode a dlopen() of any module that is not in the store does not fail the dlopen (which
# callers are written to handle: NULL + dlerror()); the loader calls exit_group(127). The application
# gets no chance to fall back, log, or clean up; for a forking server one worker vanishes (or, for
# PostgreSQL, the whole cluster restarts, C02). Prewarm only knows modules it can predict
# (DT_NEEDED closure, NSS, libgcc_s, named manifests).
source ~/bincfi-eval/repros/common.sh
printf 'int plugin_version(void){return 7;}\n' > $T/plugin.c; gcc -shared -fPIC -O2 -o $T/libplugin.so $T/plugin.c
cat > $T/t.py <<EOP
import ctypes, sys
try:
    lib = ctypes.CDLL("$T/libplugin.so")
    print("plugin loaded, version", lib.plugin_version())
except OSError as e:
    print("plugin unavailable, continuing without it:", e)
print("program continues")
EOP
hdr original;  /usr/bin/python3.12 $T/t.py; echo "exit status $?"
hdr protected; bc_run /usr/bin/python3.12 $T/t.py; echo "exit status $?"
hdr "protected, a plugin that does not exist at all (normal dlopen failure is still reported normally)"
sed -i "s#$T/libplugin.so#$T/missing.so#" $T/t.py; bc_run /usr/bin/python3.12 $T/t.py; echo "exit status $?"
hdr "same in PHP: iconv() to a charset whose glibc gconv module is not in the store"
# (the main run hit this with IBM850/ISO-8859-x; here a fresh store without the gconv manifest)
mkdir -p $T/store; echo $R/usr/lib/php/20230831/iconv.so > $T/m.txt
BINCFI_STORE=$T/store $B prewarm --loader $LDR --store $T/store --manifest $T/m.txt $PHP_CFI > /dev/null 2>&1
BINCFI_STORE=$T/store $PHP_CFI -n -d extension_dir=$R/usr/lib/php/20230831 -d extension=iconv \
  -r 'var_dump(@iconv("UTF-8", "IBM850", "abc")); echo "after iconv\n";'; echo "exit status $?"
