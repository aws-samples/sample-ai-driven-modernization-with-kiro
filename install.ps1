<#
.SYNOPSIS
  Installer for the aws-modernize skill (Windows PowerShell 5.1 and PowerShell 7).

.DESCRIPTION
  From a clone:
    .\install.ps1 -Harness claude,codex,kiro -Project C:\path\to\workspace
  From a release:
    & ([scriptblock]::Create((irm https://github.com/<owner>/<repo>/releases/latest/download/install.ps1))) -Harness claude

  Project install, paths relative to the project directory:
    claude  .claude\skills\aws-modernize\   .claude\rules\aws-modernize.md
    codex   .agents\skills\aws-modernize\   a marked block in AGENTS.md
    kiro    .kiro\skills\aws-modernize\     .kiro\steering\aws-modernize.md
  With -Global only the skill directory is written, under the home directory.

.PARAMETER Harness
  claude, codex, kiro, or all. Several values are separated by commas.
.PARAMETER Project
  Project directory to install into. Default: the current directory.
.PARAMETER Global
  Install the skill under the home directory, for all projects.
.PARAMETER Mcp
  Also register the optional MCP servers. With -Uninstall: remove them.
.PARAMETER Uninstall
  Remove what this installer installed for the given harnesses.
.PARAMETER Doctor
  Check an installation (all harnesses unless -Harness is given).
.PARAMETER Version
  Install this release (x.y.z) instead of the latest one.
.PARAMETER From
  Install from a directory that holds the release files (offline).
#>
[CmdletBinding()]
param(
    [string[]]$Harness,
    [string]$Project,
    [switch]$Global,
    [switch]$Mcp,
    [switch]$Uninstall,
    [switch]$Doctor,
    [string]$Version,
    [string]$From,
    [switch]$Help
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$Skill = 'aws-modernize'
$Repo = 'aws-samples/sample-ai-driven-modernization-with-kiro'
if ($env:AWS_MODERNIZE_REPO) { $Repo = $env:AWS_MODERNIZE_REPO }
$ManifestName = '.install-manifest'
$OsMetadataFiles = @('.DS_Store', 'Thumbs.db', 'desktop.ini')
$BackupDirName = '.aws-modernize-backup'
$BeginMark = '<!-- BEGIN aws-modernize -->'
$EndMark = '<!-- END aws-modernize -->'
$BlockNote = '<!-- Managed by the aws-modernize installer. Changes inside this block are overwritten on update. -->'
$Utf8NoBom = New-Object System.Text.UTF8Encoding $false
$OnWindows = ([System.IO.Path]::DirectorySeparatorChar -eq '\')

$script:ExitCode = 0
$script:Failed = $false
$script:Src = $null
$script:Tmp = $null
$script:Root = $null
$script:Scope = 'project'
$script:Stamp = (Get-Date).ToString('yyyyMMdd-HHmmss')

function Show-Usage {
    Write-Host @'
Usage: install.ps1 -Harness <list> [options]

  -Harness <list>   claude, codex, kiro, or all (comma-separated)
  -Project <dir>    Project directory to install into (default: current directory)
  -Global           Install the skill under the home directory, for all projects
  -Mcp              Also register the optional MCP servers (with -Uninstall: remove them)
  -Uninstall        Remove what this installer installed for the given harnesses
  -Doctor           Check an installation (all harnesses unless -Harness is given)
  -Version <x.y.z>  Install this release instead of the latest one
  -From <dir>       Install from a directory that holds the release files (offline)
  -Help             Show this help

Environment:
  AWS_MODERNIZE_REPO              GitHub owner/repo that publishes the releases
  AWS_MODERNIZE_RELEASE_BASE_URL  URL of a directory that holds the release files
'@
}

function Say([string]$Message) { Write-Host $Message }
function Warn([string]$Message) { [Console]::Error.WriteLine("warning: $Message") }

# Stops the run. Code 2 is a usage error, code 1 any other failure.
function Fail([string]$Message, [int]$Code = 1) {
    $script:ExitCode = $Code
    throw $Message
}

function Join-Parts([string]$Base, [string[]]$Parts) {
    $p = $Base
    foreach ($part in $Parts) { $p = Join-Path $p $part }
    return $p
}

function Get-Relative([string]$Path) {
    $rootWithSep = $script:Root.TrimEnd('\', '/') + [System.IO.Path]::DirectorySeparatorChar
    if ($Path.StartsWith($rootWithSep)) { return $Path.Substring($rootWithSep.Length) }
    return $Path
}

function Get-Sha256([string]$Path) {
    return (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash.ToLowerInvariant()
}

function Read-TextFile([string]$Path) {
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    $bom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
    $offset = 0
    if ($bom) { $offset = 3 }
    $text = $Utf8NoBom.GetString($bytes, $offset, $bytes.Length - $offset)
    return @{ Text = $text; Bom = $bom }
}

function Write-TextFile([string]$Path, [string]$Text, [bool]$Bom) {
    [System.IO.File]::WriteAllText($Path, $Text, (New-Object System.Text.UTF8Encoding $Bom))
}

function Remove-IfEmpty([string]$Dir) {
    if ((Test-Path -LiteralPath $Dir -PathType Container) -and
        (@(Get-ChildItem -LiteralPath $Dir -Force).Count -eq 0)) {
        Remove-Item -LiteralPath $Dir -Force
    }
}

# ------------------------------------------------------------------- paths

function Get-SkillDir([string]$H) {
    switch ($H) {
        'claude' { return Join-Parts $script:Root @('.claude', 'skills', $Skill) }
        'codex' { return Join-Parts $script:Root @('.agents', 'skills', $Skill) }
        'kiro' { return Join-Parts $script:Root @('.kiro', 'skills', $Skill) }
    }
}

# Always-on rules file. Codex has none: its rules are a block in AGENTS.md.
function Get-RulesFile([string]$H) {
    switch ($H) {
        'claude' { return Join-Parts $script:Root @('.claude', 'rules', "$Skill.md") }
        'kiro' { return Join-Parts $script:Root @('.kiro', 'steering', "$Skill.md") }
        default { return '' }
    }
}

function Get-ProductName([string]$H) {
    switch ($H) {
        'claude' { return 'Claude Code' }
        'codex' { return 'Codex CLI' }
        'kiro' { return 'Kiro CLI' }
    }
}

function Get-CliName([string]$H) {
    switch ($H) {
        'claude' { return 'claude' }
        'codex' { return 'codex' }
        'kiro' { return 'kiro-cli' }
    }
}

function Get-InvokeHint([string]$H) {
    switch ($H) {
        'claude' { return "run claude, then type /$Skill" }
        'codex' { return "run codex, then type `$$Skill" }
        'kiro' { return "run kiro-cli, then type /$Skill" }
    }
}

# ---------------------------------------------------------------- manifest

# "<sha256>  <relative path>" for every file in a directory, except the manifest and
# the metadata files that macOS and Windows file browsers create.
function Get-ManifestBody([string]$Dir) {
    $full = [System.IO.Path]::GetFullPath($Dir).TrimEnd('\', '/')
    $hashes = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([System.StringComparer]::Ordinal)
    foreach ($f in @(Get-ChildItem -LiteralPath $full -Recurse -File -Force)) {
        if ($f.Name -eq $ManifestName -or $OsMetadataFiles -contains $f.Name) { continue }
        $hashes[$f.FullName.Substring($full.Length + 1).Replace('\', '/')] = Get-Sha256 $f.FullName
    }
    $paths = New-Object string[] $hashes.Count
    $hashes.Keys.CopyTo($paths, 0)
    [Array]::Sort($paths, [System.StringComparer]::Ordinal)
    $lines = New-Object 'System.Collections.Generic.List[string]'
    foreach ($p in $paths) { $lines.Add($hashes[$p] + '  ' + $p) }
    return , $lines.ToArray()
}

function Get-ManifestEntries([string]$ManifestPath) {
    $lines = New-Object 'System.Collections.Generic.List[string]'
    foreach ($l in ((Read-TextFile $ManifestPath).Text -split "`n")) {
        $t = $l.TrimEnd("`r")
        if ($t -cmatch '^[0-9a-f]{64}  ') { $lines.Add($t) }
    }
    $arr = $lines.ToArray()
    [Array]::Sort($arr, [System.StringComparer]::Ordinal)
    return , $arr
}

function Get-ManifestValue([string]$ManifestPath, [string]$Key) {
    foreach ($l in ((Read-TextFile $ManifestPath).Text -split "`n")) {
        $t = $l.TrimEnd("`r")
        if ($t.StartsWith("$Key=")) { return $t.Substring($Key.Length + 1) }
    }
    return ''
}

function Write-Manifest([string]$Dir, [string]$H, [string]$Ver, [string]$RulesSha) {
    $lines = New-Object 'System.Collections.Generic.List[string]'
    $lines.Add('# aws-modernize install manifest. Written by the installer. Do not edit.')
    $lines.Add("version=$Ver")
    $lines.Add("harness=$H")
    $lines.Add("scope=$($script:Scope)")
    if ($RulesSha) { $lines.Add("rules_sha256=$RulesSha") }
    foreach ($l in (Get-ManifestBody $Dir)) { $lines.Add($l) }
    Write-TextFile (Join-Path $Dir $ManifestName) (($lines.ToArray() -join "`n") + "`n") $false
}

# Paths that differ between the manifest and the directory. Empty when nothing changed.
function Get-ChangedPaths([string]$Dir) {
    $expected = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([System.StringComparer]::Ordinal)
    foreach ($l in (Get-ManifestEntries (Join-Path $Dir $ManifestName))) { $expected[$l.Substring(66)] = $l.Substring(0, 64) }
    $actual = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([System.StringComparer]::Ordinal)
    foreach ($l in (Get-ManifestBody $Dir)) { $actual[$l.Substring(66)] = $l.Substring(0, 64) }
    $changed = New-Object 'System.Collections.Generic.List[string]'
    foreach ($k in $expected.Keys) {
        if (-not $actual.ContainsKey($k) -or $actual[$k] -ne $expected[$k]) { $changed.Add($k) }
    }
    foreach ($k in $actual.Keys) {
        if (-not $expected.ContainsKey($k)) { $changed.Add($k) }
    }
    $arr = $changed.ToArray()
    [Array]::Sort($arr, [System.StringComparer]::Ordinal)
    return , $arr
}

# True when every file still matches what the installer wrote and nothing was added.
function Test-Unmodified([string]$Dir) {
    if (-not (Test-Path -LiteralPath (Join-Path $Dir $ManifestName) -PathType Leaf)) { return $false }
    $changed = Get-ChangedPaths $Dir
    return ($changed.Length -eq 0)
}

function Backup-Item([string]$Path, [string]$H) {
    $bdir = Join-Parts $script:Root @($BackupDirName, "$($script:Stamp)-$H")
    New-Item -ItemType Directory -Force -Path $bdir | Out-Null
    Copy-Item -LiteralPath $Path -Destination $bdir -Recurse -Force
    Say "  kept a copy of your modified $(Split-Path -Leaf $Path) in $bdir"
}

# ------------------------------------------------------------ AGENTS.md block

function Get-BlockInfo([string]$Path) {
    $info = @{ State = 'absent'; Begin = -1; End = -1; Lines = @(); Bom = $false; Text = '' }
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $info }
    $file = Read-TextFile $Path
    $info.Text = $file.Text
    $info.Bom = $file.Bom
    $lines = $file.Text -split "`n"
    $info.Lines = $lines
    $begins = New-Object 'System.Collections.Generic.List[int]'
    $ends = New-Object 'System.Collections.Generic.List[int]'
    for ($i = 0; $i -lt $lines.Length; $i++) {
        $t = $lines[$i].TrimEnd("`r")
        if ($t -ceq $BeginMark) { $begins.Add($i) }
        if ($t -ceq $EndMark) { $ends.Add($i) }
    }
    if ($begins.Count -eq 0 -and $ends.Count -eq 0) { return $info }
    if ($begins.Count -eq 1 -and $ends.Count -eq 1 -and $begins[0] -lt $ends[0]) {
        $info.State = 'present'
        $info.Begin = $begins[0]
        $info.End = $ends[0]
    }
    else {
        $info.State = 'damaged'
    }
    return $info
}

function Get-BlockLines {
    $rules = (Read-TextFile (Join-Parts $script:Src @('harness', 'rules.md'))).Text.Replace("`r`n", "`n").TrimEnd("`n")
    $lines = New-Object 'System.Collections.Generic.List[string]'
    $lines.Add($BeginMark)
    $lines.Add($BlockNote)
    foreach ($l in ($rules -split "`n")) { $lines.Add($l) }
    $lines.Add($EndMark)
    return , $lines.ToArray()
}

# Returns $false when the markers are damaged and the file was left alone.
function Install-Block([string]$Path) {
    $info = Get-BlockInfo $Path
    if ($info.State -eq 'damaged') {
        Warn "$Path has damaged aws-modernize markers. Fix or remove the '$BeginMark' and '$EndMark' lines, then run the installer again."
        return $false
    }
    $block = Get-BlockLines
    if ($info.State -eq 'absent') {
        $text = $info.Text
        $nl = "`n"
        if ($text.Contains("`r`n")) { $nl = "`r`n" }
        if ($text.Length -gt 0) {
            if (-not $text.EndsWith("`n")) { $text += $nl }
            $text += $nl
        }
        $text += ($block -join $nl) + $nl
        Write-TextFile $Path $text $info.Bom
        return $true
    }
    $cr = ''
    if ($info.Lines[$info.Begin].EndsWith("`r")) { $cr = "`r" }
    $out = New-Object 'System.Collections.Generic.List[string]'
    for ($i = 0; $i -lt $info.Lines.Length; $i++) {
        if ($i -eq $info.Begin) { foreach ($b in $block) { $out.Add($b + $cr) } }
        if ($i -ge $info.Begin -and $i -le $info.End) { continue }
        $out.Add($info.Lines[$i])
    }
    Write-TextFile $Path ($out.ToArray() -join "`n") $info.Bom
    return $true
}

# Drops the block and the one blank line the installer put in front of it.
function Remove-Block([string]$Path) {
    $info = Get-BlockInfo $Path
    if ($info.State -eq 'absent') { return $true }
    if ($info.State -eq 'damaged') {
        Warn "$Path has damaged aws-modernize markers. Remove the block by hand."
        return $false
    }
    $first = $info.Begin
    if ($first -gt 0 -and $info.Lines[$first - 1].TrimEnd("`r") -eq '') { $first = $first - 1 }
    $out = New-Object 'System.Collections.Generic.List[string]'
    for ($i = 0; $i -lt $info.Lines.Length; $i++) {
        if ($i -ge $first -and $i -le $info.End) { continue }
        $out.Add($info.Lines[$i])
    }
    $text = $out.ToArray() -join "`n"
    if ($text.Trim().Length -eq 0) {
        Remove-Item -LiteralPath $Path -Force
    }
    else {
        Write-TextFile $Path $text $info.Bom
    }
    return $true
}

# --------------------------------------------------------------------- source

function Get-RemoteFile([string]$Url, [string]$OutFile) {
    try {
        if ($PSVersionTable.PSVersion.Major -lt 6) {
            [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        }
        $oldProgress = $ProgressPreference
        $ProgressPreference = 'SilentlyContinue'
        try { Invoke-WebRequest -UseBasicParsing -Uri $Url -OutFile $OutFile }
        finally { $ProgressPreference = $oldProgress }
    }
    catch {
        Fail "download failed: $Url ($($_.Exception.Message))"
    }
}

# Sets $script:Src to a directory that holds VERSION, skills\ and harness\.
function Resolve-Source {
    $archive = "$Skill.zip"
    $zipPath = Join-Path $script:Tmp $archive
    $sumPath = Join-Path $script:Tmp 'checksums.txt'

    if ($From) {
        if (-not (Test-Path -LiteralPath $From -PathType Container)) { Fail "-From directory not found: $From" }
        foreach ($name in @('checksums.txt', $archive)) {
            $candidate = Join-Path $From $name
            if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) { Fail "$From has no $name" }
            Copy-Item -LiteralPath $candidate -Destination (Join-Path $script:Tmp $name) -Force
        }
    }
    elseif ($PSScriptRoot -and
        (Test-Path -LiteralPath (Join-Parts $PSScriptRoot @('skills', $Skill, 'SKILL.md')) -PathType Leaf) -and
        (Test-Path -LiteralPath (Join-Parts $PSScriptRoot @('harness', 'rules.md')) -PathType Leaf)) {
        if ($Version) { Fail '-Version cannot be used when installing from a clone' 2 }
        $script:Src = $PSScriptRoot
        return
    }
    else {
        if ($env:AWS_MODERNIZE_RELEASE_BASE_URL) { $base = $env:AWS_MODERNIZE_RELEASE_BASE_URL.TrimEnd('/') }
        elseif ($Version) { $base = "https://github.com/$Repo/releases/download/v$Version" }
        else { $base = "https://github.com/$Repo/releases/latest/download" }
        Get-RemoteFile "$base/checksums.txt" $sumPath
        Get-RemoteFile "$base/$archive" $zipPath
    }

    $expected = ''
    foreach ($l in ((Read-TextFile $sumPath).Text -split "`n")) {
        $parts = @($l.Trim() -split '\s+')
        if ($parts.Count -eq 2 -and $parts[1] -ceq $archive) { $expected = $parts[0].ToLowerInvariant() }
    }
    if (-not $expected) { Fail "checksums.txt has no entry for $archive" }
    $actual = Get-Sha256 $zipPath
    if ($expected -ne $actual) { Fail "checksum mismatch for $archive (expected $expected, got $actual). Nothing was installed." }

    $extract = Join-Path $script:Tmp 'src'
    try { Expand-Archive -LiteralPath $zipPath -DestinationPath $extract -Force }
    catch { Fail "could not extract ${archive}: $($_.Exception.Message)" }
    $script:Src = Join-Path $extract $Skill
    if (-not ((Test-Path -LiteralPath (Join-Parts $script:Src @('skills', $Skill, 'SKILL.md')) -PathType Leaf) -and
            (Test-Path -LiteralPath (Join-Parts $script:Src @('harness', 'rules.md')) -PathType Leaf))) {
        Fail 'the release archive is incomplete'
    }
    $got = (Read-TextFile (Join-Path $script:Src 'VERSION')).Text.Trim()
    if ($Version -and $got -ne $Version) { Fail "asked for version $Version but the archive holds $got" }
}

# ------------------------------------------------------------------------ MCP

function Invoke-Cli([string]$Cli, [string[]]$Arguments, [bool]$InRoot) {
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    if ($InRoot) { Push-Location -LiteralPath $script:Root }
    try {
        $out = (& $Cli @Arguments 2>&1 | Out-String)
        $rc = $LASTEXITCODE
    }
    finally {
        if ($InRoot) { Pop-Location }
        $ErrorActionPreference = $old
    }
    return @{ Output = $out; Code = $rc }
}

function Get-McpServers {
    $servers = New-Object 'System.Collections.Generic.List[object]'
    foreach ($l in ((Read-TextFile (Join-Parts $script:Src @('harness', 'mcp-servers.txt'))).Text -split "`n")) {
        $t = $l.TrimEnd("`r")
        if ($t -eq '' -or $t.StartsWith('#')) { continue }
        $f = $t.Split('|')
        if ($f.Length -lt 4) { continue }
        $servers.Add(@{
                Name    = $f[0]
                Command = $f[1]
                Args    = @($f[2].Split(' ') | Where-Object { $_ -ne '' })
                Env     = @($f[3].Split(' ') | Where-Object { $_ -ne '' })
            })
    }
    return , $servers.ToArray()
}

function Add-McpServer([string]$H, $Server) {
    $name = $Server.Name
    switch ($H) {
        'claude' {
            $scope = 'project'
            if ($script:Scope -eq 'global') { $scope = 'user' }
            $a = @('mcp', 'add', '-s', $scope, $name)
            foreach ($kv in $Server.Env) { $a += @('-e', $kv) }
            $a += @('--', $Server.Command) + $Server.Args
            $r = Invoke-Cli 'claude' $a $true
        }
        'kiro' {
            $scope = 'workspace'
            if ($script:Scope -eq 'global') { $scope = 'global' }
            $a = @('mcp', 'add', '--name', $name, '--scope', $scope, '--command', $Server.Command)
            foreach ($x in $Server.Args) { $a += "--args=$x" }
            foreach ($kv in $Server.Env) { $a += @('--env', $kv) }
            $r = Invoke-Cli 'kiro-cli' $a $true
        }
        'codex' {
            $probe = Invoke-Cli 'codex' @('mcp', 'get', $name) $false
            if ($probe.Code -eq 0) {
                $r = @{ Output = 'already exists'; Code = 1 }
            }
            else {
                $a = @('mcp', 'add', $name)
                foreach ($kv in $Server.Env) { $a += @('--env', $kv) }
                $a += @('--', $Server.Command) + $Server.Args
                $r = Invoke-Cli 'codex' $a $false
            }
        }
    }
    if ($r.Code -eq 0) { Say "  MCP server ${name}: registered" }
    elseif ($r.Output -match 'already exists') { Say "  MCP server ${name}: already registered, left as it is" }
    else {
        Warn "MCP server $name was not registered for $(Get-ProductName $H): $($r.Output.Trim())"
        $script:Failed = $true
    }
}

function Remove-McpServer([string]$H, $Server) {
    $name = $Server.Name
    switch ($H) {
        'claude' {
            $scope = 'project'
            if ($script:Scope -eq 'global') { $scope = 'user' }
            Invoke-Cli 'claude' @('mcp', 'remove', '-s', $scope, $name) $true | Out-Null
        }
        'kiro' {
            $scope = 'workspace'
            if ($script:Scope -eq 'global') { $scope = 'global' }
            Invoke-Cli 'kiro-cli' @('mcp', 'remove', '--name', $name, '--scope', $scope) $true | Out-Null
        }
        'codex' { Invoke-Cli 'codex' @('mcp', 'remove', $name) $false | Out-Null }
    }
    Say "  MCP server ${name}: removed if it was registered"
}

function Invoke-Mcp([string]$H, [bool]$Remove) {
    $cli = Get-CliName $H
    if (-not (Get-Command $cli -ErrorAction SilentlyContinue)) {
        Warn "$cli is not on PATH, so MCP servers were not changed for $(Get-ProductName $H)"
        return
    }
    if ($H -eq 'codex' -and $script:Scope -eq 'project') {
        Say '  note: Codex CLI keeps MCP servers in your user configuration, so they apply to all projects'
    }
    foreach ($s in (Get-McpServers)) {
        if ($Remove) { Remove-McpServer $H $s } else { Add-McpServer $H $s }
    }
}

# -------------------------------------------------------------------- install

function Install-Harness([string]$H, [string]$SrcVersion) {
    $dst = Get-SkillDir $H
    $rules = Get-RulesFile $H
    $agents = Join-Path $script:Root 'AGENTS.md'
    $srcRules = Join-Parts $script:Src @('harness', 'rules.md')
    Say "$(Get-ProductName $H):"

    $prevRulesSha = ''
    $oldManifest = Join-Path $dst $ManifestName
    if (Test-Path -LiteralPath $oldManifest -PathType Leaf) { $prevRulesSha = Get-ManifestValue $oldManifest 'rules_sha256' }

    if ($script:Scope -eq 'project' -and $H -eq 'codex' -and (Get-BlockInfo $agents).State -eq 'damaged') {
        Install-Block $agents | Out-Null
        $script:Failed = $true
        return
    }

    $rulesSha = ''
    if ($script:Scope -eq 'project' -and $rules) { $rulesSha = Get-Sha256 $srcRules }

    $parent = Split-Path -Parent $dst
    New-Item -ItemType Directory -Force -Path $parent | Out-Null
    $stage = Join-Path $parent ".$Skill.staging.$PID"
    if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
    Copy-Item -LiteralPath (Join-Parts $script:Src @('skills', $Skill)) -Destination $stage -Recurse -Force
    foreach ($junk in @(Get-ChildItem -LiteralPath $stage -Recurse -File -Force | Where-Object { $OsMetadataFiles -contains $_.Name })) {
        Remove-Item -LiteralPath $junk.FullName -Force
    }
    Write-Manifest $stage $H $SrcVersion $rulesSha
    if (Test-Path -LiteralPath $dst) {
        if (-not (Test-Unmodified $dst)) { Backup-Item $dst $H }
        Remove-Item -LiteralPath $dst -Recurse -Force
    }
    Move-Item -LiteralPath $stage -Destination $dst
    Say "  skill: $(Get-Relative $dst)"

    if ($script:Scope -eq 'project') {
        if ($rules) {
            if ((Test-Path -LiteralPath $rules -PathType Leaf)) {
                $have = Get-Sha256 $rules
                if ($have -ne $rulesSha -and $have -ne $prevRulesSha) { Backup-Item $rules $H }
            }
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $rules) | Out-Null
            Copy-Item -LiteralPath $srcRules -Destination $rules -Force
            Say "  rules: $(Get-Relative $rules)"
        }
        else {
            Install-Block $agents | Out-Null
            Say '  rules: AGENTS.md (marked block)'
        }
    }

    if ($Mcp) { Invoke-Mcp $H $false }
    Say "  start: $(Get-InvokeHint $H)"
}

# ------------------------------------------------------------------ uninstall

function Uninstall-Harness([string]$H) {
    $dst = Get-SkillDir $H
    $rules = Get-RulesFile $H
    $agents = Join-Path $script:Root 'AGENTS.md'
    Say "$(Get-ProductName $H):"

    $prevRulesSha = ''
    $oldManifest = Join-Path $dst $ManifestName
    if (Test-Path -LiteralPath $oldManifest -PathType Leaf) { $prevRulesSha = Get-ManifestValue $oldManifest 'rules_sha256' }

    if (Test-Path -LiteralPath $dst) {
        if (-not (Test-Unmodified $dst)) { Backup-Item $dst $H }
        Remove-Item -LiteralPath $dst -Recurse -Force
        Say "  removed $(Get-Relative $dst)"
    }
    else {
        Say '  skill was not installed'
    }

    if ($script:Scope -eq 'project') {
        if ($rules) {
            if (Test-Path -LiteralPath $rules -PathType Leaf) {
                $have = Get-Sha256 $rules
                # The shipped rules text, when a clone is at hand, tells an unmodified rules file from an edited one.
                $shipped = ''
                if ($PSScriptRoot) {
                    $candidate = Join-Parts $PSScriptRoot @('harness', 'rules.md')
                    if (Test-Path -LiteralPath $candidate -PathType Leaf) { $shipped = Get-Sha256 $candidate }
                }
                if ($have -ne $prevRulesSha -and $have -ne $shipped) { Backup-Item $rules $H }
                Remove-Item -LiteralPath $rules -Force
                Say "  removed $(Get-Relative $rules)"
            }
        }
        elseif (Test-Path -LiteralPath $agents -PathType Leaf) {
            if (Remove-Block $agents) { Say '  removed the aws-modernize block from AGENTS.md' }
            else { $script:Failed = $true }
        }
    }

    # Remove directories the installer may have created, only when they are empty.
    $skillsDir = Split-Path -Parent $dst
    Remove-IfEmpty $skillsDir
    Remove-IfEmpty (Split-Path -Parent $skillsDir)
    if ($rules) {
        $rulesDir = Split-Path -Parent $rules
        Remove-IfEmpty $rulesDir
        Remove-IfEmpty (Split-Path -Parent $rulesDir)
    }

    if ($Mcp) { Invoke-Mcp $H $true }
}

# --------------------------------------------------------------------- doctor

# Returns $true when the harness is installed.
function Test-Harness([string]$H, [bool]$All) {
    $dst = Get-SkillDir $H
    $rules = Get-RulesFile $H
    $manifest = Join-Path $dst $ManifestName
    $name = Get-ProductName $H

    if (-not (Test-Path -LiteralPath $dst -PathType Container)) {
        if ($All) { Say "${name}: skill not installed here" }
        else {
            Say "${name}: FAIL, not installed at $(Get-Relative $dst)"
            $script:Failed = $true
        }
        return $false
    }
    Say "${name}:"

    if (-not (Test-Path -LiteralPath (Join-Path $dst 'SKILL.md') -PathType Leaf)) {
        Say "  FAIL  SKILL.md is missing from $(Get-Relative $dst)"
        $script:Failed = $true
    }
    elseif (-not (Test-Path -LiteralPath $manifest -PathType Leaf)) {
        Say "  FAIL  no install manifest in $(Get-Relative $dst) (not installed by this installer). Run the installer again."
        $script:Failed = $true
    }
    else {
        $ver = Get-ManifestValue $manifest 'version'
        $changed = Get-ChangedPaths $dst
        if ($changed.Length -eq 0) {
            Say "  ok    skill $(Get-Relative $dst) (version $ver)"
        }
        else {
            Say "  FAIL  skill files differ from version $ver. Run the installer again to restore them (your changes are backed up first):"
            foreach ($c in ($changed | Select-Object -First 10)) { Say "          $c" }
            $script:Failed = $true
        }
    }

    if ($script:Scope -eq 'project') {
        if ($rules) {
            if (Test-Path -LiteralPath $rules -PathType Leaf) { Say "  ok    rules $(Get-Relative $rules)" }
            else {
                Say "  FAIL  rules file $(Get-Relative $rules) is missing. Run the installer again."
                $script:Failed = $true
            }
        }
        else {
            switch ((Get-BlockInfo (Join-Path $script:Root 'AGENTS.md')).State) {
                'present' { Say '  ok    rules block in AGENTS.md' }
                'absent' {
                    Say '  FAIL  AGENTS.md has no aws-modernize block. Run the installer again.'
                    $script:Failed = $true
                }
                'damaged' {
                    Say '  FAIL  AGENTS.md has damaged aws-modernize markers. Fix or remove them, then run the installer again.'
                    $script:Failed = $true
                }
            }
        }
    }

    $cli = Get-CliName $H
    if (Get-Command $cli -ErrorAction SilentlyContinue) {
        $v = (Invoke-Cli $cli @('--version') $false).Output
        $first = @($v -split "`n")[0].Trim()
        Say "  ok    $cli found: $first"
    }
    else {
        Say "  warn  $cli is not on PATH. Install $name to use the skill."
    }
    return $true
}

# ----------------------------------------------------------------------- main

function Invoke-Main {
    if ($Help) {
        Show-Usage
        return
    }

    $action = 'install'
    if ($Uninstall -and $Doctor) { Fail '-Uninstall and -Doctor cannot be used together' 2 }
    if ($Uninstall) { $action = 'uninstall' }
    if ($Doctor) { $action = 'doctor' }

    $harnesses = New-Object 'System.Collections.Generic.List[string]'
    foreach ($item in @($Harness)) {
        if (-not $item) { continue }
        foreach ($h in $item.Split(',')) {
            $h = $h.Trim().ToLowerInvariant()
            if ($h -eq '') { continue }
            if ($h -eq 'all') { $names = @('claude', 'codex', 'kiro') }
            elseif (@('claude', 'codex', 'kiro') -contains $h) { $names = @($h) }
            else { Fail "unknown harness: $h (use claude, codex, kiro or all)" 2 }
            foreach ($n in $names) { if (-not $harnesses.Contains($n)) { $harnesses.Add($n) } }
        }
    }
    $doctorAll = $false
    if ($harnesses.Count -eq 0) {
        if ($action -eq 'doctor') {
            foreach ($n in @('claude', 'codex', 'kiro')) { $harnesses.Add($n) }
            $doctorAll = $true
        }
        else { Fail '-Harness is required' 2 }
    }

    if ($Version -and $Version -notmatch '^\d+\.\d+\.\d+') { Fail '-Version must look like 1.2.3' 2 }

    $homeDir = [Environment]::GetFolderPath('UserProfile')
    if ($Global) {
        if ($Project) { Fail '-Global and -Project cannot be used together' 2 }
        if (-not $homeDir -or -not (Test-Path -LiteralPath $homeDir -PathType Container)) { Fail 'the home directory was not found' }
        $script:Root = (Resolve-Path -LiteralPath $homeDir).ProviderPath
        $script:Scope = 'global'
    }
    else {
        $target = $Project
        if (-not $target) { $target = (Get-Location).ProviderPath }
        if (-not (Test-Path -LiteralPath $target -PathType Container)) { Fail "project directory not found: $target" }
        $script:Root = (Resolve-Path -LiteralPath $target).ProviderPath
        $script:Scope = 'project'
        if ($homeDir -and (Test-Path -LiteralPath $homeDir -PathType Container)) {
            $cmp = [System.StringComparison]::Ordinal
            if ($OnWindows) { $cmp = [System.StringComparison]::OrdinalIgnoreCase }
            $resolvedHome = (Resolve-Path -LiteralPath $homeDir).ProviderPath
            if ([string]::Equals($script:Root.TrimEnd('\', '/'), $resolvedHome.TrimEnd('\', '/'), $cmp)) {
                Fail 'the project directory is your home directory. Use -Global to install for all projects, or pass -Project <dir>.'
            }
        }
    }
    $script:Root = $script:Root.TrimEnd('\', '/')

    $script:Tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('aws-modernize-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $script:Tmp | Out-Null

    switch ($action) {
        'install' {
            Resolve-Source
            $srcVersion = (Read-TextFile (Join-Path $script:Src 'VERSION')).Text.Trim()
            Say "Installing $Skill $srcVersion ($($script:Scope)) into $($script:Root)"
            foreach ($h in $harnesses) { Install-Harness $h $srcVersion }
            if ($script:Scope -eq 'global') {
                Say 'A global install has no always-on rules file. Type the command again to resume after a context reset.'
            }
        }
        'uninstall' {
            if ($Mcp) { Resolve-Source }
            Say "Removing $Skill ($($script:Scope)) from $($script:Root)"
            foreach ($h in $harnesses) { Uninstall-Harness $h }
        }
        'doctor' {
            $found = $false
            Say "Checking $Skill ($($script:Scope)) in $($script:Root)"
            foreach ($h in $harnesses) { if (Test-Harness $h $doctorAll) { $found = $true } }
            if (-not $found -and $doctorAll) {
                Say 'Nothing is installed here.'
                $script:Failed = $true
            }
        }
    }

    if ($script:Failed) {
        if ($action -ne 'doctor') { Say 'Finished with problems. See the messages above.' }
        $script:ExitCode = 1
    }
    elseif ($action -eq 'doctor') {
        Say 'No problems found.'
    }
}

try {
    Invoke-Main
}
catch {
    if ($script:ExitCode -eq 0) { $script:ExitCode = 1 }
    [Console]::Error.WriteLine("error: $($_.Exception.Message)")
    if ($script:ExitCode -eq 2) {
        [Console]::Error.WriteLine('')
        Show-Usage
    }
}
finally {
    if ($script:Tmp -and (Test-Path -LiteralPath $script:Tmp)) {
        Remove-Item -LiteralPath $script:Tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# Run as a file: set the process exit code. Run from memory (irm): leave the user's session open.
if ($PSCommandPath) { exit $script:ExitCode }
$global:LASTEXITCODE = $script:ExitCode
