<#
 Preuve-Reseau.ps1 : mesure le reseau avec des pings, pour comparer avant et apres.
 Lecture seule. Ajoute une ligne par cible dans Preuve-Reseau.csv (sur le Bureau).

 Usage :
   powershell -ExecutionPolicy Bypass -File .\Preuve-Reseau.ps1 -Etiquette avant
   (faire les changements)
   powershell -ExecutionPolicy Bypass -File .\Preuve-Reseau.ps1 -Etiquette apres
 Options : -Nombre 50 (pings par cible)   -Dossier C:\chemin
 Se placer au meme endroit et sur le meme lien (Wi-Fi ou cable) pour les deux mesures.
#>
param(
    [string]$Etiquette = 'test',
    [int]$Nombre = 50,
    [string]$Dossier = [Environment]::GetFolderPath('Desktop')
)
$ErrorActionPreference = 'Stop'

function Est-Prive([string]$ip) {
    return ($ip -match '^10\.' -or $ip -match '^192\.168\.' -or $ip -match '^172\.(1[6-9]|2[0-9]|3[01])\.' -or $ip -match '^100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.')
}

$conf = Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway } | Select-Object -First 1
if (-not $conf) { Write-Host 'Aucune connexion avec passerelle.' -ForegroundColor Red; exit 1 }
$gw = "$($conf.IPv4DefaultGateway[0].NextHop)"
$dns = @($conf.DNSServer | Where-Object { $_.AddressFamily -eq 2 } | ForEach-Object { $_.ServerAddresses })[0]
$lien = $conf.InterfaceAlias
$quand = Get-Date -Format 'yyyy-MM-dd HH:mm'
Write-Host "Mesure '$Etiquette' sur $lien, passerelle $gw, DNS $dns, $Nombre pings par cible" -ForegroundColor Cyan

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
    $moy = $null; $min = $null; $max = $null; $gigue = $null
    if ($temps.Count -gt 0) {
        $m = $temps | Measure-Object -Average -Minimum -Maximum
        $moy = [math]::Round($m.Average, 1); $min = $m.Minimum; $max = $m.Maximum
        $ecarts = @()
        for ($i = 1; $i -lt $temps.Count; $i++) { $ecarts += [math]::Abs($temps[$i] - $temps[$i - 1]) }
        if ($ecarts.Count -gt 0) { $gigue = [math]::Round(($ecarts | Measure-Object -Average).Average, 1) } else { $gigue = 0 }
    }
    $resultats += [pscustomobject]@{ Quand = $quand; Etiquette = $Etiquette; Lien = $lien; Cible = $nom; Adresse = $ip; Perte_pct = $perte; Min_ms = $min; Moy_ms = $moy; Max_ms = $max; Gigue_ms = $gigue }
}

# Temps de reponse du DNS, demande directe au serveur (sans le cache de Windows)
$tdns = @()
foreach ($n in 'cira.ca', 'microsoft.com', 'wikipedia.org', 'radio-canada.ca', 'github.com') {
    try { $tdns += (Measure-Command { Resolve-DnsName -Name $n -Type A -Server $dns -DnsOnly | Out-Null }).TotalMilliseconds } catch { }
}
$dnsMoy = $null
if ($tdns.Count -gt 0) { $dnsMoy = [math]::Round(($tdns | Measure-Object -Average).Average, 1) }
$resultats += [pscustomobject]@{ Quand = $quand; Etiquette = $Etiquette; Lien = $lien; Cible = 'DNS (resolution)'; Adresse = $dns; Perte_pct = [math]::Round(100 * (5 - $tdns.Count) / 5, 1); Min_ms = $null; Moy_ms = $dnsMoy; Max_ms = $null; Gigue_ms = $null }

# Nombre de routeurs prives en serie (2 ou plus = double NAT)
$prives = 0
$sauts = @()
foreach ($ligne in (& tracert.exe -d -h 4 -w 800 1.1.1.1 2>$null)) {
    if ($ligne -match '^\s*\d+\s') {
        $m = [regex]::Match($ligne, '(\d{1,3}\.){3}\d{1,3}\s*$')
        if ($m.Success) { $sauts += $m.Value.Trim(); if (Est-Prive $m.Value.Trim()) { $prives++ } } else { $sauts += '*' }
    }
}

$resultats | Format-Table Cible, Adresse, Perte_pct, Min_ms, Moy_ms, Max_ms, Gigue_ms -AutoSize
$nat = 'OK, un seul routeur'
if ($prives -ge 2) { $nat = 'DOUBLE NAT' }
Write-Host ("Routeurs prives en serie : {0} ({1}). Sauts : {2}" -f $prives, $nat, ($sauts -join ' > '))

if (-not (Test-Path $Dossier)) { New-Item -ItemType Directory -Path $Dossier | Out-Null }
$csv = Join-Path $Dossier 'Preuve-Reseau.csv'
$resultats | Export-Csv -Path $csv -Append -NoTypeInformation -Encoding UTF8
Write-Host "Ajoute a : $csv" -ForegroundColor Cyan

$tout = @(Import-Csv $csv)
if (@($tout | Select-Object -ExpandProperty Etiquette -Unique).Count -gt 1) {
    Write-Host ''
    Write-Host '=== Comparaison de toutes les mesures ===' -ForegroundColor Cyan
    $tout | Sort-Object Cible, Quand | Format-Table Cible, Etiquette, Lien, Perte_pct, Moy_ms, Max_ms, Gigue_ms -AutoSize
}
