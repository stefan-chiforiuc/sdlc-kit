# Using the core (Phase 1)

Copy into your repo, then:

1. `core/templates/AGENTS.md` -> `AGENTS.md`; fill "Project facts".
2. `core/templates/.github/*` -> `.github/`; `core/templates/CODEOWNERS` -> `CODEOWNERS` (replace owners with humans or human teams).
3. Hooks: `git config core.hooksPath core/hooks` (needs only git; works in Git for Windows).
4. Policy: edit `core/policy/profiles.yml` (`profile`, `agent_accounts`, `break_glass_users`).

Check a PR decision (empty `deny` = allowed):

```
opa eval -d core/policy -i core/examples/pr-denied.json 'data.sdlc.pr.deny'
```

Agent approvals never count; author never counts (except `solo`, after the delay).
The installer (Phase 5) will automate steps 1-4.
