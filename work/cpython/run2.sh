#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# usage: run2.sh <orig|tip|snap> <log>   full CPython 3.12 regrtest minus 5 tests that hang here without binCFI too
source ~/bincfi-eval/env.sh; unset LD_LIBRARY_PATH
V=$1; L=$EV/work/cpython/$2
export PYTHONPATH=$EV/pyt
T=/tmp/cpyt-$V; rm -rf $T; mkdir -p $T; cd $T
case $V in
  orig) PY=/usr/bin/python3.12;;
  tip)  export BINCFI_STORE=$EV/store-tip; PY="$EV/tip/.venv/bin/bincfi run --loader $HOME/bce-lt --store $BINCFI_STORE /usr/bin/python3.12";;
  snap) PY="$B run --loader $LDR --store $BINCFI_STORE /usr/bin/python3.12";;
esac
$PY -m test -j8 --timeout 600 -x test_threading test_interpreters test_repl test_exceptions test__xxsubinterpreters > $L 2>&1
echo "exit $?" >> $L
