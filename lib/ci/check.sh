#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# lib/ci/check.sh -- the repository's own checks (check.yml on every push and PR; run it here before a push): what
# would otherwise fail only an hour into an evaluation job. Needs uv (the linters are pinned PyPI wheels).
#   1. shell: bash -n on bce and every tracked *.sh; shellcheck, errors only
#   2. Python: py_compile; ruff, errors only (syntax, undefined names), not style
#   3. workflows: actionlint, with shellcheck (warnings and up) on their run: steps
#   4. every cover/<app>.sh sources and defines scenarios; every group names existing apps
#   5. lib/ci/record.py on real results (lib/ci/test/) in a scratch copy, and the Push steps' messages
#   6. no personal home paths in tracked files
set -uo pipefail
EV=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd); cd "$EV" || exit 2
UV=$(command -v uv || echo ~/.local/bin/uv)
SC_PY=shellcheck-py==0.12.0.1 AL_PY=actionlint-py==1.7.12.25 RUFF=ruff==0.17.8
fail=0 n=0
step() { n=$((n + 1)); printf '[%d/6] %s ... ' "$n" "$1"; }
ok() { echo "ok${1:+ ($1)}"; }
bad() { echo "FAILED"; printf '%s\n' "$@" | sed 's/^/    /'; fail=1; }

mapfile -t SH < <(echo bce; git ls-files '*.sh')
mapfile -t PY < <(git ls-files '*.py')

step "shell (${#SH[@]} scripts)"
out=$(for f in "${SH[@]}"; do bash -n "$f" 2>&1; done)
out+=$("$UV" tool run -q --from "$SC_PY" shellcheck -S error -s bash -f gcc "${SH[@]}" 2>&1)
[ -z "$out" ] && ok || bad "$out"

step "Python (${#PY[@]} files)"
out=$(for f in "${PY[@]}"; do python3 -I -c 'import sys; compile(open(sys.argv[1], "rb").read(), sys.argv[1], "exec")' "$f" 2>&1; done)
out+=$("$UV" tool run -q "$RUFF" check -q --no-cache --select E9,F63,F7,F82 --output-format concise "${PY[@]}" 2>&1)
[ -z "$out" ] && ok || bad "$out"

step "workflows"
scdir=$("$UV" tool run -q --from "$SC_PY" python -c 'import shutil, os; print(os.path.dirname(shutil.which("shellcheck")))')
out=$(PATH=$scdir:$PATH SHELLCHECK_OPTS="-S warning" "$UV" tool run -q --from "$AL_PY" actionlint .github/workflows/*.yml 2>&1)
[ -z "$out" ] && ok || bad "$out"

step "cover apps and groups"
out=$(bash -c '
  EV=$PWD; source lib/cover.sh > /dev/null 2>&1 || { echo "lib/cover.sh does not source"; exit; }
  for f in cover/*.sh; do a=$(basename "$f" .sh)
    k=$( (source "$f" > /dev/null 2>&1 || exit 9; declare -F | grep -c " sc_") ); rc=$?
    [ $rc = 9 ] && echo "$f does not source"; [ "${k:-0}" -gt 0 ] || [ $rc = 9 ] || echo "$f defines no sc_ scenario"; done
  for g in light heavy paper cloud; do for a in $(cv_expand "$g"); do [ -f "cover/$a.sh" ] || echo "group $g names $a: no cover/$a.sh"; done; done' 2>&1)
[ -z "$out" ] && ok "$(ls cover/*.sh | wc -l) apps" || bad "$out"

step "record.py on lib/ci/test/"
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
mkdir -p "$t/ev/lib/ci" "$t/ev/results"; cp lib/ci/record.py "$t/ev/lib/ci/"
out=$( { python3 -I "$t/ev/lib/ci/record.py" cloud lib/ci/test/cloud > /dev/null &&
         python3 -I "$t/ev/lib/ci/record.py" func lib/ci/test/func --superseded '[{"pr": 32, "sha": "0000000", "title": "t", "merged_at": "2026-12-28T00:00:00Z"}]' > /dev/null; } 2>&1)
for f in results/cloud.tsv results/cloud.md results/functionality.tsv results/functionality.md results/reports/33-cloud.md results/reports/33-func.md; do
  [ -s "$t/ev/$f" ] || out+=$'\n'"record.py wrote no $f"; done
grep -q superseded "$t/ev/results/functionality.tsv" 2> /dev/null || out+=$'\n'"no superseded row for #32"
# the Push steps' commit messages, as the workflows compute them (the first run_ of each record job)
for w in cloud func; do
  cmd=$("$UV" run -q --no-project --with pyyaml==6.0.2 python -c 'import sys, yaml; s = yaml.safe_load(open(sys.argv[1]))["jobs"]["record"]["steps"]; print([x["run"] for x in s if x.get("name") == "Push"][0])' ".github/workflows/$w.yml" 2>&1)
  msg=$(cd "$t/ev" && bash() { shift; printf '%s' "$1"; }; eval "$cmd" 2>&1)
  [[ $msg == *"#33"* ]] || out+=$'\n'"$w.yml's Push message is \"$msg\" (no #33)"; done
[ -z "${out//$'\n'/}" ] && ok || bad "$out"

step "no personal paths"
out=$(git grep -n -I -E '/home/[a-z][a-z0-9_-]*/' -- . ':!lib/ci/check.sh' | grep -v -E '/home/(runner|user|USER)/' | head -5)
[ -z "$out" ] && ok || bad "$out"

[ $fail = 0 ] && echo "check: all passed" || echo "check: FAILED"
exit $fail
