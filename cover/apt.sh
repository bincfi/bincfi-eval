# SPDX-License-Identifier: BSD-2-Clause
# cover/apt.sh -- APT 2.7 (libapt-pkg, C++) and dpkg tools. binCFI's tests/apps has apt-cache policy/show/depends/
# stats and an apt-config dump. Here: searches (regex), reverse dependencies, recursive depends, dotty/xvcg
# graphs, cache dumps, a private cache build (gencaches), simulated installs/removals/upgrades (the solver),
# apt-mark queries, apt-sortpkgs, apt-ftparchive over local .debs (packages, contents, release), dpkg-deb
# (info, contents, extract, build), dpkg-query formats, dpkg version comparisons.
CV_PROGS=(/usr/bin/apt-cache /usr/bin/apt-config /usr/bin/apt-get /usr/bin/apt-mark /usr/bin/apt-sortpkgs /usr/bin/apt-ftparchive /usr/bin/dpkg-deb /usr/bin/dpkg-query /usr/bin/dpkg)
CV_PREWARM=(/usr/bin/tar /usr/bin/xz /usr/bin/gzip /usr/bin/dash /usr/bin/bash /usr/bin/diff /usr/bin/sort /usr/bin/gpgv /usr/lib/apt/apt-helper
            /usr/lib/apt/methods/{cdrom,copy,file,ftp,gpgv,http,mirror,rred,rsh,store})   # apt's methods: programs it executes
CV_TIMEOUT=500
cv_setup() { mkdir -p debs; local d; for d in acl_2.3.2 libpcre2-dev apache2-utils; do cp "$CV_ROOT"/debs/${d}*.deb debs/ 2>/dev/null; done; ls debs | head -4 > /dev/null
  mkdir -p pkg/DEBIAN pkg/usr/share/bce; printf 'Package: bce-test\nVersion: 1.2-3\nArchitecture: all\nMaintainer: bce <bce@example.invalid>\nDescription: test package\n long description\nDepends: libc6 (>= 2.17)\n' > pkg/DEBIAN/control
  seq 1 1000 > pkg/usr/share/bce/data.txt; printf 'Dir::Cache "%s/cache";\nDir::State::status "/var/lib/dpkg/status";\nDebug::NoLocking "1";\n' "@WORK@" > apt.conf.in; }
A() { x "$@"; local rc=$?; [ $rc = 0 ] || echo "[${1##*/} rc=$rc]"; }
OPT=(-o Debug::NoLocking=1 -o APT::Cache-Limit=0 -o Dir::Cache=/nonexistent-cache)
sc_cache_queries() { A apt-cache "${OPT[@]}" search --names-only '^lib(z|ssl)[0-9]' | sort | head -10; A apt-cache "${OPT[@]}" search -f 'compression librar' | wc -l
  A apt-cache "${OPT[@]}" depends --recurse --no-recommends --no-suggests --no-conflicts --no-breaks --no-replaces --no-enhances coreutils | sort -u | head -30; A apt-cache "${OPT[@]}" rdepends --installed libpcre2-8-0 | sort | head -10
  A apt-cache "${OPT[@]}" showpkg zlib1g | grep -c .; A apt-cache "${OPT[@]}" show bash | grep -E '^(Package|Priority|Section|Essential|Pre-Depends|Multi-Arch):' | sort -u; A apt-cache "${OPT[@]}" madison bash | awk '{print $1}'
  A apt-cache "${OPT[@]}" pkgnames libz | sort | head -5; A apt-cache "${OPT[@]}" policy bash coreutils | grep -E '^\S|Installed' ; A apt-cache "${OPT[@]}" dotty dash | grep -c -- '->'; A apt-cache "${OPT[@]}" xvcg dash | grep -c edge
  A apt-cache "${OPT[@]}" unmet | wc -l; A apt-cache "${OPT[@]}" show nonexistent-package-xyz 2>&1 | head -2; A apt-cache "${OPT[@]}" stats | sed 's/[0-9]\+/N/g' | head -5; A apt-cache "${OPT[@]}" dump | grep -c '^Package:'; }
