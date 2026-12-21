﻿[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][ValidateSet('OpenChat', 'Test', 'Send')][string]$Mode,
    [Parameter(Mandatory = $true)][string]$ScriptPath,
    [Parameter(Mandatory = $true)][string]$TargetChatName,
    [Parameter(Mandatory = $true)][string]$StatusPath,
    [string]$ManifestPath,
    [string]$SceneName = '3ds Max scene',
    [int]$DurationSeconds = 0
)
$ErrorActionPreference = 'Stop'
try {
    if (-not (Test-Path -LiteralPath $ScriptPath -PathType Leaf)) { throw "Не найден TelegramDesktopAutomation.ps1: $ScriptPath" }
    $params = @{ Mode=$Mode; TargetChatName=$TargetChatName; StatusPath=$StatusPath }
    if ($Mode -eq 'Send') { $params.ManifestPath=$ManifestPath; $params.SceneName=$SceneName; $params.DurationSeconds=$DurationSeconds }
    & $ScriptPath @params
    exit $LASTEXITCODE
} catch {
    $msg = $_.Exception.Message -replace '[\r\n\|]+',' '
    $parent = Split-Path -Parent $StatusPath
    if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
    [IO.File]::WriteAllText($StatusPath, ('ERROR|' + $msg), [Text.UTF8Encoding]::new($false))
    exit 1
}
