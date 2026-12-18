"""One-time: pull theme metadata (BJ + DATA.tc) out of Backgrounds Gallery.html into themes.json.
Usage: python3 -I extract_meta.py <gallery.html> <out themes.json>"""
import json, sys

def grab(text, marker):
    i = text.index(marker) + len(marker)
    i = text.index("{", i)
    obj, _ = json.JSONDecoder().raw_decode(text, i)
    return obj

html = open(sys.argv[1], encoding="utf-8").read()
bj = grab(html, "const BJ = /*BJ*/")
data = grab(html, "const DATA = /*DATA*/")
keep = ("display", "light", "colors", "repo", "works")
out = {
    "bjarneo": {k: {f: v[f] for f in keep if f in v} for k, v in bj.items()},
    "tcballard": {k: {f: v[f] for f in keep if f in v} for k, v in (data.get("tc") or {}).items()},
}
with open(sys.argv[2], "w", encoding="utf-8") as f:
    json.dump(out, f, indent=1, ensure_ascii=False)
