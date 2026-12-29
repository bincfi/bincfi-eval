# SPDX-License-Identifier: BSD-2-Clause
# cover/wireshark.sh -- Wireshark 4.2.2 (Qt 6 GUI; libwireshark's dissectors, its epan/codecs/wiretap plugins).
# Bin-CFI's paper (Figure 7) ran Wireshark 1.6.2: "capture packets on LAN for 20 minutes". tshark (cover/tshark.sh)
# covers the dissection engine from the command line; these run the GUI on a private X display:
#   live_capture: the paper's experiment. Wireshark captures on every interface ("any": this machine's LAN
#     traffic, and HTTP requests the scenario makes to the test server meanwhile) for CV_WS_SECONDS (default 60;
#     the paper's 20 minutes: CV_WS_SECONDS=1200 bce cover <v> wireshark/live_capture), showing packets as they
#     arrive, then writes them to a file. Capturing needs dumpcap's capabilities, granted to the wireshark group:
#     Wireshark runs with that group (sudo setpriv: as this user, group wireshark, for that one process; no
#     change to the system), and skips if sudo needs a password. dumpcap has file capabilities, so binCFI never
#     runs it through its loader (that would drop them): it runs unprotected, reported in a WARNING, by design.
#     Live traffic differs from run to run: the scenario compares what must hold (packets captured, the test
#     requests among them, decoded by the original tshark), and deletes the capture (it holds real traffic).
#   open_filter_follow, statistics, save_as: a capture file (cover/srv/mkpcap.py) opened, filtered, a TCP stream
#     followed, statistics windows (-z: expert information, I/O graph, SIP, DHCP), Save As through Qt's file dialog (pcap); screens compared once settled.
CV_PROGS=(/usr/bin/wireshark)
CV_MANIFESTS=("/usr/lib/x86_64-linux-gnu/wireshark/plugins/4.2/*/*.so" "/usr/lib/x86_64-linux-gnu/qt6/plugins/platforms/*.so"
              "/usr/lib/x86_64-linux-gnu/qt6/plugins/imageformats/*.so" "/usr/lib/x86_64-linux-gnu/qt6/plugins/platforminputcontexts/*.so"
              "/usr/lib/x86_64-linux-gnu/qt6/plugins/xcbglintegrations/*.so" "/usr/lib/x86_64-linux-gnu/qt6/plugins/iconengines/*.so"
              "/usr/lib/x86_64-linux-gnu/qt6/plugins/tls/*.so" "/usr/lib/x86_64-linux-gnu/qt6/plugins/multimedia/*.so")
CV_NEEDS=(http)
CV_TIMEOUT=$(( ${CV_WS_SECONDS:-60} + 300 ))
CV_FILTER='s/\(([a-z-]+):[0-9]+\)/(\1:PID)/g; s/[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{3,6}/TIME/g'

cv_setup() { python3 -I "$CV_ROOT/cover/srv/mkpcap.py" "$PWD"; ls *.pcap; }
ws_start() { x wireshark -n "$@" 2> ws.err & WP=$!; WW=$(cv_winc wireshark 60) || return 1; sleep 3; xdotool windowfocus --sync "$WW"; }
ws_quit() { xdotool windowfocus --sync "$WW"; cv_key ctrl+q; cv_exit "$WP" 30; ws_err; }
ws_err() { sed -E "$CV_FILTER" ws.err 2> /dev/null | grep -v -E '^ \*\* \(wireshark:PID\) TIME \[(Capture|Main|GUI) (MESSAGE|INFO)\]|nested process_specified_records' | head -20; rm -f ws.err; }

