# AGENTS.md — Règles Architecturales Obligatoires (Roblox Action-RPG / Auto-Battler)

> **INSTRUCTION CRITIQUE ET NON NÉGOCIABLE :**
> Tout agent IA travaillant sur ce dépôt **DOIT impérativement lire et appliquer strictement** les trois piliers suivants **avant toute création ou modification de code** :
> 1. `v2_vault/AGENTS.md` — Protocole de consultation et de vérification du Vault LihFolk.
> 2. `v2_vault/skills/` — Procédures d'ingénierie obligatoires (`lihfolk`, `roblox-system-builder`, `roblox-secure-remotes`, `roblox-anti-exploit-review`, `roblox-performance-audit`, `roblox-ui-builder`, `quality-score`).
> 3. `v2_vault/LihFolk Vault V2/` — Base de connaissances Roblox / Luau de référence (`ROUTER.md`, `INDEX_SLIM.md`, `SYMPTOMS.md` et notes ciblées).

---

## 1. Protocole Obligatoire Avant Toute Modification (`v2_vault/AGENTS.md`)

1. **Recherche préalable dans le Vault :**
   - Avec Python : `python "v2_vault/LihFolk Vault V2/_tools/vault.py" "<tâche ou symptôme en anglais>"` (ou `py` sous Windows).
   - Sans Python : rechercher dans `v2_vault/LihFolk Vault V2/ROUTER.md`, `INDEX_SLIM.md` et `SYMPTOMS.md`.
2. **Lecture ciblée mais rigoureuse :**
   - Lire d'abord le bloc `tldr:start` .. `tldr:end` des notes pertinentes.
   - **Exactitude avant économie de tokens :** pour tout code touchant aux remotes, à la sécurité, au combat, aux performances, à l'UI ou aux données joueurs, lire **intégralement** les sections `## Common mistakes`, `## Checklist` ainsi que la section contenant les règles d'API exactes.
3. **Application des Skills (`v2_vault/skills/*/SKILL.md`) :**
   - Nouveau système ou refactoring : appliquer `v2_vault/skills/roblox-system-builder/SKILL.md`.
   - Création ou modification de RemoteEvent / RemoteFunction / ProximityPrompt / Touched : appliquer `v2_vault/skills/roblox-secure-remotes/SKILL.md` et `v2_vault/skills/roblox-anti-exploit-review/SKILL.md`.
   - UI / HUD : appliquer `v2_vault/skills/roblox-ui-builder/SKILL.md`.
   - Audit mémoire / boucle `Heartbeat` / `RenderStepped` : appliquer `v2_vault/skills/roblox-performance-audit/SKILL.md`.
4. **Citations & Niveaux de confiance :** privilégier les sources marquées `Roblox docs` et `Measured`, ne jamais inventer d'API ou d'AssetId, et citer les notes du Vault appliquées lors des revues.

---

## 2. Architecture & Bootstrapping (`Project Structure and Bootstrapping`)

Respecter strictement le mapping Rojo (`default.project.json`) et le pattern **Single Entry Point + Modules** :

- **`src/server/` -> `ServerScriptService.Server`**
  - **Un seul `Script` serveur** : `src/server/Main.server.luau` (orchestration déterministe en deux phases : `Init()` synchrone sans yield, puis `Start()`).
  - **Services modulaires** : `ModuleScript` (`.luau`) dans `src/server/Services/` (ex. `MapService.luau`, `SessionService.luau`, `CombatService.luau`, `AllyService.luau`, `PassiveService.luau`).
  - Aucune logique serveur ni donnée secrète dans `ReplicatedStorage`.
- **`src/client/` -> `StarterPlayer.StarterPlayerScripts.Client`**
  - **Un seul `LocalScript` client** : `src/client/Main.client.luau` (boot déterministe `Init()` -> `Start()`).
  - **Contrôleurs modulaires** : `ModuleScript` (`.luau`) dans `src/client/Controllers/` (ex. `CombatController.luau`, `HudController.luau`, `SessionPhasingController.luau`).
- **`src/shared/` -> `ReplicatedStorage.Shared`**
  - Uniquement des modules purs et partagés (`.luau`) : `Types.luau`, `Remotes.luau`, `RateLimiter.luau`, `Guard.luau`, `UnitsConfig.luau`, `WorldConfig.luau`.
  - Toutes les tables de configuration partagées doivent être immuables (`table.freeze`) et validées au démarrage (`assert`).

