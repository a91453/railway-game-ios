#!/usr/bin/env python3
"""Tells the work registry (#3733) when main's full lane turns red, fails in
other jobs or tests than last time, or turns green again (decision 329).

The full lane is ios-build.yml run on main by ios-full-lane.yml's nightly
run or by hand (both workflow_dispatch; before decision 582 also by
ios-build.yml's own schedule), without `only_testing` (those runs
are named "UI tests by hand: ..."). On 2026-10-20 and 10-21 it was red ten
times in a row and nobody was told: its result shows only on the Actions
page. full-lane-watch.yml runs this when an iOS App Build run of main
completes.

GitHub starts no workflow_run for a run github-actions[bot] started, and
ios-full-lane.yml starts the full lane with the workflow's own token, so
every nightly full lane (and one ios-full-lane.yml started by hand) went
unwatched: no comment after 2026-11-25, though the full lanes of 11-26,
11-27, 12-01 and 12-03 were red (DEBUG-161). full-lane-watch.yml also runs
this every morning with --bot-hours 24: the newest such full lane that
finished in the last 24 hours, if any, is told about as --run would.

A comment is posted only when the news changes, so a red streak with the
same failing jobs is one comment, not one a run:
- red after a green run (or after none): "turned red";
- red after a red run, with a job that has not failed earlier in this red
  streak (the runs back to the last green one, at most STREAK): "still red,
  and a job turned red";
- red after a red run in the same jobs, with a test that has not failed
  earlier in this red streak: "still red, and a test turned red". From
  10-24 21:56 to 10-25 14:00 every red full lane failed in the same two
  jobs, a different test each time, and the jobs alone said nothing new.
  The tests are read from the failed jobs' logs (XCTest's
  "error: -[Class test]" lines); a log that cannot be read leaves the jobs
  to say what is new.
- green after a red run: "green again".
A cancelled or timed-out run is red (decision 2358): GitHub records a run that
reached a job's time limit as cancelled, and nothing else cancels a full lane
(each has its own concurrency group), so until then a full lane that ran out
of time was told to nobody. A run re-run (its attempt 2 or later) is compared
with its own attempt before, which is what the last comment said about it: a
red full lane re-run green says "green again". A run with a newer full lane already finished says
nothing: it is no longer main's latest (PR #945–#961 review).

Whether or not there is news, the exit status is 1 when the full lane looked
at is main's latest and red, so the watch's own job shows red too (decision
2358); it holds up no pull request.

The comment never holds an at sign: the account's comments by a person start
claude.yml when they mention it, and job names come from the workflow.

Python 3 standard library only:
    python3 -I tools/ci-watch/full_lane_watch.py --run <id>             # post when there is news
    python3 -I tools/ci-watch/full_lane_watch.py --run <id> --dry-run   # print, post nothing
    python3 -I tools/ci-watch/full_lane_watch.py --bot-hours 24         # the bot's newest full lane
    python3 -I tools/ci-watch/full_lane_watch.py --selftest
Environment: GITHUB_REPOSITORY (owner/name), GH_TOKEN (not needed for
--dry-run on a public repository), ISSUE (default 3733).
"""
import argparse
import contextlib
import datetime
import io
import json
import os
import re
import sys
import urllib.request

API = "https://api.github.com"
HAND = "UI tests by hand"
FULL_LANE_EVENTS = ("workflow_dispatch", "schedule")
BOT = "github-actions[bot]"
STREAK = 10
# How a full lane that ran to an end (or out of time) finishes.
FINISHED = ("success", "failure", "cancelled", "timed_out")
RED = ("failure", "cancelled", "timed_out")


def is_red(run):
    """Whether `run` finished red: failed, or cut off at its time limit."""
    return bool(run) and run.get("conclusion") in RED


def ran_out(run):
    """Whether `run` was cut off (its time limit, or cancelled by hand)
    rather than failed."""
    return is_red(run) and run.get("conclusion") != "failure"


def request(path, token=None, body=None):
    request = urllib.request.Request(API + path, data=json.dumps(body).encode() if body is not None else None)
    request.add_header("Accept", "application/vnd.github+json")
    if token:
        # Not sent on to where a job's log redirects: the storage there
        # refuses a request with both its own signature and a token.
        request.add_unredirected_header("Authorization", f"Bearer {token}")
    if body is not None:
        request.add_header("Content-Type", "application/json")
    return urllib.request.urlopen(request, timeout=60)


