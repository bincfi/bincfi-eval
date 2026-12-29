# SPDX-License-Identifier: BSD-2-Clause
# cover/git.sh -- git 2.43 (zlib, PCRE2, libcurl through git-remote-http). binCFI's tests/apps has init, add,
# commit, mv, log --stat, cat-file, diff, rev-list. These reach merges and conflicts, rebase (with a sequence
# editor), stash, tags, blame, grep -P, repack/fsck/commit-graph/midx, bundles, local and dumb-HTTP clones
# (upload-pack, index-pack, remote-http as followed children), archives, worktrees, sparse checkout,
# format-patch/am, hooks, aliases, attributes with textconv/filter drivers, plumbing, fast-export/import,
# submodules, bisect run, rerere, octopus/subtree merges.
CV_PROGS=(/usr/bin/git)
CV_PREWARM=(/usr/lib/git-core/git-remote-http /usr/lib/git-core/git-http-fetch /usr/bin/dash /usr/bin/bash /usr/bin/tr
            /usr/bin/sed /usr/bin/cat /usr/bin/true /usr/bin/test /usr/bin/grep /usr/bin/tar /usr/bin/gzip)
CV_NEEDS=(http)
CV_IGNORE=('*/index' '*.git/objects/pack/*' '*/.git/objects/pack/*' '*/modules/*/objects/pack/*')   # index: inode/ctime; packs: threaded delta search

export GIT_CONFIG_NOSYSTEM=1 GIT_AUTHOR_NAME="bce tests" GIT_AUTHOR_EMAIL=bce@example.invalid GIT_COMMITTER_NAME="bce tests" \
       GIT_COMMITTER_EMAIL=bce@example.invalid GIT_CONFIG_GLOBAL=$PWD/gitconfig GIT_TERMINAL_PROMPT=0 GIT_PAGER=cat PAGER=cat \
       GIT_EDITOR=true GIT_AUTHOR_DATE="1767225600 +0000" GIT_COMMITTER_DATE="1767225600 +0000"
T=0; tick() { T=$((T + 1)); export GIT_AUTHOR_DATE="$((1767225600 + T * 60)) +0000" GIT_COMMITTER_DATE="$((1767225600 + T * 60)) +0000"; }
G() { x git "$@"; local rc=$?; [ $rc = 0 ] || echo "[git $1 rc=$rc]"; return $rc; }
ci() { tick; G commit -q "$@"; }

cv_setup() {
  cat > gitconfig <<'EOF'
[init]
	defaultBranch = main
[gc]
	auto = 0
[maintenance]
	auto = false
[advice]
	detachedHead = false
	skippedCherryPicks = false
[protocol "file"]
	allow = always
[core]
	pager = cat
[color]
	ui = never
[fetch]
	writeCommitGraph = false
EOF
  mkdir r && cd r && git init -q
  printf '#include <stdio.h>\n\nint add(int a, int b)\n{\n\treturn a + b;\n}\n\nint main(void)\n{\n\tprintf("%%d\\n", add(1, 2));\n\treturn 0;\n}\n' > main.c
  printf 'line one\nline two\nline three\n' > notes.txt; head -c 3000 /dev/zero | tr '\0' '\1' > blob.bin; mkdir -p docs src
  for i in 1 2 3 4 5; do echo "doc $i: alpha beta gamma $i" > docs/d$i.md; done
  git add -A; tick; git commit -q -m "initial: main.c, notes, docs"
  sed -i 's/return a + b;/return a + b; \/\/ sum/' main.c; tick; git commit -qam "comment in add"
  git mv notes.txt NOTES.txt; tick; git commit -qm "rename notes"
  printf 'int sub(int a, int b)\n{\n\treturn a - b;\n}\n' > src/sub.c; git add src; tick; git commit -qm "add sub.c"
  git checkout -qb feature; echo "feature line" >> NOTES.txt; tick; git commit -qam "feature: notes"
  printf 'int mul(int a, int b)\n{\n\treturn a * b;\n}\n' > src/mul.c; git add src; tick; git commit -qm "feature: mul.c"
  git checkout -q main; echo "main line" >> NOTES.txt; tick; git commit -qam "main: notes (conflicts with feature)"
  sed -i 's/alpha/ALPHA/' docs/d3.md; tick; git commit -qam "docs: d3"
  git tag v1.0; git checkout -qb topic HEAD~2; echo "topic" > topic.txt; git add topic.txt; tick; git commit -qm "topic file"
  git checkout -q main; cd ..
  rm -rf "$CV_FX/static/git"; mkdir -p "$CV_FX/static/git"; git clone -q --bare r "$CV_FX/static/git/repo.git"
  ( cd "$CV_FX/static/git/repo.git" && git update-server-info )
}

