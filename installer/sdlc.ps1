# SDLC kit installer for Windows PowerShell 5.1+ (also works in PowerShell 7). Needs only git (Git for Windows also provides sh).
# STATUS: verified 2026-11-22 under PowerShell 7.6.10 (tests/installer.ps1, 82 checks) and 2026-12-23 on Linux with PowerShell 7.4.6 (139 checks, not on Windows); Windows PowerShell 5.1 last verified 2026-11-20 (59 checks), not re-run since. Symlink refusal untested on Windows.
# Usage: powershell -File installer\sdlc.ps1 init|check [--target DIR] [--profile team|small|solo] [--platform github|gitlab|none]
#          [--agent claude,copilot,cursor,codex] [--team core|full|none] [--owners @org/team] [--license none] [--dry-run] [--force] [--no-hooks]
# init is non-destructive: your files are never overwritten; kit files in .sdlc\ are updated only if you have not modified them.
$ErrorActionPreference = 'Stop'
$kit = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
function Die($m) { [Console]::Error.WriteLine("sdlc: $m"); exit 1 }
$utf8 = New-Object System.Text.UTF8Encoding($false)
# Native commands (git, sh) may write to stderr; under 'Stop' Windows PowerShell 5.1 would throw. Run them via this helper; exit code in $script:rc.
function Run {
  $p = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
  try { $r = & $args[0] @($args | Select-Object -Skip 1) 2>$null; $script:rc = $LASTEXITCODE; return $r } finally { $ErrorActionPreference = $p }
}

