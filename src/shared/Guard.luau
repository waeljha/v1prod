--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)
local InventoryTypes = require(ReplicatedStorage.Shared.InventoryTypes)

type PassiveKey = Types.PassiveKey
type TowerId = Types.TowerId
type PlayerStatsPayload = Types.PlayerStatsPayload
type SummonAllyResponse = Types.SummonAllyResponse
type LightningSegment = Types.LightningSegment
type TeleportMenuPayload = Types.TeleportMenuPayload
type HubNotificationPayload = Types.HubNotificationPayload
type EnemyTelegraphPayload = Types.EnemyTelegraphPayload
type DpsDummyUpdatePayload = Types.DpsDummyUpdatePayload
type UpgradeId = InventoryTypes.UpgradeId
type OwnedUnit = InventoryTypes.OwnedUnit
type OwnedItem = InventoryTypes.OwnedItem
type AvatarEquipment = InventoryTypes.AvatarEquipment
type PlayerInventorySnapshot = InventoryTypes.PlayerInventorySnapshot
type UpgradeSyncPayload = InventoryTypes.UpgradeSyncPayload

type UnknownDict = { [string]: unknown }
type UnknownArray = { [number]: unknown }

local MAX_ARRAY_SEGMENTS = 16
local MAX_UNLOCKED_TOWERS_KEYS = 8
local MAX_INVENTORY_ENTRIES = 128
local MAX_EQUIPPED_TEAM = 3
local MAX_UPGRADE_KEYS = 8

local function isFinite(x: number): boolean
	return x == x and x ~= math.huge and x ~= -math.huge
end

local function isFiniteVector3(v: Vector3): boolean
	return isFinite(v.X) and isFinite(v.Y) and isFinite(v.Z)
end

local function asFiniteNumber(raw: unknown): number?
	if typeof(raw) ~= "number" then
		return nil
	end
	if not isFinite(raw) then
		return nil
	end
	return raw
end

local function asNumberInRange(raw: unknown, minVal: number, maxVal: number): number?
	local n = asFiniteNumber(raw)
	if n == nil or n < minVal or n > maxVal then
		return nil
	end
	return n
end

local function asIntegerInRange(raw: unknown, minVal: number, maxVal: number): number?
	local n = asNumberInRange(raw, minVal, maxVal)
	if n == nil or math.floor(n) ~= n then
		return nil
	end
	return n
end

local function asString(raw: unknown, maxBytes: number): string?
	if typeof(raw) ~= "string" then
		return nil
	end
	if #raw > maxBytes or utf8.len(raw) == nil then
		return nil
	end
	return raw
end

local function asPassiveKey(raw: unknown): PassiveKey?
	if raw == "Ombres" then
		return "Ombres"
	elseif raw == "Tonnerre" then
		return "Tonnerre"
	end
	return nil
end

local function asTowerId(raw: unknown): TowerId?
	if raw == "Tour1" then
		return "Tour1"
	elseif raw == "Tour2" then
		return "Tour2"
	elseif raw == "Tour3" then
		return "Tour3"
	elseif raw == "Tour4" then
		return "Tour4"
	end
	return nil
end

local function asDict(raw: unknown): UnknownDict?
	if typeof(raw) ~= "table" then
		return nil
	end
	return (raw :: unknown) :: UnknownDict
end

