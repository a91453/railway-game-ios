"""checkup_table.py <out.tsv> <name>=<log or folder>...: the timetable checkup of several rounds side by side.
A round is a folder of logs (checkup.sh) or a glob of CI job logs. Each figure is
"not sent/late/late out of a depot/peak gap in minutes"; `over` is what the last
round's own log says is over the budget (decision 844)."""
import glob, os, re, sys
HEAD = re.compile(r"TIMETABLE_CHECKUP (.+?) day \d \(.*?\) in [\d.]+ s: not sent (\d+), late (\d+), late out of a depot (\d+), peak gap \+?(-?\d+) min")
OVER = re.compile(r'XCTAssertEqual failed: \("\[(.*?)\]"\) is not equal to \("\[\]"\) - (.+?) day \d: worse than main')
def read(where):
    files = glob.glob(os.path.join(where, "*.log")) if os.path.isdir(where) else glob.glob(where)
    cells, over = {}, {}
    for f in files:
        for l in open(f, encoding="utf-8", errors="replace"):
            if m := OVER.search(l): over[m[2]] = m[1].replace('"', "").replace("\\", "")
            if m := HEAD.search(l): cells[m[1]] = tuple(int(x) for x in m.groups()[1:])
    return cells, over
rounds = [(a.split("=", 1)[0], *read(a.split("=", 1)[1])) for a in sys.argv[2:]]
last = rounds[-1]
names = sorted(set().union(*(r[1] for r in rounds)))
text = lambda c: "-" if c is None else "/".join(map(str, c))
with open(sys.argv[1], "w", encoding="utf-8") as out:
    out.write("\t".join(["world"] + [r[0] for r in rounds] + ["over"]) + "\n")
    for n in names: out.write("\t".join([n] + [text(r[1].get(n)) for r in rounds] + [last[2].get(n, "")]) + "\n")
for r in rounds: print(r[0], len(r[1]), "worlds", [sum(c[i] for c in r[1].values()) for i in range(3)], "largest gap", max((c[3] for c in r[1].values()), default="-"), "over", len(r[2]))
for a, b in zip(rounds, rounds[1:]):
    print(f"{a[0]} -> {b[0]}:")
    for n in names:
        x, y = a[1].get(n), b[1].get(n)
        if x and y and x != y: print("  ", n, text(x), "->", text(y))
