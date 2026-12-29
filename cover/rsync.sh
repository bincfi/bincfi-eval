# SPDX-License-Identifier: BSD-2-Clause
# cover/rsync.sh -- rsync 3.2.7 (zlib, zstd, lz4, xxhash, popt; fork-based sender/receiver). Not in binCFI's
# suite. Local transfers (archive mode, deletes, checksums, compression algorithms, filters, backups, hard
# links, link-dest, inplace, partial, itemized changes, dry runs, files-from), the protocol over a remote shell
# (the program as both ends, followed), a protected daemon with an original client and the reverse.
CV_PROGS=(/usr/bin/rsync)
CV_PREWARM=(/usr/bin/dash /usr/bin/bash)
cv_setup() { mkdir -p src/a/b src/c src/.hid; seq 1 50000 > src/big.txt; for i in $(seq 1 40); do echo "file $i" > src/a/b/f$i.txt; done; head -c 200000 /usr/bin/bash > src/c/bin.part; ln -s ../big.txt src/c/link; ln src/big.txt src/c/hard; echo h > src/.hid/x
  chmod 640 src/a/b/f1.txt; touch -h -d @1767225600 $(find src); printf '#!/bin/sh\n# fake remote shell: drop the host, run the command locally\nshift\nexec sh -c "$*"\n' > fakersh; chmod +x fakersh; printf '+ */\n+ *.txt\n- *\n' > filt.txt; printf 'big.txt\na/b/f2.txt\n' > list.txt; }
Rs() { x rsync "$@" 2>&1 | grep -v -E '^(sent|total size|$)' ; echo "[rc=${PIPESTATUS[0]}]"; }
sc_local_archive() { Rs -a -i src/ d1/ | sort | md5sum; diff -r src d1 && echo same; Rs -a -i src/ d1/; echo changed >> src/a/b/f3.txt; touch -d @1767300000 src/a/b/f3.txt; rm src/a/b/f4.txt; Rs -a -i --delete src/ d1/ | sort
  Rs -a -c -i src/ d1/; Rs -a -H -i src/ dh/ | grep -c hard; stat -c %h dh/c/hard; Rs -a -n -i --delete src/ /nonexistent-dir-xyz/ | head -3; Rs -r --list-only src/a/b | wc -l
  echo new > new.txt; Rs -a -i --backup --suffix=.bak --checksum new.txt d1/big.txt 2>&1 | head -2; rm -f new.txt; ls d1/*.bak 2>/dev/null; Rs -a -i --link-dest="$PWD/d1" src/ d2/ | sort | head -5; stat -c %h d2/big.txt; }
sc_compress_filters() { local z; for z in zlib zlibx zstd lz4 none; do Rs -a -z --compress-choice=$z --stats src/big.txt "z_$z.txt" | grep -E 'Number of regular|Literal data'; cmp "z_$z.txt" src/big.txt && echo "$z ok"; done
  Rs -a -i --filter='merge filt.txt' src/ df/ | sort; Rs -a -i --exclude='*.part' --exclude='.hid' --include='a/***' src/ de/ | sort | head -8; Rs -a -i --files-from=list.txt src/ dl/ | sort; Rs -a -i --max-size=100 --min-size=5 src/ dm/ | wc -l
  Rs -a --inplace --partial -i src/big.txt ip.txt; Rs -a --append-verify src/big.txt ip.txt; Rs -a -i --chmod=D755,F600 src/a/ dc/ | head -3; stat -c '%a %n' dc/b/f1.txt; Rs -a -i --checksum-choice=xxh128 src/c/ dx/ | sort; Rs --version | head -1 | cut -d' ' -f1-3; }
sc_remote_shell() { Rs -a -i -e ./fakersh src/ localhost:"$PWD/r1/" | sort | md5sum; diff -r src r1 && echo rsh-same; Rs -a -z -i -e ./fakersh localhost:"$PWD/src/a/" r2/ | sort | head -5; Rs -a -i --delete -e ./fakersh src/c/ localhost:"$PWD/r1/a/" | sort; }
_daemon_conf() { printf 'use chroot = no\npid file = %s/rd.pid\nport = %s\naddress = 127.0.0.1\n[mod]\n  path = %s/src\n  read only = no\n  comment = bce module\n[up]\n  path = %s/up\n  read only = no\n' "$PWD" "$CV_PORT" "$PWD" "$PWD" > rsyncd.conf; mkdir -p up; }
sc_daemon() { _daemon_conf; xb rsync --daemon --no-detach --config="$PWD/rsyncd.conf"; local d=$!; cv_wait_port "$CV_PORT"
  rsync "rsync://127.0.0.1:$CV_PORT/"; rsync -a -i "rsync://127.0.0.1:$CV_PORT/mod/a/" dd1/ | sort | md5sum; rsync -a -i src/c/ "rsync://127.0.0.1:$CV_PORT/up/" | sort; ls up; cv_stop $d; rm -f rd.pid
  rsync --daemon --no-detach --config="$PWD/rsyncd.conf" & d=$!; cv_wait_port "$CV_PORT"; Rs "rsync://127.0.0.1:$CV_PORT/"; Rs -a -i -z "rsync://127.0.0.1:$CV_PORT/mod/" dd2/ | sort | md5sum; diff -r src dd2 && echo daemon-same
  Rs -a -i src/a/b/ "rsync://127.0.0.1:$CV_PORT/up/b/" | sort | head -3; Rs "rsync://127.0.0.1:$CV_PORT/nomodule/" 2>&1 | head -2; cv_stop $d; rm -f rd.pid; }
