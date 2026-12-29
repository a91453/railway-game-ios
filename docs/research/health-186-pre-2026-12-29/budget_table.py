"""budget_table.py <repo> <folder of checkup logs> <out.tsv>: every world of the timetable checkup against its budget.

Four figures a world (decision 844): runs not sent / late / late out of a depot /
the peak gap's minutes over the timetable's. The budgets are read from
Tests/GamePresentationTests/CheckupBudgets; `over` is what each world's own log
says is over. Nothing is written back: only the owner relaxes a budget."""
import glob, os, re, sys
here = os.path.dirname(os.path.abspath(__file__))
source = open(os.path.join(here, "checkup_table.py"), encoding="utf-8").read().split("\nrounds = ")[0]
scope = {}
exec(compile(source, "checkup_table.py", "exec"), scope)
cells, over = scope["read"](sys.argv[2])
BUDGET = re.compile(r'^\s*"([^"]+)": \.init\(([^)]*)\)')
FIELDS = ["notSent", "late", "lateOutOfDepot", "peakGapMinutes"]
budgets = {}
for f in glob.glob(os.path.join(sys.argv[1], "Tests/GamePresentationTests/CheckupBudgets/*.swift")):
    for l in open(f, encoding="utf-8"):
        if m := BUDGET.match(l):
            v = dict(p.split(": ") for p in m[2].split(", ")) if m[2] else {}
            budgets[m[1]] = tuple(int(v.get(k, 0)) for k in FIELDS)
text = lambda c: "/".join(map(str, c))
red = 0
with open(sys.argv[3], "w", encoding="utf-8") as out:
    out.write("世界\t現行預算\t實測\t結果\t超過的項目\n")
    for n in sorted(cells):
        b, c = budgets.get(n, (0, 0, 0, 0)), cells[n]
        room = max(2, b[1] * 5 // 100)
        bad = c[0] > b[0] or c[1] > b[1] + room or c[2] > b[2] or c[3] > b[3]
        if bad != (n in over): sys.exit(f"{n}: the budgets read here disagree with the test's own answer: {b} {c} {over.get(n)}")
        red += bad
        state = "超過" if bad else "在預算內" if all(x == y for x, y in zip(b, c)) else "在預算內（數字不同）"
        out.write("\t".join([n, text(b), text(c), state, over.get(n, "")]) + "\n")
print(len(cells), "worlds,", red, "over their budgets; worlds with a budget that were not measured:", sorted(set(budgets) - set(cells)) or "none")
