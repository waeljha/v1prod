--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)

export type UnitRole = Types.UnitRole
export type PassiveKey = Types.PassiveKey
export type UnitStats = Types.UnitStats
export type OmbresPassiveConfig = Types.OmbresPassiveConfig
export type TonnerrePassiveConfig = Types.TonnerrePassiveConfig
export type AvatarPassivesMap = Types.AvatarPassivesMap
export type CombatConstantsConfig = Types.CombatConstantsConfig

local Enemies: { [string]: UnitStats } = {
	Gobelin = table.freeze({
		Name = "Gobelin",
		Role = "DPS" :: UnitRole,
		MaxHP = 60,
		Damage = 8,
		Range = 4,
		Cooldown = 1.0,
		Speed = 16,
		Color = BrickColor.new("Bright green"),
		Size = Vector3.new(2.5, 3.5, 2.5),
		ShardReward = 10,
	}),
	GardeOmbre = table.freeze({
		Name = "Garde d'Ombre",
		Role = "Tank" :: UnitRole,
		MaxHP = 180,
		Damage = 15,
		Range = 5,
		Cooldown = 1.4,
		Speed = 11,
		Color = BrickColor.new("Dark indigo"),
		Size = Vector3.new(3.5, 5, 3.5),
		ShardReward = 12,
	}),
	SpectreMaudit = table.freeze({
		Name = "Spectre Maudit",
		Role = "DPS" :: UnitRole,
		MaxHP = 140,
		Damage = 18,
		Range = 6,
		Cooldown = 1.1,
		Speed = 17,
		Color = BrickColor.new("Royal purple"),
		Size = Vector3.new(2.8, 4.4, 2.8),
		ShardReward = 15,
	}),
	BossChevalier = table.freeze({
		Name = "Boss Chevalier",
		Role = "Tank" :: UnitRole,
		MaxHP = 650,
		Damage = 28,
		Range = 7,
		Cooldown = 1.8,
		Speed = 9,
		Color = BrickColor.new("Crimson"),
		Size = Vector3.new(5, 7.5, 5),
		ShardReward = 35,
	}),
	BossArc = table.freeze({
		Name = "Monarque d'Ombre",
		Role = "Tank" :: UnitRole,
		MaxHP = 1600,
		Damage = 35,
		Range = 32,
		Cooldown = 2.5,
		Speed = 8,
		Color = BrickColor.new("Really red"),
		Size = Vector3.new(8, 8, 8),
		ShardReward = 100,
		AoERadius = 13,
		AoETelegraphDuration = 1.2,
	}),
	SamouraiTonnerre = table.freeze({
		Name = "Samouraï Foudre",
		Role = "DPS" :: UnitRole,
		MaxHP = 95,
		Damage = 14,
		Range = 4.5,
		Cooldown = 0.85,
		Speed = 19,
		Color = BrickColor.new("New Yeller"),
		Size = Vector3.new(2.7, 4.2, 2.7),
		ShardReward = 12,
	}),
	GolemLame = table.freeze({
		Name = "Golem de Lames",
		Role = "Tank" :: UnitRole,
		MaxHP = 240,
		Damage = 19,
		Range = 5.5,
		Cooldown = 1.5,
		Speed = 10,
		Color = BrickColor.new("Steel blue"),
		Size = Vector3.new(4, 5.5, 4),
		ShardReward = 16,
	}),
	ChampionOrage = table.freeze({
		Name = "Champion d'Orage",
		Role = "Tank" :: UnitRole,
		MaxHP = 780,
		Damage = 32,
		Range = 7.5,
		Cooldown = 1.6,
		Speed = 11,
		Color = BrickColor.new("Gold"),
		Size = Vector3.new(5.2, 7.6, 5.2),
		ShardReward = 40,
	}),
	SeigneurTonnerre = table.freeze({
		Name = "Seigneur du Tonnerre",
		Role = "Tank" :: UnitRole,
		MaxHP = 1850,
		Damage = 38,
		Range = 34,
		Cooldown = 2.3,
		Speed = 9,
		Color = BrickColor.new("Electric blue"),
		Size = Vector3.new(8, 8.5, 8),
		ShardReward = 120,
		AoERadius = 14,
		AoETelegraphDuration = 1.15,
	}),
}

