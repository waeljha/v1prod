# Règles Agent Persistantes — Projet RobloxAnimeV0 (Luau `--!strict`)

> **OBLIGATION ABSOLUE AVANT TOUTE INTERVENTION SUR LE CODE :**
> Avant de créer, modifier ou réviser le moindre fichier `.luau` ou de configuration dans ce workspace, tout agent **DOIT impérativement consulter et appliquer strictement** :
> 1. `v2_vault/AGENTS.md` (protocole de recherche et règles de lecture du référentiel).
> 2. `v2_vault/skills/` (procédures d'architecture, sécurité réseau, anti-exploit, UI, performance et grille `quality-score`).
> 3. `v2_vault/LihFolk Vault V2/` (notes techniques de référence : lire le `tldr:start` puis obligatoirement `## Common mistakes`, `## Checklist` et les règles d'API détaillées sur tout système critique).

---

## Directives Techniques Impératives

1. **Architecture Unifiée (`Project Structure and Bootstrapping` & `roblox-system-builder`)**
   - Un unique `Script` d'entrée serveur (`src/server/Main.server.luau`) et un unique `LocalScript` d'entrée client (`src/client/Main.client.luau`), initialisant dans un ordre déterministe (`Init()` sans yield, puis `Start()`) des `ModuleScript` découplés dans `src/server/Services/` et `src/client/Controllers/`.
   - Configurations et types partagés purs et gelés (`table.freeze`) dans `src/shared/`, validés au démarrage (`assert`). Aucune logique serveur dans `ReplicatedStorage`.

2. **Qualité & Typage Luau (`Luau Type System and Strict Mode`)**
   - Directive `--!strict` en première ligne de **chaque** fichier `.luau`.
   - Aucune utilisation de `any` pour contourner le type-checker ; aucun cast `:: any ::`.
   - Typage explicite des paramètres, retours et structures exportées (`src/shared/Types.luau`).
   - Les entrées réseau et attributs sont reçus en `unknown` et validés au runtime (`typeof`, `IsA`, vérification de finitude `x == x and math.abs(x) < math.huge`, intégralité et bornes).

3. **Sécurité Réseau & Autorité Serveur (`roblox-secure-remotes` & `roblox-anti-exploit-review`)**
   - Création centralisée des `RemoteEvent` / `RemoteFunction` par le serveur uniquement ; aucun `InvokeClient`.
   - Chaque point d'entrée déclenchable par le client (`OnServerEvent`, `OnServerInvoke`, `ProximityPrompt.Triggered`, `Touched`) applique dans l'ordre :
     1) `RateLimiter` par `Player` et action (nettoyé sur `PlayerRemoving`),
     2) Validation de type et de valeur (rejet NaN, infini, hors bornes, chaînes invalides),
     3) Validation de contexte serveur (joueur vivant, portée, cooldown serveur, verrou anti-race `busy` sans yield entre vérification et écriture).

4. **Mémoire, Sessions & Spécifications V0 Greybox (`roblox-performance-audit` & `RULES.md`)**
   - Zéro `Humanoid` pour les mobs, alliés et soldats d'ombre (`Part` ancrées + simulation Luau).
   - Zéro fuite mémoire : instances, connexions, tweens et threads (`task.spawn` / `task.delay`) systématiquement gérés par `Trove` (`ReplicatedStorage.Packages.Trove`), et tables indexées par joueur nettoyées sur `PlayerRemoving`.
   - Isolation stricte multi-sessions via `SessionId` (entités dynamiques taggées, `TimeScale` isolé par session).
   - Perfect Dash strictement conforme : télégraphe `0.35s`, fenêtre d'esquive `0.25s`, `TimeScale = 0.25` pendant `1.5s` isolé par `SessionId`, et nettoyage client intégral (`ColorCorrectionEffect` + `FieldOfView`).
   - Pas de `DataStore` ni de VFX complexes en phase V0 Greybox.
