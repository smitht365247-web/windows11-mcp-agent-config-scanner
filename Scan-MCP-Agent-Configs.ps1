<#
.SYNOPSIS
    Hardened v1.1 (r3): Read-only audit of Windows 10/11 AI coding agent & MCP server JSON configs
    (Claude Desktop, Claude Code, Cursor, Windsurf, Cline, VS Code) plus Windows ODR (odr.exe)
    and Node/npx/uvx/Python runtime readiness. Config files are read in memory to count servers;
    secret values and raw JSON parse excerpts are never printed or saved.
#>
[CmdletBinding()]
param([string]$OutputFolder = $PSScriptRoot)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

if ($OutputFolder -match '^[A-Za-z]:$') { $OutputFolder += '\' }
if ([string]::IsNullOrWhiteSpace($OutputFolder)) { $OutputFolder = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).ProviderPath } }
if (-not (Test-Path -LiteralPath $OutputFolder -PathType Container)) {
    New-Item -ItemType Directory -Path $OutputFolder -Force | Out-Null
}
$OutputFolder = (Resolve-Path -LiteralPath $OutputFolder).ProviderPath

function ConvertFrom-JsoncText {
    param([string]$InputText)
    # Strip // and /* */ comments outside double-quoted JSON strings, then strip trailing commas
    $sb = New-Object System.Text.StringBuilder
    $len = $InputText.Length
    $inStr = $false
    $escaped = $false
    $i = 0
    while ($i -lt $len) {
        $ch = $InputText[$i]
        if ($inStr) {
            [void]$sb.Append($ch)
            if ($escaped) {
                $escaped = $false
            } elseif ($ch -eq '\') {
                $escaped = $true
            } elseif ($ch -eq '"') {
                $inStr = $false
            }
            $i++
            continue
        }
        if ($ch -eq '"') {
            $inStr = $true
            [void]$sb.Append($ch)
            $i++
            continue
        }
        if ($ch -eq '/' -and ($i + 1) -lt $len -and $InputText[$i + 1] -eq '/') {
            $i += 2
            while ($i -lt $len -and $InputText[$i] -ne "`r" -and $InputText[$i] -ne "`n") { $i++ }
            continue
        }
        if ($ch -eq '/' -and ($i + 1) -lt $len -and $InputText[$i + 1] -eq '*') {
            $i += 2
            while (($i + 1) -lt $len -and -not ($InputText[$i] -eq '*' -and $InputText[$i + 1] -eq '/')) { $i++ }
            $i += 2
            continue
        }
        [void]$sb.Append($ch)
        $i++
    }
    $clean = [regex]::Replace($sb.ToString(), ',(\s*[\}\]])', '$1')
    return ($clean | ConvertFrom-Json -ErrorAction Stop)
}

Write-Host "Scanning Windows 11 AI coding agent & MCP config files..." -ForegroundColor Cyan

$homeDir = if ($env:USERPROFILE) { $env:USERPROFILE } else { [Environment]::GetFolderPath('UserProfile') }
$appData = if ($env:APPDATA) { $env:APPDATA } else { [Environment]::GetFolderPath('ApplicationData') }
if ([string]::IsNullOrWhiteSpace($homeDir) -or [string]::IsNullOrWhiteSpace($appData)) {
    Write-Host "ERROR: Could not find your user profile folders (USERPROFILE / APPDATA are not set)." -ForegroundColor Red
    exit 1
}
$candidates = @(
    @{ Name = "Claude Desktop MCP"; Path = (Join-Path $appData "Claude\claude_desktop_config.json") },
    @{ Name = "Claude Code Global"; Path = (Join-Path $homeDir ".claude.json") },
    @{ Name = "Claude Code Settings"; Path = (Join-Path $homeDir ".claude\settings.json") },
    @{ Name = "Cursor Global MCP"; Path = (Join-Path $homeDir ".cursor\mcp.json") },
    @{ Name = "Windsurf Global MCP"; Path = (Join-Path $homeDir ".codeium\windsurf\mcp_config.json") },
    @{ Name = "VS Code User MCP"; Path = (Join-Path $appData "Code\User\mcp.json") },
    @{ Name = "Cline VS Code MCP"; Path = (Join-Path $appData "Code\User\globalStorage\saoudrizwan.claude-dev\settings\cline_mcp_settings.json") }
)

function Get-ServerCount([object]$Node) {
    if ($null -eq $Node -or -not ($Node -is [System.Management.Automation.PSCustomObject])) { return 0 }
    if ($Node.PSObject.Properties['mcpServers'] -and $Node.mcpServers -is [System.Management.Automation.PSCustomObject]) {
        return @($Node.mcpServers.PSObject.Properties).Count
    }
    if ($Node.PSObject.Properties['servers'] -and $Node.servers -is [System.Management.Automation.PSCustomObject]) {
        return @($Node.servers.PSObject.Properties).Count
    }
    return 0
}

