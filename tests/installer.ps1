# Windows tests for installer/sdlc.ps1 (mirrors tests/installer.sh). Run: powershell -File tests\installer.ps1
# STATUS: UNVERIFIED - never executed (no PowerShell on the authoring machine). Expect to fix small issues on first run.
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$I = Join-Path $root 'installer\sdlc.ps1'
$tmp = Join-Path ([IO.Path]::GetTempPath()) ("sdlc-test-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp | Out-Null
$script:failed = $false
function Ok($m) { Write-Output "ok   $m" }
function Bad($m) { Write-Output "FAIL $m"; $script:failed = $true }
function Check($cond, $m) { if ($cond) { Ok $m } else { Bad $m } }
function Invoke-Git { $p = $ErrorActionPreference; $ErrorActionPreference = 'Continue'; try { & git.exe @args 2>$null } finally { $ErrorActionPreference = $p } }
function Sdlc { $p = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
  try { $o = & powershell -NoProfile -ExecutionPolicy Bypass -File $I @args 2>&1 | Out-String; $script:rc = $LASTEXITCODE; return $o } finally { $ErrorActionPreference = $p } }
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
  $o = Sdlc init --agent cursor; Check ($script:rc -ne 0) 'unsupported agent rejected'
  $o = Sdlc init --license MIT; Check ($script:rc -ne 0) 'bad --license rejected'
  $o = Sdlc init --bogus; Check ($script:rc -ne 0) 'unknown option rejected'
  $o = Sdlc init --target $root; Check (($script:rc -ne 0) -and ($o -match 'kit itself')) 'kit as target rejected'
} finally {
  Set-Location $root
  Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
}
if ($script:failed) { Write-Output 'installer.ps1 tests: FAILED'; exit 1 } else { Write-Output 'installer.ps1 tests: OK'; exit 0 }
