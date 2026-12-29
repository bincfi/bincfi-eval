#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# run a command with $R/usr/share merged over /usr/share (private user+mount namespace, read-only overlay)
_S=${BINCFI_STORE:-}; source ~/bincfi-eval/env.sh; [ -n "$_S" ] && export BINCFI_STORE=$_S
exec unshare -Urm bash -c "mount -t overlay overlay -o lowerdir=$R/usr/share:/usr/share /usr/share || exit 99; exec \"\$@\"" -- "$@"