---

## 3. Typage Luau `--!strict` (`Luau Type System and Strict Mode`)

- **100 % des fichiers `.luau` commencent par `--!strict` en ligne 1** (aucun `--!nocheck`, aucun `--!nonstrict`).
- **Zéro `any`** dans le code applicatif, les signatures de fonctions et les types exportés (`Types.luau` partagé entre client et serveur).
- **Frontières non fiables typées `unknown`** : tous les handlers `OnServerEvent`, `OnServerInvoke`, `OnClientEvent` et lectures `GetAttribute` reçoivent `unknown` et affinent le type au runtime (`typeof`, `IsA`, prédicats de garde) avant utilisation.
- **Interdiction des chaînes `:: any ::`** : utiliser les types exportés natifs des packages (`Trove.Trove`) ou une façade typée propre avec `IsA` avant tout cast.

---

## 4. Réseau, Sécurité & Autorité Serveur (`Server Authority and Validation` & `Rate Limiting`)

- **Création unique côté serveur** : le serveur crée le dossier `Remotes` et toutes les instances réseau au démarrage avant le `Start` des services ; le client attend uniquement leur réplication (`WaitForChild` avec timeout).
- **Interdiction absolue de `InvokeClient`**.
- **Ordre strict dans chaque handler serveur** (Remotes, `ProximityPrompt.Triggered`, `Touched`) :
  1. **Rate Limit** en toute première instruction, indexé par `Player` et clé d'action fixe (1.5x à 2x la cadence légitime maximale), nettoyé sur `PlayerRemoving`.
  2. **Vérification de forme et de type** (`typeof` sur chaque argument `unknown`, rejet des arguments surnuméraires).
  3. **Validation des valeurs** : nombres finis (`x == x and x ~= math.huge and x ~= -math.huge`), entiers là où requis, bornes min/max, chaînes UTF-8 bornées en taille, clés vérifiées dans les tables de configuration serveur.
  4. **Contexte & Permissions** : joueur présent dans `Players`, personnage vivant, distance/portée validée côté serveur, cooldown calculé par une fonction serveur unique.
  5. **Verrouillage & Exécution synchrone** : **aucun yield** (`task.wait`, appel réseau) entre la vérification et la mutation d'état (drapeau `busy` par joueur sur les `RemoteFunction` comme l'invocation d'allié).
  6. **Rejet silencieux** : ignorer proprement sans `error()` ni spam de `warn()`.

---

## 5. Gestion Mémoire, Isolation par `SessionId` & Contraintes V0 Greybox

- **Nettoyage systématique via `Trove` (`ReplicatedStorage.Packages.Trove`)** :
  - Toute connexion `RBXScriptConnection`, instance dynamique, `Tween`, ou thread (`task.spawn` / `task.delay`) doit être enregistré dans un `Trove` hiérarchique (`serverTrove` -> `sessionTrove` / `playerTrove` -> `floorTrove` / `unitTrove`).
  - Nettoyage complet et déterministe de toutes les tables par joueur sur `Players.PlayerRemoving` (sans fuite de mémoire sur les serveurs longue durée).
- **Isolation stricte par `SessionId`** :
  - Mobs, télégraphes, JumpPads, alliés, soldats d'ombre et `TimeScale` sont strictement isolés par `SessionId` côté serveur et marqués via `WorldConfig.TagDynamicSessionEntity` pour le masquage client (`SessionPhasingController`).
- **Périmètre V0 Greybox** :
  - **Zéro `Humanoid`** pour les mobs, alliés et soldats d'ombre (simulation légère par tables Luau + `Part` ancrées déplacées par `CFrame`).
  - **Pas de `DataStore`** en V0 (état en mémoire serveur uniquement).
  - **Visuels Greybox légers** : `Part` colorées et `BillboardGui` / `SurfaceGui` simples uniquement (pas de particules lourdes).
  - **Perfect Dash conforme** : télégraphe ennemi `0.35s`, fenêtre d'esquive parfaite `0.25s`, Witch Time `TimeScale = 0.25` pendant `1.5s` isolé par `SessionId`, et nettoyage client garanti (`ColorCorrectionEffect` + `Camera.FieldOfView` restauré à sa valeur nominale en toute circonstance).
