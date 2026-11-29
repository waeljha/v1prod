--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Guard = require(ReplicatedStorage.Shared.Guard)
local InventoryTypes = require(ReplicatedStorage.Shared.InventoryTypes)
local ItemsConfig = require(ReplicatedStorage.Shared.ItemsConfig)
local RateLimiter = require(ReplicatedStorage.Shared.RateLimiter)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local TroveUtil = require(ReplicatedStorage.Shared.TroveUtil)
local Types = require(ReplicatedStorage.Shared.Types)
local UnitsConfig = require(ReplicatedStorage.Shared.UnitsConfig)
local SessionService = require(ServerScriptService.Server.Services.SessionService)

type Trove = TroveUtil.Trove
type PassiveKey = Types.PassiveKey
type UnitStats = Types.UnitStats
type StatBonuses = InventoryTypes.StatBonuses
type OwnedUnit = InventoryTypes.OwnedUnit
type OwnedItem = InventoryTypes.OwnedItem
type AvatarEquipment = InventoryTypes.AvatarEquipment
type PlayerInventorySnapshot = InventoryTypes.PlayerInventorySnapshot
type EquippedUnitResolved = InventoryTypes.EquippedUnitResolved

export type InventoryChangedListener = (player: Player) -> ()

type PlayerInventoryState = {
	Units: { OwnedUnit },
	Items: { OwnedItem },
	EquippedTeam: { string },
	AvatarEquipment: AvatarEquipment,
	MaxUnitCapacity: number,
	MaxItemCapacity: number,
	NextUnitSeq: number,
	NextItemSeq: number,
}

local MAX_TEAM_SIZE = UnitsConfig.Combat.MaxAllySlots -- 3
local DEFAULT_MAX_UNIT_CAPACITY = 50
local DEFAULT_MAX_ITEM_CAPACITY = 50

local STARTER_UNITS: { string } = table.freeze({
	"Epeiste",
	"TankBouclier",
})

local STARTER_ITEMS: { string } = table.freeze({
	"ShadowBlade",
	"ThunderDagger",
	"ShadowArmor",
	"VitalCore",
})

local serverTrove: Trove = TroveUtil.new()
local Inventories: { [number]: PlayerInventoryState } = {}
local inventoryChangedListeners: { InventoryChangedListener } = {}

local function findOwnedUnit(state: PlayerInventoryState, instanceId: string): OwnedUnit?
	for _, unit in state.Units do
		if unit.InstanceId == instanceId then
			return unit
		end
	end
	return nil
end

local function findOwnedItem(state: PlayerInventoryState, instanceId: string): OwnedItem?
	for _, item in state.Items do
		if item.InstanceId == instanceId then
			return item
		end
	end
	return nil
end

local function buildSnapshot(state: PlayerInventoryState): PlayerInventorySnapshot
	local unitsCopy: { OwnedUnit } = {}
	for _, unit in state.Units do
		table.insert(unitsCopy, {
			InstanceId = unit.InstanceId,
			UnitId = unit.UnitId,
			Level = unit.Level,
			EquippedItemId = unit.EquippedItemId,
		})
	end

	local itemsCopy: { OwnedItem } = {}
	for _, item in state.Items do
		table.insert(itemsCopy, {
			InstanceId = item.InstanceId,
			ItemId = item.ItemId,
			Level = item.Level,
		})
	end

	local teamCopy: { string } = {}
	for _, instId in state.EquippedTeam do
		table.insert(teamCopy, instId)
	end

	return {
		Units = unitsCopy,
		Items = itemsCopy,
		EquippedTeam = teamCopy,
		AvatarEquipment = {
			Weapon = state.AvatarEquipment.Weapon,
			Armor = state.AvatarEquipment.Armor,
			Relic = state.AvatarEquipment.Relic,
		},
		MaxUnitCapacity = state.MaxUnitCapacity,
		MaxItemCapacity = state.MaxItemCapacity,
	}
end

local function syncPlayer(player: Player): ()
	if player.Parent ~= Players then
		return
	end
	local state = Inventories[player.UserId]
	if not state then
		return
	end
	Remotes.Get().InventorySync:FireClient(player, buildSnapshot(state))
