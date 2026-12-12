# Actualiza data/meta.js con las estadisticas de uso mas recientes de Smogon
# y arma equipos de ejemplo. Si hay cambios, hace commit (y push si hay remoto).
# Uso: powershell -ExecutionPolicy Bypass -File scripts\update.ps1

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$Root = Split-Path -Parent $PSScriptRoot
$DataFile = Join-Path $Root 'data\meta.js'
$LogFile = Join-Path $Root 'update.log'
$Git = 'C:\Program Files\Git\cmd\git.exe'
$Base = 'https://www.smogon.com/stats'

# Formatos a seguir. cutoffs = ratings preferidos (se usa el primero que exista).
$Formats = @(
    @{ id = 'gen9championsvgc2026regmcbo3'; name = 'VGC 2026 - Reg M-C (Bo3)'; game = 'Pokemon Champions'; doubles = $true;  cutoffs = @(1760, 1630, 1500) },
    @{ id = 'gen9championsbssregmc';        name = 'Battle Stadium Singles - Reg M-C'; game = 'Pokemon Champions'; doubles = $false; cutoffs = @(1760, 1630, 1500) },
    @{ id = 'gen9championsou';              name = 'Champions OU'; game = 'Pokemon Champions'; doubles = $false; cutoffs = @(1760, 1630, 1500) },
    @{ id = 'gen9ou';                       name = 'Gen 9 OU'; game = 'Escarlata / Purpura'; doubles = $false; cutoffs = @(1825, 1695, 1500); level = 100 }
)

$TopN = 24       # Pokemon en la tabla de uso
$PoolN = 40      # candidatos para armar equipos
$TeamsPerFormat = 3

function Write-Log($msg) {
    $line = '{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $msg
    Write-Output $line
    Add-Content -Path $LogFile -Value $line -Encoding UTF8
}

Add-Type -AssemblyName System.Web.Extensions
$Json = New-Object System.Web.Script.Serialization.JavaScriptSerializer
$Json.MaxJsonLength = [int]::MaxValue

function Get-Links($url) {
    (Invoke-WebRequest -UseBasicParsing $url).Links | ForEach-Object { $_.href }
}

# --- Nombres bonitos (moves/items/abilities vienen como ids: "fakeout") ---
function Get-ShowdownNames($file) {
    $map = @{}
    $txt = (Invoke-WebRequest -UseBasicParsing "https://play.pokemonshowdown.com/data/$file").Content
    # Permite objetos simples anidados antes de name, p. ej. flags:{breakable:1}
    foreach ($m in [regex]::Matches($txt, '"?([a-z0-9]+)"?:\{(?:[^{}]|\{[^{}]*\})*?"?name"?:"([^"]+)"')) { $map[$m.Groups[1].Value] = $m.Groups[2].Value }
    $map
}

$Names = @{}
try {
    $Names.moves = Get-ShowdownNames 'moves.js'
    $Names.items = Get-ShowdownNames 'items.js'
    $Names.abilities = Get-ShowdownNames 'abilities.js'
} catch {
    Write-Log "Aviso: no se pudieron bajar nombres de Showdown ($_). Se usan ids."
    $Names = @{ moves = @{}; items = @{}; abilities = @{} }
}

function Format-Name($kind, $id) {
    if ($Names.ContainsKey($kind) -and $Names[$kind].ContainsKey($id)) { return $Names[$kind][$id] }
    if ([string]::IsNullOrEmpty($id)) { return $id }
    $id.Substring(0, 1).ToUpper() + $id.Substring(1)
}

function Get-Top($dict, $n, $total) {
    $dict.GetEnumerator() | Where-Object { $_.Key -ne '' -and $_.Key -ne 'nothing' } |
        Sort-Object { [double]$_.Value } -Descending | Select-Object -First $n |
        ForEach-Object { [pscustomobject]@{ id = $_.Key; pct = [math]::Round(100 * [double]$_.Value / $total, 1) } }
}

function Get-Sum($dict) { ($dict.Values | ForEach-Object { [double]$_ } | Measure-Object -Sum).Sum }

