# SPDX-License-Identifier: BSD-2-Clause
# cover/diffutils.sh -- GNU diff/cmp/diff3/sdiff 3.10 and GNU patch 2.7. Not in binCFI's suite. Output formats
# (unified, context, side by side, ed, RCS, ifdef), directory recursion, ignore options, the minimal and
# large-file heuristics, diff3 merges (which run diff as a followed child), patch with fuzz, reverse,
# rejects, backups, merge markers, ed scripts (patch runs ed), and git-style renames.
CV_PROGS=(/usr/bin/diff /usr/bin/cmp /usr/bin/diff3 /usr/bin/sdiff /usr/bin/patch)
CV_PREWARM=(/usr/bin/ed /usr/bin/dash)
cv_setup() {
  seq 1 3000 > a.txt; seq 1 3000 | awk 'NR % 97 == 0 {print "changed " $1; next} NR % 400 == 0 {next} {print} NR % 333 == 0 {print "inserted"}' > b.txt
  seq 1 3000 | awk 'NR % 97 == 0 {print "other " $1; next} {print} NR == 1500 {print "mine"}' > c.txt
  mkdir -p d1/sub d2/sub d2/new; echo same > d1/s; echo same > d2/s; echo x > d1/sub/f; echo y > d2/sub/f; echo only1 > d1/o1; echo n > d2/new/n; printf 'A  b\tc\nTrailing  \n\nCase\n' > w1; printf 'a b c\ntrailing\nCASE\n' > w2
  head -c 50000 /dev/urandom > r1.bin; cp r1.bin r2.bin; printf '\x00\x01' | dd of=r2.bin bs=1 seek=1000 conv=notrunc 2>/dev/null
}
D() { x "$@"; echo "[rc=$?]"; }
sc_formats() { D diff a.txt b.txt | md5sum; D diff -u a.txt b.txt | tail -n +3 | head -30; D diff -c3 a.txt b.txt | tail -n +3 | md5sum; D diff -y -W 60 --suppress-common-lines a.txt b.txt | head -10
  D diff -e a.txt b.txt | head -12; D diff -n a.txt b.txt | head -6; D diff -D BCE a.txt b.txt | grep -c BCE; D diff --normal -q a.txt b.txt; D diff --unchanged-line-format='' --old-line-format='-%dn %L' --new-line-format='+%dn %L' a.txt b.txt | head -6
  D diff -u --label old --label new --show-function-line='^1' a.txt b.txt | head -8; D diff --color=always -u a.txt b.txt | head -6 | od -c | head -3; D diff -d a.txt b.txt | md5sum; D diff --speed-large-files a.txt b.txt | md5sum; D diff -U0 --horizon-lines=5 a.txt b.txt | wc -l; }
sc_dirs_ignore() { D diff -r d1 d2; D diff -ruN d1 d2 | grep -v '^[-+][-+][-+]'; D diff -rq d1 d2; D diff -r --exclude=sub d1 d2; D diff -r -x 'o*' d1 d2; D diff --from-file=d1/s d2/s d1/s
  D diff -w w1 w2; D diff -b w1 w2; D diff -i -w -B --ignore-trailing-space w1 w2; D diff -E -Z w1 w2; D diff -I '^[Cc]' w1 w2; D diff --strip-trailing-cr -i w1 w2; D diff -T -t w1 w2; }
sc_cmp_diff3_sdiff() { D cmp r1.bin r2.bin; D cmp -l r1.bin r2.bin; D cmp -b -n 2000 r1.bin r2.bin; D cmp -s a.txt a.txt; D cmp -i 100:100 r1.bin r2.bin; D cmp --bytes=10 a.txt b.txt; D diff r1.bin r2.bin; D diff -a r1.bin r2.bin | wc -c
  D diff3 b.txt a.txt c.txt | md5sum; D diff3 -m b.txt a.txt c.txt | grep -c -E '^(<<<<<<<|=======|>>>>>>>)'; D diff3 -e b.txt a.txt c.txt | head -8; D diff3 -A -m --label mine --label base --label theirs b.txt a.txt c.txt | grep -A3 '<<<<<<<' | head -8
  D diff3 -x b.txt a.txt c.txt | wc -l; printf 'l\nr\nq\n' > sd.keys; D sdiff -o merged.txt -w 40 w1 w2 < sd.keys > /dev/null; cat merged.txt; D sdiff -s -w 50 a.txt b.txt | head -5; }
sc_patch() { diff -u a.txt b.txt > ab.diff; diff -c a.txt b.txt > ab.cdiff; diff -e a.txt b.txt > ab.ed
  cp a.txt p1.txt; D patch p1.txt ab.diff; cmp p1.txt b.txt && echo unified-ok; D patch -R p1.txt ab.diff; cmp p1.txt a.txt && echo reverse-ok; cp a.txt p2.txt; D patch -b -z .orig p2.txt ab.cdiff; ls p2.txt*
  cp a.txt p3.txt; D patch -e p3.txt ab.ed 2>&1; cmp p3.txt b.txt && echo ed-ok; cp c.txt p4.txt; D patch --dry-run p4.txt ab.diff | tail -3; D patch -F3 p4.txt ab.diff | tail -3; ls p4.txt*; head -20 p4.txt.rej 2>/dev/null
  cp c.txt p5.txt; D patch --merge p5.txt ab.diff | tail -2; grep -c '<<<<<<<' p5.txt; mkdir -p tree/x; seq 1 10 > tree/x/f.txt; printf 'diff --git a/x/f.txt b/x/g.txt\nsimilarity index 90%%\nrename from x/f.txt\nrename to x/g.txt\n--- a/x/f.txt\n+++ b/x/g.txt\n@@ -1,3 +1,3 @@\n 1\n-2\n+two\n 3\n' > git.diff
  cd tree && D patch -p1 < ../git.diff; ls x; head -3 x/g.txt; cd ..; diff -ruN d1 d2 > dirs.diff; cp -r d1 dp; cd dp && D patch -p1 < ../dirs.diff; cd ..; diff -r dp d2 && echo dirs-ok; D patch --version | head -1; }
