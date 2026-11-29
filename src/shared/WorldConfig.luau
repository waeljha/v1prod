--!strict

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)

export type TowerId = Types.TowerId
export type TowerDefinition = Types.TowerDefinition
export type BridgeGeometry = Types.BridgeGeometry
export type TowersMap = Types.TowersMap

local DYNAMIC_ENTITY_TAG = "DynamicSessionEntity"
local SESSION_ID_ATTRIBUTE = "SessionId"
local STELE_TAG = "TeleportStele"

local HUB_CENTER = Vector3.new(0, 0, 0)
local HUB_SIZE = Vector3.new(160, 4, 160)
local HUB_SURFACE_Y = HUB_CENTER.Y + (HUB_SIZE.Y * 0.5)
local HUB_SPAWN_CFRAME = CFrame.lookAt(
	Vector3.new(0, HUB_SURFACE_Y + 3.5, 14),
	Vector3.new(0, HUB_SURFACE_Y + 3.5, -20)
)

local VOID_MIN_Y = -25
local FLOOR_FALL_MARGIN = 30
local ARENA_THICKNESS = 2
local BRIDGE_THICKNESS = 2

local AFK_ZONE_CENTER = Vector3.new(28, HUB_SURFACE_Y + 0.15, 54)
local AFK_ZONE_SIZE = Vector3.new(34, 0.3, 24)

local DPS_DUMMY_POS = Vector3.new(0, HUB_SURFACE_Y, -50)

local STANDARD_10_FLOORS: { number } = table.freeze({
	16,
	86,
	156,
	226,
	296,
	366,
	436,
	506,
	576,
	646,
})

local LOCKED_PREVIEW_FLOORS: { number } = table.freeze({
	16,
	86,
	156,
})

local ENDLESS_FLOORS: { number } = table.freeze({
	16,
})

local TOWER_ORDER: { TowerId } = table.freeze({ "Tour1", "Tour2", "Tour3", "Tour4" } :: { TowerId })

local TOWERS: TowersMap = table.freeze({
	Tour1 = table.freeze({
		Id = "Tour1" :: TowerId,
		DisplayName = "Tour 1 : Ombres & Malédictions",
		ShortName = "Tour 1 (Ombres)",
		Subtitle = "Étages 1 à 10 — Ombres & Malédictions",
		BridgeAngleDeg = 315,
		BridgeLength = 100,
		BridgeWidth = 20,
		ArenaRadius = 46,
		FloorCount = 10,
		IsEndless = false,
		Locked = false,
		LockLabel = nil,
		PrimaryColor = Color3.fromRGB(88, 56, 155),
		SecondaryColor = Color3.fromRGB(165, 115, 255),
		FloorBrickColors = table.freeze({
			BrickColor.new("Sand blue"),
			BrickColor.new("Steel blue"),
			BrickColor.new("Bright violet"),
			BrickColor.new("Royal purple"),
			BrickColor.new("Mulberry"),
			BrickColor.new("Plum"),
			BrickColor.new("Dark indigo"),
			BrickColor.new("Eggplant"),
			BrickColor.new("Navy blue"),
			BrickColor.new("Really black"),
		}),
		FloorHeights = STANDARD_10_FLOORS,
	}),
	Tour2 = table.freeze({
		Id = "Tour2" :: TowerId,
		DisplayName = "Tour 2 : Tonnerre & Lames",
		ShortName = "Tour 2 (Tonnerre)",
		Subtitle = "Étages 1 à 10 — Tonnerre & Lames",
		BridgeAngleDeg = 45,
		BridgeLength = 100,
		BridgeWidth = 20,
		ArenaRadius = 46,
		FloorCount = 10,
		IsEndless = false,
		Locked = false,
		LockLabel = nil,
		PrimaryColor = Color3.fromRGB(195, 155, 42),
		SecondaryColor = Color3.fromRGB(255, 225, 75),
		FloorBrickColors = table.freeze({
			BrickColor.new("Pastel Blue"),
			BrickColor.new("Medium blue"),
			BrickColor.new("Cool yellow"),
			BrickColor.new("Bright yellow"),
			BrickColor.new("New Yeller"),
			BrickColor.new("Deep orange"),
			BrickColor.new("Gold"),
			BrickColor.new("Bronze"),
			BrickColor.new("Electric blue"),
			BrickColor.new("Bright bluish green"),
		}),
		FloorHeights = STANDARD_10_FLOORS,
	}),
	Tour3 = table.freeze({
		Id = "Tour3" :: TowerId,
		DisplayName = "Tour 3 : Tour Écarlate (Feu/Sang)",
		ShortName = "Tour 3 (Écarlate)",
		Subtitle = "Prochainement - MàJ 1",
		BridgeAngleDeg = 135,
		BridgeLength = 100,
		BridgeWidth = 20,
		ArenaRadius = 46,
		FloorCount = 3,
		IsEndless = false,
		Locked = true,
		LockLabel = "Prochainement - MàJ 1",
		PrimaryColor = Color3.fromRGB(165, 28, 38),
		SecondaryColor = Color3.fromRGB(255, 75, 85),
		FloorBrickColors = table.freeze({
			BrickColor.new("Crimson"),
			BrickColor.new("Really red"),
			BrickColor.new("Maroon"),
		}),
		FloorHeights = LOCKED_PREVIEW_FLOORS,
	}),
	Tour4 = table.freeze({
		Id = "Tour4" :: TowerId,
		DisplayName = "Tour 4 : Ascension Sans Fin",
		ShortName = "Tour 4 (Sans Fin)",
		Subtitle = "Survie Vagues Infinies",
		BridgeAngleDeg = 225,
		BridgeLength = 100,
		BridgeWidth = 20,
		ArenaRadius = 54,
		FloorCount = 1,
		IsEndless = true,
		Locked = false,
		LockLabel = nil,
		PrimaryColor = Color3.fromRGB(32, 138, 155),
		SecondaryColor = Color3.fromRGB(95, 235, 255),
		FloorBrickColors = table.freeze({
			BrickColor.new("Teal"),
		}),
		FloorHeights = ENDLESS_FLOORS,
	}),
})

