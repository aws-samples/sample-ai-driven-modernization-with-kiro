<#
.SYNOPSIS
  Tests install.ps1 against temporary directories.

.DESCRIPTION
  Needs no agent CLI. The release tests need the files that scripts/package-release.sh
  builds, so build them first and pass the directory:

    sh scripts/package-release.sh dist
    pwsh -NoProfile -File tests/test-install.ps1 -Dist dist

  Without -Dist the release tests are skipped. The download test serves the release
  files from a listener on 127.0.0.1 only. The MCP and install.sh cross-checks use sh
  stand-ins and are skipped on Windows.
#>
param([string]$Dist)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Continue'

$Repo = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath
$Install = Join-Path $Repo 'install.ps1'
$Skill = 'aws-modernize'
$OnWindows = ([System.IO.Path]::DirectorySeparatorChar -eq '\')
$Shell = (Get-Process -Id $PID).Path
$Utf8 = New-Object System.Text.UTF8Encoding $false

$T = Join-Path ([System.IO.Path]::GetTempPath()) ('aws-modernize-test-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $T | Out-Null
$T = (Resolve-Path -LiteralPath $T).ProviderPath
$HomeDir = Join-Path $T 'home'
New-Item -ItemType Directory -Force -Path $HomeDir | Out-Null
$env:HOME = $HomeDir
$env:USERPROFILE = $HomeDir
Remove-Item Env:AWS_MODERNIZE_REPO -ErrorAction SilentlyContinue
Remove-Item Env:AWS_MODERNIZE_RELEASE_BASE_URL -ErrorAction SilentlyContinue

$script:Pass = 0
$script:Fail = 0
$script:Skipped = 0
$script:Last = ''

function Ok([string]$D) { $script:Pass++; Write-Host "ok   $D" }
function Bad([string]$D, [string]$Detail) {
    $script:Fail++
    Write-Host "FAIL $D"
    if ($Detail) { foreach ($l in ($Detail.TrimEnd() -split "`n")) { Write-Host "       $l" } }
}
function Skip([string]$D) { $script:Skipped++; Write-Host "skip $D" }
function Check([string]$D, [bool]$Cond) { if ($Cond) { Ok $D } else { Bad $D '' } }

# Runs install.ps1 in a child process, as a user would run the file.
function Invoke-Installer([string[]]$Arguments) {
    $out = (& $Shell -NoProfile -File $Install @Arguments 2>&1 | Out-String)
    $script:Last = $out
    return $LASTEXITCODE
}
function Expect-Exit([int]$Want, [string]$D, [string[]]$Arguments) {
    $got = Invoke-Installer $Arguments
    if ($got -eq $Want) { Ok "$D (exit $got)" } else { Bad "$D (exit $got, expected $Want)" $script:Last }
}

function New-Dir([string]$Name) {
    $p = Join-Path $T $Name
    New-Item -ItemType Directory -Force -Path $p | Out-Null
    return $p
}
function Join-Parts([string]$Base, [string[]]$Parts) {
    $p = $Base
    foreach ($part in $Parts) { $p = Join-Path $p $part }
    return $p
}
function Set-Bytes([string]$Path, [string]$Text) { [System.IO.File]::WriteAllBytes($Path, $Utf8.GetBytes($Text)) }
function Get-Text([string]$Path) { return $Utf8.GetString([System.IO.File]::ReadAllBytes($Path)) }
function Test-SameBytes([string]$A, [string]$B) {
    if (-not ((Test-Path -LiteralPath $A -PathType Leaf) -and (Test-Path -LiteralPath $B -PathType Leaf))) { return $false }
    return ((Get-FileHash -LiteralPath $A).Hash -eq (Get-FileHash -LiteralPath $B).Hash)
}
function Get-TreeSum([string]$Dir, [string[]]$Exclude) {
    $full = [System.IO.Path]::GetFullPath($Dir).TrimEnd('\', '/')
    $lines = New-Object 'System.Collections.Generic.List[string]'
    foreach ($f in @(Get-ChildItem -LiteralPath $full -Recurse -File -Force)) {
        if ($Exclude -contains $f.Name) { continue }
        $lines.Add((Get-FileHash -LiteralPath $f.FullName).Hash + ' ' + $f.FullName.Substring($full.Length + 1).Replace('\', '/'))
    }
    $arr = $lines.ToArray()
    [Array]::Sort($arr, [System.StringComparer]::Ordinal)
    return ($arr -join "`n")
}
function Get-Count([string]$Path, [string]$Needle) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return 0 }
    return ([regex]::Matches((Get-Text $Path), [regex]::Escape($Needle))).Count
}

$SourceSum = Get-TreeSum (Join-Parts $Repo @('skills', $Skill)) @('.DS_Store')
$SkillDirs = @(
    (Join-Parts '.claude' @('skills', $Skill)),
    (Join-Parts '.agents' @('skills', $Skill)),
    (Join-Parts '.kiro' @('skills', $Skill))
)

try {
    # ----------------------------------------------------- 1. project install
    $P = New-Dir 'my project'
    Expect-Exit 0 'install all harnesses into a project (path with a space)' @('-Harness', 'all', '-Project', $P)
    foreach ($d in $SkillDirs) {
        $dir = Join-Path $P $d
        Check "$d has SKILL.md" (Test-Path -LiteralPath (Join-Path $dir 'SKILL.md') -PathType Leaf)
        Check "$d has a manifest" (Test-Path -LiteralPath (Join-Path $dir '.install-manifest') -PathType Leaf)
        Check "$d equals the source skill" ((Get-TreeSum $dir @('.install-manifest')) -eq $SourceSum)
    }
    $ver = (Get-Text (Join-Path $Repo 'VERSION')).Trim()
    $claudeManifest = Join-Parts $P @('.claude', 'skills', $Skill, '.install-manifest')
    Check 'manifest records the version' ((Get-Text $claudeManifest) -match "(?m)^version=$([regex]::Escape($ver))$")
    Check 'manifest has no BOM and uses LF' (-not (Get-Text $claudeManifest).Contains("`r") -and [System.IO.File]::ReadAllBytes($claudeManifest)[0] -ne 0xEF)
    $rulesSrc = Join-Parts $Repo @('harness', 'rules.md')
    Check 'claude rules file equals harness/rules.md' (Test-SameBytes (Join-Parts $P @('.claude', 'rules', "$Skill.md")) $rulesSrc)
    Check 'kiro steering file equals harness/rules.md' (Test-SameBytes (Join-Parts $P @('.kiro', 'steering', "$Skill.md")) $rulesSrc)
    $agents = Join-Path $P 'AGENTS.md'
    Check 'AGENTS.md has the block' ((Get-Count $agents 'BEGIN aws-modernize') -eq 1)
    Check 'AGENTS.md block holds the rules text' ((Get-Count $agents 'Do not skip a sub-step of a stage') -eq 1)
    Check 'AGENTS.md has no BOM' ([System.IO.File]::ReadAllBytes($agents)[0] -ne 0xEF)
    Check 'no backup directory after a first install' (-not (Test-Path -LiteralPath (Join-Path $P '.aws-modernize-backup')))
    Expect-Exit 0 'doctor passes after install' @('-Doctor', '-Project', $P)

    Set-Bytes (Join-Parts $P @('.claude', 'skills', $Skill, '.DS_Store')) 'x'
    Expect-Exit 0 'doctor ignores .DS_Store in the skill directory' @('-Doctor', '-Project', $P)
    Invoke-Installer @('-Harness', 'claude', '-Project', $P) | Out-Null
    Check '.DS_Store does not cause a backup' (-not (Test-Path -LiteralPath (Join-Path $P '.aws-modernize-backup')))

    # -------------------------------------------------------- 2. idempotence
    $before = Get-TreeSum $P @()
    Expect-Exit 0 'second install succeeds' @('-Harness', 'all', '-Project', $P)
    Check 'second install changes no file' ((Get-TreeSum $P @()) -eq $before)
    Check 'block appears once after reinstall' ((Get-Count $agents 'BEGIN aws-modernize') -eq 1)

    # ------------------------------------------- 3. user changes are kept safe
    $skillMd = Join-Parts $P @('.claude', 'skills', $Skill, 'SKILL.md')
    [System.IO.File]::AppendAllText($skillMd, "my note`n", $Utf8)
    Set-Bytes (Join-Parts $P @('.kiro', 'skills', $Skill, 'my-own-file.md')) "extra`n"
    [System.IO.File]::AppendAllText((Join-Parts $P @('.claude', 'rules', "$Skill.md")), "my rule`n", $Utf8)
    Expect-Exit 1 'doctor fails when skill files were changed' @('-Doctor', '-Project', $P)
    Check 'doctor names the changed file' ($script:Last -match 'SKILL\.md')
    Check 'doctor names the added file' ($script:Last -match 'my-own-file\.md')
    Expect-Exit 0 'reinstall over modified files succeeds' @('-Harness', 'all', '-Project', $P)
    $backup = Join-Path $P '.aws-modernize-backup'
    $backedUp = @(Get-ChildItem -LiteralPath $backup -Recurse -File -Force)
    Check 'modified SKILL.md was backed up' (@($backedUp | Where-Object { $_.Name -eq 'SKILL.md' -and (Get-Text $_.FullName).Contains('my note') }).Count -ge 1)
    Check 'added file was backed up' (@($backedUp | Where-Object { $_.Name -eq 'my-own-file.md' }).Count -ge 1)
    Check 'modified rules file was backed up' (@($backedUp | Where-Object { $_.Name -eq "$Skill.md" -and (Get-Text $_.FullName).Contains('my rule') }).Count -ge 1)
    Check 'installed SKILL.md restored' (Test-SameBytes $skillMd (Join-Parts $Repo @('skills', $Skill, 'SKILL.md')))
    Check 'added file removed from the skill directory' (-not (Test-Path -LiteralPath (Join-Parts $P @('.kiro', 'skills', $Skill, 'my-own-file.md'))))
    Expect-Exit 0 'doctor passes again' @('-Doctor', '-Project', $P)

    # ------------------------------------------ 4. AGENTS.md keeps user content
    $A = New-Dir 'agents'
    $af = Join-Path $A 'AGENTS.md'
    Set-Bytes $af "# My project`n`nUse tabs.`n"
    Expect-Exit 0 'install codex beside an existing AGENTS.md' @('-Harness', 'codex', '-Project', $A)
    Check 'user text still starts AGENTS.md' ((Get-Text $af).StartsWith("# My project`n`nUse tabs.`n`n<!-- BEGIN aws-modernize -->`n"))
    [System.IO.File]::AppendAllText($af, "`nMore of my text.`n", $Utf8)
    Expect-Exit 0 'reinstall with user text after the block' @('-Harness', 'codex', '-Project', $A)
    Check 'text after the block survives' ((Get-Text $af).EndsWith("<!-- END aws-modernize -->`n`nMore of my text.`n"))
    Check 'block appears once' ((Get-Count $af 'BEGIN aws-modernize') -eq 1)
    Expect-Exit 0 'uninstall codex' @('-Uninstall', '-Harness', 'codex', '-Project', $A)
    Check 'uninstall leaves exactly the user text' ((Get-Text $af) -ceq "# My project`n`nUse tabs.`n`nMore of my text.`n")
    Check 'uninstall removed .agents' (-not (Test-Path -LiteralPath (Join-Path $A '.agents')))

    $B = New-Dir 'agents-nonl'
    $bf = Join-Path $B 'AGENTS.md'
    Set-Bytes $bf 'no newline at end'
    Expect-Exit 0 'install beside AGENTS.md without a final newline' @('-Harness', 'codex', '-Project', $B)
    Check 'first line unchanged' ((Get-Text $bf).StartsWith("no newline at end`n`n<!-- BEGIN"))
    Expect-Exit 0 'uninstall' @('-Uninstall', '-Harness', 'codex', '-Project', $B)
    Check 'user line survives uninstall' ((Get-Text $bf).TrimEnd("`n") -ceq 'no newline at end')

    $C = New-Dir 'agents-new'
    Invoke-Installer @('-Harness', 'codex', '-Project', $C) | Out-Null
    Invoke-Installer @('-Uninstall', '-Harness', 'codex', '-Project', $C) | Out-Null
    Check 'AGENTS.md created by the installer is removed on uninstall' (-not (Test-Path -LiteralPath (Join-Path $C 'AGENTS.md')))

    $D = New-Dir 'agents-damaged'
    $df = Join-Path $D 'AGENTS.md'
    Set-Bytes $df "text`n<!-- BEGIN aws-modernize -->`nhalf a block`n"
    Expect-Exit 1 'damaged markers stop the codex install' @('-Harness', 'codex', '-Project', $D)
    Check 'damaged AGENTS.md is left untouched' ((Get-Text $df) -ceq "text`n<!-- BEGIN aws-modernize -->`nhalf a block`n")
    Check 'no skill installed beside damaged markers' (-not (Test-Path -LiteralPath (Join-Parts $D @('.agents', 'skills', $Skill))))

    $E = New-Dir 'agents-crlf'
    $ef = Join-Path $E 'AGENTS.md'
    $crlfBytes = [byte[]](0xEF, 0xBB, 0xBF) + $Utf8.GetBytes("line one`r`nline two`r`n")
    [System.IO.File]::WriteAllBytes($ef, $crlfBytes)
    Invoke-Installer @('-Harness', 'codex', '-Project', $E) | Out-Null
    Invoke-Installer @('-Harness', 'codex', '-Project', $E) | Out-Null
    $eb = [System.IO.File]::ReadAllBytes($ef)
    $et = $Utf8.GetString($eb)
    Check 'CRLF file with BOM: block appears once after reinstall' ((Get-Count $ef 'BEGIN aws-modernize') -eq 1)
    Check 'CRLF file with BOM: BOM is kept' ($eb[0] -eq 0xEF -and $eb[1] -eq 0xBB -and $eb[2] -eq 0xBF)
    Check 'CRLF file with BOM: block lines use CRLF' ($et.Contains("<!-- BEGIN aws-modernize -->`r`n") -and -not ($et -match "[^`r]`n"))
    Invoke-Installer @('-Uninstall', '-Harness', 'codex', '-Project', $E) | Out-Null
    Check 'CRLF file with BOM: uninstall restores the exact bytes' ([Convert]::ToBase64String([System.IO.File]::ReadAllBytes($ef)) -eq [Convert]::ToBase64String($crlfBytes))

    # ------------------------------------------------------------ 5. uninstall
    $other = Join-Parts $P @('.claude', 'skills', 'other-skill')
    New-Item -ItemType Directory -Force -Path $other | Out-Null
    Set-Bytes (Join-Path $other 'SKILL.md') "x`n"
    Set-Bytes (Join-Parts $P @('.claude', 'settings.json')) "{}`n"
    Expect-Exit 0 'uninstall all harnesses' @('-Uninstall', '-Harness', 'all', '-Project', $P)
    foreach ($d in @((Join-Parts '.claude' @('skills', $Skill)), '.agents', '.kiro', (Join-Path '.claude' 'rules'))) {
        Check "$d removed" (-not (Test-Path -LiteralPath (Join-Path $P $d)))
    }
    Check 'AGENTS.md removed (it held only the block)' (-not (Test-Path -LiteralPath $agents))
    Check 'another skill is left alone' (Test-Path -LiteralPath (Join-Path $other 'SKILL.md') -PathType Leaf)
    Check "the user's settings.json is left alone" (Test-Path -LiteralPath (Join-Parts $P @('.claude', 'settings.json')) -PathType Leaf)
    Expect-Exit 1 'doctor reports nothing installed' @('-Doctor', '-Project', $P)
    Expect-Exit 0 'uninstall when nothing is installed' @('-Uninstall', '-Harness', 'all', '-Project', $P)

    # -------------------------------------------------------------- 6. global
    Expect-Exit 0 'global install' @('-Harness', 'all', '-Global')
    foreach ($d in $SkillDirs) {
        Check "global $d installed" (Test-Path -LiteralPath (Join-Parts $HomeDir @($d, 'SKILL.md')) -PathType Leaf)
    }
    Check 'global install writes no rules file' (-not (Test-Path -LiteralPath (Join-Parts $HomeDir @('.claude', 'rules'))))
    Check 'global install writes no steering file' (-not (Test-Path -LiteralPath (Join-Parts $HomeDir @('.kiro', 'steering'))))
    Check 'global install writes no AGENTS.md' (-not (Test-Path -LiteralPath (Join-Path $HomeDir 'AGENTS.md')))
    Expect-Exit 0 'global doctor passes' @('-Doctor', '-Global')
    Expect-Exit 0 'global uninstall' @('-Uninstall', '-Harness', 'all', '-Global')
    Check 'global skill removed' (-not (Test-Path -LiteralPath (Join-Parts $HomeDir @('.claude', 'skills', $Skill))))

    # --------------------------------------------------------- 7. bad requests
    Expect-Exit 2 'missing -Harness is a usage error' @('-Project', $P)
    Expect-Exit 2 'unknown harness is a usage error' @('-Harness', 'cursor', '-Project', $P)
    Expect-Exit 2 '-Global with -Project is a usage error' @('-Harness', 'claude', '-Global', '-Project', $P)
    Expect-Exit 2 '-Uninstall with -Doctor is a usage error' @('-Harness', 'claude', '-Uninstall', '-Doctor', '-Project', $P)
    Expect-Exit 1 'home directory as project is refused' @('-Harness', 'claude', '-Project', $HomeDir)
    Check 'nothing written into the home directory' (-not (Test-Path -LiteralPath (Join-Path $HomeDir '.claude')))
    Expect-Exit 1 'missing project directory is refused' @('-Harness', 'claude', '-Project', (Join-Path $T 'does-not-exist'))
    Expect-Exit 1 'doctor for a harness that is not installed fails' @('-Doctor', '-Harness', 'claude', '-Project', $C)
    Expect-Exit 0 '-Help succeeds' @('-Help')
    Expect-Exit 0 'comma-separated harness list in one string' @('-Harness', 'claude,kiro', '-Project', $C)
    Check 'both listed harnesses were installed' ((Test-Path -LiteralPath (Join-Parts $C @('.claude', 'skills', $Skill))) -and (Test-Path -LiteralPath (Join-Parts $C @('.kiro', 'skills', $Skill))) -and -not (Test-Path -LiteralPath (Join-Path $C '.agents')))

    # ------------------------------------- 8. run from memory (the irm pattern)
    $M = New-Dir 'from-memory'
    $block = [scriptblock]::Create((Get-Text $Install))
    $global:LASTEXITCODE = 99
    Write-Host '     (the two error lines below are expected: they come from the two failing in-memory runs)'
    & $block -Harness claude -Project $M -From (Join-Path $T 'no-such-dir') 6>$null | Out-Null
    Check 'a failure run from memory sets LASTEXITCODE 1 and keeps the session' ($global:LASTEXITCODE -eq 1)
    & $block -Harness nope -Project $M 6>$null | Out-Null
    Check 'a usage error run from memory sets LASTEXITCODE 2' ($global:LASTEXITCODE -eq 2)

    # ---------------------------------------------------------- 9. release files
    if ($Dist) {
        $Dist = (Resolve-Path -LiteralPath $Dist).ProviderPath
        $lonely = New-Dir 'lonely'
        $lonelyInstall = Join-Path $lonely 'install.ps1'
        Copy-Item -LiteralPath (Join-Path $Dist 'install.ps1') -Destination $lonelyInstall
        Check 'the release install.ps1 is this install.ps1' (Test-SameBytes $lonelyInstall $Install)
        $Install = $lonelyInstall

        $R = New-Dir 'from-release'
        Expect-Exit 0 'released install.ps1 installs with -From' @('-Harness', 'claude', '-Project', $R, '-From', $Dist)
        Check 'release install equals the source skill' ((Get-TreeSum (Join-Parts $R @('.claude', 'skills', $Skill)) @('.install-manifest')) -eq $SourceSum)

        $bad = New-Dir 'dist-bad'
        Copy-Item -Path (Join-Path $Dist '*') -Destination $bad -Recurse
        [System.IO.File]::AppendAllText((Join-Path $bad "$Skill.zip"), 'tampered')
        $R3 = New-Dir 'from-bad'
        Expect-Exit 1 'a zip that fails its checksum is refused' @('-Harness', 'claude', '-Project', $R3, '-From', $bad)
        Check 'the refusal names the checksum' ($script:Last -match 'checksum mismatch')
        Check 'nothing installed from the bad zip' (-not (Test-Path -LiteralPath (Join-Path $R3 '.claude')))

        # Serve the release files on the loopback interface only and install over HTTP.
        $port = Get-Random -Minimum 20000 -Maximum 60000
        $job = Start-Job -ArgumentList $Dist, $port -ScriptBlock {
            param($dir, $port)
            $listener = New-Object System.Net.HttpListener
            $listener.Prefixes.Add("http://127.0.0.1:$port/")
            $listener.Start()
            while ($listener.IsListening) {
                $ctx = $listener.GetContext()
                $name = $ctx.Request.Url.LocalPath.TrimStart('/')
                $file = Join-Path $dir $name
                if ($name -and -not $name.Contains('/') -and (Test-Path -LiteralPath $file -PathType Leaf)) {
                    $bytes = [System.IO.File]::ReadAllBytes($file)
                    $ctx.Response.ContentLength64 = $bytes.Length
                    $ctx.Response.OutputStream.Write($bytes, 0, $bytes.Length)
                }
                else { $ctx.Response.StatusCode = 404 }
                $ctx.Response.Close()
            }
        }
        try {
            $ready = $false
            for ($i = 0; $i -lt 100 -and -not $ready; $i++) {
                try { Invoke-WebRequest -UseBasicParsing -Uri "http://127.0.0.1:$port/checksums.txt" | Out-Null; $ready = $true }
                catch { Start-Sleep -Milliseconds 100 }
            }
            Check 'the loopback release server is up' $ready
            $env:AWS_MODERNIZE_RELEASE_BASE_URL = "http://127.0.0.1:$port/"
            $R2 = New-Dir 'from-url'
            Expect-Exit 0 'install.ps1 downloads from the release URL' @('-Harness', 'kiro', '-Project', $R2)
            Check 'downloaded install equals the source skill' ((Get-TreeSum (Join-Parts $R2 @('.kiro', 'skills', $Skill)) @('.install-manifest')) -eq $SourceSum)
            Expect-Exit 0 '-Version that matches the archive is accepted' @('-Harness', 'kiro', '-Project', $R2, '-Version', $ver)
            Expect-Exit 1 '-Version that differs from the archive is refused' @('-Harness', 'kiro', '-Project', $R2, '-Version', '9.9.9')
            $env:AWS_MODERNIZE_RELEASE_BASE_URL = "http://127.0.0.1:$port/missing"
            $R4 = New-Dir 'from-404'
            Expect-Exit 1 'a release URL that returns 404 fails' @('-Harness', 'claude', '-Project', $R4)
            Check 'nothing installed after a failed download' (-not (Test-Path -LiteralPath (Join-Path $R4 '.claude')))
        }
        finally {
            Remove-Item Env:AWS_MODERNIZE_RELEASE_BASE_URL -ErrorAction SilentlyContinue
            Stop-Job $job -ErrorAction SilentlyContinue
            Remove-Job $job -Force -ErrorAction SilentlyContinue
        }
        $Install = Join-Path $Repo 'install.ps1'
    }
    else {
        Skip 'release tests (pass -Dist <directory built by scripts/package-release.sh>)'
    }

    # ------------------------------------------- 10. MCP and install.sh parity
    if ($OnWindows) {
        Skip 'MCP tests (the CLI stand-ins are sh scripts)'
        Skip 'install.sh cross-checks'
    }
    else {
        $bin = New-Dir 'bin'
        $log = Join-Path $T 'cli.log'
        foreach ($cli in @('claude', 'codex', 'kiro-cli')) {
            $body = @"
#!/bin/sh
if [ "`$1" = "--version" ]; then echo "$cli 0.0.0-test"; exit 0; fi
printf '%s|%s|%s\n' "$cli" "`$(pwd -P)" "`$*" >>"$log"
if [ "`${FAKE_EXISTS:-0}" = 1 ] && [ "`$1 `$2" = "mcp add" ]; then echo "MCP server already exists"; exit 1; fi
if [ "`${FAKE_BROKEN:-0}" = 1 ] && [ "`$1 `$2" = "mcp add" ]; then echo "boom" >&2; exit 3; fi
if [ "$cli" = codex ] && [ "`$1 `$2" = "mcp get" ]; then exit 1; fi
exit 0
"@
            Set-Bytes (Join-Path $bin $cli) ($body.Replace("`r`n", "`n") + "`n")
            & chmod +x (Join-Path $bin $cli)
        }
        $oldPath = $env:PATH
        $env:PATH = $bin + [System.IO.Path]::PathSeparator + $env:PATH
        $servers = @(Get-Content -LiteralPath (Join-Parts $Repo @('harness', 'mcp-servers.txt')) | Where-Object { $_ -and -not $_.StartsWith('#') }).Count
        $X = New-Dir 'mcp'
        $Xreal = (Resolve-Path -LiteralPath $X).ProviderPath

        Set-Bytes $log ''
        Expect-Exit 0 'install with -Mcp' @('-Harness', 'all', '-Project', $X, '-Mcp')
        $calls = @(Get-Content -LiteralPath $log)
        Check 'claude registered every server' (@($calls | Where-Object { $_ -match '^claude\|.*\|mcp add ' }).Count -eq $servers)
        Check 'kiro registered every server' (@($calls | Where-Object { $_ -match '^kiro-cli\|.*\|mcp add ' }).Count -eq $servers)
        Check 'codex registered every server' (@($calls | Where-Object { $_ -match '^codex\|.*\|mcp add ' }).Count -eq $servers)
        Check 'claude: project scope, env and command are passed' ($calls -ccontains "claude|$Xreal|mcp add -s project awslabs-ecs -e FASTMCP_LOG_LEVEL=ERROR -e ALLOW_WRITE=false -e ALLOW_SENSITIVE_DATA=false -- uvx --from awslabs-ecs-mcp-server ecs-mcp-server")
        Check 'claude: server without env' ($calls -ccontains "claude|$Xreal|mcp add -s project playwright -- npx @playwright/mcp@latest")
        Check 'kiro: workspace scope, args and env are passed' ($calls -ccontains "kiro-cli|$Xreal|mcp add --name awslabs-ecs --scope workspace --command uvx --args=--from --args=awslabs-ecs-mcp-server --args=ecs-mcp-server --env FASTMCP_LOG_LEVEL=ERROR --env ALLOW_WRITE=false --env ALLOW_SENSITIVE_DATA=false")
        Check 'codex: env and command are passed' (@($calls | Where-Object { $_.EndsWith('|mcp add awslabs-eks --env FASTMCP_LOG_LEVEL=ERROR -- uvx awslabs.eks-mcp-server@latest') }).Count -eq 1)
        Check 'no server is registered with write access' (@($calls | Where-Object { $_ -match 'allow-write|allow-sensitive-data-access|ALLOW_WRITE=true' }).Count -eq 0)
        Check 'codex scope note is printed' ($script:Last -match 'apply to all projects')
        Check 'doctor-style version lookup is not logged as an MCP call' (@($calls | Where-Object { $_ -match '--version' }).Count -eq 0)

        Set-Bytes $log ''
        Expect-Exit 0 'install without -Mcp' @('-Harness', 'all', '-Project', $X)
        Check 'no CLI call without -Mcp' ((Get-Item -LiteralPath $log).Length -eq 0)

        $env:FAKE_EXISTS = '1'
        Expect-Exit 0 'servers that already exist are left alone' @('-Harness', 'claude,kiro', '-Project', $X, '-Mcp')
        Check 'the output says they were left as they are' ($script:Last -match 'already registered, left as it is')
        Remove-Item Env:FAKE_EXISTS
        $env:FAKE_BROKEN = '1'
        Expect-Exit 1 'a failing MCP registration is reported' @('-Harness', 'claude', '-Project', $X, '-Mcp')
        Check 'the failure message carries the CLI error text' ($script:Last -match 'boom')
        Check 'the skill is still installed after an MCP failure' (Test-Path -LiteralPath (Join-Parts $X @('.claude', 'skills', $Skill, 'SKILL.md')) -PathType Leaf)
        Remove-Item Env:FAKE_BROKEN

        Set-Bytes $log ''
        Expect-Exit 0 'global install with -Mcp' @('-Harness', 'claude,kiro', '-Global', '-Mcp')
        $calls = @(Get-Content -LiteralPath $log)
        Check 'claude uses user scope for a global install' (@($calls | Where-Object { $_ -match '^claude\|.*\|mcp add -s user awslabs-cdk ' }).Count -eq 1)
        Check 'kiro uses global scope for a global install' (@($calls | Where-Object { $_ -match '^kiro-cli\|.*\|mcp add --name awslabs-cdk --scope global ' }).Count -eq 1)
        Invoke-Installer @('-Uninstall', '-Harness', 'all', '-Global') | Out-Null

        Set-Bytes $log ''
        Expect-Exit 0 'uninstall with -Mcp' @('-Uninstall', '-Harness', 'all', '-Project', $X, '-Mcp')
        $calls = @(Get-Content -LiteralPath $log)
        Check 'claude removed every server' (@($calls | Where-Object { $_ -match '^claude\|.*\|mcp remove -s project ' }).Count -eq $servers)
        Check 'kiro removed every server' (@($calls | Where-Object { $_ -match '^kiro-cli\|.*\|mcp remove --name .* --scope workspace' }).Count -eq $servers)
        Check 'codex removed every server' (@($calls | Where-Object { $_ -match '^codex\|.*\|mcp remove ' }).Count -eq $servers)

        # install.sh and install.ps1 must agree on the manifest and on the files they write.
        $sh = Get-Command sh -ErrorAction SilentlyContinue
        if ($sh) {
            $S1 = New-Dir 'by-sh'
            & sh (Join-Path $Repo 'install.sh') --harness all --project $S1 2>&1 | Out-Null
            Expect-Exit 0 'install.ps1 doctor accepts an install.sh installation' @('-Doctor', '-Project', $S1)
            $S2 = New-Dir 'by-ps1'
            Invoke-Installer @('-Harness', 'all', '-Project', $S2) | Out-Null
            & sh (Join-Path $Repo 'install.sh') --doctor --project $S2 2>&1 | Out-Null
            Check 'install.sh doctor accepts an install.ps1 installation' ($LASTEXITCODE -eq 0)
            Check 'both installers write identical files' ((Get-TreeSum $S1 @()) -eq (Get-TreeSum $S2 @()))
            & sh (Join-Path $Repo 'install.sh') --uninstall --harness all --project $S2 2>&1 | Out-Null
            Check 'install.sh removes an install.ps1 installation completely' (@(Get-ChildItem -LiteralPath $S2 -Force).Count -eq 0)
            Expect-Exit 0 'install.ps1 removes an install.sh installation' @('-Uninstall', '-Harness', 'all', '-Project', $S1)
            Check 'nothing is left behind' (@(Get-ChildItem -LiteralPath $S1 -Force).Count -eq 0)
        }
        else {
            Skip 'install.sh cross-checks (sh not found)'
        }
        $env:PATH = $oldPath
    }
}
finally {
    Remove-Item -LiteralPath $T -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ''
Write-Host "$($script:Pass) passed, $($script:Fail) failed, $($script:Skipped) skipped"
if ($script:Fail -gt 0) { exit 1 }
exit 0