def api(path, token=None, body=None):
    with request(path, token, body) as response:
        return json.load(response)


TEST_FAILURE = re.compile(r"error: -\[(?:\w+\.)?(\w+) (\w+)\]")


def failed_tests_in(log):
    """The tests XCTest reports failed in a job's log, as "Class/test"."""
    return sorted({f"{match[0]}/{match[1]}" for match in TEST_FAILURE.findall(log)})


def failed_tests(jobs, read_log):
    """The tests that failed in the failed `jobs`, or None when a failed
    job's log could not be read."""
    tests = set()
    for job in jobs:
        if not is_red(job):
            continue
        try:
            log = read_log(job["id"])
        except Exception as error:  # noqa: BLE001 - any failure leaves the jobs to say it
            print(f"Could not read the log of job {job['id']}: {error}")
            return None
        tests.update(failed_tests_in(log))
    return sorted(tests)


def is_full_lane(run):
    return (
        run.get("head_branch") == "main"
        and run.get("event") in FULL_LANE_EVENTS
        and not (run.get("display_title") or "").startswith(HAND)
    )


def bot_full_lane(runs, now, hours):
    """The newest full lane of main that github-actions[bot] started and
    that finished green or red (cut off included) in the `hours` before
    `now` (an aware datetime), which no workflow_run told about; `None` when there is none."""
    since = now - datetime.timedelta(hours=hours)
    def finished(r):
        return datetime.datetime.fromisoformat(r["updated_at"].replace("Z", "+00:00"))
    found = [r for r in runs if is_full_lane(r) and (r.get("actor") or {}).get("login") == BOT
             and r.get("status") == "completed" and r.get("conclusion") in FINISHED
             and since <= finished(r) < now]
    return max(found, key=lambda r: r["created_at"]) if found else None


def failed_jobs(jobs):
    """The red jobs' names: a job cut off at its time limit reads cancelled."""
    return sorted(job["name"] for job in jobs if is_red(job))


def news(run, failed, previous, streak_failed, tests=None, streak_tests=None):
    """The comment's headline for `run` after `previous` (None when there is
    no earlier full lane), or None when there is nothing new to say.
    `streak_failed` is every job that failed in the red runs before `run`
    back to the last green one, `streak_tests` every test (None when a log
    could not be read), `tests` the tests that failed in `run`."""
    if run.get("conclusion") == "success":
        return "main 的 full lane 綠了" if is_red(previous) else None
    if not is_red(run):
        return None
    if not is_red(previous):
        return "main 的 full lane 紅了（逾時或被取消）" if ran_out(run) else "main 的 full lane 紅了"
    if set(failed) - set(streak_failed):
        return "main 的 full lane 還是紅的，又有 job 紅了"
    if tests is not None and streak_tests is not None and set(tests) - set(streak_tests):
        return "main 的 full lane 還是紅的，又有測試紅了"
    return None


def clean(text):
    # No mention of anyone, whatever a job name holds.
    return text.replace("@", "＠")


def comment(run, failed, previous, streak_failed, headline, tests=None, streak_tests=None):
    lines = [f"**{headline}**（自動留言，`full-lane-watch.yml`，決策 329）", ""]
    lines.append(f"- run：{run['html_url']}（`{run['head_sha'][:7]}`，{run.get('event')}，{run.get('created_at')}）")
    if ran_out(run):
        lines.append("- 沒跑完：跑到時限被中止（GitHub 把逾時記成 cancelled），或有人手動取消")
    if failed:
        lines.append("- 紅的 job：" + "、".join(f"`{name}`" for name in failed))
    if tests:
        lines.append("- 紅的測試：" + "、".join(f"`{name}`" for name in tests))
    if previous:
        state = "紅，逾時或被取消" if ran_out(previous) else "紅" if is_red(previous) else "綠"
        lines.append(f"- 上一次 full lane：{previous['html_url']}（`{previous['head_sha'][:7]}`，{state}）")
        new = sorted(set(failed) - set(streak_failed))
        if streak_failed and new and is_red(run):
            lines.append("- 這一段紅燈裡之前沒紅過的：" + "、".join(f"`{name}`" for name in new))
        new_tests = sorted(set(tests or []) - set(streak_tests or []))
        if streak_tests and new_tests and is_red(run):
            lines.append("- 這一段紅燈裡之前沒紅過的測試：" + "、".join(f"`{name}`" for name in new_tests))
    if ran_out(run):
        lines += ["", "先看是哪個 job 跑到時限、停在哪一個測試：卡住的測試當失敗查（私有素材庫 `docs/planning/HANDOFF.md` §1.2「full lane 紅了」）；手動取消的要再手動起一輪。有自己的一輪綠 full lane 以前不發版。"]
    elif is_red(run):
        lines += ["", "照私有素材庫 `docs/planning/HANDOFF.md` §1.2「full lane 紅了」查：失敗的測試與行號、和上一次綠的比、交給可疑 PR 的 session。修好以前不發版。"]
    else:
        lines += ["", "要發版的 commit 仍要有自己的一輪綠 full lane（HANDOFF §1.2）。"]
    return clean("\n".join(lines))


