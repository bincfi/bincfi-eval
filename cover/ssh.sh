# SPDX-License-Identifier: BSD-2-Clause
# cover/ssh.sh -- OpenSSH 9.6: sshd (not in binCFI's suite), ssh, scp, sftp, ssh-agent, ssh-add, ssh-keyscan,
# ssh-keygen. binCFI's tests/apps has ssh config resolution and algorithm lists, ssh-keygen fingerprints, a public
# key and an SSHSIG signature. These run real sessions: a protected sshd (re-executed per connection, the user's
# shell followed) against original clients, and protected clients against an original sshd; ciphers, MACs, key
# exchanges, compression, ptys, port forwarding (local, remote, SOCKS), sftp and scp, ProxyCommand,
# multiplexing, the agent, keyscan, certificates, KRLs, key format conversions.
CV_PROGS=(/usr/sbin/sshd /usr/bin/ssh /usr/bin/scp /usr/bin/sftp /usr/bin/ssh-keygen /usr/bin/ssh-agent /usr/bin/ssh-add /usr/bin/ssh-keyscan)
CV_PREWARM=(/usr/bin/bash /usr/bin/dash /usr/lib/openssh/sftp-server /usr/bin/nc.openbsd /usr/bin/cat /usr/bin/sha256sum /usr/bin/ls)
CV_NEEDS=(http)
CV_TIMEOUT=400
CV_NOCENSUS=1     # LD_DEBUG output kills sshd's sandboxed pre-auth child (RLIMIT_FSIZE 0: SIGXFSZ)

cv_setup() {
  local t; for t in ed25519 ecdsa rsa; do ssh-keygen -q -t $t -N '' -C "host-$t" -f hk_$t; done
  ssh-keygen -q -t ed25519 -N '' -C client -f ck; ssh-keygen -q -t ecdsa -b 384 -N '' -C client2 -f ck2; ssh-keygen -q -t rsa -b 3072 -N '' -C ca -f ca
  ssh-keygen -q -s ca -I bce-user -n alice,bob -V 20260101:20360101 -z 42 -O no-x11-forwarding ck.pub
  ssh-keygen -q -k -f krl.bin -s ca.pub -z 7 <(printf 'serial: 42\n') 2>/dev/null || ssh-keygen -q -k -f krl.bin -z 7 ck2.pub
  printf 'alice@example.invalid %s\n' "$(cat ck.pub)" > allowed_signers; seq 1 20000 > payload.txt; head -c 2000000 /dev/urandom > payload.bin
  printf 'cd @WORK@/rem\nmkdir up\ncd up\nput ../payload.txt\nput ../payload.bin p.bin\nls -1\nrename p.bin q.bin\nget q.bin back.bin\nrm payload.txt\nls -1\ncd ..\nrmdir nonexistent\n' > sftp.batch
}
_conf() {   # writes sshd_config for the current directory (paths are the work dir's)
  cat > sshd_config <<EOF
Port $CV_PORT
ListenAddress 127.0.0.1
HostKey $PWD/hk_ed25519
HostKey $PWD/hk_ecdsa
HostKey $PWD/hk_rsa
AuthorizedKeysFile $PWD/ak
TrustedUserCAKeys $PWD/ca.pub
PidFile none
UsePAM no
StrictModes no
PasswordAuthentication no
KbdInteractiveAuthentication no
Subsystem sftp internal-sftp
AcceptEnv BCE_*
AllowTcpForwarding yes
LogLevel ERROR
Compression yes
Match User nobody
  ForceCommand /bin/false
EOF
  cat ck.pub ck2.pub > ak; chmod 600 hk_* ck ck2 ca
  SSHO=(-F /dev/null -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes -o IdentitiesOnly=yes -o LogLevel=ERROR -i "$PWD/ck" -p "$CV_PORT")
}
_batch() { sed "s#@WORK@#$PWD#" sftp.batch > b.batch; }
sshd_x() { _conf; _batch; xb /usr/sbin/sshd -D -e -f "$PWD/sshd_config"; SSHD=$!; cv_wait_port "$CV_PORT"; }
sshd_o() { _conf; _batch; /usr/sbin/sshd -D -e -f "$PWD/sshd_config" 2>> sshd.log & SSHD=$!; cv_wait_port "$CV_PORT"; }
S() { "$@"; echo " [rc=$?]"; }

