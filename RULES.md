## Output Style (Token Economy)
- Never write introductions, summaries, explanations, or closing remarks.
- Apply file edits directly and output only brief bullet points (max 5 words per item) if reporting status or errors.

# Règles Strictes du Projet (V0 Greybox - Roblox Luau)

## 1. Langage & Documentation
- **Luau strict obligatoire** : Chaque fichier `.luau` doit impérativement commencer par `--!strict` en première ligne.
- Typage explicite des fonctions, paramètres, valeurs de retour et structures de données partagées (éviter `any`).
- **Documentation de référence (Vault)** : Consulter uniquement les fiches ciblées dans `v2_vault/LihFolk Vault V2/` lorsque demandées dans le prompt. Les règles de ce fichier `RULES.md` priment toujours sur le Vault.

## 2. Architecture Rojo
- `src/server` -> `ServerScriptService` (`ServerScriptService.Server`)
  - Scripts serveur : extension `.server.luau`
  - Modules serveur : extension `.luau`
- `src/client` -> `StarterPlayerScripts` (`StarterPlayer.StarterPlayerScripts.Client`)
  - Scripts client : extension `.client.luau`
  - Modules client : extension `.luau`
- `src/shared` -> `ReplicatedStorage` (`ReplicatedStorage.Shared`)
  - Modules partagés : extension `.luau`
- `Packages` -> `ReplicatedStorage.Packages` (dépendances Wally)

## 3. Performance V0
- **Interdiction absolue d'utiliser des instances `Humanoid`** pour les mobs ou les alliés.
- Les unités (mobs et alliés) doivent uniquement être représentées par des `Part` simples ancrées ou déplacées par script (simulation légère par tables Luau).
- **Nettoyage mémoire systématique** : Chaque mob, allié, connexion d'événement ou instance dynamique doit être géré et nettoyé via `Trove` depuis `ReplicatedStorage.Packages.Trove`.

## 4. Portée V0 (Greybox)
- **Pas de `DataStore`** (aucune persistance de données en V0, tout en mémoire serveur).
- **Pas de VFX complexes** (pas de particules lourdes, beams complexes ou shaders).
- Rendu visuel limité à des **`Part` colorées** et des **`BillboardGui` simples** pour l'affichage des barres de vie.