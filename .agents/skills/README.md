# Skills 共用的 skill

Every agent in this repository reads the same skills (owner, 2026-12-03:
「如果skill都專門for Claude那我換家很不方便」). Each folder here is one skill in
the open [Agent Skills](https://agentskills.io) format: a `SKILL.md` with
`name` and `description` frontmatter, then Markdown, and any scripts or
references beside it.

| Agent | Where it loads skills from | How it gets these |
| --- | --- | --- |
| Codex | `.agents/skills/` in each folder from where it starts up to the repository root, and `~/.agents/skills/` | reads this folder by itself |
| Antigravity (app and CLI) | `.agents/skills/` (and the older `.agent/skills/`) up to the repository root, and `~/.gemini/config/skills/` | reads this folder by itself |
| Claude Code (cloud and Mac) | `.claude/skills/` up to the repository root, and `~/.claude/skills/` | `.claude/skills/<name>` is a symlink to `../../.agents/skills/<name>` |
| Any other agent | — | reads `AGENTS.md`, which names the skills to read by hand |

So `.claude/skills/art-style/SKILL.md`, the path written all over this
repository, and `.agents/skills/art-style/SKILL.md` are the same file.

每個 skill 只有一份,放這裡;Codex 與 Antigravity 直接讀這個資料夾,Claude Code
讀 `.claude/skills/`,那裡每個 skill 都是指回這裡的符號連結。

## Adding or changing a skill 加或改 skill

1. Make `.agents/skills/<name>/SKILL.md`. `name` is the folder's name
   (lowercase letters, digits, hyphens); `description` says what the skill is
   for and when to use it, at most 1,024 characters (Codex and Antigravity
   cut longer ones). Keep `SKILL.md` under 24,000 bytes where it can be
   (Antigravity preloads only that much) and put long detail in a
   `references/` file beside it.
2. Run `python3 -I tools/skills/check_skills.py --fix`: it makes the
   `.claude/skills/<name>` symlink and checks every skill. The
   `Skills check` workflow runs the same check on a pull request.
3. Never put a real folder or a copy in `.claude/skills/`: two copies drift
   (a hand copy made for Codex on 2026-11-13 was already out of date by
   December).
4. Write the steps for any agent. Where a step needs a Claude-only tool or
   frontmatter field, say what to do without it, so another agent can
   still follow the skill.

Skills that belong to the owner's account rather than to this repository
(for example `duet-dispatch`) live in `a91453/railway-assets-private-2`
`shared-skills/`, with a script that installs them for each agent on the
Mac.
