# SPDX-License-Identifier: BSD-2-Clause
# cover/archive.sh -- GNU tar 1.35 with gzip, bzip2, xz (liblzma, threads) as followed children; and the three
# compressors on their own. Not in binCFI's suite. Formats (gnu, posix/pax, ustar, v7), sparse files,
# transforms, excludes, --use-compress-program, multi-threaded xz, filter chains (delta, x86 BCJ), integrity
# tests, zcat/zgrep/zdiff/xzgrep (scripts running followed programs), bzip2recover.
CV_IGNORE=(lab.tar)   # a volume label header carries the time of the run (whatever --mtime says)
CV_PROGS=(/usr/bin/tar /usr/bin/gzip /usr/bin/bzip2 /usr/bin/xz)
CV_PREWARM=(/usr/bin/dash /usr/bin/bash /usr/bin/grep /usr/bin/diff /usr/bin/cmp /usr/bin/bzip2recover /usr/bin/sed /usr/bin/cat /usr/bin/expr /usr/bin/mktemp /usr/bin/rm)
cv_setup() { mkdir -p src/a/b src/c "src/sp ace"; seq 1 50000 > src/nums.txt; head -c 300000 /usr/bin/bash > src/a/bash.part; for i in $(seq 1 30); do echo "file $i $(seq 1 $i)" > src/a/b/f$i.txt; done
  ln -s ../nums.txt src/c/link; ln src/nums.txt src/c/hard; echo x > "src/sp ace/é ü.txt"; truncate -s 5M src/sparse.img; printf 'data' | dd of=src/sparse.img bs=1 seek=3000000 conv=notrunc 2>/dev/null
  chmod 750 src/a; chmod 600 src/a/b/f3.txt; find src -exec touch -d @1767225600 -h {} + ; }
TOB=(--sort=name --mtime=@1767225600 --owner=0 --group=0 --numeric-owner)          # reproducible archives, any format
PAX=--pax-option=exthdr.name=%d/PaxHeaders/%f,delete=atime,delete=ctime       # POSIX format only (implies it)
TO=("${TOB[@]}" "$PAX")
T() { x tar "$@"; local rc=$?; [ $rc = 0 ] || echo "[tar rc=$rc]"; }
sc_tar_formats() { local f; for f in gnu posix ustar oldgnu; do T -c --format=$f "${TOB[@]}" $([ $f = posix ] && echo "$PAX") -f t.$f src 2>&1; sha256sum < t.$f | cut -c1-16; T -tvf t.$f | awk '{print $1, $3, $6, $7, $8}' | sort | md5sum; done
  T --format=v7 -cf v7.tar "${TOB[@]}" src/nums.txt src/a/b/f1.txt 2>&1; T -tf v7.tar; mkdir out && T -xpf t.posix -C out; diff -r src out/src && echo extract-same; stat -c '%a %n' out/src/a out/src/a/b/f3.txt
  T --compare -f t.gnu 2>&1 | head -3; T --delete -f t.gnu src/a/b/f5.txt; T -tf t.gnu | grep -c f5; T -rf t.gnu "${TOB[@]}" src/nums.txt; T -tf t.gnu | grep -c nums.txt; rm -f t.*; }
sc_tar_compressors() { local z; for z in -z -j -J --lzip --zstd --lzma; do T -c $z "${TO[@]}" -f t$z src 2>&1 | head -1; [ -f t$z ] && { T -t $z -f t$z | wc -l; } ; done
  T -c -I 'xz -T2 -6' "${TO[@]}" -f tt.txz src; xz -dc tt.txz | sha256sum | cut -c1-16; T -c --use-compress-program='gzip -9n' "${TO[@]}" -f u.tgz src; T -xOzf u.tgz src/nums.txt | md5sum
  T -caf auto.tar.bz2 "${TO[@]}" src; file -b auto.tar.bz2 | cut -d, -f1; T -xf auto.tar.bz2 --to-stdout src/a/b/f2.txt; T -tzf t-J 2>&1 | head -2; rm -f t-* tt.txz u.tgz auto.tar.bz2; }
