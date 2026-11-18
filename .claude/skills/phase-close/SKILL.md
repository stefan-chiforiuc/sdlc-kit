---
name: phase-close
description: Close a roadmap phase - run the harness, update the plan, commit and push. Use when a phase's deliverables are done.
---
1. Run `OPA=<path> sh tests/run-all.sh` (fetch OPA with `sh tools/get-opa.sh` if needed). Stop on any FAIL and fix first.
2. Ask `gate-reviewer` to review the phase diff; address findings.
3. Mark the phase done in `docs/03-plan.md`; keep docs within size limits.
4. Commit (Conventional Commits) and push to the working branch. Do not open a PR unless asked.
5. Report: what shipped, harness result, anything unverified.
