--!strict

export type UnitRole = "DPS" | "Tank" | "Heal"

export type PassiveKey = "Ombres" | "Tonnerre"

export type TowerId = "Tour1" | "Tour2" | "Tour3" | "Tour4"

export type UnitStats = {
	Name: string,
	Role: UnitRole,
	MaxHP: number,
	Damage: number,
	Range: number,
	Cooldown: number,
	Speed: number,
	Color: BrickColor,
	Size: Vector3,
	ShardReward: number?,
	AoERadius: number?,
	AoETelegraphDuration: number?,
}

export type OmbresPassiveConfig = {
	Key: "Ombres",
	DisplayName: string,
	SpawnChance: number,
	MaxActiveShadows: number,
	Duration: number,
	Damage: number,
	Cooldown: number,
	Range: number,
	Speed: number,
	Size: Vector3,
	Color: BrickColor,
	Transparency: number,
}

export type TonnerrePassiveConfig = {
	Key: "Tonnerre",
	DisplayName: string,
	AttackSpeedPerHit: number,
	MaxAttackSpeedBonus: number,
	ResetOutOfCombatSeconds: number,
	ChainEveryHits: number,
	ChainDamageMultiplier: number,
	ChainMaxTargets: number,
	ChainRadius: number,
}

export type AvatarPassivesMap = {
	Ombres: OmbresPassiveConfig,
	Tonnerre: TonnerrePassiveConfig,
}

export type CombatConstantsConfig = {
	StartingShards: number,
	SummonCost: number,
	MaxAllySlots: number,
	PlayerMaxHP: number,
	ShardsPerKill: number,
	PlayerAttackDamage: number,
	PlayerAttackRange: number,
	BaseAttackCooldown: number,
	ServerAttackCooldown: number,
	DashCooldown: number,
	ServerDashCooldown: number,
	DashDuration: number,
	DashSpeed: number,
	EnemyTelegraphDuration: number,
	PerfectDashWindow: number,
	WitchTimeScale: number,
	WitchTimeDuration: number,
}

export type TowerDefinition = {
	Id: TowerId,
	DisplayName: string,
	ShortName: string,
	Subtitle: string,
	BridgeAngleDeg: number,
	BridgeLength: number,
	BridgeWidth: number,
	ArenaRadius: number,
	FloorCount: number,
	IsEndless: boolean,
	Locked: boolean,
	LockLabel: string?,
	PrimaryColor: Color3,
	SecondaryColor: Color3,
	FloorBrickColors: { BrickColor },
	FloorHeights: { number },
}

export type TowersMap = {
	Tour1: TowerDefinition,
	Tour2: TowerDefinition,
	Tour3: TowerDefinition,
	Tour4: TowerDefinition,
}

export type BridgeGeometry = {
	StartPos: Vector3,
	EndPos: Vector3,
	Midpoint: Vector3,
	DirectionFlat: Vector3,
	ActualLength: number,
	TowerCenterXZ: Vector2,
	InwardAngleRad: number,
}

export type StaticFloorGeometry = {
	TowerId: TowerId,
	FloorIndex: number,
	Center: Vector3,
	Radius: number,
	SurfaceY: number,
	SpawnOffsetDir: Vector3,
}

export type FloorArenaBounds = {
	Center: Vector3,
	Radius: number,
	SurfaceY: number,
}

export type PlayerStatsPayload = {
	SessionId: string,
	HP: number,
	MaxHP: number,
	Shards: number,
	CurrentTowerId: string,
	CurrentFloor: number,
	InAfkZone: boolean,
	EquippedPassive: PassiveKey,
	AttackSpeedBonus: number,
	UnlockedFloors: { [string]: number },
}

export type SummonAllyResponse = {
	Success: boolean,
	Message: string,
	SummonedKey: string?,
	Shards: number,
	EquippedAllies: { [number]: string? },
}

export type LightningSegment = {
	From: Vector3,
	To: Vector3,
}

export type TeleportMenuPayload = {
	TowerId: TowerId,
	DisplayName: string,
	FloorCount: number,
	IsEndless: boolean,
	UnlockedFloor: number,
	CurrentTowerId: string,
	CurrentFloor: number,
}

export type HubNotificationPayload = {
	Message: string,
	Color: Color3?,
}

export type EnemyTelegraphPayload = {
	MobPart: BasePart,
	Duration: number,
	BaseColor: Color3,
}

export type DpsDummyUpdatePayload = {
	Dps: number,
	LastHit: number,
	Flash: boolean,
}

local Types = table.freeze({})

return Types
