#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# lib/ci/bootstrap.sh GROUP... [--versions FILE] -- installs what the coverage scenarios of GROUP (cloud light heavy
# paper repro) need on an Ubuntu 24.04 machine: Ubuntu's packages (only those missing: on the eval machine, where
# everything is in place, it changes nothing), MariaDB's .debs extracted into root/ (its package conflicts with
# MySQL's), pyapp's venv. --versions writes every package it covers with its version and origin.
set -euo pipefail
EV=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
groups=() vfile=
while [ $# -gt 0 ]; do case $1 in --versions) vfile=$2; shift 2;; *) groups+=("$1"); shift;; esac; done
[ ${#groups[@]} -gt 0 ] || { echo "usage: bootstrap.sh GROUP... [--versions FILE]  (cloud light heavy paper repro)" >&2; exit 2; }

# Ubuntu packages per group (the servers, their modules and extensions, and the clients the scenarios call)
P_cloud="valkey-server valkey-tools redis-server redis-tools memcached
  nginx libnginx-mod-stream libnginx-mod-http-image-filter libnginx-mod-http-xslt-filter libnginx-mod-http-brotli-filter libnginx-mod-http-brotli-static
  haproxy apache2 apache2-utils libapache2-mod-php8.3 php8.3-fpm php8.3-cli php8.3-curl php8.3-gd php8.3-imagick php8.3-intl
  php8.3-mbstring php8.3-mysql php8.3-opcache php8.3-readline php8.3-xml php8.3-zip
  postgresql-16 postgresql-contrib mysql-server-8.0 mysql-client-8.0 wordpress wordpress-theme-twentytwentyfour nodejs
  bind9 bind9-utils bind9-dnsutils bind9-host unbound squid varnish gcc imagemagick ghostscript openssh-server openssh-client
  netcat-openbsd socat liburing2 libsasl2-modules ssl-cert python3-venv curl openssl"
P_light="lynx curl wget git openssl openssh-server openssh-client sqlite3 perl python3 bash vim gawk sed grep diffutils ed
  tar gzip bzip2 xz-utils file libc-bin binutils gdb poppler-utils groff-base man-db icu-devtools apt apt-utils gdisk
  make rsync patch xxd bsdextrautils netcat-openbsd"
P_heavy="tshark wireshark-common gcc g++ binutils"
P_paper="xvfb x11-utils xdotool gedit evince okular gimp lyx mplayer wireshark ghostscript imagemagick clang make"
P_repro="gcc g++ clang make python3-venv curl"
GO_VERSION=go1.22.12      # repros C09 (go/, as on the eval machine)
NUMPY_VERSION=2.5.5       # repro C15 (work/py/venv's numpy on the eval machine)
MDB_DEBS="mariadb-server mariadb-server-core mariadb-client mariadb-client-core mariadb-common libmariadb3"

want=()
for g in "${groups[@]}"; do v=P_$g; [ -n "${!v:-}" ] || { echo "bootstrap: unknown group $g" >&2; exit 2; }; want+=(${!v}); done
missing=()
for p in "${want[@]}"; do dpkg-query -W -f '${Status}' "$p" 2> /dev/null | grep -q 'ok installed' || missing+=("$p"); done
if [ ${#missing[@]} -gt 0 ]; then
  echo "== bootstrap: installing ${#missing[@]} packages: ${missing[*]}"
  sudo apt-get update -q > /dev/null
  # Wireshark as on the eval machine: dumpcap 0754 root:wireshark with capabilities, the group made (the question's
  # noninteractive answer is no: no group, and wireshark/live_capture skips)
  echo 'wireshark-common wireshark-common/install-setuid boolean true' | sudo debconf-set-selections
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q -o Dpkg::Options::=--force-confold "${missing[@]}" > /tmp/bce-apt.log 2>&1 \
    || { tail -30 /tmp/bce-apt.log; exit 1; }
  # the scenarios start their own instances: no package's service runs (policy-rc.d kept them from starting in CI)
  for s in nginx apache2 php8.3-fpm postgresql mysql redis-server valkey-server memcached haproxy named bind9 unbound squid varnish varnishncsa ssh; do
    systemctl list-unit-files "$s.service" > /dev/null 2>&1 && sudo systemctl disable --now "$s" > /dev/null 2>&1 || true; done
else echo "== bootstrap: all ${#want[@]} packages present"; fi

for g in "${groups[@]}"; do case $g in
  cloud)
    # MariaDB from its .debs in root/, as cover/mariadb.sh expects (apt cannot install it next to MySQL)
    if [ ! -x "$EV/root/usr/sbin/mariadbd" ]; then
      t=$(mktemp -d); ( cd "$t" && apt-get download -q $MDB_DEBS > /dev/null ) || { echo "bootstrap: apt-get download of MariaDB failed" >&2; exit 1; }
      mkdir -p "$EV/root"; for d in "$t"/*.deb; do dpkg -x "$d" "$EV/root"; done
      echo "== bootstrap: MariaDB extracted into root/: $(ls "$t" | tr '\n' ' ')"; rm -rf "$t"
    fi
    if [ ! -x "$EV/work/pyapp/venv/bin/python" ]; then
      command -v uv > /dev/null || { echo "bootstrap: pyapp needs uv" >&2; exit 1; }
      bash "$EV/cover/srv/mkpyvenv.sh"
    fi;;
  paper)
    [ -x "$EV/work/openssh-clang/inst/bin/ssh" ] || bash "$EV/lib/build-openssh-clang.sh";;
  repro)
    if [ ! -x "$EV/go/bin/go" ]; then
      echo "== bootstrap: $GO_VERSION into go/"
      curl -fsSL "https://go.dev/dl/$GO_VERSION.linux-amd64.tar.gz" | tar -xz -C "$EV"
    fi
    if [ ! -x "$EV/work/py/venv/bin/python" ]; then
      command -v uv > /dev/null || { echo "bootstrap: the repros need uv" >&2; exit 1; }
      echo "== bootstrap: work/py/venv (python3.12, numpy $NUMPY_VERSION)"
      uv venv -q --python /usr/bin/python3.12 "$EV/work/py/venv"
      uv pip install -q --python "$EV/work/py/venv/bin/python" "numpy==$NUMPY_VERSION"
    fi
    [ -x "$EV/work/openssh-clang/inst/bin/ssh" ] || bash "$EV/lib/build-openssh-clang.sh";;
esac; done

if [ -n "$vfile" ]; then
  { echo "# bootstrap ${groups[*]} $(date -Is) on $(. /etc/os-release; echo "$PRETTY_NAME"), glibc $(ldd --version | awk 'NR == 1 {print $NF}')"
    echo "# package version origin"
    for p in "${want[@]}"; do
      printf '%s %s %s\n' "$p" "$(dpkg-query -W -f '${Version}' "$p" 2> /dev/null || echo -)" \
        "$(apt-cache policy "$p" 2> /dev/null | awk '/\*\*\*/ {getline; print $2 "/" $3; exit}')"
    done | sort -u
    for d in $MDB_DEBS; do [ -d "$EV/root" ] && printf '%s (root/) %s\n' "$d" "$(apt-cache policy "$d" 2> /dev/null | awk '/Candidate/ {print $2}')"; done
  } > "$vfile"
  echo "== bootstrap: versions in $vfile"
fi