local function directionFromCompassDeg(angleDeg: number): Vector3
	local rad = math.rad(angleDeg)
	return Vector3.new(math.sin(rad), 0, -math.cos(rad)).Unit
end

local function getHubEdgeDistanceAlongDir(dirFlat: Vector3): number
	local halfX = HUB_SIZE.X * 0.5
	local halfZ = HUB_SIZE.Z * 0.5
	local tx = if math.abs(dirFlat.X) > 0.0001 then (halfX / math.abs(dirFlat.X)) else math.huge
	local tz = if math.abs(dirFlat.Z) > 0.0001 then (halfZ / math.abs(dirFlat.Z)) else math.huge
	return math.min(tx, tz) - 8
end

local function getTowerDefinition(towerId: TowerId): TowerDefinition
	if towerId == "Tour1" then
		return TOWERS.Tour1
	elseif towerId == "Tour2" then
		return TOWERS.Tour2
	elseif towerId == "Tour3" then
		return TOWERS.Tour3
	else
		return TOWERS.Tour4
	end
end

local function getBridgeGeometry(towerId: TowerId): BridgeGeometry
	local def = getTowerDefinition(towerId)
	local dirFlat = directionFromCompassDeg(def.BridgeAngleDeg)
	local hubAnchorDist = getHubEdgeDistanceAlongDir(dirFlat)

	local startPos = Vector3.new(
		HUB_CENTER.X + (dirFlat.X * hubAnchorDist),
		HUB_SURFACE_Y - (BRIDGE_THICKNESS * 0.5),
		HUB_CENTER.Z + (dirFlat.Z * hubAnchorDist)
	)

	local firstFloorY = def.FloorHeights[1] or 16
	local rise = firstFloorY - startPos.Y
	local horizontalSpan = math.sqrt(math.max(100, (def.BridgeLength * def.BridgeLength) - (rise * rise)))

	local endPos = Vector3.new(
		startPos.X + (dirFlat.X * horizontalSpan),
		firstFloorY,
		startPos.Z + (dirFlat.Z * horizontalSpan)
	)

	local halfBridgeW = def.BridgeWidth * 0.5
	local circleJoinOffset = math.sqrt(math.max(1, (def.ArenaRadius * def.ArenaRadius) - (halfBridgeW * halfBridgeW)))
	local towerCenterX = endPos.X + (dirFlat.X * circleJoinOffset)
	local towerCenterZ = endPos.Z + (dirFlat.Z * circleJoinOffset)

	local inwardVec = -dirFlat
	local inwardAngleRad = math.atan2(inwardVec.X, inwardVec.Z)

	return {
		StartPos = startPos,
		EndPos = endPos,
		Midpoint = (startPos + endPos) * 0.5,
		DirectionFlat = dirFlat,
		ActualLength = (endPos - startPos).Magnitude,
		TowerCenterXZ = Vector2.new(towerCenterX, towerCenterZ),
		InwardAngleRad = inwardAngleRad,
	}
