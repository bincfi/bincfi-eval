#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# C05: PHP opcache JIT (opcache.jit_buffer_size > 0, the documented way to turn the PHP 8 JIT on).
# opcache maps the JIT buffer, then mprotect(PROT_EXEC) is denied by binCFI (EACCES, 5 attempts).
# opcache does not disable the JIT on that failure; the VM later jumps into the buffer,
# binCFI's ijmp check finds no valid target there -> CFI violation -> SIGABRT.
source ~/bincfi-eval/repros/common.sh
O="-n -d extension_dir=$R/usr/lib/php/20230831 -d zend_extension=opcache -d opcache.enable_cli=1 -d opcache.jit_buffer_size=32M -d opcache.jit=tracing -d opcache.file_update_protection=0"
# opcache only compiles scripts that come from files (not -r code), so the script is a file;
# file_update_protection=0 lets it cache a file written less than 2 s ago (this one)
printf '<?php\nfunction f($n){ $s=0; for($i=0;$i<$n;$i++) $s+=$i*2; return $s; }\necho f(100000), "\\n";\n' > $T/t.php
hdr original;  $R/usr/bin/php8.3 $O $T/t.php; echo "rc=$?"
hdr protected; $PHP_CFI $O $T/t.php; echo "rc=$? (134 = SIGABRT)"
hdr "protected, opcache without JIT (jit_buffer_size=0, PHP 8.3 default)"; $PHP_CFI ${O/jit_buffer_size=32M/jit_buffer_size=0} $T/t.php; echo "rc=$?"
