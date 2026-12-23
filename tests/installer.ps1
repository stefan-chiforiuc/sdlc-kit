# Windows tests for installer/sdlc.ps1 (mirrors tests/installer.sh). Run: powershell -File tests\installer.ps1
# STATUS: verified 2026-11-22 under PowerShell 7.6.10 (82 checks) and 2026-12-23 on Linux with PowerShell 7.4.6 and a git.exe link (139 checks); Windows PowerShell 5.1 last verified 2026-11-20 (59 checks), not re-run since. Not covered here: symlink refusal (NoLink), guard.sh and audit.sh behaviour, exec bit (see tests/installer.sh).
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$I = Join-Path $root 'installer\sdlc.ps1'
$tmp = Join-Path ([IO.Path]::GetTempPath()) ("sdlc-test-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp | Out-Null
$script:failed = $false
# run sdlc.ps1 under the same engine as this test (powershell 5.1 or pwsh 7), so each run verifies that engine
$ps = (Get-Process -Id $PID).Path
Write-Output "info engine: $ps (PowerShell $($PSVersionTable.PSVersion))"
function Ok($m) { Write-Output "ok   $m" }
function Bad($m) { Write-Output "FAIL $m"; $script:failed = $true }
function Check($cond, $m) { if ($cond) { Ok $m } else { Bad $m } }
function Invoke-Git { $p = $ErrorActionPreference; $ErrorActionPreference = 'Continue'; try { & git.exe @args 2>$null } finally { $ErrorActionPreference = $p } }
function Sdlc { $p = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
  try { $o = & $ps -NoProfile -ExecutionPolicy Bypass -File $I @args 2>&1 | Out-String; $script:rc = $LASTEXITCODE; return $o } finally { $ErrorActionPreference = $p } }
function NewTarget($name, $remote) {
  $d = Join-Path $tmp $name; New-Item -ItemType Directory -Path $d | Out-Null; Set-Location $d
  Invoke-Git init -q . | Out-Null; Invoke-Git config user.email t@t | Out-Null; Invoke-Git config user.name t | Out-Null
  if ($remote) { Invoke-Git remote add origin $remote | Out-Null }
  '{}' | Set-Content package.json; 'hi' | Set-Content README.md; 'MIT' | Set-Content LICENSE
  Invoke-Git add -A | Out-Null; Invoke-Git commit -qm 'chore: init' | Out-Null
}
try {
  NewTarget 't1' 'https://github.com/acme/app.git'
  $o = Sdlc init --dry-run --owners '@acme/m'
  Check ($o -match '\[dry-run\] COPY   .sdlc/gates/run.sh') 'dry-run lists actions'
  Check ((-not (Test-Path .sdlc)) -and (-not (Test-Path AGENTS.md)) -and (-not (Invoke-Git config core.hooksPath))) 'dry-run writes nothing'

  $o = Sdlc init --owners '@acme/m' --agent claude
  Check ($o -match 'platform=github') 'detects github'
  Check ($o -match 'stack=node') 'detects node'
  foreach ($f in '.sdlc/gates/run.sh', '.sdlc/hooks/pre-push', '.sdlc/policy/pr.rego', '.sdlc/adapters/github/apply.sh', '.sdlc/MANIFEST', '.sdlc/config', 'AGENTS.md', 'CODEOWNERS', 'CLAUDE.md') { if (-not (Test-Path $f)) { Bad "missing $f" } }
  Check ((Invoke-Git config core.hooksPath) -eq '.sdlc/hooks') 'hooksPath set'
  Check ((Get-Content CODEOWNERS -Raw) -match '@acme/m') 'owners filled'
  $o = Sdlc init --owners '@acme/m' --agent claude
  Check ($o -match 'created=0 updated=0') 'second init is a no-op'

  Invoke-Git add -A | Out-Null
  $o = Sdlc check; Check (($script:rc -eq 0) -and ($o -match 'sdlc check: OK')) 'check passes on fresh install'

  # manifest format shared with sdlc.sh: "<64 hex>  <path>"
  Check ((Get-Content .sdlc/MANIFEST | Select-Object -First 1) -match '^[0-9a-f]{64}  \.sdlc/') 'manifest format'
  # LF endings in generated files
  Check (-not ([IO.File]::ReadAllText((Join-Path (Get-Location) '.sdlc/config')).Contains("`r"))) 'generated files use LF'

  # non-destructive
  NewTarget 't2' 'https://github.com/acme/app.git'
  'MY AGENTS' | Set-Content AGENTS.md; Invoke-Git add -A | Out-Null; Invoke-Git commit -qm 'chore: own' | Out-Null
  $o = Sdlc init --owners '@acme/m'
  Check ((Get-Content AGENTS.md -Raw).Trim() -eq 'MY AGENTS') 'existing AGENTS.md never overwritten'
  Check ($o -match 'SKIP   AGENTS.md') 'skip reported'

  # tamper detection and restore
  NewTarget 't3' 'https://github.com/acme/app.git'
  Sdlc init --owners '@a/b' | Out-Null; Invoke-Git add -A | Out-Null
  Add-Content .sdlc/gates/secrets.sh '# tampered'
  $o = Sdlc init --owners '@a/b'; Check ($o -match 'KEEP   .sdlc/gates/secrets.sh \(modified locally') 'locally modified kit file kept'
  $o = Sdlc check; Check (($script:rc -ne 0) -and ($o -match 'modified .sdlc/gates/secrets.sh')) 'check detects tampering'
  $o = Sdlc init --force --owners '@a/b'; Check ($o -match 'UPDATE .sdlc/gates/secrets.sh') '--force restores'

  # deleting MANIFEST must not bless tampering
  NewTarget 't3b' 'https://github.com/acme/app.git'
  Sdlc init --owners '@a/b' | Out-Null; Invoke-Git add -A | Out-Null
  Add-Content .sdlc/gates/secrets.sh 'echo pwn'; Remove-Item .sdlc/MANIFEST; Sdlc init --owners '@a/b' | Out-Null
  $o = Sdlc check; Check (($script:rc -ne 0) -and ($o -match 'modified .sdlc/gates/secrets.sh') -and ($o -match 'gates not run')) 'manifest deletion does not bless tampering'

  # CODEOWNERS must cover .sdlc/; settings surfaced
  NewTarget 't3c' 'https://github.com/acme/app.git'
  '/src/ @mine' | Set-Content CODEOWNERS; Invoke-Git add -A | Out-Null; Invoke-Git commit -qm 'chore: co' | Out-Null
  $o = Sdlc init; Check ($o -match "add '/.sdlc/ @owner'") 'init warns when CODEOWNERS lacks .sdlc/'
  Invoke-Git add -A | Out-Null; $o = Sdlc check; Check (($script:rc -ne 0) -and ($o -match 'does not give .sdlc/ an owner')) 'check fails when CODEOWNERS lacks .sdlc/'
  Check ($o -match 'info settings: profile=team') 'check surfaces effective settings'

  # missing option value
  $o = Sdlc init --owners; Check (($script:rc -ne 0) -and ($o -match 'missing value for --owners')) 'missing option value rejected'

  # user config preserved
  NewTarget 't4' 'https://github.com/acme/app.git'
  Sdlc init --profile small --owners '@a/b' | Out-Null
  Check ((Get-Content .sdlc/policy/profiles.yml -Raw) -match '(?m)^  profile: small') 'profile written'
  Add-Content .sdlc/policy/profiles.yml '# mine'
  Sdlc init --profile team --owners '@a/b' | Out-Null
  Check (((Get-Content .sdlc/policy/profiles.yml -Raw) -match '# mine') -and ((Get-Content .sdlc/policy/profiles.yml -Raw) -match '(?m)^  profile: small')) 'user config not overwritten'

  # hooksPath respected
  NewTarget 't5' 'https://github.com/acme/app.git'; Invoke-Git config core.hooksPath .husky | Out-Null
  $o = Sdlc init --owners '@a/b'
  Check (((Invoke-Git config core.hooksPath) -eq '.husky') -and ($o -match "already '.husky'")) 'existing hooksPath not overwritten'

  # validation
  Set-Location (Join-Path $tmp 't1')
  $o = Sdlc init --profile nope; Check ($script:rc -ne 0) 'bad profile rejected'
  $o = Sdlc init --owners "a;rm"; Check ($script:rc -ne 0) 'owners shell chars rejected'
  $o = Sdlc init --agent windsurf; Check ($script:rc -ne 0) 'unsupported agent rejected'
  $o = Sdlc init --license MIT; Check ($script:rc -ne 0) 'bad --license rejected'
  $o = Sdlc init --bogus; Check ($script:rc -ne 0) 'unknown option rejected'
  $o = Sdlc init --target $root; Check (($script:rc -ne 0) -and ($o -match 'kit itself')) 'kit as target rejected'

  # agent adapters (mirrors tests/installer.sh section 19)
  function Has($o, $s) { return ([string]$o).Contains($s) }
  function WriteText($p, $t) { [IO.File]::WriteAllText((Join-Path (Get-Location) $p), $t) }
  NewTarget 't22' 'https://github.com/acme/app.git'
  $o = Sdlc init --owners '@a/b' --agent 'claude,copilot,cursor,codex'
  $miss = $false
  foreach ($f in 'CLAUDE.md', '.claude/settings.json', '.claude/skills/pr-ready/SKILL.md', '.claude/skills/verify-tool/SKILL.md', '.claude/agents/gate-reviewer.md', '.github/copilot-instructions.md', '.cursor/rules/sdlc.mdc', '.sdlc/agents/claude-code/guard.sh', '.sdlc/agents/claude-code/settings.json') { if (-not (Test-Path $f)) { Bad "agent file missing: $f"; $miss = $true } }
  Check (-not $miss) 'agent files created'
  Check ((Get-Content .sdlc/config -Raw) -match '(?m)^agent=claude,copilot,cursor,codex') 'agents recorded in config'
  Check ((Get-Content .claude/settings.json -Raw) -match 'agents/claude-code/guard\.sh') 'guard installed and wired'
  Invoke-Git add -A | Out-Null
  $o = Sdlc check; Check (($script:rc -eq 0) -and (Has $o 'claude: guard hook wired') -and (Has $o 'copilot: instructions point') -and (Has $o 'cursor: rule points')) 'check verifies each configured agent'
  $o = Sdlc init --owners '@a/b'; Check ((Get-Content .sdlc/config -Raw) -match '(?m)^agent=claude,copilot,cursor,codex') 're-init keeps configured agents'
  Add-Content .sdlc/agents/claude-code/guard.sh '# x'
  $o = Sdlc check; Check (($script:rc -ne 0) -and (Has $o 'modified .sdlc/agents/claude-code/guard.sh')) 'tampered guard detected'
  Sdlc init --force --owners '@a/b' | Out-Null
  WriteText '.claude/settings.local.json' "{`"disableAllHooks`": true}`n"
  $o = Sdlc check; Check (($script:rc -ne 0) -and (Has $o 'hooks disabled in settings.local.json')) 'disableAllHooks detected'
  Remove-Item .claude/settings.local.json
  WriteText '.github/copilot-instructions.md' "no pointer here`n"
  $o = Sdlc check; Check (($script:rc -ne 0) -and (Has $o 'copilot: .github/copilot-instructions.md missing or does not mention')) 'copilot file without AGENTS.md pointer fails'

  NewTarget 't23' 'https://github.com/acme/app.git'
  New-Item -ItemType Directory .claude | Out-Null; WriteText '.claude/settings.json' "{`"permissions`":{}}`n"
  Invoke-Git add -A | Out-Null; Invoke-Git commit -qm 'chore: own settings' | Out-Null
  $o = Sdlc init --owners '@a/b' --agent claude
  Check (((Get-Content .claude/settings.json -Raw).Trim() -eq '{"permissions":{}}') -and (Has $o 'wire the Claude guard')) 'existing .claude/settings.json kept, wiring TODO shown'
  Invoke-Git add -A | Out-Null
  $o = Sdlc check; Check (($script:rc -ne 0) -and (Has $o 'does not wire')) 'check fails until guard is wired'
  Copy-Item .sdlc/agents/claude-code/settings.json .claude/settings.json -Force; Invoke-Git add -A | Out-Null
  $o = Sdlc check; Check ($script:rc -eq 0) 'check passes once guard is wired'
  $o = Sdlc init --agent 'claude,foo'; Check ($script:rc -ne 0) 'mixed valid/invalid agent list rejected'

  NewTarget 't24' 'https://github.com/acme/app.git'
  $o = Sdlc init --owners '@a/b'
  Check ((-not (Test-Path .claude)) -and (-not (Test-Path .cursor)) -and ((Get-Content .sdlc/config -Raw) -match '(?m)^agent=none')) 'no --agent: no agent files'

  # wiring check cannot be fooled by a string, a single matcher, or onFailure override (mirrors section 20)
  NewTarget 't25' 'https://github.com/acme/app.git'
  Sdlc init --owners '@a/b' --agent claude --team none | Out-Null; Invoke-Git add -A | Out-Null
  $good =[IO.File]::ReadAllText((Join-Path (Get-Location) '.claude/settings.json'))
  WriteText '.claude/settings.json' "{`"_comment`":`"agents/claude-code/guard.sh Edit|Write onFailure block`",`"hooks`":{}}`n"
  $o = Sdlc check; Check (($script:rc -ne 0) -and (Has $o 'does not wire')) 'guard path only in a comment fails'
  WriteText '.claude/settings.json' ($good.Replace('"onFailure": "block"', '"onFailure": "continue"'))
  $o = Sdlc check; Check (($script:rc -ne 0) -and (Has $o 'does not wire')) 'onFailure=continue fails'
  $j = $good | ConvertFrom-Json; $j.hooks.PreToolUse = @($j.hooks.PreToolUse[0])
  WriteText '.claude/settings.json' ($j | ConvertTo-Json -Depth 20)
  $pt = @((Get-Content .claude/settings.json -Raw | ConvertFrom-Json).hooks.PreToolUse)
  Check (($pt.Count -eq 1) -and ($pt[0].matcher -eq 'Bash')) 'single-matcher fixture is valid JSON with only the Bash matcher'
  $o = Sdlc check; Check (($script:rc -ne 0) -and (Has $o 'does not wire')) 'single matcher (no Edit|Write) fails'
  WriteText '.claude/settings.json' $good
  $o = Sdlc check; Check ($script:rc -eq 0) 'template wiring passes'
  WriteText '.claude/settings.local.json' "{`"disableAllHooks`": `"true`"}`n"
  $o = Sdlc check; Check (($script:rc -ne 0) -and (Has $o 'hooks disabled')) 'disableAllHooks string form detected'
  Remove-Item .claude/settings.local.json
  # changing agent= in config must not switch the claude check off
  WriteText '.sdlc/config' (([IO.File]::ReadAllText((Join-Path (Get-Location) '.sdlc/config'))) -replace '(?m)^agent=.*$', 'agent=none')
  WriteText '.claude/settings.json' "{}`n"
  $o = Sdlc check; Check (($script:rc -ne 0) -and (Has $o 'does not wire') -and (Has $o 'although .sdlc/config agent= omits it')) 'agent=none in config does not skip the claude check'

  # release tooling and audit hook are installed, tracked and reported (mirrors section 21; exec bit and running audit.sh are covered by tests/installer.sh)
  NewTarget 't26' 'https://github.com/acme/app.git'
  Sdlc init --owners '@a/b' --agent claude | Out-Null; Invoke-Git add -A | Out-Null
  $man = Get-Content .sdlc/MANIFEST -Raw; $miss = $false
  foreach ($f in '.sdlc/release/release.sh', '.sdlc/release/verify.sh', '.sdlc/release/audit-report.sh', '.sdlc/agents/claude-code/audit.sh') {
    if (-not ((Test-Path $f) -and ($man -match ('(?m)^[0-9a-f]{64}  ' + [regex]::Escape($f) + '\s*$')))) { Bad "not installed+tracked: $f"; $miss = $true } }
  Check (-not $miss) 'release scripts and audit hook installed, hash-tracked'
  Check ((Test-Path .sdlc/release/allowed_signers) -and ($man -notmatch 'allowed_signers')) 'allowed_signers is user config (copied once, not hash-tracked)'
  Check ((Get-Content .claude/settings.json -Raw) -match 'agents/claude-code/audit\.sh') 'settings template wires the audit hook'
  $o = Sdlc check; Check (($script:rc -eq 0) -and (Has $o 'info release signers: 0 configured') -and (Has $o 'info agent audit hook: wired')) 'check reports signers and audit hook wiring (info)'
  Add-Content .sdlc/release/allowed_signers 'alice@example.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIexample'
  $o = Sdlc init --owners '@a/b' --agent claude
  Check ((Has $o 'KEEP   .sdlc/release/allowed_signers (your config)') -and ((Get-Content .sdlc/release/allowed_signers -Raw) -match 'alice')) 're-init keeps edited allowed_signers'
  Invoke-Git add -A | Out-Null
  $o = Sdlc check; Check (($script:rc -eq 0) -and (Has $o 'info release signers: 1 configured')) 'editing the trust anchor is surfaced, not a drift failure'
  Add-Content .sdlc/release/release.sh '# x'
  $o = Sdlc check; Check (($script:rc -ne 0) -and (Has $o 'modified .sdlc/release/release.sh')) 'tampered release script detected'
  Sdlc init --force --owners '@a/b' --agent claude | Out-Null; Invoke-Git add -A | Out-Null
  New-Item -ItemType Directory -Force .sdlc/out | Out-Null; WriteText '.sdlc/out/agent-audit.jsonl' "{}`n"
  Invoke-Git check-ignore -q .sdlc/out/agent-audit.jsonl | Out-Null; $ign = ($LASTEXITCODE -eq 0)
  Check ($ign -and -not ((Invoke-Git status --short --untracked-files=all) -match 'agent-audit')) 'audit log is git-ignored'
  $j = Get-Content .claude/settings.json -Raw | ConvertFrom-Json
  $j.hooks.PreToolUse = @($j.hooks.PreToolUse | Where-Object { $_.matcher })
  WriteText '.claude/settings.json' ($j | ConvertTo-Json -Depth 20)
  $m = @((Get-Content .claude/settings.json -Raw | ConvertFrom-Json).hooks.PreToolUse | ForEach-Object { $_.matcher }) | Sort-Object
  Check ((($m -join ',') -eq 'Agent|Task,Bash,Edit|Write|NotebookEdit') -and ((Get-Content .claude/settings.json -Raw) -notmatch 'audit\.sh')) 'unwired-audit fixture keeps the guard and spawn matchers, drops audit hook'
  $o = Sdlc check; Check (($script:rc -eq 0) -and (Has $o 'info agent audit hook: not wired')) 'audit hook is optional: unwired is reported but does not fail check'

  # agent team: --team core|full|none (mirrors section 22 of tests/installer.sh)
  function TeamYml { $man = Get-Content .sdlc/MANIFEST -Raw; foreach ($f in 'roles', 'lanes', 'specialists') { if (-not ((Test-Path ".sdlc/team/$f.yml") -and ($man -match ('(?m)^[0-9a-f]{64}  \.sdlc/team/' + $f + '\.yml\s*$')))) { return $false } }; return $true }
  function AgentCount { @(Get-ChildItem .claude/agents -Filter *.md).Count }
  NewTarget 't27' 'https://github.com/acme/app.git'
  $o = Sdlc init --owners '@a/b' --agent claude; Invoke-Git add -A | Out-Null
  Check ((TeamYml) -and ((AgentCount) -eq 10) -and (Test-Path .claude/agents/developer.md) -and (Test-Path .claude/agents/gate-reviewer.md) -and (-not (Test-Path .claude/agents/ux.md)) -and (-not (Test-Path .claude/agents/perf.md))) 'default team core: 3 yml tracked, 10 agents (9 + gate-reviewer), no specialists'
  Check ((Has $o 'agent=claude team=core') -and ((Get-Content .sdlc/config -Raw) -match '(?m)^team=core')) 'header and config record team=core'
  $o = Sdlc check; Check (($script:rc -eq 0) -and (Has $o 'ok   team: .sdlc/team files tracked (core)') -and (Has $o 'info team: core')) 'check reports the tracked team'
  Add-Content .sdlc/team/roles.yml '# tampered'
  $o = Sdlc check; Check (($script:rc -ne 0) -and (Has $o 'modified .sdlc/team/roles.yml')) 'tampered .sdlc/team/roles.yml detected'
  Sdlc init --force --owners '@a/b' --agent claude | Out-Null; Invoke-Git add -A | Out-Null
  # find sh: PATH first, then the Git for Windows install next to git (git --exec-path is <root>\mingw64\libexec\git-core)
  $shPath = $null; $shCmd = Get-Command sh -ErrorAction SilentlyContinue
  if ($shCmd) { $shPath = $shCmd.Source }
  else {
    $ep = [string](Invoke-Git --exec-path); $gitRoot = $null
    if ($ep) { try { $gitRoot = (Resolve-Path -LiteralPath (Join-Path $ep '..\..\..')).Path } catch { $gitRoot = $null } }
    foreach ($c in @($(if ($gitRoot) { Join-Path $gitRoot 'bin\sh.exe' }), $(if ($gitRoot) { Join-Path $gitRoot 'usr\bin\sh.exe' }))) { if ($c -and (Test-Path -LiteralPath $c)) { $shPath = $c; break } }
  }
  if ($shPath) {
    $p = '{"tool_name":"Agent","agent_id":"a1","agent_type":"developer","tool_input":{"description":"x","prompt":"p","subagent_type":"tester"}}'
    $pe = $ErrorActionPreference; $ErrorActionPreference = 'Continue'; $p | & $shPath .sdlc/agents/claude-code/spawn.sh 2>&1 | Out-Null; $src = $LASTEXITCODE; $ErrorActionPreference = $pe
    Check ($src -eq 2) 'installed spawn.sh blocks developer -> tester using .sdlc/team'
  } else { Bad 'sh not found (PATH, git --exec-path ..\..\..\bin\sh.exe): installed spawn.sh probe could not run' }
  $good27 = [IO.File]::ReadAllText((Join-Path (Get-Location) '.claude/settings.json'))
  $j = $good27 | ConvertFrom-Json; $j.hooks.PreToolUse = @($j.hooks.PreToolUse | Where-Object { $_.matcher -ne 'Agent|Task' })
  WriteText '.claude/settings.json' ($j | ConvertTo-Json -Depth 20)
  $o = Sdlc check; Check (($script:rc -ne 0) -and (Has $o 'does not wire .sdlc/agents/claude-code/spawn.sh')) 'team installed, spawn hook unwired: check fails'
  WriteText '.claude/settings.json' $good27
  $o = Sdlc init --owners '@a/b' --agent claude; Check (Has $o "add '.agent-work/' to .gitignore") '.agent-work TODO shown without an ignore line'
  WriteText '.gitignore' ".agent-work/`n"
  $o = Sdlc init --owners '@a/b' --agent claude; Check (-not (Has $o 'agent-work')) '.agent-work TODO gone once .gitignore ignores it'

  NewTarget 't28' 'https://github.com/acme/app.git'
  $o = Sdlc init --owners '@a/b' --agent claude --team full; Invoke-Git add -A | Out-Null
  $spec = $true; foreach ($s in 'writer', 'compliance', 'data', 'devops', 'perf', 'ux') { if (-not (Test-Path ".claude/agents/$s.md")) { $spec = $false } }
  Check ((TeamYml) -and ((AgentCount) -eq 16) -and $spec -and (Has $o 'team=full') -and ((Get-Content .sdlc/config -Raw) -match '(?m)^team=full')) '--team full: 16 agents (6 specialists flat), team=full recorded'
  $o = Sdlc init --owners '@a/b' --agent claude
  Check ((Has $o 'team=full') -and ((Get-Content .sdlc/config -Raw) -match '(?m)^team=full')) 're-init without --team keeps team=full'

  NewTarget 't29' 'https://github.com/acme/app.git'
  $o = Sdlc init --owners '@a/b' --agent claude --team none
  Check ((-not (Test-Path .sdlc/team)) -and ((AgentCount) -eq 1) -and (Test-Path .claude/agents/gate-reviewer.md) -and (Has $o 'team=none') -and ((Get-Content .sdlc/config -Raw) -match '(?m)^team=none') -and (-not (Has $o 'agent-work'))) '--team none: no .sdlc/team, only gate-reviewer, team=none recorded'

  NewTarget 't30' 'https://github.com/acme/app.git'
  New-Item -ItemType Directory -Force .claude/agents | Out-Null; WriteText '.claude/agents/developer.md' 'mine'
  $o = Sdlc init --owners '@a/b' --agent claude
  Check (((Get-Content .claude/agents/developer.md -Raw).Trim() -eq 'mine') -and ($o -match 'SKIP.*developer\.md')) 'existing .claude/agents/developer.md kept and reported SKIP'

  # team edge cases (mirrors section 23 of tests/installer.sh)
  function SetCfg($k, $v) { WriteText '.sdlc/config' (([IO.File]::ReadAllText((Join-Path (Get-Location) '.sdlc/config'))) -replace "(?m)^$k=.*$", "$k=$v") }
  function DropManifest($path) {
    $keep = @(([IO.File]::ReadAllText((Join-Path (Get-Location) '.sdlc/MANIFEST'))) -split "`n" | Where-Object { $_ -and ($_ -notmatch ('  ' + [regex]::Escape($path) + '$')) })
    WriteText '.sdlc/MANIFEST' (($keep -join "`n") + "`n")
  }
  NewTarget 't31' 'https://github.com/acme/app.git'
  Sdlc init --owners '@a/b' --agent claude | Out-Null; Invoke-Git add -A | Out-Null
  SetCfg 'team' 'none'; $o = Sdlc check
  Check (($script:rc -eq 0) -and (Has $o 'info agent team is installed; checking it although .sdlc/config team= omits it') -and (Has $o 'ok   team: .sdlc/team files tracked (core)') -and (Has $o 'info team: core')) 'config team=none while MANIFEST lists the team: info line, team checked as core'
  SetCfg 'team' 'core'; DropManifest '.sdlc/team/lanes.yml'; $o = Sdlc check
  Check (($script:rc -ne 0) -and (Has $o 'team: MANIFEST lacks .sdlc/team/lanes.yml')) 'MANIFEST missing a team file fails check'
  DropManifest '.sdlc/team/roles.yml'; $o = Sdlc check
  Check (($script:rc -ne 0) -and (Has $o 'team: MANIFEST lacks .sdlc/team/roles.yml')) 'config team=core but MANIFEST lacks roles.yml: team check still runs'
  Set-Location (Join-Path $tmp 't1')
  $o = Sdlc init --team foo; Check (($script:rc -ne 0) -and (Has $o '--team must be core, full or none')) 'invalid --team rejected'
  $o = Sdlc init --team; Check (($script:rc -ne 0) -and (Has $o 'missing value for --team')) '--team without a value rejected'
  NewTarget 't32' 'https://github.com/acme/app.git'
  $o = Sdlc init --owners '@a/b' --team core
  Check ((TeamYml) -and (-not (Test-Path .claude)) -and (Has $o "add '.agent-work/' to .gitignore") -and (-not (Has $o 'agent controls here'))) '--team core without --agent claude: 3 yml, .agent-work TODO, no .claude/agents'
  foreach ($sp in '.agent-work', '/.agent-work/', '/.agent-work') {
    WriteText '.gitignore' "$sp`n"; $o = Sdlc init --owners '@a/b' --team core
    Check (-not (Has $o 'agent-work')) ".agent-work TODO suppressed by '$sp'"
  }
  NewTarget 't33' 'https://github.com/acme/app.git'
  $o = Sdlc init --owners '@a/b' --agent claude; $ol = @($o -split "`r?`n")
  $a1 = 0; $a2 = 0; for ($k = 0; $k -lt $ol.Count; $k++) { if ($a1 -eq 0 -and $ol[$k].Contains('agent controls here')) { $a1 = $k + 1 }; if ($a2 -eq 0 -and $ol[$k].Contains("add '.agent-work/'")) { $a2 = $k + 1 } }
  Check (($a1 -gt 0) -and ($a2 -gt $a1)) '.agent-work TODO comes after the agent-controls TODO'
  # downgrade: --team none after core leaves .sdlc/team/ on disk (never deleted), check must flag it
  NewTarget 't34' 'https://github.com/acme/app.git'
  Sdlc init --owners '@a/b' --agent claude | Out-Null; Sdlc init --owners '@a/b' --agent claude --team none | Out-Null; Invoke-Git add -A | Out-Null
  $o = Sdlc check
  Check (($script:rc -ne 0) -and (Test-Path .sdlc/team/roles.yml) -and (Has $o 'team: .sdlc/team/ exists but is not tracked (left over after --team none?); remove .sdlc/team/ or re-run init --team core')) 'downgrade to --team none leaves .sdlc/team/, check fails with guidance'
  # the platform comes from the remote's host, never from a path or a look-alike host (mirrors section 11b of tests/installer.sh)
  $script:hn = 0
  function DryInit($u) { $script:hn++; NewTarget "host$($script:hn)" $u; return (Sdlc init --dry-run) }
  $cases = @(
    @('github', 'https://github.com/a/b.git', 'https://GitHub.com/a/b', 'https://user:tok@github.com/a/b.git', 'ssh://git@ssh.github.com:443/a/b.git', 'git@github.com:a/b.git', 'https://github.com:443/a/b', 'git@github.com-work:a/b.git', 'git@github.com_work:a/b.git'),
    @('gitlab', 'https://gitlab.com/g/s/r.git', 'git@gitlab.com:g/s/r.git', 'ssh://git@altssh.gitlab.com:443/g/r.git'),
    @('none', 'https://github.com.evil.test/a/b', 'https://evil.test/github.com/a/b', 'https://github.com@evil.test/a/b', 'https://evil.test#@github.com/a', 'git@evil.test:github.com/b.git', 'https://my-github.com/a/b', 'git@github.com-x.evil.test:a/b', '/srv/github.com/a.git', 'C:\src\github.com\a', 'https://evil.test?@github.com/a', 'https://evil.test\@github.com/a', 'git@notgithub.com:a/b.git', 'https://gitlab.com.evil.test/a/b', 'file:///srv/github.com/a.git', 'file://github.com/share/a.git', 'CORP\jane@github.com:a/b')
  )
  foreach ($c in $cases) { foreach ($u in ($c | Select-Object -Skip 1)) { $o = DryInit $u; Check (Has $o " platform=$($c[0]) ") "remote $u -> $($c[0])" } }
  foreach ($c in @('azure-devops', 'https://dev.azure.com/o/p/_git/r'), @('azure-devops', 'org@vs-ssh.visualstudio.com:v3/o/p/r'), @('bitbucket', 'git@bitbucket.org:w/r.git')) {
    $o = DryInit $c[1]; Check ((Has $o ' platform=none ') -and (Has $o "no $($c[0]) adapter yet") -and (Has $o "approvals on $($c[0]) by hand")) "remote $($c[1]): no adapter, said plainly"
  }
  foreach ($p in 'bitbucket', 'azure-devops') { $o = Sdlc init --platform $p; Check (($script:rc -ne 0) -and (Has $o "no adapter for $p yet") -and (-not (Test-Path .sdlc))) "--platform $p refused" }
  $o = Sdlc init --platform ../github; Check (($script:rc -ne 0) -and (Has $o 'unsupported platform')) 'unknown --platform refused'
  $o = DryInit 'git@work.github.com:a/b.git'; Check (Has $o "origin's host 'work.github.com' is not a known platform") 'unknown host is named'
  NewTarget 't35' 'git@git.example.com:a/b.git'
  Sdlc init --owners '@a/b' --platform github | Out-Null; $o = Sdlc init --owners '@a/b'
  Check ((Has $o ' platform=github ') -and (Has $o 'kept from .sdlc/config') -and ((Get-Content .sdlc/MANIFEST -Raw) -match 'adapters/github/apply\.sh')) 're-init keeps the installed platform when the host is unknown'
  Sdlc init --owners '@a/b' --platform none | Out-Null; Invoke-Git add -A | Out-Null; $o = Sdlc check
  Check (($script:rc -ne 0) -and (Has $o '.sdlc/adapters/github/apply.sh is not tracked')) 'adapter left behind by --platform none fails check'
  # GitLab: its own template paths and CODEOWNERS rules (mirrors section 11c of tests/installer.sh)
  NewTarget 't36' 'git@gitlab.com:g/s/r.git'; New-Item -ItemType Directory .github | Out-Null; '* @a/b' | Set-Content .github/CODEOWNERS
  $o = Sdlc init --owners '@g/humans'; Invoke-Git add -A | Out-Null
  Check ((Has $o 'gitlab/apply.sh plan') -and (Test-Path .sdlc/adapters/gitlab/apply.sh) -and (Test-Path .gitlab/merge_request_templates/Default.md) -and (-not (Test-Path .github/PULL_REQUEST_TEMPLATE.md))) 'gitlab init: adapter and templates'
  Check (((Get-Content .gitlab/issue_templates/task.md)[0] -ceq '## Goal') -and ((Get-Content .gitlab/issue_templates/break-glass.md -Raw) -notmatch '---')) 'gitlab: GitHub front matter left out'
  $c = Get-Content CODEOWNERS -Raw; Check (($c -match '(?m)^/\.gitlab/ .*@g/humans') -and ($c -notmatch '(?m)^/\.github/')) 'gitlab: .github/CODEOWNERS is ignored, a root file is created'
  $o = Sdlc check; Check (($script:rc -eq 0) -and (Has $o 'read as GitLab does: CODEOWNERS;')) 'gitlab check passes'
  foreach ($c in @('* @a', 1), @("/.sdlc/ @a`n[Docs]`n/.sdlc/", 1), @("[Kit]`n/.sdlc/ @a", 0), @("^[Kit] @a`n/.sdlc/", 0), @("* @a`n!/.sdlc/", 0), @("* @a`n[Broken`n*", 0), @("* @a`n^[Broken`n*", 0), @("* @a`n[]`n*", 0), @("* @a`n [Indented]`n*", 0), @("* @a`n[Docs]]`n*", 0), @("* @a`n[Docs][x]`n*", 0), @("* @a`n[Docs][2] @a @g/s`n*", 1), @("* @a`n[X]`n!/.sdlc/", 1), @('/.sdlc/** @a', 0), @('/.sdlc @a', 0), @("* @a`n/.sdlc/**", 0)) {
    $c[0] | Set-Content CODEOWNERS; $o = Sdlc check; Check ((Has $o 'CODEOWNERS covers .sdlc/') -eq [bool]$c[1]) "gitlab CODEOWNERS '$($c[0] -replace "`n", ' | ')': covers=$($c[1])"
  }
  Remove-Item CODEOWNERS; $o = Sdlc check; Check (($script:rc -ne 0) -and (Has $o 'CODEOWNERS missing')) 'gitlab: .github/CODEOWNERS alone fails check'
} finally {
  Set-Location $root
  Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
}
if ($script:failed) { Write-Output 'installer.ps1 tests: FAILED'; exit 1 } else { Write-Output 'installer.ps1 tests: OK'; exit 0 }
