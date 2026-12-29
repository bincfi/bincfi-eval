# SPDX-License-Identifier: BSD-2-Clause
# cover/sshclang.sh -- OpenSSH 9.6p1's ssh, scp and sftp compiled by clang 18 (lib/build-openssh-clang.sh; built
# without OpenSSL). Bin-CFI's paper (section 5) checked code from the other compiler this way: "we used Clang 2.9
# to compile two programs in the OpenSSH project, ssh and scp. Experiments shows that both LLVM generated ssh and
# scp function correctly when we used them to login to a remote server and copy a large file to/from the server."
# The server is the system's original sshd on a private port; the protected clang-built clients log in, run
# commands (a pty too), copy a 64 MB file to and from it with scp (SFTP protocol, and the legacy scp protocol),
# and use sftp. scp starts the clang-built ssh (its compiled-in path), followed by binCFI.
CW=$CV_ROOT/work/openssh-clang/inst/bin
[ -n "$CV_ROOT" ] || CW=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/work/openssh-clang/inst/bin
CV_PROGS=("$CW/ssh" "$CW/scp" "$CW/sftp" "$CW/ssh-keygen")
CV_PREWARM=(/usr/bin/bash /usr/bin/dash /usr/bin/sha256sum /usr/bin/cat)
CV_TIMEOUT=400
CV_NOCENSUS=1     # LD_DEBUG output kills sshd's sandboxed pre-auth child (RLIMIT_FSIZE 0: SIGXFSZ)

cv_setup() {
  ssh-keygen -q -t ed25519 -N '' -C host -f hk_ed25519; ssh-keygen -q -t ed25519 -N '' -C client -f ck
  head -c 67108864 /dev/urandom > large.bin; sha256sum large.bin | cut -c1-16
}
sshd_o() {
  cat > sshd_config <<EOF
Port $CV_PORT
ListenAddress 127.0.0.1
HostKey $PWD/hk_ed25519
AuthorizedKeysFile $PWD/ak
PidFile none
UsePAM no
StrictModes no
PasswordAuthentication no
KbdInteractiveAuthentication no
Subsystem sftp internal-sftp
LogLevel ERROR
EOF
  cp ck.pub ak; chmod 600 hk_ed25519 ck
  /usr/sbin/sshd -D -e -f "$PWD/sshd_config" 2>> sshd.log & SSHD=$!; cv_wait_port "$CV_PORT"
  SO=(-F /dev/null -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes -o IdentitiesOnly=yes -o LogLevel=ERROR -i "$PWD/ck")
}
S() { "$@"; echo " [rc=$?]"; }

sc_login() {   # log in, run commands, a pty, environment, an exit status, the ciphers OpenSSH has without OpenSSL
  sshd_o
  S x "$CW/ssh" "${SO[@]}" -p "$CV_PORT" 127.0.0.1 'echo logged in as $(id -un); exit 3' | sed "s/as $(id -un)/as USER/"
  S x "$CW/ssh" "${SO[@]}" -p "$CV_PORT" -tt 127.0.0.1 'stty size; tty | sed "s/[0-9]*$/N/"' < /dev/null | tr -d '\r'
  S x "$CW/ssh" "${SO[@]}" -p "$CV_PORT" -c chacha20-poly1305@openssh.com -o KexAlgorithms=curve25519-sha256 127.0.0.1 'seq 1 100000 | sha256sum'
  S x "$CW/ssh" "${SO[@]}" -p "$CV_PORT" -o KexAlgorithms=sntrup761x25519-sha512@openssh.com 127.0.0.1 'echo pq kex'
  S x "$CW/ssh" -Q cipher; S x "$CW/ssh" -Q kex | head -5
  cv_stop $SSHD
}
sc_copy_large() {   # a 64 MB file to the server and back with scp (SFTP protocol, then the legacy protocol: -O)
  sshd_o
  S x "$CW/scp" -q "${SO[@]}" -P "$CV_PORT" large.bin "127.0.0.1:$PWD/up.bin"; cmp large.bin up.bin && echo "up: same"
  S x "$CW/scp" -q "${SO[@]}" -P "$CV_PORT" "127.0.0.1:$PWD/up.bin" down.bin; cmp large.bin down.bin && echo "down: same"
  S x "$CW/scp" -q -O "${SO[@]}" -P "$CV_PORT" large.bin "127.0.0.1:$PWD/up2.bin"; cmp large.bin up2.bin && echo "legacy up: same"
  S x "$CW/scp" -q -O "${SO[@]}" -P "$CV_PORT" "127.0.0.1:$PWD/up2.bin" down2.bin; cmp large.bin down2.bin && echo "legacy down: same"
  rm -f up.bin down.bin up2.bin down2.bin; cv_stop $SSHD
}
sc_sftp() {   # an sftp session: directories, upload, rename, download, removal
  sshd_o; mkdir rem
  printf 'cd %s/rem\nmkdir d\ncd d\nput ../large.bin l.bin\nls -1\nrename l.bin m.bin\nget m.bin back.bin\nrm m.bin\ncd ..\nrmdir d\nls -1\n' "$PWD" > b.batch
  (cd rem && S x "$CW/sftp" -b ../b.batch "${SO[@]}" -P "$CV_PORT" 127.0.0.1 2>&1 | sed "s#$(cd .. && pwd)#WORK#g")
  cmp large.bin rem/back.bin && echo "sftp round trip: same"; rm -f rem/back.bin; cv_stop $SSHD
}
sc_keygen() {   # the clang-built ssh-keygen: keys, fingerprints, a signature verified by the system's ssh-keygen
  S x "$CW/ssh-keygen" -q -t ed25519 -N '' -C k -f k1; S x "$CW/ssh-keygen" -l -f ck.pub | cut -d' ' -f1,3-
  echo "message" > m.txt; S x "$CW/ssh-keygen" -Y sign -f ck -n file m.txt 2>&1 | grep -v '^Signing'
  printf 'bce %s\n' "$(cat ck.pub)" > signers; ssh-keygen -Y verify -f signers -I bce -n file -s m.txt.sig < m.txt; rm -f k1 k1.pub
}
