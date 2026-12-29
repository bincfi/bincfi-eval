# SPDX-License-Identifier: BSD-2-Clause
# cover/binutils.sh -- GNU binutils 2.42 (libbfd, libopcodes, libctf, libsframe, zstd/zlib). binCFI's tests/apps
# has disassembly, headers, unwind tables, symbols, assembling and linking one program. These reach
# Intel/AT&T and source-interleaved disassembly of a -g program, DWARF dumps, demangling, addr2line inlines,
# strip/objcopy (debug-link, compression, binary output, section edits), ar/ranlib/thin archives, size,
# strings, elfedit, gprof, ld.bfd (shared library with a version script, static, gc-sections, map) and
# ld.gold (ICF, gc-sections, a C++ program).
CV_PROGS=(/usr/bin/objdump /usr/bin/readelf /usr/bin/nm /usr/bin/c++filt /usr/bin/addr2line /usr/bin/strip /usr/bin/objcopy /usr/bin/ar
          /usr/bin/ranlib /usr/bin/size /usr/bin/strings /usr/bin/elfedit /usr/bin/as /usr/bin/ld.bfd /usr/bin/ld.gold /usr/bin/gprof)
CV_MANIFESTS=(binutils)
NMP=(--plugin /usr/lib/x86_64-linux-gnu/bfd-plugins/libdep.so)
cv_setup() {
  cat > m.c <<'EOF'
#include <stdio.h>
#include <stdlib.h>
static inline int sq(int x) { return x * x; }
__attribute__((noinline)) int work(int n) { int s = 0; for (int i = 0; i < n; i++) s += sq(i) % 7; return s; }
int global_counter = 42; const char *names[] = { "alpha", "beta" };
int main(int argc, char **argv) { (void)argv; printf("%d %s\n", work(argc * 1000), names[argc % 2]); return 0; }
EOF
  cat > k.cc <<'EOF'
#include <map>
#include <string>
#include <vector>
#include <iostream>
namespace bce { template <typename T> struct Box { T v; T get() const { return v; } };
  struct Shape { virtual ~Shape() {} virtual double area() const = 0; };
  struct Sq : Shape { double s; explicit Sq(double s) : s(s) {} double area() const override { return s * s; } };
  std::map<std::string, std::vector<int>> build(int n) { std::map<std::string, std::vector<int>> m; for (int i = 0; i < n; i++) m["k" + std::to_string(i % 5)].push_back(i); return m; } }
int main() { bce::Box<long> b{7}; bce::Sq q(3); const bce::Shape &s = q; auto m = bce::build(20); std::cout << b.get() << " " << s.area() << " " << m.size() << "\n"; }
EOF
  printf 'int lib_fn(int x) { return x + 1; }\nint lib_old(int x) { return x - 1; }\nstatic int hidden(void) { return 3; }\nint lib_uses(void) { return hidden(); }\n' > lib.c
  printf 'BCE_1.0 { global: lib_fn; local: *; };\nBCE_2.0 { global: lib_uses; } BCE_1.0;\n' > lib.map
  gcc -g -O2 -c m.c -o m.o; gcc -g -O2 m.c -o m.exe; g++ -g -O1 -c k.cc -o k.o; gcc -O2 -fPIC -ffunction-sections -c lib.c -o lib.o; gcc -pg -O0 m.c -o m.pg 2>/dev/null
  ( cd /tmp && true ); ./m.pg > /dev/null 2>&1; [ -f gmon.out ] || : 
  printf '.intel_syntax noprefix\n.text\n.globl f\nf:\n  vpaddd ymm0, ymm1, ymm2\n  vfmadd231ps zmm3, zmm4, zmm5\n  pdep rax, rbx, rcx\n  movbe eax, [rdi + 8]\n  crc32 eax, byte ptr [rsi]\n  aesenc xmm1, xmm2\n  sha256rnds2 xmm1, xmm2\n  endbr64\n  ret\n.section .rodata\n.asciz "string in rodata"\n.data\n.quad f\n' > insn.s
  printf '_ZN3bce3BoxIlE3getEv\n_ZNSt3mapINSt7__cxx1112basic_stringIcSt11char_traitsIcESaIcEEESt6vectorIiSaIiEESt4lessIS5_ESaISt4pairIKS5_S8_EEEixEOS5_\n_Z1fv\n_ZZ4mainE1x\n_ZTVN3bce2SqE\n_GLOBAL__sub_I_main\n_ZNKSt5ctypeIcE8do_widenEc\n_RNvCs123_4test3foo\nnot_mangled\n' > syms.txt; }
