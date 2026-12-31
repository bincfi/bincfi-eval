# SPDX-License-Identifier: BSD-2-Clause
# lib/cover-rt.sh -- runs one coverage scenario (or an app's cv_setup):  bash lib/cover-rt.sh <cover/app.sh> <function>
# Started by lib/cover.sh with: CV_SIDE (orig|cfi|orig2|setup) CV_W (scratch with work/ home/ tmp/) CV_LDR CV_STORE
# CV_RCLOG CV_SRVERR CV_LDDEBUG (orig only) CV_FX (fixtures) CV_HTTP CV_HTTPS CV_ROOT. Helpers for scenarios:
#   x PROG ARGS...    run PROG protected (cfi side) or original; its exit code goes to the compared step log
#   xb PROG ARGS...   same, in the background (servers); stderr to a file scanned for binCFI lines; echo $! after
#   cv_wait_port P    wait until something listens on 127.0.0.1:P;  cv_skip REASON: the scenario cannot run here
#   xpty PROG ARGS    on a pseudo-terminal (CV_PTY_IN: keystrokes); xq PROG: the command line for sh -c; o PROG: original
#   cv_wait_file F    wait until F exists and is not empty
#   cv_broken WHY     a step the scenario depends on failed: on the original run the verdict is BROKEN, not two equal failures
# Everything else a scenario runs (cat, sort, a client talking to a protected server, ...) is the original.
set +e
if [ "$CV_SIDE" = setup ]; then cd "$CV_SETUP_DIR" || exit 99; H=$CV_W/home.setup; mkdir -p "$H" "$CV_W/tmp.setup"
  export HOME=$H TMPDIR=$CV_W/tmp.setup
else cd "$CV_W/work" || exit 99; export HOME=$CV_W/home TMPDIR=$CV_W/tmp; fi
export TZ=UTC LANG=C.UTF-8 LC_ALL=C.UTF-8 SOURCE_DATE_EPOCH=1767225600 TERM=dumb COLUMNS=100 LINES=40
export PATH=/usr/bin:/bin:/usr/sbin:/sbin BINCFI_UNINSTRUMENTED=${BINCFI_UNINSTRUMENTED:-deny}
unset QT_QPA_PLATFORMTHEME KDE_SESSION_VERSION XDG_CURRENT_DESKTOP LD_LIBRARY_PATH LD_PRELOAD PYTHONPATH PYTHONHOME PERL5LIB PERL5OPT BINCFI_STORE MAKEFLAGS MAKELEVEL MFLAGS \
      GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE SSH_AUTH_SOCK SSH_AGENT_PID DISPLAY WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS \
      VSCODE_IPC_HOOK_CLI GPG_AGENT_INFO http_proxy https_proxy HTTP_PROXY HTTPS_PROXY no_proxy NO_PROXY OLDPWD BINCFI_LOG \
      BINCFI_SYSLOG XDG_RUNTIME_DIR XDG_SESSION_TYPE QT_QPA_PLATFORM GDK_BACKEND PULSE_SERVER \
      XDG_CONFIG_HOME XDG_DATA_HOME XDG_CACHE_HOME XDG_STATE_HOME
