#!/usr/bin/env python3
"""How much CI does a draft pull request get? (decision 2433)

    draft-ci-guard.py [--live]   prints the mode for $GITHUB_OUTPUT
    draft-ci-guard.py --gate     a draft's verdict in ci.yml's gate: always red
    draft-ci-guard.py --selftest

ci.yml, ios-build.yml and android-probe.yml each ask it on a pull request;
no other event does. The modes:

- `full`: a ready pull request, a draft labelled `full-ci`, any other event.
  Only the mode is printed, so every job runs as swift-shards.sh decided.
- `wip_skip`: a draft put aside. Its title says 未完成, 交接, WIP (a word of
  its own) or DO NOT MERGE, or it is labelled `wip` or `no-ci`. Nothing is
  built or tested.
- `draft_fast`: any other draft. The Swift build, the number check and a
  light set of shards; the JVM tests of the Android app; no Mac, no emulator,
  no APK, no stack frames.

A draft in the last two modes never gets a green gate: --gate exits 1 without
waiting for ios-build.yml, and ios-build.yml's draft-hold job is red, so a
gate that does wait (ci.yml re-run alone after `full-ci` was added) cannot
take a run without a Mac build for one that passed. Marking the pull request
ready starts all three again (ready_for_review).

Reads EVENT_NAME, PR_DRAFT, PR_TITLE, PR_LABELS (separated by spaces or new
lines), and from ci.yml SHARD_TIER and SHARD_MATRIX_FILE, the file that holds
the matrix of swift-shards.sh decide (or SHARD_MATRIX_JSON, the matrix itself,
when no file is named; Linux takes at most 128 KiB in one variable, decision
2577). --live asks GitHub for the pull request as it is now (GH_TOKEN,
GITHUB_REPOSITORY, PR), because a re-run gets the event it first had; the
variables hold when GitHub does not answer. A matrix that cannot be read is
left alone, with mode=full. Standard library only.
"""
import contextlib
import io
import json
import os
import re
import subprocess
import sys
import tempfile

FULL, FAST, SKIP = "full", "draft_fast", "wip_skip"
FULL_LABEL = "full-ci"
SKIP_LABELS = ("wip", "no-ci")
# Letters and digits of ASCII only: Chinese beside WIP is not part of the word.
SKIP_TITLE = re.compile(r"未完成|交接|(?<![A-Za-z0-9_])WIP(?![A-Za-z0-9_])|DO\s+NOT\s+MERGE", re.IGNORECASE)
# Tiers swift-shards.sh has already narrowed, whatever their number of jobs.
LIGHT_TIERS = ("none", "notes", "affected")
LIGHT_SHARDS = 6
FAST_SELECTED = 4
FAST_OTHER = 2


def decide_mode(event, draft, title, labels):
    """The mode, and why in a few words (never the title itself)."""
    if event != "pull_request":
        return FULL, f"event {event or 'unknown'}"
    if draft != "true":
        return FULL, "not a draft"
    labels = {label.lower() for label in labels}
    if FULL_LABEL in labels:
        return FULL, f"a draft labelled {FULL_LABEL}"
    for label in SKIP_LABELS:
        if label in labels:
            return SKIP, f"a draft labelled {label}"
    found = SKIP_TITLE.search(title)
    if found:
        return SKIP, f"a draft whose title says {' '.join(found.group().split())}"
    return FAST, "a draft"


def light_matrix(tier, text):
    """The matrix a draft runs, or None to leave it as it is. ValueError when
    it is not a matrix of shards."""
    matrix = json.loads(text)
    include = matrix.get("include") if isinstance(matrix, dict) else None
    if not isinstance(include, list) or not include or not all(
        isinstance(job, dict) and isinstance(job.get("shard"), str) for job in include
    ):
        raise ValueError("no list of shards")
    if tier in LIGHT_TIERS or len(include) <= LIGHT_SHARDS:
        return None
    selected = [job for job in include if job["shard"].startswith("selected")]
    return {"include": selected[:FAST_SELECTED] or include[:FAST_OTHER]}


def matrix_text(env):
    """The matrix swift-shards.sh decided, or "" when none is given (the iOS
    and Android runs). ValueError when the file it should be in gives none."""
    path = env.get("SHARD_MATRIX_FILE", "")
    if not path:
        return env.get("SHARD_MATRIX_JSON", "")
    try:
        with open(path, encoding="utf-8") as file:
            text = file.read()
    except OSError as error:
        raise ValueError(f"no file: {type(error).__name__}") from error
    if not text.strip():
        raise ValueError("an empty file")
    return text