local function asPlayerStatsPayload(raw: unknown): PlayerStatsPayload?
	local tbl = asDict(raw)
	if not tbl then
		return nil
	end

	local sessionId = asString(tbl.SessionId, 64)
	local hp = asNumberInRange(tbl.HP, 0, 1000000)
	local maxHp = asNumberInRange(tbl.MaxHP, 1, 1000000)
	local shards = asIntegerInRange(tbl.Shards, 0, 1000000000)
	local currentTowerId = asString(tbl.CurrentTowerId, 32)
	local currentFloor = asIntegerInRange(tbl.CurrentFloor, 0, 10000)
	local inAfkZone = tbl.InAfkZone
	local equippedPassive = asPassiveKey(tbl.EquippedPassive)
	local attackSpeedBonus = asNumberInRange(tbl.AttackSpeedBonus, 0, 5)
	local rawUnlocked = asDict(tbl.UnlockedFloors)

	if
		sessionId == nil
		or hp == nil
		or maxHp == nil
		or shards == nil
		or currentTowerId == nil
		or currentFloor == nil
		or typeof(inAfkZone) ~= "boolean"
		or equippedPassive == nil
		or attackSpeedBonus == nil
		or rawUnlocked == nil
	then
		return nil
	end

	local unlockedFloors: { [string]: number } = {}
	local count = 0
	for k, v in rawUnlocked do
		count += 1
		if count > MAX_UNLOCKED_TOWERS_KEYS then
			break
		end
		local floorNum = asIntegerInRange(v, 1, 10000)
		if #k <= 32 and floorNum ~= nil then
			unlockedFloors[k] = floorNum
		end
	end

	return {
		SessionId = sessionId,
		HP = hp,
		MaxHP = maxHp,
		Shards = shards,
		CurrentTowerId = currentTowerId,
		CurrentFloor = currentFloor,
		InAfkZone = inAfkZone,
		EquippedPassive = equippedPassive,
		AttackSpeedBonus = attackSpeedBonus,
		UnlockedFloors = unlockedFloors,
	}
end

local function asSummonAllyResponse(raw: unknown): SummonAllyResponse?
	local tbl = asDict(raw)
	if not tbl then
		return nil
	end

	local success = tbl.Success
	local message = asString(tbl.Message, 256)
	local shards = asIntegerInRange(tbl.Shards, 0, 1000000000)
	if typeof(success) ~= "boolean" or message == nil or shards == nil then
		return nil
	end

	local summonedKey: string? = nil
	if tbl.SummonedKey ~= nil then
		summonedKey = asString(tbl.SummonedKey, 64)
	end

	local equippedAllies: { [number]: string? } = {}
	if typeof(tbl.EquippedAllies) == "table" then
		local arr = (tbl.EquippedAllies :: unknown) :: UnknownArray
		for slotIdx = 1, 3 do
			local slotVal = arr[slotIdx]
			if typeof(slotVal) == "string" and #slotVal > 0 and #slotVal <= 64 then
				equippedAllies[slotIdx] = slotVal
			end
		end
	end

	return {
		Success = success,
		Message = message,
		SummonedKey = summonedKey,
		Shards = shards,
		EquippedAllies = equippedAllies,
	}
end

local function asTeleportMenuPayload(raw: unknown): TeleportMenuPayload?
	local tbl = asDict(raw)
	if not tbl then
		return nil
	end

	local towerId = asTowerId(tbl.TowerId)
	local displayName = asString(tbl.DisplayName, 128)
	local floorCount = asIntegerInRange(tbl.FloorCount, 1, 100)
	local isEndless = tbl.IsEndless
	local unlockedFloor = asIntegerInRange(tbl.UnlockedFloor, 1, 100)
	local currentTowerId = asString(tbl.CurrentTowerId, 32)
	local currentFloor = asIntegerInRange(tbl.CurrentFloor, 0, 10000)

	if
		towerId == nil
		or displayName == nil
		or floorCount == nil
		or typeof(isEndless) ~= "boolean"
		or unlockedFloor == nil
		or currentTowerId == nil
		or currentFloor == nil
	then
		return nil
	end

	return {
		TowerId = towerId,
		DisplayName = displayName,
		FloorCount = floorCount,
		IsEndless = isEndless,
		UnlockedFloor = unlockedFloor,
		CurrentTowerId = currentTowerId,
		CurrentFloor = currentFloor,
	}
end

local function asHubNotificationPayload(raw: unknown): HubNotificationPayload?
	local tbl = asDict(raw)
	if not tbl then
		return nil
	end

	local message = asString(tbl.Message, 256)
	if message == nil then
		return nil
	end

	local color: Color3? = nil
	if typeof(tbl.Color) == "Color3" then
		color = tbl.Color
	end

	return {
		Message = message,
		Color = color,
	}
end

local function asEnemyTelegraphPayload(raw: unknown): EnemyTelegraphPayload?
	local tbl = asDict(raw)
	if not tbl then
		return nil
	end

	local rawPart = tbl.MobPart
	local duration = asNumberInRange(tbl.Duration, 0.02, 15)
	local baseColor = tbl.BaseColor

	if
		typeof(rawPart) ~= "Instance"
		or not rawPart:IsA("BasePart")
		or duration == nil
		or typeof(baseColor) ~= "Color3"
	then
		return nil
	end

	return {
		MobPart = rawPart,
		Duration = duration,
		BaseColor = baseColor,
	}
