# Conventions

- Branches: `feat/…`, `fix/…`, `docs/…`; agents use `claude/…` or `agent/…`.
- Commits: Conventional Commits (`feat:`, `fix:`, `docs:`, `chore:`), one logical change each.
- Docs: one topic per file, under ~80 lines, numbered when order matters, English, tables over prose.
- Decisions: add `docs/adr/NNNN-title.md` (Context, Decision, Consequences; ≤ 20 lines).
- Every behavior change updates the relevant doc in the same commit.
- Open questions go in `docs/03-plan.md`; resolve them via an ADR.
- End of every phase: run `sh tests/run-all.sh` (needs `opa`; set `OPA=`). It must print `HARNESS PASS` before the phase is closed. New phases add their checks to it.
