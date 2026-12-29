#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
# bce cover: writes a large LaTeX report for the lyx and evince scenarios (the paper's "open a large report").
# Deterministic (seeded word generator).  Usage: mkreport.py OUT.tex [CHAPTERS]
# report class: title page, table of contents, list of tables, chapters with sections and subsections, inline and
# displayed maths (equation, align, matrices, fractions, sums), tabular with rules and multicolumn, itemize and
# enumerate (nested), description, footnotes, quotes, verbatim, a picture-environment figure, labels and
# references, a bibliography (thebibliography) with citations, hyperref links. Only packages in texlive-latex-base
# and texlive-latex-recommended, and nothing tex2lyx cannot import.
import sys

out = sys.argv[1]
chapters = int(sys.argv[2]) if len(sys.argv) > 2 else 24
seed = 12345


def rnd(n):
    global seed
    seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF
    return seed % n


WORDS = ("control flow integrity binary rewriting static analysis indirect branch target return address "
         "instrumentation loader module library symbol relocation section segment disassembly gadget attack "
         "policy table lookup translation address space executable shared object stack frame callback signal "
         "exception unwinding compiler optimization jump switch function pointer virtual call dispatch runtime "
         "overhead benchmark coverage correctness precision soundness heuristic evaluation system kernel").split()


def sentence():
    n = 8 + rnd(14)
    w = [WORDS[rnd(len(WORDS))] for _ in range(n)]
    w[0] = w[0].capitalize()
    if rnd(5) == 0:
        w.insert(rnd(n), "$x_{%d}^{%d}$" % (rnd(9), 2 + rnd(3)))
    return " ".join(w) + "."


def para(k=None):
    return " ".join(sentence() for _ in range(k or 5 + rnd(6)))


L = [r"""\documentclass[11pt,a4paper]{report}
\usepackage[T1]{fontenc}
\usepackage[utf8]{inputenc}
\usepackage{amsmath,amssymb}
\usepackage{booktabs}
\usepackage[unicode=true]{hyperref}
\title{A Large Report on Control-Flow Integrity for COTS Binaries}
\author{bce cover}
\date{1 January 2026}
\begin{document}
\maketitle
\tableofcontents
\listoftables
"""]
nt = 0
for c in range(1, chapters + 1):
    L.append("\\chapter{Chapter %d: %s %s}\\label{chap:%d}\n" % (c, WORDS[rnd(len(WORDS))].capitalize(), WORDS[rnd(len(WORDS))], c))
    L.append(para() + "\n")
    for s in range(1, 5):
        L.append("\\section{%s %s %d.%d}\\label{sec:%d-%d}\n" % (WORDS[rnd(len(WORDS))].capitalize(), WORDS[rnd(len(WORDS))], c, s, c, s))
        L.append(para() + "\\footnote{" + sentence() + "}\n\n" + para() + "\n")
        kind = (c * 4 + s) % 6
        if kind == 0:
            L.append("\\begin{equation}\\label{eq:%d-%d}\n  \\sum_{i=1}^{%d} \\frac{a_i^2}{b_i + %d} = \\int_0^{%d} f(t)\\,dt\n\\end{equation}\n"
                     % (c, s, 3 + rnd(20), rnd(9), 1 + rnd(5)))
            L.append("As equation~\\eqref{eq:%d-%d} shows, %s\n" % (c, s, sentence()))
        elif kind == 1:
            L.append("\\begin{align}\n  y &= %dx + %d \\\\\n  z &= \\begin{pmatrix} %d & %d \\\\ %d & %d \\end{pmatrix} \\cdot \\vec{v}\n\\end{align}\n"
                     % (rnd(9), rnd(99), rnd(9), rnd(9), rnd(9), rnd(9)))
        elif kind == 2:
            nt += 1
            rows = "".join("%s & %d & %d.%d & %s \\\\\n" % (WORDS[rnd(len(WORDS))], rnd(1000), rnd(100), rnd(10), WORDS[rnd(len(WORDS))])
                           for _ in range(4 + rnd(6)))
            L.append("\\begin{table}[htbp]\n\\centering\n\\caption{Measurements %d}\\label{tab:%d}\n\\begin{tabular}{lrrl}\n\\toprule\n"
                     "\\multicolumn{2}{c}{Group} & Value & Note \\\\\n\\midrule\n%s\\bottomrule\n\\end{tabular}\n\\end{table}\n"
                     % (nt, nt, rows))
            L.append("Table~\\ref{tab:%d} lists %s\n" % (nt, sentence()))
        elif kind == 3:
            items = "".join("  \\item %s\n" % sentence() for _ in range(3 + rnd(4)))
            sub = "".join("    \\item %s\n" % sentence() for _ in range(2 + rnd(3)))
            L.append("\\begin{itemize}\n%s  \\item nested:\n  \\begin{enumerate}\n%s  \\end{enumerate}\n\\end{itemize}\n" % (items, sub))
        elif kind == 4:
            L.append("\\begin{description}\n  \\item[%s] %s\n  \\item[%s] %s\n\\end{description}\n\\begin{quote}\n%s\n\\end{quote}\n"
                     % (WORDS[rnd(len(WORDS))], sentence(), WORDS[rnd(len(WORDS))], sentence(), para(3)))
        else:
            L.append("\\begin{verbatim}\nint f(int x) {\n    return table[x & %d](x);   /* indirect call %d.%d */\n}\n\\end{verbatim}\n" % (rnd(255), c, s))
        L.append("\\subsection{Details}\n%s See section~\\ref{sec:%d-%d} and~\\cite{ref%d}.\n" % (para(), c, 1 + (s % 4), 1 + rnd(12)))
    if c % 6 == 0:
        L.append("\\begin{figure}[htbp]\n\\centering\n\\setlength{\\unitlength}{1mm}\n\\begin{picture}(80,40)\n"
                 "\\put(0,0){\\framebox(30,15){module}}\\put(50,0){\\framebox(30,15){loader}}\n"
                 "\\put(30,7){\\vector(1,0){20}}\\put(15,15){\\line(0,1){15}}\\put(15,30){\\circle{8}}\n"
                 "\\put(40,25){\\makebox(0,0){chapter %d}}\n\\end{picture}\n\\caption{Structure %d}\\label{fig:%d}\n\\end{figure}\n" % (c, c, c))
L.append("\\begin{thebibliography}{99}\n")
for i in range(1, 13):
    L.append("\\bibitem{ref%d} A.~Author%d. \\emph{%s}. Proceedings %d, %d.\n" % (i, i, sentence(), 2000 + i, 100 + 7 * i))
L.append("\\end{thebibliography}\n\\end{document}\n")
with open(out, "w") as f:
    f.write("".join(L))