end

local function notifyInventoryChanged(player: Player): ()
	for _, listener in inventoryChangedListeners do
		listener(player)
	end
	syncPlayer(player)
end

-- Règle d'unicité stricte : déséquipe itemInstanceId de l'Avatar ET de tous les Alliés avant réassignation
local function detachItemEverywhere(state: PlayerInventoryState, itemInstanceId: string): boolean
	local removed = false

	if state.AvatarEquipment.Weapon == itemInstanceId then
		state.AvatarEquipment.Weapon = nil
		removed = true
	end

	if state.AvatarEquipment.Armor == itemInstanceId then
		state.AvatarEquipment.Armor = nil
		removed = true
	end

	if state.AvatarEquipment.Relic == itemInstanceId then
		state.AvatarEquipment.Relic = nil
		removed = true
	end

	for _, unit in state.Units do
		if unit.EquippedItemId == itemInstanceId then
			unit.EquippedItemId = nil
			removed = true
		end
	end

	return removed
end

local function createOwnedUnitInternal(state: PlayerInventoryState, unitId: string, autoEquip: boolean): OwnedUnit?
	if UnitsConfig.Allies[unitId] == nil then
		return nil
	end
	if #state.Units >= state.MaxUnitCapacity then
		return nil
	end

	state.NextUnitSeq += 1
	local created: OwnedUnit = {
		InstanceId = string.format("u_%d", state.NextUnitSeq),
		UnitId = unitId,
		Level = 1,
		EquippedItemId = nil,
	}
	table.insert(state.Units, created)

	if autoEquip and #state.EquippedTeam < MAX_TEAM_SIZE then
		table.insert(state.EquippedTeam, created.InstanceId)
	end

	return created
end

local function createOwnedItemInternal(state: PlayerInventoryState, itemId: string): OwnedItem?
	if ItemsConfig.Items[itemId] == nil then
		return nil
	end
	if #state.Items >= state.MaxItemCapacity then
		return nil
	end

	state.NextItemSeq += 1
	local created: OwnedItem = {
		InstanceId = string.format("i_%d", state.NextItemSeq),
		ItemId = itemId,
		Level = 1,
	}
	table.insert(state.Items, created)
	return created
end

local function initPlayer(player: Player): ()
	if player.Parent ~= Players then
		return
	end

	if Inventories[player.UserId] then
		syncPlayer(player)
		return
	end

	local state: PlayerInventoryState = {
		Units = {},
		Items = {},
		EquippedTeam = {},
		AvatarEquipment = {
			Weapon = nil,
			Armor = nil,
			Relic = nil,
		},
		MaxUnitCapacity = DEFAULT_MAX_UNIT_CAPACITY,
		MaxItemCapacity = DEFAULT_MAX_ITEM_CAPACITY,
		NextUnitSeq = 0,
		NextItemSeq = 0,
	}

	-- Dotation V0 de test immédiat (sans les œufs) : 2 unités auto-équipées + 3 items
	for _, unitId in STARTER_UNITS do
		createOwnedUnitInternal(state, unitId, true)
	end

	for _, itemId in STARTER_ITEMS do
		createOwnedItemInternal(state, itemId)
	end

	Inventories[player.UserId] = state
	notifyInventoryChanged(player)
end

local function cleanupPlayer(player: Player): ()
	Inventories[player.UserId] = nil
end

local function canAddUnit(player: Player): boolean
	local state = Inventories[player.UserId]
	if not state then
		return true
	end
	return #state.Units < state.MaxUnitCapacity
end

