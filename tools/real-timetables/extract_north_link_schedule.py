#!/usr/bin/env python3
"""Decision 1360: extract a weekday of the TRA North-Link Line's real trains,
Su'aoxin to Hualien, as `extract_yilan_schedule.py` does the Yilan Line
for the TRA demo (decision 240), from the reference website's TRA
timetable.

    python3 -I tools/real-timetables/extract_north_link_schedule.py \\
        <reference>/Railway/rail-reference/regions/taiwan/source/data/tra_schedule_dense.json \\
        RailwayGameApp/Resources/RealRailways/tra.json \\
        RailwayGameApp/Resources/RealRailways/tra-north-link-schedule.json

With `--check` in front of the arguments it writes nothing and exits 1
when the file is not the one the timetable gives.

The input is the website's `data/tra_schedule_dense.json`: every TRA train
of 14 days (TRA's open data, ods.railway.gov.tw, under the Open Government
Data License, version 1), each with its stops' arrival and departure
seconds of the service day, the stations it passes timed between its calls
along the line, and which dates it runs.

The output is one day in the format of the app's `thsr-schedule.json`
(``RealDailySchedule``): every train of 2026-10-19, a Monday with no
holiday, that calls at two of the line's thirteen stations or more, with
its stops between Su'aoxin and Hualien, in the order it runs them. A
station it passes is kept with the time it passes (arrival = departure,
`stop` false), as the website interpolates it along the line.

The line ends at Su'aoxin and Hualien, where the real trains come from and
go on to Yilan and Taipei, and Taitung. A train that runs on beyond either
end and passes it is given a call there at its passing time, so the
expresses run the whole way, as they do.

The timetable calls Xincheng `新城`; the game calls it `新城 (太魯閣)`
(`tra.json`, `station_names.json`), so the file does too.
"""
import json
import sys

DATE = "2026-10-19"
NETWORK = "北迴線"
ALIASES = {"新城": "新城 (太魯閣)"}
ENDS = {"蘇澳新", "花蓮"}


def stations(tra):
    """The line's stations, Su'aoxin first."""
    line = next(l for l in tra["lines"] if l["id"] == NETWORK)
    return [s["name"] for s in reversed(line["stations"])]


def extract(data, names):
    trains = []
    for index in data["dates"][DATE]:
        train = data["trains"][index]
        stops = [dict(s, name=ALIASES.get(s["name"], s["name"])) for s in train["stops"]]
        inside = [i for i, s in enumerate(stops) if s["name"] in names]
        if not inside:
            continue
        kept = [dict(stops[i], stop=bool(stops[i].get("stop"))) for i in inside]
        # The ends: a train that comes from beyond the first station it
        # reaches, or goes on beyond the last, calls there.
        if kept[0]["name"] in ENDS and inside[0] > 0:
            kept[0]["stop"] = True
        if kept[-1]["name"] in ENDS and inside[-1] < len(stops) - 1:
            kept[-1]["stop"] = True
        calls = [s for s in kept if s["stop"]]
        if len(calls) < 2:
            continue
        # Only the stretch from its first call to its last.
        kept = kept[kept.index(calls[0]):kept.index(calls[-1]) + 1]
        for order, stop in enumerate(kept, start=1):
            stop["order"] = order
        trains.append({
            "train": train["train"],
            "typeName": train["typeName"],
            "carName": train["carName"],
            "color": train["color"],
            "stops": [{k: s[k] for k in ("name", "lat", "lon", "order", "arrSec", "depSec", "stop")} for s in kept],
        })
    trains.sort(key=lambda t: (t["stops"][0]["depSec"], t["train"]))
    return trains


def schedule(data, tra):
    names = set(stations(tra))
    return {
        "system": "臺鐵北迴線時刻表",
        "date": DATE.replace("-", ""),
        "source_notes": (
            "臺鐵開放資料（ods.railway.gov.tw，政府資料開放授權條款第 1 版），經參考庫網站的 "
            f"data/tra_schedule_dense.json；{DATE}（星期一）蘇澳新到花蓮之間停靠兩站以上的列車。"
            "通過站的時刻照網站的沿線內插。北迴線止於蘇澳新與花蓮，"
            "開往更遠處而通過這兩站的列車，在該站照通過時刻算一次停靠。"
            "時刻表的「新城」照遊戲的站名寫作「新城 (太魯閣)」。"
            "由 tools/real-timetables/extract_north_link_schedule.py 產生。"
        ),
        "types": data["types"],
        "trains": extract(data, names),
    }


def text(out):
    return json.dumps(out, ensure_ascii=False, separators=(",", ":")) + "\n"


def main(arguments):
    check = arguments[:1] == ["--check"]
    if check:
        arguments = arguments[1:]
    if len(arguments) != 3:
        print(__doc__)
        return 2
    source, network_path, target = arguments
    with open(source, encoding="utf-8") as f:
        data = json.load(f)
    with open(network_path, encoding="utf-8") as f:
        tra = json.load(f)
    written = text(schedule(data, tra))
    trains = len(json.loads(written)["trains"])
    if check:
        with open(target, encoding="utf-8") as f:
            if f.read() != written:
                print(f"{target}: not the {DATE} timetable's {trains} trains; run without --check")
                return 1
        print(f"{target}: the {DATE} timetable's {trains} trains")
        return 0
    with open(target, "w", encoding="utf-8") as f:
        f.write(written)
    print(f"{trains} trains")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