def earlier_full_lanes(runs, run):
    """The full lanes of main that finished green or red before `run`, newest first."""
    earlier = [r for r in runs if is_full_lane(r) and r["id"] != run["id"] and r.get("status") == "completed"
               and r.get("conclusion") in FINISHED and r["created_at"] < run["created_at"]]
    return sorted(earlier, key=lambda r: r["created_at"], reverse=True)


def newer_full_lanes(runs, run):
    """The full lanes of main created after `run` that finished green or red."""
    return [r for r in runs if is_full_lane(r) and r["id"] != run["id"] and r.get("status") == "completed"
            and r.get("conclusion") in FINISHED and r["created_at"] > run["created_at"]]


def compared_with(attempt_before, earlier):
    """What `run` is compared with: its own attempt before when it was
    re-run and that attempt finished green or red, else the full lane
    before it."""
    if attempt_before and attempt_before.get("conclusion") in FINISHED:
        return attempt_before
    return earlier[0] if earlier else None


def red_streak(earlier):
    """The red runs at the head of `earlier`, up to the first green one."""
    streak = []
    for r in earlier[:STREAK]:
        if not is_red(r):
            break
        streak.append(r)
    return streak


def exit_status(run):
    """1 when main's latest full lane, `run`, is red, so the watch's job is
    red with it; 0 when it is green (decision 2358)."""
    if not is_red(run):
        return 0
    print(f"::error::main's latest full lane is red ({run.get('conclusion')}): {run.get('html_url')}")
    return 1


