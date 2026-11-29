--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local UnitsConfig = require(ReplicatedStorage.Shared.UnitsConfig)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)

type PassiveKey = Types.PassiveKey
type PlayerStatsPayload = Types.PlayerStatsPayload
type SummonAllyResponse = Types.SummonAllyResponse
type FloorArenaBounds = Types.FloorArenaBounds

export type PlayerCombatSession = {
	UserId: number,
	PlayerName: string,
	SessionId: string,
	Shards: number,
	HP: number,
	MaxHP: number,
	BonusDamage: number,
	BonusMaxHP: number,
	BonusAttackSpeed: number,
	ShardMultiplier: number,
	LuckBonus: number,
	CurrentTowerId: string,
	CurrentFloor: number,
	InAfkZone: boolean,
	UnlockedFloors: { [string]: number },
	TotalFloorsCleared: number,
	LastAttackTime: number,
	LastDashTime: number,
	LastPerfectDashTriggerTime: number,
	DashIFrameEndTime: number,
	LastTeleportTime: number,
	IsRespawning: boolean,
	EquippedPassive: PassiveKey,
	ThunderStacks: number,
	ThunderHitCount: number,
	LastCombatClock: number,
}

export type EnemyTargetInfo = {
	MobId: number,
	TowerId: string,
	FloorIndex: number,
	Position: Vector3,
	Size: Vector3,
	CenterDistance: number,
	EffectiveDistance: number,
}

export type MobKilledListener = (
	killerPlayer: Player?,
	sessionId: string,
	towerId: string,
	floorIndex: number,
	deathPos: Vector3
) -> ()

export type SessionChangedListener = (player: Player, oldSessionId: string, newSessionId: string) -> ()
export type PlayerTeleportedListener = (player: Player, towerId: string, floorIndex: number) -> ()

export type FindClosestEnemyFn = (
	sessionId: string,
	towerId: string,
	floorIndex: number,
	originPos: Vector3
) -> EnemyTargetInfo?

export type DamageEnemyFn = (
	attackerPlayer: Player,
	sessionId: string,
	towerId: string,
	floorIndex: number,
	mobId: number,
	damage: number
) -> boolean

export type GetFloorBoundsFn = (towerId: string, floorIndex: number) -> FloorArenaBounds?
export type SummonHandlerFn = (player: Player) -> SummonAllyResponse
export type SwitchPassiveHandlerFn = (player: Player, requestedPassive: PassiveKey?) -> ()

local COMBAT_CFG = UnitsConfig.Combat
local TONNERRE_CFG = UnitsConfig.AvatarPassives.Tonnerre

local Sessions: { [number]: PlayerCombatSession } = {}

local findClosestEnemyHandler: FindClosestEnemyFn? = nil
local damageEnemyHandler: DamageEnemyFn? = nil
local getFloorBoundsHandler: GetFloorBoundsFn? = nil
local summonHandler: SummonHandlerFn? = nil
local switchPassiveHandler: SwitchPassiveHandlerFn? = nil

local mobKilledListeners: { MobKilledListener } = {}
local sessionChangedListeners: { SessionChangedListener } = {}
local playerTeleportedListeners: { PlayerTeleportedListener } = {}

local function cloneUnlockedFloors(src: { [string]: number }): { [string]: number }
	local copy: { [string]: number } = {}
	for k, v in src do
		copy[k] = v
	end
	return copy
end

local function computeAttackSpeedBonus(session: PlayerCombatSession): number
	local passiveBonus = if session.EquippedPassive == "Tonnerre"
		then math.clamp(session.ThunderStacks * TONNERRE_CFG.AttackSpeedPerHit, 0, TONNERRE_CFG.MaxAttackSpeedBonus)
		else 0
	return math.clamp(session.BonusAttackSpeed + passiveBonus, 0, 5.0)
end

local function computeEffectiveAttackCooldown(session: PlayerCombatSession): number
	local bonus = computeAttackSpeedBonus(session)
	return COMBAT_CFG.ServerAttackCooldown / (1 + bonus)
end

