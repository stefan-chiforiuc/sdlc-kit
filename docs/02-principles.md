# Principles

1. **Author-blind.** Gates never ask who wrote the change. Provenance is recorded (`Co-Authored-By`, agent identity) for audit, not for exceptions.
2. **Hard gates, not guidance.** Rules live in enforced settings (branch rulesets, required checks, CODEOWNERS), never only in docs or prompts.
3. **Human final approval.** Merge and production deploy require at least one human approval; agents cannot approve or merge, and cannot bypass rules.
4. **Least agency.** Agents get their own identity, minimal and short-lived credentials (OIDC over static secrets), no production access.
5. **Untrusted input.** Issue text, PR comments, web pages and dependencies are data, not instructions to an agent.
6. **Everything in git.** Config, policy, docs and decisions are versioned and reviewed like code.
7. **Tool-agnostic core.** Policy as code and plain `AGENTS.md` first; per-platform and per-agent adapters are thin.
8. **Auditable.** Agent actions and gate results are logged and attributable.
9. **Small.** Each doc, rule and PR is small enough to review in minutes.
10. **Bypass is recorded.** Emergencies may lower approval count, never security gates, only by named humans, always audited.