B() { x "$@"; local rc=$?; [ $rc = 0 ] || echo "[${1##*/} rc=$rc]"; }
sc_objdump_views() { B objdump -d --no-show-raw-insn m.o | md5sum; B objdump -d -M intel --no-show-raw-insn --disassemble=work m.exe | tail -n +6 | sed 's/^ *[0-9a-f]*://' | md5sum; B objdump -S -l --disassemble=work m.o | grep -c 'sq(i)'
  B objdump -h -x m.o | tail -n +2 | md5sum; B objdump -T m.exe | grep -c GLIBC; B objdump -R m.exe | grep -c R_X86; B objdump -C -t k.o | grep -c 'bce::'; B objdump -d -C --no-show-raw-insn k.o | grep -c 'bce::'
  B objdump --dwarf=info m.o | grep -c DW_TAG; B objdump --dwarf=line,frames m.o | md5sum; B objdump -s -j .rodata.str1.1 m.o; B as insn.s -o insn.o; B objdump -d -M intel insn.o | tail -10
  B objdump --sframe m.o 2>&1 | head -3; B objdump -p m.exe | grep -E 'NEEDED|FLAGS' ; B objdump -f m.o; B objdump --version | head -1; }
sc_readelf_dwarf() { B readelf -h -l -S -W m.exe | sed 's/Entry point.*//' | md5sum; B readelf -s -W m.o | tail -n +4; B readelf --debug-dump=info m.o | grep -E 'DW_AT_name' | sort | uniq | head -20
  B readelf --debug-dump=frames,loc,aranges,str,Ranges m.o | md5sum; B readelf -n m.exe | grep -v 'Build ID' ; B readelf -V m.exe | grep -c GLIBC; B readelf -d m.exe | grep -c NEEDED; B readelf --dyn-syms -W m.exe | grep -c FUNC
  B readelf -u m.o 2>&1 | head -2; B readelf -w k.o | grep -c DW_TAG_subprogram; B readelf --ctf=.ctf m.o 2>&1 | head -1; B readelf -x .rodata.str1.1 m.o; B readelf -p .comment m.exe | grep -c GCC; B readelf -A -W m.o; B readelf -a -W /usr/lib/x86_64-linux-gnu/libz.so.1 | grep -c -E 'FUNC|OBJECT'; }
sc_nm_cxxfilt_addr2line() { B nm "${NMP[@]}" m.o; B nm "${NMP[@]}" -C -S --size-sort k.o | tail -8; B nm "${NMP[@]}" -D m.exe | grep -c ' U '; B nm "${NMP[@]}" -u -l m.o 2>&1 | head -3; B nm "${NMP[@]}" -A --defined-only lib.o; B nm "${NMP[@]}" -l m.exe | grep work
  B c++filt < syms.txt; B c++filt -p -t _ZN3bce2Sq4areaEv i; B c++filt --format=rust _RNvCs123_4test3foo
  local a; a=$(nm m.exe | awk '$3 == "work" {print $1}'); B addr2line -e m.exe -f -C -i -p "0x$a" | sed 's#.*/##'; B addr2line -e m.exe -a -f 0x0 | head -2; B nm "${NMP[@]}" --special-syms -n m.exe | tail -3 | awk '{print $2, $3}'; }
