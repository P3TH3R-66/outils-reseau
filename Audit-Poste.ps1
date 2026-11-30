<#
 Audit-Poste.ps1 v1.4 : etat de securite d'un poste Windows 10/11, en lecture seule.
 Le script ne change aucun reglage. Il ecrit seulement un rapport texte.

 Usage (PowerShell ouvert en administrateur, pour tout voir) :
   powershell -ExecutionPolicy Bypass -File .\Audit-Poste.ps1
 Options :
   -Dossier C:\chemin   ou ecrire le rapport (defaut : le dossier du script)
   -SansReseau          saute le test de double NAT (tracert, environ 15 secondes)

 Le fichier est en ASCII sans accents expres : PowerShell 5.1 lit mal l'UTF-8 sans BOM.
#>
param(
    [string]$Dossier = $PSScriptRoot,
    [switch]$SansReseau
)

$ErrorActionPreference = 'Stop'
if (-not $Dossier) { $Dossier = [Environment]::GetFolderPath('Desktop') }
$lignes = New-Object 'System.Collections.Generic.List[string]'
$compte = @{ 'OK' = 0; 'A CORRIGER' = 0; 'INFO' = 0; 'NON VERIFIE' = 0 }

function Note([string]$etat, [string]$sujet, [string]$detail) {
    $compte[$etat]++
    $l = ('[{0,-11}] {1} : {2}' -f $etat, $sujet, $detail)
    $lignes.Add($l)
    $couleur = 'Gray'
    if ($etat -eq 'OK') { $couleur = 'Green' }
    if ($etat -eq 'A CORRIGER') { $couleur = 'Yellow' }
    if ($etat -eq 'NON VERIFIE') { $couleur = 'DarkGray' }
    Write-Host $l -ForegroundColor $couleur
}

function Section([string]$titre) {
    $lignes.Add('')
    $lignes.Add("=== $titre ===")
    Write-Host ''
    Write-Host "=== $titre ===" -ForegroundColor Cyan
}

function Essai([string]$sujet, [scriptblock]$code) {
    try { & $code }
    catch { Note 'NON VERIFIE' $sujet $_.Exception.Message }
}

function Est-Prive([string]$ip) {
    if ($ip -match '^10\.') { return $true }
    if ($ip -match '^192\.168\.') { return $true }
    if ($ip -match '^172\.(1[6-9]|2[0-9]|3[01])\.') { return $true }
    # 100.64.0.0/10 (CGNAT du fournisseur) ne compte pas comme un routeur de la maison
    return $false
}

