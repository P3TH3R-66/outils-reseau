# outils-reseau

Deux scripts PowerShell pour verifier un poste Windows et un reseau maison. Les deux sont en lecture seule : ils ne changent aucun reglage.

| Script | Ce qu'il fait | Ce qu'il ecrit |
|---|---|---|
| `Audit-Poste.ps1` | Mises a jour, BitLocker, antivirus, pare-feu (profils, entrant, exceptions), comptes admin, UAC, session automatique, compte Invite, DNS, Wi-Fi, indice de double NAT, RDP, SMB1, partages | Un rapport texte sur le Bureau |
| `Preuve-Reseau.ps1` | Perte, latence et gigue par ping, DNS sans cache et en cache, adresses privees en serie | Ses mesures dans `Preuve-Reseau.csv` sur le Bureau |

## Telecharger et verifier (sans Git)

Le bloc compare les empreintes SHA-256 tout seul. Un fichier qui ne correspond pas est supprime.

```powershell
cd $env:USERPROFILE\Downloads
$attendu = @{
  'Audit-Poste.ps1'   = '6ee816f1d8bd3a493dee5df8751c5dfec8d1131bc961dea0c728213e5e5752ce'
  'Preuve-Reseau.ps1' = 'd282a9194e797e42245f6e6601cc204ffa8c0f11ceaaa6b3b270b9b11fe035ad'
}
$ok = $true
foreach ($f in $attendu.Keys) {
  try {
    Invoke-RestMethod "https://raw.githubusercontent.com/P3TH3R-66/outils-reseau/v1.2/$f" -OutFile $f
    if ((Get-FileHash $f -Algorithm SHA256).Hash -ne $attendu[$f]) { $ok = $false; Remove-Item $f }
  } catch { $ok = $false }
}
if ($ok) { Write-Host 'Empreintes conformes : les scripts sont prets.' -ForegroundColor Green }
else { Write-Host 'EMPREINTE INVALIDE ou telechargement rate : ne rien lancer.' -ForegroundColor Red }
```

Sur un vieux Windows 10, si le telechargement refuse de partir : `[Net.ServicePointManager]::SecurityProtocol = 'Tls12'`

## Lancer

PowerShell ouvert en administrateur, pour que l'audit voie tout.

```powershell
powershell -ExecutionPolicy Bypass -File .\Audit-Poste.ps1
powershell -ExecutionPolicy Bypass -File .\Preuve-Reseau.ps1 -Etiquette avant
powershell -ExecutionPolicy Bypass -File .\Preuve-Reseau.ps1 -Etiquette apres
```

Chaque etiquette ne sert qu'une fois. Meme poste, meme endroit et meme lien (Wi-Fi ou cable) pour toutes les mesures.

## Empreintes SHA-256

Calculees sur les fichiers servis par GitHub a l'etiquette indiquee. Toujours appeler une etiquette, jamais `main`.

| Version | Fichier | SHA-256 |
|---|---|---|
| v1.2 | Audit-Poste.ps1 | `6ee816f1d8bd3a493dee5df8751c5dfec8d1131bc961dea0c728213e5e5752ce` |
| v1.2 | Preuve-Reseau.ps1 (inchange depuis v1.1) | `d282a9194e797e42245f6e6601cc204ffa8c0f11ceaaa6b3b270b9b11fe035ad` |
| v1.1 | Audit-Poste.ps1 | `c4dffaca756b0e77fea2d491f1b2a2f2dfc1667efeddb16d60e96304791005eb` |
| v1.0 | Audit-Poste.ps1 | `3f6c09c5332469772bb0990718987334fc748e6dd4beaaf09525c7e8d8a46d07` |
| v1.0 | Preuve-Reseau.ps1 | `579c553dfe2e22847395319e2ae7fdd93fc168fb843f4e608bd121fb7f56d898` |

## Versions

- v1.2 : pare-feu entrant et exceptions, UAC, session automatique, compte Invite.
- v1.1 : BitLocker strict (protection active et chiffrement termine), DNS sans cache et en cache, mediane, double NAT signale comme indice, CGNAT mis a part, etiquette unique, heure et version dans le CSV.
- v1.0 : premiere version.

## Ce qui ne va jamais dans ce depot

Les rapports et le CSV contiennent des adresses IP, des noms de poste et de comptes. Le `.gitignore` les bloque.

## Etat des tests

Testes sur Windows 11 Pro, par cable. Pas encore testes sur Windows Famille, Windows 10, ni en Wi-Fi. La v1.2 de l'audit n'a pas encore tourne en administrateur.