end

local function asLightningSegments(raw: unknown): { LightningSegment }?
	if typeof(raw) ~= "table" then
		return nil
	end

	local arr = (raw :: unknown) :: UnknownArray
	local segments: { LightningSegment } = {}

	for idx = 1, MAX_ARRAY_SEGMENTS do
		local entry = arr[idx]
		if entry == nil then
			break
		end
		local segTbl = asDict(entry)
		if segTbl and typeof(segTbl.From) == "Vector3" and typeof(segTbl.To) == "Vector3" then
			if isFiniteVector3(segTbl.From) and isFiniteVector3(segTbl.To) then
				table.insert(segments, {
					From = segTbl.From,
					To = segTbl.To,
				})
			end
		end
	end

	if #segments == 0 then
		return nil
	end
	return segments
end

local function asDpsDummyUpdatePayload(raw: unknown): DpsDummyUpdatePayload?
	local tbl = asDict(raw)
	if not tbl then
		return nil
	end

	local dps = asNumberInRange(tbl.Dps, 0, 100000000)
	local lastHit = asNumberInRange(tbl.LastHit, 0, 100000000)
	local flash = tbl.Flash
	if dps == nil or lastHit == nil or typeof(flash) ~= "boolean" then
		return nil
	end

	return {
		Dps = dps,
		LastHit = lastHit,
		Flash = flash,
	}
end

local function asUpgradeId(raw: unknown): UpgradeId?
	if raw == "Luck" then
		return "Luck"
	elseif raw == "Damage" then
		return "Damage"
	elseif raw == "MaxHP" then
		return "MaxHP"
	elseif raw == "ShardGain" then
		return "ShardGain"
	end
	return nil
end

local function asPlayerInventorySnapshot(raw: unknown): PlayerInventorySnapshot?
	local tbl = asDict(raw)
	if not tbl then
		return nil
	end

	local maxUnitCap = asIntegerInRange(tbl.MaxUnitCapacity, 1, 500)
	local maxItemCap = asIntegerInRange(tbl.MaxItemCapacity, 1, 500)
	local rawUnits = tbl.Units
	local rawItems = tbl.Items
	local rawTeam = tbl.EquippedTeam
	local rawAvatar = asDict(tbl.AvatarEquipment)

	if
		maxUnitCap == nil
		or maxItemCap == nil
		or typeof(rawUnits) ~= "table"
		or typeof(rawItems) ~= "table"
		or typeof(rawTeam) ~= "table"
		or rawAvatar == nil
	then
		return nil
	end

	local unitsArr = (rawUnits :: unknown) :: UnknownArray
	local units: { OwnedUnit } = {}
	for idx = 1, MAX_INVENTORY_ENTRIES do
		local entry = unitsArr[idx]
		if entry == nil then
			break
		end
		local uTbl = asDict(entry)
		if uTbl then
			local instId = asString(uTbl.InstanceId, 64)
			local unitId = asString(uTbl.UnitId, 64)
			local level = asIntegerInRange(uTbl.Level, 1, 999)
			local eqItemId: string? = nil
			if uTbl.EquippedItemId ~= nil then
				local parsedEq = asString(uTbl.EquippedItemId, 64)
				if parsedEq ~= nil and parsedEq ~= "" then
					eqItemId = parsedEq
				end
			end
			if instId ~= nil and instId ~= "" and unitId ~= nil and unitId ~= "" and level ~= nil then
				table.insert(units, {
					InstanceId = instId,
					UnitId = unitId,
					Level = level,
					EquippedItemId = eqItemId,
				})
			end
		end
	end

	local itemsArr = (rawItems :: unknown) :: UnknownArray
	local items: { OwnedItem } = {}
	for idx = 1, MAX_INVENTORY_ENTRIES do
		local entry = itemsArr[idx]
		if entry == nil then
			break
		end
		local iTbl = asDict(entry)
		if iTbl then
			local instId = asString(iTbl.InstanceId, 64)
			local itemId = asString(iTbl.ItemId, 64)
			local level = asIntegerInRange(iTbl.Level, 1, 999)
			if instId ~= nil and instId ~= "" and itemId ~= nil and itemId ~= "" and level ~= nil then
				table.insert(items, {
					InstanceId = instId,
					ItemId = itemId,
					Level = level,
				})
			end
		end
	end

	local teamArr = (rawTeam :: unknown) :: UnknownArray
	local equippedTeam: { string } = {}
	for idx = 1, MAX_EQUIPPED_TEAM do
		local entry = teamArr[idx]
		if entry == nil then
			break
		end
		local instId = asString(entry, 64)
		if instId ~= nil and instId ~= "" then
			table.insert(equippedTeam, instId)
		end
	end

	local weaponId: string? = nil
	if rawAvatar.Weapon ~= nil then
		local parsedWeapon = asString(rawAvatar.Weapon, 64)
		if parsedWeapon ~= nil and parsedWeapon ~= "" then
			weaponId = parsedWeapon
		end
	end

	local armorId: string? = nil
	if rawAvatar.Armor ~= nil then
		local parsedArmor = asString(rawAvatar.Armor, 64)
		if parsedArmor ~= nil and parsedArmor ~= "" then
			armorId = parsedArmor
		end
	end

	local relicId: string? = nil
	if rawAvatar.Relic ~= nil then
		local parsedRelic = asString(rawAvatar.Relic, 64)
		if parsedRelic ~= nil and parsedRelic ~= "" then
			relicId = parsedRelic
		end
	end

	local avatarEquipment: AvatarEquipment = {
		Weapon = weaponId,
		Armor = armorId,
		Relic = relicId,
	}

	return {
		Units = units,
		Items = items,
		EquippedTeam = equippedTeam,
		AvatarEquipment = avatarEquipment,
		MaxUnitCapacity = maxUnitCap,
		MaxItemCapacity = maxItemCap,
	}
