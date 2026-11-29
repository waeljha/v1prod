# PROJECT_STATE.md — État d'Avancement RobloxAnimeV0 (Greybox V0)

## Phase Actuelle
- **Périmètre :** V0 Greybox Solo / Sessions isolées par `SessionId`
- **Contraintes :** Mémoire serveur uniquement (zéro `DataStore`), zéro `Humanoid` serveur pour mobs/alliés/ombres/PNJ (simulation `CFrame` sur `Part` ancrées), `--!strict` intégral sans `any` sur 100 % des scripts Luau, nettoyage déterministe via `Trove`.

---

## Architecture Active (Mapping Rojo `default.project.json`)

### 1. Modules Partagés (`src/shared/` -> `ReplicatedStorage.Shared`)
- `Types.luau` : Types de combat, tours, passifs et payloads réseau existants.
- `InventoryTypes.luau` : Types `--!strict` de l'inventaire unifié (`OwnedUnit`, `OwnedItem`, `AvatarEquipment` avec `Weapon` / `Armor` / `Relic`, `PlayerInventorySnapshot`, `EquippedUnitResolved`, `UpgradeSyncPayload`).
- `ItemsConfig.luau` : Catalogue immuable (`table.freeze`) des équipements V0 (`ShadowBlade`, `ThunderDagger`, `ShadowArmor`, `VitalCore`, `GreedCharm`, `HunterSigil`) et des 4 upgrades linéaires (`Damage`, `MaxHP`, `ShardGain`, `Luck`).
- `UnitsConfig.luau` : Statistiques des ennemis, alliés (`Epeiste`, `TankBouclier`, `Soigneur`, `ArcherTonnerre`), passifs (`Ombres`, `Tonnerre`) et constantes Perfect Dash (`0.35s` télégraphe, `0.25s` fenêtre, `TimeScale = 0.25` pendant `1.5s`).
- `WorldConfig.luau` : Géométrie du Hub Central, ponts, 4 tours et zone AFK.
- `Remotes.luau` : Bus centralisé unique (`AttackRequest`, `DashRequest`, `EnemyAttackTelegraph`, `PerfectDashTriggered`, `FloorCleared`, `PlayerStatsUpdated`, `SwitchPassive`, `LightningStrike`, `OpenTeleportMenu`, `RequestFastTeleport`, `HubNotification`, `DpsDummyUpdated`, `InventorySync`, `EquipUnit`, `UnequipUnit`, `EquipItemToAvatar`, `UnequipItemFromAvatar`, `EquipItemToUnit`, `UnequipItemFromUnit`, `PurchaseUpgrade`, `UpgradeSync`, `SummonAlly`).
- `Guard.luau` : Validation runtime stricte `unknown` -> types affinés sur toutes les frontières réseau et attributs.
- `RateLimiter.luau` & `TroveUtil.luau` : Limitation de cadence par joueur/action et façade typée `Trove`.

### 2. Serveur (`src/server/` -> `ServerScriptService.Server`)
- Point d'entrée unique : `src/server/Main.server.luau` (`Init()` synchrone -> `Start()` -> `PlayerAdded` / `PlayerRemoving`).
- Services modulaires (`src/server/Services/`) :
  - `SessionService.luau` : Sessions isolées, Éclats, PV/MaxHP dynamiques, multiplicateurs de dégâts/vitesse d'attaque/gain d'Éclats/Chance.
  - `MapService.luau` : Génération Greybox du Hub Central (4 zones cardinales, Mannequin DPS, Leaderboards, Zone AFK) et des 4 Tours + Stèles rapides.
  - `InventoryService.luau` : Inventaire unifié en mémoire serveur (équipe de 3 alliés max, équipement Avatar `Weapon` + `Armor` + `Relic`, 1 slot d'item par allié avec **règle d'unicité stricte** déséquipant automatiquement un `itemInstanceId` déjà porté ailleurs). Dotation V0 de test dans `InitPlayer` : 2 alliés auto-équipés (`Epeiste`, `TankBouclier`) + 4 items (`ShadowBlade`, `ThunderDagger`, `ShadowArmor`, `VitalCore`).
  - `UpgradeService.luau` : Stand Marchand d'Améliorations Greybox dans le Hub (`ProximityPrompt` + `BillboardGui` + `SurfaceGui`, zéro `Humanoid`), gestion des 4 upgrades linéaires en Éclats (`Damage`, `MaxHP`, `ShardGain`, `Luck`) avec validation serveur de distance et de solde.
  - `CombatBridge.luau` : Raccordement temps réel combinant `UpgradeService.GetPlayerStats(player)` + `InventoryService.GetAvatarEquipmentStats(player)` vers `SessionService`/`CombatService`, et `InventoryService.GetEquippedUnits(player)` (stats allié + bonus d'item porté) vers `AllyService`.
  - `CombatService.luau` : Boucle de vagues, télégraphes, Perfect Dash / Witch Time isolé par `SessionId`, Mannequin DPS Hub et récompenses d'Éclats modulées par `ShardGain`.
  - `AllyService.luau` : Escouade de 3 alliés Greybox (`Part` ancrées + `BillboardGui` affichant l'item équipé), auto-combat et extraction reliée à `InventoryService`.
  - `PassiveService.luau` : Soldats d'Ombre temporaires (`Ombres`) et bascule de passif (`Ombres` / `Tonnerre`).

### 3. Client (`src/client/` -> `StarterPlayer.StarterPlayerScripts.Client`)
- Point d'entrée unique : `src/client/Main.client.luau` (`Init()` -> `Start()`).
- Contrôleurs modulaires (`src/client/Controllers/`) :
  - `HudController.luau` : Bandeau Éclats, slots d'escouade, bascule de passif, notifications et modal de Stèle de Téléportation.
  - `CombatController.luau` : Attaque, Dash, flash de télégraphe ennemi, VFX foudre et effets caméra/post-process Witch Time garantis sans fuite.
  - `SessionPhasingController.luau` : Masquage client des entités dynamiques hors `SessionId`.
  - `UIController.luau` : Fenêtre **Inventaire & Escouade** procédurale `--!strict` en style **Folk Stud UI** (`UDim2.fromScale` + `UIAspectRatioConstraint`, feuille blanche stud `rbxassetid://3014551673`, gros contours noirs `UIStroke`, bouton rail gauche `SAC [B]` / `[I]`). Colonne gauche : aperçu 3D type Minecraft (`ViewportFrame` + `WorldModel` + clone du personnage sans `Humanoid`, suivi curseur `RenderStepped` orientant doucement `Neck` et `Waist` `Motor6D`, slots carrés `Arme` / `Armure` / `Relique` mettant à jour l'équipement 3D du clone, 3 slots `EquippedTeam` + badge Synergies). Colonne droite : onglets `Alliés` / `Équipement` + `ScrollingFrame` / `UIGridLayout` colorés par rareté avec actions branchées sur `Remotes.luau` et nettoyage intégral via `Trove` à la fermeture.
  - `InventoryController.luau` : Façade de compatibilité déléguant vers `UIController.luau`.
  - `UpgradeShopController.luau` : Interface Greybox ouverte par le `ProximityPrompt` du Stand Marchand pour acheter les 4 améliorations linéaires en Éclats.

---

## Prochaine Étape Prévue
- **Œufs 3D d'invocation (Gacha / Éclosion dans le Hub)** connectés à `InventoryService.AddUnit` / `InventoryService.AddItem` et au bonus `Luck` du `UpgradeService`.
