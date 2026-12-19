#!/usr/bin/env python3
"""Decision 1643. Extract the Monday timetable, Xinzuoying to Fangliao.

    python3 -I tools/real-timetables/extract_pingtung_schedule.py [--check] \
        tra_schedule_dense.json tra.json tra-pingtung-schedule.json
"""
import json
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
from extract_pingtung_runs import clipped, stations

DATE = "2026-10-19"


def extract(data, names):
    trains = []
    for index in data["dates"][DATE]:
        train = clipped(data["trains"][index], names)
        if not train:
            continue
        kept = train["stops"]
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
    names = stations(tra)
    return {
        "system": "臺鐵屏東線時刻表",
        "date": DATE.replace("-", ""),
        "source_notes": (
            "資料來源：本專案參考資料。臺鐵開放資料（ods.railway.gov.tw，政府資料開放授權條款第 1 版）。"
            f"{DATE}（星期一）新左營至枋寮，含縱貫線南段，排除專車。"
            "跨線列車在端點按通過時刻停靠，沿途保留內插的通過時刻。"
            "由 tools/real-timetables/extract_pingtung_schedule.py 產生。"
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