end

local function parseUpgradeNumberMap(raw: unknown, minVal: number, maxVal: number): { [string]: number }?
	local tbl = asDict(raw)
	if not tbl then
		return nil
	end

	local out: { [string]: number } = {}
	local count = 0
	for k, v in tbl do
		count += 1
		if count > MAX_UPGRADE_KEYS then
			break
		end
		if asUpgradeId(k) ~= nil then
			local num = asIntegerInRange(v, minVal, maxVal)
			if num ~= nil then
				out[k] = num
			end
		end
	end
	return out
end

local function asUpgradeSyncPayload(raw: unknown): UpgradeSyncPayload?
	local tbl = asDict(raw)
	if not tbl then
		return nil
	end

	local levels = parseUpgradeNumberMap(tbl.Levels, 0, 1000)
	local nextCosts = parseUpgradeNumberMap(tbl.NextCosts, 0, 1000000000)
	local maxLevels = parseUpgradeNumberMap(tbl.MaxLevels, 1, 1000)
	local shards = asIntegerInRange(tbl.Shards, 0, 1000000000)

	if levels == nil or nextCosts == nil or maxLevels == nil or shards == nil then
		return nil
	end

	return {
		Levels = levels,
		NextCosts = nextCosts,
		MaxLevels = maxLevels,
		Shards = shards,
	}
end

local Guard = table.freeze({
	IsFinite = isFinite,
	IsFiniteVector3 = isFiniteVector3,
	AsFiniteNumber = asFiniteNumber,
	AsNumberInRange = asNumberInRange,
	AsIntegerInRange = asIntegerInRange,
	AsString = asString,
	AsPassiveKey = asPassiveKey,
	AsTowerId = asTowerId,
	AsUpgradeId = asUpgradeId,
	AsPlayerStatsPayload = asPlayerStatsPayload,
	AsSummonAllyResponse = asSummonAllyResponse,
	AsTeleportMenuPayload = asTeleportMenuPayload,
	AsHubNotificationPayload = asHubNotificationPayload,
	AsEnemyTelegraphPayload = asEnemyTelegraphPayload,
	AsLightningSegments = asLightningSegments,
	AsDpsDummyUpdatePayload = asDpsDummyUpdatePayload,
	AsPlayerInventorySnapshot = asPlayerInventorySnapshot,
	AsUpgradeSyncPayload = asUpgradeSyncPayload,
})

return Guard
