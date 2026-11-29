--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)

export type PassiveKey = Types.PassiveKey
export type UnitStats = Types.UnitStats

export type ItemSlotType = "Weapon" | "Armor" | "Relic" | "Universal"

export type ItemRarity = "Common" | "Rare" | "Epic" | "Legendary"

export type UpgradeId = "Luck" | "Damage" | "MaxHP" | "ShardGain"

export type StatBonuses = {
	Damage: number?,
	AttackSpeed: number?,
	MaxHP: number?,
	ShardGain: number?,
	Luck: number?,
}

export type ItemDefinition = {
	Id: string,
	Name: string,
	Description: string,
	SlotType: ItemSlotType,
	Rarity: ItemRarity,
	Passive: PassiveKey?,
	Color: Color3,
	StatBonuses: StatBonuses,
}

export type OwnedUnit = {
	InstanceId: string,
	UnitId: string,
	Level: number,
	EquippedItemId: string?,
}

export type OwnedItem = {
	InstanceId: string,
	ItemId: string,
	Level: number,
}

export type AvatarEquipment = {
	Weapon: string?,
	Armor: string?,
	Relic: string?,
}

export type PlayerInventorySnapshot = {
	Units: { OwnedUnit },
	Items: { OwnedItem },
	EquippedTeam: { string },
	AvatarEquipment: AvatarEquipment,
	MaxUnitCapacity: number,
	MaxItemCapacity: number,
}

export type EquippedUnitResolved = {
	SlotIndex: number,
	InstanceId: string,
	UnitId: string,
	Level: number,
	EquippedItemId: string?,
	EquippedItemDefId: string?,
	EquippedItemName: string?,
	BaseStats: UnitStats,
	ItemBonuses: StatBonuses,
	EffectiveStats: UnitStats,
}

export type UpgradeDefinition = {
	Id: UpgradeId,
	Name: string,
	Description: string,
	MaxLevel: number,
	BaseCost: number,
	CostStep: number,
	BonusPerLevel: number,
	AccentColor: Color3,
}

export type UpgradeSyncPayload = {
	Levels: { [string]: number },
	NextCosts: { [string]: number },
	MaxLevels: { [string]: number },
	Shards: number,
}

local InventoryTypes = table.freeze({})

return InventoryTypes