$cmd = ''; if ($args.Count -gt 0) { $cmd = [string]$args[0] }
$target = '.'; $profileName = ''; $platform = ''; $agent = ''; $owners = ''; $license = ''; $team = ''
$dry = $false; $force = $false; $nohooks = $false
$i = 1
while ($i -lt $args.Count) {
  $a = [string]$args[$i]
  if (@('--target', '--profile', '--platform', '--agent', '--team', '--owners', '--license') -contains $a -and ($i + 1) -ge $args.Count) { Die "missing value for $a" }
  switch ($a) {
    '--target'   { $target = [string]$args[$i + 1]; $i += 2 }
    '--profile'  { $profileName = [string]$args[$i + 1]; $i += 2 }
    '--platform' { $platform = [string]$args[$i + 1]; $i += 2 }
    '--agent'    { $agent = [string]$args[$i + 1]; $i += 2 }
    '--team'     { $team = [string]$args[$i + 1]; $i += 2 }
    '--owners'   { $owners = [string]$args[$i + 1]; $i += 2 }
    '--license'  { $license = [string]$args[$i + 1]; $i += 2 }
    '--dry-run'  { $dry = $true; $i += 1 }
    '--force'    { $force = $true; $i += 1 }
    '--no-hooks' { $nohooks = $true; $i += 1 }
    default      { Die "unknown option $a" }
  }
}
if ($cmd -ne 'init' -and $cmd -ne 'check') { Die 'usage: sdlc.ps1 init|check [options]' }
if (-not (Test-Path -LiteralPath $target -PathType Container)) { Die "target not found: $target" }
$target = (Resolve-Path -LiteralPath $target).Path
if ($target.TrimEnd('\', '/') -eq $kit.TrimEnd('\', '/')) { Die 'target is the kit itself; run it against your project' }
$null = Run git -C $target rev-parse --git-dir
if ($script:rc -ne 0) { Die 'target is not a git repository' }

# CODEOWNERS is last-match-wins: the last rule that matches .sdlc/ must have an owner
# GitLab ($gl): only rules before the first [Section] count, a directory rule must end in "/". A "!" exclusion and a malformed heading fail closed
function Covers($path, $gl) {
  $seen = $false; $last = $false; $narrow = $false; $excl = $false
  foreach ($l in (Get-Content -LiteralPath $path)) {
    $t = $l.Trim(); if (-not $t -or $t.StartsWith('#')) { continue }
    if ($gl -and $l -cmatch '^\^?\[[^\]]*[A-Za-z0-9][^\]]*\](\[[0-9]+\])?([ \t]+[@A-Za-z0-9_./+ \t-]*)?$') { break }
    if ($gl -and $t -match '^(!|\^?\[)') { $excl = $true; continue }
    $f = $t -split '\s+'
    $o = ($f.Count -gt 1 -and $f[1] -cmatch '^@.')
    if ($f[0] -ceq '*' -or ($f[0] -cmatch '^(\*\*/|/)?\.sdlc(/(\*\*)?)?$' -and (-not $gl -or $f[0].EndsWith('/')))) { $seen = $true; $last = $o; $narrow = $false }
    elseif ($f[0] -cmatch '^(\*\*/|/)?\.sdlc(/|$)' -and -not $o) { $narrow = $true }
  }
  return ($seen -and $last -and -not $narrow -and -not $excl)
}
# where each platform looks for CODEOWNERS, first match wins
function CoFiles($p) { if ($p -eq 'gitlab') { return @('CODEOWNERS', 'docs/CODEOWNERS', '.gitlab/CODEOWNERS') }; return @('.github/CODEOWNERS', 'CODEOWNERS', 'docs/CODEOWNERS') }
function HasOwner($path, $who) {
  foreach ($l in (Get-Content -LiteralPath $path)) {
    $t = $l.Trim(); if (-not $t -or $t.StartsWith('#')) { continue }
    $f = $t -split '\s+'
    for ($k = 1; $k -lt $f.Count; $k++) { if ($f[$k] -ieq $who) { return $true } }
  }
  return $false
}
function Valid($v, $re) { if ($v -match "[\r\n]") { return $false }; return ($v -cmatch $re) }
# lower-case host of a remote (https://, ssh://, git@host:path); empty for local paths. The host decides, never the path (same rules as sdlc.sh).
function RemoteHost($u) {
  if ($u -match '^file://') { return '' }
  if ($u -match '://') { $h = ($u -replace '^.*?://', '') -replace '[/?#\\].*$', '' }
  elseif ($u -match '^([^/\\:]+):') { $h = $Matches[1]; if ($h -match '^[A-Za-z]$') { return '' } } # C:\repo is a path
  else { return '' }
  return (($h -replace '^.*@', '') -replace ':.*$', '').ToLowerInvariant()
}
function PlatformOf($h) {
  if (Valid $h '^((www|ssh)\.)?github\.com([_-][a-z0-9_-]+)?$') { return 'github' }
  if (Valid $h '^((www|altssh)\.)?gitlab\.com([_-][a-z0-9_-]+)?$') { return 'gitlab' }
  if (Valid $h '^((ssh\.)?dev\.azure\.com|[a-z0-9-]+\.visualstudio\.com)$') { return 'azure-devops' }
  if (Valid $h '^((www|altssh)\.)?bitbucket\.org([_-][a-z0-9_-]+)?$') { return 'bitbucket' }
  return 'none'
}
function HasAdapter($p) { return (Test-Path -LiteralPath (Join-Path $kit "adapters/platform/$p/manifest.yml")) }
function Hash($p) { return (Get-FileHash -Algorithm SHA256 -LiteralPath $p).Hash.ToLower() }
function GitCfg($k) { $v = Run git -C $target config $k; if ($script:rc -ne 0) { return '' }; return [string]$v }
function Rel($p) { return $p.Replace('\', '/') }
function TPath($rel) { return Join-Path $target ($rel.Replace('/', [IO.Path]::DirectorySeparatorChar)) }

# refuse to write through symlinks/junctions: no existing path component under the target may be a reparse point
function NoLink($rel) {
  $p = $target
  foreach ($c in $rel.Split('/')) {
    $p = Join-Path $p $c
    $at = $null
    try { $at = [IO.File]::GetAttributes($p) } catch { $at = $null }   # works for dangling links; throws if path does not exist
    if ($null -ne $at -and ($at -band [IO.FileAttributes]::ReparsePoint)) { Die "refusing: $p is a symlink or junction" }
  }
}
$manifestPath = TPath '.sdlc/MANIFEST'
$old = @{}
if (Test-Path -LiteralPath $manifestPath) {
  foreach ($l in (Get-Content -LiteralPath $manifestPath)) { if ($l -match '^([0-9a-f]{64})  (.+)$') { $old[$Matches[2]] = $Matches[1] } }
}
$new = @{}
$script:created = 0; $script:updated = 0; $script:kept = 0; $script:skipped = 0; $script:todo = @()
function Say($m) { if ($dry) { Write-Output "[dry-run] $m" } else { Write-Output $m } }
function Write-Kit($src, $rel) {
  if ($dry) { return }
  $dst = TPath $rel
  New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dst) | Out-Null
  Copy-Item -LiteralPath $src -Destination $dst -Force
}
function Put($kind, $src, $rel) {
  NoLink $rel; $dst = TPath $rel; $h = Hash $src
  switch ($kind) {
    'managed' {
      if (-not (Test-Path -LiteralPath $dst)) { Say "COPY   $rel"; Write-Kit $src $rel; $script:created++; $new[$rel] = $h }
      else {
        $cur = Hash $dst; $o = $old[$rel]
        if ($cur -eq $h) { $new[$rel] = $h }
        elseif ($cur -eq $o -or $force) { Say "UPDATE $rel"; Write-Kit $src $rel; $script:updated++; $new[$rel] = $h }
        else { Say "KEEP   $rel (modified locally; --force to restore)"; $script:kept++; if ($o) { $new[$rel] = $o } else { $new[$rel] = $h } }
      }
    }
    'config' {
      if (-not (Test-Path -LiteralPath $dst) -or $force) { Say "COPY   $rel"; Write-Kit $src $rel; $script:created++ }
      else { Say "KEEP   $rel (your config)"; $script:kept++ }
    }
    'root' {
      if (-not (Test-Path -LiteralPath $dst)) { Say "COPY   $rel"; Write-Kit $src $rel; $script:created++ }
      else { Say "SKIP   $rel (exists; not overwritten)"; $script:skipped++ }
    }
  }
}
function TempFile($text) { $t = [IO.Path]::GetTempFileName(); [IO.File]::WriteAllText($t, $text, $utf8); return $t }

if ($cmd -eq 'init') {
  $noAdapter = ''; $pnote = ''
  if (-not $platform) {
    $remote = Run git -C $target remote get-url origin
    $rhost = ''; if ($script:rc -eq 0) { $rhost = RemoteHost ([string]$remote) }
    $platform = PlatformOf $rhost
    # an unrecognised host (ssh alias, self-hosted) never silently drops the adapter that is already installed
    if ($platform -eq 'none') {
      $pcfg = ''
      if (Test-Path -LiteralPath (TPath '.sdlc/config')) { foreach ($l in (Get-Content -LiteralPath (TPath '.sdlc/config'))) { if ($l -cmatch '^platform=(.*)$') { $pcfg = $Matches[1]; break } } }
      if (@('github', 'gitlab') -ccontains $pcfg) { $platform = $pcfg; $pnote = "NOTE: platform=$pcfg kept from .sdlc/config (origin's host does not say; change it with --platform)" }
      elseif ($rhost) { $pnote = "NOTE: origin's host '$($rhost -replace '[^a-z0-9._-]', '?')' is not a known platform: no server-side gate is configured. If it is GitHub or GitLab under another name, pass --platform" }
    }
    if ($platform -ne 'none' -and -not (HasAdapter $platform)) { $noAdapter = $platform; $platform = 'none' }
  }
  if (@('github', 'gitlab', 'azure-devops', 'bitbucket', 'none') -cnotcontains $platform) { Die "unsupported platform: $platform" }
  if ($platform -ne 'none' -and -not (HasAdapter $platform)) { Die "no adapter for $platform yet" }
  if (-not $profileName) {
    $d = $false
    foreach ($l in (Get-Content -LiteralPath (Join-Path $kit 'core/policy/profiles.yml'))) {
      if ($l -match '^defaults:') { $d = $true } elseif ($d -and $l -match 'profile:\s*(\S+)') { $profileName = $Matches[1]; break }
    }
  }
  if (-not (Valid $profileName '^(team|small|solo)$')) { Die 'profile must be team, small or solo' }
  if ($owners -and -not (Valid $owners '^@[A-Za-z0-9._/-]+$')) { Die '--owners must look like @org/team or @user' }
  if ($license -and -not (Valid $license '^none$')) { Die "--license only accepts 'none' (opt out of the LICENSE gate)" }
  if (-not $license -and (Test-Path -LiteralPath (TPath '.sdlc/config'))) {
    foreach ($l in (Get-Content -LiteralPath (TPath '.sdlc/config'))) { if ($l -match '^license=(.*)$') { $license = $Matches[1]; break } }
  }
  if (-not $agent -and (Test-Path -LiteralPath (TPath '.sdlc/config'))) {
    foreach ($l in (Get-Content -LiteralPath (TPath '.sdlc/config'))) { if ($l -match '^agent=(.*)$') { $agent = $Matches[1]; break } }
  }
  if ($agent -eq 'none') { $agent = '' }
  if ($agent -and -not (Valid $agent '^(claude|copilot|cursor|codex)(,(claude|copilot|cursor|codex))*$')) { Die 'unsupported --agent (supported, comma separated: claude,copilot,cursor,codex)' }
  $agentList = @(); if ($agent) { $agentList = @($agent.Split(',')) }
  if (-not $team -and (Test-Path -LiteralPath (TPath '.sdlc/config'))) {
    foreach ($l in (Get-Content -LiteralPath (TPath '.sdlc/config'))) { if ($l -match '^team=(.*)$') { $team = $Matches[1]; break } }
  }
  if (-not $team) { if ($agentList -contains 'claude') { $team = 'core' } else { $team = 'none' } }
  if (-not (Valid $team '^(core|full|none)$')) { Die '--team must be core, full or none' }
  $stacks = @()
  foreach ($m in 'package.json:node', 'pyproject.toml:python', 'requirements.txt:python', 'go.mod:go', 'pom.xml:java', 'build.gradle:java', 'Cargo.toml:rust') {
    $f, $s = $m.Split(':'); if ((Test-Path -LiteralPath (TPath $f)) -and ($stacks -notcontains $s)) { $stacks += $s }
  }
  if ((Get-ChildItem -LiteralPath $target -Filter *.csproj -ErrorAction SilentlyContinue) -or (Get-ChildItem -LiteralPath $target -Filter *.sln -ErrorAction SilentlyContinue)) { $stacks += 'dotnet' }
  $stack = if ($stacks.Count) { $stacks -join ',' } else { 'unknown' }
  $agentTxt = if ($agent) { $agent } else { 'none' }
  Write-Output "sdlc init: target=$target platform=$platform profile=$profileName stack=$stack agent=$agentTxt team=$team"
  if ($pnote) { Write-Output $pnote }
  if ($noAdapter) { Write-Output "NOTE: origin is on $noAdapter, but this kit has no $noAdapter adapter yet: no server-side gate is configured (docs/17)" }

  foreach ($g in '.claude', '.claude/settings.json', '.claude/skills', '.claude/skills/pr-ready', '.claude/skills/pr-ready/SKILL.md', '.claude/skills/verify-tool', '.claude/skills/verify-tool/SKILL.md', '.claude/skills/sdlc-tailor', '.claude/skills/sdlc-tailor/SKILL.md', '.sdlc/generator', '.sdlc/generator/inspect.sh', '.sdlc/generator/procedure.md', '.claude/agents','.claude/agents/gate-reviewer.md', '.cursor', '.cursor/rules', '.cursor/rules/sdlc.mdc', '.github/copilot-instructions.md', '.sdlc/agents', '.sdlc/team', '.sdlc/team/roles.yml', '.sdlc/team/lanes.yml', '.sdlc/team/specialists.yml', '.sdlc/release', '.sdlc/release/allowed_signers', '.sdlc', '.sdlc/MANIFEST', '.sdlc/config', '.sdlc/.gitignore', '.sdlc/.gitattributes', 'AGENTS.md', 'CLAUDE.md', 'CODEOWNERS', '.github', '.github/CODEOWNERS', 'docs/CODEOWNERS', '.github/PULL_REQUEST_TEMPLATE.md', '.github/ISSUE_TEMPLATE', '.github/ISSUE_TEMPLATE/task.md', '.github/ISSUE_TEMPLATE/break-glass.md', '.gitlab', '.gitlab/CODEOWNERS', '.gitlab/merge_request_templates', '.gitlab/merge_request_templates/Default.md', '.gitlab/issue_templates', '.gitlab/issue_templates/task.md', '.gitlab/issue_templates/break-glass.md') { NoLink $g }
  # team agent and specialist files: names come from the kit, so a symlink there is refused before anything is written
  foreach ($d in 'adapters/agent/claude-code/agents', 'adapters/agent/claude-code/agents/specialists') {
    $dp = Join-Path $kit $d
    if (Test-Path -LiteralPath $dp -PathType Container) { foreach ($f in (Get-ChildItem -LiteralPath $dp -Filter *.md -File)) { NoLink ".claude/agents/$($f.Name)" } }
  }
  # managed kit files (.sdlc/)
  foreach ($f in (Get-ChildItem -LiteralPath (Join-Path $kit 'core/gates') -Filter *.sh | Sort-Object Name)) { Put 'managed' $f.FullName ".sdlc/gates/$($f.Name)" }
  foreach ($f in 'release.sh', 'verify.sh', 'audit-report.sh') { Put 'managed' (Join-Path $kit "core/release/$f") ".sdlc/release/$f" }
  Put 'config' (Join-Path $kit 'core/release/allowed_signers') '.sdlc/release/allowed_signers'
  foreach ($f in 'commit-msg', 'pre-commit', 'pre-push') { Put 'managed' (Join-Path $kit "core/hooks/$f") ".sdlc/hooks/$f" }
  foreach ($f in 'gates.yml', 'pr.rego', 'pr_test.rego') { Put 'managed' (Join-Path $kit "core/policy/$f") ".sdlc/policy/$f" }
  if ($platform -ne 'none') {
    foreach ($f in (Get-ChildItem -LiteralPath (Join-Path $kit "adapters/platform/$platform") -File | Sort-Object Name)) { Put 'managed' $f.FullName ".sdlc/adapters/$platform/$($f.Name)" }
  }
  Put 'managed' (Join-Path $kit 'VERSION') '.sdlc/VERSION'
  foreach ($f in 'inspect.sh', 'procedure.md') { Put 'managed' (Join-Path $kit "generator/$f") ".sdlc/generator/$f" }
  if ($team -ne 'none') { foreach ($f in 'roles.yml', 'lanes.yml', 'specialists.yml') { Put 'managed' (Join-Path $kit "core/team/$f") ".sdlc/team/$f" } }
  foreach ($f in 'AGENTS.md', 'CODEOWNERS', '.github/PULL_REQUEST_TEMPLATE.md', '.github/ISSUE_TEMPLATE/task.md', '.github/ISSUE_TEMPLATE/break-glass.md') { Put 'managed' (Join-Path $kit "core/templates/$f") ".sdlc/templates/$f" }
  # user config: profiles.yml with chosen profile (copy only if absent)
  $lines = Get-Content -LiteralPath (Join-Path $kit 'core/policy/profiles.yml'); $d = $false
  $out = foreach ($l in $lines) { if ($l -match '^defaults:') { $d = $true }; if ($d -and $l -match '^  profile: ') { "  profile: $profileName" } else { $l } }
  $pt = TempFile (($out -join "`n") + "`n"); Put 'config' $pt '.sdlc/policy/profiles.yml'; Remove-Item -LiteralPath $pt -Force
  if (-not (Test-Path -LiteralPath (TPath '.sdlc/.gitignore'))) { Say 'COPY   .sdlc/.gitignore'; if (-not $dry) { New-Item -ItemType Directory -Force -Path (TPath '.sdlc') | Out-Null; [IO.File]::WriteAllText((TPath '.sdlc/.gitignore'), "out/`n", $utf8) }; $script:created++ }
  if (-not (Test-Path -LiteralPath (TPath '.sdlc/.gitattributes'))) { Say 'COPY   .sdlc/.gitattributes'; if (-not $dry) { [IO.File]::WriteAllText((TPath '.sdlc/.gitattributes'), "* text eol=lf`n", $utf8) }; $script:created++ }

  # project files (never overwritten)
  Put 'root' (Join-Path $kit 'core/templates/AGENTS.md') 'AGENTS.md'
  $gl = ($platform -eq 'gitlab')
  if ($gl) {
    Put 'root' (Join-Path $kit 'core/templates/.github/PULL_REQUEST_TEMPLATE.md') '.gitlab/merge_request_templates/Default.md'
    # GitLab shows a template as it is: leave out GitHub's front matter
    foreach ($f in 'task', 'break-glass') {
      $n = 0; $fm = $false
      $body = foreach ($l in (Get-Content -LiteralPath (Join-Path $kit "core/templates/.github/ISSUE_TEMPLATE/$f.md"))) { $n++; if ($n -eq 1 -and $l -ceq '---') { $fm = $true; continue }; if ($fm) { if ($l -ceq '---') { $fm = $false }; continue }; $l }
      $ct = TempFile (($body -join "`n") + "`n"); Put 'root' $ct ".gitlab/issue_templates/$f.md"; Remove-Item -LiteralPath $ct -Force
    }
  } else {
    Put 'root' (Join-Path $kit 'core/templates/.github/PULL_REQUEST_TEMPLATE.md') '.github/PULL_REQUEST_TEMPLATE.md'
    Put 'root' (Join-Path $kit 'core/templates/.github/ISSUE_TEMPLATE/task.md') '.github/ISSUE_TEMPLATE/task.md'
    Put 'root' (Join-Path $kit 'core/templates/.github/ISSUE_TEMPLATE/break-glass.md') '.github/ISSUE_TEMPLATE/break-glass.md'
  }
  $hasOwners = @(CoFiles $platform | Where-Object { Test-Path -LiteralPath (TPath $_) }).Count -gt 0
  if ($hasOwners) {
    Say 'SKIP   CODEOWNERS (exists)'; $script:skipped++
    foreach ($c in (CoFiles $platform)) {
      if (Test-Path -LiteralPath (TPath $c)) { if (-not (Covers (TPath $c) $gl)) { $script:todo += "add '/.sdlc/ @owner' to $c so kit changes need an owner's review" }; break }
    }
  }
  elseif ($owners) {
    $co = (Get-Content -LiteralPath (Join-Path $kit 'core/templates/CODEOWNERS') | Where-Object { $_ -notmatch '^# Replace' } | ForEach-Object { $_.Replace('@REPLACE-ME/maintainers', $owners) }) -join "`n"
    if ($gl) { $co = $co -creplace '(?m)^/\.github/ ', '/.gitlab/ ' }
    $ct = TempFile ($co + "`n"); Put 'root' $ct 'CODEOWNERS'; Remove-Item -LiteralPath $ct -Force
  } else { Say 'SKIP   CODEOWNERS (pass --owners @org/team)'; $script:todo += 'create CODEOWNERS with human owners (never agent accounts); re-run with --owners' }
  # agent adapters (adapters/agent/*): kit files hash-tracked in .sdlc/agents/, project files created only if absent
  if ($agentList -contains 'claude') {
    $ak = Join-Path $kit 'adapters/agent/claude-code'
    Put 'managed' (Join-Path $ak 'guard.sh') '.sdlc/agents/claude-code/guard.sh'
    Put 'managed' (Join-Path $ak 'spawn.sh') '.sdlc/agents/claude-code/spawn.sh'
    Put 'managed' (Join-Path $ak 'audit.sh') '.sdlc/agents/claude-code/audit.sh'
    Put 'managed' (Join-Path $ak 'settings.json') '.sdlc/agents/claude-code/settings.json'
    Put 'managed' (Join-Path $ak 'manifest.yml') '.sdlc/agents/claude-code/manifest.yml'
    Put 'root' (Join-Path $ak 'CLAUDE.md') 'CLAUDE.md'
    if ((Test-Path -LiteralPath (TPath '.claude/settings.json')) -and ((Get-Content -LiteralPath (TPath '.claude/settings.json') -Raw) -notmatch 'agents/claude-code/guard\.sh')) {
      $script:todo += 'wire the Claude guard: merge hooks + deny rules from .sdlc/agents/claude-code/settings.json into .claude/settings.json (check fails until you do)' }
    if ((Test-Path -LiteralPath (TPath '.claude/settings.json')) -and ((Get-Content -LiteralPath (TPath '.claude/settings.json') -Raw) -notmatch 'agents/claude-code/spawn\.sh')) {
      $script:todo += 'wire the team spawn hook: merge the Agent|Task hook from .sdlc/agents/claude-code/settings.json into .claude/settings.json (check requires it once an agent team is installed)' }
    Put 'root' (Join-Path $ak 'settings.json') '.claude/settings.json'
    Put 'root' (Join-Path $ak 'skills/pr-ready/SKILL.md') '.claude/skills/pr-ready/SKILL.md'
    Put 'root' (Join-Path $ak 'skills/verify-tool/SKILL.md') '.claude/skills/verify-tool/SKILL.md'
    Put 'root' (Join-Path $ak 'skills/sdlc-tailor/SKILL.md') '.claude/skills/sdlc-tailor/SKILL.md'
    Put 'root' (Join-Path $ak 'agents/gate-reviewer.md') '.claude/agents/gate-reviewer.md'
    if ($team -ne 'none') {
      foreach ($f in (Get-ChildItem -LiteralPath (Join-Path $ak 'agents') -Filter *.md -File | Where-Object { $_.Name -ne 'gate-reviewer.md' } | Sort-Object Name)) { Put 'root' $f.FullName ".claude/agents/$($f.Name)" }
      if ($team -eq 'full') {
        foreach ($f in (Get-ChildItem -LiteralPath (Join-Path $ak 'agents/specialists') -Filter *.md -File | Sort-Object Name)) { Put 'root' $f.FullName ".claude/agents/$($f.Name)" }
      }
    }
  }
  if ($agentList -contains 'copilot') { Put 'root' (Join-Path $kit 'adapters/agent/copilot/copilot-instructions.md') '.github/copilot-instructions.md' }
  if ($agentList -contains 'cursor') { Put 'root' (Join-Path $kit 'adapters/agent/cursor/sdlc.mdc') '.cursor/rules/sdlc.mdc' }
  if ($agentList.Count -gt 0) { $script:todo += 'agent controls here are convenience; for org-wide enforcement of Claude Code hooks use managed settings (see docs/11-agent-adapters.md)' }

  # blackboard: agents write working notes to .agent-work/; it should not be committed
  if ($team -ne 'none') {
    $ignored = $false; $giPath = TPath '.gitignore'
    if (Test-Path -LiteralPath $giPath) {
      foreach ($l in (Get-Content -LiteralPath $giPath)) { if (@('.agent-work/', '.agent-work', '/.agent-work/', '/.agent-work') -contains $l.Trim()) { $ignored = $true; break } }
    }
    if (-not $ignored) { $script:todo += "ignore the agent blackboard: add '.agent-work/' to .gitignore (agents write working notes there)" }
  }

  # hooks
  if ($nohooks) { Say 'SKIP   hooks (--no-hooks)'; $script:todo += 'enable hooks: git config core.hooksPath .sdlc/hooks' }
  else {
    $cur = GitCfg 'core.hooksPath'
    if (-not $cur -or $cur -eq '.sdlc/hooks') {
      if ($cur -ne '.sdlc/hooks') { Say 'CONFIG core.hooksPath=.sdlc/hooks'; if (-not $dry) { $null = Run git -C $target config core.hooksPath .sdlc/hooks } }
    } else { Say "SKIP   hooks (core.hooksPath already '$cur')"; $script:todo += "call .sdlc/hooks/* from your existing hooks ('$cur')" }
  }
  # config + manifest
  if (-not $dry) {
    New-Item -ItemType Directory -Force -Path (TPath '.sdlc') | Out-Null
    $keys = [string[]]$new.Keys; [Array]::Sort($keys, [StringComparer]::Ordinal)
    [IO.File]::WriteAllText($manifestPath, ((($keys | ForEach-Object { "$($new[$_])  $_" }) -join "`n") + "`n"), $utf8)
    $ver = (Get-Content -LiteralPath (Join-Path $kit 'VERSION') -Raw).Trim()
    $cfg = "version=$ver`nprofile=$profileName`nplatform=$platform`nagent=$agentTxt`nteam=$team`nstack=$stack`n"
    if ($license -eq 'none') { $cfg += "license=none`n" }
    [IO.File]::WriteAllText((TPath '.sdlc/config'), $cfg, $utf8)
  }
  if ($platform -eq 'github') { $script:todo += 'review then apply rulesets as a human admin: sh .sdlc/adapters/github/apply.sh plan (Git Bash)' }
  $script:todo += "mark scripts executable for Linux users: git add --chmod=+x .sdlc/hooks/* .sdlc/gates/*.sh .sdlc/adapters/*/*.sh"
  if ($platform -eq 'gitlab') { $script:todo += 'review then apply the project settings as a human Maintainer: sh .sdlc/adapters/gitlab/apply.sh plan (Git Bash; docs/18: what each GitLab plan enforces)' }
  if ($noAdapter) { $script:todo += "set branch protection and approvals on $noAdapter by hand: no adapter exists yet" }
  $script:todo += "fill in 'Project facts' in AGENTS.md; set break_glass_users/agent_accounts in .sdlc/policy/profiles.yml"
  Write-Output "summary: created=$($script:created) updated=$($script:updated) kept=$($script:kept) skipped=$($script:skipped)"
  Write-Output 'next:'; foreach ($t in $script:todo) { Write-Output "  - $t" }
  exit 0
}

# check
# Drift detection, not tamper-proofing: anyone who can edit the kit can edit MANIFEST. The control is CODEOWNERS review of .sdlc/ plus server-side rules.
# Do not run on an untrusted checkout: gates are only executed when managed files are intact.
$fail = $false
function Ok($m) { Write-Output "ok   $m" }
function Bad($m) { Write-Output "FAIL $m"; $script:fail = $true }
NoLink '.sdlc/MANIFEST'
if (-not (Test-Path -LiteralPath $manifestPath)) { Write-Output 'FAIL not installed (no .sdlc/MANIFEST); run init'; exit 1 }
$mod = $false
$mtext = Get-Content -LiteralPath $manifestPath -Raw
foreach ($core in '.sdlc/gates/run.sh', '.sdlc/hooks/commit-msg', '.sdlc/hooks/pre-commit', '.sdlc/hooks/pre-push', '.sdlc/policy/pr.rego') {
  if ($mtext -notmatch ("(?m)  " + [regex]::Escape($core) + "\s*$")) { Bad "MANIFEST lacks core entry $core (truncated or edited)"; $mod = $true }
}
foreach ($l in (Get-Content -LiteralPath $manifestPath)) {
  if ($l -match '^([0-9a-f]{64})  (.+)$') {
    $h = $Matches[1]; $f = $Matches[2]; $p = TPath $f
    $lnk = $null; try { $lnk = [IO.File]::GetAttributes($p) } catch { $lnk = $null }
    if ($null -ne $lnk -and ($lnk -band [IO.FileAttributes]::ReparsePoint)) { Bad "$f is a symlink"; $mod = $true }
    elseif (-not (Test-Path -LiteralPath $p)) { Bad "missing $f"; $mod = $true }
    elseif ((Hash $p) -ne $h) { Bad "modified $f (re-run init --force to restore, via a reviewed PR)"; $mod = $true }
  }
}
# an adapter left behind by a platform change is no longer hash-tracked, yet a human may run it with an admin token
if (Test-Path -LiteralPath (TPath '.sdlc/adapters')) {
  $tracked = @(Get-Content -LiteralPath $manifestPath | ForEach-Object { if ($_.Length -gt 66) { $_.Substring(66) } })
  foreach ($ad in (Get-ChildItem -LiteralPath (TPath '.sdlc/adapters') -Directory -Force)) {
    foreach ($af in (Get-ChildItem -LiteralPath $ad.FullName -Force)) {
      $rel = ".sdlc/adapters/$($ad.Name)/$($af.Name)"
      if ($tracked -cnotcontains $rel) { Bad "$rel is not tracked (platform changed?); remove it or re-run init --platform"; $mod = $true }
    }
  }
}
if (-not $mod) { Ok 'managed files intact' }
if ((GitCfg 'core.hooksPath') -eq '.sdlc/hooks') { Ok 'hooks enabled' } else { Bad 'core.hooksPath is not .sdlc/hooks' }
if (Test-Path -LiteralPath (TPath 'AGENTS.md')) { Ok 'AGENTS.md present' } else { Bad 'AGENTS.md missing' }
$agCfg = ''
if (Test-Path -LiteralPath (TPath '.sdlc/config')) { foreach ($l in (Get-Content -LiteralPath (TPath '.sdlc/config'))) { if ($l -match '^agent=(.*)$') { $agCfg = $Matches[1]; break } } }
$tmCfg = ''
if (Test-Path -LiteralPath (TPath '.sdlc/config')) { foreach ($l in (Get-Content -LiteralPath (TPath '.sdlc/config'))) { if ($l -match '^team=(.*)$') { $tmCfg = $Matches[1]; break } } }
$agCfgList = @(); if ($agCfg -and $agCfg -ne 'none') { $agCfgList = @($agCfg.Split(',')) }
# config is user-editable: an installed claude guard (hash-tracked in MANIFEST) counts as configured even if agent= was changed
if (($mtext -match '(?m)  \.sdlc/agents/claude-code/guard\.sh\s*$') -and ($agCfgList -notcontains 'claude')) {
  $agCfgList = @($agCfgList + 'claude'); Write-Output 'info claude guard is installed; checking it although .sdlc/config agent= omits it'
}
# config is user-editable: an installed team (roles.yml tracked in MANIFEST) is checked even if team= was changed
$tmEff = if ($tmCfg) { $tmCfg } else { 'none' }
$tmHas = [bool]($mtext -match '(?m)  \.sdlc/team/roles\.yml\s*$')
$tmInst = ($tmCfg -eq 'core' -or $tmCfg -eq 'full')
if ($tmHas -and -not $tmInst) {
  $tmInst = $true; $tmEff = 'core'; Write-Output 'info agent team is installed; checking it although .sdlc/config team= omits it'
}
if ($tmInst) {
  $tmMiss = $false
  foreach ($tf in 'roles.yml', 'lanes.yml', 'specialists.yml') {
    if ($mtext -notmatch ('(?m)  ' + [regex]::Escape(".sdlc/team/$tf") + '\s*$')) { Bad "team: MANIFEST lacks .sdlc/team/$tf (re-run init)"; $tmMiss = $true }
  }
  if (-not $tmMiss) { Ok "team: .sdlc/team files tracked ($tmEff)" }
}
# non-destructive installer: a team dir left behind by a downgrade (init --team none) stays on disk, so flag it
if (-not $tmHas -and (Test-Path -LiteralPath (TPath '.sdlc/team'))) { Bad 'team: .sdlc/team/ exists but is not tracked (left over after --team none?); remove .sdlc/team/ or re-run init --team core' }
if ($agCfgList -contains 'claude') {
  $cs = TPath '.claude/settings.json'
  # structural check with the real JSON parser: guard command + onFailure=block must appear under both a Bash and an Edit|Write matcher
  $wired = $false
  if (Test-Path -LiteralPath $cs) {
    try {
      $j = Get-Content -LiteralPath $cs -Raw | ConvertFrom-Json
      $okBash = $false; $okEdit = $false; $okSpawn = $false
      foreach ($e in @($j.hooks.PreToolUse)) {
        foreach ($h in @($e.hooks)) {
          if (([string]$h.command -match 'agents/claude-code/guard\.sh') -and ($h.onFailure -eq 'block')) {
            if ($e.matcher -eq 'Bash') { $okBash = $true }
            if ([string]$e.matcher -like 'Edit|Write|NotebookEdit*') { $okEdit = $true }
          }
          if (([string]$h.command -match 'agents/claude-code/spawn\.sh') -and ($h.onFailure -eq 'block') -and ($e.matcher -eq 'Agent|Task')) { $okSpawn = $true }
        }
      }
      $wired = ($okBash -and $okEdit)
    } catch { $wired = $false; $okSpawn = $false }
  }
  if ($wired) { Ok 'claude: guard hook wired (Bash + Edit|Write, onFailure=block)' }
  else { Bad 'claude: .claude/settings.json does not wire .sdlc/agents/claude-code/guard.sh for Bash and Edit|Write (merge from .sdlc/agents/claude-code/settings.json)' }
  # the team spawn hook matters only once an agent team is installed (docs/13)
  if (Test-Path -LiteralPath (TPath '.sdlc/team/roles.yml')) {
    if ($okSpawn) { Ok 'claude: team spawn hook wired (Agent|Task, onFailure=block)' }
    else { Bad 'claude: agent team installed but .claude/settings.json does not wire .sdlc/agents/claude-code/spawn.sh for Agent|Task (merge from .sdlc/agents/claude-code/settings.json)' }
  }
  if ((Test-Path -LiteralPath (TPath 'CLAUDE.md')) -and ((Get-Content -LiteralPath (TPath 'CLAUDE.md') -Raw) -match '@AGENTS\.md')) { Ok 'claude: CLAUDE.md imports AGENTS.md' } else { Bad 'claude: CLAUDE.md must import @AGENTS.md' }
  foreach ($sf in (Get-ChildItem -LiteralPath (TPath '.claude') -Filter 'settings*.json' -File -ErrorAction SilentlyContinue)) {
    if ((Get-Content -LiteralPath $sf.FullName -Raw) -match '(?i)"disableAllHooks"\s*:\s*"?true') { Bad "claude: hooks disabled in $($sf.Name)" }
  }
}
if ($agCfgList -contains 'copilot') {
  if ((Test-Path -LiteralPath (TPath '.github/copilot-instructions.md')) -and ((Get-Content -LiteralPath (TPath '.github/copilot-instructions.md') -Raw) -match 'AGENTS\.md')) { Ok 'copilot: instructions point to AGENTS.md' } else { Bad 'copilot: .github/copilot-instructions.md missing or does not mention AGENTS.md' }
}
if ($agCfgList -contains 'cursor') {
  if ((Test-Path -LiteralPath (TPath '.cursor/rules/sdlc.mdc')) -and ((Get-Content -LiteralPath (TPath '.cursor/rules/sdlc.mdc') -Raw) -match 'AGENTS\.md')) { Ok 'cursor: rule points to AGENTS.md' } else { Bad 'cursor: .cursor/rules/sdlc.mdc missing or does not mention AGENTS.md' }
}
$rsPath = TPath '.sdlc/release/allowed_signers'
if (Test-Path -LiteralPath $rsPath) {
  $rsN = @(Get-Content -LiteralPath $rsPath | Where-Object { $_.Trim() -and -not $_.Trim().StartsWith('#') }).Count
  Write-Output "info release signers: $rsN configured in .sdlc/release/allowed_signers (trust anchor; changes need a code owner)"
}
if ($agCfgList -contains 'claude') {
  $csPath = TPath '.claude/settings.json'
  if ((Test-Path -LiteralPath $csPath) -and ((Get-Content -LiteralPath $csPath -Raw) -match 'agents/claude-code/audit\.sh')) { Write-Output 'info agent audit hook: wired' }
  else { Write-Output 'info agent audit hook: not wired (optional; see docs/12-release-audit.md)' }
}
Write-Output "info team: $tmEff"
if ($agCfgList.Count -gt 0) { Write-Output "info agents: $agCfg (user-level settings or flags can still disable hooks; use managed settings for org enforcement)" }
$coPath = $null
# the installed adapter decides whose CODEOWNERS rules apply
$gl = $false; $mfPath = TPath '.sdlc/MANIFEST'; $coRel = ''
if (Test-Path -LiteralPath $mfPath) { $gl = ((Get-Content -LiteralPath $mfPath -Raw) -match ' \.sdlc/adapters/gitlab/') }
$pfn = if ($gl) { 'gitlab' } else { 'github' }
foreach ($c in (CoFiles $pfn)) { if (Test-Path -LiteralPath (TPath $c)) { $coPath = TPath $c; $coRel = $c; break } }
if ($coPath) {
  Ok 'CODEOWNERS present'
  if ($gl) { Write-Output "info CODEOWNERS read as GitLab does: $coRel; only rules before the first [section] count, and no '!' exclusion there" }
  if (Covers $coPath $gl) { Ok 'CODEOWNERS covers .sdlc/ (last matching rule has an owner)' } else { Bad 'CODEOWNERS does not give .sdlc/ an owner (last matching rule wins; add at the end: /.sdlc/ @owner)' }
  $pfa = TPath '.sdlc/policy/profiles.yml'
  if (Test-Path -LiteralPath $pfa) {
    $agline = ''
    foreach ($l in (Get-Content -LiteralPath $pfa)) { if ($l -match '^  agent_accounts:[ \t]*(.*)$') { $agline = (($Matches[1] -replace '[ \t]*#.*$', '')).Trim(); break } }
    if ($agline -eq '[]') { }
    elseif ($agline -match '^\[(.*)\]$') {
      $inner = $Matches[1]
      foreach ($a in ($inner -split '[,\s]+')) {
        $a = $a.Trim("'", '"', '@'); if (-not $a) { continue }
        if (-not (Valid $a '^[A-Za-z0-9._-]+(\[bot\])?$')) { Bad "agent account name not checkable: $a"; continue }
        if (HasOwner $coPath "@$a") { Bad "agent account $a is a code owner" }
      }
    } else { Bad 'agent_accounts is not a one-line list like [a, b]; cannot verify agents are not code owners' }
  }
} else { Bad 'CODEOWNERS missing' }
# security-relevant settings that are not hash-tracked: show them so a reviewer sees them on every check
$cfgPath = TPath '.sdlc/config'
if ((Test-Path -LiteralPath $cfgPath) -and ((Get-Content -LiteralPath $cfgPath -Raw) -match '(?m)^license=none\s*$')) { Write-Output 'info license gate DISABLED (license=none in .sdlc/config)' }
$pf = TPath '.sdlc/policy/profiles.yml'
if (Test-Path -LiteralPath $pf) {
  $pt = Get-Content -LiteralPath $pf -Raw
  $pp = ''; $bg = ''; $ag = ''
  if ($pt -match '(?m)^  profile:[ \t]*(\S+)') { $pp = $Matches[1] }
  if ($pt -match '(?m)^  break_glass_users:[ \t]*([^#\r\n]*)') { $bg = $Matches[1].Trim() }
  if ($pt -match '(?m)^  agent_accounts:[ \t]*([^#\r\n]*)') { $ag = $Matches[1].Trim() }
  Write-Output "info settings: profile=$pp break_glass_users=$bg agent_accounts=$ag"
}
# gates: need sh (Git for Windows). Fail closed if it cannot be found; only run when managed files are intact.
if ($mod) { Bad 'gates not run: managed files modified (restore first; never run kit code you do not trust)' }
else {
  $sh = Get-Command sh -ErrorAction SilentlyContinue
  if (-not $sh) {
    $gitExe = (Get-Command git).Source
    $cand = Join-Path (Split-Path (Split-Path $gitExe -Parent) -Parent) 'usr\bin\sh.exe'
    if (Test-Path -LiteralPath $cand) { $shPath = $cand } else { $shPath = $null }
  } else { $shPath = $sh.Source }
  if (-not $shPath) { Bad 'cannot run gates: sh not found (install Git for Windows)' }
  else {
    Push-Location $target
    $null = Run $shPath .sdlc/gates/run.sh
    $rc = $script:rc; Pop-Location
    if ($rc -eq 0) { Ok 'gates pass' } else { Bad 'gates fail (run: sh .sdlc/gates/run.sh)' }
  }
}
if ($fail) { Write-Output 'sdlc check: FAILED'; exit 1 } else { Write-Output 'sdlc check: OK'; exit 0 }
