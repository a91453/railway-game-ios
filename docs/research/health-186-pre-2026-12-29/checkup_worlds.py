"""checkup_worlds.py <nightly checkup logs...> > worlds.tsv: seconds, test, world, longest first."""
import re, sys
seen = {}
for f in sys.argv[1:]:
    for l in open(f, encoding="utf-8", errors="replace"):
        m = re.search(r"Z TIMETABLE_CHECKUP (.+?) day \d \(.*?\) in ([\d.]+) s:", l)
        if m: seen[m[1]] = float(m[2])
A, F = "TimetableCheckupAllBoughtTests/", "TimetableCheckupFullTests/"
KY = [("kyushushinkansen:KS+sanyo", "testSanyoShinkansen"), ("kyushushinkansen:KS", "testFukuokaShinkansen"), ("kyushushinkansen:NK", "testNishiKyushuShinkansen"),
      ("jrkyushu:RK", "testRelayKamome"), ("jrkyushu:HH", "testHohiLine"), ("jrkyushu:NP", "testNippoLine"), ("kumamotocity", "testKumamotoTram"),
      ("nagasakitram", "testNagasakiTram"), ("kagoshimatram", "testKagoshimaTram"), ("fksubway", "testFukuokaLines")]
def test(n):
    if n == "rovaniemi": return F + "testRovaniemiLines"
    if n.startswith("rovaniemi "): return A + "testRovaniemiEachLineAndBoth"
    if n.startswith("hk "): return F + "testHongKongLines"
    if n.startswith("tra:"): return F + "testTaiwanBranchLines"
    if n.startswith("taiwan "): return A + "testTaiwanLinesSharingAStation"
    if n.startswith("kansai "): return A + "testKansaiLines"
    if n.startswith("fukuoka "): return A + next(t for k, t in KY if n[8:].startswith(k))
    return F + "testTaiwanMetroLines"
for n, s in sorted(seen.items(), key=lambda x: -x[1]): print(f"{s:.0f}\t{test(n)}\t{n}")
