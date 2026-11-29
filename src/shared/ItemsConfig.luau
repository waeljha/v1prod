--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local InventoryTypes = require(ReplicatedStorage.Shared.InventoryTypes)

export type ItemSlotType = InventoryTypes.ItemSlotType
export type ItemRarity = InventoryTypes.ItemRarity
export type StatBonuses = InventoryTypes.StatBonuses
export type ItemDefinition = InventoryTypes.ItemDefinition
export type UpgradeId = InventoryTypes.UpgradeId
export type UpgradeDefinition = InventoryTypes.UpgradeDefinition

local ITEM_ORDER: { string } = table.freeze({
	"ShadowBlade",
	"ThunderDagger",
	"ShadowArmor",
	"VitalCore",
	"GreedCharm",
	"HunterSigil",
})

local Items: { [string]: ItemDefinition } = {
	ShadowBlade = table.freeze({
		Id = "ShadowBlade",
		Name = "Lame d'Ombre",
		Description = "Arme maudite (+12 Dégâts, active le Passif Ombres sur l'Avatar).",
		SlotType = "Weapon" :: ItemSlotType,
		Rarity = "Epic" :: ItemRarity,
		Passive = "Ombres" :: "Ombres",
		Color = Color3.fromRGB(165, 110, 255),
		StatBonuses = table.freeze({
			Damage = 12,
		}),
	}),
	ThunderDagger = table.freeze({
		Id = "ThunderDagger",
		Name = "Dague Foudroyante",
		Description = "Lame rapide (+6 Dégâts, +25% Vit. d'Attaque, Passif Tonnerre sur l'Avatar).",
		SlotType = "Weapon" :: ItemSlotType,
		Rarity = "Epic" :: ItemRarity,
		Passive = "Tonnerre" :: "Tonnerre",
		Color = Color3.fromRGB(255, 215, 65),
		StatBonuses = table.freeze({
			Damage = 6,
			AttackSpeed = 0.25,
		}),
	}),
	ShadowArmor = table.freeze({
		Id = "ShadowArmor",
		Name = "Armure du Monarque",
		Description = "Plastron d'ombre (+80 PV Max, +8 Dégâts).",
		SlotType = "Armor" :: ItemSlotType,
		Rarity = "Legendary" :: ItemRarity,
		Passive = nil,
		Color = Color3.fromRGB(255, 185, 45),
		StatBonuses = table.freeze({
			MaxHP = 80,
			Damage = 8,
		}),
	}),
	VitalCore = table.freeze({
		Id = "VitalCore",
		Name = "Coeur Vital",
		Description = "Relique cristalline (+50 PV Max).",
		SlotType = "Relic" :: ItemSlotType,
		Rarity = "Rare" :: ItemRarity,
		Passive = nil,
		Color = Color3.fromRGB(95, 235, 145),
		StatBonuses = table.freeze({
			MaxHP = 50,
		}),
	}),
	GreedCharm = table.freeze({
		Id = "GreedCharm",
		Name = "Charme d'Avidité",
		Description = "Relique d'extraction (+30% Gain d'Éclats).",
		SlotType = "Relic" :: ItemSlotType,
		Rarity = "Rare" :: ItemRarity,
		Passive = nil,
		Color = Color3.fromRGB(255, 175, 75),
		StatBonuses = table.freeze({
			ShardGain = 0.30,
		}),
	}),
	HunterSigil = table.freeze({
		Id = "HunterSigil",
		Name = "Sceau du Chasseur",
		Description = "Emblème universel (+8 Dégâts, +10% Chance).",
		SlotType = "Universal" :: ItemSlotType,
		Rarity = "Common" :: ItemRarity,
		Passive = nil,
		Color = Color3.fromRGB(125, 185, 255),
		StatBonuses = table.freeze({
			Damage = 8,
			Luck = 0.10,
		}),
	}),
}

local UPGRADE_ORDER: { UpgradeId } = table.freeze({
	"Damage",
	"MaxHP",
	"ShardGain",
	"Luck",
} :: { UpgradeId })

