"""The special rapid trains (新快速) of the JR Kyoto and Kobe Lines on their
own two tracks (decision 2549).

No open timetable exists, so the day is this project's: a train every
quarter of an hour each way, `RUN` seconds from Kyoto to Kobe (the real
trains take some 52 minutes) and as far again back `TURN` seconds after it
came in. That makes eight sets, half going each way at any time.

The night: the game sends a run with the first of the line's sets standing
at its first stop, whichever way it faces and whichever track it is on, so
no station on the way has two (a set sent the wrong way, or along the other
pair, holds up every train behind it). Six stand on the fast tracks at the
six stops on the way, half of them facing each way, and one at each end;
the stopping trains' 26 (`LOCAL_OVERNIGHT`) at the other stations, and
three at each end, whose five tracks then have one free.
Every day's paths are the same quarter of an hour's: the day's first three
each way begin where a set stands and its last three end there, where the
next day's find them. Of those that end on the way the first goes
furthest, so none ends behind another.
"""
STOPS = ["京都", "高槻", "新大阪", "大阪", "尼崎", "蘆屋", "三之宮", "神戶"]
KIND = "新快速"
EVERY = 900
RUN = 3240
TURN = 360
# A call as the other lines' (`extract_metro_runs.DWELL`).
DWELL = 25
# What the game's train takes from one stop to the next, standing 36 s at
# each (`ServiceDwell.minimum`), at the line's 110 km/h: measured on the
# line as it is bought, the curve's least. What is left of `RUN` is shared
# out by them.
LEAST = [761, 633, 179, 280, 445, 435, 136]
GAME_DWELL = 36
# When the day's first path, which begins on the way, would leave each end,
# and its last does: between two stopping trains (every 450 s from 5:00).
FIRST = 4 * 3600 + 50 * 60
LAST = 23 * 3600 + 20 * 60
# Where a set stands for the night, by the path that begins or ends there.
TOWARD_LAST = ["三之宮", "大阪", "高槻"]
TOWARD_FIRST = ["新大阪", "尼崎", "蘆屋"]
# The stopping trains' sets for the night (`extract_metro_runs.OVERNIGHT_AT`).
LOCAL_OVERNIGHT = dict({"京都": 3, "神戶": 3}, **dict.fromkeys([
    "西大路", "桂川", "向日町", "長岡京", "山崎", "島本", "攝津富田", "JR總持寺", "茨木", "千里丘",
    "元町", "灘", "摩耶", "六甲道", "住吉", "攝津本山", "甲南山手", "櫻夙川", "西宮", "甲子園口"], 1))


def legs():
    """Seconds from one stop's departure to the arrival at the next, by
    `STOPS`."""
    calls = (len(STOPS) - 2) * DWELL
    spare = RUN - calls - sum(LEAST) - (len(STOPS) - 2) * (GAME_DWELL - DWELL)
    # The longer call is made up on the leg before it.
    want = [least * (1 + spare / sum(LEAST)) + (GAME_DWELL - DWELL if i < len(LEAST) - 1 else 0) for i, least in enumerate(LEAST)]
    at, whole = 0.0, []
    for leg in want:
        whole.append(round(at + leg) - round(at))
        at += leg
    return whole


def path(stops, local, toward_last):
    """One way's whole path, `[station, arrival, departure]` with the first
    departure at 0: `stops` are the line's stations, `local` the seconds a
    stopping train takes from each to the next, by which the stations
    passed lie between two stops."""
    way, hops, names, times = stops, local, STOPS, legs()
    if not toward_last:
        way, hops, names, times = way[::-1], hops[::-1], names[::-1], times[::-1]
    calls, clock = [[way[0], 0, 0]], 0
    for (a, b), leg in zip(zip(names, names[1:]), times):
        i, j = way.index(a), way.index(b)
        whole, gone = sum(hops[i:j]), 0
        for k in range(i + 1, j):
            gone += hops[k - 1]
            calls.append([way[k], clock + leg * gone // whole, clock + leg * gone // whole])
        clock += leg
        last = b == way[-1]
        calls.append([b, clock, clock if last else clock + DWELL])
        clock = calls[-1][2]
    return calls


def runs(stops, local):
    """Every train of the day, as `metro_runs.json` holds them."""
    found = []
    count = (LAST - FIRST) // EVERY + 1
    for toward_last, stands in ((True, TOWARD_LAST), (False, TOWARD_FIRST)):
        whole = path(stops, local, toward_last)
        for n in range(count):
            calls = [[s, a + FIRST + n * EVERY, d + FIRST + n * EVERY] for s, a, d in whole]
            names = [call[0] for call in calls]
            if n < len(stands):
                calls = calls[names.index(stands[n]):]
                calls[0][1] = calls[0][2]
            elif n >= count - len(stands):
                calls = calls[:names.index(stands[n - count + len(stands)]) + 1]
                calls[-1][2] = calls[-1][1]
            found.append({"train": f"{KIND}{2 * n + (1 if toward_last else 2)}", "type": KIND, "calls": calls, "days": list(range(7)),
                          "lane": "express", "passes": [call[0] for call in calls if call[0] not in STOPS]})
    return found


def overnight():
    """The fast trains' sets for the night, by station: how many face the
    line's last stop, and how many its first; one at each end."""
    return dict({name: [TOWARD_LAST.count(name), TOWARD_FIRST.count(name)] for name in STOPS[1:-1]}, **{STOPS[0]: [1, 0], STOPS[-1]: [0, 1]})


def problems(found):
    """What is wrong with a day of them: a set missing at a start, or the
    night's places not the morning's; trains nearer than two minutes."""
    wrong = []
    stand = {name: list(counts) for name, counts in overnight().items()}
    ends = {name: [0] for name in (STOPS[0], STOPS[-1])}
    events = []
    for run in found:
        way = 0 if STOPS.index(run["calls"][0][0]) < STOPS.index(run["calls"][-1][0]) else 1
        events.append((run["calls"][0][2], 1, run["calls"][0][0], way, run["train"]))
        events.append((run["calls"][-1][1], 0, run["calls"][-1][0], way, run["train"]))
    for time, leaves, name, way, train in sorted(events):
        if name in ends:
            if leaves:
                if not ends[name] or time - ends[name].pop(0) < 120:
                    wrong.append(f"{train} has no set at {name}")
            else:
                ends[name].append(time)
        elif leaves:
            stand[name][way] -= 1
            if stand[name][way] < 0:
                wrong.append(f"{train} has no set at {name}")
        else:
            stand[name][way] += 1
    if any(len(times) != 1 for times in ends.values()) or stand != overnight():
        wrong.append("the sets do not end the day where they begin it")
    return wrong
