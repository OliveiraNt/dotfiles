$ErrorActionPreference = 'Stop'

$source = Join-Path $PSScriptRoot 'starship\starship.toml'
$configDirectory = Join-Path $HOME '.config'
$target = Join-Path $configDirectory 'starship.toml'

if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
    throw "Arquivo de configuração não encontrado: $source"
}

New-Item -ItemType Directory -Path $configDirectory -Force | Out-Null

$existingTarget = Get-Item -LiteralPath $target -Force -ErrorAction SilentlyContinue
if ($null -ne $existingTarget) {
    $timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $backup = "$target.backup.$timestamp"
    $suffix = 0
    while (Test-Path -LiteralPath $backup) {
        $suffix++
        $backup = "$target.backup.$timestamp.$suffix"
    }
    Move-Item -LiteralPath $target -Destination $backup
    Write-Host "Backup criado: $backup"
}

try {
    New-Item -ItemType SymbolicLink -Path $target -Target $source -ErrorAction Stop | Out-Null
    Write-Host "Link criado: $target -> $source"
}
catch {
    Copy-Item -LiteralPath $source -Destination $target
    Write-Host "Link simbólico indisponível; configuração copiada para $target"
}