def outputs(env):
    """The lines for $GITHUB_OUTPUT, and what to say about them."""
    mode, why = decide_mode(
        env.get("EVENT_NAME", ""), env.get("PR_DRAFT", "").strip().lower(), env.get("PR_TITLE", ""), env.get("PR_LABELS", "").split()
    )
    extra = {}
    if mode == SKIP:
        extra = {"swift": "false", "docs": "false", "tier": "none"}
    elif mode == FAST:
        try:
            text = matrix_text(env)
            light = light_matrix(env.get("SHARD_TIER", ""), text) if text else None
        except ValueError as error:
            mode, why = FULL, f"the shard matrix cannot be read ({error})"
        else:
            if light:
                extra = {"matrix": json.dumps(light, separators=(",", ":"))}
                why += f"; tier {env.get('SHARD_TIER') or 'unknown'} cut to {len(light['include'])} shards"
    lines = {"mode": mode, "draft_fast": str(mode == FAST).lower(), "wip_skip": str(mode == SKIP).lower(), **extra}
    return lines, f"{mode} ({why})"


def read_live(env):
    """env with the pull request's draft state, title and labels of now."""
    try:
        reply = subprocess.run(
            ["gh", "api", f"repos/{env['GITHUB_REPOSITORY']}/pulls/{int(env['PR'])}"],
            check=True, capture_output=True, text=True, timeout=60,
        )
        return with_pull(env, json.loads(reply.stdout))
    except (KeyError, TypeError, ValueError, OSError, subprocess.SubprocessError) as error:
        print(f"::warning::Could not read the pull request ({type(error).__name__}); using what the event said.", file=sys.stderr)
        return env


def with_pull(env, pull):
    return {
        **env,
        "PR_DRAFT": "true" if pull["draft"] else "false",
        "PR_TITLE": pull["title"],
        "PR_LABELS": "\n".join(label["name"] for label in pull["labels"]),
    }


HOW = "準備審合時請點擊 Ready for review（會自動觸發完整 CI、iOS App Build 與 Android probe），或加上 `full-ci` 標籤後重新推送，或把三支 workflow 都 Re-run all jobs。"


def gate_text(mode, tier):
    if mode == SKIP:
        return "WIP／交接草稿：未跑任何建置與測試", f"這個草稿的標題或標籤標明還沒完成（決策 2433），所以沒有占用 Runner，也不能合併。{HOW}"
    if mode == FAST:
        return "Draft 輕量快檢已完成，不是完整 CI", f"草稿該跑的輕量檢查都通過了（tier {tier or '?'}），但草稿不跑完整分片與 iOS App Build，所以不能合併（決策 2433）。{HOW}"
    return "Draft gate", f"不認得的模式 '{mode}'，不能合併（決策 2433）。"


