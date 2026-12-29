# binCFI coverage gaps found by `bce cover` (2026-12-25)

Variants: **m5d** (2fe96d9) and **ad43f12** (main, JIT PR #12 merged). Each was tested against the unprotected
originals: 29 apps, 223 scenarios, about 1,900 protected program runs per pass. The scenarios load 285 distinct shared
objects, 134 of them through `dlopen`. Re-run with `./bce cover <variant> all`. Then `./bce report <variant>` shows the
verdicts and the modules that prewarming missed. How the harness works: RUNBOOK.md §11.

| | PASS | VIOLATION | JIT | DIFF |
|---|---|---|---|---|
| original vs original (harness check) | 223 | | | |
| m5d | 215 | 4 (gdb) | 3 | 1 (tshark) |
| ad43f12 | 215 | 4 (gdb) | 3 | 1 (tshark) |

The two variants give the same verdict on every scenario. In the list below, "likelihood" means how often real
software hits each gap.

## 1. Libraries that prewarming misses crash the program (default mode)

binCFI's design (§ "Modules that aren't instrumented") says that in `warn` mode, the default, the process faults at
an unprewarmed module's first transfer to or from rewritten code. `deny` mode exits with 127. So every library that
`bincfi prewarm <program>` and the built-in manifests miss is a crash. The scenarios found these, all on ad43f12:

| Library | Loaded by | Reproduced |
|---|---|---|
| `sasl2/*.so`, 8 plugins | libldap → libsasl2. `curl --version` loads them all; ordinary transfers don't | fresh store, `bincfi prewarm /usr/bin/curl`, then `curl --version`: **SIGSEGV** (warn) or exit 127 (deny) |
| `libthread_db.so.1` | gdb, at `run`, for almost every inferior (libpthread has been part of libc since glibc 2.34) | `gdb -ex run ./t`: gdb takes SIGSEGV in `call_init` ("Fatal signal ... This is a bug") or exits 127 (deny) |
| `libsoftokn3.so`, `libfreeblpriv3.so` | NSS, dlopened for signature work (poppler `pdfsig`) | auto-prewarmed by the harness |
| `bfd-plugins/LLVMgold-18.so` → `libLLVM.so.18.1` | binutils' BFD loads every `.so` in `/usr/lib/bfd-plugins` | the `binutils` manifest names only `liblto_plugin.so` there, not `*.so`. Ubuntu adds the LLVMgold link when clang/LLVM is installed |

Likelihood: **high**.
- `curl --version` is common in scripts and CI.
- Every gdb `run` hits libthread_db.
- On any developer machine with clang installed, `nm` or `ar` on an object file hits LLVMgold.

The warning binCFI prints first, "not instrumented, **CFI not enforced**", reads as if the program will carry on. The
program then crashes with no further message from binCFI.

Suggestions:
- **Quick fixes:**
  - Glob the plugin directories in the manifests: `bfd-plugins/*.so`, `sasl2/*.so`.
  - Add `libthread_db` for gdb.
  - Add the NSS softoken for libnss3 users.
- **General fix:** doesn't depend on per-library lists.
  - Either make `wait` mode (instrument on demand) the default where bincfid runs,
  - or add a learning run that records a program's dlopens, as the harness's LD_DEBUG census does, and prewarms them.
- **Warning text:** in warn mode, say that the process will fault when it calls into the module.

## 2. `bincfi run` on a `#!` script fails

`bincfi run zcat f.gz` fails with "invalid ELF header" and exit 127, in both variants. `launch` hands the script itself
to the loader. The loader does follow scripts that a protected parent execs. This machine has 238 scripts in
`/usr/bin`, among them zcat, zgrep, zdiff, xzgrep, gunzip and ldd.

Likelihood: **high** for anyone who runs a script through `bincfi run`.

Suggestion: in `launch`, start a script the way the kernel does: `loader <interpreter> [one argument] <script> args`.

## 3. The exec warning lands on Wireshark's sync pipe

When a protected tshark execs dumpcap, binCFI writes "exec not followed ... (set-id or capabilities)" to the child's
fd 2 before the exec. It writes it even when the exec then fails (EACCES here). In Wireshark 4.2 that fd is the
dumpcap sync pipe, so tshark reports "Unknown message from dumpcap". This is scenario `tshark/twopass_lua_prefs`,
[known gap].

Likelihood: **medium**. Not run here, only inferred: live capture would break for a user who is allowed to capture
(in the wireshark group, dumpcap with capabilities). The same applies to any program that uses a child's fd 2 as a
protocol channel.

Suggestion: don't write diagnostics to a descriptor the program owns, or write the warning only once the target is
known to be executable.

## 4. Rewriting libLLVM needs about 14 GB

`libLLVM.so.18.1` (123 MB, 54 MB of `.text`) peaked at **14.3 GB RSS**. The rewrite took 8 to 13 minutes. On this 15 GB
machine, two rewrites at once triggered the OOM killer twice.

Likelihood: **high** on desktops, beyond binutils. Mesa loads libLLVM for llvmpipe and radeonsi, so any protected
OpenGL program needs it.

## 5. gdb's ret-to-NX self-test: a correct detection

At each `run`, gdb forks a child that deliberately executes `push <NX page>; ret` (`linux_ptrace_test_ret_to_nx`).
binCFI stops it with SIGABRT. gdb prints "WSTOPSIG 6 is neither SIGTRAP nor SIGSEGV!" and otherwise works the same
(4 scenarios, [known]). CET would stop it too.

Likelihood: every protected gdb run shows the warning. No other harm.

## 6. JIT: works as documented

- PCRE2 (`grep -P`, `git grep -P`): the JIT is refused, PCRE2 falls back to the interpreter, and the output is
  identical.
- `python3 -X perf`: refused, and Python stops at start-up.
  - On ad43f12, `bincfi jit enable /usr/bin/python3.12` makes the scenario PASS (tested, then disabled again).
  - m5d has no opt-in.

## 7. Execs that prewarming doesn't predict run unprotected

Examples:
- git's helpers run basename, gettext, envsubst and uname.
- sshd runs stty and tty.
- bash scripts run stat, timeout and paste.
- apt runs ischroot; gcc runs mv.
- tshark runs its extcap helpers.

These run with a warning, as documented. They are a loss of protection, not a failure. The harness prewarms them,
and `bce report` lists them.

## Found in the harness, not in binCFI

The verdicts above are right only after these harness fixes:
- A scenario filter dropped binCFI's own lines (gdb's wrapper hid the libthread_db refusal). Now, when a run
  misbehaves and shows no miss, the engine re-runs it once with `BINCFI_LOG`.
- SIGPIPE races are now matched.
- Child processes that print the LD_DEBUG census now trigger a re-run with the census off.
- Output stamped with the time now shows up when validating, because the second original run starts 1.1 s later.
