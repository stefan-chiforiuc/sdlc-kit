# Architecture: core + extensions

Core is small and neutral. Everything else is an extension that plugs in at a named point.

```
core/            neutral: AGENTS.md, templates, policy rules, profiles, gate definitions
adapters/
  platform/      github/ (first), gitlab/, azure-devops/ ...
  agent/         claude-code/ (first), copilot/, cursor/, codex/ ...
  stack/         presets: lint/test/build per language (added only when needed)
  deploy/        environment + approval wiring per target (k8s, cloud, ...)
installer/       sdlc.sh, sdlc.ps1
generator/       agent skill that tailors the above to a repo
```

## Extension contract
Each adapter is a folder with a `manifest.yml` declaring:
- `kind`: platform | agent | stack | deploy
- `detect`: how to recognize the target (files, remote URL)
- `provides`: files to install, settings to apply, checks to run
- `satisfies`: which core gates it implements (e.g. `human-approval`, `no-bypass`)

The core defines gates abstractly (what must hold). An adapter proves how it holds on its platform.
`sdlc check` fails if a selected platform adapter does not satisfy every mandatory gate, so a new platform cannot silently weaken the rules.

## Rules
- Core never imports adapter-specific names.
- New adapter = new folder + manifest + tests; no core change needed.