function Convert-Spread($spread) {
    # "Adamant:252/0/4/0/0/252" -> nature + linea de EVs para Showdown
    $parts = $spread -split ':'
    $vals = $parts[1] -split '/'
    $labels = 'HP', 'Atk', 'Def', 'SpA', 'SpD', 'Spe'
    $evs = for ($i = 0; $i -lt 6; $i++) { if ([int]$vals[$i] -gt 0) { "$($vals[$i]) $($labels[$i])" } }
    [pscustomobject]@{ nature = $parts[0]; evs = ($evs -join ' / ') }
}

# --- Mes mas reciente publicado ---
$months = Get-Links "$Base/" | Where-Object { $_ -match '^\d{4}-\d{2}/$' } | ForEach-Object { $_.TrimEnd('/') } | Sort-Object
$Month = $months[-1]
Write-Log "Mes mas reciente en Smogon: $Month"

# Si ya tenemos ese mes, no hay nada que hacer
if (Test-Path $DataFile) {
    $current = [IO.File]::ReadAllText($DataFile)
    if ($current -match '"month":\s*"' + [regex]::Escape($Month) + '"') {
        Write-Log "Los datos ya estan al dia ($Month). Sin cambios."
        exit 0
    }
}

$available = Get-Links "$Base/$Month/chaos/"
$Out = @()

foreach ($f in $Formats) {
    $cut = $f.cutoffs | Where-Object { $available -contains "$($f.id)-$_.json" } | Select-Object -First 1
    if (-not $cut) { Write-Log "  $($f.id): no hay datos en $Month, se omite."; continue }

    Write-Log "  Bajando $($f.id)-$cut..."
    $raw = (Invoke-WebRequest -UseBasicParsing "$Base/$Month/chaos/$($f.id)-$cut.json").Content
    $j = $Json.DeserializeObject($raw)
    $data = $j['data']
    $battles = [int]$j['info']['number of battles']

    $ranked = $data.GetEnumerator() | Sort-Object { [double]$_.Value['usage'] } -Descending
    $byName = @{}
    foreach ($e in $ranked) { $byName[$e.Key] = $e.Value }

    function Get-Set($mon) {
        $d = $byName[$mon]
        $total = Get-Sum $d['Abilities']
        $itemsTotal = Get-Sum $d['Items']
        $spread = Get-Top $d['Spreads'] 1 (Get-Sum $d['Spreads'])
        $tera = $null
        if ($d.ContainsKey('Tera Types') -and $d['Tera Types'].Count -gt 0) {
            $t = Get-Top $d['Tera Types'] 1 (Get-Sum $d['Tera Types'])
            if ($t) { $tera = [pscustomobject]@{ name = (Format-Name 'none' $t.id); pct = $t.pct } }
        }
        [pscustomobject]@{
            moves     = @(Get-Top $d['Moves'] 6 $total | ForEach-Object { [pscustomobject]@{ name = (Format-Name 'moves' $_.id); pct = $_.pct } })
            items     = @(Get-Top $d['Items'] 4 $itemsTotal | ForEach-Object { [pscustomobject]@{ id = $_.id; name = (Format-Name 'items' $_.id); pct = $_.pct } })
            abilities = @(Get-Top $d['Abilities'] 2 $total | ForEach-Object { [pscustomobject]@{ name = (Format-Name 'abilities' $_.id); pct = $_.pct } })
            spread    = if ($spread) { Convert-Spread $spread.id } else { $null }
            spreadPct = if ($spread) { $spread.pct } else { 0 }
            tera      = $tera
            teammates = @(Get-Top $d['Teammates'] 5 $total | ForEach-Object { $_.id })
        }
    }

    $usage = @()
    $rank = 0
    foreach ($e in ($ranked | Select-Object -First $TopN)) {
        $rank++
        $set = Get-Set $e.Key
        $usage += [pscustomobject]@{
            rank = $rank; name = $e.Key; usage = [math]::Round(100 * [double]$e.Value['usage'], 2)
            moves = $set.moves; items = $set.items; abilities = $set.abilities
            spread = $set.spread; tera = $set.tera; teammates = $set.teammates
        }
    }

    # --- Equipos: greedy por co-ocurrencia de compañeros ---
    $pool = @($ranked | Select-Object -First $PoolN | ForEach-Object { $_.Key })
    $teams = @()
    $used = @{}
    foreach ($start in $pool) {
        if ($teams.Count -ge $TeamsPerFormat) { break }
        if ($used.ContainsKey($start)) { continue }
        $team = @($start)
        while ($team.Count -lt 6) {
            $best = $null; $bestScore = -1e18
            foreach ($c in $pool) {
                if ($team -contains $c) { continue }
                $score = 0.0
                foreach ($m in $team) {
                    $tm = $byName[$m]['Teammates']
                    if ($tm.ContainsKey($c)) { $score += [double]$tm[$c] / (Get-Sum $byName[$m]['Abilities']) }
                }
                if ($score -gt $bestScore) { $bestScore = $score; $best = $c }
            }
            $team += $best
        }
        foreach ($m in $team) { $used[$m] = $true }

        # Sets: item unico por equipo (Item Clause en VGC/BSS)
        $takenItems = @{}
        $members = @()
        $export = @()
        foreach ($m in $team) {
            $set = Get-Set $m
            $item = $set.items | Where-Object { -not ($f.doubles -or $f.id -match 'bss') -or -not $takenItems.ContainsKey($_.id) } | Select-Object -First 1
            if ($item) { $takenItems[$item.id] = $true }
            $moves = @($set.moves | Select-Object -First 4 | ForEach-Object { $_.name })
            $ability = if ($set.abilities.Count) { $set.abilities[0].name } else { '' }
            $members += [pscustomobject]@{ name = $m; item = $(if ($item) { $item.name } else { '' }); ability = $ability; moves = $moves; spread = $set.spread; tera = $(if ($set.tera) { $set.tera.name } else { $null }) }

            $lines = @()
            $lines += $(if ($item) { "$m @ $($item.name)" } else { $m })
            if ($ability) { $lines += "Ability: $ability" }
            $lines += "Level: $(if ($f.level) { $f.level } else { 50 })"
            if ($set.tera) { $lines += "Tera Type: $($set.tera.name)" }
            if ($set.spread -and $set.spread.evs) { $lines += "EVs: $($set.spread.evs)" }
            if ($set.spread) { $lines += "$($set.spread.nature) Nature" }
            foreach ($mv in $moves) { $lines += "- $mv" }
            $export += ($lines -join "`n")
        }
        $teams += [pscustomobject]@{ core = $team[0]; members = $members; export = ($export -join "`n`n") }
    }

    $Out += [pscustomobject]@{
        id = $f.id; name = $f.name; game = $f.game; doubles = $f.doubles; rating = $cut
        battles = $battles; usage = $usage; teams = $teams
    }
    Remove-Variable raw, j, data -ErrorAction SilentlyContinue
}