local function syncPlayerStats(player: Player, session: PlayerCombatSession): ()
	if player.Parent ~= Players then
		return
	end

	local attackSpeedBonus = computeAttackSpeedBonus(session)

	player:SetAttribute(WorldConfig.SESSION_ID_ATTRIBUTE, session.SessionId)
	player:SetAttribute("Shards", session.Shards)
	player:SetAttribute("HP", session.HP)
	player:SetAttribute("MaxHP", session.MaxHP)
	player:SetAttribute("AttackDamage", COMBAT_CFG.PlayerAttackDamage + session.BonusDamage)
	player:SetAttribute("LuckBonus", session.LuckBonus)
	player:SetAttribute("ShardGainBonus", math.max(0, session.ShardMultiplier - 1.0))
	player:SetAttribute("CurrentTowerId", session.CurrentTowerId)
	player:SetAttribute("CurrentFloor", session.CurrentFloor)
	player:SetAttribute("InAfkZone", session.InAfkZone)
	player:SetAttribute("EquippedPassive", session.EquippedPassive)
	player:SetAttribute("AttackSpeedBonus", attackSpeedBonus)

	local payload: PlayerStatsPayload = {
		SessionId = session.SessionId,
		HP = session.HP,
		MaxHP = session.MaxHP,
		Shards = session.Shards,
		CurrentTowerId = session.CurrentTowerId,
		CurrentFloor = session.CurrentFloor,
		InAfkZone = session.InAfkZone,
		EquippedPassive = session.EquippedPassive,
		AttackSpeedBonus = attackSpeedBonus,
		UnlockedFloors = cloneUnlockedFloors(session.UnlockedFloors),
	}
	Remotes.Get().PlayerStatsUpdated:FireClient(player, payload)
end

local function ensureSession(player: Player): PlayerCombatSession
	local existing = Sessions[player.UserId]
	if existing then
		existing.PlayerName = player.DisplayName
		return existing
	end

	local defaultSessionId = tostring(player.UserId)
	local created: PlayerCombatSession = {
		UserId = player.UserId,
		PlayerName = player.DisplayName,
		SessionId = defaultSessionId,
		Shards = COMBAT_CFG.StartingShards,
		HP = COMBAT_CFG.PlayerMaxHP,
		MaxHP = COMBAT_CFG.PlayerMaxHP,
		BonusDamage = 0,
		BonusMaxHP = 0,
		BonusAttackSpeed = 0,
		ShardMultiplier = 1.0,
		LuckBonus = 0,
		CurrentTowerId = "",
		CurrentFloor = 0,
		InAfkZone = false,
		UnlockedFloors = {
			Tour1 = 1,
			Tour2 = 1,
			Tour4 = 1,
		},
		TotalFloorsCleared = 0,
		LastAttackTime = 0,
		LastDashTime = 0,
		LastPerfectDashTriggerTime = -1,
		DashIFrameEndTime = 0,
		LastTeleportTime = 0,
		IsRespawning = false,
		EquippedPassive = "Ombres",
		ThunderStacks = 0,
		ThunderHitCount = 0,
		LastCombatClock = 0,
	}
	Sessions[player.UserId] = created
	syncPlayerStats(player, created)
	return created
end

local function getSession(player: Player): PlayerCombatSession?
	return Sessions[player.UserId]
end

local function cleanupPlayer(player: Player): ()
	Sessions[player.UserId] = nil
end

local function setPlayerSessionId(player: Player, newSessionId: string): ()
	if newSessionId == "" or #newSessionId > 64 then
		return
	end
	local session = ensureSession(player)
	local oldSessionId = session.SessionId
	if oldSessionId == newSessionId then
		return
	end

	session.SessionId = newSessionId
	syncPlayerStats(player, session)

	for _, listener in sessionChangedListeners do
		listener(player, oldSessionId, newSessionId)
	end
end

local function getPlayersInSession(sessionId: string): { Player }
	local list: { Player } = {}
	for _, player in Players:GetPlayers() do
		local s = Sessions[player.UserId]
		if s and s.SessionId == sessionId then
			table.insert(list, player)
		end
	end
	return list
end

local function hasActivePlayersInSession(sessionId: string, ignoreUserId: number?): boolean
	for _, player in Players:GetPlayers() do
		if ignoreUserId == nil or player.UserId ~= ignoreUserId then
			local s = Sessions[player.UserId]
			if s and s.SessionId == sessionId then
				return true
			end
		end
	end
	return false
end

local function getAllSessionsList(): { PlayerCombatSession }
	local out: { PlayerCombatSession } = {}
	for _, session in Sessions do
		table.insert(out, session)
	end
	return out
end

local function getUnlockedFloor(session: PlayerCombatSession, towerId: string): number
	return session.UnlockedFloors[towerId] or 1
end

local function unlockFloorForSession(sessionId: string, towerId: string, clearedFloor: number, maxFloors: number): ()
	local nextUnlocked = math.clamp(clearedFloor + 1, 1, maxFloors)
	for _, player in getPlayersInSession(sessionId) do
		local session = Sessions[player.UserId]
		if session then
			local prev = session.UnlockedFloors[towerId] or 1
			session.TotalFloorsCleared += 1
			if nextUnlocked > prev then
				session.UnlockedFloors[towerId] = nextUnlocked
			end
			syncPlayerStats(player, session)
		end
	end
end

local function getAttackSpeedBonus(player: Player): number
	local session = Sessions[player.UserId]
	if not session then
		return 0
	end
	return computeAttackSpeedBonus(session)
end

