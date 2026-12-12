# Actualiza los datos de la pagina:
#   data/live.js   -> VGC actual: Pikalytics (uso, builds, nucleos, top teams) + Limitless (equipos de torneo). Diario.
#   data/smogon.js -> Formatos de Smogon (stats mensuales). Solo cuando sale un mes nuevo.
# Si hay cambios hace commit, y push si el repo tiene remoto.
# Uso: powershell -ExecutionPolicy Bypass -File scripts\update.ps1

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$Root = Split-Path -Parent $PSScriptRoot
$DataDir = Join-Path $Root 'data'
$LogFile = Join-Path $Root 'update.log'
$Git = 'C:\Program Files\Git\cmd\git.exe'
$UA = @{ 'User-Agent' = 'pokemon-meta-page/1.0 (static fan site updater)' }

# ---------------- Configuracion ----------------
$PikaBase = 'https://www.pikalytics.com/ai'
$LimitlessApi = 'https://play.limitlesstcg.com/api'
$PikaMonPages = 20        # Pokemon con builds detallados (1 peticion c/u)
$LimitlessDays = 14       # antiguedad maxima de torneos
$LimitlessMinPlayers = 16
$LimitlessMaxTournaments = 40

$SmogonBase = 'https://www.smogon.com/stats'
# '*' = se elige la regulacion mas reciente que exista en el mes
$SmogonFormats = @(
    @{ id = 'gen9championsvgc2026reg*bo3'; name = 'VGC 2026 (Smogon, Bo3)'; game = 'Pokemon Champions'; strictItems = $true; cutoffs = @(1760, 1630, 1500) },
    @{ id = 'gen9championsbssreg*';        name = 'Battle Stadium Singles'; game = 'Pokemon Champions'; strictItems = $true; cutoffs = @(1760, 1630, 1500) },
    @{ id = 'gen9championsou';             name = 'Champions OU'; game = 'Pokemon Champions'; strictItems = $false; cutoffs = @(1760, 1630, 1500) },
    @{ id = 'gen9ou';                      name = 'Gen 9 OU'; game = 'Escarlata / Purpura'; strictItems = $false; cutoffs = @(1825, 1695, 1500); level = 100 }
)
$TopN = 24; $PoolN = 40; $TeamsPerFormat = 6
# ------------------------------------------------

function Write-Log($msg) {
    $line = '{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $msg
    Write-Output $line
    Add-Content -Path $LogFile -Value $line -Encoding UTF8
}
function Get-Text($url) { (Invoke-WebRequest -UseBasicParsing -Headers $UA -TimeoutSec 60 $url).Content }
function Get-Api($url) { Start-Sleep -Milliseconds 250; Invoke-RestMethod -Headers $UA -TimeoutSec 60 $url }
function Save-Js($file, $varName, $obj) {
    $js = "// Generado por scripts/update.ps1 - no editar a mano`nwindow.$varName = " + ($obj | ConvertTo-Json -Depth 14 -Compress) + ";`n"
    New-Item -ItemType Directory -Force $DataDir | Out-Null
    [IO.File]::WriteAllText((Join-Path $DataDir $file), $js, (New-Object Text.UTF8Encoding $false))
}
function New-Export($members, $level) {
    ($members | ForEach-Object {
        $l = @()
        $l += $(if ($_.item) { "$($_.name) @ $($_.item)" } else { $_.name })
        if ($_.ability) { $l += "Ability: $($_.ability)" }
        $l += "Level: $level"
        if ($_.tera) { $l += "Tera Type: $($_.tera)" }
        if ($_.evs) { $l += "EVs: $($_.evs)" }
        if ($_.nature) { $l += "$($_.nature) Nature" }
        foreach ($mv in $_.moves) { $l += "- $mv" }
        $l -join "`n"
    }) -join "`n`n"
}

