param([switch]$Watch)

$ErrorActionPreference = 'Stop'
$sourceFolder = $PSScriptRoot
$workspaceRoot = Join-Path $env:LOCALAPPDATA 'Potassium\workspace'
$destinationFolder = Join-Path $workspaceRoot 'roblox-ui'
$files = @('ui.lua', 'library.lua')

if (-not (Test-Path -LiteralPath $workspaceRoot -PathType Container)) {
    throw "Potassium workspace not found: $workspaceRoot"
}

New-Item -ItemType Directory -Path $destinationFolder -Force | Out-Null

function Sync-Files {
    foreach ($name in $files) {
        $source = Join-Path $sourceFolder $name
        $destination = Join-Path $destinationFolder $name
        $sourceHash = (Get-FileHash -LiteralPath $source).Hash
        if (-not (Test-Path -LiteralPath $destination -PathType Leaf) -or
            (Get-FileHash -LiteralPath $destination).Hash -ne $sourceHash) {
            Copy-Item -LiteralPath $source -Destination $destination -Force
            Write-Host "Synced $name"
        }
    }
}

Sync-Files
if ($Watch) {
    while ($true) {
        Start-Sleep -Milliseconds 500
        try {
            Sync-Files
        } catch {
            Write-Warning $_
        }
    }
}
