#!/usr/bin/env python3
"""Check that the repository's skills load in every agent we use.

One copy of each skill lives in `.agents/skills/<name>/SKILL.md`, the folder
the open Agent Skills format uses and that Codex and Antigravity read on
their own. Claude Code reads only `.claude/skills/`, so each skill has a
symlink there, `.claude/skills/<name> -> ../../.agents/skills/<name>`
(`.agents/skills/README.md`).

Checks:
- every skill folder has a SKILL.md that starts with `---` frontmatter;
- `name` is set and equals the folder name (Codex needs it; lowercase
  letters, digits and hyphens, at most 64 characters, as the format says);
- `description` is set and at most 1,024 characters (the format's limit;
  Claude Code cuts at 1,536, Codex and Antigravity at 1,024);
- every skill has its `.claude/skills/<name>` symlink pointing at it, and
  nothing else is in `.claude/skills/`;
- SKILL.md is at most 46,080 bytes (Antigravity reads no more in one go);
  over 24,000 bytes is a warning (Antigravity cuts the preloaded body there).

Usage:
  python3 -I tools/skills/check_skills.py            # check, exit 1 on a problem
  python3 -I tools/skills/check_skills.py --fix      # also make missing symlinks
  python3 -I tools/skills/check_skills.py --root DIR # another checkout
"""

import argparse
import os
import re
import sys

NAME = re.compile(r"^[a-z0-9]+(-[a-z0-9]+)*$")
MAX_DESCRIPTION = 1024
MAX_BYTES = 46080
WARN_BYTES = 24000


def frontmatter(text):
    """The `key: value` pairs of the leading `---` block, or None."""
    lines = text.split("\n")
    if not lines or lines[0].strip() != "---":
        return None
    fields = {}
    for line in lines[1:]:
        if line.strip() == "---":
            return fields
        m = re.match(r"^([A-Za-z][A-Za-z0-9_-]*):\s*(.*)$", line)
        if m:
            value = m.group(2).strip()
            if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
                value = value[1:-1]
            fields[m.group(1)] = value
    return None


def check(root, fix):
    errors, warnings = [], []
    source = os.path.join(root, ".agents", "skills")
    links = os.path.join(root, ".claude", "skills")
    if not os.path.isdir(source):
        return [f"{source} is missing"], warnings
    skills = sorted(
        d for d in os.listdir(source)
        if os.path.isdir(os.path.join(source, d)) and not os.path.islink(os.path.join(source, d))
    )
    for name in skills:
        path = os.path.join(source, name, "SKILL.md")
        rel = os.path.relpath(path, root)
        if not os.path.isfile(path):
            errors.append(f"{rel}: missing")
            continue
        raw = open(path, "rb").read()
        text = raw.decode("utf-8")
        fields = frontmatter(text)
        if fields is None:
            errors.append(f"{rel}: no frontmatter (the file must start with a `---` block)")
            continue
        if fields.get("name") != name:
            errors.append(f"{rel}: name is {fields.get('name')!r}, must be the folder name {name!r}")
        if not NAME.match(name) or len(name) > 64:
            errors.append(f"{rel}: folder name must be lowercase letters, digits and hyphens, at most 64")
        description = fields.get("description", "")
        if not description:
            errors.append(f"{rel}: description is empty")
        elif len(description) > MAX_DESCRIPTION:
            errors.append(f"{rel}: description is {len(description)} characters, at most {MAX_DESCRIPTION}")
        if len(raw) > MAX_BYTES:
            errors.append(f"{rel}: {len(raw)} bytes, at most {MAX_BYTES}; move detail into a references/ file")
        elif len(raw) > WARN_BYTES:
            warnings.append(f"{rel}: {len(raw)} bytes; Antigravity preloads only the first {WARN_BYTES}")

        link = os.path.join(links, name)
        target = os.path.join("..", "..", ".agents", "skills", name)
        if os.path.islink(link):
            if os.readlink(link) != target:
                errors.append(f".claude/skills/{name}: points at {os.readlink(link)!r}, must be {target!r}")
        elif os.path.exists(link):
            errors.append(f".claude/skills/{name}: a real folder; the skill's only copy is .agents/skills/{name}")
        elif fix:
            os.makedirs(links, exist_ok=True)
            os.symlink(target, link)
            print(f"made .claude/skills/{name} -> {target}")
        else:
            errors.append(f".claude/skills/{name}: symlink missing (run with --fix)")

    if os.path.isdir(links):
        for entry in sorted(os.listdir(links)):
            if entry not in skills:
                errors.append(f".claude/skills/{entry}: no skill .agents/skills/{entry}; put skills in .agents/skills")
    return errors, warnings


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--root", default=os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")))
    parser.add_argument("--fix", action="store_true", help="make missing .claude/skills symlinks")
    args = parser.parse_args()
    errors, warnings = check(args.root, args.fix)
    for w in warnings:
        print(f"warning: {w}")
    for e in errors:
        print(f"error: {e}")
    if errors:
        return 1
    print("skills ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
