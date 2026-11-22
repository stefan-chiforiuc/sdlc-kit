# Agent adapters (Phase 4)

Agents get the same gates as humans. Adapters (`adapters/agent/*`) add client-side convenience controls and instructions; the gates that count are server-side (docs/09). Install with `--agent claude,copilot,cursor,codex` (docs/10).

Each adapter declares every control in `core/policy/agent-controls.yml`: `enforced` (no known bypass class), `partial` (common forms blocked, known bypasses), `advisory` (instructions only), `unsupported`. The harness requires `enforced`/`partial` to have a test that names the control.

| Control | claude-code | copilot | cursor | codex / AGENTS.md |
|---|---|---|---|---|
| instructions-loaded | advisory | advisory | advisory (unverified) | advisory (unverified) |
| no-direct-push-default | partial | unsupported | unsupported | unsupported |
| no-hook-bypass | partial | unsupported | unsupported | unsupported |
| no-merge-approve | partial | unsupported | unsupported | unsupported |
| no-platform-admin | partial | unsupported | unsupported | unsupported |
| protect-sdlc-config | partial | unsupported | unsupported | unsupported |
| ask-sensitive-paths | partial | unsupported | unsupported | unsupported |
| team-spawn-rules | partial | unsupported | unsupported | unsupported |

**Claude Code**: `spawn.sh` (PreToolUse for Agent|Task) applies the team spawn rules (docs/13). `guard.sh` (PreToolUse for Bash and Edit|Write|NotebookEdit) parses git commands and blocks pushes to the default branch (refspecs, `+`, quotes, `-C`/`-c`, protected current branch), force pushes, skipped hooks (incl. abbreviations, `commit -n`, `core.hooksPath`, `GIT_CONFIG*`), PR merge/approve, ruleset `apply`, and edits to `.sdlc/`, `.claude/settings*.json`, `.claude/hooks/`, `.git/`; it prompts a human for CODEOWNERS, `.github/`, AGENTS.md, CLAUDE.md, skills, agents, `.cursor/` and any prefix in `.sdlc/guard-ask-paths`. Also `CLAUDE.md`, skills `pr-ready` and `verify-tool`, agent `gate-reviewer`, and an optional audit hook (`audit.sh`, docs/12). `check` fails if the guard is not wired (both matchers, `onFailure=block`), if a team is installed (`.sdlc/team/`) without the `Agent|Task` spawn hook, or if project/local settings set `disableAllHooks`. Until a team is installed, `spawn.sh` has no effect (docs/13 Limits).

**Copilot / Cursor / Codex**: pointer files to AGENTS.md only (Copilot path verified in GitHub docs; Cursor format unverified; Codex needs no file).

Known gaps (guard is a seatbelt, not a boundary):
- Script interpreters writing files indirectly (`python script.py`), aliases, other API clients, symlinks, and env tricks beyond `GIT_CONFIG*` can evade it. git inside `( )`, `$( )`, backticks and `{ }` is parsed; `--no-verify` is blocked in any command, but other git flags behind `$g`, an alias, a shell function or a variable verb (`git $X`) are not seen. Any git command that names `.sdlc`/`.claude`/`.git` and contains a write verb word (reset, rm, stash, switch, ...) is blocked, even read-only ones like `git log --grep reset -- .sdlc`.
- Command text inside quotes is matched too: `echo "git push origin main"` is blocked. Only quoted `-m`/`--message` payloads of a command that starts exactly `git commit`/`git tag` (no global options before the verb, no `push`) are exempt, found by a small quote-aware tokenizer; nothing is exempt if the command has a backslash, a heredoc or a `#` comment, nor a payload starting with `-` or a double-quoted one containing `$` or a backtick. Backslash-newline continuations are joined as bash does. Heredoc bodies are always checked, so write long commit messages to a file and use `git commit -F <file>`. `;`, `&` or `|` inside a quoted message still splits segments, so unusual layouts can false-positive.
- Worktrees: `.claude/worktrees/<name>/` is treated as an ordinary working tree (the prefix is replaced before the protected-path checks, so `.sdlc`, `.git`, `.claude/hooks` inside it stay protected). `.claude/worktrees`, a bare `.claude/worktrees/<name>` (file tools) and `..` paths stay blocked; the prefix is not stripped when the command has `.`/`..` segments, `cd` to a variable, `~` or `-`, `dirname`, `realpath`, `readlink`, `$PWD`, `--git-dir`, `--show-toplevel` and similar. `git worktree add|remove|move|prune|lock|unlock|repair` naming `.claude` is blocked (a human removes worktrees); `list` is allowed. Not verified live. Symlinks or junctions inside a worktree and runtime-built paths evade it.
- Ref moves are only partly blocked: `update-ref` (all forms), `symbolic-ref` except one-ref reads, `remote set-head`, `branch -f/-m/-M/-c/-C/-d/-D` on main, master, the detected default, HEAD, `origin/*` or `refs/*`, branches or tags created with such names (they shadow the refs `spawn.sh` reads), fetch/pull refspecs writing `refs/remotes/*`, `HEAD`, globs or protected branches, `--refmap=`, and push destinations `refs/remotes/*` or `HEAD`. With `-C`, `--git-dir`, `--work-tree` or after `cd`, a bare push, `HEAD`/`@` push targets and checkout of a protected branch are blocked (the hook's branch may differ). `git config alias.*` and `-c alias.*` are blocked. Not covered: refs shared across worktrees, pre-existing aliases, `include.path`, hooks or tools that write refs, `git replace`, and false positives from the verb anywhere (`git log --grep update-ref`). A human runs `git remote set-head origin -a`.
- Unparsable command JSON is blocked (fail closed). `\u` JSON escapes, literal `\uXXXX`, and any `$'...'` with a backslash escape are blocked; escaped backslashes (Windows `C:\Users\...`) are not. Backtick push targets are blocked.
- Covered only by pattern, not by parsing: `gh api`/`curl` calls to merge, review or change rulesets/branch protection (REST paths, a few GraphQL mutations). Other API clients are not.
- User settings, `--settings` flags and managed settings can override project hooks; `check` cannot see them. Org-wide enforcement needs Claude Code managed settings.
- The block path was confirmed live once; "ask" and the rest were tested with sample hook JSON only.
- `check` wiring is a structural grep in `sdlc.sh` (exact JSON parsing in `sdlc.ps1`, unverified). `.sdlc/config` is editable, so an installed guard is checked even if `agent=` omits it.
- A modified guard fails `check` (hash-tracked); a human changes it in a reviewed PR. In this repo the guard also protects its own copy, so syncing it needs a human.

Add an agent: `adapters/agent/<name>/manifest.yml` declaring all controls (+ files), wire it into both installers' `--agent` list and `check`.
