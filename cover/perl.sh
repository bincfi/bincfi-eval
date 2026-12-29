# SPDX-License-Identifier: BSD-2-Clause
# cover/perl.sh -- perl 5.38 and its XS modules. binCFI's tests/apps runs one script of core and XS modules.
# These reach the regex engine (recursion, code blocks, Unicode properties, backtracking control), sort with
# comparators (callbacks from pp_sort), XS callbacks (List::Util first/reduce, Storable hooks), tie/overload/
# AUTOLOAD/DESTROY, string eval, formats, ithreads, fork/pipes/signals/alarm, sockets, Encode with dlopen'd
# encoding tables, IO::Compress (zlib), bignum, the debugger in NonStop trace mode, and use re 'debug'.
CV_PROGS=(/usr/bin/perl)
CV_PREWARM=(/usr/bin/dash /usr/bin/bash /usr/bin/sort /usr/bin/tr)
CV_MANIFESTS=(perl)

cv_setup() {
  seq 1 2000 | awk '{print "record " $1 " key" ($1 * 7 % 13) " val=" ($1 * $1 % 1000)}' > data.txt
  printf '\xe6\x97\xa5\xe6\x9c\xac\xe8\xaa\x9e \xc3\xa9t\xc3\xa9 \xd0\x9f\xd1\x80\xd0\xb8\xd0\xb2\xd0\xb5\xd1\x82\n' > utf8.txt
}
P() { x perl "$@"; local rc=$?; [ $rc = 0 ] || echo "[perl rc=$rc]"; }