sc_sshd_exec() {   # protected sshd, original client
  sshd_x; S ssh "${SSHO[@]}" 127.0.0.1 'echo out; echo err >&2; exit 7'; echo hello stdin | S ssh "${SSHO[@]}" 127.0.0.1 'cat; echo "env=$BCE_X"'
  BCE_X=sent S ssh "${SSHO[@]}" -o SendEnv=BCE_X 127.0.0.1 'echo "env=$BCE_X"'; S ssh "${SSHO[@]}" -tt 127.0.0.1 'tty >/dev/null && echo has-tty; stty size' < /dev/null | tr -d '\r'
  local c; for c in chacha20-poly1305@openssh.com aes128-gcm@openssh.com aes256-ctr aes192-cbc; do S ssh "${SSHO[@]}" -c $c 127.0.0.1 "sha256sum < /dev/stdin" < payload.bin; done
  local k; for k in curve25519-sha256 ecdh-sha2-nistp384 diffie-hellman-group14-sha256 diffie-hellman-group-exchange-sha256 sntrup761x25519-sha512@openssh.com; do
    S ssh "${SSHO[@]}" -o KexAlgorithms=$k 127.0.0.1 "echo kex $k"; done
  local m; for m in hmac-sha2-256-etm@openssh.com umac-128-etm@openssh.com hmac-sha1; do S ssh "${SSHO[@]}" -c aes128-ctr -m $m 127.0.0.1 "echo mac $m"; done
  local h; for h in ssh-ed25519 ecdsa-sha2-nistp256 rsa-sha2-512; do S ssh "${SSHO[@]}" -o HostKeyAlgorithms=$h 127.0.0.1 "echo hostkey $h"; done
  S ssh "${SSHO[@]}" -C 127.0.0.1 'cat payload.txt 2>/dev/null | wc -l; seq 1 100000 | sha256sum'; S ssh "${SSHO[@]}" -i "$PWD/ck2" 127.0.0.1 'echo ecdsa key'
  S ssh "${SSHO[@]}" -o CertificateFile="$PWD/ck-cert.pub" -l "$(id -un)" 127.0.0.1 'echo cert login' ; S ssh "${SSHO[@]}" -l nobody 127.0.0.1 true; cv_stop $SSHD; }
sc_sshd_sftp_scp() {
  sshd_x; mkdir rem && cd rem && S sftp -b ../b.batch -F /dev/null -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o IdentitiesOnly=yes -o LogLevel=ERROR -i ../ck -P "$CV_PORT" 127.0.0.1 2>&1 | sed "s#$(cd .. && pwd)#WORK#g"
  cd ..; S scp -q -F /dev/null -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o IdentitiesOnly=yes -i ck -P "$CV_PORT" payload.bin "127.0.0.1:$PWD/s1.bin"; cmp s1.bin payload.bin && echo scp-sftp ok
  S scp -O -q -F /dev/null -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o IdentitiesOnly=yes -i ck -P "$CV_PORT" "127.0.0.1:$PWD/payload.txt" s2.txt; cmp s2.txt payload.txt && echo scp-legacy ok
  S scp -r -q -F /dev/null -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o IdentitiesOnly=yes -i ck -P "$CV_PORT" rem "127.0.0.1:$PWD/rem2"; ls -R rem2; cv_stop $SSHD; }