sc_merge_conflict() {
  cd r; G merge --no-edit feature; G status --porcelain; G diff --cc | head -40; G merge --abort; G status -s
  tick; G merge -X theirs --no-edit feature; G log --graph --oneline --all; G show --stat HEAD | tail -5
  G checkout -q topic; tick; G merge -q --ff-only main; G merge --no-ff --no-edit -q main; G log --oneline -3; }
sc_rebase_cherry() {
  cd r; G checkout -q topic; tick; G rebase -q main; G log --oneline main..topic
  G checkout -q feature; tick; G rebase -q main; G status --porcelain; G rebase --abort
  G checkout -q topic; echo fix >> topic.txt; G add topic.txt; ci --fixup HEAD
  GIT_SEQUENCE_EDITOR=true tick; GIT_SEQUENCE_EDITOR=true G rebase -q -i --autosquash main; G log --oneline main..
  G checkout -q main; tick; G cherry-pick feature~1; G cherry-pick -x feature; G status -s; G cherry-pick --abort
  tick; G revert --no-edit HEAD~1; G log --format='%s|%b' -3; G cherry -v main topic; }
sc_stash_tags() {
  cd r; echo dirty >> main.c; echo new > untracked.txt; G stash push -u -m "wip"; G stash list; G stash show -p --stat | head -30
  G status -s; G stash pop; G status -s; G stash push -q main.c; G stash drop -q
  tick; G tag -a v2.0 -m "release 2.0"; G tag light; G describe --tags --long; G describe --all --dirty; G tag -l --sort=-v:refname 'v*'
  G for-each-ref --format='%(refname:short) %(objecttype) %(subject) %(taggername)' --sort=refname; G tag -d light; G show-ref --tags; }
sc_blame_log() {
  cd r; G blame -w -M -C main.c; G blame --porcelain -L 3,6 main.c | grep -c .; G log -L '/int add/,+3:main.c' --format=%s
  G log -S"return a" --format=%s --all; G log -G'mul|sub' --format=%s --all --name-status
  G log --format='%H %P %an %ae %ad %cn %s %d' --date=iso-strict --all --topo-order; G shortlog -sne --all
  G log --stat --numstat --dirstat --all --format=%h; G log --follow --format=%s -- NOTES.txt; G range-diff main~2..main feature~1..feature; }
sc_diff_variants() {
  cd r; G diff --stat v1.0 topic; G diff --word-diff v1.0~3 v1.0; G diff --color-words --color=always v1.0~3 v1.0 | od -c | tail -3
  for a in myers patience histogram minimal; do G diff --diff-algorithm=$a v1.0~4 feature | md5sum; done
  G diff -M -C --find-copies-harder --summary v1.0~5 v1.0; G diff --function-context v1.0~4 v1.0 -- main.c; G diff -U1 --inter-hunk-context=5 v1.0~5 v1.0
  G diff --color-moved=zebra --color=always v1.0~4 feature | md5sum; G diff --binary v1.0~5 HEAD -- blob.bin | wc -l
  mkdir -p ../d1 ../d2; echo a > ../d1/f; echo b > ../d2/f; echo c > ../d2/g; G diff --no-index --stat ../d1 ../d2; }
