#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# lib/ci/runner-setup.sh -- prepares a GitHub-hosted ubuntu-24.04 runner for bce. CI only: it changes the system
# (packages, swap, sysctls, AppArmor) and refuses to run outside GitHub Actions.
#   pre  [--swap GB [--min-swap GB]] [--free-disk]   before bootstrap.sh: Ubuntu-archive-only apt, the image's own copies of the
#                                    software under test removed, swap, kernel settings as on the eval machine
#   post                             after bootstrap.sh: AppArmor profiles of the programs under test in complain
#                                    mode (binCFI #36: under the loader they do not attach, so the original would be
#                                    confined and the protected copy not)
set -euo pipefail
[ "${GITHUB_ACTIONS:-}" = true ] || { echo "runner-setup: CI only (GITHUB_ACTIONS is not true); nothing done" >&2; exit 2; }
phase=${1:-}; shift || true
say() { echo "== runner-setup: $*"; }

pre() {
  local swap=0 minswap=0 free=
  while [ $# -gt 0 ]; do case $1 in --swap) swap=$2; shift 2;; --min-swap) minswap=$2; shift 2;; --free-disk) free=1; shift;; *) echo "unknown option $1" >&2; exit 2;; esac; done
  say "SIGPIPE inherited by this step: $(awk '/^SigIgn:/ {print (and(strtonum("0x" $2), 4096) ? "ignored (bce restores the default)" : "default")}' /proc/self/status)"
  say "machine: $(nproc) cores; $(free -m | awk '/Mem:/ {printf "%.1f GB RAM", $2 / 1024}'); disk: $(df -h --output=avail / | tail -1 | tr -d ' ') free on /"
  if [ -n "$free" ]; then
    # toolchains the image preinstalls that bce never uses (about 20-30 GB)
    local t0=$SECONDS; sudo rm -rf /usr/share/dotnet /usr/local/lib/android /opt/ghc /usr/local/.ghcup /opt/hostedtoolcache/CodeQL \
      /usr/local/share/boost /usr/local/share/powershell /usr/share/swift /opt/microsoft /opt/google
    sudo docker image prune -af > /dev/null 2>&1 || true
    say "removed unused toolchains in $((SECONDS - t0)) s: $(df -h --output=avail / | tail -1 | tr -d ' ') free on /"
  fi
  [ "$swap" -gt 0 ] && bash "$(dirname "$0")/swap.sh" "$swap" "$minswap"
  # bce runs in its own cgroup whose memory.high leaves 2.5 GB to the runner: above it, bce's processes are pushed to
  # swap instead of starving the runner agent ("lost communication with the server": heavy, probe 2026-12-29)
  local total high; total=$(awk '/^MemTotal:/ {print int($2 / 1024)}' /proc/meminfo); high=$((total - 2560))
  sudo mkdir -p /sys/fs/cgroup/bce; echo "${high}M" | sudo tee /sys/fs/cgroup/bce/memory.high > /dev/null
  say "cgroup /sys/fs/cgroup/bce: memory.high ${high} MB of ${total} MB"
  # ld.bfd loads every plugin here; a libLLVM behind one is a 16-18 GB rewrite (the eval machine has LLVMgold-18 only)
  say "bfd plugins: $(ls /usr/lib/bfd-plugins 2> /dev/null | tr '\n' ' '); libLLVM: $(ls /usr/lib/x86_64-linux-gnu/ /usr/lib/llvm-*/lib 2> /dev/null | grep -oE '^libLLVM[-.0-9a-z]*\.so[.0-9]*$' | sort -u | tr '\n' ' ')"
  say "XDG variables of the runner (lib/cover-rt.sh unsets the *_HOME ones): $(env | grep -E "^XDG_" | sort | tr "\n" " ")"
  # the software under test comes from Ubuntu's archive only, as on the eval machine: drop the image's other apt
  # sources (PPAs, vendor repositories) and its preinstalled copies of the same software from them
  say "apt: Ubuntu archive only"
  sudo find /etc/apt/sources.list.d -type f ! -name ubuntu.sources -print -delete
  local pre; pre=$(dpkg-query -W -f '${Package} ${Status}\n' 2>/dev/null | awk '$NF == "installed" {print $1}' \
                   | grep -E '^(php|libapache2-mod-php|postgresql|mysql-|nginx|apache2|redis|valkey|memcached|haproxy)' || true)
  if [ -n "$pre" ]; then say "removing the image's preinstalled copies: $(echo $pre)"
    sudo DEBIAN_FRONTEND=noninteractive apt-get purge -y -q $pre > /dev/null; fi
  sudo apt-get update -q > /dev/null
  # kernel settings of the eval machine where scenarios depend on them: triage reads dmesg; AppArmor's restriction
  # of unprivileged user namespaces does not exist there (WSL kernel)
  sudo sysctl -q kernel.dmesg_restrict=0
  sudo sysctl -q kernel.apparmor_restrict_unprivileged_userns=0 2> /dev/null || true
  # no service of a package under test may start on its own (the scenarios start their own instances)
  printf '#!/bin/sh\nexit 101\n' | sudo tee /usr/sbin/policy-rc.d > /dev/null; sudo chmod 755 /usr/sbin/policy-rc.d
}

post() {
  # AppArmor is off on the eval machine (WSL2), so its baselines assume no confinement. Profiles attach by path,
  # which under binCFI is the loader (#36): enforced, they would confine only the original (evince-thumbnailer
  # failed that way, exit 254, probe 2026-12-29). Every profile goes to complain mode; aa-complain would stop on
  # the image's conflicting firefox profiles, apparmor_parser -C loads one file at a time.
  local p n=0 bad=0
  for p in /etc/apparmor.d/*; do [ -f "$p" ] || continue
    if sudo apparmor_parser -r -C "$p" 2> /dev/null; then n=$((n + 1)); else bad=$((bad + 1)); fi; done
  say "AppArmor: $n profiles in complain mode ($bad files not loadable: abstractions or conflicts)"
  sudo aa-status 2> /dev/null | grep -E 'profiles are in (enforce|complain) mode' || true
}

case $phase in pre) pre "$@";; post) post;; *) echo "usage: runner-setup.sh pre [--swap GB [--min-swap GB]] [--free-disk] | post" >&2; exit 2;; esac