sc_sshd_forwarding() {
  sshd_x; ssh "${SSHO[@]}" -N -L "$CV_PORT2:127.0.0.1:$CV_HTTP_PORT" 127.0.0.1 & local f=$!; cv_wait_port "$CV_PORT2"
  curl -s "http://127.0.0.1:$CV_PORT2/page2.html"; curl -s "http://127.0.0.1:$CV_PORT2/big" | sha256sum; cv_stop $f
  ssh "${SSHO[@]}" -N -D "$CV_PORT2" 127.0.0.1 & f=$!; cv_wait_port "$CV_PORT2"; curl -s --socks5-hostname "127.0.0.1:$CV_PORT2" "$CV_HTTP/json"; echo; cv_stop $f
  S ssh "${SSHO[@]}" -R "0:127.0.0.1:$CV_HTTP_PORT" -o ExitOnForwardFailure=yes 127.0.0.1 'echo remote-forward-ok' 2>&1 | grep -v 'Allocated port'; cv_stop $SSHD; }
sc_client_protected() {   # original sshd, protected clients
  sshd_o; S x ssh "${SSHO[@]}" 127.0.0.1 'echo from protected ssh; exit 4'; S x ssh "${SSHO[@]}" -C -c aes256-gcm@openssh.com 127.0.0.1 'seq 1 50000 | sha256sum'
  S x ssh "${SSHO[@]}" -tt 127.0.0.1 'stty size' < /dev/null | tr -d '\r'; S x ssh "${SSHO[@]}" -o ProxyCommand="nc 127.0.0.1 %p" 127.0.0.1 'echo via proxycommand'
  S x ssh "${SSHO[@]}" -o ControlMaster=yes -o ControlPath="$PWD/cm.sock" -o ControlPersist=no -N -f 127.0.0.1; sleep 0.3
  S x ssh "${SSHO[@]}" -o ControlPath="$PWD/cm.sock" 127.0.0.1 'echo multiplexed'; S x ssh "${SSHO[@]}" -o ControlPath="$PWD/cm.sock" -O check 127.0.0.1 2>&1 | sed 's/pid=[0-9]*/pid=N/'
  S x ssh "${SSHO[@]}" -o ControlPath="$PWD/cm.sock" -O exit 127.0.0.1 2>&1 | sed 's/pid=[0-9]*/pid=N/'
  S x scp -q -F /dev/null -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o IdentitiesOnly=yes -i ck -P "$CV_PORT" payload.bin "127.0.0.1:$PWD/c1.bin"; cmp c1.bin payload.bin && echo pscp ok
  mkdir rem && cd rem && S x sftp -b ../b.batch -F /dev/null -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o IdentitiesOnly=yes -o LogLevel=ERROR -i ../ck -P "$CV_PORT" 127.0.0.1 2>&1 | sed "s#$(cd .. && pwd)#WORK#g"
  cd ..; S x ssh -o UserKnownHostsFile="$PWD/kh" -o HashKnownHosts=no "${SSHO[@]}" 127.0.0.1 true; cut -d' ' -f1,2 kh; cv_stop $SSHD; }
sc_agent() {
  x ssh-agent -D -a "$PWD/ag.sock" > /dev/null 2>&1 & local ag=$!; cv_wait_file ag.sock 50; sleep 0.2; export SSH_AUTH_SOCK=$PWD/ag.sock
  S ssh-add -q ck ck2; S ssh-add -l | cut -d' ' -f1,3-; S ssh-add -L | cut -d' ' -f1,3; S ssh-add -d ck2.pub; S ssh-add -l | wc -l
  sshd_o; S ssh -F /dev/null -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes -o LogLevel=ERROR -p "$CV_PORT" 127.0.0.1 'echo agent auth'; cv_stop $SSHD
  S ssh-add -D; cv_stop $ag; rm -f ag.sock
  ssh-agent -D -a "$PWD/ag2.sock" > /dev/null 2>&1 & ag=$!; cv_wait_file ag2.sock 50; sleep 0.2; export SSH_AUTH_SOCK=$PWD/ag2.sock
  S x ssh-add -q ck; S x ssh-add -l | cut -d' ' -f1,3-; S x ssh-add -L | cut -d' ' -f1,3; S x ssh-add -T ck.pub; S x ssh-add -x < /dev/null; S x ssh-add -D; cv_stop $ag; unset SSH_AUTH_SOCK; }
