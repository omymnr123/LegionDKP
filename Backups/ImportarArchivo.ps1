param(
    [string]$InputFile
)

$ErrorActionPreference = 'Stop'
$backupDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$targetLua = Join-Path $backupDir 'ImportarBackup.lua'
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)

if ([string]::IsNullOrWhiteSpace($InputFile)) {
    Add-Type -AssemblyName System.Windows.Forms
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = 'LegionDKP - Seleccionar archivo de backup (.json / .txt)'
    $dlg.InitialDirectory = $backupDir
    $dlg.Filter = 'Backups LegionDKP (*.json;*.txt)|*.json;*.txt|Todos los archivos (*.*)|*.*'
    if ($dlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) {
        Write-Host '[LegionDKP] Operacion cancelada.' -ForegroundColor Yellow
        exit 0
    }
    $InputFile = $dlg.FileName
}

if (-not (Test-Path -LiteralPath $InputFile)) {
    Write-Host "[LegionDKP] Archivo no encontrado: $InputFile" -ForegroundColor Red
    exit 1
}

$content = [System.IO.File]::ReadAllText($InputFile, [System.Text.Encoding]::UTF8)
if ($content.Length -gt 0 -and [int]$content[0] -eq 0xFEFF) {
    $content = $content.Substring(1)
}

function Escape-LuaString([string]$s) {
    return $s.Replace('\', '\\').Replace('"', '\"').Replace("`r", '\r').Replace("`n", '\n').Replace("`t", '\t')
}

$fileName = [System.IO.Path]::GetFileName($InputFile)
$stamp = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
$lua = @"
-- Generado automaticamente por ImportarArchivo.bat. Haz /reload en WoW y pulsa "Importar Archivo / Backups".
LegionDKP_FileImport = {
    fileName = "$(Escape-LuaString $fileName)",
    importedAt = "$(Escape-LuaString $stamp)",
    content = "$(Escape-LuaString $content)",
}
"@

[System.IO.File]::WriteAllText($targetLua, $lua, $utf8NoBom)
Write-Host "[LegionDKP] Listo: '$fileName' preparado en Backups\ImportarBackup.lua." -ForegroundColor Green
Write-Host '[LegionDKP] Ahora escribe /reload dentro de WoW y pulsa "Importar Archivo / Backups".' -ForegroundColor Cyan
