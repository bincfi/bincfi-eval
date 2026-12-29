# SPDX-License-Identifier: BSD-2-Clause
# cover/gedit.sh -- gedit 46.2 (GTK 3, libgedit-gtksourceview, libpeas plugins, enchant/hunspell). Bin-CFI's paper
# (Zhang & Sekar 2013, Figure 7) ran gedit 3.2.3: "open multiple files; edit; print; save". These do that through
# the GUI on a private X display (lib/cover-rt.sh cv_gui), driven by keystrokes: several files in tabs, typing,
# undo/redo, find, go to line, search and replace, a new document saved through the file chooser, syntax
# highlighting (GtkSourceView's language files: regexes), printing to a PDF through GTK's print dialog and its
# file backend (cairo), the spell checker. GTK 3 on X11 loads Mesa's GLX driver at startup (libgallium and
# libLLVM 20), with OpenGL on as deployed (cv_gui; CV_GL=off keeps Mesa out).
CV_PROGS=(/usr/bin/gedit)
CV_MANIFESTS=("/usr/lib/x86_64-linux-gnu/gedit/plugins/*.so" "/usr/lib/x86_64-linux-gnu/enchant-2/*.so"
              "/usr/lib/x86_64-linux-gnu/gio/modules/*.so" "/usr/lib/x86_64-linux-gnu/gdk-pixbuf-2.0/2.10.0/loaders/*.so"
              "/usr/lib/x86_64-linux-gnu/gtk-3.0/3.0.0/printbackends/*.so")
CV_TIMEOUT=240
# GLib's warnings carry the program's pid and the time of day
CV_FILTER='s/\(([a-z-]+):[0-9]+\)/(\1:PID)/g; s/[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{3,6}/TIME/g'

cv_setup() {
  printf 'alpha\nbeta\n' > a.txt; printf 'one\ntwo\nthree\n' > b.txt
  cat > prog.c <<'EOF'
/* A C file for syntax highlighting. */
#include <stdio.h>
#define MAX(a, b) ((a) > (b) ? (a) : (b))
struct point { int x, y; };
static int dist2(struct point p, struct point q)
{
	int dx = p.x - q.x, dy = p.y - q.y;   // comment
	return dx * dx + dy * dy;
}
int main(int argc, char **argv)
{
	struct point a = { 1, 2 }, b = { 4, 6 };
	printf("%d %s\n", dist2(a, b), argc > 1 ? argv[1] : "none");
	return 0;
}
EOF
  { echo '# Notes'; echo; for i in $(seq 1 120); do echo "- item $i: the colour of the binary is $((i * 37 % 101)) *units*, \`code $i\`"; done; } > notes.md
  printf 'Teh quick brwon fox jumpd over teh lazy dgo.\nThis sentense has severl misteaks.\n' > spell.txt
}
gedit_start() { x gedit -s "$@" & GPID=$!; GW=$(cv_win ' - gedit$') || return 1; sleep 1; }
gedit_quit() { xdotool windowfocus --sync "$GW"; cv_key ctrl+q; cv_exit "$GPID" 30; }

sc_open_edit_save() {   # three files in tabs: edit each, undo/redo, find, go to line, save; a new file through Save As
  cv_gui || return
  gedit_start a.txt b.txt prog.c || return
  cv_key alt+3; step "active: $(cv_title "$GW")"                  # tabs in command-line order: alt+N selects one
  cv_key ctrl+End Return; cv_type '/* edited under binCFI */'; cv_key ctrl+s
  cv_key alt+2; step "active: $(cv_title "$GW")"
  cv_key ctrl+Home; cv_type 'zero '; cv_key ctrl+s
  cv_key alt+1; step "active: $(cv_title "$GW")"
  cv_key ctrl+End Return; cv_type 'gamma'; cv_key Return; cv_type 'delta'
  cv_key ctrl+z; cv_key ctrl+z; cv_key ctrl+shift+z; cv_key ctrl+s           # undo both lines, redo one
  cv_key ctrl+f; cv_type 'beta'; cv_key Return Escape; cv_key End; cv_type ' (found)'
  cv_key ctrl+i; cv_type '1'; cv_key Return; cv_key Home; cv_type '> '; cv_key ctrl+s
  cv_key ctrl+n; cv_type 'a new document'; cv_key Return; cv_type 'with two lines'; cv_key Return
  cv_key ctrl+s; cv_win '^Save As$' > /dev/null || return
  cv_key ctrl+a; cv_type "$PWD/new.txt"; cv_key Return; cv_nowin '^Save As$'; xdotool windowfocus --sync "$GW"
  step "active: $(cv_title "$GW")"
  gedit_quit
  head -20 a.txt b.txt prog.c new.txt
}
sc_print() {   # print two documents to PDF files through GTK's print dialog (its "Print to File" printer)
  cv_gui || return
  gedit_start prog.c notes.md || return
  local k d; for k in 1 2; do d=$(cv_title "$GW"); d=${d%% (*}   # the active tab's document
    step "print: $d"; cv_key ctrl+p; cv_win '^Print$' > /dev/null || return
    cv_key Down Return; cv_nowin '^Print$' 60; cv_wait_file "$d.pdf" 300; sleep 1; xdotool windowfocus --sync "$GW"
    cv_key ctrl+alt+Page_Up; done
  gedit_quit
  cv_pdf notes.md.pdf prog.c.pdf
}
sc_replace_highlight() {   # search and replace all, a highlighting mode chosen by name, the result saved
  cv_gui || return
  gedit_start notes.md || return
  cv_key ctrl+h; cv_win '^Find and Replace$' > /dev/null || return
  cv_type 'colour'; cv_key Tab; cv_type 'color'; cv_key alt+a; sleep 1; cv_key Escape; cv_nowin '^Find and Replace$'
  xdotool windowfocus --sync "$GW"; cv_key ctrl+s
  cv_shot replaced "$GW"
  gedit_quit
  grep -c color notes.md; grep -c colour notes.md
}
sc_spell() {   # the spell checker (enchant and its hunspell provider) on a file with misspellings
  cv_gui || return
  gedit_start spell.txt || return
  cv_key shift+F7; local w; w=$(cv_win '^Check Spelling$') || return
  cv_shot spellcheck "$w"
  cv_key Escape; cv_nowin '^Check Spelling$'; xdotool windowfocus --sync "$GW"
  gedit_quit
}
