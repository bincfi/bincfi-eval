# SPDX-License-Identifier: BSD-2-Clause
# cover/grep.sh -- GNU grep 3.11 (PCRE2 with its JIT for -P). Not in binCFI's suite. The DFA/kwset matchers,
# backreferences (the regex backtracker), many patterns (-f, Aho-Corasick), -P with JIT-compiled PCRE2
# (executable memory: deny mode refuses it, grep falls back), multibyte case folding, context, recursion
# with include/exclude, binary files, -z, colors, counts.
CV_PROGS=(/usr/bin/grep)
cv_setup() { seq 1 100000 | awk '{print "line " $1 " " ($1 % 13) " tok" ($1 * 31 % 997) " " ($1 % 5 ? "lower" : "UPPER Ärger")}' > big.txt
             mkdir -p tree/a tree/b/c tree/.git; for d in tree tree/a tree/b/c tree/.git; do seq 1 50 | sed 's/^/entry /' > $d/f.txt; echo "needle here" > $d/n.log; done
             seq 1 2000 | awk '{print "tok" $1 "\\b"}' > pats.txt; printf 'bin\0ary needle\n' > bin.dat; printf 'a\0needle z\0b\0' > z.dat; printf 'ÄRGER ärger straße STRASSE ǅ\n' > u.txt; }
Gr() { x grep "$@"; local rc=$?; [ $rc -le 1 ] || echo "[grep rc=$rc]"; [ $rc = 1 ] && echo "[no match]"; return 0; }

sc_matchers() { Gr -c 'tok99[0-9]' big.txt; Gr -c -E 'tok(1|2)[0-9]{2} (lower|UPPER)' big.txt; Gr -c -F 'tok500 ' big.txt; Gr -c -w -E 'line [0-9]{3}' big.txt
  Gr -n -E '^line (1[0-9]{4}) 0 tok(1[0-9]) ' big.txt | head -5; Gr -c -x 'line 50000 .*' big.txt; Gr -c -v 'lower' big.txt; Gr -m 3 -n -o 'tok[0-9]*7\b' big.txt; Gr -b -o 'line 77777' big.txt
  Gr -c '\(tok\)\([0-9]\)\2\2' big.txt; Gr -c -E '(.)\1(.)\2' big.txt; Gr -c -E 'line ([0-9])([0-9])\2\1 ' big.txt; Gr -c -f pats.txt big.txt; Gr -c -F -f pats.txt big.txt; Gr -c -e tok1 -e tok2 -e UPPER big.txt; }
sc_pcre_jit() { Gr -c -P 'tok(?=9)\d+(?<!7) ' big.txt; Gr -o -P '(?<=line )\d+(?= 12 tok99)' big.txt | head -3; Gr -c -P '^(?:line \d+ ){1}(\d+) tok\1\d*\b' big.txt
  Gr -c -P '\bUPPER\s+\p{Lu}\p{Ll}+' big.txt; Gr -o -P '(\w)\1' u.txt; Gr -c -P -i 'ärger' big.txt; Gr -o -P 'tok(?|(1)\d\d|(2)\d)\b' big.txt | sort | uniq -c | head -3
  Gr -P -z -o 'needle \w' z.dat | od -c; Gr -c -P '(a+)+b' big.txt; Gr -P '(?<n>line) 4242 (?&n)?' big.txt; Gr -P '(' big.txt 2>&1 | head -1; }
sc_context_recursive() { Gr -n -C 2 'line 5000 ' big.txt; Gr -A 1 -B 3 --group-separator=== 'line 7000[01] ' big.txt; Gr -r -n needle tree | sort; Gr -r -l --include='*.txt' 'entry 5' tree | sort
  Gr -r -L --exclude-dir=.git needle tree | sort; Gr -r -c --exclude='*.log' entry tree | sort; Gr -R -h -o 'needle \w*' tree | sort | uniq -c; Gr -H -n 'line 99999 ' big.txt u.txt; Gr -s needle nonexistent; echo "missing file handled"; }
sc_binary_z_color() { Gr needle bin.dat; Gr -a -o 'ary needle' bin.dat; Gr -c -U needle bin.dat; Gr --binary-files=without-match needle bin.dat; Gr -z -c needle z.dat; Gr -z -o 'needle z' z.dat | od -c | head -1
  Gr --color=always -n 'tok12[0-9] ' big.txt | head -3 | od -c | head -3; GREP_COLORS='mt=01;32:ln=33:se=35' Gr --color=always -n 'line 3 ' big.txt | od -c | head -2; Gr --line-buffered -c lower big.txt
  Gr -i -o 'ärger\|strasse\|Straße' u.txt; Gr -i -c 'ǆ' u.txt; LC_ALL=C Gr -i -c 'ärger' u.txt; Gr -o '[[:upper:]]\+' u.txt; Gr -E '{1' big.txt 2>&1 | head -1; Gr -V | head -1; }
