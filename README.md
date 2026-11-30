# outils-reseau

Deux scripts PowerShell pour verifier un poste Windows et un reseau maison. Les deux sont en lecture seule : ils ne changent aucun reglage.

| Script | Ce qu'il fait | Ce qu'il ecrit |
|---|---|---|
| `Audit-Poste.ps1` | Mises a jour, chiffrement, antivirus, pare-feu, comptes admin, DNS, Wi-Fi, double NAT, RDP, SMB1, partages | Un rapport texte sur le Bureau |
| `Preuve-Reseau.ps1` | Perte, latence et gigue par ping, temps de reponse du DNS, nombre de routeurs prives en serie | Une ligne par cible dans `Preuve-Reseau.csv` sur le Bureau |

## Lancer sans Git

Remplacer `v1.0` par l'etiquette voulue. Toujours appeler une etiquette, jamais `main`.

```powershell
$u = 'https://raw.githubusercontent.com/P3TH3R-66/outils-reseau/v1.0/Audit-Poste.ps1'
Invoke-RestMethod $u -OutFile .\Audit-Poste.ps1
(Get-FileHash .\Audit-Poste.ps1 -Algorithm SHA256).Hash
powershell -ExecutionPolicy Bypass -File .\Audit-Poste.ps1
```

```powershell
$u = 'https://raw.githubusercontent.com/P3TH3R-66/outils-reseau/v1.0/Preuve-Reseau.ps1'
Invoke-RestMethod $u -OutFile .\Preuve-Reseau.ps1
(Get-FileHash .\Preuve-Reseau.ps1 -Algorithm SHA256).Hash
powershell -ExecutionPolicy Bypass -File .\Preuve-Reseau.ps1 -Etiquette avant
powershell -ExecutionPolicy Bypass -File .\Preuve-Reseau.ps1 -Etiquette apres
```

Sur un vieux Windows 10, si le telechargement refuse de partir :

```powershell
[Net.ServicePointManager]::SecurityProtocol = 'Tls12'
```

## Empreintes SHA-256

Calculees sur les fichiers telecharges de GitHub a l'etiquette indiquee. PowerShell affiche l'empreinte en majuscules, c'est la meme.

| Version | Fichier | SHA-256 |
|---|---|---|
| v1.0 | Audit-Poste.ps1 | `3f6c09c5332469772bb0990718987334fc748e6dd4beaaf09525c7e8d8a46d07` |
| v1.0 | Preuve-Reseau.ps1 | `579c553dfe2e22847395319e2ae7fdd93fc168fb843f4e608bd121fb7f56d898` |

## Ce qui ne va jamais dans ce depot

Les rapports et le CSV contiennent des adresses IP, des noms de poste et de comptes. Le `.gitignore` les bloque.

## Etat des tests

Testes sur Windows 11 Pro, par cable, sans elevation. Pas encore testes sur Windows Famille, Windows 10, ni en Wi-Fi.