local function getEffectiveAttackCooldown(player: Player): number
	local session = Sessions[player.UserId]
	if not session then
		return COMBAT_CFG.ServerAttackCooldown
	end
	return computeEffectiveAttackCooldown(session)
end

local function getPlayerAttackDamage(player: Player): number
	local session = Sessions[player.UserId]
	if not session then
		return COMBAT_CFG.PlayerAttackDamage
	end
	return math.max(1, COMBAT_CFG.PlayerAttackDamage + session.BonusDamage)
end

local function getPlayerShardMultiplier(player: Player): number
	local session = Sessions[player.UserId]
	if not session then
		return 1.0
	end
	local afkBonus = if session.InAfkZone then 0.50 else 0
	return math.max(0.1, session.ShardMultiplier + afkBonus)
end

local function getPlayerLuckBonus(player: Player): number
	local session = Sessions[player.UserId]
	if not session then
		return 0
	end
	return math.max(0, session.LuckBonus)
end

local function applyPlayerStatBonuses(
	player: Player,
	bonusDamage: number,
	bonusMaxHp: number,
	bonusAttackSpeed: number,
	bonusShardGain: number,
	bonusLuck: number
): ()
	if player.Parent ~= Players then
		return
	end

	local session = ensureSession(player)
	local newMaxHp = math.max(1, math.round(COMBAT_CFG.PlayerMaxHP + math.max(0, bonusMaxHp)))
	local hpDelta = newMaxHp - session.MaxHP

	session.MaxHP = newMaxHp
	session.BonusDamage = math.max(0, bonusDamage)
	session.BonusMaxHP = math.max(0, bonusMaxHp)
	session.BonusAttackSpeed = math.max(0, bonusAttackSpeed)
	session.ShardMultiplier = math.max(0.1, 1.0 + math.max(0, bonusShardGain))
	session.LuckBonus = math.max(0, bonusLuck)

	if not session.IsRespawning and session.HP > 0 then
		if hpDelta > 0 then
			session.HP = math.min(newMaxHp, session.HP + hpDelta)
		else
			session.HP = math.min(newMaxHp, session.HP)
		end

		local character = player.Character
		local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
		if humanoid and humanoid.Health > 0 then
			humanoid.MaxHealth = session.MaxHP
			humanoid.Health = session.HP
		end
	else
		session.HP = newMaxHp
	end

	syncPlayerStats(player, session)
end

local function getAlivePlayerRoot(player: Player): (Model?, Humanoid?, BasePart?)
	if player.Parent ~= Players then
		return nil, nil, nil
	end

	local session = Sessions[player.UserId]
	if not session or session.HP <= 0 or session.IsRespawning then
		return nil, nil, nil
	end

	local character = player.Character
	if not character then
		return nil, nil, nil
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local rootPart = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 or not rootPart or not rootPart:IsA("BasePart") then
		return nil, nil, nil
	end

	return character, humanoid, rootPart
end

local function getShards(player: Player): number
	local session = ensureSession(player)
	return session.Shards
end

local function addShards(player: Player, amount: number): number
	if amount <= 0 then
		return getShards(player)
	end
	local session = ensureSession(player)
	session.Shards = math.clamp(session.Shards + math.floor(amount), 0, 1000000000)
	syncPlayerStats(player, session)
	return session.Shards
end

local function trySpendShards(player: Player, cost: number): (boolean, number)
	local session = ensureSession(player)
	local intCost = math.floor(cost)
	if intCost <= 0 or session.Shards < intCost then
		return false, session.Shards
	end

	session.Shards -= intCost
	syncPlayerStats(player, session)
	return true, session.Shards
end

local function healPlayer(player: Player, amount: number): boolean
	if amount <= 0 then
		return false
	end

	local session = Sessions[player.UserId]
	if not session or session.IsRespawning or session.HP <= 0 or session.HP >= session.MaxHP then
		return false
	end

	local _, humanoid, _ = getAlivePlayerRoot(player)
	if not humanoid then
		return false
	end

	session.HP = math.min(session.MaxHP, session.HP + amount)
	humanoid.Health = session.HP
	syncPlayerStats(player, session)
	return true
end

local function sendHubNotification(player: Player, message: string, color: Color3?): ()
	if player.Parent == Players then
		Remotes.Get().HubNotification:FireClient(player, {
			Message = message,
			Color = color,
		})
	end
end

local function registerCombatHandlers(
	findFn: FindClosestEnemyFn,
	damageFn: DamageEnemyFn,
	boundsFn: GetFloorBoundsFn
): ()
	findClosestEnemyHandler = findFn
	damageEnemyHandler = damageFn
	getFloorBoundsHandler = boundsFn
end

local function registerSummonHandler(fn: SummonHandlerFn): ()
	summonHandler = fn
end

local function invokeSummonForPlayer(player: Player): SummonAllyResponse?
	if summonHandler then
		return summonHandler(player)
	end
	return nil
