# SPDX-License-Identifier: BSD-2-Clause
# cover/make.sh -- GNU make 4.3. Not in binCFI's suite. Pattern and static-pattern rules, functions (shell,
# foreach, call, eval, file, wildcard, patsubst, sort, guile-less), remaking included makefiles, recursive
# make (followed children), parallel builds with output sync, order-only prerequisites, .ONESHELL,
# .SECONDEXPANSION, vpath, -n/-p/-d, and a loadable object (`load`, dlopen of a module built here).
CV_PROGS=(/usr/bin/make)
CV_PREWARM=(/usr/bin/dash /usr/bin/bash /usr/bin/cat /usr/bin/echo /usr/bin/sort /usr/bin/tr /usr/bin/sed /usr/bin/touch /usr/bin/cp /usr/bin/printf /usr/bin/sleep /usr/bin/true /usr/bin/false /usr/bin/test /usr/bin/wc /usr/bin/mkdir /usr/bin/rm /usr/bin/ls)
cv_setup() {
  cat > bce.c <<'EOF'
#include <gnumake.h>
#include <string.h>
int plugin_is_GPL_compatible;
static char *rev(const char *nm, unsigned int argc, char **argv) { (void)nm; (void)argc; size_t n = strlen(argv[0]); char *r = gmk_alloc(n + 1); for (size_t i = 0; i < n; i++) r[i] = argv[0][n - 1 - i]; r[n] = 0; return r; }
static char *upcase(const char *nm, unsigned int argc, char **argv) { (void)nm; size_t t = 0; for (unsigned i = 0; i < argc; i++) t += strlen(argv[i]) + 1; char *r = gmk_alloc(t + 1), *p = r; for (unsigned i = 0; i < argc; i++) { for (char *c = argv[i]; *c; c++) *p++ = (*c >= 'a' && *c <= 'z') ? *c - 32 : *c; *p++ = ' '; } *p = 0; return r; }
int bce_gmk_setup(const gmk_floc *floc) { gmk_add_function("rev", rev, 1, 1, 0); gmk_add_function("upcase", upcase, 1, 3, 0); gmk_eval("BCE_LOADED := yes", floc); return 1; }
EOF
  gcc -shared -fPIC -O2 -o bce.so bce.c
  mkdir -p src sub inc; for i in 1 2 3 4 5 6; do printf 'content of part %d\n' $i > src/p$i.in; done; printf 'vpath file\n' > inc/v.in
  cat > Makefile <<'EOF'
SRCS := $(sort $(wildcard src/*.in))
OUTS := $(patsubst src/%.in,out/%.out,$(SRCS))
V := $(foreach s,$(SRCS),$(notdir $(basename $(s))))
define tmpl
gen_$(1): ; @echo "generated rule for $(1) [$$@]"
endef
$(foreach n,a b c,$(eval $(call tmpl,$(n))))
upper = $(shell echo '$(1)' | tr a-z A-Z)
vpath %.in inc
.PHONY: all clean info gen par recurse oneshell second loadtest
all: $(OUTS) out/v.out | outdir
	@echo "built $(words $^) files: $(V)"
outdir: ; @mkdir -p out
out/%.out: src/%.in | outdir
	@sed 's/content/CONTENT/' $< > $@; echo "  $@ <- $<"
out/v.out: v.in | outdir
	@cp $< $@; echo "  vpath found $<"
info:
	@echo "$(call upper,hello $(MAKE_VERSION))"; echo "$(filter %3.in %5.in,$(SRCS))"; echo "$(subst part,PART,$(V))"; echo "$(word 2,$(V)) $(firstword $(V)) $(lastword $(V))"
	@echo "$(if $(wildcard nonexistent),yes,no) $(or ,b) $(and a,b) $(strip   x   y  ) $(origin SRCS) $(flavor upper) $(value V)"
	$(file > listing.txt,$(SRCS))
	@cat listing.txt; echo "$(abspath ./x/../y)" | sed "s#$(CURDIR)#CURDIR#"; echo "$(join a b,1 2) $(addprefix p_,x y) $(addsuffix .c,x y) $(dir src/x.in) $(suffix a.c b.h)"
gen: gen_a gen_b gen_c
par:
	@$(MAKE) -s -j4 --output-sync=target -f par.mk
recurse:
	@$(MAKE) -s -C sub MSG=from-parent
oneshell: ; @$(MAKE) -s -f one.mk
second: ; @$(MAKE) -s -f sec.mk
loadtest: ; @$(MAKE) -s -f load.mk
clean: ; rm -rf out listing.txt
EOF
  cat > par.mk <<'EOF'
T := $(addprefix t,1 2 3 4 5 6 7 8)
all: $(T)
	@echo "all $(words $(T)) done"
t%: ; @sleep 0.$*; echo "target $@ line 1"; echo "target $@ line 2"
EOF
  printf 'all:\n\t@echo "sub make: $(MSG) level $(MAKELEVEL)"\n\t@$(MAKE) -s deeper\ndeeper:\n\t@echo "deeper level $(MAKELEVEL)"\n' > sub/Makefile
  printf '.ONESHELL:\nall:\n\t@x=1\n\tfor i in 1 2 3; do x=$$((x * 2)); done\n\techo "oneshell x=$$x"\n\tcd /\n\techo "dir changed: $$(pwd)"\n' > one.mk
  printf '.SECONDEXPANSION:\nPRE_foo := src/p1.in src/p2.in\nall: foo\nfoo: $$(PRE_$$@)\n\t@echo "second expansion: $$^"\n' > sec.mk
  printf 'load ./bce.so\nall:\n\t@echo "loaded=$(BCE_LOADED) rev=$(rev abcdef) up=$(upcase one,two)"\n\t@echo ".LOADED=$(.LOADED)" | sed "s/[^ =]*bce/bce/"\n' > load.mk
}
M() { x make "$@"; local rc=$?; [ $rc = 0 ] || echo "[make rc=$rc]"; }
sc_build_rules() { M; M; touch -d @1767300000 src/p3.in; M; M -q; echo "q rc=$?"; M info; M gen; M -n clean; M clean -s; M -k nonexistent-target 2>&1; M -j3 -s; ls out; }
sc_parallel_recursive() { M -s par; M -s recurse; M -s oneshell; M -s second; M -s -j8 --output-sync=line -f par.mk; M -s -f par.mk -l 8 -j t1 t2; }
sc_database_debug() { M -p -q -f par.mk 2>/dev/null | grep -v -E '^# (Make data base|GNU Make|Copyright|Built for)|printed on|^# Finished' | grep -E '^t%|^all:|^# Pattern-specific|^T :=|^MAKE_VERSION' | head -8
  M -d -n -f sec.mk 2>&1 | grep -c -E 'Considering target|Must remake'; M --trace -n -f par.mk 2>&1 | head -4; M -s -f par.mk --warn-undefined-variables UNDEF='$(NOPE)' t1 2>&1; M --version | head -1; M -f nonexistent.mk 2>&1; M -s -C sub nothing 2>&1 | head -2; }
sc_load_plugin() { M -s loadtest; M -s -f load.mk; printf 'load ./missing.so\nall: ; @echo x\n' > bad.mk; M -s -f bad.mk 2>&1 | sed "s#$PWD#WORK#"; }
