#!/bin/bash
# Exports copies of the sample document and has two other PDF readers look for anything left
# behind. Needs Python 3.11 or newer; set PYTHON if python3 is an older one.
set -euo pipefail
cd "$(dirname "$0")/.."

sample="Samples/Linden Court - working packet.pdf"
work=".build/export-check"
python="${PYTHON:-python3}"
"$python" -c 'import sys; sys.exit(sys.version_info < (3, 11))' || {
  echo "This needs Python 3.11 or newer. Set PYTHON to one and try again." >&2
  exit 1
}
mkdir -p "$work/copies"
[[ -d "$work/python" ]] || "$python" -m venv "$work/python"
"$work/python/bin/pip" install --quiet --disable-pip-version-check \
  --require-hashes --only-binary :all: -r Scripts/requirements.txt

swift run export-check "$sample" "$work/copies"
"$work/python/bin/python" Scripts/verify_export.py "$sample" "$work/copies"