local Allies: { [string]: UnitStats } = {
	Epeiste = table.freeze({
		Name = "Épéiste",
		Role = "DPS" :: UnitRole,
		MaxHP = 120,
		Damage = 20,
		Range = 5,
		Cooldown = 0.9,
		Speed = 16,
		Color = BrickColor.new("Bright blue"),
		Size = Vector3.new(3, 4.5, 3),
	}),
	TankBouclier = table.freeze({
		Name = "Tank Bouclier",
		Role = "Tank" :: UnitRole,
		MaxHP = 300,
		Damage = 10,
		Range = 4.5,
		Cooldown = 1.5,
		Speed = 12,
		Color = BrickColor.new("Bright orange"),
		Size = Vector3.new(4, 5, 4),
	}),
	Soigneur = table.freeze({
		Name = "Soigneur",
		Role = "Heal" :: UnitRole,
		MaxHP = 90,
		Damage = 18,
		Range = 22,
		Cooldown = 1.5,
		Speed = 14,
		Color = BrickColor.new("Lime green"),
		Size = Vector3.new(2.8, 4.5, 2.8),
	}),
	ArcherTonnerre = table.freeze({
		Name = "Archer Tonnerre",
		Role = "DPS" :: UnitRole,
		MaxHP = 85,
		Damage = 28,
		Range = 30,
		Cooldown = 1.3,
		Speed = 15,
		Color = BrickColor.new("New Yeller"),
		Size = Vector3.new(2.8, 4.5, 2.8),
	}),
}

local AvatarPassives: AvatarPassivesMap = table.freeze({
	Ombres = table.freeze({
		Key = "Ombres" :: "Ombres",
		DisplayName = "Ombres",
		SpawnChance = 0.50,
		MaxActiveShadows = 3,
		Duration = 15.0,
		Damage = 15,
		Cooldown = 1.0,
		Range = 12,
		Speed = 20,
		Size = Vector3.new(2.4, 2.4, 2.4),
		Color = BrickColor.new("Royal purple"),
		Transparency = 0.38,
	}),
	Tonnerre = table.freeze({
		Key = "Tonnerre" :: "Tonnerre",
		DisplayName = "Tonnerre",
		AttackSpeedPerHit = 0.10,
		MaxAttackSpeedBonus = 0.80,
		ResetOutOfCombatSeconds = 3.0,
		ChainEveryHits = 4,
		ChainDamageMultiplier = 0.50,
		ChainMaxTargets = 2,
		ChainRadius = 15,
	}),
})

local CombatConstants: CombatConstantsConfig = table.freeze({
	StartingShards = 30,
	SummonCost = 30,
	MaxAllySlots = 3,
	PlayerMaxHP = 100,
	ShardsPerKill = 10,
	PlayerAttackDamage = 25,
	PlayerAttackRange = 12,
	BaseAttackCooldown = 0.40,
	ServerAttackCooldown = 0.32,
	DashCooldown = 1.50,
	ServerDashCooldown = 1.35,
	DashDuration = 0.15,
	DashSpeed = 75,
	EnemyTelegraphDuration = 0.35,
	PerfectDashWindow = 0.25,
	WitchTimeScale = 0.25,
	WitchTimeDuration = 1.50,
})

local function validateUnitMap(label: string, map: { [string]: UnitStats }): ()
	local count = 0
	for key, stats in map do
		count += 1
		assert(stats.Name ~= "", string.format("[UnitsConfig] %s.%s doit avoir un nom", label, key))
		assert(stats.MaxHP > 0, string.format("[UnitsConfig] %s.%s MaxHP invalide", label, key))
		assert(stats.Damage > 0, string.format("[UnitsConfig] %s.%s Damage invalide", label, key))
		assert(stats.Range > 0, string.format("[UnitsConfig] %s.%s Range invalide", label, key))
		assert(stats.Cooldown > 0, string.format("[UnitsConfig] %s.%s Cooldown invalide", label, key))
		assert(stats.Speed >= 0, string.format("[UnitsConfig] %s.%s Speed invalide", label, key))
	end
	assert(count > 0, string.format("[UnitsConfig] Table %s vide", label))
end

validateUnitMap("Enemies", Enemies)
validateUnitMap("Allies", Allies)
assert(CombatConstants.EnemyTelegraphDuration == 0.35, "[UnitsConfig] Télégraphe Perfect Dash doit valoir 0.35s")
assert(CombatConstants.PerfectDashWindow == 0.25, "[UnitsConfig] Fenêtre Perfect Dash doit valoir 0.25s")
assert(CombatConstants.WitchTimeScale == 0.25, "[UnitsConfig] TimeScale Witch Time doit valoir 0.25")
assert(CombatConstants.WitchTimeDuration == 1.50, "[UnitsConfig] Durée Witch Time doit valoir 1.5s")

table.freeze(Enemies)
table.freeze(Allies)

local UnitsConfig = table.freeze({
	Enemies = Enemies,
	Allies = Allies,
	AvatarPassives = AvatarPassives,
	Combat = CombatConstants,
})

return UnitsConfig