def main(argv=None):
    parser = argparse.ArgumentParser(description="main 的 full lane 紅了、換了紅的 job、綠回來時在工作登記（#3733）留言。")
    parser.add_argument("--run", type=int, help="ios-build.yml 的 run id")
    parser.add_argument("--bot-hours", type=int, help="不給 --run 時：最近這幾小時內結束、github-actions[bot] 起的最新一次 full lane")
    parser.add_argument("--dry-run", action="store_true", help="只印出留言，不送出")
    parser.add_argument("--selftest", action="store_true")
    options = parser.parse_args(argv)
    if options.selftest:
        return selftest()
    if not options.run and not options.bot_hours:
        parser.error("--run or --bot-hours is required")
    repository = os.environ.get("GITHUB_REPOSITORY", "a91453/railway-game-ios")
    token = os.environ.get("GH_TOKEN")
    issue = int(os.environ.get("ISSUE", "3733"))
    if not options.run:
        listed = api(f"/repos/{repository}/actions/workflows/ios-build.yml/runs?branch=main&status=completed&per_page=50", token)["workflow_runs"]
        found = bot_full_lane(listed, datetime.datetime.now(datetime.timezone.utc), options.bot_hours)
        if found is None:
            print(f"No full lane of main that {BOT} started finished in the last {options.bot_hours} hours; nothing to say.")
            return 0
        options.run = found["id"]
        print(f"Run {options.run}: the newest full lane {BOT} started, finished in the last {options.bot_hours} hours.")

    run = api(f"/repos/{repository}/actions/runs/{options.run}", token)
    if not is_full_lane(run):
        print(f"Run {options.run} is not a full lane of main ({run.get('event')}, {run.get('head_branch')}, {run.get('display_title')!r}); nothing to say.")
        return 0
    runs = api(f"/repos/{repository}/actions/workflows/ios-build.yml/runs?branch=main&status=completed&per_page=50", token)["workflow_runs"]
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    newer = newer_full_lanes(runs, run)
    if newer:
        text = f"Run {run['id']} ({run.get('conclusion')}): a newer full lane ({newer[0]['id']}) has finished, so this is not main's latest; no comment."
        print(text)
        if summary:
            with open(summary, "a", encoding="utf-8") as out:
                out.write(text + "\n")
        return 0
    earlier = earlier_full_lanes(runs, run)
    attempt = run.get("run_attempt") or 1
    attempt_before = api(f"/repos/{repository}/actions/runs/{run['id']}/attempts/{attempt - 1}", token) if attempt > 1 else None
    previous = compared_with(attempt_before, earlier)
    def read_log(job_id):
        with request(f"/repos/{repository}/actions/jobs/{job_id}/logs", token) as response:
            return response.read().decode("utf-8", "replace")

    all_jobs = lambda r: api(f"/repos/{repository}/actions/runs/{r['id']}/jobs?per_page=100&filter=latest", token)["jobs"]
    run_jobs = all_jobs(run)
    failed = failed_jobs(run_jobs)
    tests = failed_tests(run_jobs, read_log) if is_red(run) else None
    streak_failed, streak_tests = [], None
    if is_red(run):
        streak_jobs = [all_jobs(r) for r in red_streak(earlier)]
        if previous is attempt_before and is_red(attempt_before):
            # The jobs of the attempt before, not of the run's latest attempt.
            streak_jobs.append(api(f"/repos/{repository}/actions/runs/{run['id']}/attempts/{attempt - 1}/jobs?per_page=100", token)["jobs"])
        streak_failed = sorted({name for jobs in streak_jobs for name in failed_jobs(jobs)})
        if tests is not None:
            streak_tests = set()
            for jobs in streak_jobs:
                found = failed_tests(jobs, read_log)
                if found is None:
                    streak_tests = None
                    break
                streak_tests.update(found)
            streak_tests = sorted(streak_tests) if streak_tests is not None else None
    headline = news(run, failed, previous, streak_failed, tests, streak_tests)
    if headline is None:
        text = f"Run {run['id']} ({run.get('conclusion')}): nothing new since the last full lane ({previous['id'] if previous else 'none'}); no comment."
        print(text)
        if summary:
            with open(summary, "a", encoding="utf-8") as out:
                out.write(text + "\n")
        return exit_status(run)
    body = comment(run, failed, previous, streak_failed, headline, tests, streak_tests) + "\n"
    print(body)
    if summary:
        with open(summary, "a", encoding="utf-8") as out:
            out.write(body)
    if options.dry_run:
        print(f"(dry run: not posted to #{issue})")
        return exit_status(run)
    posted = api(f"/repos/{repository}/issues/{issue}/comments", token, {"body": body})
    print(f"Posted: {posted.get('html_url')}")
    return exit_status(run)