sc_open_filter_follow() {   # open, filter http || dns, walk the list, follow the TCP stream
  cv_gui || return
  ws_start -r mixed.pcap || return
  cv_shot opened "$WW"
  cv_key ctrl+slash; cv_type 'http || dns'; cv_key Return; sleep 1; cv_shot filtered "$WW"
  cv_key ctrl+slash ctrl+a; cv_type 'tcp.port == 80'; cv_key Return; sleep 1
  xdotool mousemove --window "$WW" 300 140 click 1; sleep 0.5
  cv_key ctrl+alt+shift+t; local F; F=$(cv_win 'Follow TCP Stream' 20) && { cv_shot follow "$F"; cv_key Escape; cv_nowin 'Follow TCP Stream'; }
  ws_quit
}
sc_statistics() {   # statistics windows opened from the command line (-z): expert information, I/O graph, SIP, DHCP
  cv_gui || return
  ws_start -r mixed.pcap -z expert -z io,stat -z sip,stat -z dhcp,stat || return
  sleep 2; local w; for w in 'Expert Information' 'I/O Graphs' 'SIP Statistics' 'DHCP \(BOOTP\) Statistics'; do
    local id; id=$(cv_win "$w" 20) && cv_shot "stat-${w%% *}" "$id"; done
  ws_quit
}
sc_save_as() {   # Save As (pcapng) through Qt's file dialog; the saved file read back by the original tshark
  cv_gui || return
  ws_start -r mixed.pcap || return
  cv_key ctrl+shift+s; local D; D=$(cv_win 'Save Capture File As' 20) || return   # (titles match case-blind)
  cv_key ctrl+a; cv_type "$PWD/saved.pcap"; cv_key Return; cv_nowin 'Save Capture File As' 20; sleep 1
  step "window: $(cv_title "$WW")"
  ws_quit
  tshark -n -r saved.pcap -T fields -e frame.number -e frame.protocols -e frame.len 2> /dev/null | head -40
}
sc_live_capture() {   # the paper's experiment: capture on every interface for CV_WS_SECONDS, live display, then save
  local secs=${CV_WS_SECONDS:-60} g; g=$(getent group wireshark | cut -d: -f3)
  [ -n "$g" ] && sudo -n true 2> /dev/null && command -v setpriv > /dev/null || cv_skip "needs the wireshark group and sudo without a password"
  cv_gui || return
  CV_N=$((CV_N + 1)); local cmd; cmd="$(xq wireshark) -n -k -i any -a duration:$secs -w $(printf %q "$PWD/live.pcapng")"
  sudo -n setpriv --reuid="$(id -u)" --regid="$g" --init-groups -- env -i PATH="$PATH" HOME="$HOME" TZ=UTC LANG=C.UTF-8 \
    DISPLAY="$DISPLAY" DBUS_SESSION_BUS_ADDRESS="$DBUS_SESSION_BUS_ADDRESS" XDG_RUNTIME_DIR="$XDG_RUNTIME_DIR" QT_QPA_PLATFORM=xcb \
    QT_ACCESSIBILITY=0 BINCFI_UNINSTRUMENTED="$BINCFI_UNINSTRUMENTED" ${BINCFI_SYSLOG:+BINCFI_SYSLOG="$BINCFI_SYSLOG"} \
    ${BINCFI_LOG:+BINCFI_LOG="$BINCFI_LOG"} sh -c "$cmd" 2> ws.err & local WP=$! t0=$SECONDS
  local WW; WW=$(cv_winc wireshark 60) || return
  # -k starts capturing at launch, before the window shows (later under protection): the test requests are timed
  # from the launch and end 15 s before the capture does, so every one is in it; 20 of them, spread over the time
  # (every 5 s at least; 9 in the default 60 s)
  local i n=0 step=$(( (secs - 15) / 20 )); [ $step -lt 5 ] && step=5
  for i in $(seq 1 20); do local due=$((t0 + i * step)); [ $due -gt $((t0 + secs - 15)) ] && break
    while [ $SECONDS -lt $due ]; do sleep 0.5; done; n=$((n + 1)); curl -s -o /dev/null "$CV_HTTP/page2.html?bce-marker-$n"; done
  while [ $SECONDS -lt $((t0 + secs + 3)) ]; do sleep 1; done
  local s=-1; for i in $(seq 120); do [ -s live.pcapng ] && [ "$(stat -c %s live.pcapng)" = "$s" ] && break; s=$(stat -c %s live.pcapng 2> /dev/null || echo -1); sleep 1; done
  sleep 2; xdotool windowfocus --sync "$WW"; step "window: $(cv_title "$WW" | sed -E 's/[0-9]+/N/g')"
  cv_key ctrl+q; local rc; for i in $(seq 300); do kill -0 $WP 2> /dev/null || break; sleep 0.1; done; wait $WP; rc=$?
  echo "$CV_N wireshark(live) $rc" >> "$CV_RCLOG"
  local pk; pk=$(capinfos -c -M live.pcapng 2> /dev/null | awk '/Number of packets/{print $NF}')
  echo "packets captured: $([ "${pk:-0}" -gt "$n" ] 2> /dev/null && echo "more than the $n test requests" || echo "${pk:-none}")"
  echo "test requests seen: $(tshark -n -r live.pcapng -Y 'http.request.uri contains "bce-marker"' -T fields -e http.request.uri 2> /dev/null | sort -u | wc -l) of $n"
  echo "protocols: $(tshark -n -r live.pcapng -T fields -e frame.protocols -Y 'http.request.uri contains "bce-marker"' 2> /dev/null | sort -u | tr '\n' ' ')"
  rm -f live.pcapng; ws_err
}
