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

## Research notes
Sources were mostly vendor blogs; treat as consensus signals, confirm in official docs:
- [Agent guardrails and approval tiers (Always/Ask/Never)](https://apptension.com/guides/ai-coding-harness-setup-agents-md-mcp-and-team-guardrails)
- [OWASP agentic risks for coding agents](https://www.legitsecurity.com/blog/from-chatbot-to-code-threat-owasps-agentic-ai-top-10-and-the-specialized-risks-of-coding-agents)
- [OpenSSF Scorecard overview](https://apiiro.com/glossary/openssf-scorecard/)