# =====================================================================
# 1) EN VIVO: Pikalytics + Limitless
# =====================================================================
function Update-Live {
    # Regulacion actual = la letra mas alta que lista Pikalytics
    $idx = Get-Text "$PikaBase/topteams"
    $regs = [regex]::Matches($idx, 'gen9championsvgc2026reg(m[a-z])\b') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique
    $reg = $regs[-1]
    $fmt = "gen9championsvgc2026reg$reg"
    $regLabel = 'M-' + $reg.Substring(1).ToUpper()
    Write-Log "Regulacion actual segun Pikalytics: $regLabel ($fmt)"

    # --- Uso + nucleos ---
    $dex = Get-Text "$PikaBase/pokedex/$fmt"
    $updated = if ($dex -match '\*\*Data Updated\*\*: (\S+)') { $Matches[1] } else { '' }
    $usage = @()
    foreach ($m in [regex]::Matches($dex, '(?m)^\| (\d+) \| \*\*(.+?)\*\* \| ([\d.]+)% \| ([\d.]+)% \| (\d+-\d+) \|')) {
        $usage += [pscustomobject]@{
            rank = [int]$m.Groups[1].Value; name = $m.Groups[2].Value
            usage = [double]$m.Groups[3].Value; winrate = [math]::Round([double]$m.Groups[4].Value, 1); record = $m.Groups[5].Value
            moves = @(); items = @(); abilities = @(); teammates = @(); builds = @(); ladder = $null
        }
    }
    $cores = @()
    foreach ($sec in [regex]::Matches($dex, '(?s)### (\d)-Pokemon Cores(.*?)(?=###|\n## )')) {
        foreach ($m in [regex]::Matches($sec.Groups[2].Value, '(?m)^\| (\d+) \| ([^|]+?) \| (\d+) \| ([\d.]+)% \|')) {
            $cores += [pscustomobject]@{ size = [int]$sec.Groups[1].Value; mons = @($m.Groups[2].Value -split ', '); teams = [int]$m.Groups[3].Value; pct = [double]$m.Groups[4].Value }
        }
    }
    Write-Log "  Pikalytics: $($usage.Count) Pokemon, $($cores.Count) nucleos."

    # --- Builds por Pokemon ---
    foreach ($u in ($usage | Select-Object -First $PikaMonPages)) {
        try {
            $p = Get-Text "$PikaBase/pokedex/$fmt/$([uri]::EscapeDataString($u.name))"
            Start-Sleep -Milliseconds 250
        } catch { Write-Log "  Aviso: sin pagina para $($u.name)"; continue }
        function Get-Pct($section) {
            if ($p -match "(?s)## Common $section\r?\n(.*?)(?=\r?\n## |\z)") {
                @([regex]::Matches($Matches[1], '- \*\*(.+?)\*\*: ([\d.]+)%') | Select-Object -First 6 | ForEach-Object { [pscustomobject]@{ name = $_.Groups[1].Value; pct = [math]::Round([double]$_.Groups[2].Value, 1) } })
            } else { @() }
        }
        $u.moves = Get-Pct 'Moves'; $u.items = Get-Pct 'Items'; $u.abilities = Get-Pct 'Abilities'
        $u.teammates = @(Get-Pct 'Teammates' | ForEach-Object { $_.name })
        if ($p -match '\*\*Top on ladder\*\*: (.+?)(?:, from|\r?\n)') { $u.ladder = $Matches[1] }
        $builds = @()
        foreach ($b in [regex]::Matches($p, '(?s)### Build \d+: (\d+) of \d+ teams \(([\d.]+)%\)(.*?)```\r?\n(.*?)```')) {
            $body = $b.Groups[3].Value
            $builds += [pscustomobject]@{
                share = [double]$b.Groups[2].Value
                winrate = if ($body -match 'Tournament Win Rate\*\*: ([\d.]+)%') { [double]$Matches[1] } else { $null }
                best = if ($body -match 'Best Finish\*\*: (.+)') { $Matches[1].Trim() } else { '' }
                paste = $b.Groups[4].Value.Trim()
            }
        }
        $u.builds = @($builds | Select-Object -First 3)
    }

    # --- Top teams de Pikalytics (Bo3 + torneos) ---
    $pikaTeams = @()
    foreach ($tf in @("${fmt}bo3", 'championstournaments')) {
        try { $tt = Get-Text "$PikaBase/topteams/$tf" } catch { continue }
        $links = @{}
        foreach ($m in [regex]::Matches($tt, '- \*\*Team (\d+)\*\*: \[(.+?)\]\((.+?)\)')) { $links[[int]$m.Groups[1].Value] = $m.Groups[3].Value }
        if ($tt -notmatch '(?s)## Top Teams Table(.*?)\r?\n## ') { continue }
        foreach ($line in ($Matches[1] -split '\r?\n')) {
            if ($line -notmatch '^\| \d+ \|') { continue }
            $cells = $line.Trim().Trim('|') -split ' \| ' | ForEach-Object { $_.Trim() }
            $ri = -1
            for ($i = 1; $i -lt $cells.Count - 2; $i++) { if ($cells[$i] -match '^\d+-\d+(-\d+)?$') { $ri = $i; break } }
            if ($ri -lt 0) { continue }
            $rank = [int]$cells[0]
            $arch = $cells[$cells.Count - 2]
            $pikaTeams += [pscustomobject]@{
                rank = $rank; author = ($cells[1..($ri - 1)] -join ' | '); record = $cells[$ri]
                event = ($cells[($ri + 1)..($cells.Count - 3)] -join ' | ')
                archetypes = $(if ($arch -eq 'None') { @() } else { @($arch -split ', ') })
                mons = @($cells[-1] -split ', ')
                url = $links[$rank]; list = $tf
            }
        }
    }
    Write-Log "  Pikalytics: $($pikaTeams.Count) top teams."

    # --- Limitless: equipos completos de torneos recientes ---
    $teams = @()
    $standingsCache = @{}
    function New-LimitlessTeam($t, $s) {
        $members = @($s.decklist | ForEach-Object {
            [pscustomobject]@{ name = $_.name; item = $_.item; ability = $_.ability; moves = @($_.attacks); nature = $_.nature; tera = $_.tera; evs = $null }
        })
        $r = $s.record
        $record = "$($r.wins)-$($r.losses)" + $(if ([int]$r.ties -gt 0) { "-$($r.ties)" } else { '' })
        [pscustomobject]@{
            source = 'Limitless'; author = $s.name; record = $record; placing = [int]$s.placing
            event = $t.name; date = ([datetime]$t.date).ToString('yyyy-MM-dd'); players = [int]$t.players
            archetypes = @(); pikaRank = $null
            members = $members; export = (New-Export $members 50)
            url = "https://play.limitlesstcg.com/tournament/$($t.id)/player/$($s.player)/teamlist"
        }
    }
    $since = (Get-Date).ToUniversalTime().AddDays(-$LimitlessDays)
    $regRx = '(?i)(\bM-?\s?' + $reg.Substring(1) + '\b|reg(ulation)?\.?\s*' + $reg.Substring(1) + '\b)'
    $all = Get-Api "$LimitlessApi/tournaments?game=VGC&limit=200"   # en PS 5.1 hay que guardar antes de filtrar
    $tours = @($all | Where-Object {
        ([datetime]$_.date).ToUniversalTime() -ge $since -and [int]$_.players -ge $LimitlessMinPlayers -and
        (($_.name -match $regRx) -or ($_.format -eq $regLabel))
    } | Sort-Object { [int]$_.players } -Descending | Select-Object -First $LimitlessMaxTournaments)
    Write-Log "  Limitless: $($tours.Count) torneos $regLabel en los ultimos $LimitlessDays dias."
    foreach ($t in $tours) {
        try { $st = Get-Api "$LimitlessApi/tournaments/$($t.id)/standings"; $standingsCache[$t.id] = $st } catch { continue }
        $cut = if ([int]$t.players -ge 64) { 16 } else { 8 }
        foreach ($s in ($st | Where-Object { $_.placing -and [int]$_.placing -le $cut -and @($_.decklist).Count -ge 6 })) {
            $teams += New-LimitlessTeam $t $s
        }
    }
    Write-Log "  Limitless: $($teams.Count) equipos con sets."

    # Unir: si un top team de Pikalytics ya esta en Limitless, se le anaden arquetipos y ranking.
    # Si no, se busca su torneo en Limitless (por link o por nombre) para traer los sets completos.
    foreach ($pt in $pikaTeams) {
        $match = $teams | Where-Object { $_.event -eq $pt.event -and $_.author -eq $pt.author } | Select-Object -First 1
        if (-not $match -and $pt.url) { $match = $teams | Where-Object { $_.url -eq $pt.url } | Select-Object -First 1 }
        if (-not $match) {
            $tid = $null; $pl = $null
            if ($pt.url -match '/tournament/([0-9a-f]+)/player/([^/]+)/') { $tid = $Matches[1]; $pl = $Matches[2] }
            else { $tid = ($all | Where-Object { $_.name -eq $pt.event } | Select-Object -First 1).id }
            if ($tid) {
                try {
                    if (-not $standingsCache.ContainsKey($tid)) { $standingsCache[$tid] = Get-Api "$LimitlessApi/tournaments/$tid/standings" }
                    $tinfo = $all | Where-Object { $_.id -eq $tid } | Select-Object -First 1
                    if (-not $tinfo) { $tinfo = Get-Api "$LimitlessApi/tournaments/$tid/details" }
                    $s = $standingsCache[$tid] | Where-Object { ($pl -and $_.player -eq $pl) -or $_.name -eq $pt.author -or $_.player -eq $pt.author } | Select-Object -First 1
                    if ($s -and @($s.decklist).Count -ge 6) { $match = New-LimitlessTeam $tinfo $s; $teams += $match }
                } catch { }
            }
        }
        if ($match) {
            $match.archetypes = $pt.archetypes
            if (-not $match.pikaRank -or $pt.rank -lt $match.pikaRank) { $match.pikaRank = $pt.rank }
            continue
        }
        if ($teams | Where-Object { $_.source -eq 'Pikalytics' -and $_.event -eq $pt.event -and $_.author -eq $pt.author }) { continue }
        $teams += [pscustomobject]@{
            source = 'Pikalytics'; author = $pt.author; record = $pt.record; placing = $null
            event = $pt.event; date = $null; players = $null
            archetypes = $pt.archetypes; pikaRank = $pt.rank
            members = @($pt.mons | ForEach-Object { [pscustomobject]@{ name = $_ } }); export = ($pt.mons -join "`n")
            url = $(if ($pt.url) { $pt.url } else { 'https://www.pikalytics.com/topteams' })
        }
    }

    Save-Js 'live.js' 'LIVE' ([pscustomobject]@{
        format = $fmt; regulation = $regLabel; pikalyticsUpdated = $updated
        generated = (Get-Date).ToString('yyyy-MM-dd HH:mm')
        usage = $usage; cores = $cores; teams = $teams
    })
    Write-Log "live.js escrito: $($teams.Count) equipos en total."
}

