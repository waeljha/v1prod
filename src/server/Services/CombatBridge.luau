--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local InventoryTypes = require(ReplicatedStorage.Shared.InventoryTypes)
local TroveUtil = require(ReplicatedStorage.Shared.TroveUtil)
local UnitsConfig = require(ReplicatedStorage.Shared.UnitsConfig)
local InventoryService = require(ServerScriptService.Server.Services.InventoryService)
local SessionService = require(ServerScriptService.Server.Services.SessionService)
local UpgradeService = require(ServerScriptService.Server.Services.UpgradeService)

type Trove = TroveUtil.Trove
type StatBonuses = InventoryTypes.StatBonuses
type EquippedUnitResolved = InventoryTypes.EquippedUnitResolved

export type CombinedPlayerCombatStats = {
	BaseDamage: number,
	BonusDamage: number,
	TotalDamage: number,
	BaseMaxHP: number,
	BonusMaxHP: number,
	TotalMaxHP: number,
	BonusAttackSpeed: number,
	BonusShardGain: number,
	BonusLuck: number,
}

export type SquadChangedListener = (player: Player) -> ()

local bridgeTrove: Trove = TroveUtil.new()
local playerBridgeTroves: { [number]: Trove } = {}
local squadChangedListeners: { SquadChangedListener } = {}

local function getCombinedPlayerStats(player: Player): CombinedPlayerCombatStats
	local upgradeBonuses: StatBonuses = UpgradeService.GetPlayerStats(player)
	local equipBonuses: StatBonuses = InventoryService.GetAvatarEquipmentStats(player)

	local bonusDamage = (upgradeBonuses.Damage or 0) + (equipBonuses.Damage or 0)
	local bonusMaxHp = (upgradeBonuses.MaxHP or 0) + (equipBonuses.MaxHP or 0)
	local bonusAttackSpeed = (upgradeBonuses.AttackSpeed or 0) + (equipBonuses.AttackSpeed or 0)
	local bonusShardGain = (upgradeBonuses.ShardGain or 0) + (equipBonuses.ShardGain or 0)
	local bonusLuck = (upgradeBonuses.Luck or 0) + (equipBonuses.Luck or 0)

	local baseDamage = UnitsConfig.Combat.PlayerAttackDamage
	local baseMaxHp = UnitsConfig.Combat.PlayerMaxHP

	return {
		BaseDamage = baseDamage,
		BonusDamage = bonusDamage,
		TotalDamage = baseDamage + bonusDamage,
		BaseMaxHP = baseMaxHp,
		BonusMaxHP = bonusMaxHp,
		TotalMaxHP = baseMaxHp + bonusMaxHp,
		BonusAttackSpeed = bonusAttackSpeed,
		BonusShardGain = bonusShardGain,
		BonusLuck = bonusLuck,
	}
end

local function refreshPlayerCombatStats(player: Player): ()
	if player.Parent ~= Players then
		return
	end

	local combined = getCombinedPlayerStats(player)
	SessionService.ApplyPlayerStatBonuses(
		player,
		combined.BonusDamage,
		combined.BonusMaxHP,
		combined.BonusAttackSpeed,
		combined.BonusShardGain,
		combined.BonusLuck
	)
end

local function notifySquadChanged(player: Player): ()
	for _, listener in squadChangedListeners do
		listener(player)
	end
end

local function getEquippedUnitsForCombat(player: Player): { EquippedUnitResolved }
	return InventoryService.GetEquippedUnits(player)
end

local function registerSquadChangedListener(listener: SquadChangedListener): () -> ()
	table.insert(squadChangedListeners, listener)
	return function()
		local idx = table.find(squadChangedListeners, listener)
		if idx then
			table.remove(squadChangedListeners, idx)
		end
	end
end

local function onPlayerAdded(player: Player): ()
	refreshPlayerCombatStats(player)
	notifySquadChanged(player)

	if not playerBridgeTroves[player.UserId] then
		local pTrove = bridgeTrove:Extend()
		playerBridgeTroves[player.UserId] = pTrove

		pTrove:Add(player.CharacterAdded:Connect(function()
			pTrove:Add(task.delay(0.35, function()
				if player.Parent == Players then
					refreshPlayerCombatStats(player)
					InventoryService.SyncPlayer(player)
					UpgradeService.SyncPlayer(player)
				end
			end))
		end))

		pTrove:Add(task.delay(0.6, function()
			if player.Parent == Players then
				InventoryService.SyncPlayer(player)
				UpgradeService.SyncPlayer(player)
			end
		end))
	end
end

local function cleanupPlayer(player: Player): ()
	local pTrove = playerBridgeTroves[player.UserId]
	if pTrove then
		bridgeTrove:Remove(pTrove)
		playerBridgeTroves[player.UserId] = nil
	end
end

local function init(): ()
	bridgeTrove:Add(InventoryService.RegisterInventoryChangedListener(function(player: Player)
		refreshPlayerCombatStats(player)
		notifySquadChanged(player)
	end))

	bridgeTrove:Add(UpgradeService.RegisterUpgradeChangedListener(function(player: Player)
		refreshPlayerCombatStats(player)
	end))
end

local function start(): ()
	-- Écouteurs déjà branchés en phase Init
end

local CombatBridge = table.freeze({
	Init = init,
	Start = start,
	OnPlayerAdded = onPlayerAdded,
	CleanupPlayer = cleanupPlayer,
	GetCombinedPlayerStats = getCombinedPlayerStats,
	RefreshPlayerCombatStats = refreshPlayerCombatStats,
	GetEquippedUnitsForCombat = getEquippedUnitsForCombat,
	RegisterSquadChangedListener = registerSquadChangedListener,
})

return CombatBridge
