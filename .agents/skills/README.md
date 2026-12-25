# Skills 共用的 skill

Every coding agent in this repository reads the same skills. Each folder here is
one skill in the open [Agent Skills](https://agentskills.io) format: a `SKILL.md`
with `name` and `description` frontmatter, then Markdown, and any scripts or
references beside it.

| Loader convention | Where skills are loaded from | How it gets these |
| --- | --- | --- |
| Open `.agents/skills/` loaders | `.agents/skills/` from the working directory up to the repository root | reads this folder directly |
| `.claude/skills/` loaders | `.claude/skills/` up to the repository root | `.claude/skills/<name>` is a symlink to `../../.agents/skills/<name>` |
| Any other agent | — | reads `AGENTS.md`, which names the skills to read by hand |

So `.claude/skills/art-style/SKILL.md` and `.agents/skills/art-style/SKILL.md`
open the same file.

每個 skill 只有一份，放這裡；直接支援 `.agents/skills/` 的工具會自動讀取本資料夾，只讀
`.claude/skills/` 的工具則透過指回這裡的符號連結讀取。

## Adding or changing a skill 加或改 skill

1. Make `.agents/skills/<name>/SKILL.md`. `name` is the folder's name
   (lowercase letters, digits, hyphens, at most 64 characters); `description`
   says what the skill is for and when to use it, at most 1,024 characters.
   Keep `SKILL.md` under 24,000 bytes where it can be (and strictly within
   46,080 bytes) and put long detail in a `references/` file beside it.
2. Run `python3 -I tools/skills/check_skills.py --fix`: it makes the
   `.claude/skills/<name>` symlink and checks every skill. The
   `Skills check` workflow runs the same check on a pull request.
3. Never put a real folder or a copy in `.claude/skills/`: two copies drift
   quickly.
4. Write the steps in tool-agnostic form so any agent can follow the skill.
   Where a step uses a host-specific tool or frontmatter field, state the
   portable equivalent beside it.

Account-specific skills that do not belong in this public repository live in
the internal assets repository (`docs/ASSET_REPOSITORIES.md`) under
`shared-skills/`.
