<?php /* SPDX-License-Identifier: BSD-2-Clause */ ?>
<?php
$t = microtime(true);
$a = [];
for ($i = 0; $i < 2000; $i++) { $a["k$i"] = md5((string)$i); }
ksort($a);
$j = json_encode(array_slice($a, 0, 50));
preg_match_all('/([a-f]+)([0-9]+)/', $j, $m);
$s = session_status();
header('Content-Type: application/json');
echo json_encode(['n' => count($a), 'm' => count($m[0]), 'h' => hash('sha256', $j), 'pid' => getmypid(), 'sapi' => PHP_SAPI, 'jit' => ini_get('pcre.jit')]), "\n";