sc_keyscan() { sshd_x; S ssh-keyscan -p "$CV_PORT" -t ed25519,ecdsa,rsa 127.0.0.1 2>/dev/null | sort; cv_stop $SSHD
               sshd_o; S x ssh-keyscan -p "$CV_PORT" -t ed25519,ecdsa,rsa 127.0.0.1 2>/dev/null | sort; S x ssh-keyscan -p "$CV_PORT" -D 127.0.0.1 2>/dev/null | sort; cv_stop $SSHD; }
sc_sshd_config_test() { _conf; S x sshd -t -f "$PWD/sshd_config"; S x sshd -T -f "$PWD/sshd_config" | sort | md5sum
                        S x sshd -T -C user=nobody,host=h.test,addr=10.1.2.3 -f "$PWD/sshd_config" | grep -E '^(forcecommand|port|compression|acceptenv)'; S x sshd -t -f /nonexistent; }
sc_keygen_ops() {
  local f; for f in hk_ed25519 hk_ecdsa hk_rsa ck ca; do S x ssh-keygen -l -f $f.pub; S x ssh-keygen -l -E md5 -f $f.pub; S x ssh-keygen -B -f $f.pub; done
  S x ssh-keygen -y -f ck2 | cut -d' ' -f1,2 | md5sum; S x ssh-keygen -e -f ck.pub; S x ssh-keygen -e -m PKCS8 -f ca.pub | md5sum; S x ssh-keygen -e -m PEM -f ca.pub | md5sum
  x ssh-keygen -e -f ca.pub > rfc.pub; x ssh-keygen -i -f rfc.pub | cut -d' ' -f1,2 | cmp - <(cut -d' ' -f1,2 ca.pub) && echo import ok; S x ssh-keygen -r host.test -f hk_ed25519.pub
  S x ssh-keygen -L -f ck-cert.pub; S x ssh-keygen -Q -f krl.bin ck.pub ck2.pub; cp ck "$TMPDIR/pk"; S x ssh-keygen -q -p -N newpass -f "$TMPDIR/pk"; x ssh-keygen -y -P newpass -f "$TMPDIR/pk" | cut -d' ' -f1,2 | cmp - <(cut -d' ' -f1,2 ck.pub) && echo passphrase changed ok && echo repass ok
  printf '[127.0.0.1]:22 %s\nh.test %s\n' "$(cut -d' ' -f1,2 hk_ed25519.pub)" "$(cut -d' ' -f1,2 hk_rsa.pub)" > kh; S x ssh-keygen -F h.test -f kh | cut -c1-40; S x ssh-keygen -R h.test -f kh; cat kh | cut -c1-40
  S x ssh-keygen -H -f kh > hh.out 2>&1; head -1 hh.out; wc -l < kh; rm -f hh.out; rm -f kh kh.old rfc.pub; }
sc_keygen_sign_certs() {
  S x ssh-keygen -Y sign -f ck -n file payload.txt; S x ssh-keygen -Y verify -f allowed_signers -I alice@example.invalid -n file -s payload.txt.sig < payload.txt
  S x ssh-keygen -Y check-novalidate -n file -s payload.txt.sig < payload.txt; S x ssh-keygen -Y find-principals -f allowed_signers -s payload.txt.sig
  echo tampered >> payload.txt; S x ssh-keygen -Y verify -f allowed_signers -I alice@example.invalid -n file -s payload.txt.sig < payload.txt; rm -f payload.txt.sig
  cp ck2.pub "$TMPDIR/u.pub"; S x ssh-keygen -q -s ca -I id2 -n p1 -V 20260101:20270101 -z 99 -O force-command=/bin/true "$TMPDIR/u.pub"; S x ssh-keygen -L -f "$TMPDIR/u-cert.pub"
  S x ssh-keygen -q -k -f "$TMPDIR/k.krl" -z 3 ck2.pub; S x ssh-keygen -Q -f "$TMPDIR/k.krl" ck2.pub ck.pub
  local t; for t in ed25519 ecdsa rsa; do S x ssh-keygen -q -t $t -N '' -C gen -f "$TMPDIR/g_$t"; x ssh-keygen -l -f "$TMPDIR/g_$t.pub" | awk '{print $1, $3, $4}'; done; }