local function addUnit(player: Player, unitId: string, autoEquip: boolean?): OwnedUnit?
	if typeof(unitId) ~= "string" or UnitsConfig.Allies[unitId] == nil then
		return nil
	end

	initPlayer(player)
	local state = Inventories[player.UserId]
	if not state then
		return nil
	end

	local shouldEquip = if autoEquip == nil then (#state.EquippedTeam < MAX_TEAM_SIZE) else autoEquip
	local created = createOwnedUnitInternal(state, unitId, shouldEquip)
	if not created then
		return nil
	end

	notifyInventoryChanged(player)
	return {
		InstanceId = created.InstanceId,
		UnitId = created.UnitId,
		Level = created.Level,
		EquippedItemId = created.EquippedItemId,
	}
end

local function addItem(player: Player, itemId: string): OwnedItem?
	if typeof(itemId) ~= "string" or ItemsConfig.Items[itemId] == nil then
		return nil
	end

	initPlayer(player)
	local state = Inventories[player.UserId]
	if not state then
		return nil
	end

	local created = createOwnedItemInternal(state, itemId)
	if not created then
		return nil
	end

	notifyInventoryChanged(player)
	return {
		InstanceId = created.InstanceId,
		ItemId = created.ItemId,
		Level = created.Level,
	}
end

local function accumulateBonuses(target: StatBonuses, addition: StatBonuses): ()
	if addition.Damage ~= nil then
		target.Damage = (target.Damage or 0) + addition.Damage
	end
	if addition.AttackSpeed ~= nil then
		target.AttackSpeed = (target.AttackSpeed or 0) + addition.AttackSpeed
	end
	if addition.MaxHP ~= nil then
		target.MaxHP = (target.MaxHP or 0) + addition.MaxHP
	end
	if addition.ShardGain ~= nil then
		target.ShardGain = (target.ShardGain or 0) + addition.ShardGain
	end
	if addition.Luck ~= nil then
		target.Luck = (target.Luck or 0) + addition.Luck
	end
end

local function getAvatarEquipmentStats(player: Player): StatBonuses
	local totals: StatBonuses = {
		Damage = 0,
		AttackSpeed = 0,
		MaxHP = 0,
		ShardGain = 0,
		Luck = 0,
	}

	local state = Inventories[player.UserId]
	if not state then
		return totals
	end

	local equippedIds: { string } = {}
	if state.AvatarEquipment.Weapon ~= nil then
		table.insert(equippedIds, state.AvatarEquipment.Weapon)
	end
	if state.AvatarEquipment.Armor ~= nil then
		table.insert(equippedIds, state.AvatarEquipment.Armor)
	end
	if state.AvatarEquipment.Relic ~= nil then
		table.insert(equippedIds, state.AvatarEquipment.Relic)
	end

	for _, itemInstanceId in equippedIds do
		local owned = findOwnedItem(state, itemInstanceId)
		if owned then
			local itemDef = ItemsConfig.Items[owned.ItemId]
			if itemDef then
				accumulateBonuses(totals, itemDef.StatBonuses)
			end
		end
	end

	return totals
end

local function getAvatarWeaponPassive(player: Player): PassiveKey?
	local state = Inventories[player.UserId]
	if not state or state.AvatarEquipment.Weapon == nil then
		return nil
	end

	local owned = findOwnedItem(state, state.AvatarEquipment.Weapon)
	if not owned then
		return nil
	end

	local itemDef = ItemsConfig.Items[owned.ItemId]
	if not itemDef then
		return nil
	end

	return itemDef.Passive
end

local function buildEffectiveUnitStats(base: UnitStats, level: number, bonuses: StatBonuses): UnitStats
	local levelMultiplier = 1 + (math.max(0, level - 1) * 0.08)
	local bonusDamage = bonuses.Damage or 0
	local bonusMaxHp = bonuses.MaxHP or 0
	local bonusAttackSpeed = math.max(0, bonuses.AttackSpeed or 0)

	local effectiveMaxHp = math.max(1, math.round((base.MaxHP * levelMultiplier) + bonusMaxHp))
	local effectiveDamage = math.max(1, math.round((base.Damage * levelMultiplier) + bonusDamage))
	local effectiveCooldown = math.max(0.18, base.Cooldown / (1 + bonusAttackSpeed))

	return {
		Name = base.Name,
		Role = base.Role,
		MaxHP = effectiveMaxHp,
		Damage = effectiveDamage,
		Range = base.Range,
		Cooldown = effectiveCooldown,
		Speed = base.Speed,
		Color = base.Color,
		Size = base.Size,
		ShardReward = base.ShardReward,
		AoERadius = base.AoERadius,
		AoETelegraphDuration = base.AoETelegraphDuration,
	}
end

local function getEquippedUnits(player: Player): { EquippedUnitResolved }
	local resolved: { EquippedUnitResolved } = {}
	local state = Inventories[player.UserId]
	if not state then
		return resolved
	end

	for slotIndex = 1, math.min(MAX_TEAM_SIZE, #state.EquippedTeam) do
		local unitInstId = state.EquippedTeam[slotIndex]
		local ownedUnit = findOwnedUnit(state, unitInstId)
		if ownedUnit then
			local baseStats = UnitsConfig.Allies[ownedUnit.UnitId]
			if baseStats then
				local itemBonuses: StatBonuses = {}
				local equippedItemDefId: string? = nil
				local equippedItemName: string? = nil

				if ownedUnit.EquippedItemId ~= nil then
					local ownedItem = findOwnedItem(state, ownedUnit.EquippedItemId)
					if ownedItem then
						local itemDef = ItemsConfig.Items[ownedItem.ItemId]
						if itemDef then
							equippedItemDefId = itemDef.Id
							equippedItemName = itemDef.Name
							accumulateBonuses(itemBonuses, itemDef.StatBonuses)
						end
					end
				end

				local effectiveStats = buildEffectiveUnitStats(baseStats, ownedUnit.Level, itemBonuses)
				table.insert(resolved, {
					SlotIndex = #resolved + 1,
					InstanceId = ownedUnit.InstanceId,
					UnitId = ownedUnit.UnitId,
					Level = ownedUnit.Level,
					EquippedItemId = ownedUnit.EquippedItemId,
					EquippedItemDefId = equippedItemDefId,
					EquippedItemName = equippedItemName,
					BaseStats = baseStats,
					ItemBonuses = itemBonuses,
					EffectiveStats = effectiveStats,
				})
			end
		end
	end

	return resolved
end

local function getSnapshot(player: Player): PlayerInventorySnapshot?
	local state = Inventories[player.UserId]
	if not state then
		return nil
	end
	return buildSnapshot(state)
end

-- Handlers Réseau Sécurisés (RateLimit -> Forme/Types -> Possession -> Règle d'unicité)

local function handleEquipUnit(player: Player, ...: unknown): ()
	if not RateLimiter.Allow(player, "EquipUnit", 8, 5.0) then
		return
	end
	if select("#", ...) ~= 1 then
		RateLimiter.RecordViolation(player)
		return
	end

	local rawUnitId = select(1, ...)
	local unitInstanceId = Guard.AsString(rawUnitId, 64)
	if unitInstanceId == nil or unitInstanceId == "" then
		RateLimiter.RecordViolation(player)
		return
	end

	if player.Parent ~= Players then
		return
	end

	local state = Inventories[player.UserId]
	if not state then
		return
	end

	local ownedUnit = findOwnedUnit(state, unitInstanceId)
	if not ownedUnit then
		return
	end

	if table.find(state.EquippedTeam, unitInstanceId) ~= nil then
		return
	end

	if #state.EquippedTeam >= MAX_TEAM_SIZE then
		SessionService.SendHubNotification(
			player,
			string.format("Équipe complète (%d Alliés maximum) ! Déséquipez d'abord un allié.", MAX_TEAM_SIZE),
			Color3.fromRGB(255, 165, 85)
		)
		return
	end

	table.insert(state.EquippedTeam, unitInstanceId)
	notifyInventoryChanged(player)
end

local function handleUnequipUnit(player: Player, ...: unknown): ()
	if not RateLimiter.Allow(player, "UnequipUnit", 8, 5.0) then
		return
	end
	if select("#", ...) ~= 1 then
		RateLimiter.RecordViolation(player)
		return
	end

	local rawUnitId = select(1, ...)
	local unitInstanceId = Guard.AsString(rawUnitId, 64)
	if unitInstanceId == nil or unitInstanceId == "" then
		RateLimiter.RecordViolation(player)
		return
	end

	if player.Parent ~= Players then
		return
	end

	local state = Inventories[player.UserId]
	if not state then
		return
	end

	local idx = table.find(state.EquippedTeam, unitInstanceId)
	if not idx then
		return
	end

	table.remove(state.EquippedTeam, idx)
	notifyInventoryChanged(player)
end

local function handleEquipItemToAvatar(player: Player, ...: unknown): ()
	if not RateLimiter.Allow(player, "EquipItemToAvatar", 8, 5.0) then
		return
	end
	if select("#", ...) ~= 1 then
		RateLimiter.RecordViolation(player)
		return
	end

	local rawItemId = select(1, ...)
	local itemInstanceId = Guard.AsString(rawItemId, 64)
	if itemInstanceId == nil or itemInstanceId == "" then
		RateLimiter.RecordViolation(player)
		return
	end

	if player.Parent ~= Players then
		return
	end

	local state = Inventories[player.UserId]
	if not state then
		return
	end

	local ownedItem = findOwnedItem(state, itemInstanceId)
	if not ownedItem then
		return
	end

	local itemDef = ItemsConfig.Items[ownedItem.ItemId]
	if not itemDef then
		return
	end

	-- Détermine le slot cible avant de détacher pour préserver l'ergonomie Universal
	local targetSlot: "Weapon" | "Armor" | "Relic"
	if itemDef.SlotType == "Weapon" then
		targetSlot = "Weapon"
	elseif itemDef.SlotType == "Armor" then
		targetSlot = "Armor"
	elseif itemDef.SlotType == "Relic" then
		targetSlot = "Relic"
	else
		if state.AvatarEquipment.Weapon == nil then
			targetSlot = "Weapon"
		elseif state.AvatarEquipment.Armor == nil then
			targetSlot = "Armor"
		elseif state.AvatarEquipment.Relic == nil then
			targetSlot = "Relic"
		else
			targetSlot = "Relic"
		end
	end

	detachItemEverywhere(state, itemInstanceId)

	if targetSlot == "Weapon" then
		state.AvatarEquipment.Weapon = itemInstanceId
		if itemDef.Passive ~= nil then
			SessionService.InvokeSwitchPassiveForPlayer(player, itemDef.Passive)
		end
	elseif targetSlot == "Armor" then
		state.AvatarEquipment.Armor = itemInstanceId
	else
		state.AvatarEquipment.Relic = itemInstanceId
	end

	notifyInventoryChanged(player)
end

local function handleUnequipItemFromAvatar(player: Player, ...: unknown): ()
	if not RateLimiter.Allow(player, "UnequipItemFromAvatar", 8, 5.0) then
		return
	end
	if select("#", ...) ~= 1 then
		RateLimiter.RecordViolation(player)
		return
	end

	local rawItemId = select(1, ...)
	local itemInstanceId = Guard.AsString(rawItemId, 64)
	if itemInstanceId == nil or itemInstanceId == "" then
		RateLimiter.RecordViolation(player)
		return
	end

	if player.Parent ~= Players then
		return
	end

	local state = Inventories[player.UserId]
	if not state then
		return
	end

	local changed = false
	if state.AvatarEquipment.Weapon == itemInstanceId then
		state.AvatarEquipment.Weapon = nil
		changed = true
	end
	if state.AvatarEquipment.Armor == itemInstanceId then
		state.AvatarEquipment.Armor = nil
		changed = true
	end
	if state.AvatarEquipment.Relic == itemInstanceId then
		state.AvatarEquipment.Relic = nil
		changed = true
	end

	if changed then
		notifyInventoryChanged(player)
	end
end

local function handleEquipItemToUnit(player: Player, ...: unknown): ()
	if not RateLimiter.Allow(player, "EquipItemToUnit", 8, 5.0) then
		return
	end

	local argCount = select("#", ...)
	if argCount < 1 or argCount > 2 then
		RateLimiter.RecordViolation(player)
		return
	end

	local rawUnitId = select(1, ...)
	local unitInstanceId = Guard.AsString(rawUnitId, 64)
	if unitInstanceId == nil or unitInstanceId == "" then
		RateLimiter.RecordViolation(player)
		return
	end

	local itemInstanceId: string? = nil
	if argCount == 2 then
		local rawItemId = select(2, ...)
		if rawItemId ~= nil then
			local parsedItem = Guard.AsString(rawItemId, 64)
			if parsedItem == nil then
				RateLimiter.RecordViolation(player)
				return
			end
			if parsedItem ~= "" then
				itemInstanceId = parsedItem
			end
		end
	end

	if player.Parent ~= Players then
		return
	end

	local state = Inventories[player.UserId]
	if not state then
		return
	end

	local ownedUnit = findOwnedUnit(state, unitInstanceId)
	if not ownedUnit then
		return
	end

	if itemInstanceId == nil then
		if ownedUnit.EquippedItemId ~= nil then
			ownedUnit.EquippedItemId = nil
			notifyInventoryChanged(player)
		end
		return
	end

	local ownedItem = findOwnedItem(state, itemInstanceId)
	if not ownedItem or ItemsConfig.Items[ownedItem.ItemId] == nil then
		return
	end

	detachItemEverywhere(state, itemInstanceId)
	ownedUnit.EquippedItemId = itemInstanceId
	notifyInventoryChanged(player)
end

local function handleUnequipItemFromUnit(player: Player, ...: unknown): ()
	if not RateLimiter.Allow(player, "UnequipItemFromUnit", 8, 5.0) then
		return
	end

	local argCount = select("#", ...)
	if argCount < 1 or argCount > 2 then
		RateLimiter.RecordViolation(player)
		return
	end

	local rawUnitId = select(1, ...)
	local unitInstanceId = Guard.AsString(rawUnitId, 64)
	if unitInstanceId == nil or unitInstanceId == "" then
		RateLimiter.RecordViolation(player)
		return
	end

	local expectedItemId: string? = nil
	if argCount == 2 then
		local rawItemId = select(2, ...)
		if rawItemId ~= nil then
			local parsedItem = Guard.AsString(rawItemId, 64)
			if parsedItem == nil then
				RateLimiter.RecordViolation(player)
				return
			end
			if parsedItem ~= "" then
				expectedItemId = parsedItem
			end
		end
	end

	if player.Parent ~= Players then
		return
	end

	local state = Inventories[player.UserId]
	if not state then
		return
	end

	local ownedUnit = findOwnedUnit(state, unitInstanceId)
	if not ownedUnit or ownedUnit.EquippedItemId == nil then
		return
	end

	if expectedItemId ~= nil and ownedUnit.EquippedItemId ~= expectedItemId then
		return
	end

	ownedUnit.EquippedItemId = nil
	notifyInventoryChanged(player)
end

local function registerInventoryChangedListener(listener: InventoryChangedListener): () -> ()
	table.insert(inventoryChangedListeners, listener)
	return function()
		local idx = table.find(inventoryChangedListeners, listener)
		if idx then
			table.remove(inventoryChangedListeners, idx)
		end
	end
end

local function init(): ()
	-- État en mémoire prêt de façon synchrone sans yield
end

local function start(): ()
	local remotes = Remotes.Get()
	serverTrove:Add(remotes.EquipUnit.OnServerEvent:Connect(handleEquipUnit))
	serverTrove:Add(remotes.UnequipUnit.OnServerEvent:Connect(handleUnequipUnit))
	serverTrove:Add(remotes.EquipItemToAvatar.OnServerEvent:Connect(handleEquipItemToAvatar))
	serverTrove:Add(remotes.UnequipItemFromAvatar.OnServerEvent:Connect(handleUnequipItemFromAvatar))
	serverTrove:Add(remotes.EquipItemToUnit.OnServerEvent:Connect(handleEquipItemToUnit))
	serverTrove:Add(remotes.UnequipItemFromUnit.OnServerEvent:Connect(handleUnequipItemFromUnit))
end

local InventoryService = table.freeze({
	Init = init,
	Start = start,
	InitPlayer = initPlayer,
	OnPlayerAdded = initPlayer,
	CleanupPlayer = cleanupPlayer,
	CanAddUnit = canAddUnit,
	AddUnit = addUnit,
	AddItem = addItem,
	GetEquippedUnits = getEquippedUnits,
	GetAvatarEquipmentStats = getAvatarEquipmentStats,
	GetAvatarWeaponPassive = getAvatarWeaponPassive,
	GetSnapshot = getSnapshot,
	SyncPlayer = syncPlayer,
	RegisterInventoryChangedListener = registerInventoryChangedListener,
})

return InventoryService