end

local function getFloorCenter(towerId: TowerId, floorIndex: number): Vector3
	local def = getTowerDefinition(towerId)
	local geom = getBridgeGeometry(towerId)
	local floorY = def.FloorHeights[floorIndex] or def.FloorHeights[1] or 16
	return Vector3.new(geom.TowerCenterXZ.X, floorY, geom.TowerCenterXZ.Y)
end

local function isValidTowerId(raw: unknown): boolean
	return raw == "Tour1" or raw == "Tour2" or raw == "Tour3" or raw == "Tour4"
end

local function isPointInAfkZone(pos: Vector3): boolean
	local halfX = AFK_ZONE_SIZE.X * 0.5
	local halfZ = AFK_ZONE_SIZE.Z * 0.5
	local dx = math.abs(pos.X - AFK_ZONE_CENTER.X)
	local dz = math.abs(pos.Z - AFK_ZONE_CENTER.Z)
	local dy = pos.Y - HUB_SURFACE_Y
	return dx <= halfX and dz <= halfZ and dy >= -3 and dy <= 14
end

local function tagDynamicSessionEntity(instance: Instance, sessionId: string): ()
	instance:SetAttribute(SESSION_ID_ATTRIBUTE, sessionId)
	if not CollectionService:HasTag(instance, DYNAMIC_ENTITY_TAG) then
		CollectionService:AddTag(instance, DYNAMIC_ENTITY_TAG)
	end
end

for _, towerId in TOWER_ORDER do
	local def = getTowerDefinition(towerId)
	assert(def.FloorCount == #def.FloorHeights, string.format("[WorldConfig] %s FloorHeights incohérent", towerId))
	assert(def.ArenaRadius > 10, string.format("[WorldConfig] %s ArenaRadius invalide", towerId))
end

local WorldConfig = table.freeze({
	DYNAMIC_ENTITY_TAG = DYNAMIC_ENTITY_TAG,
	SESSION_ID_ATTRIBUTE = SESSION_ID_ATTRIBUTE,
	STELE_TAG = STELE_TAG,
	HUB_CENTER = HUB_CENTER,
	HUB_SIZE = HUB_SIZE,
	HUB_SURFACE_Y = HUB_SURFACE_Y,
	HUB_SPAWN_CFRAME = HUB_SPAWN_CFRAME,
	VOID_MIN_Y = VOID_MIN_Y,
	FLOOR_FALL_MARGIN = FLOOR_FALL_MARGIN,
	ARENA_THICKNESS = ARENA_THICKNESS,
	BRIDGE_THICKNESS = BRIDGE_THICKNESS,
	AFK_ZONE_CENTER = AFK_ZONE_CENTER,
	AFK_ZONE_SIZE = AFK_ZONE_SIZE,
	DPS_DUMMY_POS = DPS_DUMMY_POS,
	TOWER_ORDER = TOWER_ORDER,
	Towers = TOWERS,
	GetTowerDefinition = getTowerDefinition,
	GetBridgeGeometry = getBridgeGeometry,
	GetFloorCenter = getFloorCenter,
	IsValidTowerId = isValidTowerId,
	IsPointInAfkZone = isPointInAfkZone,
	TagDynamicSessionEntity = tagDynamicSessionEntity,
})

return WorldConfig
