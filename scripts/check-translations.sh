#!/bin/bash
# Compares the texts in the code with each translation in Resources. Fails when one is missing or left over.
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir "$work/texts"
swift build --scratch-path "$work/build" -Xswiftc -emit-localized-strings -Xswiftc -emit-localized-strings-path -Xswiftc "$work/texts" >/dev/null
python3 - "$work/texts" <<'PY'
import json, pathlib, re, subprocess, sys
used = set()
for f in pathlib.Path(sys.argv[1]).rglob("*.stringsdata"):
    for table in json.loads(f.read_text())["tables"].values():
        used |= {entry["key"] for entry in table}
# Names of the built-in templates and shapes are translated when shown.
model = pathlib.Path("Sources/HranaCore/Model.swift").read_text()
used |= set(re.findall(r'Template\("([^"]+)"', model)) | set(re.findall(r'ShapeSetting\(name: "([^"]+)"', model))
# Texts without words may be translated, but do not have to be.
every = used
used = {k for k in used if re.search(r"[A-Za-z]{2}", re.sub(r"%(\d+\$)?[-.\d]*(lld|@|lf|f|d)", "", k))}
bad = False
for f in sorted(pathlib.Path("Resources").glob("*.lproj/Localizable.strings")):
    if f.parent.name == "en.lproj": continue
    known = json.loads(subprocess.check_output(["plutil", "-convert", "json", "-o", "-", str(f)]))
    for title, keys in (("missing", used - set(known)), ("not used", set(known) - every)):
        for k in sorted(keys): bad = True; print(f"{f.parent.name}: {title}: {k}")
    for k, v in known.items():
        if sorted(re.findall(r"%(?:\d+\$)?(lld|@)", k)) != sorted(re.findall(r"%(?:\d+\$)?(lld|@)", v)):
            bad = True; print(f"{f.parent.name}: different values: {k}")
print("Translations need work." if bad else f"All {len(used)} texts are translated.")
sys.exit(bad)
PY
