<#
 Preuve-Reseau.ps1 v1.4 : mesure le reseau avec des pings, pour comparer avant et apres.
 Lecture seule. Ajoute ses mesures dans Preuve-Reseau.csv (dans le dossier du script).

 Usage :
   powershell -ExecutionPolicy Bypass -File .\Preuve-Reseau.ps1 -Etiquette avant
   (faire les changements)
   powershell -ExecutionPolicy Bypass -File .\Preuve-Reseau.ps1 -Etiquette apres
 Options : -Nombre 50 (pings par cible)   -Dossier C:\chemin
 Chaque etiquette ne sert qu'une fois (avant, apres, apres2...).
 Se placer au meme endroit et sur le meme lien (Wi-Fi ou cable) pour toutes les mesures.
#>
param(
    [string]$Etiquette = 'test',
    [ValidateRange(2, 500)][int]$Nombre = 50,
    [string]$Dossier = $PSScriptRoot
)
$ErrorActionPreference = 'Stop'
$Version = '1.4'
if (-not $Dossier) { $Dossier = [Environment]::GetFolderPath('Desktop') }

function Est-Prive([string]$ip) {
    return ($ip -match '^10\.' -or $ip -match '^192\.168\.' -or $ip -match '^172\.(1[6-9]|2[0-9]|3[01])\.')
}
function Est-Cgnat([string]$ip) {
    return ($ip -match '^100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.')
}
function Mediane($valeurs) {
    $s = @($valeurs | Sort-Object)
    $n = $s.Count
    if ($n -eq 0) { return $null }
    if ($n % 2 -eq 1) { return [math]::Round([double]$s[[int](($n - 1) / 2)], 1) }
    return [math]::Round(([double]$s[[int]($n / 2) - 1] + [double]$s[[int]($n / 2)]) / 2, 1)
}
function Temps-Dns([string]$nom, [string]$serveur, [bool]$absentAccepte) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $ok = $true
    $code = 0
    try { Resolve-DnsName -Name $nom -Type A -Server $serveur -DnsOnly -ErrorAction Stop | Out-Null }
    catch {
        $ok = $false
        $e = $_.Exception
        while ($e -and -not ($e -is [ComponentModel.Win32Exception])) { $e = $e.InnerException }
        if ($e) { $code = $e.NativeErrorCode }
    }
    $sw.Stop()
    $ms = $sw.Elapsed.TotalMilliseconds
    # 9003 = le serveur a repondu "nom inexistant" : c'est la reponse attendue pour un nom invente.
    # Tout autre code (echec du serveur, refus, delai depasse) reste un echec.
    if (-not $ok -and $absentAccepte -and $code -eq 9003) { $ok = $true }
    return [pscustomobject]@{ Ms = $ms; Ok = $ok }
}

# Fichier de resultats : mise de cote d'un ancien format, refus d'une etiquette deja prise
if (-not (Test-Path $Dossier)) { New-Item -ItemType Directory -Path $Dossier | Out-Null }
$csv = Join-Path $Dossier 'Preuve-Reseau.csv'
if (Test-Path $csv) {
    $ancien = @(Import-Csv $csv)
    if ($ancien.Count -gt 0 -and -not ($ancien[0].PSObject.Properties.Name -contains 'Version')) {
        $cote = Join-Path $Dossier ('Preuve-Reseau_v1.0_' + (Get-Date -Format 'yyyy-MM-dd_HHmmss') + '.csv')
        Move-Item $csv $cote
        Write-Host "Ancien fichier (format v1.0) mis de cote : $cote" -ForegroundColor Yellow
    } elseif (@($ancien | Where-Object { $_.Etiquette -eq $Etiquette }).Count -gt 0) {
        Write-Host "L'etiquette '$Etiquette' existe deja dans $csv." -ForegroundColor Red
        Write-Host "En choisir une autre (ex. ${Etiquette}2), ou renommer ce fichier pour repartir a neuf." -ForegroundColor Red
        exit 1
    }
}

# La connexion mesuree est celle que Windows utilise vraiment pour sortir sur Internet
$candidats = @(Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway })
$conf = $null
try {
    $route = Find-NetRoute -RemoteIPAddress '1.1.1.1' | Where-Object { $_.InterfaceIndex } | Select-Object -First 1
    if ($route) { $conf = $candidats | Where-Object { $_.InterfaceIndex -eq $route.InterfaceIndex } | Select-Object -First 1 }
} catch { }
if (-not $conf) { $conf = $candidats | Select-Object -First 1 }
if ($conf -and $candidats.Count -gt 1) {
    Write-Host ("Plusieurs connexions actives ({0}) : la mesure passe par {1}." -f (($candidats | ForEach-Object { $_.InterfaceAlias }) -join ', '), $conf.InterfaceAlias) -ForegroundColor Yellow
}
if (-not $conf) { Write-Host 'Aucune connexion avec passerelle.' -ForegroundColor Red; exit 1 }
$gw = "$($conf.IPv4DefaultGateway[0].NextHop)"
$dns = @($conf.DNSServer | Where-Object { $_.AddressFamily -eq 2 } | ForEach-Object { $_.ServerAddresses })[0]
$lien = $conf.InterfaceAlias
if (-not $dns) { Write-Host 'Aucun serveur DNS IPv4 sur cette connexion : mesure impossible.' -ForegroundColor Red; exit 1 }
$quand = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
Write-Host "Preuve-Reseau v$Version, mesure '$Etiquette' sur $lien, passerelle $gw, DNS $dns, $Nombre pings par cible" -ForegroundColor Cyan

