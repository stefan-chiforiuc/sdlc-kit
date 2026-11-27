# Host facts (Windows dev host)

Known limits of this host. Agents read this first and state the relevant limits in their result instead of re-probing.

| Limit | Blocks |
|---|---|
| OPA not installed | policy tests and `HARNESS PASS` from `tests/run-all.sh` |
| `python3` is the Windows Store stub | settings-json and spawn-wired checks in `tests/run-all.sh` |
| pwsh runs refused by the permission classifier | `tests/installer.ps1` |
| MSYS `ln -s` copies, never links | symlink-based tests |

Runnable here: `sh tests/team.sh`, `sh tests/toil.sh`, `sh tests/agent-claude.sh`, `sh tests/installer.sh`. Never report a blocked check as passed; name it as not run.

## Getting OPA (human action)
`tools/get-opa.sh` is Linux amd64 only (pinned v1.22.4). On Windows:
1. Download `opa_windows_amd64.exe` from the v1.22.4 release of `open-policy-agent/opa` on GitHub.
2. Verify its SHA-256 against the `.sha256` file published in the same release.
3. Run `OPA=<path>/opa_windows_amd64.exe sh tests/run-all.sh`; it must print `HARNESS PASS`.

## Getting Python (human action)
`winget install -e --id Python.Python.3.12`, then disable the Store alias: Settings > Apps > Advanced app settings > App execution aliases, turn off the `python.exe` and `python3.exe` entries.