def selftest():
    def run(id, conclusion, created, event="workflow_dispatch", title="iOS App Build", branch="main"):
        return {"id": id, "conclusion": conclusion, "status": "completed", "created_at": created, "event": event,
                "display_title": title, "head_branch": branch, "head_sha": f"{id:040x}", "html_url": f"https://example.invalid/{id}"}

    green, red = run(1, "success", "2026-10-20T10:00:00Z"), run(2, "failure", "2026-10-20T14:00:00Z")
    a, b = ["Xcode UI tests, second (iOS Simulator)"], ["Xcode UI tests, lessons (iOS Simulator)"]
    assert news(red, a, green, []) == "main 的 full lane 紅了"
    assert news(red, a, None, []) == "main 的 full lane 紅了"
    assert news(red, a, run(0, "failure", "x"), a) is None, "the same red again is no news"
    assert news(red, a, run(0, "failure", "x"), a + b) is None, "fewer red jobs is no news"
    assert news(red, a + b, run(0, "failure", "x"), a) == "main 的 full lane 還是紅的，又有 job 紅了"
    assert news(green, [], run(0, "failure", "x"), a) == "main 的 full lane 綠了"
    assert news(green, [], run(0, "success", "x"), []) is None
    # Decision 2358: a run cut off at its time limit reads cancelled, and is red.
    cut = run(3, "cancelled", "2026-10-20T15:00:00Z")
    assert news(cut, a, green, []) == "main 的 full lane 紅了（逾時或被取消）"
    assert news(dict(cut, conclusion="timed_out"), a, None, []) == "main 的 full lane 紅了（逾時或被取消）"
    assert news(cut, a, red, a) is None, "cut off in the jobs that were red is no news"
    assert news(cut, a + b, red, a) == "main 的 full lane 還是紅的，又有 job 紅了"
    assert news(red, a, cut, a) is None
    assert news(green, [], cut, a) == "main 的 full lane 綠了"
    assert news(run(3, "startup_failure", "x"), [], green, []) is None
    # The same red jobs, a test in them red that was not before.
    t, u = ["SettingsUITests/testA"], ["MapInteractionTests/testB"]
    assert news(red, a, run(0, "failure", "x"), a, t + u, t) == "main 的 full lane 還是紅的，又有測試紅了"
    assert news(red, a, run(0, "failure", "x"), a, t, t + u) is None, "the same or fewer red tests is no news"
    assert news(red, a, run(0, "failure", "x"), a, t + u, None) is None, "an unread log leaves it to the jobs"
    assert news(red, a, run(0, "failure", "x"), a, None, t) is None
    assert news(red, a, green, [], t, None) == "main 的 full lane 紅了"
    log = ("2026-10-25T12:49:32Z /Users/runner/RailwayGameApp/UITests/MapInteractionTests.swift:288: error: "
           "-[RailwayGameUITests.MapInteractionTests testTheStationTagsPencilRenamesAtOnce] : XCTAssertEqual failed\n"
           "Test Case '-[RailwayGameUITests.MapInteractionTests testTheStationTagsPencilRenamesAtOnce]' failed (75.153 seconds).\n"
           "/x/SettingsUITests.swift:82: error: -[RailwayGameUITests.SettingsUITests testTheCityPreviewLoadsItsPageAndCloses] : x\n")
    assert failed_tests_in(log) == ["MapInteractionTests/testTheStationTagsPencilRenamesAtOnce",
                                    "SettingsUITests/testTheCityPreviewLoadsItsPageAndCloses"], failed_tests_in(log)
    jobs = [{"id": 1, "conclusion": "failure"}, {"id": 2, "conclusion": "success"}]
    assert failed_tests(jobs, lambda id: log) == failed_tests_in(log)
    def unreadable(id):
        raise OSError("gone")
    assert failed_tests(jobs, unreadable) is None
    assert failed_tests([{"id": 2, "conclusion": "success"}], unreadable) == []

    hand = run(4, "failure", "2026-10-20T15:00:00Z", title="UI tests by hand: RailwayGameUITests/MapInteractionTests")
    pr = run(5, "failure", "2026-10-20T15:00:00Z", event="pull_request")
    other = run(6, "failure", "2026-10-20T15:00:00Z", branch="claude/bisect-x")
    nightly = run(7, "success", "2026-10-20T16:00:00Z", event="schedule")
    assert [is_full_lane(r) for r in (green, hand, pr, other, nightly)] == [True, False, False, False, True]
    newest = run(8, "failure", "2026-10-20T17:00:00Z")
    earlier = earlier_full_lanes([green, red, hand, pr, other, nightly, newest, run(9, "cancelled", "2026-10-20T16:30:00Z")], newest)
    assert [r["id"] for r in earlier] == [9, 7, 2, 1], earlier
    assert [r["id"] for r in red_streak(earlier)] == [9]
    assert red_streak(earlier[1:]) == []
    assert [r["id"] for r in red_streak(earlier[2:])] == [2]

    # A red full lane re-run green is "green again": it is compared with its
    # own red attempt, not the green run before it.
    rerun = dict(red, conclusion="success", run_attempt=2)
    assert news(rerun, [], compared_with(dict(red), [green]), a) == "main 的 full lane 綠了"
    assert compared_with(None, [green]) is green and compared_with(None, []) is None
    assert compared_with(cut, [green]) is cut
    assert compared_with(run(2, None, "x"), [green]) is green
    # A re-run of an older full lane says nothing once a newer one finished.
    assert [r["id"] for r in newer_full_lanes([green, red, hand, nightly, newest], red)] == [7, 8]
    assert [r["id"] for r in newer_full_lanes([green, red, run(10, "cancelled", "2026-10-20T18:00:00Z")], red)] == [10]

    # The morning look: the bot's newest full lane of the last day only.
    def by(r, login, updated):
        return dict(r, actor={"login": login}, updated_at=updated)
    now = datetime.datetime(2026, 12, 4, 21, 47, tzinfo=datetime.timezone.utc)
    night = by(run(11, "failure", "2026-12-03T19:30:00Z"), BOT, "2026-12-03T22:00:00Z")
    later = by(run(12, "success", "2026-12-04T09:00:00Z"), BOT, "2026-12-04T10:40:00Z")
    person = by(run(13, "failure", "2026-12-04T12:00:00Z"), "a91453", "2026-12-04T13:40:00Z")
    old = by(run(14, "failure", "2026-12-03T10:00:00Z"), BOT, "2026-12-03T11:40:00Z")
    gone = by(run(15, "cancelled", "2026-12-04T11:00:00Z"), BOT, "2026-12-04T11:10:00Z")
    hand_bot = by(hand, BOT, "2026-12-04T12:00:00Z")
    assert bot_full_lane([night, later, person, old, hand_bot], now, 24) is later
    assert bot_full_lane([night, person, old], now, 24) is night
    assert bot_full_lane([person, old], now, 24) is None
    assert bot_full_lane([person, old, gone], now, 24) is gone, "one cut off, alone in the day, is told about"
    assert bot_full_lane([night, later, gone], now, 24) is gone

    assert failed_jobs([{"name": "b", "conclusion": "failure"}, {"name": "a", "conclusion": "timed_out"},
                        {"name": "c", "conclusion": "success"}, {"name": "d", "conclusion": "skipped"},
                        {"name": "e", "conclusion": "cancelled"}]) == ["a", "b", "e"]
    text = comment(red, ["job @claude"], green, [], "main 的 full lane 紅了")
    assert "@" not in text and "planning/HANDOFF.md` §1.2" in text and "https://example.invalid/1" in text, text
    text = comment(red, a, run(0, "failure", "x"), a, "main 的 full lane 還是紅的，又有測試紅了", sorted(t + u), t)
    assert "紅的測試：`MapInteractionTests/testB`、`SettingsUITests/testA`" in text, text
    assert "之前沒紅過的測試：`MapInteractionTests/testB`" in text, text
    text = comment(cut, a, red, a + b, "main 的 full lane 紅了（逾時或被取消）")
    assert "跑到時限被中止" in text and "，紅）" in text and "修好以前不發版" not in text, text
    assert "，紅，逾時或被取消）" in comment(red, a, cut, a, "x")

    # The whole run, with GitHub's answers made up: what it exits with, and
    # what it posts.
    def looked_at(latest, before, jobs):
        """`main`'s exit status for `latest` after `before`, and its comments."""
        posted = []
        def answer(path, token=None, body=None):
            if body is not None:
                posted.append(body["body"])
                return {}
            if "/jobs" in path:
                return {"jobs": jobs[int(path.split("/runs/")[1].split("/")[0])]}
            if "/workflows/" in path:
                return {"workflow_runs": [latest, before]}
            return latest
        def no_log(path, token=None, body=None):
            raise OSError("no log")
        kept = {name: globals()[name] for name in ("api", "request")}
        summary = os.environ.pop("GITHUB_STEP_SUMMARY", None)
        globals().update(api=answer, request=no_log)
        try:
            # Its lines (an ::error:: among them) are not this run's.
            with contextlib.redirect_stdout(io.StringIO()):
                return main(["--run", str(latest["id"])]), posted
        finally:
            globals().update(kept)
            if summary is not None:
                os.environ["GITHUB_STEP_SUMMARY"] = summary
    failed_job = [{"id": 1, "name": a[0], "conclusion": "failure"}]
    cut_job = [{"id": 2, "name": a[0], "conclusion": "cancelled"}]
    passed_job = [{"id": 3, "name": a[0], "conclusion": "success"}]
    status, posted = looked_at(cut, red, {3: cut_job, 2: failed_job})
    assert (status, posted) == (1, []), "red again in the same job: no comment, and still a red job"
    status, posted = looked_at(red, green, {2: failed_job, 1: passed_job})
    assert status == 1 and len(posted) == 1, (status, posted)
    status, posted = looked_at(run(4, "success", "2026-10-20T18:00:00Z"), cut, {4: passed_job, 3: cut_job})
    assert status == 0 and "main 的 full lane 綠了" in posted[0], (status, posted)
    status, posted = looked_at(run(4, "success", "2026-10-20T18:00:00Z"), green, {4: passed_job, 1: passed_job})
    assert (status, posted) == (0, [])
    print("selftest：all cases passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