$foundRows = @()
$totalServers = 0
$invalidCount = 0
$unreadableCount = 0

foreach ($c in $candidates) {
    if (Test-Path -LiteralPath $c.Path -PathType Leaf) {
        $raw = $null
        try {
            $raw = Get-Content -LiteralPath $c.Path -Raw -Encoding UTF8 -ErrorAction Stop
        } catch {
            $unreadableCount++
            $foundRows += "[UNREADABLE] $($c.Name) -> Could not read file (permission or lock) | $($c.Path)"
            continue
        }
        if ([string]::IsNullOrWhiteSpace($raw)) {
            $foundRows += "[EMPTY]      $($c.Name) -> Empty config file (0 bytes or whitespace) | $($c.Path)"
            continue
        }
        try {
            $parsed = ConvertFrom-JsoncText -InputText $raw
            $srvCount = Get-ServerCount $parsed
            # Claude Code also keeps per-project servers under "projects" in .claude.json
            $projCount = 0
            $projWith = 0
            if ($null -ne $parsed -and ($parsed -is [System.Management.Automation.PSCustomObject]) -and $parsed.PSObject.Properties['projects'] -and $parsed.projects -is [System.Management.Automation.PSCustomObject]) {
                foreach ($pp in $parsed.projects.PSObject.Properties) {
                    $n = Get-ServerCount $pp.Value
                    if ($n -gt 0) { $projCount += $n; $projWith++ }
                }
            }
            $totalServers += ($srvCount + $projCount)
            $projText = if ($projCount -gt 0) { " + $projCount in $projWith project(s)" } else { "" }
            $foundRows += "[OK]         $($c.Name) -> Valid JSON ($srvCount MCP servers$projText) | $($c.Path)"
        } catch {
            $invalidCount++
            $foundRows += "[INVALID]    $($c.Name) -> JSON Syntax Error (details suppressed) | $($c.Path)"
        }
    }
}

$runtimes = @("node", "npx", "uvx", "python", "git", "odr.exe")
$rtStatus = @()
$hasStorePython = $null
foreach ($rt in $runtimes) {
    $cmd = Get-Command $rt -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $cmd) { $rtStatus += "$rt=MISSING"; continue }
    if ($rt -eq "python" -and $cmd.Source -like "*\Microsoft\WindowsApps\*") {
        # Windows ships a python.exe shortcut that only opens the Microsoft Store.
        # It counts only if a Store Python package is actually installed.
        if ($null -eq $hasStorePython) {
            $hasStorePython = $false
            try { $hasStorePython = @(Get-AppxPackage -Name "PythonSoftwareFoundation.Python*" -ErrorAction Stop).Count -gt 0 } catch { }
        }
        if (-not $hasStorePython) { $rtStatus += "python=MISSING (only the Microsoft Store shortcut)"; continue }
    }
    $rtStatus += "$rt=OK"
}

$reportPath = Join-Path $OutputFolder ("mcp_agent_audit_{0}.txt" -f (Get-Date -Format "yyyyMMdd_HHmmss"))
$lines = @(
    "WINDOWS 11 AI CODING AGENT & MCP CONFIG AUDIT (v1.1 r3)",
    "Generated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')",
    "------------------------------------------------------------",
    "Configs Found:       $($foundRows.Count)",
    "Invalid JSON Files:  $invalidCount",
    "Unreadable Files:    $unreadableCount",
    "Total MCP Servers:   $totalServers",
    "Runtime Readiness:   $($rtStatus -join ', ')",
    "------------------------------------------------------------",
    "Detected Config Files:"
)
if ($foundRows.Count -gt 0) { $lines += $foundRows }
else { $lines += "  (No global Claude Desktop, Claude Code, Cursor, Windsurf, Cline, or VS Code MCP configs found)" }
$lines += "------------------------------------------------------------"
$lines += "NOTE: 100% read-only audit. Config files are read only to count servers; API keys and env values are never printed or saved."

try {
    $lines | Set-Content -LiteralPath $reportPath -Encoding UTF8 -ErrorAction Stop
} catch {
    $fallbackDir = Join-Path (@([Environment]::GetFolderPath('MyDocuments'), $(if ($env:USERPROFILE) { Join-Path $env:USERPROFILE 'Documents' }), [System.IO.Path]::GetTempPath()) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -First 1) "MCP-Config-Audit"
    Write-Warning "Could not save the report in '$OutputFolder' ($($_.Exception.Message)). Saving it in '$fallbackDir' instead."
    if (-not (Test-Path -LiteralPath $fallbackDir)) { New-Item -ItemType Directory -Path $fallbackDir -Force | Out-Null }
    $reportPath = Join-Path $fallbackDir (Split-Path -Leaf $reportPath)
    $lines | Set-Content -LiteralPath $reportPath -Encoding UTF8 -ErrorAction Stop
}
$lines | ForEach-Object { Write-Host $_ }
Write-Host ""
Write-Host "Audit report saved to: $reportPath" -ForegroundColor Green
exit 0