# (the XDG_*_HOME: under the scenario's HOME, where cv_gui writes the GTK and Qt settings; GitHub's runner sets
# XDG_CONFIG_HOME, and with it the text cursor blinked into lyx's screenshot, original against original too)
[ -n "$CV_BLOG" ] && export BINCFI_LOG=$CV_BLOG   # the engine's diagnostic run: loader messages to a file
[ -n "$CV_SYSLOG" ] && export BINCFI_SYSLOG=$CV_SYSLOG   # protected runs: the loader's syslog notes to the harness
CV_N=0
_cv_path() { if [[ $1 == */* ]]; then echo "$1"; else type -P "$1"; fi; }
# the protected command for program $1: the loader runs an ELF program; a #! script is started the way the kernel
# starts it (loader interpreter [one argument] script ...), since `bincfi run script` hands the script itself to the
# loader, which refuses it (invalid ELF header; reported as a binCFI gap). Sets the array CV_CMD.
_cv_prot() { local p=$1 l=; CV_CMD=("$CV_LDR" "$p")
  if [ "$(head -c 2 "$p" 2> /dev/null)" = '#!' ]; then
    IFS= read -r l < "$p"; l=${l#\#!}; l=${l#"${l%%[! ]*}"}; local i=${l%% *} a=; [ "$i" != "$l" ] && a=${l#* }; a=${a#"${a%%[! ]*}"}; a=${a%"${a##*[! ]}"}
    CV_CMD=("$CV_LDR" "$i"); [ -n "$a" ] && CV_CMD+=("$a"); CV_CMD+=("$p"); fi; }
x() {
  local p; p=$(_cv_path "$1") || { echo "x: $1: not found" >&2; return 127; }; shift
  CV_N=$((CV_N + 1)); local rc
  case $CV_SIDE in
    cfi)  _cv_prot "$p"; if [ -n "$CV_LDDEBUG" ]; then LD_DEBUG=files LD_DEBUG_OUTPUT=$CV_LDDEBUG BINCFI_STORE=$CV_STORE "${CV_CMD[@]}" "$@"; rc=$?   # triage run only
          else BINCFI_STORE=$CV_STORE "${CV_CMD[@]}" "$@"; rc=$?; fi ;;
    orig) if [ -n "$CV_LDDEBUG" ]; then LD_DEBUG=files LD_DEBUG_OUTPUT=$CV_LDDEBUG "$p" "$@"; rc=$?; else "$p" "$@"; rc=$?; fi ;;
    *)    "$p" "$@"; rc=$? ;;
  esac
  echo "$CV_N ${p##*/} $rc" >> "$CV_RCLOG"; return $rc
}
xb() {
  local p; p=$(_cv_path "$1") || { echo "xb: $1: not found" >&2; return 127; }; shift
  case $CV_SIDE in
    cfi)  _cv_prot "$p"; if [ -n "$CV_LDDEBUG" ]; then LD_DEBUG=files LD_DEBUG_OUTPUT=$CV_LDDEBUG BINCFI_STORE=$CV_STORE "${CV_CMD[@]}" "$@" 2>> "$CV_SRVERR" &
          else BINCFI_STORE=$CV_STORE "${CV_CMD[@]}" "$@" 2>> "$CV_SRVERR" & fi ;;
    *)    "$p" "$@" 2>> "$CV_SRVERR" & ;;     # no LD_DEBUG census for servers (sandboxed children die writing it)
  esac
}
o() { "$@"; }   # PROG ARGS: runs the original, explicitly (for helpers that take x or o as a parameter)
xq() {   # PROG -> the shell-quoted command that runs PROG on this side (for script -c, sh -c, make, git config ...)
  local p; p=$(_cv_path "$1") || return 127
  if [ "$CV_SIDE" = cfi ]; then _cv_prot "$p"; printf 'env BINCFI_STORE=%q' "$CV_STORE"
    [ -n "$CV_LDDEBUG" ] && printf ' LD_DEBUG=files LD_DEBUG_OUTPUT=%q' "$CV_LDDEBUG"; printf ' %q' "${CV_CMD[@]}"; else printf '%q' "$p"; fi; }
xpty() { # PROG ARGS... -> run PROG on a pseudo-terminal (script -q), screen output discarded; exit code recorded.
         # CV_PTY_IN=FILE: keystrokes typed into the terminal (default: none)
  local p; p=$(_cv_path "$1") || return 127; shift; local cmd a; cmd=$(xq "$p"); for a in "$@"; do cmd+=" $(printf '%q' "$a")"; done
  CV_N=$((CV_N + 1)); script -q -e -c "stty cols 100 rows 40 2>/dev/null; $cmd" /dev/null > /dev/null 2> "$CV_W/pty.err" < "${CV_PTY_IN:-/dev/null}"; local rc=$?
  grep -a "binCFI: " "$CV_W/pty.err" >> "$CV_SRVERR"; echo "$CV_N ${p##*/}(pty) $rc" >> "$CV_RCLOG"; return $rc; }
cv_skip() { echo "$*" > "$CV_W/skip"; exit 77; }
# a port is ready once something listens on it: asked of the kernel (ss), never by connecting, which would use up
# a server's accept (openssl s_server -naccept 1) and leave a stray connection in its log
cv_wait_port() { local i; for i in $(seq 1 ${2:-300}); do ss -Hltn "sport = :$1" 2> /dev/null | grep -q . && return 0; sleep 0.1; done
                 echo "cv_wait_port: $1 not listening" >&2; return 1; }