sc_regex_engine() { P -CS -Mutf8 -e '
use strict; use warnings; use feature qw(fc);
my $s = "aaa(bb(cc)dd)ee((ff))g" x 3;
my $bal = qr/(\((?:[^()]++|(?-1))*+\))/; my @m = $s =~ /$bal/g; print scalar(@m), " balanced: @m[0..2]\n";
print "named: $+{y}-$+{m}-$+{d}\n" if "2026-12-25" =~ /(?<y>\d{4})-(?<m>\d\d)-(?<d>\d\d)/;
my $cnt = 0; "abcabcabc" =~ /(?:abc(?{ $cnt++ }))*/; print "code blocks ran $cnt\n";
my $re2 = qr/^(\d+)(??{ "x" x $1 })$/; print join(",", map { /$re2/ ? "y" : "n" } qw(3xxx 2xxx 1x)), "\n";
print join("|", "été Привет 日本 abc" =~ /(\p{Lu}|\p{Cyrillic}+|\p{Han}+|\p{Ll}+)/g), "\n";
print "fold: ", ("STRASSE" =~ /^straße$/i ? "y" : "n"), " ", lc("ΣΑΣ"), " ", fc("ẞ"), "\n";
my $t = "aaaaaaaaaaaaaaaaaaaaaaaab"; print "backtrack: ", ($t =~ /^(a|aa)*c/ ? "y" : "n"), "\n";
print "verbs: ", join(",", "aaab" =~ /a+(*PRUNE)b|a/g), " ", ("foobar" =~ /foo(*SKIP)(*FAIL)|bar/ ? $& : "-"), "\n";
my $x = "The year 1999 and 2026, also 42."; (my $y = $x) =~ s/(\d+)/<@{[$1 * 2]}>/g; print "$y\n";
$x =~ s/(?<=\s)(\d{4})(?=[,\s])/[$1]/g; print "$x\n"; my @w = split /(?<=,)\s*|\s+/, "a, b,c d"; print scalar(@w), ":@w\n";
my $str = "key=val;k2=v2;k3=v3"; my %h; while ($str =~ /\G(\w+)=(\w+);?/gc) { $h{$1} = $2 } print join(",", map {"$_>$h{$_}"} sort keys %h), " pos=", pos($str), "\n";
(my $tr = "hello world") =~ tr/a-y/b-z/; print "$tr ", ($tr =~ tr/a-z//), "\n"; print join(",", "a1b2c3" =~ /(?|([a-z])(\d)|(\d)([a-z]))/g), "\n";
my @long = map { "w$_" } 1..2000; my $alt = join "|", @long; my $big = qr/^(?:$alt)$/; print scalar(grep { /$big/ } qw(w1 w999 w2000 w2001 x)), " trie matches\n";
use re "eval"; my $pat = "(\\w)\\1"; print "dyn: ", join(",", "aabbcdde" =~ /$pat/g), "\n";
'; }
sc_sort_callbacks_xs() { P -e '
use strict; use warnings; use List::Util qw(first reduce sum0 max min shuffle uniq pairs pairmap any all none); use Scalar::Util qw(weaken blessed reftype looks_like_number dualvar refaddr);
my @r = map { [split / /] } grep { /record/ } do { open my $f, "<", "data.txt" or die; <$f> };
my @s = sort { $a->[2] cmp $b->[2] or $b->[1] <=> $a->[1] } @r; print "@{$s[0]}[1,2] | @{$s[-1]}[1,2]\n";
my @n = sort { $a <=> $b } map { $_ * 7919 % 10007 } 1..5000; print "$n[0] $n[2500] $n[-1]\n";
sub bylen { length($a) <=> length($b) || $a cmp $b } my @w = sort bylen qw(pear fig banana kiwi apple date); print "@w\n";
my @rev = reverse sort { lc($a) cmp lc($b) } qw(b A c D); print "@rev\n";
print first { $_ > 4500 } @n; print " ", reduce { $a * $b % 1000003 } 1..300; print " ", sum0(1..1000), " ", max(@n), " ", min(@n), "\n";
print join(",", uniq qw(a b a c b)), " ", join(";", pairmap { "$a=$b" } (x => 1, y => 2)), " ", (any { $_ == 3 } 1..5) ? "any" : "", " ", (all { $_ } 1, 0) ? "all" : "notall", "\n";
my $obj = bless {}, "Foo"; my $ref = $obj; weaken($ref); print blessed($obj), " ", reftype($obj), " ", looks_like_number("1e5") ? 1 : 0, " ", defined $ref ? "alive" : "gone"; undef $obj; print " ", defined $ref ? "alive" : "gone", "\n";
my %h = map { ("k$_" => $_ * $_) } 1..1000; my @top = (sort { $h{$b} <=> $h{$a} } keys %h)[0..2]; print "@top\n";
use Storable qw(freeze thaw dclone); { package Hook; sub new { bless { v => $_[1] }, $_[0] } sub STORABLE_freeze { my ($s) = @_; return ("v=" . $s->{v}) } sub STORABLE_thaw { my ($s, $c, $ser) = @_; ($s->{v}) = $ser =~ /v=(.*)/; $s->{thawed} = 1 } }
my $c = thaw(freeze([Hook->new(42), { deep => [1, [2, [3]]] }])); print ref($c->[0]), " $c->[0]{v} $c->[0]{thawed} $c->[1]{deep}[1][1][0]\n";
my $d = dclone({ a => [1..5] }); print scalar @{$d->{a}}, "\n";
'; }
sc_oo_tie_overload() { P -e '
use strict; use warnings;
package Counter { sub TIEHASH { bless { d => {}, n => 0 }, shift } sub FETCH { $_[0]{n}++; $_[0]{d}{$_[1]} } sub STORE { $_[0]{d}{$_[1]} = $_[2] }
  sub EXISTS { exists $_[0]{d}{$_[1]} } sub DELETE { delete $_[0]{d}{$_[1]} } sub FIRSTKEY { my @k = sort keys %{$_[0]{d}}; $k[0] } sub NEXTKEY { my @k = sort keys %{$_[0]{d}}; for my $i (0..$#k) { return $k[$i+1] if $k[$i] eq $_[1] } undef } }
tie my %t, "Counter"; $t{$_} = ord($_) for "a".."e"; my $sum = 0; $sum += $t{$_} for keys %t; print "tied sum $sum fetches ", tied(%t)->{n}, "\n";
package Vec2 { use overload "+" => sub { Vec2->new($_[0]{x} + $_[1]{x}, $_[0]{y} + $_[1]{y}) }, "*" => sub { ref $_[1] ? $_[0]{x}*$_[1]{x}+$_[0]{y}*$_[1]{y} : Vec2->new($_[0]{x}*$_[1], $_[0]{y}*$_[1]) },
  q("") => sub { "($_[0]{x}, $_[0]{y})" }, "==" => sub { "$_[0]" eq "$_[1]" }, "<=>" => sub { my ($a, $b, $sw) = @_; my $r = ($a*$a) <=> ($b*$b); $sw ? -$r : $r };
  sub new { my ($c, $x, $y) = @_; bless { x => $x, y => $y }, $c } }
my $v = Vec2->new(1, 2) + Vec2->new(3, 4); print "$v ", $v * 2, " ", $v * $v, " ", join(" ", sort { $a <=> $b } map { Vec2->new($_, -$_) } 3, 1, 2), "\n";
package Auto { our $AUTOLOAD; sub new { bless {}, shift } sub AUTOLOAD { my $n = $AUTOLOAD; $n =~ s/.*:://; return if $n eq "DESTROY"; "auto:$n(@_[1..$#_])" } }
my $a = Auto->new; print $a->hello(1, 2), " ", $a->can("hello") ? "can" : "cannot", " ", Auto->can("new") ? "can new" : "", "\n";
package D { my $n = 0; sub new { $n++; bless [], shift } sub DESTROY { $n--; print "DESTROY ", ref $_[0], " left $n\n" } } { my $x = D->new; my $y = D->new; } print "scope done\n";
package Base { sub hi { "Base::hi" } sub who { ref(shift) || "?" } } package Mid1 { our @ISA = ("Base"); } package Mid2 { our @ISA = ("Base"); sub hi { "Mid2::hi" } }
package Diamond { use mro "c3"; our @ISA = ("Mid1", "Mid2"); } print Diamond->hi, " ", join(",", @{mro::get_linear_isa("Diamond")}), " ", Diamond->can("who")->(bless {}, "Diamond"), "\n";
my @subs = map { my $i = $_; sub { $i * $_[0] } } 1..5; print join(",", map { $_->(10) } @subs), "\n";
my $code = "sub { my \$x = shift; \$x ** 2 + " . join("+", 1..10) . " }"; my $f = eval $code or die $@; print $f->(7), "\n";
eval { die { code => 42 } }; print "exception $@->{code}\n"; eval "1 +;"; print "syntax error caught: ", ($@ ? "yes" : "no"), "\n";
local $SIG{__WARN__} = sub { print "warn handler: $_[0]" }; warn "custom warning\n"; my $u; { no warnings; my $z = "$u"; } { use warnings; my $z = 1 + "3abc"; }
use feature qw(signatures state say); sub sig($x, $y = 10, @r) { "$x/$y/" . scalar @r } say sig(1), " ", sig(1, 2, 3, 4); sub ctr { state $n = 0; ++$n } ctr() for 1..4; say ctr();
'; }
sc_formats_pack_sprintf() { P -e '
use strict; use warnings;
my @recs = map { [ "item$_", $_ * 3.14159, "desc " x ($_ % 4 + 1) ] } 1..6; our ($name, $val, $desc);
format STDOUT_TOP =
Name       Value     Description
---------- --------- ---------------------
.
format STDOUT =
@<<<<<<<<< @##.#### ^<<<<<<<<<<<<<<<<<<<<
$name,     $val,     $desc
~~                   ^<<<<<<<<<<<<<<<<<<<<
                     $desc
.
for (@recs) { ($name, $val, $desc) = @$_; write; } $~ = "STDOUT"; $^ = "STDOUT_TOP";
printf "%s|%5d|%-5s|%05.1f|%x|%X|%o|%b|%e|%g|%G|%c|%%|%3\$s|%v02x|%*d|%-*d|\n", "s", 42, "ab", 3.14159, 255, 255, 8, 5, 1234.5, 0.0001234, 1e20, 65, "1.22.333", 6, 7, 4, 8;
my $p = pack("A3 n N v V c C s< l> q Q> f d Z* a4 H4 h4 B8 b8 w U0U*", "abc", 1, 2, 3, 4, -5, 250, -300, -70000, -2**40, 2**60, 1.5, 2.25, "zs", "ab", "a1f2", "1f2a", "10110011", "11001101", 300, 0x263A, 0x4e2d);
print length($p), " ", unpack("H*", $p), "\n"; my @u = unpack("A3 n N v V c C s< l> q Q> f d Z* a4 H4 h4 B8 b8 w U0U*", $p); print "@u\n";
print join(",", unpack("(A2)*", "aabbccdd")), " ", join(",", unpack("N/a* n/a*", pack("N/a* n/a*", "hello", "world"))), " ", unpack("%32C*", "checksum me"), "\n";
my @arr = (3, 1, 2); my $str = sprintf("%s", join "-", map { sprintf "%03d", $_ } sort @arr); print "$str ", sprintf("%.15g %.0f %.0f %s", 0.1 + 0.2, 2.5, 3.5, 1e100), " ", 10/3, " ", 2**64, " ", -7 % 3, " ", int(-7/2), "\n";
print "vec: ", join("", map { vec("\xA5\x5A", $_, 1) } 0..15), " ", sprintf("%vd", "1.2.3"), " ", sprintf("%s", v5.38.0 lt v5.40.0 ? "lt" : "ge"), "\n";
print lc("ÀÉ"), uc("straße"), ucfirst("élan"), " ", sprintf("%.3s|%5.2s|", "abcdef", "xyz"), " ", "abc" x 3, " ", join(",", ("a", "b") x 2), " ", scalar reverse("hello"), "\n";
'; }
sc_encode_io() { P -CS -e '
use strict; use warnings; use Encode qw(encode decode from_to find_encoding encodings);
open my $f, "<:encoding(UTF-8)", "utf8.txt" or die; my $t = <$f>; chomp $t; print length($t), " chars\n";
for my $e (qw(UTF-16LE UTF-16BE UTF-32 UTF-7 iso-8859-1 cp1252 koi8-r cp866 shiftjis euc-jp iso-2022-jp euc-kr big5 gb2312 gbk MacRoman cp437)) {
  my $b = eval { encode($e, $t, Encode::FB_PERLQQ) }; next unless defined $b; my $back = decode($e, $b); printf "%-11s %3d bytes %s\n", $e, length($b), substr(unpack("H*", $b), 0, 24); }
my $s = "caf\xe9"; from_to($s, "latin1", "utf-8"); print unpack("H*", $s), " ", find_encoding("latin1")->name, " ", scalar(grep { /jis/i } Encode->encodings(":all")), "\n";
open my $o, ">:encoding(UTF-16LE)", "out16.txt" or die; print $o "héllo\n"; close $o; print -s "out16.txt", "\n";
open my $r, "<:raw:encoding(UTF-16LE):crlf", "out16.txt" or die; my $l = <$r>; print "read back: $l";
use IO::Compress::Gzip qw(gzip $GzipError); use IO::Uncompress::Gunzip qw(gunzip); use Compress::Zlib;
my $in = join("", map { "line $_\n" } 1..5000); my $gz; gzip(\$in => \$gz, Minimal => 1) or die $GzipError; my $out; gunzip(\$gz => \$out); print length($gz), " ", $out eq $in ? "roundtrip" : "MISMATCH", "\n";
my $c = compress($in, 9); print length($c), " ", length(uncompress($c)), " ", crc32("abc"), " ", adler32("abc"), "\n";
use Digest::SHA qw(sha1_hex sha512_base64 hmac_sha256_hex); use Digest::MD5 qw(md5_hex); use MIME::Base64 qw(encode_base64 decode_base64); use MIME::QuotedPrint;
print sha1_hex($in), " ", substr(sha512_base64($in), 0, 20), " ", hmac_sha256_hex("data", "key"), " ", md5_hex($in), "\n"; print encode_qp("caf\xe9 = x\n"), encode_base64("\0\1\2\xff");
open my $fh, "+>", "rw.bin" or die; binmode $fh; print $fh pack("N*", 1..100); seek($fh, 40, 0); read($fh, my $buf, 8); print join(",", unpack("N*", $buf)), " ", tell($fh), "\n"; truncate($fh, 20); close $fh; print -s "rw.bin", "\n";
opendir(my $d, ".") or die; my @e = sort grep { !/^\./ } readdir $d; print "@e\n"; local $/ = \7; open my $rec, "<", "data.txt"; my $first = <$rec>; print "[$first]\n";
'; }
sc_bignum_posix_time() { P -e '
use strict; use warnings; use Math::BigInt; use Math::BigFloat; use bigint ();
my $f = Math::BigInt->new(1); $f *= $_ for 1..60; print "60! = $f\n"; print Math::BigInt->new(2)->bpow(256)->bstr, "\n";
print Math::BigFloat->new(2)->bsqrt(50), "\n"; print Math::BigInt->new("123456789012345678901234567890")->bmodpow(65537, "1000000007"), " ", Math::BigInt->new(1071)->bgcd(462), "\n";
use POSIX qw(floor ceil fmod strtol strftime mktime setlocale LC_ALL INT_MAX DBL_EPSILON :sys_wait_h);
print floor(-3.5), " ", ceil(-3.5), " ", fmod(10.5, 3), " ", join(",", strtol("ff", 16)), " ", INT_MAX, " ", DBL_EPSILON, "\n";
print strftime("%Y-%m-%d %H:%M:%S %j %a %b", gmtime(1767225600)), " ", strftime("%A %B", 0, 0, 0, 1, 6, 126), "\n";
print scalar(gmtime(86400 * 365.25 * 30)), " ", POSIX::strerror(2), " ", POSIX::isatty(0) ? "tty" : "notty", "\n";
use Time::Local qw(timegm); print timegm(0, 0, 0, 29, 1, 2024), "\n"; use Time::HiRes qw(time sleep); my $t0 = time; sleep(0.05); print time - $t0 >= 0.04 ? "hires ok\n" : "hires bad\n";
use List::Util qw(sum); use integer; print 7 / 2, " ", -7 / 2, "\n"; no integer; print 2**0.5, " ", atan2(1, 1) * 4, " ", exp(1), " ", log(10), " ", sqrt(-1 + 2), " ", abs(-3), " ", hex("ff"), " ", oct("0b101"), " ", oct("0x1f"), "\n";
srand(42); my @r = map { int(rand(1000)) } 1..5; print "rand(seed 42): @r\n";
'; }
sc_procs_signals() { P -e '
use strict; use warnings; $| = 1;
pipe(my $r, my $w) or die; my $pid = fork; if (!$pid) { close $r; print $w "child $_\n" for 1..3; exit 3 } close $w; print while <$r>; waitpid($pid, 0); print "child exit ", $? >> 8, "\n";
open(my $ps, "-|", "printf \"b\\na\\nc\\n\" | sort") or die; print "sorted: ", join("", <$ps>) =~ tr/\n/ /r, "\n"; close $ps;
open(my $to, "|-", "tr a-z A-Z") or die; print $to "piped to tr\n"; close $to;
my $out = `echo backticks; exit 5`; print "$out rc=", $? >> 8, "\n"; system("sh", "-c", "echo system list; exit 2"); print "system rc=", $? >> 8, "\n";
my $got = 0; local $SIG{USR1} = sub { $got++ }; kill USR1 => $$ for 1..3; select(undef, undef, undef, 0.1); print "USR1 x$got\n";
my $alarm = eval { local $SIG{ALRM} = sub { die "alarm\n" }; alarm 1; select(undef, undef, undef, 3); alarm 0; "no" } || $@; print "alarm: $alarm";
local $SIG{CHLD} = "DEFAULT"; my @kids = map { my $p = fork; if (!$p) { exit $_ } $p } 1..5; my %st; for (@kids) { waitpid($_, 0); $st{$? >> 8}++ } print "kids: ", join(",", sort keys %st), "\n";
use Socket; use IO::Handle; socketpair(my $a, my $b, AF_UNIX, SOCK_STREAM, PF_UNSPEC) or die; $a->autoflush(1); $b->autoflush(1); if (!fork) { close $a; my $l = <$b>; print $b uc($l); exit 0 } close $b; print $a "over socketpair\n"; print scalar <$a>; wait;
use IO::Socket::INET; my $srv = IO::Socket::INET->new(Listen => 5, LocalAddr => "127.0.0.1", LocalPort => 0, ReuseAddr => 1) or die; my $port = $srv->sockport;
if (!fork) { my $c = IO::Socket::INET->new(PeerAddr => "127.0.0.1", PeerPort => $port) or die; print $c "GET over tcp\n"; print "client got: ", scalar <$c>; exit 0 }
my $cl = $srv->accept; my $req = <$cl>; print $cl "echo: $req"; close $cl; wait; print "server done\n";
'; }
sc_threads() { P -e '
use strict; use warnings; use threads; use threads::shared; use Thread::Queue;
my $total :shared = 0; my @thr = map { threads->create(sub { my $n = shift; my $s = 0; $s += $_ for 1..$n * 10000; { lock($total); $total += $s } return $n * 2 }, $_) } 1..6;
my @ret = map { $_->join } @thr; print "returns @ret total $total\n";
my $q = Thread::Queue->new; my $res :shared = 0; my @w = map { threads->create(sub { while (defined(my $i = $q->dequeue)) { lock($res); $res += $i * $i } }) } 1..4;
$q->enqueue($_) for 1..1000; $q->end; $_->join for @w; print "queue sum $res\n";
my %h :shared; my @t2 = map { threads->create(sub { my $k = shift; lock(%h); $h{$k} = threads->tid > 0 ? "yes" : "no"; }, "k$_") } 1..5; $_->join for @t2; print join(",", map { "$_=$h{$_}" } sort keys %h), "\n";
my $thr = threads->create(sub { select(undef, undef, undef, 0.2); return "late" }); print "joined: ", $thr->join, " detached ok: ", (threads->create(sub { 1 })->detach ? 1 : 1), "\n"; select(undef, undef, undef, 0.1);
'; }
sc_debugger_re_debug() { printf 'my $x = 0;\nfor my $i (1..3) {\n  $x += $i;\n}\nprint "x=$x\\n";\n' > s.pl
  PERLDB_OPTS="NonStop=1 AutoTrace=1 LineInfo=trace.txt" P -d s.pl; sed 's/0x[0-9a-f]*/ADDR/g' trace.txt
  P -Mre=debug -e '"aXbXc" =~ /X(b|c)X/' 2>&1 | sed 's/0x[0-9a-f]*/ADDR/g' | head -40; P -MO=Deparse -e 'for (1..3) { print $_ * 2 if $_ % 2 }' 2>&1
  P -MO=Concise -e 'my $a = 1 + 2 * $ARGV[0]' 2>&1 | sed 's/0x[0-9a-f]*/ADDR/g' | head -20; P -c -e 'print "syntax ok"'; P -we 'my @a = (1); my $x = $a[5] + 1; print "warned\n"'; }
sc_modules_misc() { P -e '
use strict; use warnings; use Data::Dumper; $Data::Dumper::Sortkeys = 1; $Data::Dumper::Indent = 1; use JSON::PP; use Getopt::Long qw(GetOptionsFromArray); use Text::Wrap qw(wrap $columns);
use File::Spec; use File::Basename qw(fileparse); use File::Path qw(make_path remove_tree); use File::Find; use File::Copy qw(copy move); use Cwd qw(getcwd); use Text::Balanced qw(extract_bracketed);
use Hash::Util qw(lock_keys); use Tie::File; use Term::ANSIColor qw(colored); use Text::ParseWords qw(shellwords); use Unicode::Normalize qw(NFD NFC); use Unicode::UCD qw(charinfo); use Time::Piece;
my $j = JSON::PP->new->canonical->pretty; my $data = { n => 1, list => [1, "two", undef, \1, \0], nested => { "é" => [ { a => 1.5 } ] } }; my $txt = $j->encode($data); print $txt; print Dumper($j->decode($txt));
my @argv = qw(--name=bce -v -v --list a --list b rest); my %o = (v => 0); GetOptionsFromArray(\@argv, \%o, "name=s", "v+", "list=s@") or die; print "opts: $o{name} $o{v} @{$o{list}} | @argv\n";
$columns = 30; print wrap("> ", "  ", "the quick brown fox jumps over the lazy dog " x 3), "\n"; my ($n, $d, $s) = fileparse("/a/b/c.tar.gz", qr/\.[^.]*/); print "$n $d $s ", File::Spec->catfile("x", "y", "z.txt"), "\n";
make_path("t/a/b", "t/c"); open my $f, ">", "t/a/b/f.txt" or die; print $f "f\n"; close $f; copy("t/a/b/f.txt", "t/c/g.txt") or die; my @found; find(sub { push @found, $File::Find::name if -f }, "t"); print join(",", sort @found), "\n"; remove_tree("t");
my ($ext, $rem) = extract_bracketed("(a (b) c) tail", "()"); print "[$ext][$rem]\n"; my %lk = (a => 1); lock_keys(%lk); eval { $lk{b} = 2 }; print "locked: ", ($@ ? "died" : "ok"), "\n";
tie my @lines, "Tie::File", "data.txt" or die; print scalar(@lines), " $lines[1499]\n"; untie @lines; print colored("red", "red"), "\n"; print join("|", shellwords(q{a "b c" d\ e "f\"g"})), "\n";
print length(NFD("é")), length(NFC("e\x{301}")), " ", charinfo(0x263A)->{name}, "\n"; my $tp = Time::Piece->strptime("2026-12-25 10:20:30", "%Y-%m-%d %H:%M:%S"); print $tp->strftime("%A %d %B %Y"), " ", $tp->julian_day, "\n";
'; }
