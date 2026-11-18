# Policy pack

- `profiles.yml` approval profiles; `gates.yml` abstract gates for adapters.
- `pr.rego` merge decision; empty `deny` set = allowed. Tests in `pr_test.rego`.
- Input: `{config: {profile, agent_accounts, break_glass_users, sensitive_paths}, pr: {author, approvals[{user}], checks[{name,required,status}], changed_paths[], code_owner_approved, hours_since_last_push, break_glass{requested,invoker,reason}}}`.
- Data: load `profiles.yml` so `data.profiles` exists.
- Run tests: `opa test core/policy -v` (status: see below).

Status: rules written, **not yet executed** (OPA could not be run in the authoring session). Run the tests before relying on them.