def gate(env):
    title, text = gate_text(env.get("DRAFT_MODE", ""), env.get("TIER", ""))
    print(f"::error title={title}::{text}")
    if env.get("GITHUB_STEP_SUMMARY"):
        with open(env["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as summary:
            summary.write(f"### {title}\n\n{text}\n")
    return 1


def selftest():
    failures = []

    def check(what, got, want):
        print(f"{'ok  ' if got == want else 'FAIL'} {what}" + ("" if got == want else f": got {got!r}, want {want!r}"))
        if got != want:
            failures.append(what)

    def shards(count, name="campaigns", **more):
        return json.dumps({"include": [{"shard": f"{name}-{k}", **more} for k in range(1, count + 1)]})

    def run(title="feat: a station", labels="", draft="true", event="pull_request", tier="full", matrix=shards(28)):
        return outputs({"EVENT_NAME": event, "PR_DRAFT": draft, "PR_TITLE": title, "PR_LABELS": labels, "SHARD_TIER": tier, "SHARD_MATRIX_JSON": matrix})[0]

    def names(lines):
        return [job["shard"] for job in json.loads(lines["matrix"])["include"]] if "matrix" in lines else None

    only_full = {"mode": FULL, "draft_fast": "false", "wip_skip": "false"}
    only_fast = {"mode": FAST, "draft_fast": "true", "wip_skip": "false"}
    skipped = {"mode": SKIP, "draft_fast": "false", "wip_skip": "true", "swift": "false", "docs": "false", "tier": "none"}

    for title in ("超車排進時刻表（決策 2416，未完成，交接）", "未完成：月台", "交接：高架橋", "WIP: a station", "[WIP] a station",
                  "［決策 1］（WIP）車站", "車站wip版", "wip", "a station - do not merge", "DO NOT  MERGE: a station"):
        check(f"a draft titled {title!r} is skipped", run(title), skipped)
    for title in ("swipe to turn the map", "WIPE the cache", "wip2 naming", "完成月台", "merge the maps"):
        check(f"a draft titled {title!r} is not", run(title)["mode"], FAST)
    for labels in ("wip", "no-ci", "enhancement\nWIP", "a b no-ci"):
        check(f"a draft labelled {labels!r} is skipped", run(labels=labels), skipped)
    check("a label that only contains wip is not one", run(labels="wiper no-cities")["mode"], FAST)

    check("a draft's full tier keeps two shards", names(run()), ["campaigns-1", "campaigns-2"])
    parts = json.dumps({"include": [{"shard": f"selected-{k}", "part": f"{k}/24"} for k in range(1, 25)]})
    heavy = run(tier="presentation", matrix=parts)
    check("a draft's presentation tier keeps four parts", names(heavy), ["selected-1", "selected-2", "selected-3", "selected-4"])
    check("... with their parts", json.loads(heavy["matrix"])["include"][3], {"shard": "selected-4", "part": "4/24"})
    check("... on one line, nothing else changed", ("\n" in heavy["matrix"], {k: v for k, v in heavy.items() if k != "matrix"}), (False, only_fast))
    mixed = json.dumps({"include": json.loads(shards(6))["include"] + [{"shard": "selected"}]})
    check("selected shards come first", names(run(matrix=mixed)), ["selected"])
    check("six shards stay as they are", run(tier="fixtures", matrix=shards(6, "selected")), only_fast)
    check("seven do not", len(names(run(tier="fixtures", matrix=shards(7, "selected")))), 4)
    for tier in LIGHT_TIERS:
        check(f"a draft's {tier} tier stays as it is", run(tier=tier, matrix=shards(10, "selected")), only_fast)
    check("a draft with no matrix to look at (the iOS and Android runs)", run(tier="", matrix=""), only_fast)

    check("a draft labelled full-ci runs everything", run(labels="bug full-ci"), only_full)
    check("full-ci goes before wip and the title", run("WIP 未完成", labels="wip no-ci full-ci"), only_full)
    check("a ready pull request runs everything", run(draft="false"), only_full)
    check("a ready pull request titled WIP and labelled no-ci too", run("WIP 交接", labels="no-ci", draft="false"), only_full)
    check("a draft state nobody gave is not a draft", run(draft=""), only_full)
    notes = json.dumps({"include": [{"shard": "selected", "part": "1/1"}]})
    check("a ready release-notes pull request keeps its fast lane", run("chore: 0.9.0 whats new", draft="false", tier="notes", matrix=notes), only_full)
    for event in ("push", "schedule", "workflow_dispatch", ""):
        check(f"event {event!r} runs everything", run("WIP", labels="wip", event=event), only_full)
    for broken in ("{", "[]", "{}", '{"include":[]}', '{"include":[1]}', '{"include":[{"part":"1/2"}]}', "null"):
        check(f"a matrix {broken!r} is left alone, in full", run(matrix=broken), only_full)
    check("a skipped draft does not read the matrix", run("WIP", matrix="{"), skipped)

    # Decision 2577: the matrix in a file, as ci.yml gives it, through a real
    # process: 550 KB in a variable and Linux does not even start one.
    with tempfile.TemporaryDirectory() as folder:
        path = os.path.join(folder, "shard-matrix.json")

        def write(text):
            with open(path, "w", encoding="utf-8") as file:
                file.write(text)

        def process(tier, **more):
            env = {**os.environ, "EVENT_NAME": "pull_request", "PR_DRAFT": "true", "PR_TITLE": "feat: a station", "PR_LABELS": "",
                   "SHARD_TIER": tier, "SHARD_MATRIX_FILE": path, **more}
            done = subprocess.run([sys.executable, "-I", os.path.abspath(__file__)], env=env, capture_output=True, text=True, timeout=60)
            return done.returncode, dict(line.split("=", 1) for line in done.stdout.splitlines())

        huge = json.dumps({"include": [{"shard": f"selected-{k}", "tests": "AClassOfTests " * 1700, "part": f"{k}/24"} for k in range(1, 25)]})
        check("the long matrix is over 550 KB", len(huge) > 550_000, True)
        write(huge)
        check("a 550 KB matrix in a file: an affected tier stays as it is", process("affected"), (0, only_fast))
        code, lines = process("presentation")
        check("... and a presentation tier is cut to four parts", (code, names(lines)), (0, ["selected-1", "selected-2", "selected-3", "selected-4"]))
        check("... each job whole", json.loads(lines["matrix"])["include"], json.loads(huge)["include"][:4])
        check("a ready pull request with it runs everything", process("affected", PR_DRAFT="false"), (0, only_full))
        write(shards(28))
        check("the file goes before the variable", names(process("full", SHARD_MATRIX_JSON=parts)[1]), ["campaigns-1", "campaigns-2"])
        check("no file named: the variable is read", names(process("presentation", SHARD_MATRIX_FILE="", SHARD_MATRIX_JSON=parts)[1]),
              ["selected-1", "selected-2", "selected-3", "selected-4"])
        for broken in ("", "{"):
            write(broken)
            check(f"a file that holds {broken!r} is left alone, in full", process("full"), (0, only_full))
        os.remove(path)
        check("so is a file that is not there", process("full"), (0, only_full))

    event_env = {"EVENT_NAME": "pull_request", "PR_DRAFT": "true", "PR_TITLE": "WIP", "PR_LABELS": ""}
    pull = {"draft": True, "title": "WIP", "labels": [{"name": "full-ci"}]}
    check("a label added since the event is seen", outputs(with_pull(event_env, pull))[0], only_full)
    check("so is a draft made ready", outputs(with_pull(event_env, {**pull, "draft": False, "labels": []}))[0], only_full)

    for mode, says in ((SKIP, "WIP"), (FAST, "Ready for review"), ("", "不能合併"), (FULL, "不能合併")):
        # Not to the log: GitHub would show the error as one of this job.
        with contextlib.redirect_stdout(io.StringIO()) as said:
            verdict = gate({"DRAFT_MODE": mode, "TIER": "full"})
        check(f"the draft gate is red for mode {mode!r} and says why", (verdict, says in said.getvalue()), (1, True))

    # The three workflows, as text: what keeps a draft from going green.
    here = os.path.dirname(os.path.abspath(__file__))
    text = {}
    for name in ("ci", "ios-build", "android-probe"):
        with open(os.path.join(here, "..", "workflows", f"{name}.yml"), encoding="utf-8") as file:
            text[name] = file.read()
        check(f"{name}.yml runs again when a draft is made ready", "    types: [opened, synchronize, reopened, ready_for_review]\n" in text[name], True)
    red, wait = text["ci"].find("draft-ci-guard.py --gate"), text["ci"].find("swift-shards.sh ios-gate")
    check("ci.yml's gate turns a draft red before it would wait for iOS", 0 < red < wait, True)
    check("ci.yml writes the matrix to a file for this script", '>"$RUNNER_TEMP/shard-matrix.json"\n' in text["ci"]
          and "\n          SHARD_MATRIX_FILE: ${{ runner.temp }}/shard-matrix.json\n" in text["ci"], True)
    check("no step of ci.yml gets the matrix in a variable",
          re.findall(r"^ {6,}[A-Z][A-Z_]*: .*outputs\.matrix.*$", text["ci"], re.M), [])
    ios = re.split(r"\n  (?=[a-z][a-z-]*:\n)", text["ios-build"])
    jobs = {job.split(":", 1)[0]: job for job in ios}
    for name in ("pick", "build", "ipad-tutorial"):
        check(f"ios-build.yml's {name} job is held for a draft", "needs.changes.outputs.draft-hold != 'true'" in jobs.get(name, ""), True)
    check("ios-build.yml's run of a held draft is red", "needs.changes.outputs.draft-hold == 'true'" in jobs.get("draft-hold", "") and "exit 1" in jobs["draft-hold"], True)

    print(f"{len(failures)} failed" if failures else "every case holds")
    return 1 if failures else 0


def main(arguments):
    if arguments == ["--selftest"]:
        return selftest()
    if arguments == ["--gate"]:
        return gate(dict(os.environ))
    if arguments not in ([], ["--live"]):
        print(__doc__, file=sys.stderr)
        return 2
    env = dict(os.environ)
    if arguments and env.get("EVENT_NAME") == "pull_request":
        env = read_live(env)
    lines, said = outputs(env)
    print(f"Draft tiering (decision 2433): {said}.", file=sys.stderr)
    for key, value in lines.items():
        print(f"{key}={value}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