if ($Out.Count -eq 0) { Write-Log 'No se obtuvo ningun formato. Se deja todo igual.'; exit 1 }

$meta = [pscustomobject]@{
    month = $Month
    generated = (Get-Date).ToString('yyyy-MM-dd HH:mm')
    source = "$Base/$Month/"
    formats = $Out
}
$js = "// Generado por scripts/update.ps1 - no editar a mano`nwindow.META = " + ($meta | ConvertTo-Json -Depth 12) + ";`n"
New-Item -ItemType Directory -Force (Split-Path $DataFile) | Out-Null
[IO.File]::WriteAllText($DataFile, $js, (New-Object Text.UTF8Encoding $false))
Write-Log "meta.js escrito ($($Out.Count) formatos)."

# --- Git ---
if ((Test-Path $Git) -and (Test-Path (Join-Path $Root '.git'))) {
    Push-Location $Root
    try {
        & $Git add data/meta.js
        & $Git diff --cached --quiet
        if ($LASTEXITCODE -ne 0) {
            & $Git commit -q -m "Meta $Month (actualizado $(Get-Date -Format yyyy-MM-dd))"
            Write-Log 'Commit hecho.'
            $remote = & $Git remote
            if ($remote) { & $Git push -q; Write-Log 'Push hecho.' }
        }
    } finally { Pop-Location }
}
