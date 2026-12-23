# SDLC Kit

A drop-in, agent-agnostic Software Development Life Cycle for **existing** projects.
Humans and AI agents go through the same gates, and **a human always gives the final approval**.
Native tooling only (`sh`, `git`, OpenSSH): no Node or Python needed in your project.

## How it works

```
anyone (human or agent) -> branch -> PR
   local:   hooks (commit lint, secrets) + gates (secrets, SAST, deps, license, SBOM), pre-push
   server:  ruleset on the default branch: 2 human approvals, code owners, required checks, no bypass;
            production environments can require a human reviewer (never an agent) and deploy only from protected branches (see docs/09 limits)
   agents:  own identity, no admin; client-side guard where the tool supports it (convenience, not the gate)
   release: signed tag -> signed bundle + provenance, verifiable offline; humans only (key custody)
```
Gates never ask who wrote the change. Who did it is recorded (commit trailers, audit log), not special-cased.

## Quick start (Linux / Git Bash)

```sh
git clone <this-kit> ~/sdlc                                # once
cd your-project                                            # must be a git repo
sh ~/sdlc/installer/sdlc.sh init --dry-run --owners @org/team --agent claude   # see what would change
sh ~/sdlc/installer/sdlc.sh init --owners @org/team --agent claude             # install into .sdlc/
git add -A && git commit -m "chore: install sdlc kit"      # hooks are now active
sh ~/sdlc/installer/sdlc.sh check                          # drift, hooks, CODEOWNERS, agent wiring, gates
SDLC_REPO=org/your-project sh .sdlc/adapters/github/apply.sh plan   # review, then a human admin runs: apply --yes
```
Then fill in `AGENTS.md` ("Project facts") and set `break_glass_users` / `agent_accounts` in `.sdlc/policy/profiles.yml`.
The installer never overwrites your files; re-running it updates only kit files you have not modified.
`check` fails the license gate if the project has no LICENSE file: add one, or install with `--license none`.

| Option | Effect |
|---|---|
| `--profile team\|small\|solo` | `team`: 2 human approvals (default). `small`: 1 non-author. `solo`: 1 + delay, for one maintainer |
| `--agent claude,copilot,cursor,codex` | Agent adapters (Claude Code gets a guard hook, skills and a reviewer agent) |
| `--license none` | Opt out of the LICENSE gate (recorded) |
| `--platform none` | Skip the GitHub adapter |

Windows PowerShell: `installer\sdlc.ps1` mirrors the shell installer but is **unverified** (never run on Windows).

## Day to day
- Gates: `sh .sdlc/gates/run.sh` (`SDLC_STRICT=1` fails when optional scanners are missing).
- Emergencies: recorded, human-only break-glass (ADR 0004); a CI outage is not a free pass (ADR 0005).
- Release: `git tag -s v1.2.3`, then `sh .sdlc/release/release.sh ...`; verify with `verify.sh` ([docs/12](docs/12-release-audit.md)).
- History: `sh .sdlc/release/audit-report.sh` shows how much is agent-assisted.

## Honest status
Verified here (Linux, `sh tests/run-all.sh`): policy rules, gates, hooks, installer, GitHub adapter (offline, stub `curl`, incl. plan-limit handling), Claude guard (sample hook input), release signing and verification (real OpenSSH keys). The PowerShell installer is verified on Windows PowerShell 5.1 and 7.6.
Not verified: gates, hooks and release scripts on Windows beyond the installer, a live end-to-end Claude session beyond one confirmed block, hosted CI on the now-public repo (strict scanners, Scorecard and release attestation workflows exist, not yet confirmed green; see ADR 0014), Cursor/Codex formats, applying rulesets to a live repo (first planned on this repo, see the plan).
Agent-side controls are labelled `enforced` / `partial` / `advisory` / `unsupported`; client hooks are `partial` at best. Releases carry a self-attested statement, not SLSA.

## Docs
Start with [what is the SDLC](docs/01-what-is-sdlc.md) and [principles](docs/02-principles.md); the [plan](docs/03-plan.md) tracks phases and open items.

| Doc | Purpose |
|---|---|
| [04-tooling](docs/04-tooling.md) | Tool landscape, claims verified against official docs |
| [05-architecture](docs/05-architecture.md) | Core + adapters extension model (platforms, agents, stacks, deploy targets) |
| [06-core-usage](docs/06-core-usage.md), [08-gates](docs/08-gates.md) | Templates, hooks, policy, gates |
| [09-github-adapter](docs/09-github-adapter.md) | Rulesets, drift check, audit issues |
| [10-installer](docs/10-installer.md) | Installer options and safety |
| [11-agent-adapters](docs/11-agent-adapters.md) | Agent controls and known gaps |
| [12-release-audit](docs/12-release-audit.md) | Signed releases, provenance, audit |
| [13-agent-team](docs/13-agent-team.md) | Front desk, orchestrator, roles, graph |
| [14-agent-lanes](docs/14-agent-lanes.md) | Lanes, Ready/Done, budgets, re-routing |
| [15-host-facts](docs/15-host-facts.md) | Known host limits, getting OPA and Python on Windows |
| [17-bitbucket-trello](docs/17-bitbucket-trello.md) | Saved design, not built: Trello card to agent sandbox to Bitbucket PR |
| [18-kit-review](docs/18-kit-review.md) | Review of the kit: gaps, what to keep, cut and add (not decided) |
| [19-agent-sandbox-github](docs/19-agent-sandbox-github.md) | Saved setup: agents in a container with their own GitHub App |
| [07-self-review](docs/07-self-review.md), [adr/](docs/adr) | Audit of our own work; decisions |

## License
MIT, see [LICENSE](LICENSE).

## Working on the kit
`sh tools/get-opa.sh` (pinned, checksum-verified), then `OPA=<path> sh tests/run-all.sh` must print `HARNESS PASS` before a phase closes. Needs `ssh-keygen` for the release tests. Conventions: [docs/CONVENTIONS.md](docs/CONVENTIONS.md). Add a platform, agent, stack or deploy adapter by dropping a folder with a manifest under `adapters/` ([architecture](docs/05-architecture.md)).