sc_strip_objcopy() { cp m.exe s1; B strip --strip-debug s1; B readelf -S s1 | grep -c debug; cp m.exe s2; B strip -s -o s2.out s2; ./s2.out a; cp m.exe s3; B strip --keep-symbol=work -s s3; nm s3 | awk '{print $NF}'
  B objcopy --only-keep-debug m.exe m.dbg; B objcopy --strip-debug --add-gnu-debuglink=m.dbg m.exe m.linked; B readelf --string-dump=.gnu_debuglink m.linked | grep m.dbg | awk '{print $NF}'
  B objcopy --compress-debug-sections=zlib m.o mz.o; B readelf -S -W mz.o | grep -c ' C '; B objcopy --compress-debug-sections=zstd m.o mzs.o; B objdump --dwarf=info mzs.o | grep -c DW_TAG; B objcopy --decompress-debug-sections mz.o md.o; cmp <(objdump -d md.o | tail -n +3) <(objdump -d m.o | tail -n +3) && echo decompress-same
  B objcopy -O binary -j .text m.o text.bin; wc -c < text.bin; B objcopy --rename-section .data=.mydata --add-section .note.bce=syms.txt --set-section-flags .note.bce=noload,readonly m.o mr.o; B readelf -S -W mr.o | grep -E 'mydata|note.bce' | awk '{print $2, $3}'
  B objcopy -I binary -O elf64-x86-64 -B i386:x86-64 syms.txt blob.o; B nm blob.o; B objcopy --redefine-sym work=renamed_work --localize-symbol=global_counter --weaken m.o mw.o; B nm mw.o | grep -E 'work|counter'; B objcopy -O srec m.o m.srec; wc -l < m.srec; }
sc_archives_size_strings() { B ar rcs libx.a m.o lib.o k.o; B ar t libx.a; B ar tv libx.a | awk '{print $1, $3, $NF}'; mkdir xo; B ar x libx.a lib.o --output=xo; ls xo; B ar d libx.a k.o; B ar t libx.a; B ar rcsT thin.a m.o lib.o; B ar t thin.a; head -c 8 thin.a
  B ranlib libx.a; B nm --print-armap libx.a | head -6; B size m.o lib.o k.o; B size -A -x m.exe | grep -E 'text|data|bss' ; B size -B -t m.o lib.o; B size --format=GNU libx.a
  B strings -a -n 8 m.exe | grep -E 'alpha|GCC' | head -4; B strings -t x -n 10 m.o | head -5; B strings -e l -n 4 <(printf 'w\0i\0d\0e\0\0\0') ; B strings -f m.o lib.o | head -3
  cp m.exe me; B elfedit --output-osabi=FreeBSD me; B readelf -h me | grep OS/ABI; B elfedit --output-type=dyn --input-type=dyn me; ./m.pg > /dev/null; [ -f gmon.out ] && B gprof -b -p m.pg gmon.out | grep -c work; }
sc_link_bfd_gold() { B ld.bfd -shared --version-script=lib.map -soname libbce.so.1 -o libbce.so lib.o; B readelf -V -W libbce.so | grep -E 'BCE_|Name' | head -6; B nm -D --defined-only libbce.so
  B ld.bfd -shared --gc-sections -z relro -z now -Map=lib.mapfile -o libgc.so lib.o; grep -c -E '^ \.text' lib.mapfile; B readelf -d libgc.so | grep -E 'FLAGS|BIND_NOW'
  local crt=/usr/lib/x86_64-linux-gnu L=/usr/lib/gcc/x86_64-linux-gnu/13
  B ld.bfd -static -o m.static $crt/crt1.o $crt/crti.o $L/crtbeginT.o m.o -L$L -L$crt --start-group -lgcc -lgcc_eh -lc --end-group $L/crtend.o $crt/crtn.o; ./m.static x; B readelf -h m.static | grep Type
  B ld.bfd -pie -dynamic-linker /lib64/ld-linux-x86-64.so.2 -o m.dyn $crt/Scrt1.o $crt/crti.o $L/crtbeginS.o m.o -L$L -L$crt -lc -lgcc -lgcc_s $L/crtendS.o $crt/crtn.o; ./m.dyn
  B ld.gold -pie --icf=all --gc-sections -dynamic-linker /lib64/ld-linux-x86-64.so.2 -o k.gold $crt/Scrt1.o $crt/crti.o $L/crtbeginS.o k.o -L$L -L$crt -lstdc++ -lm -lc -lgcc_s -lgcc $L/crtendS.o $crt/crtn.o --print-icf-sections 2>&1 | wc -l; ./k.gold
  B ld.gold -shared -o libgold.so lib.o --build-id=sha1 -Map gold.map; grep -c lib_fn gold.map; B ld.bfd --version | head -1; B ld.bfd -o nothing.out nonexistent.o 2>&1 | head -1; }
