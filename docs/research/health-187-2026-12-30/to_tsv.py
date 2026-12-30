"""to_tsv.py <186 pre-release run's summary.txt> <new summary.txt> <new exits.txt> <out folder>: one .tsv a group.

A group of operation reports: a row a world, its figures of the second day and
what each was in the 186 pre-release run. The coaches' group and the behavior contracts: what they
reported or ran."""
import os, sys
here = os.path.dirname(os.path.abspath(__file__))
source = open(os.path.join(here, "compare.py"), encoding="utf-8").read().split("\nold, new = ")[0]
scope = {}
exec(compile(source, "compare.py", "exec"), scope)
read, cells, KEYS, NAMES = (scope[k] for k in ("read", "cells", "KEYS", "NAMES"))
old, new = read(sys.argv[1]), read(sys.argv[2])
a, b = cells(old), cells(new)
os.makedirs(sys.argv[4], exist_ok=True)
for line in open(sys.argv[3], encoding="utf-8"):
    group, facts = line.strip().split(".log:")
    rows = [(k[1], v, a.get(k)) for k, v in b.items() if k[0] == group]
    with open(os.path.join(sys.argv[4], group + ".tsv"), "w", encoding="utf-8") as out:
        if rows:
            out.write("\t".join(["情境"] + [NAMES[k] for k in KEYS] + ["186 預跑 " + NAMES[k] for k in KEYS] + ["和 186 預跑比"]) + "\n")
            for name, v, w in rows:
                same = "186 預跑沒有" if w is None else "相同" if w["text"] == v["text"] else "不同"
                out.write("\t".join([name] + [str(v[k]) for k in KEYS] + [str(w[k]) if w else "" for k in KEYS] + [same]) + "\n")
        else:
            out.write("項目\t結果\n")
            for fact in facts.split(): out.write(fact.replace("=", "\t") + "\n")
            for l in new.get(group, []):
                if l.startswith("tra, "): out.write("報告\t" + l.replace("\t", " ") + "\n")
