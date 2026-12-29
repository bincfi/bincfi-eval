#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# lib/build-openssh-clang.sh -- builds OpenSSH's clients with clang for cover/sshclang.sh: Bin-CFI's paper (section 5)
# compiled ssh and scp with Clang 2.9 and used them "to login to a remote server and copy a large file to/from the
# server". Here: OpenSSH 9.6p1 (the release Ubuntu 24.04 ships, built by gcc, in cover/ssh.sh), upstream source,
# clang 18 at -O2, PIE. Without OpenSSL (its headers are not installed): OpenSSH's own crypto (ed25519,
# curve25519, chacha20-poly1305, aes-ctr/gcm are not available then; the scenario uses what is).
# Usage: bash lib/build-openssh-clang.sh   (into work/openssh-clang/inst; network for the source, once)
set -e
EV=$(cd "$(dirname "$0")/.." && pwd); W=$EV/work/openssh-clang; V=openssh-9.6p1
mkdir -p "$W/dl" "$W/inst"
if [ ! -f "$W/dl/$V.tar.gz" ]; then
  curl -fsSL -o "$W/dl/$V.tar.gz.part" "https://cdn.openbsd.org/pub/OpenBSD/OpenSSH/portable/$V.tar.gz"
  mv "$W/dl/$V.tar.gz.part" "$W/dl/$V.tar.gz"
fi
sha256sum "$W/dl/$V.tar.gz"
rm -rf "$W/src"; mkdir -p "$W/src"; tar -xzf "$W/dl/$V.tar.gz" -C "$W/src"
cd "$W/src/$V"
CC=clang CFLAGS="-O2 -g -fPIE" LDFLAGS="-pie" ./configure -q --prefix="$W/inst" --sysconfdir="$W/inst/etc" \
  --without-openssl --without-zlib --with-privsep-path="$W/inst/empty" --without-pam --without-selinux > "$W/configure.log"
make -s -j"$(nproc)" ssh scp sftp ssh-keygen ssh-keyscan > "$W/make.log" 2>&1
mkdir -p "$W/inst/bin"; cp ssh scp sftp ssh-keygen ssh-keyscan "$W/inst/bin/"
for p in "$W"/inst/bin/*; do printf '%s: %s\n' "${p##*/}" "$(readelf -p .comment "$p" 2>/dev/null | grep -o 'clang version [0-9.]*' | head -1)"; done
"$W/inst/bin/ssh" -V