function Ligne($cible, $adresse, $perte, $min, $med, $moy, $max, $gigue) {
    return [pscustomobject]@{ Quand = $quand; Etiquette = $Etiquette; Version = $Version; Lien = $lien; Cible = $cible; Adresse = $adresse; Perte_pct = $perte; Min_ms = $min; Med_ms = $med; Moy_ms = $moy; Max_ms = $max; Gigue_ms = $gigue }
}

$cibles = [ordered]@{ 'Routeur' = $gw; 'Cloudflare' = '1.1.1.1'; 'CIRA' = '149.112.121.20'; 'Google' = '8.8.8.8' }
$resultats = @()
$ping = New-Object System.Net.NetworkInformation.Ping
foreach ($nom in $cibles.Keys) {
    $ip = $cibles[$nom]
    $temps = @()
    for ($i = 0; $i -lt $Nombre; $i++) {
        try { $r = $ping.Send($ip, 1000); if ($r.Status -eq 'Success') { $temps += [double]$r.RoundtripTime } } catch { }
        Start-Sleep -Milliseconds 100
    }
    $perte = [math]::Round(100 * ($Nombre - $temps.Count) / $Nombre, 1)
    $moy = $null; $min = $null; $max = $null; $gigue = $null; $med = $null
    if ($temps.Count -gt 0) {
        $m = $temps | Measure-Object -Average -Minimum -Maximum
        $moy = [math]::Round($m.Average, 1); $min = $m.Minimum; $max = $m.Maximum
        $med = Mediane $temps
        $ecarts = @()
        for ($i = 1; $i -lt $temps.Count; $i++) { $ecarts += [math]::Abs($temps[$i] - $temps[$i - 1]) }
        if ($ecarts.Count -gt 0) { $gigue = [math]::Round(($ecarts | Measure-Object -Average).Average, 1) } else { $gigue = $null }
    }
    $resultats += Ligne $nom $ip $perte $min $med $moy $max $gigue
}

# DNS, demande directe au serveur (sans le cache de Windows), en deux mesures separees :
#  - sans cache : des noms inventes, que le serveur ne peut pas avoir en memoire
#  - en cache   : des noms connus, redemandes juste apres un premier passage
$domaines = 'cira.ca', 'microsoft.com', 'wikipedia.org', 'radio-canada.ca', 'github.com'
$froid = @(); $echecsFroid = 0
foreach ($d in $domaines) {
    $invente = ('preuve-' + [guid]::NewGuid().ToString('N').Substring(0, 12) + '.' + $d)
    $r = Temps-Dns $invente $dns $true
    if ($r.Ok) { $froid += $r.Ms } else { $echecsFroid++ }
}
foreach ($d in $domaines) { [void](Temps-Dns $d $dns $false) }
$chaud = @(); $echecsChaud = 0
foreach ($d in $domaines) {
    $r = Temps-Dns $d $dns $false
    if ($r.Ok) { $chaud += $r.Ms } else { $echecsChaud++ }
}
$max1 = $null; if ($froid.Count -gt 0) { $max1 = [math]::Round(($froid | Measure-Object -Maximum).Maximum, 1) }
$max2 = $null; if ($chaud.Count -gt 0) { $max2 = [math]::Round(($chaud | Measure-Object -Maximum).Maximum, 1) }
$resultats += Ligne 'DNS sans cache' $dns ([math]::Round(100 * $echecsFroid / 5, 1)) $null (Mediane $froid) $null $max1 $null
$resultats += Ligne 'DNS en cache' $dns ([math]::Round(100 * $echecsChaud / 5, 1)) $null (Mediane $chaud) $null $max2 $null

# Adresses privees en serie au debut du chemin : un indice de double NAT, pas une preuve
$prives = 0; $cgnat = $false
$sauts = @()
foreach ($ligne in (& tracert.exe -d -h 4 -w 800 1.1.1.1 2>$null)) {
    if ($ligne -match '^\s*\d+\s') {
        $m = [regex]::Match($ligne, '(\d{1,3}\.){3}\d{1,3}\s*$')
        if ($m.Success) {
            $a = $m.Value.Trim(); $sauts += $a
            if (Est-Prive $a) { $prives++ }
            if (Est-Cgnat $a) { $cgnat = $true }
        } else { $sauts += '*' }
    }
}

$resultats | Format-Table Cible, Adresse, Perte_pct, Min_ms, Med_ms, Moy_ms, Max_ms, Gigue_ms -AutoSize
$nat = 'rien n''indique un double NAT, sans le prouver'
if ($prives -eq 0) { $nat = 'aucune vue, rien a conclure' }
if ($prives -ge 2) { $nat = 'indice de double NAT, a confirmer dans les routeurs' }
if ($cgnat) { $nat += ' ; adresse partagee du fournisseur (CGNAT) sur le chemin' }
Write-Host ("Adresses privees en serie : {0} ({1}). Sauts : {2}" -f $prives, $nat, ($sauts -join ' > '))

$resultats | Export-Csv -Path $csv -Append -NoTypeInformation -Encoding UTF8
Write-Host "Ajoute a : $csv" -ForegroundColor Cyan

$tout = @(Import-Csv $csv)
if (@($tout | Select-Object -ExpandProperty Etiquette -Unique).Count -gt 1) {
    Write-Host ''
    Write-Host '=== Comparaison de toutes les mesures ===' -ForegroundColor Cyan
    $tout | Sort-Object Cible, Quand | Format-Table Cible, Etiquette, Quand, Lien, Perte_pct, Med_ms, Max_ms, Gigue_ms -AutoSize
}
