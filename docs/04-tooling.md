# Tooling landscape

Candidates, not final. Versions and current status must be verified before adoption (Phase 1+). "Neutral" = works on any platform.

| Need | Candidate | Scope | Notes |
|---|---|---|---|
| Agent instructions | [AGENTS.md](https://agents.md) | neutral | Open format; Claude Code reads `CLAUDE.md`, so import AGENTS.md from it (verify) |
| Secrets | gitleaks, GitHub push protection | neutral / GH | pre-commit + CI |
| SAST | Semgrep, CodeQL | neutral / GH | start with Semgrep for neutrality |
| Dependencies | OSV-Scanner, Dependabot/Renovate, dependency-review | neutral / GH | pin action SHAs |
| SBOM | Syft (CycloneDX/SPDX) | neutral | attach to release |
| Provenance/signing | Sigstore cosign, SLSA generator | neutral / GH | Phase 7 |
| Policy as code | OPA/Conftest | neutral | asserts repo settings and PR metadata |
| Posture | OpenSSF Scorecard | neutral | gate on individual checks, not total score |
| Hooks | pre-commit, commitlint | neutral | |
| Agent controls | Claude Code permissions/hooks, sandboxing | agent | deny prod access, force PR flow |
| Threat model | OWASP Top 10 for Agentic Applications | doc | map each risk to a gate |

## Verified against official docs (2026-11-18)

| Claim | Result | Source |
|---|---|---|
| Claude Code reads AGENTS.md | Yes, in place of CLAUDE.md; `@AGENTS.md` import in CLAUDE.md also works | [memory](https://code.claude.com/docs/en/memory) |
| Skills live in `.claude/skills/<name>/SKILL.md`; commands still work | Yes | [skills](https://code.claude.com/docs/en/skills) |
| Subagents in `.claude/agents/*.md`, `tools` comma-separated | Yes | [sub-agents](https://code.claude.com/docs/en/sub-agents) |
| PreToolUse hook: stdin JSON `tool_input.command`, exit 2 blocks | Yes. A crashing hook does NOT block unless `onFailure: "block"` (needs recent Claude Code) | [hooks](https://code.claude.com/docs/en/hooks) |
| Deny rules beat allow; `Bash(x:*)` valid at end | Yes. Deny rules are not a security boundary (other invocation forms bypass) | [permissions](https://code.claude.com/docs/en/permissions) |
| Hook JSON `permissionDecision` allows `allow`/`deny`/`ask`/`defer`; `disableAllHooks` exists and only managed settings can force hooks on | Yes | [hooks](https://code.claude.com/docs/en/hooks) |
| Copilot reads `.github/copilot-instructions.md` and AGENTS.md | Yes | [GitHub docs](https://docs.github.com/en/copilot/how-tos/copilot-on-github/customize-copilot/add-custom-instructions/add-repository-instructions) |

Consequence: client-side guards are convenience; server-side rules (Phase 3) are the gate.

## Pin policy (ADR 0014)
- Actions: full commit SHA plus `# vX.Y.Z`; `core/gates/deps.sh` and the harness enforce it.
- Scanners in CI: `tools/get-scanners.sh DEST` installs gitleaks, osv-scanner and syft at pinned versions with SHA-256 checks, and semgrep by version (no hash lock yet). Prints the `bin` dir.
- Update by hand in a PR after `verify-tool` (new version, checksum from the upstream checksum file, license).

## Research notes
Sources were mostly vendor blogs; treat as consensus signals, confirm in official docs:
- [Agent guardrails and approval tiers (Always/Ask/Never)](https://apptension.com/guides/ai-coding-harness-setup-agents-md-mcp-and-team-guardrails)
- [OWASP agentic risks for coding agents](https://www.legitsecurity.com/blog/from-chatbot-to-code-threat-owasps-agentic-ai-top-10-and-the-specialized-risks-of-coding-agents)
- [OpenSSF Scorecard overview](https://apiiro.com/glossary/openssf-scorecard/)
