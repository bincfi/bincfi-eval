# SPDX-License-Identifier: BSD-2-Clause
# cover/tshark.sh -- Wireshark 4.2 tshark and friends (libwireshark: ~3000 dissectors, epan plugins loaded with
# dlopen, Lua 5.2, GnuTLS, PCRE2, glib). Heavy: libwireshark has 19 MB of code. Not in binCFI's suite.
# Synthetic captures (cover/srv/mkpcap.py) through full dissection (-V, PDML, JSON, EK), field extraction,
# display filters (including regex `matches`), statistics taps, stream following, two-pass analysis, a Lua
# post-dissector and tap, and editcap/mergecap/capinfos/text2pcap/reordercap.
CV_PROGS=(/usr/bin/tshark /usr/bin/editcap /usr/bin/mergecap /usr/bin/capinfos /usr/bin/text2pcap /usr/bin/reordercap)
CV_MANIFESTS=("/usr/lib/x86_64-linux-gnu/wireshark/plugins/4.2/*/*.so")
CV_TIMEOUT=900
cv_setup() { python3 -I "$CV_ROOT/cover/srv/mkpcap.py" . && mkdir -p cfg
  cat > post.lua <<'EOF'
local p = Proto("bcepost", "bce post-dissector")
local f_len = ProtoField.uint32("bcepost.len", "Frame length")
p.fields = { f_len }
local ip_src = Field.new("ip.src")
function p.dissector(tvb, pinfo, tree)
  local t = tree:add(p, "bce post")
  t:add(f_len, tvb:len())
  local s = ip_src()
  if s then t:append_text(" from " .. tostring(s)) end
end
register_postdissector(p)
local counts = {}
local tap = Listener.new("frame")
function tap.packet(pinfo, tvb) local k = tostring(pinfo.cols.protocol); counts[k] = (counts[k] or 0) + 1 end
function tap.draw() local ks = {} for k in pairs(counts) do ks[#ks + 1] = k end table.sort(ks) for _, k in ipairs(ks) do print("lua tap", k, counts[k]) end end
EOF
  printf '2026-01-01 00:00:00.250000\n0000  02 00 00 00 00 02 02 00 00 00 00 01 08 00 45 00\n0010  00 1c 00 01 40 00 40 11 00 00 c0 a8 01 0a c0 a8\n0020  01 14 30 39 00 35 00 08 00 00\n' > hex.txt; }
export XDG_CONFIG_HOME=$PWD/cfg WIRESHARK_CONFIG_DIR=$PWD/cfg
T() { x tshark -n -o gui.column.format:'"No.","%m","Time","%t","Source","%s","Destination","%d","Protocol","%p","Length","%L","Info","%i"' "$@" 2>&1 | grep -v -E '^Running as user|tshark: Lua: Error during loading'; echo "[rc=${PIPESTATUS[0]}]"; }
sc_dissect_views() { T -r mixed.pcap; T -r mixed.pcap -V | md5sum; T -r mixed.pcap -V -Y 'http || dns || tls.handshake' | grep -E '^\s+(Hypertext|Domain Name|Transport Layer|Server Name|Answers|Queries)' | sort | uniq -c
  T -r mixed.pcap -T pdml | grep -c '<field'; T -r mixed.pcap -T json -j 'dns http' | md5sum; T -r mixed.pcap -T ek -c 5 | wc -l; T -r mixed.pcap -x -c 3 | md5sum; T -r mixed.pcap -O sip,snmp -V | grep -c -E 'sip\.|SNMP|Method|community' ; }
sc_fields_filters() { T -r mixed.pcap -T fields -E header=y -E separator=, -e frame.number -e ip.src -e ip.dst -e _ws.col.Protocol -e tcp.stream -e udp.dstport
  T -r mixed.pcap -Y 'http.request.method == "GET" && http.host contains "example"' -T fields -e http.request.full_uri -e http.user_agent -e http.cookie
  T -r mixed.pcap -Y 'dns.qry.name matches "^w+\.ex[a-z]+"' -T fields -e dns.qry.name -e dns.a -e dns.aaaa -e dns.cname; T -r mixed.pcap -Y 'tls.handshake.extensions_server_name' -T fields -e tls.handshake.extensions_server_name -e tls.handshake.extensions_alpn_str -e tls.handshake.ciphersuite
  T -r mixed.pcap -Y 'tcp.analysis.retransmission' -T fields -e frame.number -e tcp.seq; T -r mixed.pcap -Y 'ip.flags.mf == 1 || ip.frag_offset > 0' -T fields -e frame.number -e ip.reassembled_in
  T -r mixed.pcap -Y 'vlan.id == 42' -T fields -e snmp.community -e snmp.name; T -r mixed.pcap -Y 'not (tcp or udp) and !arp' -T fields -e frame.protocols; T -r mixed.pcap -Y 'frame.len > 1000 || bad syntax ((' ; T -r dns.pcap -Y 'dns.flags.response == 0 && dns.qry.type in {28 15}' | wc -l; }
sc_stats_follow() { local z; for z in io,phs conv,tcp conv,udp endpoints,ip http,tree dns,tree ptype,tree "io,stat,0.01" expert proto,colinfo,http.host,http.host; do T -r mixed.pcap -q -z "$z" | grep -v -E '^(=+|Filter:|Interval:)'; done
  T -r dns.pcap -q -z dns,tree | grep -E 'Total Packets|Query Type|A \(|AAAA|MX|TXT' | head -10; T -r dns.pcap -q -z dns_qr,tree 2>&1 | head -12; T -r mixed.pcap -q -z follow,tcp,ascii,0; T -r mixed.pcap -q -z follow,tcp,hex,0 | md5sum; T -r mixed.pcap -q -z follow,udp,ascii,3 | head -8; }
sc_twopass_lua_prefs() { T -r mixed.pcap -2 -R 'tcp' -T fields -e frame.number -e tcp.analysis.acks_frame -e tcp.time_relative; T -r mixed.pcap -X lua_script:post.lua -T fields -e bcepost.len -c 8; T -r mixed.pcap -X lua_script:post.lua -q
  T -r mixed.pcap -d udp.port==4001,dns -c 30 -T fields -e frame.number -e dns.id | tail -3; T -r mixed.pcap -o tcp.relative_sequence_numbers:FALSE -T fields -e tcp.seq -c 8 -Y tcp; T -r mixed.pcap --disable-protocol http -Y tcp.port==80 -T fields -e frame.protocols | sort -u
  T -G fields | wc -l | awk '{print ($1 > 100000)}'; T -G protocols | wc -l | awk '{print ($1 > 1000)}'; T -G decodes | head -2; T -L -i lo 2>&1 | head -1; T -v | head -1; T -r nonexistent.pcap; }
sc_capture_tools() { C() { x "$@" 2>&1; echo "[rc=$?]"; }
  C capinfos mixed.pcap | grep -v -E 'File name|SHA|RIPEMD|SHA1|File size'; C capinfos -T -m -r dns.pcap; C editcap -c 10 mixed.pcap split.pcap; ls split* | sort; C editcap -F pcapng -d mixed.pcap dedup.pcapng; C capinfos -c -t dedup.pcapng
  C editcap -A "2026-01-01 00:00:00.010" -B "2026-01-01 00:00:00.030" mixed.pcap win.pcap; C capinfos -c win.pcap | tail -1; C editcap -r mixed.pcap sel.pcap 1-5 20; C capinfos -c sel.pcap | tail -1; C editcap -s 60 -t 3600 mixed.pcap snap.pcap; C capinfos -l -u snap.pcap | tail -2
  C mergecap -w merged.pcap mixed.pcap dns.pcap; C capinfos -c merged.pcap | tail -1; C mergecap -a -F pcapng -w app.pcapng split*; C capinfos -c app.pcapng | tail -1; C reordercap merged.pcap reord.pcap | tail -1
  C text2pcap -q -t '%Y-%m-%d %H:%M:%S.' hex.txt t2p.pcap; C text2pcap -q -t '%Y-%m-%d %H:%M:%S.' -e 0x0800 -i 17 -u 1000,2000 hex.txt t2u.pcap; T -r t2p.pcap -T fields -e frame.protocols -e udp.dstport; C capinfos -c -E t2u.pcap | tail -2; }