sc_gencaches_config() { sed "s#@WORK@#$PWD#" apt.conf.in > apt.conf; mkdir -p cache; export APT_CONFIG=$PWD/apt.conf; A apt-cache gencaches; ls cache | sort; A apt-cache stats | grep -E 'Total package names' | sed 's/[0-9]\+/N/'
  A apt-config dump | grep -E '^(Dir::Cache|Debug::NoLocking|APT::Architecture) '; A apt-config shell CACHE Dir::Cache; A apt-config -o Foo::Bar=baz dump Foo; A apt-config dump --format '%f=%v%n' APT::Architectures; unset APT_CONFIG; rm -rf cache; }
sc_simulate_solver() { A apt-get "${OPT[@]}" -s -q install curl wget lynx | grep -E '^(Inst|Conf|[0-9]+ upgraded)' | sort | head -10; A apt-get "${OPT[@]}" -s -q remove --purge vim-common | grep -E '^(Remv|Purg|[0-9]+ upgraded)' | head -10
  A apt-get "${OPT[@]}" -s -q -o APT::Get::Show-Upgraded=1 upgrade | grep -c -E '^Inst' ; A apt-get "${OPT[@]}" -s -q dist-upgrade | grep -E '^[0-9]+ upgraded' ; A apt-get "${OPT[@]}" -s -q install nonexistent-xyz 2>&1 | tail -1
  A apt-get "${OPT[@]}" -s -q --no-install-recommends build-dep 2>&1 | tail -1; A apt-get "${OPT[@]}" -s -q autoremove | grep -c -E '^Remv'; A apt-get "${OPT[@]}" check 2>&1 | tail -1; A apt-get --version | head -1 | cut -d' ' -f1
  A apt-mark showmanual | sort | head -5; A apt-mark showauto | wc -l | awk '{print ($1 > 0)}'; A apt-mark showhold | wc -l; A dpkg-query -W -f='${Package} ${Status}\n' bash coreutils dash zlib1g | sort; A dpkg-query -L dash | head -5; A dpkg-query -S /usr/bin/sed; }
sc_ftparchive_debs() { A dpkg-deb --build --root-owner-group -Zxz pkg bce-test.deb 2>&1 | sed "s#$PWD#WORK#"; A dpkg-deb -I bce-test.deb | grep -v -E 'size|bytes'; A dpkg-deb -c bce-test.deb | awk '{print $1, $2, $6}'; A dpkg-deb -f bce-test.deb Package Version
  A dpkg-deb -x bce-test.deb ext; md5sum ext/usr/share/bce/data.txt; A dpkg-deb --fsys-tarfile bce-test.deb | tar tf - | head -4; A dpkg-deb -b -Zzstd pkg z.deb > /dev/null 2>&1; A dpkg-deb -I z.deb | grep -c Package; A dpkg-deb -Zgzip -z9 -b pkg g.deb > /dev/null; A dpkg-deb --ctrl-tarfile g.deb | tar tf -
  cp bce-test.deb debs/; A apt-ftparchive packages debs | grep -E '^(Package|Version|Architecture|Filename|Size|MD5sum|SHA256):' | sort; A apt-ftparchive contents debs | sort | head -5; A apt-ftparchive release debs | grep -v -E '^Date:' | head -8
  A apt-sortpkgs <(apt-ftparchive packages debs 2>/dev/null) | grep '^Package:'; for v in "1.0 lt 1.0-1" "1:0.9 gt 2.0" "1.0~rc1 lt 1.0" "2.0a ge 2.0" "1.0+b1 eq 1.0+b1"; do A dpkg --compare-versions $v && echo "$v: yes" || echo "$v: no"; done; A dpkg --print-architecture; A dpkg --audit; }