sc_grep() {
  cd r; G grep -n alpha; G grep -n -E 'ret(urn)?' -- '*.c'; G grep -c -F 'doc '; G grep -n -P '(?<=int )\w+(?=\()' ; G grep -P -i 'ALPHA\s+beta'
  G grep -W -n 'return a' main.c; G grep -e alpha --and -e 3 --or -e gamma; G grep --threads 4 -l -e line --all-match -e one $(G rev-list --max-count=3 --all)
  G grep -h -o -P '\bd\d\b' -- docs; G grep -n -w --break --heading int; G grep --count --untracked -i ALPHA; }
sc_pack_fsck() {
  cd r; for i in $(seq 1 30); do echo "rev $i $(seq 1 $i | tr '\n' ' ')" > gen.txt; G add gen.txt; ci -m "gen $i"; done
  G repack -adf --depth=20 --window=50 -q; G count-objects -v | grep -E '^(count|in-pack|packs|garbage):'; G fsck --full --strict --no-progress
  G commit-graph write --reachable --changed-paths; G commit-graph verify; G multi-pack-index write; G multi-pack-index verify
  G rev-list --objects --all | wc -l; G prune --expire=now; G gc --prune=now --quiet; G fsck --connectivity-only --no-progress; G verify-commit HEAD 2>&1 | head -1
  G cat-file --batch-all-objects --batch-check='%(objecttype)' | sort | uniq -c; }
sc_bundle_clone() {
  G -C r bundle create ../all.bundle --all; G -C r bundle verify ../all.bundle 2>&1 | grep -v '^/'; G bundle list-heads all.bundle | sort
  G clone -q all.bundle fromb; G -C fromb log --oneline -3; G clone -q --no-local r nl; G -C nl log --oneline --all | wc -l
  G clone -q --depth 2 "file://$PWD/r" shallow; G -C shallow log --oneline; G -C shallow fetch -q --unshallow; G -C shallow rev-list --count HEAD
  G clone -q --mirror r mir.git; G -C mir.git for-each-ref --format='%(refname)' | sort
  G -C nl remote -v | sed "s#$PWD#WORK#"; G -C r ls-remote ../nl | sort; rm -f all.bundle; }
sc_http_clone() {
  G clone -q "$CV_HTTP/static/git/repo.git" h1; G -C h1 log --oneline --all | sort; G ls-remote "$CV_HTTP/static/git/repo.git" | sort
  G -C h1 fetch -q origin; G -C h1 branch -r; G clone "$CV_HTTP/static/git/nonexistent.git" h2 2>&1 | sed "s#$CV_HTTP#URL#"
  GIT_SSL_CAINFO=$CV_FX/ca.crt G clone -q "$CV_HTTPS/static/git/repo.git" h3; G -C h3 rev-parse HEAD; }
sc_archive() {
  cd r; printf 'docs/d5.md export-ignore\nmain.c export-subst\n' > .gitattributes; echo '$Format:%H %s$' >> main.c; G add -A; ci -m attrs
  G archive --format=tar --prefix=p/ HEAD | tar tvf - | awk '{print $1, $3, $6}'; G archive --format=zip -o ../a.zip HEAD; od -c ../a.zip | tail -2
  G archive --format=tar.gz -o ../a.tgz HEAD; gzip -dc ../a.tgz | tar xOf - main.c | tail -1; G archive --worktree-attributes HEAD main.c | tar xOf - | tail -1
  G archive --add-file=../a.zip --format=tar HEAD | tar tf - | sort | tail -3; G archive -l; }
sc_worktree_sparse() {
  cd r; G worktree add -q ../wt feature; G worktree list | sed "s#$(dirname "$PWD")#WORK#"; G -C ../wt status -sb; G worktree remove ../wt; G worktree prune
  G sparse-checkout init --cone; G sparse-checkout set docs; ls; G sparse-checkout list; G sparse-checkout disable; ls
  G switch -q -c newb; G restore --source=v1.0~5 main.c; G diff --stat; G restore main.c; G checkout -q - ; G branch -D newb; }
