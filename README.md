# outils-reseau

Deux scripts PowerShell pour verifier un poste Windows et un reseau maison. Ils ne changent aucun reglage. Ils ecrivent seulement leurs resultats dans leur propre dossier.

| Script | Ce qu'il fait | Ce qu'il ecrit |
|---|---|---|
| `Audit-Poste.ps1` | Mises a jour, BitLocker, antivirus, pare-feu effectif (profils, entrant, exceptions), compte de la session ouverte, UAC, session automatique, compte Invite, DNS, Wi-Fi, indice de double NAT, RDP, SMB1, partages | Un rapport texte |
| `Preuve-Reseau.ps1` | Perte, latence et gigue par ping, DNS sans cache et en cache, adresses privees en serie | Ses mesures dans `Preuve-Reseau.csv` |

## 1. Telecharger et verifier (sans Git)

PowerShell ouvert en administrateur. Le bloc met les scripts dans un dossier a part, compare les empreintes SHA-256 et supprime tout si une verification rate. Il ne lance rien.

```powershell
$dossier = 'C:\Outils-reseau'
New-Item -ItemType Directory -Force $dossier | Out-Null
cd $dossier
$attendu = @{
  'Audit-Poste.ps1'   = 'd55f6da313256d06f38ef96c58b85092f2e56002265e022c2bb2efa8dd023f9b'
  'Preuve-Reseau.ps1' = '572027c25b9aac754f128708ca7bbaa64bf88852de9eeef675b0ca503237a2b0'
}
$ok = $true
foreach ($f in $attendu.Keys) {
  Remove-Item $f -ErrorAction SilentlyContinue
  try {
    Invoke-RestMethod "https://raw.githubusercontent.com/P3TH3R-66/outils-reseau/v1.4/$f" -OutFile $f -ErrorAction Stop
    if ((Get-FileHash $f -Algorithm SHA256 -ErrorAction Stop).Hash -ne $attendu[$f]) { $ok = $false }
  } catch { $ok = $false }
}
if ($ok) { Write-Host 'Empreintes conformes : les scripts sont prets.' -ForegroundColor Green } else {
  $attendu.Keys | ForEach-Object { Remove-Item $_ -ErrorAction SilentlyContinue }
  Write-Host 'EMPREINTE INVALIDE ou telechargement rate : tout est supprime, rien a lancer.' -ForegroundColor Red
}
```

Sur un vieux Windows 10, si le telechargement refuse de partir : `[Net.ServicePointManager]::SecurityProtocol = 'Tls12'`

## 2. Lancer, une ligne a la fois

Chaque ligne reverifie l'empreinte du fichier juste avant de le lancer. Si le fichier a change depuis le telechargement, elle affiche du rouge et ne lance rien.

L'audit :

```powershell
if ((Get-FileHash C:\Outils-reseau\Audit-Poste.ps1 -Algorithm SHA256).Hash -eq 'd55f6da313256d06f38ef96c58b85092f2e56002265e022c2bb2efa8dd023f9b') { powershell -ExecutionPolicy Bypass -File C:\Outils-reseau\Audit-Poste.ps1 } else { Write-Host 'EMPREINTE DIFFERENTE : ne pas lancer.' -ForegroundColor Red }
```

La mesure de depart :

```powershell
if ((Get-FileHash C:\Outils-reseau\Preuve-Reseau.ps1 -Algorithm SHA256).Hash -eq '572027c25b9aac754f128708ca7bbaa64bf88852de9eeef675b0ca503237a2b0') { powershell -ExecutionPolicy Bypass -File C:\Outils-reseau\Preuve-Reseau.ps1 -Etiquette avant } else { Write-Host 'EMPREINTE DIFFERENTE : ne pas lancer.' -ForegroundColor Red }
```

La mesure d'arrivee, apres les changements, meme poste, meme endroit, meme lien (Wi-Fi ou cable) :

