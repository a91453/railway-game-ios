"""Compare two rounds of the health matrix: python3 -I compare.py <old summary.txt> <new summary.txt> <out table.md> [the old round's name]"""
import re, sys
from collections import Counter

OLD = sys.argv[4] if len(sys.argv) > 4 else "186 預跑"

def read(path):
    groups = {}
    for line in open(path, encoding="utf-8"):
        m = re.match(r"\[([a-z-]+)\] (.*)", line.rstrip("\n"))
        if m:
            groups.setdefault(m[1], []).append(m[2])
    return groups

SUMMARY = re.compile(
    r"DEPOT_RETURN (?P<cell>[^:]+): second day (?P<missed>\d+) of (?P<runs>\d+) runs not sent out; (?P<late>\d+) of (?P<trips>\d+) trips late; "
    r"(?P<into>\d+) empty runs into a depot, (?P<out>\d+) out, (?P<km>\d+) km empty in all; (?P<way>\d+) empty runs between stations.*?"
    r"most deadlocked (?P<dead>\d+)(?: \(.*?deadlocked in (?P<deadt>\d+) [a-z-]+(?: ticks)?\))?; most stranded (?P<strand>\d+)(?: \(.*?stranded in (?P<strandt>\d+) [a-z-]+(?: ticks)?\))?; "
    r"(?P<lines>\d+ of \d+) lines")
NAMES = {"missed": "漏班", "runs": "班次", "late": "誤點", "trips": "車次", "into": "回庫", "out": "出庫", "km": "空車公里", "way": "讓路空車", "dead": "死結最多", "deadt": "死結時長", "strand": "受困最多", "strandt": "受困時長"}
KEYS = ["missed", "runs", "late", "trips", "into", "out", "km", "way", "dead", "deadt", "strand", "strandt"]

def norm(line):
    line = re.sub(r"[,;] \d+ s$", "", line)
    return line

def cells(groups):
    found = {}
    for g, lines in groups.items():
        for line in lines:
            if "second day" in line:
                m = SUMMARY.match(line)
                if not m: sys.exit("cannot read: " + line)
                found[g, m["cell"]] = {k: int(m[k] or 0) for k in KEYS} | {"text": norm(line)}
    return found

old, new = read(sys.argv[1]), read(sys.argv[2])
a, b = cells(old), cells(new)
print("cells", len(a), len(b), "only old", sorted(set(a) - set(b)), "only new", sorted(set(b) - set(a)))
detail = lambda ls: Counter(norm(l) for l in ls if l.startswith("DEPOT_RETURN") or (l.startswith(("tra", "Coach", "###", "|", "The most"))))
for g in sorted(set(old) | set(new)):
    x, y = detail(old.get(g, [])), detail(new.get(g, []))
    gone, came = x - y, y - x
    if gone or came:
        print(f"{g}: {sum(gone.values())} lines gone, {sum(came.values())} new")
        for l in list(gone)[:3]: print("   -", l[:400])
        for l in list(came)[:3]: print("   +", l[:400])
changed = [k for k in a if k in b and a[k]["text"] != b[k]["text"]]
print("cells whose summary differs:", len(changed))
for k in changed:
    print("  ", k, {f: (a[k][f], b[k][f]) for f in KEYS if a[k][f] != b[k][f]})
for name, c in (("old", a), ("new", b)):
    print(name, {f: sum(v[f] for v in c.values()) for f in KEYS})
order = list(dict.fromkeys(k[0] for k in b))
with open(sys.argv[3], "w", encoding="utf-8") as f:
    f.write(f"| 組 | 情境 | 漏班／班次 | 誤點／車次 | 回庫 | 出庫 | 空車公里 | 讓路空車 | 死結最多 | 死結時長 | 受困最多 | 和 {OLD} 比 |\n|---|---|---|---|---|---|---|---|---|---|---|---|\n")
    for k in b:
        v = b[k]; w = a.get(k)
        diff = f"{OLD} 沒有" if w is None else "相同" if w["text"] == v["text"] else "；".join(f"{NAMES[f]} {w[f]}→{v[f]}" for f in KEYS if w[f] != v[f]) or "只有文字不同"
        f.write(f"| {k[0]} | {k[1]} | {v['missed']}／{v['runs']} | {v['late']}／{v['trips']} | {v['into']} | {v['out']} | {v['km']} | {v['way']} | {v['dead']} | {v['deadt']} | {v['strand']} | {diff} |\n")