$estAdmin = $false
try {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $estAdmin = (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
} catch { }

# Le compte a juger est celui de la session ouverte a l'ecran, pas celui qui a lance le script :
# apres le passage en compte standard, une fenetre administrateur tourne sous un autre compte.
# S'il est impossible de savoir qui a la session ouverte, le script le dit au lieu de deviner.
$compteSession = $null; $sidSession = $null
try { $compteSession = (Get-CimInstance Win32_ComputerSystem).UserName } catch { }
if ($compteSession) {
    try { $sidSession = (New-Object Security.Principal.NTAccount($compteSession)).Translate([Security.Principal.SecurityIdentifier]).Value } catch { }
}
$nomSession = 'inconnu'; $affSession = 'inconnue'
if ($compteSession) { $nomSession = $compteSession.Split('\')[-1]; $affSession = $compteSession }
$lignes.Add("Audit-Poste v1.4, poste $env:COMPUTERNAME, session ouverte par $affSession, script lance par $env:USERNAME, le $(Get-Date -Format 'yyyy-MM-dd HH:mm')")
$lignes.Add("Lance en administrateur : $estAdmin")
if (-not $estAdmin) {
    Write-Host 'Pas lance en administrateur : certaines verifications seront incompletes.' -ForegroundColor Yellow
}

# ---------------------------------------------------------------- Systeme
Section 'Systeme et mises a jour'
Essai 'Windows' {
    $os = Get-CimInstance Win32_OperatingSystem
    Note 'INFO' 'Windows' ("{0}, version {1}" -f $os.Caption, $os.Version)
    if ($os.Caption -match 'Windows 10') {
        Note 'A CORRIGER' 'Windows 10' 'fin du soutien gratuit en octobre 2025 : verifier que le poste recoit encore des correctifs'
    }
}
Essai 'Derniere mise a jour' {
    $hf = Get-HotFix | Where-Object { $_.InstalledOn } | Sort-Object InstalledOn -Descending | Select-Object -First 1
    if (-not $hf) { Note 'NON VERIFIE' 'Derniere mise a jour' 'aucune date trouvee'; return }
    $jours = [int]((Get-Date) - $hf.InstalledOn).TotalDays
    if ($jours -le 45) { Note 'OK' 'Derniere mise a jour' ("{0}, il y a {1} jours" -f $hf.HotFixID, $jours) }
    else { Note 'A CORRIGER' 'Derniere mise a jour' ("{0}, il y a {1} jours : lancer Windows Update" -f $hf.HotFixID, $jours) }
}
Essai 'Espace disque' {
    Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' | ForEach-Object {
        if ($_.Size -gt 0) {
            $pct = [int](100 * $_.FreeSpace / $_.Size)
            $txt = ("{0} Go libres sur {1} Go ({2} %)" -f [int]($_.FreeSpace / 1GB), [int]($_.Size / 1GB), $pct)
            if ($pct -lt 15) { Note 'A CORRIGER' ("Disque " + $_.DeviceID) $txt } else { Note 'OK' ("Disque " + $_.DeviceID) $txt }
        }
    }
}

# ------------------------------------------------------------ Chiffrement
Section 'Chiffrement du disque'
Essai 'Chiffrement' {
    $fait = $false
    if ($estAdmin -and (Get-Command Get-BitLockerVolume -ErrorAction SilentlyContinue)) {
        try {
            $v = Get-BitLockerVolume -MountPoint $env:SystemDrive
            $fait = $true
            if ("$($v.ProtectionStatus)" -eq 'On' -and "$($v.VolumeStatus)" -eq 'FullyEncrypted') {
                Note 'OK' ("BitLocker " + $env:SystemDrive) ("protection active, {0} % chiffre" -f $v.EncryptionPercentage)
            } else {
                Note 'A CORRIGER' ("BitLocker " + $env:SystemDrive) ("protection {0}, etat {1} : disque lisible en cas de vol" -f $v.ProtectionStatus, $v.VolumeStatus)
            }
        } catch { $fait = $false }
    }
    if (-not $fait) {
        $shell = New-Object -ComObject Shell.Application
        $code = $shell.NameSpace($env:SystemDrive).Self.ExtendedProperty('System.Volume.BitLockerProtection')
        if ($code -eq 1) { Note 'INFO' ("Chiffrement " + $env:SystemDrive) 'semble actif, mais lu sans droits admin : relancer en administrateur pour un verdict' }
        elseif ($null -eq $code) { Note 'NON VERIFIE' ("Chiffrement " + $env:SystemDrive) 'etat illisible, relancer en administrateur' }
        else { Note 'NON VERIFIE' ("Chiffrement " + $env:SystemDrive) "code $code, etat incertain : relancer en administrateur" }
    }
}

# --------------------------------------------------------------- Antivirus
Section 'Antivirus et pare-feu'
Essai 'Antivirus installes' {
    $av = Get-CimInstance -Namespace 'root/SecurityCenter2' -ClassName AntiVirusProduct
    $noms = ($av | ForEach-Object { $_.displayName } | Sort-Object -Unique) -join ', '
    if ($noms) { Note 'INFO' 'Antivirus installes' $noms } else { Note 'A CORRIGER' 'Antivirus installes' 'aucun declare a Windows' }
}
Essai 'Defender' {
    $mp = Get-MpComputerStatus
    if ($mp.RealTimeProtectionEnabled) { Note 'OK' 'Defender temps reel' 'actif' }
    else { Note 'A CORRIGER' 'Defender temps reel' 'coupe (normal seulement si un autre antivirus est actif)' }
    if ($mp.AntivirusSignatureAge -le 3) { Note 'OK' 'Signatures Defender' ("agees de {0} jour(s)" -f $mp.AntivirusSignatureAge) }
    else { Note 'A CORRIGER' 'Signatures Defender' ("agees de {0} jours" -f $mp.AntivirusSignatureAge) }
}
Essai 'Anti-rancongiciel' {
    $pref = Get-MpPreference
    if ($pref.EnableControlledFolderAccess -eq 1) { Note 'OK' 'Acces controle aux dossiers' 'actif' }
    else { Note 'INFO' 'Acces controle aux dossiers' 'inactif : recommande sur le dossier de la compagnie' }
}
Essai 'Pare-feu' {
    Get-NetFirewallProfile -PolicyStore ActiveStore | ForEach-Object {
        if ("$($_.Enabled)" -eq 'True') { Note 'OK' ("Pare-feu " + $_.Name) 'actif' }
        else { Note 'A CORRIGER' ("Pare-feu " + $_.Name) 'coupe' }
    }
}

# ----------------------------------------------------------------- Comptes
Essai 'Pare-feu entrant' {
    $profils = @(Get-NetFirewallProfile -PolicyStore ActiveStore)
    $ouverts = @($profils | Where-Object { "$($_.DefaultInboundAction)" -eq 'Allow' } | ForEach-Object { $_.Name })
    $bloques = @($profils | Where-Object { "$($_.DefaultInboundAction)" -eq 'Block' })
    if ($ouverts.Count -gt 0) { Note 'A CORRIGER' 'Pare-feu, entrant par defaut' ('tout est autorise en entree sur : ' + ($ouverts -join ', ')) }
    elseif ($profils.Count -eq 3 -and $bloques.Count -eq 3) { Note 'OK' 'Pare-feu, entrant par defaut' 'bloque sur les trois profils (politique effective)' }
    else { Note 'NON VERIFIE' 'Pare-feu, entrant par defaut' ("{0} profil(s) lu(s), {1} en blocage explicite : etat incertain" -f $profils.Count, $bloques.Count) }
    $regles = @(Get-NetFirewallRule -PolicyStore ActiveStore -Direction Inbound -Enabled True -Action Allow)
    Note 'INFO' 'Pare-feu, exceptions entrantes' ("{0} regles actives : a parcourir dans Autoriser une application via le pare-feu (un compte, pas un jugement)" -f $regles.Count)
}

Section 'Comptes'
Essai 'Administrateurs locaux' {
    $membres = @(); $sids = @(); $groupes = @(); $listeFiable = $false
    try {
        $m = @(Get-LocalGroupMember -SID 'S-1-5-32-544')
        $membres = @($m | ForEach-Object { $_.Name })
        $sids = @($m | ForEach-Object { "$($_.SID)" })
        $groupes = @($m | Where-Object { "$($_.ObjectClass)" -match 'Group' } | ForEach-Object { $_.Name })
        $listeFiable = $true
    } catch {
        $groupe = (New-Object Security.Principal.SecurityIdentifier('S-1-5-32-544')).Translate([Security.Principal.NTAccount]).Value.Split('\')[-1]
        $sortie = & net.exe localgroup $groupe
        $debut = ($sortie | Select-String '^-----').LineNumber
        if ($debut) { $membres = @($sortie[$debut..($sortie.Count - 3)] | Where-Object { $_.Trim() }) }
    }
    if ($membres.Count -eq 0) { Note 'NON VERIFIE' 'Administrateurs locaux' 'liste illisible'; return }
    Note 'INFO' 'Administrateurs locaux' ($membres -join ', ')
    $sujet = 'Compte de tous les jours'
    if (-not $sidSession) { Note 'NON VERIFIE' $sujet 'session ouverte non identifiee (session distante, ou personne a l''ecran) : relancer depuis la session du compte a verifier'; return }
    if (-not $listeFiable) { Note 'NON VERIFIE' $sujet "liste des administrateurs lue par un moyen de secours : verifier $nomSession a la main"; return }
    if ($sids -contains $sidSession) { Note 'A CORRIGER' $sujet "$nomSession (session ouverte) est administrateur : mieux vaut un compte standard et un compte admin a part" }
    elseif ($groupes.Count -gt 0) { Note 'NON VERIFIE' $sujet ("$nomSession n'est pas membre direct, mais des groupes sont administrateurs : " + ($groupes -join ', ')) }
    else { Note 'OK' $sujet "$nomSession (session ouverte) n'est pas administrateur" }
}
Essai 'Comptes actifs' {
    $actifs = @(Get-LocalUser | Where-Object { $_.Enabled } | ForEach-Object { $_.Name })
    Note 'INFO' 'Comptes locaux actifs' ($actifs -join ', ')
}

# ------------------------------------------------------------------ Reseau
Essai 'Controle de compte (UAC)' {
    $u = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
    if ($u.EnableLUA -ne 1) { Note 'A CORRIGER' 'Controle de compte (UAC)' 'desactive' }
    elseif ($u.ConsentPromptBehaviorAdmin -eq 0) { Note 'A CORRIGER' 'Controle de compte (UAC)' 'ne demande jamais de confirmation' }
    else { Note 'OK' 'Controle de compte (UAC)' 'actif' }
}
Essai 'Ouverture de session automatique' {
    $w = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'
    if ("$($w.AutoAdminLogon)" -eq '1') { Note 'A CORRIGER' 'Ouverture de session automatique' 'active : le poste s''ouvre sans mot de passe' }
    else { Note 'OK' 'Ouverture de session automatique' 'coupee' }
}
Essai 'Compte Invite' {
    $g = Get-LocalUser | Where-Object { "$($_.SID)" -like 'S-1-5-21-*-501' }
    if ($g -and $g.Enabled) { Note 'A CORRIGER' 'Compte Invite' 'actif' } else { Note 'OK' 'Compte Invite' 'coupe' }
}

Section 'Reseau et DNS'
$passerelles = @()
Essai 'Connexion' {
    $conf = @(Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway })
    if ($conf.Count -eq 0) { Note 'NON VERIFIE' 'Connexion' 'aucune interface avec passerelle'; return }
    $filtrants = @{
        '149.112.121.20' = 'CIRA Protege'; '149.112.122.20' = 'CIRA Protege'
        '149.112.121.30' = 'CIRA Famille'; '149.112.122.30' = 'CIRA Famille'
        '9.9.9.9' = 'Quad9'; '149.112.112.112' = 'Quad9'
        '1.1.1.2' = 'Cloudflare securite'; '1.0.0.2' = 'Cloudflare securite'
    }
    foreach ($c in $conf) {
        $gw = "$($c.IPv4DefaultGateway[0].NextHop)"
        $script:passerelles += $gw
        $ip = ($c.IPv4Address | ForEach-Object { $_.IPAddress }) -join ', '
        Note 'INFO' ("Interface " + $c.InterfaceAlias) "adresse $ip, passerelle $gw"
        $dns6 = @($c.DNSServer | Where-Object { $_.AddressFamily -eq 23 } | ForEach-Object { $_.ServerAddresses } | Where-Object { $_ -notmatch '^fec0:' })
        if ($dns6.Count -gt 0) { Note 'INFO' 'DNS IPv6' (($dns6 -join ', ') + ' : le DNS IPv6 se regle a part dans le routeur') }
        $dns = @($c.DNSServer | Where-Object { $_.AddressFamily -eq 2 } | ForEach-Object { $_.ServerAddresses })
        foreach ($d in $dns) {
            if ($filtrants.ContainsKey($d)) { Note 'OK' "DNS $d" ($filtrants[$d] + ', filtre les sites malveillants') }
            elseif ($d -eq $gw) { Note 'INFO' "DNS $d" 'le poste passe par le routeur : le vrai DNS se regle dans le routeur' }
            else { Note 'INFO' "DNS $d" 'DNS sans filtrage connu de ce script' }
        }
    }
}
Essai 'DNS chiffre' {
    $cle = 'HKLM:\SYSTEM\CurrentControlSet\Services\Dnscache\InterfaceSpecificParameters'
    $doh = $false
    if (Test-Path $cle) {
        $doh = [bool](Get-ChildItem $cle -Recurse -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'DohInterfaceSettings' } | Select-Object -First 1)
    }
    if ($doh) { Note 'OK' 'DNS chiffre (DoH) dans Windows' 'configure sur au moins une interface' }
    else { Note 'INFO' 'DNS chiffre (DoH) dans Windows' 'non configure : a activer sur un portable qui sort de la maison' }
}
Essai 'Profil reseau' {
    Get-NetConnectionProfile | ForEach-Object { Note 'INFO' ("Reseau " + $_.Name) ("profil {0}" -f $_.NetworkCategory) }
}
Essai 'Wi-Fi' {
    $w = & netsh.exe wlan show interfaces 2>$null
    $auth = $w | Select-String '^\s*Authenti\S*\s*:\s*(.+)$' | Select-Object -First 1
    if (-not $auth) { Note 'INFO' 'Wi-Fi' 'pas de connexion Wi-Fi active (poste branche par cable ?)'; return }
    $val = $auth.Matches[0].Groups[1].Value.Trim()
    if ($val -match 'WPA3|WPA2') { Note 'OK' 'Securite du Wi-Fi' $val }
    else { Note 'A CORRIGER' 'Securite du Wi-Fi' "$val : passer a WPA2 ou WPA3 dans le routeur" }
}
if ($SansReseau) {
    Note 'INFO' 'Double NAT' 'test saute (-SansReseau)'
} else {
    Essai 'Double NAT' {
        $t = & tracert.exe -d -h 4 -w 800 1.1.1.1 2>$null
        $sauts = @()
        foreach ($ligne in $t) {
            if ($ligne -match '^\s*\d+\s') {
                $m = [regex]::Match($ligne, '(\d{1,3}\.){3}\d{1,3}\s*$')
                if ($m.Success) { $sauts += $m.Value.Trim() } else { $sauts += '*' }
            }
        }
        $prives = @($sauts | Where-Object { $_ -ne '*' -and (Est-Prive $_) })
        $txt = 'premiers sauts : ' + ($sauts -join ' > ')
        $utiles = @($sauts | Where-Object { $_ -ne '*' })
        if ($utiles.Count -eq 0) { Note 'NON VERIFIE' 'Double NAT' ('aucun saut exploitable, ' + $txt) }
        elseif ($prives.Count -ge 2) { Note 'INFO' 'Double NAT' ("indice seulement : {0} adresses privees en serie, a confirmer dans les routeurs, {1}" -f $prives.Count, $txt) }
        else { Note 'INFO' 'Double NAT' ("{0} adresse(s) privee(s) au debut du chemin : rien n'indique un double NAT, sans le prouver, {1}" -f $prives.Count, $txt) }
    }
}

# -------------------------------------------------------------- Exposition
Section 'Services exposes'
Essai 'Bureau a distance' {
    $v = (Get-ItemProperty 'HKLM:\System\CurrentControlSet\Control\Terminal Server').fDenyTSConnections
    if ($v -eq 0) { Note 'A CORRIGER' 'Bureau a distance (RDP)' 'active : a couper si personne ne s''en sert' }
    else { Note 'OK' 'Bureau a distance (RDP)' 'coupe' }
}
Essai 'SMB1' {
    $s = Get-SmbServerConfiguration
    if ($s.EnableSMB1Protocol) { Note 'A CORRIGER' 'SMB1' 'actif : vieux protocole a couper' } else { Note 'OK' 'SMB1' 'coupe' }
}
Essai 'Partages' {
    $p = @(Get-SmbShare | Where-Object { -not $_.Special } | ForEach-Object { $_.Name + ' (' + $_.Path + ')' })
    if ($p.Count -gt 0) { Note 'INFO' 'Dossiers partages sur le reseau' ($p -join ', ') }
    else { Note 'OK' 'Dossiers partages sur le reseau' 'aucun' }
}

# ------------------------------------------------------------- Sauvegarde
Section 'Sauvegarde (indices seulement)'
Essai 'Outils de sauvegarde' {
    $vus = @()
    foreach ($n in 'OneDrive', 'syncthing', 'GoogleDriveFS', 'Dropbox', 'Cryptomator') {
        if (Get-Process -Name $n -ErrorAction SilentlyContinue) { $vus += $n }
    }
    if ($vus.Count -gt 0) { Note 'INFO' 'Outils en marche' ($vus -join ', ') }
    else { Note 'A CORRIGER' 'Outils en marche' 'aucun outil de synchro ou de sauvegarde detecte' }
    $lignes.Add('  Un outil qui tourne ne prouve pas une sauvegarde : restaurer un fichier pour le verifier.')
}

# ----------------------------------------------------------------- Resume
Section 'Resume'
$resume = ("OK : {0}   A corriger : {1}   Info : {2}   Non verifie : {3}" -f $compte['OK'], $compte['A CORRIGER'], $compte['INFO'], $compte['NON VERIFIE'])
$lignes.Add($resume)
Write-Host $resume -ForegroundColor White

try {
    if (-not (Test-Path $Dossier)) { New-Item -ItemType Directory -Path $Dossier | Out-Null }
    $fichier = Join-Path $Dossier ("Audit-Poste_{0}_{1}.txt" -f $env:COMPUTERNAME, (Get-Date -Format 'yyyy-MM-dd_HHmmss'))
    $lignes | Set-Content -Path $fichier -Encoding UTF8
    Write-Host "Rapport : $fichier" -ForegroundColor Cyan
} catch {
    Write-Host "Rapport non ecrit : $($_.Exception.Message)" -ForegroundColor Red
    exit 2
}
