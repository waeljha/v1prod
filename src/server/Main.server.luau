--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local RateLimiter = require(ReplicatedStorage.Shared.RateLimiter)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

local ServicesFolder = ServerScriptService.Server.Services
local SessionService = require(ServicesFolder.SessionService)
local MapService = require(ServicesFolder.MapService)
local InventoryService = require(ServicesFolder.InventoryService)
local UpgradeService = require(ServicesFolder.UpgradeService)
local CombatBridge = require(ServicesFolder.CombatBridge)
local CombatService = require(ServicesFolder.CombatService)
local AllyService = require(ServicesFolder.AllyService)
local PassiveService = require(ServicesFolder.PassiveService)

-- Phase 0 : Publication centralisée des Remotes par le serveur uniquement
Remotes.InitServer()

-- Phase 1 : Init synchrone déterministe (sans yield)
SessionService.Init()
MapService.Init()
InventoryService.Init()
UpgradeService.Init()
CombatBridge.Init()
CombatService.Init()
AllyService.Init()
PassiveService.Init()

-- Phase 2 : Start déterministe (connexions réseau & boucles)
SessionService.Start()
MapService.Start()
InventoryService.Start()
UpgradeService.Start()
CombatBridge.Start()
CombatService.Start()
AllyService.Start()
PassiveService.Start()

-- Phase 3 : Cycle de vie des joueurs dans un ordre strictement contrôlé
local function handlePlayerAdded(player: Player): ()
	SessionService.OnPlayerAdded(player)
	InventoryService.InitPlayer(player)
	UpgradeService.OnPlayerAdded(player)
	CombatBridge.OnPlayerAdded(player)
	CombatService.OnPlayerAdded(player)
	AllyService.OnPlayerAdded(player)
	PassiveService.OnPlayerAdded(player)
end

local function handlePlayerRemoving(player: Player): ()
	PassiveService.CleanupPlayer(player)
	AllyService.CleanupPlayer(player)
	CombatService.CleanupPlayer(player)
	CombatBridge.CleanupPlayer(player)
	UpgradeService.CleanupPlayer(player)
	InventoryService.CleanupPlayer(player)
	RateLimiter.ClearPlayer(player)
	SessionService.CleanupPlayer(player)
end

Players.PlayerAdded:Connect(handlePlayerAdded)
Players.PlayerRemoving:Connect(handlePlayerRemoving)

for _, existingPlayer in Players:GetPlayers() do
	task.spawn(handlePlayerAdded, existingPlayer)
end
