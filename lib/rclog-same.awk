# SPDX-License-Identifier: BSD-2-Clause
# rclog-same.awk ORIG_RCLOG PROT_RCLOG -> exit 0 if the two runs' step exit codes agree.
# A line is "<step> <program> <exit>"; steps inside a pipeline share a number. Per (step, program) the exit codes
# must agree as multisets, except that a step that died of SIGPIPE (141) matches any ordinary exit (below 128) on the
# other side: it only lost a race with the reader of its pipe (`| head`), which the slower protected run changes.
# A death by any other signal (SEGV, ABRT, ILL, TRAP, ...) is never excused.
{ side = (FILENAME == ARGV[1]) ? 1 : 2 }
{ k = $1 " " $2; c[side, k, $3]++; keys[k] = 1; codes[k, $3] = 1 }
END {
  for (k in keys) {
    left1 = 0; left2 = 0; p1 = 0; p2 = 0
    for (kc in codes) { split(kc, a, SUBSEP); if (a[1] != k) continue; r = a[2]
      n1 = c[1, k, r] + 0; n2 = c[2, k, r] + 0; m = n1 < n2 ? n1 : n2
      if (r == 141) { p1 += n1 - m; p2 += n2 - m }
      else if (r >= 128 && n1 != n2) exit 1
      else { left1 += n1 - m; left2 += n2 - m } }
    # unmatched non-SIGPIPE exits on one side must be covered by unmatched SIGPIPE steps on the other
    if (left1 > p2 || left2 > p1) exit 1
    if (left1 + p1 != left2 + p2) exit 1
  }
  exit 0
}
