#!/bin/zsh
# Makes every paper and its answers again:  ./make.sh  [name ...]
# Needs a headless Chrome (or CHROME=path), Xcode's swiftc and python3 with Pillow (for the scans).
set -e
cd "${0:A:h}"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
[[ -n $CHROME ]] || CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
swiftc -O tools/pdf.swift -o "$T/pdf" 2>/dev/null; export PDFTOOL="$T/pdf" PYTHONDONTWRITEBYTECODE=1
chrome() { "$CHROME" --headless --disable-gpu --no-first-run --allow-file-access-from-files --user-data-dir="$T/chrome" "$@" 2>/dev/null }
names=($@); [[ -n $names ]] || names=(*.html(N:r))
for n in $names; do
  chrome --no-pdf-header-footer --print-to-pdf="$T/out.pdf" "file://$PWD/$n.html" >/dev/null; mv "$T/out.pdf" "$n.pdf"
  chrome --dump-dom "file://$PWD/$n.html" > "$T/dom.html"
  python3 tools/answers.py "$T/dom.html" "$n"
done
for s in lab-result:0.7 german-letter:1.8; do
  n=${s%:*}; [[ -n ${names[(r)$n]} ]] || continue
  "$T/pdf" png "$n.pdf" "$T" 200; python3 tools/scan.py "$T" "$n" ${s#*:}
done
python3 tools/check.py
