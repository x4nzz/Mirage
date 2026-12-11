#!/usr/bin/env python3
"""Fails when addons/index.json and kBundledIndex (mirage/Sources/MRGAddons.m) disagree.

The app fetches addons/index.json from main, and falls back to the copy built into MRGAddons.m when it is
offline. They have to describe the same add-ons, and every add-on registered in the code has to be listed.
"""
import json, re, sys, pathlib

root = pathlib.Path(__file__).resolve().parent.parent
index = json.loads((root / "addons/index.json").read_text(encoding="utf-8"))

src = (root / "mirage/Sources/MRGAddons.m").read_text(encoding="utf-8")
m = re.search(r'kBundledIndex = @"(.*)";\n', src)
if not m:
    sys.exit("check-mirage-index: kBundledIndex not found in MRGAddons.m")
bundled = json.loads(m.group(1).replace('\\"', '"').replace("\\\\", "\\"))

problems = []
if index != bundled:
    ids_a = {a["id"]: a for a in index["addons"]}
    ids_b = {a["id"]: a for a in bundled["addons"]}
    for i in sorted(set(ids_a) ^ set(ids_b)):
        problems.append(f"{i}: only in {'addons/index.json' if i in ids_a else 'kBundledIndex'}")
    for i in sorted(set(ids_a) & set(ids_b)):
        if ids_a[i] != ids_b[i]:
            keys = [k for k in set(ids_a[i]) | set(ids_b[i]) if ids_a[i].get(k) != ids_b[i].get(k)]
            problems.append(f"{i}: differs in {', '.join(sorted(keys))}")
    if not problems:
        problems.append("the two lists differ (format or order)")

ids = [a["id"] for a in index["addons"]]
for i in {x for x in ids if ids.count(x) > 1}:
    problems.append(f"{i}: listed twice")

# Every add-on the code registers must be in the shop list.
registered = set()
for f in (root / "mirage/Sources").rglob("*.m"):
    t = f.read_text(encoding="utf-8", errors="replace")
    if "MRGAddonRegister(" in t:
        registered |= set(re.findall(r'kAddon\s*=\s*@"([a-z0-9-]+)"', t))
for i in sorted(registered - set(ids)):
    problems.append(f"{i}: registered in the code but missing from addons/index.json")

version = (root / "mirage/VERSION").read_text().strip()
vkey = lambda v: [int(x) for x in re.findall(r"\d+", v)]
for a in index["addons"]:
    mm = a.get("min_mirage", "")
    if mm and vkey(mm) > vkey(version):
        problems.append(f"{a['id']}: min_mirage {mm} is newer than this build ({version})")
    if not a.get("preview", "").startswith("https://"):
        problems.append(f"{a['id']}: preview must be an https URL")

if problems:
    print("check-mirage-index: FAILED")
    for p in problems:
        print("  -", p)
    sys.exit(1)
print(f"check-mirage-index: ok ({len(ids)} add-ons, Mirage {version})")
