# Installer (Phase 5)

Run from a checkout of this kit, against your project (a git repo). Linux / Git Bash:
`sh installer/sdlc.sh init --dry-run` then `sh installer/sdlc.sh init --owners @org/team`
Windows: `powershell -File installer\sdlc.ps1 init --dry-run` (PowerShell 7.6 verified 2026-11-22; Windows PowerShell 5.1 last verified 2026-11-20; see below; `pwsh -File` also works).

| Command / flag | Effect |
|---|---|
| `init` | Install the kit; detects platform (from the host of `origin`, not its path; a known host without an adapter is named and installs as `none`) and stack (report only) |
| `check` | Managed files intact, hooks on, AGENTS.md, the last CODEOWNERS rule matching `.sdlc/` has an owner (last match wins; `.github/CODEOWNERS` is read first, GitLab's rules are in `18-gitlab-adapter.md`; no later ownerless rule under `.sdlc/`) and no configured agent is an owner, gates pass; prints license opt-out and profile/break-glass/agent settings; non-zero on any problem |
| `--dry-run` | Print `COPY/UPDATE/KEEP/SKIP` actions, write nothing |
| `--profile team\|small\|solo` | Approval profile written to `.sdlc/policy/profiles.yml` (once) |
| `--owners @org/team` | Create CODEOWNERS (humans only); omitted = TODO, not a placeholder file |
| `--agent claude,copilot,cursor,codex` | Install agent adapters (docs/11); remembered in `.sdlc/config` |
| `--team core\|full\|none` | Agent team (docs/13). Default: from `team=` in `.sdlc/config` on re-init, else `core` with `--agent claude`, else `none`; recorded as `team=` in `.sdlc/config` |
| `--license none` | Opt out of the LICENSE gate (recorded) |
| `--force` / `--no-hooks` / `--platform none` | Restore modified kit files / skip hooks / skip adapter |

Also installs `.sdlc/generator/` (repo inspector and tailoring rubric, hash-tracked; docs/16) and, with `--agent claude`, the user-invoked `/sdlc-tailor` skill (not yet verified under PowerShell). Also installs `.sdlc/release/` (release, verify, audit report; docs/12) and a `allowed_signers` trust-anchor template (copied once). Safety: refuses to write through symlinks; never overwrites your files; kit files you modified are kept and `check` flags them; existing `core.hooksPath` is respected (ADR 0007).
Team: `core` or `full` installs `.sdlc/team/{roles,lanes,specialists}.yml` (managed, hash-tracked) and, with `--agent claude`, the role agents into `.claude/agents/` (project files, never overwritten); `full` adds the specialists. `none` installs neither (gate-reviewer stays). `check` runs the team check when MANIFEST tracks the team or `.sdlc/config` says `team=core|full`, and fails if the MANIFEST lacks a team file. The spawn hook is required whenever `.sdlc/team/roles.yml` exists. Downgrading (`init --team none` after core) never deletes `.sdlc/team/`; `check` then fails with "exists but is not tracked" until you remove it or re-run `init --team core`. Init adds a TODO if `.gitignore` lacks `.agent-work/` (the blackboard); it never edits `.gitignore`.
On GitLab the templates go to `.gitlab/merge_request_templates/` and `.gitlab/issue_templates/`.

After init: review `.sdlc/adapters/<platform>/apply.sh plan`, fill `AGENTS.md`, set `break_glass_users` and `agent_accounts`, commit `.sdlc/`.

`check` is drift detection, not tamper-proofing: anyone who can edit the kit can edit `MANIFEST`. The real control is a code owner reviewing every `.sdlc/` change (CODEOWNERS must cover it) plus server-side rules. `check` runs gates only when kit files are intact; do not run it on an untrusted checkout. `--owners` accepts any `@name`; "humans only" is enforced only for accounts listed in `agent_accounts` (flow list `[a, b]`).

Windows status: `tests/installer.ps1` verified 2026-11-22 under PowerShell 7.6.10 (82 checks), and 2026-12-23 on Linux with PowerShell 7.4.6 and a `git.exe` link to git (139 checks; not on Windows); Windows PowerShell 5.1 last verified 2026-11-20 (59 checks), not re-run since. The test runs `sdlc.ps1` under whichever engine runs the test. Symlink refusal is not tested on Windows. Scripts need `git add --chmod=+x` for Linux users (init prints it).
Do not pipe a download into a shell; clone the kit at a tag and run the script (our sast gate forbids it).