sc_tar_features() { T -c -S --format=gnu "${TOB[@]}" -f sp.tar src/sparse.img;   # (POSIX sparse names a header after the pid) ls -l sp.tar | awk '{print $5}'; mkdir sx && T -xSf sp.tar -C sx; du -k sx/src/sparse.img | cut -f1 | awk '{print ($1 < 100) ? "sparse kept" : "not sparse"}'
  T -c "${TO[@]}" --transform='s,^src/a,ALPHA,;s,\.txt$,.TXT,' --exclude='f1*' --exclude-vcs -f tr.tar src; T -tf tr.tar | head -8; T -c "${TO[@]}" --files-from=<(printf 'src/nums.txt\nsrc/c\n') -f ff.tar; T -tf ff.tar
  T -c "${TO[@]}" --hard-dereference -h -f deref.tar src/c; T -tvf deref.tar | awk '{print $1, $3}'; T -c "${TO[@]}" -f - src/a/b | T -t -f - | wc -l; T -c "${TO[@]}" --checkpoint=1000 --checkpoint-action=echo='cp %u' -f cp.tar src 2>&1 | head -3
  T -c "${TO[@]}" --xattrs --acls --selinux -f xa.tar src/nums.txt 2>&1 | head -1; T -tvf xa.tar | awk '{print $1, $6}'; T --test-label -f tr.tar; T -c -V MYLABEL "${TO[@]}" -f lab.tar src/c; T --test-label -f lab.tar; T --version | head -1; }
sc_gzip() { G() { x gzip "$@"; local rc=$?; [ $rc = 0 ] || echo "[gzip rc=$rc]"; }
  local l; for l in 1 6 9; do G -$l -n -c src/nums.txt | sha256sum | cut -c1-16; done; G -n --rsyncable -c src/a/bash.part | sha256sum | cut -c1-16; cp src/nums.txt n.txt; G -n -k n.txt; G -l n.txt.gz; G -t n.txt.gz && echo ok
  G -dc n.txt.gz | cmp - n.txt && echo roundtrip; head -c 1000 n.txt.gz > trunc.gz; G -t trunc.gz 2>&1; G -dc trunc.gz 2>&1 | tail -c 20 | od -c | tail -2; x zcat n.txt.gz | tail -1; x zgrep -c '^12' n.txt.gz; x zdiff n.txt.gz n.txt; echo "zdiff rc=$?"
  G -r -n -k src/a/b; ls src/a/b | head -3; G -d -r src/a/b; G -n -c < /dev/null | od -c | head -2; G -v -n -c src/nums.txt 2>&1 > /dev/null | sed 's/ *[0-9.]*%.*//'; }
sc_bzip2() { Bz() { x bzip2 "$@"; local rc=$?; [ $rc = 0 ] || echo "[bzip2 rc=$rc]"; }
  local l; for l in 1 5 9; do Bz -$l -c src/nums.txt | sha256sum | cut -c1-16; done; Bz -c src/a/bash.part > b.bz2; Bz -t b.bz2 && echo ok; Bz -dc b.bz2 | cmp - src/a/bash.part && echo roundtrip
  Bz -s -c src/nums.txt | Bz -d | md5sum; head -c 20000 b.bz2 > tr.bz2; Bz -t tr.bz2 2>&1 | tail -2; Bz -dc tr.bz2 2>&1 > /dev/null | tail -1; x bzip2recover b.bz2 2>&1 | grep -v '^bzip2recover' | head -3; ls rec* | head -3
  x bzcat b.bz2 | wc -c; Bz -vv -c src/a/b/f2.txt 2>&1 > /dev/null | sed 's/ *[0-9.]*:[0-9]*.*//' | head -3; }
sc_xz() { X() { x xz "$@"; local rc=$?; [ $rc = 0 ] || echo "[xz rc=$rc]"; }
  local l; for l in 0 3 6 9e; do X -$l -c src/nums.txt | sha256sum | cut -c1-16; done; X -T4 -6 --block-size=200000 -c src/nums.txt > mt.xz; X -l mt.xz | tail -2 | tr -s ' '; X -dc -T4 mt.xz | cmp - src/nums.txt && echo mt-ok
  X --format=lzma -c src/nums.txt | X --format=lzma -dc | md5sum; X --format=raw --delta=dist=4 --lzma2=preset=6 -c src/nums.txt | X --format=raw --delta=dist=4 --lzma2=preset=6 -dc | md5sum
  X --x86 --lzma2=preset=9,lc=4,pb=0 -c src/a/bash.part | sha256sum | cut -c1-16; X --x86 --lzma2 -c src/a/bash.part | X -dc | cmp - src/a/bash.part && echo bcj-ok; X --check=sha256 -c src/a/b/f9.txt | X -lvv - 2>&1 | grep -c -i check
  X -c src/nums.txt > n.xz; head -c 5000 n.xz > t.xz; X -t t.xz 2>&1; x xzgrep -c '^4999' n.xz; x xzcat n.xz | wc -l; X --robot -l n.xz | head -3 | cut -f1-4; X --info-memory | grep -c .; X -vv -c src/a/b/f1.txt 2>&1 > /dev/null | grep -c -i filter; }