# =====================================================================
# 2) SMOGON (mensual)
# =====================================================================
function Update-Smogon {
    Add-Type -AssemblyName System.Web.Extensions
    $Json = New-Object System.Web.Script.Serialization.JavaScriptSerializer
    $Json.MaxJsonLength = [int]::MaxValue

    $months = [regex]::Matches((Get-Text "$SmogonBase/"), 'href="(\d{4}-\d{2})/"') | ForEach-Object { $_.Groups[1].Value } | Sort-Object
    $Month = $months[-1]
    $file = Join-Path $DataDir 'smogon.js'
    if ((Test-Path $file) -and ([IO.File]::ReadAllText($file) -match ('"month":"' + [regex]::Escape($Month) + '"'))) {
        Write-Log "Smogon: ya al dia ($Month)."
        return
    }
    Write-Log "Smogon: nuevo mes $Month."

    $Names = @{ moves = @{}; items = @{}; abilities = @{} }
    foreach ($k in 'moves', 'items', 'abilities') {
        try {
            $txt = Get-Text "https://play.pokemonshowdown.com/data/$k.js"
            foreach ($m in [regex]::Matches($txt, '"?([a-z0-9]+)"?:\{(?:[^{}]|\{[^{}]*\})*?"?name"?:"([^"]+)"')) { $Names[$k][$m.Groups[1].Value] = $m.Groups[2].Value }
        } catch { Write-Log "  Aviso: sin nombres de $k" }
    }
    function Format-Name($kind, $id) {
        if ($Names.ContainsKey($kind) -and $Names[$kind].ContainsKey($id)) { return $Names[$kind][$id] }
        if ([string]::IsNullOrEmpty($id)) { return $id }
        $id.Substring(0, 1).ToUpper() + $id.Substring(1)
    }
    function Get-Sum($dict) { ($dict.Values | ForEach-Object { [double]$_ } | Measure-Object -Sum).Sum }
    function Get-Top($dict, $n, $total) {
        $dict.GetEnumerator() | Where-Object { $_.Key -ne '' -and $_.Key -ne 'nothing' } |
            Sort-Object { [double]$_.Value } -Descending | Select-Object -First $n |
            ForEach-Object { [pscustomobject]@{ id = $_.Key; pct = [math]::Round(100 * [double]$_.Value / $total, 1) } }
    }
    function Convert-Spread($spread) {
        $parts = $spread -split ':'; $vals = $parts[1] -split '/'
        $labels = 'HP', 'Atk', 'Def', 'SpA', 'SpD', 'Spe'
        $evs = for ($i = 0; $i -lt 6; $i++) { if ([int]$vals[$i] -gt 0) { "$($vals[$i]) $($labels[$i])" } }
        [pscustomobject]@{ nature = $parts[0]; evs = ($evs -join ' / ') }
    }

    $available = [regex]::Matches((Get-Text "$SmogonBase/$Month/chaos/"), 'href="([^"]+\.json)"') | ForEach-Object { $_.Groups[1].Value }
    $Out = @()
    foreach ($f in $SmogonFormats) {
        $id = $f.id
        if ($id -match '\*') {
            $rx = '^' + [regex]::Escape($id).Replace('\*', '(m[a-z])') + '-\d+\.json$'
            $id = $available | Where-Object { $_ -match $rx } | ForEach-Object { $_ -replace '-\d+\.json$', '' } | Sort-Object -Unique | Select-Object -Last 1
            if (-not $id) { Write-Log "  $($f.id): sin datos."; continue }
        }
        $cut = $f.cutoffs | Where-Object { $available -contains "$id-$_.json" } | Select-Object -First 1
        if (-not $cut) { Write-Log "  ${id}: sin datos."; continue }
        Write-Log "  Bajando $id-$cut..."
        $j = $Json.DeserializeObject((Get-Text "$SmogonBase/$Month/chaos/$id-$cut.json"))
        $data = $j['data']
        $ranked = $data.GetEnumerator() | Sort-Object { [double]$_.Value['usage'] } -Descending
        $byName = @{}; foreach ($e in $ranked) { $byName[$e.Key] = $e.Value }
        $level = if ($f.level) { $f.level } else { 50 }
        $regName = if ($id -match 'reg(m[a-z])') { ' - Reg M-' + $Matches[1].Substring(1).ToUpper() } else { '' }

        function Get-Set($mon) {
            $d = $byName[$mon]; $total = Get-Sum $d['Abilities']
            $spread = Get-Top $d['Spreads'] 1 (Get-Sum $d['Spreads'])
            $tera = $null
            if ($d.ContainsKey('Tera Types') -and $d['Tera Types'].Count -gt 0) {
                $t = Get-Top $d['Tera Types'] 1 (Get-Sum $d['Tera Types'])
                if ($t) { $tera = [pscustomobject]@{ name = (Format-Name 'none' $t.id); pct = $t.pct } }
            }
            [pscustomobject]@{
                moves = @(Get-Top $d['Moves'] 6 $total | ForEach-Object { [pscustomobject]@{ name = (Format-Name 'moves' $_.id); pct = $_.pct } })
                items = @(Get-Top $d['Items'] 4 (Get-Sum $d['Items']) | ForEach-Object { [pscustomobject]@{ id = $_.id; name = (Format-Name 'items' $_.id); pct = $_.pct } })
                abilities = @(Get-Top $d['Abilities'] 2 $total | ForEach-Object { [pscustomobject]@{ name = (Format-Name 'abilities' $_.id); pct = $_.pct } })
                spread = $(if ($spread) { Convert-Spread $spread.id } else { $null })
                tera = $tera
                teammates = @(Get-Top $d['Teammates'] 5 $total | ForEach-Object { $_.id })
            }
        }

        $usage = @(); $rank = 0
        foreach ($e in ($ranked | Select-Object -First $TopN)) {
            $rank++; $s = Get-Set $e.Key
            $usage += [pscustomobject]@{ rank = $rank; name = $e.Key; usage = [math]::Round(100 * [double]$e.Value['usage'], 2)
                moves = $s.moves; items = $s.items; abilities = $s.abilities; spread = $s.spread; tera = $s.tera; teammates = $s.teammates }
        }

        # Equipos generados: greedy por co-ocurrencia
        $pool = @($ranked | Select-Object -First $PoolN | ForEach-Object { $_.Key })
        $teams = @(); $used = @{}
        foreach ($start in $pool) {
            if ($teams.Count -ge $TeamsPerFormat) { break }
            if ($used.ContainsKey($start)) { continue }
            $team = @($start)
            while ($team.Count -lt 6) {
                $best = $null; $bestScore = -1e18
                foreach ($c in $pool) {
                    if ($team -contains $c) { continue }
                    $score = 0.0
                    foreach ($m in $team) { $tm = $byName[$m]['Teammates']; if ($tm.ContainsKey($c)) { $score += [double]$tm[$c] / (Get-Sum $byName[$m]['Abilities']) } }
                    if ($score -gt $bestScore) { $bestScore = $score; $best = $c }
                }
                $team += $best
            }
            foreach ($m in $team) { $used[$m] = $true }
            $taken = @{}; $members = @()
            foreach ($m in $team) {
                $s = Get-Set $m
                $item = $s.items | Where-Object { -not $f.strictItems -or -not $taken.ContainsKey($_.id) } | Select-Object -First 1
                if ($item) { $taken[$item.id] = $true }
                $members += [pscustomobject]@{ name = $m; item = $(if ($item) { $item.name } else { '' })
                    ability = $(if ($s.abilities.Count) { $s.abilities[0].name } else { '' })
                    moves = @($s.moves | Select-Object -First 4 | ForEach-Object { $_.name })
                    nature = $(if ($s.spread) { $s.spread.nature } else { $null }); evs = $(if ($s.spread) { $s.spread.evs } else { $null })
                    tera = $(if ($s.tera) { $s.tera.name } else { $null }) }
            }
            $teams += [pscustomobject]@{ source = 'Smogon'; author = "Nucleo $($team[0])"; record = $null; placing = $null; event = "Generado con stats de Smogon"; date = $null; players = $null
                archetypes = @(); pikaRank = $null; members = $members; export = (New-Export $members $level); url = "$SmogonBase/$Month/" }
        }

        $Out += [pscustomobject]@{ id = $id; name = "$($f.name)$regName"; game = $f.game; rating = $cut
            battles = [int]$j['info']['number of battles']; usage = $usage; teams = $teams }
        Remove-Variable j, data -ErrorAction SilentlyContinue
    }
    if ($Out.Count) {
        Save-Js 'smogon.js' 'SMOGON' ([pscustomobject]@{ month = $Month; source = "$SmogonBase/$Month/"; generated = (Get-Date).ToString('yyyy-MM-dd HH:mm'); formats = $Out })
        Write-Log "smogon.js escrito ($($Out.Count) formatos)."
    }
}

# =====================================================================
$failed = 0
try { Update-Live } catch { $failed++; Write-Log "ERROR en datos en vivo: $_" }
try { Update-Smogon } catch { $failed++; Write-Log "ERROR en Smogon: $_" }

# Archivo viejo de la primera version
$old = Join-Path $DataDir 'meta.js'
if (Test-Path $old) { Remove-Item $old }

if ((Test-Path $Git) -and (Test-Path (Join-Path $Root '.git'))) {
    Push-Location $Root
    try {
        & $Git add -A data
        & $Git diff --cached --quiet
        if ($LASTEXITCODE -ne 0) {
            & $Git commit -q -m "Meta actualizado $(Get-Date -Format yyyy-MM-dd)"
            Write-Log 'Commit hecho.'
            if (& $Git remote) { & $Git push -q; if ($LASTEXITCODE -eq 0) { Write-Log 'Push hecho.' } else { Write-Log 'ERROR: fallo el push.' } }
        } else { Write-Log 'Sin cambios.' }
    } finally { Pop-Location }
}
exit $failed