sc_patch_am() {
  cd r; G format-patch -q -3 -o ../patches main; ls ../patches; sed -n '1,12p' ../patches/0001-*; G checkout -q -b am v1.0~3
  tick; G am -q --3way ../patches/*; G log --oneline -4; G am --abort 2>/dev/null; G status -s
  G diff v1.0~4 v1.0 > ../p.diff; G checkout -q v1.0~4; G apply --check --stat --numstat ../p.diff; G apply ../p.diff; G diff --stat; G apply -R ../p.diff; G status -s
  G mailinfo m p < ../patches/0001-*; cat m | head -3; G patch-id --stable < ../p.diff; }
sc_hooks_attrs() {
  cd r; mkdir -p .git/hooks; printf '#!/bin/sh\necho "pre-commit ran"\nexit 0\n' > .git/hooks/pre-commit
  printf '#!/bin/sh\nsed -i "s/^/[hooked] /" "$1"\n' > .git/hooks/commit-msg; chmod +x .git/hooks/*; echo h >> NOTES.txt; ci -am "with hooks"; G log -1 --format=%s
  G config alias.lg "log --oneline -2"; G config alias.sh '!echo shell alias $(git rev-parse --short HEAD) "$@"'; G lg; G sh a b
  printf '*.up diff=upper\n*.crlf text eol=crlf\n*.flt filter=rot\n' > .gitattributes; G config diff.upper.textconv 'tr a-z A-Z <'
  G config filter.rot.clean "tr a-zA-Z n-za-mN-ZA-M"; G config filter.rot.smudge "tr a-zA-Z n-za-mN-ZA-M"
  echo hello > x.up; printf 'a\nb\n' > y.crlf; echo secret > z.flt; G add -A; ci -m attrs; echo world >> x.up; G diff x.up; G cat-file -p HEAD:z.flt
  rm z.flt y.crlf; G checkout -- z.flt y.crlf; cat z.flt; od -c y.crlf; G check-attr -a x.up y.crlf z.flt; echo '*.log' > .gitignore; G check-ignore -v a.log; G ls-files --eol | sort; }
sc_plumbing() {
  cd r; b=$(echo "plumbing blob" | G hash-object -w --stdin); echo $b; t=$(printf '100644 blob %s\tp.txt\n' $b | G mktree); echo $t
  tick; c=$(echo "plumbing commit" | G commit-tree $t -p HEAD); echo $c; G update-ref refs/heads/plumb $c; G cat-file -p plumb; G ls-tree -r -l plumb
  printf '%s\n' $b $t $c HEAD:main.c v1.0 | G cat-file --batch-check; echo HEAD:NOTES.txt | G cat-file --batch | tail -2
  G rev-parse --abbrev-ref HEAD --symbolic-full-name @ --show-toplevel --git-dir | sed "s#$PWD#WORK#"; G rev-list --count --objects --boundary v1.0~3..v1.0 | tail -1
  G merge-base --octopus main feature topic; G name-rev --name-only $(G rev-parse feature~1); G symbolic-ref HEAD; G read-tree -m -u HEAD; G write-tree
  G diff-tree -r --root --name-status v1.0~5; G diff-index --cached HEAD; cp main.c a.c; cp main.c b.c; echo x >> b.c; G merge-file -p a.c main.c b.c | tail -2
  printf 'subject\n\nbody\n' | G interpret-trailers --trailer 'Signed-off-by: A <a@x>' --trailer 'Fixes: 123'; printf 'a\nb\nc\nd\ne\n' | G column --mode=column --width=20
  G check-ref-format --branch 'feature/ok' ; G check-ref-format 'bad..ref'; echo "rc=$?"; printf '  x  \n\n\ny\n# c\n' | G stripspace -s; G ls-files -s | head -5; }
sc_fast_export() {
  G -C r fast-export --all --signed-tags=strip > fe.stream; wc -l < fe.stream; G init -q imp; G -C imp fast-import --quiet < fe.stream; G -C imp log --oneline --all | sort; G -C imp fsck --no-progress
  cd r; G notes add -m "a note" HEAD; G notes list | wc -l; G notes show HEAD; G log -1 --format='%s %N'; G replace --graft HEAD HEAD~2; G log --oneline -3; G replace -d $(G rev-parse HEAD); rm -f ../fe.stream; }
sc_submodule() {
  G init -q sub; (cd sub && echo s > s.txt && G add s.txt && ci -m sub); cd r
  G submodule add -q ../sub sm; ci -m "add submodule"; G submodule status | cut -c2-; G submodule foreach --quiet 'echo "in $name: $(git log --oneline | wc -l)"'
  (cd sm && echo t >> s.txt && tick && G commit -qam more); G diff --submodule=log; G submodule update -q --init; G submodule deinit -q -f sm; G submodule status | cut -c2-; }
sc_bisect_run() {
  cd r; G bisect start main v1.0~5 >/dev/null; G bisect run sh -c 'grep -q "main line" NOTES.txt && exit 1 || exit 0' | grep -E 'is the first bad commit|^[0-9a-f]{40}' | head -2
  G bisect log | grep -v '^#' | cut -c1-60; G bisect reset; G status -sb; }
sc_config_misc() {
  cd r; printf '[include]\n\tpath = extra.cfg\n[includeIf "gitdir:%s/"]\n\tpath = cond.cfg\n' "$PWD" >> .git/config
  printf '[x]\n\tval = from-include\n\tnum = 12k\n\tflag = yes\n' > .git/extra.cfg; printf '[x]\n\tcond = yes\n' > .git/cond.cfg
  G config --get x.val; G config --type=int x.num; G config --type=bool x.flag; G config --get x.cond; G config --get-regexp '^x\.' ; G config --list --show-origin --show-scope | sed "s#$(dirname "$PWD")#WORK#" | sort
  G config --get-color '' 'bold red' | od -c | head -1; G config url."$CV_HTTP/static/git/".insteadOf "mirror:"; G ls-remote mirror:repo.git | wc -l
  G help -a | grep -c '^  '; G version --build-options | grep -E '^(cpu|sizeof|shell)'; G rev-parse --git-path hooks | sed "s#$PWD#WORK#"; }
sc_status_clean() {
  cd r; echo u > u1; mkdir -p ud && echo u > ud/u2; echo '*.tmp' > .gitignore; echo t > a.tmp; echo mod >> main.c; G status --porcelain=v2 --branch --untracked-files=all
  G status -s --ignored; G ls-files --others --exclude-standard; G clean -n -d -x; G clean -f -d; ls; G rm -q --cached NOTES.txt; G status -s
  G reset -q; G update-index --assume-unchanged main.c; G status -s; G update-index --no-assume-unchanged main.c; G mv main.c Main.c; G status -s; G stash -q; G stash list | wc -l; }
sc_merge_strategies() {
  cd r; G checkout -q -b o1 v1.0~2; echo o1 > o1.txt; G add .; ci -m o1; G checkout -q -b o2 v1.0~2; echo o2 > o2.txt; G add .; ci -m o2
  G checkout -q main; tick; G merge -q --no-edit o1 o2 topic; G log --oneline --graph -6; tick; G merge -q -s ours --no-edit feature; G diff HEAD~1 --stat
  G config rerere.enabled true; G checkout -q -b rr v1.0; G merge feature >/dev/null; printf 'resolved\n' > NOTES.txt; G add NOTES.txt; ci -m resolved
  G checkout -q -b rr2 v1.0; G merge feature 2>&1 | grep -i -E 'resolved|recorded' ; cat NOTES.txt; G rerere status; G merge --abort; G checkout -q main
  G read-tree --prefix=vendor/ -u feature; G status -s | head -5; }