```powershell
if ((Get-FileHash C:\Outils-reseau\Preuve-Reseau.ps1 -Algorithm SHA256).Hash -eq '572027c25b9aac754f128708ca7bbaa64bf88852de9eeef675b0ca503237a2b0') { powershell -ExecutionPolicy Bypass -File C:\Outils-reseau\Preuve-Reseau.ps1 -Etiquette apres } else { Write-Host 'EMPREINTE DIFFERENTE : ne pas lancer.' -ForegroundColor Red }
```

Chaque etiquette ne sert qu'une fois.

## Empreintes SHA-256

Calculees sur les fichiers servis par GitHub a l'etiquette indiquee. Toujours appeler une etiquette, jamais `main`.

| Version | Audit-Poste.ps1 | Preuve-Reseau.ps1 |
|---|---|---|
| v1.4 | `d55f6da313256d06f38ef96c58b85092f2e56002265e022c2bb2efa8dd023f9b` | `572027c25b9aac754f128708ca7bbaa64bf88852de9eeef675b0ca503237a2b0` |
| v1.3 | `49f5c42cc344c50416083a310a3cdf512a69a4b59cf33f180b49ea93de80fdbf` | `544583cbe36ee4c7747b753ac184320875aa3f52b361172f9eace1f71c350d34` |
| v1.2 | `6ee816f1d8bd3a493dee5df8751c5dfec8d1131bc961dea0c728213e5e5752ce` | `d282a9194e797e42245f6e6601cc204ffa8c0f11ceaaa6b3b270b9b11fe035ad` |
| v1.1 | `c4dffaca756b0e77fea2d491f1b2a2f2dfc1667efeddb16d60e96304791005eb` | `d282a9194e797e42245f6e6601cc204ffa8c0f11ceaaa6b3b270b9b11fe035ad` |
| v1.0 | `3f6c09c5332469772bb0990718987334fc748e6dd4beaaf09525c7e8d8a46d07` | `579c553dfe2e22847395319e2ae7fdd93fc168fb843f4e608bd121fb7f56d898` |

## Versions

- v1.4 : plus de faux OK. BitLocker lu sans droits admin donne INFO. Pare-feu entrant OK seulement si les trois profils bloquent explicitement. Double NAT jamais OK (INFO ou NON VERIFIE). Compte de la session identifie par SID, NON VERIFIE si la session est inconnue ou si des groupes sont administrateurs. DNS : seul le code « nom inexistant » compte comme reponse valide pour un nom invente. La mesure suit la connexion reellement utilisee. `-Nombre` borne de 2 a 500. Rapport horodate a la seconde.
- v1.3 : l'audit juge le compte de la session ouverte a l'ecran, lit la politique de pare-feu effective, et les deux scripts ecrivent dans leur propre dossier au lieu du Bureau.
- v1.2 : pare-feu entrant et exceptions, UAC, session automatique, compte Invite.
- v1.1 : BitLocker strict, DNS sans cache et en cache, mediane, double NAT signale comme indice, CGNAT mis a part, etiquette unique, heure et version dans le CSV.
- v1.0 : premiere version.

## Limites connues

- BitLocker : seul le disque systeme est juge.
- Le verrouillage d'ecran et Windows Hello ne sont pas verifies.
- Le nombre d'exceptions du pare-feu est un compte, pas un jugement sur leur portee.
- La ligne DNS sans cache mesure le temps de reponse a un nom inconnu, sur cinq demandes : un repere, pas une vitesse absolue.
- Le nombre d'adresses privees en serie est un indice de double NAT, jamais une preuve.
- Le dossier `C:\Outils-reseau` reste modifiable par un compte standard : c'est pour ca que chaque lancement reverifie l'empreinte.

## Ce qui ne va jamais dans ce depot

Les rapports et le CSV contiennent des adresses IP, des noms de poste et de comptes. Le `.gitignore` les bloque.

## Etat des tests

v1.4 : testee le 30 novembre 2026 sur Windows 11 Pro, par cable, sans droits administrateur. Les versions precedentes l'ont aussi ete en administrateur. Pas encore teste : deux comptes Windows distincts, session distante, plusieurs connexions actives, Wi-Fi, Windows Famille, Windows 10.