cv_wait_file() { local i; for i in $(seq 1 ${2:-300}); do { [ -s "$1" ] || [ -S "$1" ]; } && return 0; sleep 0.1; done; echo "cv_wait_file: no $1" >&2; return 1; }
cv_broken() { echo "cv_broken: $*" >&2; }
cv_port() { echo "$CV_PORT"; }   # one free port per scenario, the same in both runs (also CV_PORT2)
cv_stop() { local p; for p in "$@"; do kill "$p" 2> /dev/null; done; for p in "$@"; do wait "$p" 2> /dev/null; done; return 0; }
step() { printf -- '--- %s\n' "$*"; }
# ---------- desktop programs (cover/{gedit,evince,okular,gimp,lyx,wireshark}.sh) ----------
# cv_gui [WxH]: a private X display and a D-Bus session bus for this run, both original programs in the scenario's
# process group (killed with it). Xvfb listens on an abstract socket only (WSL mounts /tmp/.X11-unix read-only for
# WSLg) on the first free display from :140 up, never WSLg's :0; no window manager, so a new window gets the
# keyboard only through cv_win/cv_winc. GTK and Qt settings that make screens repeatable: no cursor blink, no
# animations, GSettings in memory, OpenGL on (CV_GL=off: off). Exports DISPLAY, DBUS_SESSION_BUS_ADDRESS, XDG_RUNTIME_DIR.
cv_gui() {
  local n g=${1:-1280x1024} i
  for n in $(seq 140 399); do
    # a display is taken while its lock names a live process; a lock of ours left by an Xvfb killed with its
    # scenario's process group (SIGKILL: no clean-up) is reclaimed
    if [ -e "/tmp/.X$n-lock" ]; then kill -0 "$(tr -d ' ' < "/tmp/.X$n-lock" 2> /dev/null)" 2> /dev/null && continue
      [ -O "/tmp/.X$n-lock" ] && rm -f "/tmp/.X$n-lock"; [ -e "/tmp/.X$n-lock" ] && continue; fi
    Xvfb ":$n" -screen 0 "${g}x24" -nolisten tcp -nolisten unix -noreset 2> "$CV_W/xvfb.err" & CV_XVFB=$!
    for i in $(seq 100); do xdpyinfo -display ":$n" > /dev/null 2>&1 && break; kill -0 $CV_XVFB 2> /dev/null || break; sleep 0.05; done
    xdpyinfo -display ":$n" > /dev/null 2>&1 && break; kill $CV_XVFB 2> /dev/null; CV_XVFB=; done   # (taken meanwhile: next)
  [ -n "$CV_XVFB" ] || { echo "cv_gui: no X display" >&2; return 1; }
  trap 'kill $CV_XVFB 2> /dev/null; wait $CV_XVFB 2> /dev/null' EXIT   # Xvfb removes its lock when it stops
  export DISPLAY=:$n XDG_RUNTIME_DIR=$CV_W/run NO_AT_BRIDGE=1 GDK_BACKEND=x11 QT_QPA_PLATFORM=xcb GSETTINGS_BACKEND=memory \
         QT_ACCESSIBILITY=0 XDG_SESSION_TYPE=x11
  # OpenGL as deployed: GTK 3 and Qt on X11 load Mesa's GLX driver at startup (libgallium, which links libLLVM 20:
  # its rewrite peaks near 18 GB, resident plus swap; see results/paper-apps.md). CV_GL=off keeps Mesa out
  # (GDK_GL=disable, QT_XCB_GL_INTEGRATION=none; both runs alike), for a machine that cannot rewrite libLLVM
  [ "${CV_GL:-on}" = off ] && export GDK_GL=disable QT_XCB_GL_INTEGRATION=none
  mkdir -p "$XDG_RUNTIME_DIR" "$HOME/.config/gtk-3.0"; chmod 700 "$XDG_RUNTIME_DIR"
  printf '[Settings]\ngtk-cursor-blink=false\ngtk-enable-animations=false\ngtk-recent-files-enabled=false\n' > "$HOME/.config/gtk-3.0/settings.ini"
  printf 'gtk-cursor-blink = 0\ngtk-enable-animations = 0\n' > "$HOME/.gtkrc-2.0"
  # Qt 5's own KDE theme (QT_QPA_PLATFORMTHEME=kde, reading ~/.config/kdeglobals with KDE_SESSION_VERSION=5) is the
  # one that takes a cursor flash time: CursorBlinkRate=0, or a text cursor blinks into the screenshots
  export QT_QPA_PLATFORMTHEME=kde KDE_SESSION_VERSION=5
  printf '[KDE]\nAnimationDurationFactor=0\nCursorBlinkRate=0\n[General]\nwidgetStyle=Fusion\n' > "$HOME/.config/kdeglobals"
  dbus-daemon --session --nofork --nopidfile --address="unix:path=$CV_W/run/bus" --print-address=3 3> "$CV_W/run/bus.addr" 2> /dev/null &
  for i in $(seq 100); do [ -s "$CV_W/run/bus.addr" ] && break; sleep 0.05; done
  export DBUS_SESSION_BUS_ADDRESS=$(head -1 "$CV_W/run/bus.addr")
}
# cv_win REGEX [SECONDS]: wait for a visible window whose title matches, give it the keyboard, print its id.
# cv_winc CLASS [SECONDS]: the same by window class (titles with an em dash do not match in every locale).
_cv_win() { local how=$1 re=$2 t=${3:-30} i w; for i in $(seq $((t * 10))); do w=$(xdotool search --onlyvisible $how "$re" 2> /dev/null | tail -1)
    [ -n "$w" ] && { xdotool windowfocus --sync "$w" 2> /dev/null; echo "$w"; return 0; }; sleep 0.1; done
  echo "cv_win: no window $re" >&2; return 1; }