end

local function registerSwitchPassiveHandler(fn: SwitchPassiveHandlerFn): ()
	switchPassiveHandler = fn
end

local function invokeSwitchPassiveForPlayer(player: Player, requested: PassiveKey?): ()
	if switchPassiveHandler then
		switchPassiveHandler(player, requested)
	end
end

local function registerMobKilledListener(listener: MobKilledListener): () -> ()
	table.insert(mobKilledListeners, listener)
	return function()
		local index = table.find(mobKilledListeners, listener)
		if index then
			table.remove(mobKilledListeners, index)
		end
	end
end

local function notifyMobKilled(
	killerPlayer: Player?,
	sessionId: string,
	towerId: string,
	floorIndex: number,
	deathPos: Vector3
): ()
	for _, listener in mobKilledListeners do
		listener(killerPlayer, sessionId, towerId, floorIndex, deathPos)
	end
end

local function registerSessionChangedListener(listener: SessionChangedListener): () -> ()
	table.insert(sessionChangedListeners, listener)
	return function()
		local index = table.find(sessionChangedListeners, listener)
		if index then
			table.remove(sessionChangedListeners, index)
		end
	end
end

local function registerPlayerTeleportedListener(listener: PlayerTeleportedListener): () -> ()
	table.insert(playerTeleportedListeners, listener)
	return function()
		local index = table.find(playerTeleportedListeners, listener)
		if index then
			table.remove(playerTeleportedListeners, index)
		end
	end
end

local function notifyPlayerTeleported(player: Player, towerId: string, floorIndex: number): ()
	for _, listener in playerTeleportedListeners do
		listener(player, towerId, floorIndex)
	end
end

local function findClosestEnemy(
	sessionId: string,
	towerId: string,
	floorIndex: number,
	originPos: Vector3
): EnemyTargetInfo?
	if findClosestEnemyHandler then
		return findClosestEnemyHandler(sessionId, towerId, floorIndex, originPos)
	end
	return nil
end

local function damageEnemy(
	attackerPlayer: Player,
	sessionId: string,
	towerId: string,
	floorIndex: number,
	mobId: number,
	damage: number
): boolean
	if damageEnemyHandler then
		return damageEnemyHandler(attackerPlayer, sessionId, towerId, floorIndex, mobId, damage)
	end
	return false
end

local function getFloorBounds(towerId: string, floorIndex: number): FloorArenaBounds?
	if getFloorBoundsHandler then
		return getFloorBoundsHandler(towerId, floorIndex)
	end
	return nil
end

local function init(): ()
	-- État pur prêt de façon synchrone sans yield
end

local function start(): ()
	-- Piloté par Main.server.luau
end

local SessionService = table.freeze({
	Init = init,
	Start = start,
	OnPlayerAdded = ensureSession,
	CleanupPlayer = cleanupPlayer,
	EnsureSession = ensureSession,
	GetSession = getSession,
	SetPlayerSessionId = setPlayerSessionId,
	GetPlayersInSession = getPlayersInSession,
	HasActivePlayersInSession = hasActivePlayersInSession,
	GetAllSessionsList = getAllSessionsList,
	GetUnlockedFloor = getUnlockedFloor,
	UnlockFloorForSession = unlockFloorForSession,
	GetAttackSpeedBonus = getAttackSpeedBonus,
	GetEffectiveAttackCooldown = getEffectiveAttackCooldown,
	GetPlayerAttackDamage = getPlayerAttackDamage,
	GetPlayerShardMultiplier = getPlayerShardMultiplier,
	GetPlayerLuckBonus = getPlayerLuckBonus,
	ApplyPlayerStatBonuses = applyPlayerStatBonuses,
	SyncPlayerStats = syncPlayerStats,
	GetAlivePlayerRoot = getAlivePlayerRoot,
	GetShards = getShards,
	AddShards = addShards,
	TrySpendShards = trySpendShards,
	HealPlayer = healPlayer,
	SendHubNotification = sendHubNotification,
	RegisterCombatHandlers = registerCombatHandlers,
	RegisterSummonHandler = registerSummonHandler,
	InvokeSummonForPlayer = invokeSummonForPlayer,
	RegisterSwitchPassiveHandler = registerSwitchPassiveHandler,
	InvokeSwitchPassiveForPlayer = invokeSwitchPassiveForPlayer,
	RegisterMobKilledListener = registerMobKilledListener,
	NotifyMobKilled = notifyMobKilled,
	RegisterSessionChangedListener = registerSessionChangedListener,
	RegisterPlayerTeleportedListener = registerPlayerTeleportedListener,
	NotifyPlayerTeleported = notifyPlayerTeleported,
	FindClosestEnemy = findClosestEnemy,
	DamageEnemy = damageEnemy,
	GetFloorBounds = getFloorBounds,
})

return SessionService
