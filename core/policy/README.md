# Policy pack

- `profiles.yml` approval profiles; `gates.yml` abstract gates for adapters.
- `pr.rego` merge decision; empty `deny` set = allowed. Tests in `pr_test.rego`.
- Input: `{config: {profile, agent_accounts, break_glass_users, sensitive_paths, break_glass_followup_days?}, pr: {author, head_sha, approvals[{user}], checks[{name,required,status}], changed_paths[], code_owner_approved, hours_since_last_push, break_glass{requested,invoker,reason}, local_gates{result,strict,sha}}}`.
- Check status: `success`, `failure`/`pending` (never bypassable), `unavailable` (real CI outage only; the platform adapter must map only a genuine outage to it).
- `local_gates` is parsed by the adapter from `.sdlc/out/attestation` (`sdlc-gates: PASS <sha> strict=1 ...`). Unavailable checks need `PASS`, `strict`, and `sha == head_sha`; break-glass does not waive it.
- Output: `deny` (empty = allowed) and `audit` (always record: unavailable-check merges, break-glass use). The adapter must open the audit issue.
- Data: load `profiles.yml` so `data.profiles` exists.
- Run tests: `opa test core/policy -v`. Last run: all pass (OPA 1.22.4, SHA-256 verified).