cv_win() { _cv_win --name "$@"; }
cv_winc() { _cv_win --class "$@"; }
cv_nowin() { local i; for i in $(seq $((${2:-30} * 10))); do xdotool search --onlyvisible --name "$1" > /dev/null 2>&1 || return 0; sleep 0.1; done
  echo "cv_nowin: window $1 still open" >&2; return 1; }   # REGEX [SECONDS]: wait until no such window is left
cv_key() { xdotool key --delay 120 "$@"; sleep 0.4; }            # KEY...: to the window that has the keyboard
cv_type() { xdotool type --delay 25 "$1"; sleep 0.3; }            # TEXT (no newlines: send Return with cv_key)
cv_title() { xdotool getwindowname "$1" 2> /dev/null; }           # WINDOW -> its title
# cv_shot NAME [WINDOW]: a screenshot once the screen has settled (two equal captures in a row, up to 20 s), as
# NAME.png in the work directory (no time chunks: the same screen gives the same file); prints its pixel hash
cv_shot() { local w=${2:-root} i a= b=; for i in $(seq 40); do
    import -silent -window "$w" -define png:exclude-chunks=date,time,tIME "$CV_W/shot.png" 2> /dev/null
    b=$(identify -format '%#' "$CV_W/shot.png" 2> /dev/null); [ -n "$b" ] && [ "$a" = "$b" ] && break; a=$b; sleep 0.5; done
  mv "$CV_W/shot.png" "$1.png"; echo "screen $1: ${b:0:16}"; }
cv_pix() { local f; for f in "$@"; do echo "$f: $(identify -format '%m %wx%h' "$f" 2> /dev/null | head -1) pixels ${f:+$(identify -format '%#' "$f" 2> /dev/null | head -1 | cut -c1-16)}"; done; }
# cv_exit PID [SECONDS]: wait for a GUI program started with `x PROG ... &` to exit (its exit code goes to the step
# log); one that is still running is killed and reported
cv_exit() { local i; for i in $(seq $((${2:-30} * 10))); do kill -0 "$1" 2> /dev/null || { wait "$1"; return; }; sleep 0.1; done
  echo "cv_exit: still running after ${2:-30} s: killed" >&2; kill "$1" 2> /dev/null; wait "$1"; }
# cv_pdf FILE...: a printed PDF's text and rendered pages (original poppler), in place of its bytes (cairo and
# Ghostscript stamp the time of printing): FILE.txt and FILE-N.png, then FILE is removed
cv_pdf() { local f; for f in "$@"; do [ -s "$f" ] || { echo "cv_pdf: no $f"; continue; }
    echo "$f: $(pdfinfo "$f" 2> /dev/null | grep -E '^Pages:' | tr -s ' ')"; pdftotext -layout "$f" "$f.txt"
    pdftoppm -r 40 -png "$f" "$f" 2> /dev/null; rm -f "$f"; done; }
cv_setup() { :; }
source "$1" || exit 98
"$2"
