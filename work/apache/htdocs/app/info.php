<?php /* SPDX-License-Identifier: BSD-2-Clause */ ?>
<?php echo iconv('UTF-8', 'ISO-8859-1//TRANSLIT', "caf\u{e9}") === "caf\xe9" ? "iconv-ok\n" : "iconv-bad\n";
echo strtoupper("abc"), "\n";