local Upgrades: { [string]: UpgradeDefinition } = {
	Damage = table.freeze({
		Id = "Damage" :: UpgradeId,
		Name = "Puissance d'Attaque",
		Description = "+5 Dégâts du joueur par niveau",
		MaxLevel = 25,
		BaseCost = 20,
		CostStep = 15,
		BonusPerLevel = 5,
		AccentColor = Color3.fromRGB(255, 105, 105),
	}),
	MaxHP = table.freeze({
		Id = "MaxHP" :: UpgradeId,
		Name = "Vitalité Maximale",
		Description = "+20 PV Max du joueur par niveau",
		MaxLevel = 25,
		BaseCost = 20,
		CostStep = 15,
		BonusPerLevel = 20,
		AccentColor = Color3.fromRGB(95, 235, 145),
	}),
	ShardGain = table.freeze({
		Id = "ShardGain" :: UpgradeId,
		Name = "Moisson d'Éclats",
		Description = "+10% Gain d'Éclats par niveau",
		MaxLevel = 20,
		BaseCost = 25,
		CostStep = 20,
		BonusPerLevel = 0.10,
		AccentColor = Color3.fromRGB(195, 135, 255),
	}),
	Luck = table.freeze({
		Id = "Luck" :: UpgradeId,
		Name = "Chance d'Extraction",
		Description = "+5% Chance d'invocation par niveau",
		MaxLevel = 20,
		BaseCost = 30,
		CostStep = 25,
		BonusPerLevel = 0.05,
		AccentColor = Color3.fromRGB(255, 215, 75),
	}),
}

local RARITY_COLORS: { [ItemRarity]: Color3 } = table.freeze({
	Common = Color3.fromRGB(175, 185, 205),
	Rare = Color3.fromRGB(85, 175, 255),
	Epic = Color3.fromRGB(185, 115, 255),
	Legendary = Color3.fromRGB(255, 195, 65),
})

local function computeUpgradeCost(def: UpgradeDefinition, currentLevel: number): number
	local clampedLevel = math.max(0, math.floor(currentLevel))
	return def.BaseCost + (clampedLevel * def.CostStep)
end

local function formatStatBonuses(bonuses: StatBonuses): string
	local parts: { string } = {}
	if bonuses.Damage ~= nil and bonuses.Damage ~= 0 then
		table.insert(parts, string.format("+%d ATQ", math.round(bonuses.Damage)))
	end
	if bonuses.AttackSpeed ~= nil and bonuses.AttackSpeed ~= 0 then
		table.insert(parts, string.format("+%d%% Vit.ATQ", math.round(bonuses.AttackSpeed * 100)))
	end
	if bonuses.MaxHP ~= nil and bonuses.MaxHP ~= 0 then
		table.insert(parts, string.format("+%d PV", math.round(bonuses.MaxHP)))
	end
	if bonuses.ShardGain ~= nil and bonuses.ShardGain ~= 0 then
		table.insert(parts, string.format("+%d%% Éclats", math.round(bonuses.ShardGain * 100)))
	end
	if bonuses.Luck ~= nil and bonuses.Luck ~= 0 then
		table.insert(parts, string.format("+%d%% Chance", math.round(bonuses.Luck * 100)))
	end
	if #parts == 0 then
		return "Aucun bonus"
	end
	return table.concat(parts, " • ")
end

-- Validation stricte au démarrage
local itemCount = 0
for key, item in Items do
	itemCount += 1
	assert(item.Id == key, string.format("[ItemsConfig] Id incohérent pour %s", key))
	assert(item.Name ~= "", string.format("[ItemsConfig] Nom vide pour %s", key))
	assert(
		item.SlotType == "Weapon"
			or item.SlotType == "Armor"
			or item.SlotType == "Relic"
			or item.SlotType == "Universal",
		string.format("[ItemsConfig] SlotType invalide pour %s", key)
	)
	assert(
		item.Rarity == "Common" or item.Rarity == "Rare" or item.Rarity == "Epic" or item.Rarity == "Legendary",
		string.format("[ItemsConfig] Rarity invalide pour %s", key)
	)
end
assert(itemCount >= 4, "[ItemsConfig] Au moins 4 items V0 sont requis")

local upgradeCount = 0
for key, upg in Upgrades do
	upgradeCount += 1
	assert(upg.Id == key, string.format("[ItemsConfig] Upgrade Id incohérent pour %s", key))
	assert(upg.MaxLevel >= 1, string.format("[ItemsConfig] MaxLevel invalide pour %s", key))
	assert(upg.BaseCost > 0 and upg.CostStep >= 0, string.format("[ItemsConfig] Coût invalide pour %s", key))
	assert(upg.BonusPerLevel > 0, string.format("[ItemsConfig] BonusPerLevel invalide pour %s", key))
end
assert(upgradeCount == 4, "[ItemsConfig] Les 4 upgrades linéaires sont requis")

table.freeze(Items)
table.freeze(Upgrades)

local ItemsConfig = table.freeze({
	Items = Items,
	ItemOrder = ITEM_ORDER,
	Upgrades = Upgrades,
	UpgradeOrder = UPGRADE_ORDER,
	RarityColors = RARITY_COLORS,
	ComputeUpgradeCost = computeUpgradeCost,
	FormatStatBonuses = formatStatBonuses,
})

return ItemsConfig
