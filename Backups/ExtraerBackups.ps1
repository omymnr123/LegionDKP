$ErrorActionPreference = 'Stop'
$backupDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$wowRoot = Resolve-Path (Join-Path $backupDir '..\..\..\..')
$svFiles = Get-ChildItem -Path (Join-Path $wowRoot 'WTF\Account') -Filter 'LegionDKP.lua' -Recurse -File -ErrorAction SilentlyContinue |
    Where-Object { $_.FullName -like '*\SavedVariables\LegionDKP.lua' } |
    Sort-Object LastWriteTime -Descending

if (-not $svFiles -or $svFiles.Count -eq 0) {
    Write-Host '[LegionDKP] No se encontro SavedVariables\LegionDKP.lua. Entra en WoW, pulsa "Guardar Backup (Archivo)" y haz /reload o cierra sesion.' -ForegroundColor Yellow
    exit 1
}

function Unescape-LuaString([string]$s) {
    $sb = [System.Text.StringBuilder]::new($s.Length)
    $i = 0
    while ($i -lt $s.Length) {
        $c = $s[$i]
        if ($c -eq '\' -and ($i + 1) -lt $s.Length) {
            $n = $s[$i + 1]
            switch ($n) {
                'n'  { [void]$sb.Append("`n"); $i += 2; continue }
                'r'  { [void]$sb.Append("`r"); $i += 2; continue }
                't'  { [void]$sb.Append("`t"); $i += 2; continue }
                '\'  { [void]$sb.Append('\');  $i += 2; continue }
                '"'  { [void]$sb.Append('"');  $i += 2; continue }
                "'"  { [void]$sb.Append("'");  $i += 2; continue }
                default {
                    if ($n -match '\d') {
                        $digits = ''
                        $j = $i + 1
                        while ($j -lt $s.Length -and $digits.Length -lt 3 -and $s[$j] -match '\d') {
                            $digits += $s[$j]
                            $j++
                        }
                        [void]$sb.Append([char][int]$digits)
                        $i = $j
                        continue
                    }
                    [void]$sb.Append($n); $i += 2; continue
                }
            }
        } else {
            [void]$sb.Append($c)
            $i++
        }
    }
    return $sb.ToString()
}

$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
$extracted = 0
$latestJson = $null
$latestTxt = $null

foreach ($sv in $svFiles) {
    $raw = [System.IO.File]::ReadAllText($sv.FullName, $utf8NoBom)
    if ($raw -notmatch 'LegionDKP_Backups\s*=') { continue }

    $inBackups = $false
    $inEntries = $false
    $depth = 0
    $entriesDepth = 0
    $cur = $null

    foreach ($line in ($raw -split "\r?\n")) {
        $t = $line.Trim()

        if (-not $inBackups) {
            if ($t -match '^LegionDKP_Backups\s*=\s*\{') {
                $inBackups = $true
                $depth = 1
            }
            continue
        }

        if ($t -match '^\["entries"\]\s*=\s*\{') {
            $depth++
            $inEntries = $true
            $entriesDepth = $depth
            continue
        }

        if ($t -match '^\{(?:\s*--.*)?$' -or $t -match '=\s*\{(?:\s*--.*)?$') {
            if ($inEntries -and $depth -eq $entriesDepth) {
                $cur = @{}
            }
            $depth++
            continue
        }

        if ($inEntries -and $depth -eq ($entriesDepth + 1) -and $cur -ne $null) {
            if ($t -match '^\["(dateFile|id|json|backupText)"\]\s*=\s*"((?:[^"\\]|\\.)*)"\s*,?(?:\s*--.*)?$') {
                $cur[$Matches[1]] = Unescape-LuaString $Matches[2]
            } elseif ($t -match '^\["(revision|playerCount|ledgerCount)"\]\s*=\s*(-?\d+)\s*,?(?:\s*--.*)?$') {
                $cur[$Matches[1]] = $Matches[2]
            }
        }

        if ($t -match '^\}\s*,?(?:\s*--.*)?$') {
            $depth--
            if ($inEntries -and $depth -eq $entriesDepth -and $cur -ne $null) {
                if ($cur.ContainsKey('dateFile')) {
                    $rev = if ($cur.ContainsKey('revision')) { $cur['revision'] } else { '0' }
                    $baseName = "LegionDKP_$($cur['dateFile'])_rev$rev"
                    if ($cur.ContainsKey('json') -and $cur['json']) {
                        [System.IO.File]::WriteAllText((Join-Path $backupDir "$baseName.json"), $cur['json'], $utf8NoBom)
                        if (-not $latestJson) { $latestJson = $cur['json'] }
                        $extracted++
                    }
                    if ($cur.ContainsKey('backupText') -and $cur['backupText']) {
                        [System.IO.File]::WriteAllText((Join-Path $backupDir "$baseName.txt"), $cur['backupText'], $utf8NoBom)
                        if (-not $latestTxt) { $latestTxt = $cur['backupText'] }
                    }
                }
                $cur = $null
            } elseif ($inEntries -and $depth -lt $entriesDepth) {
                $inEntries = $false
            }
            if ($depth -le 0) {
                $inBackups = $false
                break
            }
        }
    }

    if ($extracted -gt 0) { break }
}

if ($latestJson) {
    [System.IO.File]::WriteAllText((Join-Path $backupDir 'ULTIMO_BACKUP.json'), $latestJson, $utf8NoBom)
}
if ($latestTxt) {
    [System.IO.File]::WriteAllText((Join-Path $backupDir 'ULTIMO_BACKUP.txt'), $latestTxt, $utf8NoBom)
}

if ($extracted -gt 0) {
    Write-Host "[LegionDKP] Extraidos $extracted respaldo(s) completos en: $backupDir" -ForegroundColor Green
} else {
    Write-Host '[LegionDKP] No se encontraron backups en LegionDKP_Backups. Pulsa "Guardar Backup (Archivo)" dentro de WoW y haz /reload primero.' -ForegroundColor Yellow
}
