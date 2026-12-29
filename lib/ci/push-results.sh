#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# lib/ci/push-results.sh MESSAGE -- CI only: commits results/ (rows and reports) as github-actions[bot] and pushes it
# to main, rebasing on whatever landed meanwhile (3 tries).
set -euo pipefail
[ "${GITHUB_ACTIONS:-}" = true ] || { echo "push-results: CI only" >&2; exit 2; }
git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
git add results
git diff --cached --quiet && { echo "push-results: nothing to commit"; exit 0; }
git commit -q -m "results: ${1:-CI run}" -m "Run: ${GITHUB_SERVER_URL}/${GITHUB_REPOSITORY}/actions/runs/${GITHUB_RUN_ID}"
for i in 1 2 3; do
  git pull -q --rebase origin main && git push -q origin HEAD:main && { echo "push-results: pushed $(git rev-parse --short HEAD)"; exit 0; }
  sleep $((i * 10))
done
echo "push-results: could not push after 3 tries" >&2; exit 1
