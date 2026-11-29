--!strict

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local Guard = require(ReplicatedStorage.Shared.Guard)
local RateLimiter = require(ReplicatedStorage.Shared.RateLimiter)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local TroveUtil = require(ReplicatedStorage.Shared.TroveUtil)
local Types = require(ReplicatedStorage.Shared.Types)
local UnitsConfig = require(ReplicatedStorage.Shared.UnitsConfig)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)
local MapService = require(ServerScriptService.Server.Services.MapService)
local SessionService = require(ServerScriptService.Server.Services.SessionService)

type Trove = TroveUtil.Trove
type UnitStats = Types.UnitStats
type TowerId = Types.TowerId
type StaticFloorGeometry = Types.StaticFloorGeometry
type FloorArenaBounds = Types.FloorArenaBounds
type LightningSegment = Types.LightningSegment
type TeleportMenuPayload = Types.TeleportMenuPayload
type EnemyTelegraphPayload = Types.EnemyTelegraphPayload
type DpsDummyUpdatePayload = Types.DpsDummyUpdatePayload
type PlayerSession = SessionService.PlayerCombatSession
type EnemyTargetInfo = SessionService.EnemyTargetInfo

type MobInstance = {
	Id: number,
	SessionId: string,
	TowerId: TowerId,
	FloorIndex: number,
	Stats: UnitStats,
	HP: number,
	MaxHP: number,
	Alive: boolean,
	AttackCooldownRemaining: number,
	IsTelegraphing: boolean,
	TelegraphRemaining: number,
	TelegraphTarget: Player?,
	FlashUntilClock: number,
	SurfaceY: number,
	Part: Part,
	HealthFill: Frame,
	HealthLabel: TextLabel,
	Trove: Trove,
}

type BossAoETelegraph = {
	Center: Vector3,
	Radius: number,
	Damage: number,
	Elapsed: number,
	Duration: number,
	Detonated: boolean,
	OuterDisk: Part,
	InnerDisk: Part,
	Trove: Trove,
}

type WaveSpawnEntry = {
	EnemyKey: string,
	Count: number,
}

type JumpPadState = {
	SessionId: string,
	TowerId: TowerId,
	Part: Part,
	Center: Vector3,
	TargetFloor: number,
	SpawnedAt: number,
	Trove: Trove,
}

type SessionFloorState = {
	SessionId: string,
	TowerId: TowerId,
	FloorIndex: number,
	EntityFolder: Folder,
	Center: Vector3,
	Radius: number,
	SurfaceY: number,
	Started: boolean,
	Cleared: boolean,
	EndlessWave: number,
	HadPlayerPresent: boolean,
	ScaledPlayerCount: number,
	Mobs: { MobInstance },
	ActiveTelegraphs: { BossAoETelegraph },
	JumpPad: JumpPadState?,
	Trove: Trove,
}

type DummyDamageSample = {
	Timestamp: number,
	Amount: number,
}

type SessionRuntime = {
	SessionId: string,
	TimeScale: number,
	SlowEndTime: number,
	RootFolder: Folder,
	ActiveFloors: { [string]: SessionFloorState },
	DummySamples: { DummyDamageSample },
	DummyLastHit: number,
	LastBroadcastDummyDps: number,
	Trove: Trove,
}

type MeleeHitCandidate = {
	Mob: MobInstance,
	FloorState: SessionFloorState,
	FlatDist: number,
	Position: Vector3,
}

local COMBAT_CFG = UnitsConfig.Combat
local TONNERRE_CFG = UnitsConfig.AvatarPassives.Tonnerre

local MAX_COOP_PLAYERS = 5
local COOP_HP_SCALE_PER_EXTRA_PLAYER = 0.6

local PLAYER_ATTACK_DAMAGE = COMBAT_CFG.PlayerAttackDamage
local PLAYER_ATTACK_RANGE = COMBAT_CFG.PlayerAttackRange
local SERVER_DASH_COOLDOWN = COMBAT_CFG.ServerDashCooldown
local DASH_IFRAME_DURATION = COMBAT_CFG.DashDuration
local ENEMY_TELEGRAPH_DURATION = COMBAT_CFG.EnemyTelegraphDuration -- 0.35s
local PERFECT_DASH_WINDOW = COMBAT_CFG.PerfectDashWindow -- 0.25s
local WITCH_TIME_SCALE = COMBAT_CFG.WitchTimeScale -- 0.25
local WITCH_TIME_DURATION = COMBAT_CFG.WitchTimeDuration -- 1.5s
local MELEE_STRIKE_RANGE_TOLERANCE = 3.0
local TELEGRAPH_SERVER_COLOR = Color3.fromRGB(255, 175, 25)
local SHARDS_PER_KILL = COMBAT_CFG.ShardsPerKill

local JUMPPAD_RADIUS = 5.2
local JUMPPAD_HEIGHT = 8.5
local JUMPPAD_TOUCH_DISTANCE = 6.2
local JUMPPAD_SPAWN_GRACE = 0.25
local TELEPORT_DEBOUNCE = 0.25
local VOID_RESCUE_DEBOUNCE = 0.45
local STELE_PROMPT_MARGIN = 6.0

local DUMMY_WINDOW_SECONDS = 5.0
local MAX_THUNDER_STACKS = math.round(TONNERRE_CFG.MaxAttackSpeedBonus / TONNERRE_CFG.AttackSpeedPerHit)

local TOUR1_WAVES: { [number]: { WaveSpawnEntry } } = table.freeze({
	[1] = { { EnemyKey = "Gobelin", Count = 4 } },
	[2] = { { EnemyKey = "GardeOmbre", Count = 3 } },
	[3] = { { EnemyKey = "Gobelin", Count = 4 }, { EnemyKey = "GardeOmbre", Count = 2 } },
	[4] = { { EnemyKey = "SpectreMaudit", Count = 3 }, { EnemyKey = "GardeOmbre", Count = 2 } },
	[5] = { { EnemyKey = "BossChevalier", Count = 1 }, { EnemyKey = "GardeOmbre", Count = 2 } },
	[6] = { { EnemyKey = "SpectreMaudit", Count = 5 } },
	[7] = { { EnemyKey = "SpectreMaudit", Count = 3 }, { EnemyKey = "GardeOmbre", Count = 4 } },
	[8] = { { EnemyKey = "SpectreMaudit", Count = 5 }, { EnemyKey = "GardeOmbre", Count = 3 } },
	[9] = { { EnemyKey = "BossChevalier", Count = 2 }, { EnemyKey = "SpectreMaudit", Count = 3 } },
	[10] = { { EnemyKey = "BossArc", Count = 1 }, { EnemyKey = "GardeOmbre", Count = 2 } },
})

local TOUR2_WAVES: { [number]: { WaveSpawnEntry } } = table.freeze({
	[1] = { { EnemyKey = "SamouraiTonnerre", Count = 4 } },
	[2] = { { EnemyKey = "GolemLame", Count = 3 } },
	[3] = { { EnemyKey = "SamouraiTonnerre", Count = 4 }, { EnemyKey = "GolemLame", Count = 2 } },
	[4] = { { EnemyKey = "SamouraiTonnerre", Count = 5 }, { EnemyKey = "GolemLame", Count = 2 } },
	[5] = { { EnemyKey = "ChampionOrage", Count = 1 }, { EnemyKey = "SamouraiTonnerre", Count = 3 } },
	[6] = { { EnemyKey = "GolemLame", Count = 5 } },
	[7] = { { EnemyKey = "SamouraiTonnerre", Count = 5 }, { EnemyKey = "GolemLame", Count = 3 } },
	[8] = { { EnemyKey = "ChampionOrage", Count = 1 }, { EnemyKey = "GolemLame", Count = 4 } },
	[9] = { { EnemyKey = "ChampionOrage", Count = 2 }, { EnemyKey = "SamouraiTonnerre", Count = 4 } },
	[10] = { { EnemyKey = "SeigneurTonnerre", Count = 1 }, { EnemyKey = "GolemLame", Count = 2 } },
})

local serverTrove: Trove = TroveUtil.new()
local PlayerTroves: { [number]: Trove } = {}
local SteleTroves: { [Instance]: Trove } = {}
local StaticFloors: { [string]: StaticFloorGeometry } = {}
local SessionRuntimes: { [string]: SessionRuntime } = {}

local sessionEntitiesRootRef: Folder? = nil
local dpsDummyPart: BasePart? = nil

local rng = Random.new()
local nextMobId = 0

local startSessionFloorWave: (
	sessionId: string,
	towerId: TowerId,
	floorIndex: number,
	endlessWaveOverride: number?
) -> ()

local function makeFloorKey(towerId: string, floorIndex: number): string
	return string.format("%s:%d", towerId, floorIndex)
end

local function getOrCreateSessionEntitiesRoot(): Folder
	if sessionEntitiesRootRef and sessionEntitiesRootRef.Parent == Workspace then
		return sessionEntitiesRootRef
	end

	local existing = Workspace:FindFirstChild("SessionEntities")
	if existing and existing:IsA("Folder") then
		sessionEntitiesRootRef = existing
		return existing
	end

	local folder = Instance.new("Folder")
	folder.Name = "SessionEntities"
	folder.Parent = Workspace
	serverTrove:Add(folder)
	sessionEntitiesRootRef = folder
	return folder
end

local function computeCoopHpMultiplier(playerCount: number): number
	local clampedPlayers = math.clamp(playerCount, 1, MAX_COOP_PLAYERS)
	return 1 + (COOP_HP_SCALE_PER_EXTRA_PLAYER * (clampedPlayers - 1))
end

local function sendPlayerStats(player: Player, session: PlayerSession): ()
	SessionService.SyncPlayerStats(player, session)
end

local function getAlivePlayerRoot(player: Player): (Model?, Humanoid?, BasePart?)
	return SessionService.GetAlivePlayerRoot(player)
end

local function fireFloorClearedToSession(sessionId: string, towerId: string, floorIndex: number): ()
	local remotes = Remotes.Get()
	for _, player in SessionService.GetPlayersInSession(sessionId) do
		remotes.FloorCleared:FireClient(player, floorIndex, towerId)
	end
end

local function fireLightningToSession(sessionId: string, segments: { LightningSegment }): ()
	local remotes = Remotes.Get()
	for _, player in SessionService.GetPlayersInSession(sessionId) do
		remotes.LightningStrike:FireClient(player, segments)
	end
end

local function fireEnemyTelegraphToSession(
	sessionId: string,
	mobPart: BasePart,
	duration: number,
	baseColor: Color3
): ()
	local remotes = Remotes.Get()
	local payload: EnemyTelegraphPayload = {
		MobPart = mobPart,
		Duration = duration,
		BaseColor = baseColor,
	}
	for _, player in SessionService.GetPlayersInSession(sessionId) do
		remotes.EnemyAttackTelegraph:FireClient(player, payload)
	end
end

local function fireDpsDummyUpdateToSession(sessionId: string, dps: number, lastHit: number, flash: boolean): ()
	local remotes = Remotes.Get()
	local payload: DpsDummyUpdatePayload = {
		Dps = dps,
		LastHit = lastHit,
		Flash = flash,
	}
	for _, player in SessionService.GetPlayersInSession(sessionId) do
		remotes.DpsDummyUpdated:FireClient(player, payload)
	end
end

local function ensureSessionRuntime(sessionId: string): SessionRuntime
	local existing = SessionRuntimes[sessionId]
	if existing then
		return existing
	end

	local runtimeTrove = serverTrove:Extend()
	local rootFolder = Instance.new("Folder")
	rootFolder.Name = string.format("Session_%s", sessionId)
	rootFolder:SetAttribute(WorldConfig.SESSION_ID_ATTRIBUTE, sessionId)
	rootFolder:SetAttribute("TimeScale", 1.0)
	rootFolder.Parent = getOrCreateSessionEntitiesRoot()
	runtimeTrove:Add(rootFolder)

	local created: SessionRuntime = {
		SessionId = sessionId,
		TimeScale = 1.0,
		SlowEndTime = 0,
		RootFolder = rootFolder,
		ActiveFloors = {},
		DummySamples = {},
		DummyLastHit = 0,
		LastBroadcastDummyDps = 0,
		Trove = runtimeTrove,
	}
	SessionRuntimes[sessionId] = created
	return created
end

local function destroySessionRuntime(sessionId: string): ()
	local runtime = SessionRuntimes[sessionId]
	if runtime then
		serverTrove:Remove(runtime.Trove)
		SessionRuntimes[sessionId] = nil
	end
end

local function ensureSessionFloorState(
	sessionId: string,
	towerId: TowerId,
	floorIndex: number
): SessionFloorState?
	local key = makeFloorKey(towerId, floorIndex)
	local staticGeom = StaticFloors[key]
	if not staticGeom then
		return nil
	end

	local runtime = ensureSessionRuntime(sessionId)
	local existing = runtime.ActiveFloors[key]
	if existing then
		return existing
	end

	local floorTrove = runtime.Trove:Extend()
	local entityFolder = Instance.new("Folder")
	entityFolder.Name = string.format("%s_Floor_%d", towerId, floorIndex)
	entityFolder:SetAttribute(WorldConfig.SESSION_ID_ATTRIBUTE, sessionId)
	entityFolder.Parent = runtime.RootFolder
	floorTrove:Add(entityFolder)

	local floorState: SessionFloorState = {
		SessionId = sessionId,
		TowerId = towerId,
		FloorIndex = floorIndex,
		EntityFolder = entityFolder,
		Center = staticGeom.Center,
		Radius = staticGeom.Radius,
		SurfaceY = staticGeom.SurfaceY,
		Started = false,
		Cleared = false,
		EndlessWave = 1,
		HadPlayerPresent = false,
		ScaledPlayerCount = 1,
		Mobs = {},
		ActiveTelegraphs = {},
		JumpPad = nil,
		Trove = floorTrove,
	}

	runtime.ActiveFloors[key] = floorState
	return floorState
end

local function resetSessionFloorState(floorState: SessionFloorState): ()
	local runtime = SessionRuntimes[floorState.SessionId]
	floorState.Trove:Clean()
	table.clear(floorState.Mobs)
	table.clear(floorState.ActiveTelegraphs)
	floorState.JumpPad = nil
	floorState.Started = false
	floorState.Cleared = false
	floorState.EndlessWave = 1
	floorState.HadPlayerPresent = false
	floorState.ScaledPlayerCount = 1

	if runtime and (not floorState.EntityFolder.Parent) then
		local entityFolder = Instance.new("Folder")
		entityFolder.Name = string.format("%s_Floor_%d", floorState.TowerId, floorState.FloorIndex)
		entityFolder:SetAttribute(WorldConfig.SESSION_ID_ATTRIBUTE, floorState.SessionId)
		entityFolder.Parent = runtime.RootFolder
		floorState.Trove:Add(entityFolder)
		floorState.EntityFolder = entityFolder
	end
end

local function isPositionOnStaticFloor(staticGeom: StaticFloorGeometry, position: Vector3): boolean
	local dx = position.X - staticGeom.Center.X
	local dz = position.Z - staticGeom.Center.Z
	local horizontalDist = math.sqrt((dx * dx) + (dz * dz))
	local dy = position.Y - staticGeom.Center.Y
	return horizontalDist <= (staticGeom.Radius + 2.5) and dy >= -5 and dy <= 36
end

local function detectPlayerTowerAndFloor(position: Vector3): (string, number)
	for _, staticGeom in StaticFloors do
		if isPositionOnStaticFloor(staticGeom, position) then
			return staticGeom.TowerId, staticGeom.FloorIndex
		end
	end
	return "", 0
end

local function getSessionPlayersOnFloor(floorState: SessionFloorState): { Player }
	local present: { Player } = {}
	local staticGeom = StaticFloors[makeFloorKey(floorState.TowerId, floorState.FloorIndex)]
	if not staticGeom then
		return present
	end

	for _, player in SessionService.GetPlayersInSession(floorState.SessionId) do
		local _, _, rootPart = getAlivePlayerRoot(player)
		if rootPart and isPositionOnStaticFloor(staticGeom, rootPart.Position) then
			table.insert(present, player)
		end
	end
	return present
end

local function awardShardsToSessionFloorPlayers(
	floorState: SessionFloorState,
	fallbackPlayer: Player?,
	amount: number
): ()
	if amount <= 0 then
		return
	end

	local rewarded: { [Player]: boolean } = {}
	for _, floorPlayer in getSessionPlayersOnFloor(floorState) do
		rewarded[floorPlayer] = true
		local mult = SessionService.GetPlayerShardMultiplier(floorPlayer)
		local scaledAmount = math.max(1, math.round(amount * mult))
		SessionService.AddShards(floorPlayer, scaledAmount)
	end

	if next(rewarded) == nil and fallbackPlayer and fallbackPlayer.Parent == Players then
		local fbSession = SessionService.GetSession(fallbackPlayer)
		if fbSession and fbSession.SessionId == floorState.SessionId then
			local mult = SessionService.GetPlayerShardMultiplier(fallbackPlayer)
			local scaledAmount = math.max(1, math.round(amount * mult))
			SessionService.AddShards(fallbackPlayer, scaledAmount)
		end
	end
end

local function teleportPlayerAndSquadToHub(player: Player, session: PlayerSession, reasonToast: string?): ()
	local character, _, rootPart = getAlivePlayerRoot(player)
	if not character or not rootPart then
		return
	end

	rootPart.AssemblyLinearVelocity = Vector3.zero
	rootPart.AssemblyAngularVelocity = Vector3.zero
	character:PivotTo(WorldConfig.HUB_SPAWN_CFRAME)

	session.CurrentTowerId = ""
	session.CurrentFloor = 0
	session.InAfkZone = false
	sendPlayerStats(player, session)
	SessionService.NotifyPlayerTeleported(player, "", 0)

	if reasonToast then
		SessionService.SendHubNotification(player, reasonToast, Color3.fromRGB(130, 215, 255))
	end
end

local function teleportPlayerAndSquadToFloor(
	player: Player,
	session: PlayerSession,
	towerId: TowerId,
	targetFloor: number,
	applyUpwardBoost: boolean
): boolean
	local def = WorldConfig.GetTowerDefinition(towerId)
	if def.Locked then
		return false
	end

	if targetFloor <= 0 then
		teleportPlayerAndSquadToHub(player, session, nil)
		return true
	end

	local staticGeom = StaticFloors[makeFloorKey(towerId, targetFloor)]
	if not staticGeom then
		return false
	end

	local character, _, rootPart = getAlivePlayerRoot(player)
	if not character or not rootPart then
		return false
	end

	local jitterRight = staticGeom.SpawnOffsetDir:Cross(Vector3.yAxis)
	local lateral = (rng:NextNumber() - 0.5) * 6.0
	local spawnDist = math.min(26, staticGeom.Radius - 12)
	local spawnPos = Vector3.new(
		staticGeom.Center.X + (staticGeom.SpawnOffsetDir.X * spawnDist) + (jitterRight.X * lateral),
		staticGeom.SurfaceY + 4.2,
		staticGeom.Center.Z + (staticGeom.SpawnOffsetDir.Z * spawnDist) + (jitterRight.Z * lateral)
	)
	local lookCenter = Vector3.new(staticGeom.Center.X, spawnPos.Y, staticGeom.Center.Z)

	rootPart.AssemblyAngularVelocity = Vector3.zero
	rootPart.AssemblyLinearVelocity = if applyUpwardBoost then Vector3.new(0, 22, 0) else Vector3.zero
	character:PivotTo(CFrame.lookAt(spawnPos, lookCenter))

	session.CurrentTowerId = towerId
	session.CurrentFloor = targetFloor
	session.InAfkZone = false
	sendPlayerStats(player, session)
	SessionService.NotifyPlayerTeleported(player, towerId, targetFloor)

	local floorState = ensureSessionFloorState(session.SessionId, towerId, targetFloor)
	if floorState then
		if not floorState.Started or floorState.Cleared then
			startSessionFloorWave(session.SessionId, towerId, targetFloor, 1)
		else
			local present = getSessionPlayersOnFloor(floorState)
			if #present > floorState.ScaledPlayerCount then
				floorState.ScaledPlayerCount = math.clamp(#present, 1, MAX_COOP_PLAYERS)
			end
		end
	end

	return true
end

local function respawnPlayerAtHubOnDeath(player: Player, session: PlayerSession): ()
	if session.IsRespawning then
		return
	end

	session.IsRespawning = true
	session.CurrentTowerId = ""
	session.CurrentFloor = 0
	session.InAfkZone = false
	session.HP = session.MaxHP
	session.LastDashTime = 0
	session.LastPerfectDashTriggerTime = -1
	session.DashIFrameEndTime = 0
	session.ThunderStacks = 0
	session.ThunderHitCount = 0
	sendPlayerStats(player, session)

	task.defer(function()
		if player.Parent == Players then
			player:LoadCharacter()
		end
	end)
end

local function damagePlayer(player: Player, amount: number): ()
	local session = SessionService.GetSession(player)
	if not session or session.IsRespawning or session.HP <= 0 then
		return
	end

	session.LastCombatClock = os.clock()
	session.HP = math.max(0, session.HP - amount)

	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	if humanoid and session.HP > 0 then
		humanoid.Health = session.HP
	end

	sendPlayerStats(player, session)

	if session.HP <= 0 then
		respawnPlayerAtHubOnDeath(player, session)
	end
end

local function triggerPerfectDash(
	session: SessionRuntime,
	floorState: SessionFloorState,
	dodgingPlayer: Player,
	playerState: PlayerSession,
	now: number
): ()
	session.TimeScale = WITCH_TIME_SCALE
	session.SlowEndTime = now + WITCH_TIME_DURATION
	if session.RootFolder.Parent then
		session.RootFolder:SetAttribute("TimeScale", WITCH_TIME_SCALE)
	end

	if playerState.LastPerfectDashTriggerTime == playerState.LastDashTime then
		return
	end
	playerState.LastPerfectDashTriggerTime = playerState.LastDashTime

	local remotes = Remotes.Get()
	local notified: { [Player]: boolean } = {}
	if dodgingPlayer.Parent == Players then
		notified[dodgingPlayer] = true
		remotes.PerfectDashTriggered:FireClient(dodgingPlayer, WITCH_TIME_DURATION)
	end
	for _, member in getSessionPlayersOnFloor(floorState) do
		if not notified[member] and member.Parent == Players then
			notified[member] = true
			remotes.PerfectDashTriggered:FireClient(member, WITCH_TIME_DURATION)
		end
	end
end

local function resolveEnemyStrikeOnPlayer(
	session: SessionRuntime,
	floorState: SessionFloorState,
	victim: Player,
	damage: number,
	now: number
): ()
	local playerState = SessionService.GetSession(victim)
	if not playerState or playerState.IsRespawning or playerState.HP <= 0 then
		return
	end

	if playerState.LastDashTime > 0 and (now - playerState.LastDashTime) <= PERFECT_DASH_WINDOW then
		triggerPerfectDash(session, floorState, victim, playerState, now)
		return
	end

	if now < playerState.DashIFrameEndTime then
		return
	end

	damagePlayer(victim, damage)
end

local function onCharacterAdded(player: Player, character: Model, session: PlayerSession, charTrove: Trove): ()
	charTrove:Clean()

	local defaultHealthScript = character:FindFirstChild("Health")
	if defaultHealthScript and defaultHealthScript:IsA("BaseScript") then
		defaultHealthScript:Destroy()
	end

	charTrove:Add(character.ChildAdded:Connect(function(child: Instance)
		if child.Name == "Health" and child:IsA("BaseScript") then
			task.defer(function()
				if child.Parent then
					child:Destroy()
				end
			end)
		end
	end))

	local humanoid = character:WaitForChild("Humanoid", 10)
	local rootPart = character:WaitForChild("HumanoidRootPart", 10)
	if not humanoid or not humanoid:IsA("Humanoid") or not rootPart or not rootPart:IsA("BasePart") then
		return
	end

	session.IsRespawning = false
	session.HP = session.MaxHP
	session.CurrentTowerId = ""
	session.CurrentFloor = 0
	session.InAfkZone = false
	session.LastDashTime = 0
	session.LastPerfectDashTriggerTime = -1
	session.DashIFrameEndTime = 0
	session.ThunderStacks = 0
	session.ThunderHitCount = 0
	humanoid.MaxHealth = session.MaxHP
	humanoid.Health = session.HP

	character:PivotTo(WorldConfig.HUB_SPAWN_CFRAME)
	rootPart.AssemblyLinearVelocity = Vector3.zero
	rootPart.AssemblyAngularVelocity = Vector3.zero

	sendPlayerStats(player, session)

	charTrove:Add(humanoid.Died:Connect(function()
		if not session.IsRespawning then
			respawnPlayerAtHubOnDeath(player, session)
		end
	end))
end

local function onPlayerAdded(player: Player): ()
	if PlayerTroves[player.UserId] then
		return
	end

	local playerTrove = serverTrove:Extend()
	local charTrove = playerTrove:Extend()
	PlayerTroves[player.UserId] = playerTrove

	local session = SessionService.EnsureSession(player)
	ensureSessionRuntime(session.SessionId)
	sendPlayerStats(player, session)

	playerTrove:Add(player.CharacterAdded:Connect(function(character: Model)
		onCharacterAdded(player, character, session, charTrove)
	end))

	if player.Character then
		playerTrove:Add(task.spawn(onCharacterAdded, player, player.Character, session, charTrove))
	end
end

local function cleanupPlayer(player: Player): ()
	local session = SessionService.GetSession(player)
	local sessionId = if session then session.SessionId else tostring(player.UserId)

	local playerTrove = PlayerTroves[player.UserId]
	if playerTrove then
		serverTrove:Remove(playerTrove)
		PlayerTroves[player.UserId] = nil
	end

	if not SessionService.HasActivePlayersInSession(sessionId, player.UserId) then
		destroySessionRuntime(sessionId)
	end
end

local function createMobBillboard(mobPart: Part, stats: UnitStats, scaledMaxHp: number): (Frame, TextLabel)
	local isArcBoss = stats.AoERadius ~= nil
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "MobBillboard"
	billboard.Size = if isArcBoss then UDim2.fromOffset(195, 46) else UDim2.fromOffset(145, 40)
	billboard.StudsOffset = Vector3.new(0, (stats.Size.Y * 0.5) + 2.2, 0)
	billboard.AlwaysOnTop = true
	billboard.MaxDistance = 140

	local nameAndHpLabel = Instance.new("TextLabel")
	nameAndHpLabel.Name = "HealthLabel"
	nameAndHpLabel.Size = UDim2.new(1, 0, 0, 22)
	nameAndHpLabel.Position = UDim2.fromOffset(0, 0)
	nameAndHpLabel.BackgroundTransparency = 1
	nameAndHpLabel.Font = Enum.Font.GothamBold
	nameAndHpLabel.TextColor3 = if isArcBoss then Color3.fromRGB(255, 195, 195) else Color3.fromRGB(255, 255, 255)
	nameAndHpLabel.TextStrokeTransparency = 0.3
	nameAndHpLabel.TextSize = if isArcBoss then 14 else 13
	nameAndHpLabel.Text = string.format("%s (%d/%d)", stats.Name, scaledMaxHp, scaledMaxHp)
	nameAndHpLabel.Parent = billboard

	local barBackground = Instance.new("Frame")
	barBackground.Name = "BarBackground"
	barBackground.Size = UDim2.new(1, -10, 0, if isArcBoss then 12 else 10)
	barBackground.Position = UDim2.fromOffset(5, 24)
	barBackground.BackgroundColor3 = Color3.fromRGB(35, 35, 35)
	barBackground.BorderSizePixel = 0
	barBackground.Parent = billboard

	local barCorner = Instance.new("UICorner")
	barCorner.CornerRadius = UDim.new(0, 4)
	barCorner.Parent = barBackground

	local barFill = Instance.new("Frame")
	barFill.Name = "BarFill"
	barFill.Size = UDim2.fromScale(1, 1)
	barFill.BackgroundColor3 = Color3.fromRGB(75, 215, 85)
	barFill.BorderSizePixel = 0
	barFill.Parent = barBackground

	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(0, 4)
	fillCorner.Parent = barFill

	billboard.Parent = mobPart
	return barFill, nameAndHpLabel
end

local function updateMobBillboard(mob: MobInstance): ()
	local ratio = math.clamp(mob.HP / math.max(1, mob.MaxHP), 0, 1)
	mob.HealthFill.Size = UDim2.fromScale(ratio, 1)
	if ratio > 0.5 then
		mob.HealthFill.BackgroundColor3 = Color3.fromRGB(75, 215, 85)
	elseif ratio > 0.25 then
		mob.HealthFill.BackgroundColor3 = Color3.fromRGB(240, 185, 50)
	else
		mob.HealthFill.BackgroundColor3 = Color3.fromRGB(225, 60, 60)
	end
	mob.HealthLabel.Text = string.format("%s (%d/%d)", mob.Stats.Name, math.ceil(mob.HP), mob.MaxHP)
end

local function scaleActiveFloorMobs(floorState: SessionFloorState, newPlayerCount: number): ()
	local clamped = math.clamp(newPlayerCount, 1, MAX_COOP_PLAYERS)
	if clamped <= floorState.ScaledPlayerCount then
		return
	end

	floorState.ScaledPlayerCount = clamped
	local hpMultiplier = computeCoopHpMultiplier(clamped)

	for _, mob in floorState.Mobs do
		if mob.Alive and mob.Part.Parent then
			local hpRatio = math.clamp(mob.HP / math.max(1, mob.MaxHP), 0, 1)
			local newMaxHp = math.max(1, math.round(mob.Stats.MaxHP * hpMultiplier))
			mob.MaxHP = newMaxHp
			mob.HP = math.max(1, math.round(newMaxHp * hpRatio))
			updateMobBillboard(mob)
		end
	end
end

local function activateJumpPadForPlayer(
	player: Player,
	floorState: SessionFloorState,
	padState: JumpPadState
): ()
	local session = SessionService.GetSession(player)
	if not session or session.SessionId ~= padState.SessionId then
		return
	end

	local now = os.clock()
	if (now - session.LastTeleportTime) < TELEPORT_DEBOUNCE or (now - padState.SpawnedAt) < JUMPPAD_SPAWN_GRACE then
		return
	end

	local _, _, rootPart = getAlivePlayerRoot(player)
	if not rootPart then
		return
	end

	local dx = rootPart.Position.X - padState.Center.X
	local dz = rootPart.Position.Z - padState.Center.Z
	local dy = math.abs(rootPart.Position.Y - padState.Center.Y)
	local horizontalDist = math.sqrt((dx * dx) + (dz * dz))
	if horizontalDist > (JUMPPAD_TOUCH_DISTANCE + 2.5) or dy > (JUMPPAD_HEIGHT + 5.0) then
		return
	end

	session.LastTeleportTime = now

	local moved = teleportPlayerAndSquadToFloor(player, session, padState.TowerId, padState.TargetFloor, true)
	if moved then
		if #getSessionPlayersOnFloor(floorState) == 0 then
			resetSessionFloorState(floorState)
		end
	end
end

local function spawnFloorJumpPad(floorState: SessionFloorState, targetFloor: number): ()
	if floorState.JumpPad then
		return
	end

	local padTrove = floorState.Trove:Extend()
	local padCenter = Vector3.new(
		floorState.Center.X,
		floorState.SurfaceY + (JUMPPAD_HEIGHT * 0.5),
		floorState.Center.Z
	)

	local jumpPad = Instance.new("Part")
	jumpPad.Name = "JumpPad"
	jumpPad.Shape = Enum.PartType.Cylinder
	jumpPad.Size = Vector3.new(JUMPPAD_HEIGHT, JUMPPAD_RADIUS * 2, JUMPPAD_RADIUS * 2)
	jumpPad.CFrame = CFrame.new(padCenter) * CFrame.Angles(0, 0, math.rad(90))
	jumpPad.Anchored = true
	jumpPad.CanCollide = false
	jumpPad.CanTouch = true
	jumpPad.CanQuery = false
	jumpPad.CastShadow = false
	jumpPad.Material = Enum.Material.SmoothPlastic
	jumpPad.BrickColor = BrickColor.new("Lime green")
	jumpPad.Transparency = 0.42

	local padBillboard = Instance.new("BillboardGui")
	padBillboard.Name = "JumpPadBillboard"
	padBillboard.Size = UDim2.fromOffset(210, 34)
	padBillboard.StudsOffset = Vector3.new(0, (JUMPPAD_HEIGHT * 0.5) + 1.6, 0)
	padBillboard.AlwaysOnTop = true
	padBillboard.MaxDistance = 135

	local padLabel = Instance.new("TextLabel")
	padLabel.Size = UDim2.fromScale(1, 1)
	padLabel.BackgroundTransparency = 1
	padLabel.Font = Enum.Font.GothamBold
	padLabel.TextColor3 = Color3.fromRGB(140, 255, 150)
	padLabel.TextStrokeTransparency = 0.3
	padLabel.TextSize = 14
	padLabel.Text = if targetFloor > 0
		then string.format("Courant Ascendant -> Étage %d", targetFloor)
		else "Tour Conquise ! -> Retour Hub"
	padLabel.Parent = padBillboard
	padBillboard.Parent = jumpPad

	WorldConfig.TagDynamicSessionEntity(jumpPad, floorState.SessionId)
	jumpPad.Parent = floorState.EntityFolder
	padTrove:Add(jumpPad)

	local padState: JumpPadState = {
		SessionId = floorState.SessionId,
		TowerId = floorState.TowerId,
		Part = jumpPad,
		Center = Vector3.new(floorState.Center.X, floorState.SurfaceY, floorState.Center.Z),
		TargetFloor = targetFloor,
		SpawnedAt = os.clock(),
		Trove = padTrove,
	}

	padTrove:Add(jumpPad.Touched:Connect(function(hit: BasePart)
		local character = hit.Parent
		if not character then
			return
		end
		local player = Players:GetPlayerFromCharacter(character)
		if player and RateLimiter.Allow(player, "JumpPadTouch", 6, 4.0) then
			activateJumpPadForPlayer(player, floorState, padState)
		end
	end))

	floorState.JumpPad = padState
end

local function clearFloorTelegraphs(floorState: SessionFloorState): ()
	for _, telegraph in floorState.ActiveTelegraphs do
		floorState.Trove:Remove(telegraph.Trove)
	end
	table.clear(floorState.ActiveTelegraphs)
end

local function checkFloorCleared(floorState: SessionFloorState): ()
	if floorState.Cleared then
		return
	end

	for _, mob in floorState.Mobs do
		if mob.Alive then
			return
		end
	end

	floorState.Cleared = true
	clearFloorTelegraphs(floorState)
	fireFloorClearedToSession(floorState.SessionId, floorState.TowerId, floorState.FloorIndex)

	local def = WorldConfig.GetTowerDefinition(floorState.TowerId)

	if def.IsEndless then
		local completedWave = floorState.EndlessWave
		local nextWave = completedWave + 1
		for _, p in getSessionPlayersOnFloor(floorState) do
			SessionService.SendHubNotification(
				p,
				string.format("Tour 4 — Vague %d vaincue ! Vague %d dans 2s...", completedWave, nextWave),
				Color3.fromRGB(95, 235, 255)
			)
		end

		local nextWaveThread = task.delay(2.0, function()
			if #getSessionPlayersOnFloor(floorState) > 0 then
				startSessionFloorWave(floorState.SessionId, floorState.TowerId, floorState.FloorIndex, nextWave)
			else
				resetSessionFloorState(floorState)
			end
		end)
		floorState.Trove:Add(nextWaveThread)
		return
	end

	SessionService.UnlockFloorForSession(floorState.SessionId, floorState.TowerId, floorState.FloorIndex, def.FloorCount)
	local targetFloor = if floorState.FloorIndex < def.FloorCount then (floorState.FloorIndex + 1) else 0
	spawnFloorJumpPad(floorState, targetFloor)
end

local function spawnBossAoETelegraph(floorState: SessionFloorState, mob: MobInstance, targetPos: Vector3): ()
	local radius = mob.Stats.AoERadius or 13
	local duration = mob.Stats.AoETelegraphDuration or 1.2

	local centerOffset = Vector3.new(targetPos.X - floorState.Center.X, 0, targetPos.Z - floorState.Center.Z)
	local maxCenterDist = math.max(0, floorState.Radius - (radius * 0.65))
	local clampedX = targetPos.X
	local clampedZ = targetPos.Z
	if centerOffset.Magnitude > maxCenterDist and centerOffset.Magnitude > 0.001 then
		local clamped = centerOffset.Unit * maxCenterDist
		clampedX = floorState.Center.X + clamped.X
		clampedZ = floorState.Center.Z + clamped.Z
	end

	local aoeTrove = floorState.Trove:Extend()
	local aoeCenter = Vector3.new(clampedX, floorState.SurfaceY, clampedZ)

	local outerDisk = Instance.new("Part")
	outerDisk.Name = "BossAoEZone"
	outerDisk.Shape = Enum.PartType.Cylinder
	outerDisk.Size = Vector3.new(0.14, radius * 2, radius * 2)
	outerDisk.CFrame = CFrame.new(aoeCenter.X, floorState.SurfaceY + 0.08, aoeCenter.Z)
		* CFrame.Angles(0, 0, math.rad(90))
	outerDisk.Anchored = true
	outerDisk.CanCollide = false
	outerDisk.CanTouch = false
	outerDisk.CanQuery = false
	outerDisk.CastShadow = false
	outerDisk.Material = Enum.Material.SmoothPlastic
	outerDisk.BrickColor = BrickColor.new("Crimson")
	outerDisk.Transparency = 0.6
	WorldConfig.TagDynamicSessionEntity(outerDisk, floorState.SessionId)
	outerDisk.Parent = floorState.EntityFolder
	aoeTrove:Add(outerDisk)

	local innerDisk = Instance.new("Part")
	innerDisk.Name = "BossAoEFill"
	innerDisk.Shape = Enum.PartType.Cylinder
	innerDisk.Size = Vector3.new(0.2, 0.5, 0.5)
	innerDisk.CFrame = CFrame.new(aoeCenter.X, floorState.SurfaceY + 0.14, aoeCenter.Z)
		* CFrame.Angles(0, 0, math.rad(90))
	innerDisk.Anchored = true
	innerDisk.CanCollide = false
	innerDisk.CanTouch = false
	innerDisk.CanQuery = false
	innerDisk.CastShadow = false
	innerDisk.Material = Enum.Material.SmoothPlastic
	innerDisk.BrickColor = BrickColor.new("Really red")
	innerDisk.Transparency = 0.35
	WorldConfig.TagDynamicSessionEntity(innerDisk, floorState.SessionId)
	innerDisk.Parent = floorState.EntityFolder
	aoeTrove:Add(innerDisk)

	local telegraph: BossAoETelegraph = {
		Center = aoeCenter,
		Radius = radius,
		Damage = mob.Stats.Damage,
		Elapsed = 0,
		Duration = duration,
		Detonated = false,
		OuterDisk = outerDisk,
		InnerDisk = innerDisk,
		Trove = aoeTrove,
	}

	table.insert(floorState.ActiveTelegraphs, telegraph)
end

local function updateFloorTelegraphs(
	session: SessionRuntime,
	floorState: SessionFloorState,
	enemyDt: number,
	now: number
): ()
	if #floorState.ActiveTelegraphs == 0 then
		return
	end

	for idx = #floorState.ActiveTelegraphs, 1, -1 do
		local telegraph = floorState.ActiveTelegraphs[idx]
		telegraph.Elapsed += enemyDt
		local elapsed = telegraph.Elapsed

		if not telegraph.Detonated then
			if elapsed >= telegraph.Duration then
				telegraph.Detonated = true
				local fullDiameter = telegraph.Radius * 2
				telegraph.InnerDisk.Size = Vector3.new(0.32, fullDiameter, fullDiameter)
				telegraph.InnerDisk.Color = Color3.fromRGB(255, 95, 95)
				telegraph.InnerDisk.Transparency = 0.12
				telegraph.OuterDisk.Transparency = 0.25

				for _, player in getSessionPlayersOnFloor(floorState) do
					local _, _, rootPart = getAlivePlayerRoot(player)
					if rootPart then
						local dx = rootPart.Position.X - telegraph.Center.X
						local dz = rootPart.Position.Z - telegraph.Center.Z
						local flatDist = math.sqrt((dx * dx) + (dz * dz))
						if flatDist <= (telegraph.Radius + 0.8) then
							resolveEnemyStrikeOnPlayer(session, floorState, player, telegraph.Damage, now)
						end
					end
				end
			else
				local alpha = math.clamp(elapsed / telegraph.Duration, 0.03, 1)
				local currentDiam = (telegraph.Radius * 2) * alpha
				telegraph.InnerDisk.Size = Vector3.new(0.2, currentDiam, currentDiam)
			end
		elseif elapsed >= (telegraph.Duration + 0.14) then
			table.remove(floorState.ActiveTelegraphs, idx)
			floorState.Trove:Remove(telegraph.Trove)
		end
	end
end

local function spawnMob(
	floorState: SessionFloorState,
	enemyKey: string,
	spawnPosition: Vector3,
	hpMultiplier: number
): MobInstance
	local stats = UnitsConfig.Enemies[enemyKey]
	assert(stats ~= nil, string.format("[CombatService] Ennemi inconnu dans UnitsConfig: %s", enemyKey))

	nextMobId += 1
	local mobTrove = floorState.Trove:Extend()
	local scaledMaxHp = math.max(1, math.round(stats.MaxHP * hpMultiplier))

	local mobPart = Instance.new("Part")
	mobPart.Name = string.format("%s_%d", enemyKey, nextMobId)
	mobPart.Shape = Enum.PartType.Block
	mobPart.Size = stats.Size
	mobPart.BrickColor = stats.Color
	mobPart.Material = Enum.Material.SmoothPlastic
	mobPart.TopSurface = Enum.SurfaceType.Smooth
	mobPart.BottomSurface = Enum.SurfaceType.Smooth
	mobPart.Anchored = true
	mobPart.CanCollide = false
	mobPart.CanTouch = false
	mobPart.CanQuery = true

	local centerPos = Vector3.new(spawnPosition.X, floorState.SurfaceY + (stats.Size.Y * 0.5), spawnPosition.Z)
	local lookTarget = Vector3.new(floorState.Center.X, centerPos.Y, floorState.Center.Z)
	if (lookTarget - centerPos).Magnitude < 0.01 then
		lookTarget = centerPos + Vector3.new(0, 0, 1)
	end
	mobPart.CFrame = CFrame.lookAt(centerPos, lookTarget)

	local healthFill, healthLabel = createMobBillboard(mobPart, stats, scaledMaxHp)
	WorldConfig.TagDynamicSessionEntity(mobPart, floorState.SessionId)
	mobPart.Parent = floorState.EntityFolder
	mobTrove:Add(mobPart)

	local mob: MobInstance = {
		Id = nextMobId,
		SessionId = floorState.SessionId,
		TowerId = floorState.TowerId,
		FloorIndex = floorState.FloorIndex,
		Stats = stats,
		HP = scaledMaxHp,
		MaxHP = scaledMaxHp,
		Alive = true,
		AttackCooldownRemaining = stats.Cooldown * 0.5,
		IsTelegraphing = false,
		TelegraphRemaining = 0,
		TelegraphTarget = nil,
		FlashUntilClock = 0,
		SurfaceY = floorState.SurfaceY,
		Part = mobPart,
		HealthFill = healthFill,
		HealthLabel = healthLabel,
		Trove = mobTrove,
	}

	return mob
end

local function buildWaveSpawnsForFloor(
	towerId: TowerId,
	floorIndex: number,
	endlessWave: number
): ({ WaveSpawnEntry }, number)
	if towerId == "Tour1" then
		local entries: { WaveSpawnEntry } = TOUR1_WAVES[floorIndex] or { { EnemyKey = "Gobelin", Count = 4 } }
		local floorScale = 1 + ((floorIndex - 1) * 0.14)
		return entries, floorScale
	elseif towerId == "Tour2" then
		local entries: { WaveSpawnEntry } = TOUR2_WAVES[floorIndex] or { { EnemyKey = "SamouraiTonnerre", Count = 4 } }
		local floorScale = 1 + ((floorIndex - 1) * 0.16)
		return entries, floorScale
	elseif towerId == "Tour4" then
		local waveScale = 1 + ((endlessWave - 1) * 0.25)
		local spawns: { WaveSpawnEntry } = {}
		local baseCount = math.clamp(3 + (endlessWave // 2), 3, 8)
		if endlessWave % 5 == 0 then
			table.insert(spawns, { EnemyKey = "BossArc", Count = 1 })
			table.insert(spawns, { EnemyKey = "SpectreMaudit", Count = 2 })
		elseif endlessWave % 2 == 0 then
			table.insert(spawns, { EnemyKey = "SamouraiTonnerre", Count = baseCount })
			table.insert(spawns, { EnemyKey = "GolemLame", Count = 2 })
		else
			table.insert(spawns, { EnemyKey = "Gobelin", Count = baseCount })
			table.insert(spawns, { EnemyKey = "GardeOmbre", Count = 2 })
		end
		return spawns, waveScale
	end

	return { { EnemyKey = "Gobelin", Count = 3 } }, 1.0
end

startSessionFloorWave = function(
	sessionId: string,
	towerId: TowerId,
	floorIndex: number,
	endlessWaveOverride: number?
): ()
	local def = WorldConfig.GetTowerDefinition(towerId)
	if def.Locked then
		return
	end

	local floorState = ensureSessionFloorState(sessionId, towerId, floorIndex)
	local staticGeom = StaticFloors[makeFloorKey(towerId, floorIndex)]
	if not floorState or not staticGeom then
		return
	end

	local runtime = ensureSessionRuntime(sessionId)
	floorState.Trove:Clean()
	table.clear(floorState.Mobs)
	table.clear(floorState.ActiveTelegraphs)
	floorState.JumpPad = nil

	if not floorState.EntityFolder.Parent then
		local entityFolder = Instance.new("Folder")
		entityFolder.Name = string.format("%s_Floor_%d", towerId, floorIndex)
		entityFolder:SetAttribute(WorldConfig.SESSION_ID_ATTRIBUTE, sessionId)
		entityFolder.Parent = runtime.RootFolder
		floorState.Trove:Add(entityFolder)
		floorState.EntityFolder = entityFolder
	end

	floorState.Started = true
	floorState.Cleared = false
	floorState.EndlessWave = endlessWaveOverride or 1

	local playersOnFloor = getSessionPlayersOnFloor(floorState)
	local initialPlayers = math.clamp(math.max(1, #playersOnFloor), 1, MAX_COOP_PLAYERS)
	floorState.HadPlayerPresent = (#playersOnFloor > 0)
	floorState.ScaledPlayerCount = initialPlayers

	local spawns, floorDifficultyScale = buildWaveSpawnsForFloor(towerId, floorIndex, floorState.EndlessWave)
	local hpMultiplier = computeCoopHpMultiplier(initialPlayers) * floorDifficultyScale

	local totalToSpawn = 0
	for _, entry in spawns do
		totalToSpawn += entry.Count
	end

	local awayFromEntrance = -staticGeom.SpawnOffsetDir
	local rightDir = awayFromEntrance:Cross(Vector3.yAxis)
	local arcBaseCenter = floorState.Center + (awayFromEntrance * 12)
	local spawnIndex = 0
	local spawnRadius = if totalToSpawn > 1 then 16 else 0

	for _, entry in spawns do
		for _ = 1, entry.Count do
			spawnIndex += 1
			local spawnPos: Vector3
			if totalToSpawn == 1 then
				spawnPos = Vector3.new(arcBaseCenter.X, floorState.SurfaceY, arcBaseCenter.Z)
			else
				local angle = ((spawnIndex - 1) / math.max(1, totalToSpawn - 1) - 0.5) * (math.pi * 0.85)
				local lateralOffset = math.sin(angle) * spawnRadius * 1.25
				local depthOffset = (1 - math.cos(angle)) * (spawnRadius * 0.45)
				local offsetVec = (rightDir * lateralOffset) - (awayFromEntrance * depthOffset)
				spawnPos = Vector3.new(
					arcBaseCenter.X + offsetVec.X,
					floorState.SurfaceY,
					arcBaseCenter.Z + offsetVec.Z
				)
			end

			local mob = spawnMob(floorState, entry.EnemyKey, spawnPos, hpMultiplier)
			table.insert(floorState.Mobs, mob)
		end
	end
end

local function findClosestSessionPlayerOnFloor(
	floorState: SessionFloorState,
	fromPos: Vector3
): (Player?, BasePart?, number)
	local closestPlayer: Player? = nil
	local closestRoot: BasePart? = nil
	local closestDistance = math.huge

	for _, player in getSessionPlayersOnFloor(floorState) do
		local _, _, rootPart = getAlivePlayerRoot(player)
		if rootPart then
			local pos = rootPart.Position
			local mobDx = pos.X - fromPos.X
			local mobDz = pos.Z - fromPos.Z
			local flatDist = math.sqrt((mobDx * mobDx) + (mobDz * mobDz))
			if flatDist < closestDistance then
				closestDistance = flatDist
				closestPlayer = player
				closestRoot = rootPart
			end
		end
	end

	return closestPlayer, closestRoot, closestDistance
end

local function computeSessionDummyDps(runtime: SessionRuntime, now: number): number
	local totalRecent = 0
	for idx = #runtime.DummySamples, 1, -1 do
		local sample = runtime.DummySamples[idx]
		if (now - sample.Timestamp) > DUMMY_WINDOW_SECONDS then
			table.remove(runtime.DummySamples, idx)
		else
			totalRecent += sample.Amount
		end
	end
	return math.round(totalRecent / DUMMY_WINDOW_SECONDS)
end

local function tryHitHubDpsDummy(
	player: Player,
	session: PlayerSession,
	origin: Vector3,
	forward: Vector3,
	now: number
): boolean
	if session.CurrentFloor ~= 0 or not dpsDummyPart or not dpsDummyPart.Parent then
		return false
	end

	local dummyPos = dpsDummyPart.Position
	local delta = dummyPos - origin
	if math.abs(delta.Y) > 10 then
		return false
	end

	local flatDelta = Vector3.new(delta.X, 0, delta.Z)
	local flatDist = flatDelta.Magnitude
	local effectiveDist = math.max(0, flatDist - (dpsDummyPart.Size.X * 0.4))
	if effectiveDist > PLAYER_ATTACK_RANGE then
		return false
	end

	local isInFront = if flatDist < 2.8 then true else ((flatDelta / flatDist):Dot(forward) >= 0.05)
	if not isInFront then
		return false
	end

	local runtime = ensureSessionRuntime(session.SessionId)
	local playerAttackDmg = SessionService.GetPlayerAttackDamage(player)
	local hitAmount = playerAttackDmg
	table.insert(runtime.DummySamples, {
		Timestamp = now,
		Amount = hitAmount,
	})

	session.LastCombatClock = now
	if session.EquippedPassive == "Tonnerre" then
		session.ThunderStacks = math.min(MAX_THUNDER_STACKS, session.ThunderStacks + 1)
		session.ThunderHitCount += 1
		sendPlayerStats(player, session)

		if (session.ThunderHitCount % TONNERRE_CFG.ChainEveryHits) == 0 then
			local chainDmg = playerAttackDmg * TONNERRE_CFG.ChainDamageMultiplier
			table.insert(runtime.DummySamples, {
				Timestamp = now,
				Amount = chainDmg,
			})
			hitAmount += chainDmg
			fireLightningToSession(session.SessionId, {
				{ From = origin, To = dummyPos },
			})
		end
	end

	runtime.DummyLastHit = math.round(hitAmount)
	local currentDps = computeSessionDummyDps(runtime, now)
	runtime.LastBroadcastDummyDps = currentDps
	fireDpsDummyUpdateToSession(session.SessionId, currentDps, runtime.DummyLastHit, true)

	return true
end

local function updateWaveAndWorldLoop(dt: number): ()
	local now = os.clock()

	-- 1. Boucle Joueurs : Filet de sécurité (<2s), Zone AFK, détection d'étage, déclenchement vague & JumpPads
	for _, player in Players:GetPlayers() do
		local session = SessionService.GetSession(player)
		if not session then
			continue
		end

		if session.ThunderStacks > 0 and (now - session.LastCombatClock) >= TONNERRE_CFG.ResetOutOfCombatSeconds then
			session.ThunderStacks = 0
			session.ThunderHitCount = 0
			sendPlayerStats(player, session)
		end

		local _, _, rootPart = getAlivePlayerRoot(player)
		if not rootPart then
			continue
		end

		local pos = rootPart.Position

		local minAllowedY = WorldConfig.VOID_MIN_Y
		if session.CurrentTowerId ~= "" and session.CurrentFloor > 0 then
			local currentGeom = StaticFloors[makeFloorKey(session.CurrentTowerId, session.CurrentFloor)]
			if currentGeom then
				minAllowedY = math.max(minAllowedY, currentGeom.SurfaceY - WorldConfig.FLOOR_FALL_MARGIN)
			end
		end

		if pos.Y < minAllowedY and (now - session.LastTeleportTime) >= VOID_RESCUE_DEBOUNCE then
			session.LastTeleportTime = now
			teleportPlayerAndSquadToHub(
				player,
				session,
				"Filet de sécurité : Retour automatique au Hub Central."
			)
			continue
		end

		local detectedTower, detectedFloor = detectPlayerTowerAndFloor(pos)
		local inAfk = (detectedFloor == 0) and WorldConfig.IsPointInAfkZone(pos)

		if
			detectedTower ~= session.CurrentTowerId
			or detectedFloor ~= session.CurrentFloor
			or inAfk ~= session.InAfkZone
		then
			local enteredAfk = inAfk and (not session.InAfkZone)
			session.CurrentTowerId = detectedTower
			session.CurrentFloor = detectedFloor
			session.InAfkZone = inAfk
			sendPlayerStats(player, session)

			if enteredAfk then
				SessionService.SendHubNotification(
					player,
					"Zone AFK Active : Présence détectée (Bonus +50% prêt) !",
					Color3.fromRGB(95, 245, 145)
				)
			end
		end

		if detectedFloor > 0 then
			local towerId = Guard.AsTowerId(detectedTower)
			if towerId ~= nil then
				local def = WorldConfig.GetTowerDefinition(towerId)
				if not def.Locked then
					local floorState = ensureSessionFloorState(session.SessionId, towerId, detectedFloor)
					if floorState then
						if not floorState.Started and not floorState.Cleared then
							startSessionFloorWave(session.SessionId, towerId, detectedFloor, 1)
						end

						local padState = floorState.JumpPad
						if padState and (now - padState.SpawnedAt) >= JUMPPAD_SPAWN_GRACE then
							local dx = pos.X - padState.Center.X
							local dz = pos.Z - padState.Center.Z
							local dy = math.abs(pos.Y - padState.Center.Y)
							local horizontalDist = math.sqrt((dx * dx) + (dz * dz))
							if horizontalDist < JUMPPAD_TOUCH_DISTANCE and dy <= (JUMPPAD_HEIGHT + 4) then
								activateJumpPadForPlayer(player, floorState, padState)
							end
						end
					end
				end
			end
		end
	end

	-- 2. Boucle IA & Mannequin DPS isolée strictement par SessionId
	for _, session in SessionRuntimes do
		if #session.DummySamples > 0 then
			local currentDps = computeSessionDummyDps(session, now)
			if currentDps ~= session.LastBroadcastDummyDps then
				session.LastBroadcastDummyDps = currentDps
				fireDpsDummyUpdateToSession(session.SessionId, currentDps, session.DummyLastHit, false)
			end
		end

		if session.SlowEndTime > 0 and now >= session.SlowEndTime then
			session.TimeScale = 1.0
			session.SlowEndTime = 0
			if session.RootFolder.Parent then
				session.RootFolder:SetAttribute("TimeScale", 1.0)
			end
		end

		local enemyDt = dt * session.TimeScale

		for _, floorState in session.ActiveFloors do
			if not floorState.Started or floorState.Cleared then
				continue
			end

			local playersOnFloor = getSessionPlayersOnFloor(floorState)
			local playerCount = #playersOnFloor

			if playerCount > 0 then
				floorState.HadPlayerPresent = true
				if playerCount > floorState.ScaledPlayerCount then
					scaleActiveFloorMobs(floorState, playerCount)
				end
			elseif floorState.HadPlayerPresent then
				resetSessionFloorState(floorState)
				continue
			end

			updateFloorTelegraphs(session, floorState, enemyDt, now)

			local staticGeom = StaticFloors[makeFloorKey(floorState.TowerId, floorState.FloorIndex)]

			for _, mob in floorState.Mobs do
				if not mob.Alive or not mob.Part.Parent then
					continue
				end

				if not mob.IsTelegraphing and mob.AttackCooldownRemaining > 0 then
					mob.AttackCooldownRemaining = math.max(0, mob.AttackCooldownRemaining - enemyDt)
				end

				if mob.FlashUntilClock > 0 and now >= mob.FlashUntilClock then
					mob.FlashUntilClock = 0
					if mob.IsTelegraphing then
						mob.Part.Color = TELEGRAPH_SERVER_COLOR
					else
						mob.Part.BrickColor = mob.Stats.Color
					end
				end

				local mobPos = mob.Part.Position
				local targetPlayer, targetRoot, distanceToTarget = findClosestSessionPlayerOnFloor(floorState, mobPos)
				if not targetPlayer or not targetRoot then
					if mob.IsTelegraphing then
						mob.IsTelegraphing = false
						mob.TelegraphRemaining = 0
						mob.TelegraphTarget = nil
						if mob.FlashUntilClock == 0 then
							mob.Part.BrickColor = mob.Stats.Color
						end
					end
					continue
				end

				local targetPos = targetRoot.Position
				local toTargetFlat = Vector3.new(targetPos.X - mobPos.X, 0, targetPos.Z - mobPos.Z)
				local flatLen = toTargetFlat.Magnitude
				local forwardDir = if flatLen > 0.001 then (toTargetFlat / flatLen) else Vector3.new(0, 0, 1)

				local separation = Vector3.zero
				for _, otherMob in floorState.Mobs do
					if otherMob ~= mob and otherMob.Alive and otherMob.Part.Parent then
						local diff = Vector3.new(
							mobPos.X - otherMob.Part.Position.X,
							0,
							mobPos.Z - otherMob.Part.Position.Z
						)
						local dist = diff.Magnitude
						local minSpacing = (mob.Stats.Size.X + otherMob.Stats.Size.X) * 0.55
						if dist > 0.001 and dist < minSpacing then
							separation += (diff / dist) * ((minSpacing - dist) / minSpacing)
						elseif dist <= 0.001 and mob.Id > otherMob.Id then
							separation += Vector3.new(1, 0, 0)
						end
					end
				end

				local isAoEBoss = mob.Stats.AoERadius ~= nil
				local stopDistance = if isAoEBoss
					then (mob.Stats.Size.Z * 0.5) + 4.0
					else math.max((mob.Stats.Size.Z * 0.5) + 1.2, mob.Stats.Range - 1.0)
				local nextX = mobPos.X
				local nextZ = mobPos.Z

				if distanceToTarget > stopDistance then
					local moveVec = forwardDir + (separation * 0.65)
					local moveDir = if moveVec.Magnitude > 0.001 then moveVec.Unit else forwardDir
					local step = math.min(mob.Stats.Speed * enemyDt, distanceToTarget - stopDistance)
					nextX += moveDir.X * step
					nextZ += moveDir.Z * step
				elseif separation.Magnitude > 0.05 then
					local sepStep = separation.Unit * math.min(4 * enemyDt, separation.Magnitude)
					nextX += sepStep.X
					nextZ += sepStep.Z
				end

				local centerOffset = Vector3.new(nextX - floorState.Center.X, 0, nextZ - floorState.Center.Z)
				local maxAllowedRadius = floorState.Radius - (mob.Stats.Size.X * 0.5) - 1.5
				if centerOffset.Magnitude > maxAllowedRadius and centerOffset.Magnitude > 0.001 then
					local clamped = centerOffset.Unit * maxAllowedRadius
					nextX = floorState.Center.X + clamped.X
					nextZ = floorState.Center.Z + clamped.Z
				end

				local mobY = mob.SurfaceY + (mob.Stats.Size.Y * 0.5)
				local newPos = Vector3.new(nextX, mobY, nextZ)
				local lookAtPoint = Vector3.new(targetPos.X, mobY, targetPos.Z)
				if (lookAtPoint - newPos).Magnitude > 0.001 then
					mob.Part.CFrame = CFrame.lookAt(newPos, lookAtPoint)
				else
					mob.Part.Position = newPos
				end

				if mob.IsTelegraphing then
					mob.TelegraphRemaining -= enemyDt
					if mob.TelegraphRemaining <= 0 then
						mob.IsTelegraphing = false
						mob.TelegraphRemaining = 0
						mob.AttackCooldownRemaining = mob.Stats.Cooldown
						local assignedVictim = mob.TelegraphTarget
						mob.TelegraphTarget = nil

						if mob.FlashUntilClock == 0 then
							mob.Part.BrickColor = mob.Stats.Color
						end

						if assignedVictim and assignedVictim.Parent == Players then
							local victimState = SessionService.GetSession(assignedVictim)
							local _, _, victimRoot = getAlivePlayerRoot(assignedVictim)
							if
								victimState
								and victimState.SessionId == floorState.SessionId
								and victimRoot
								and staticGeom
								and isPositionOnStaticFloor(staticGeom, victimRoot.Position)
							then
								if isAoEBoss then
									spawnBossAoETelegraph(floorState, mob, victimRoot.Position)
								else
									if
										victimState.LastDashTime > 0
										and (now - victimState.LastDashTime) <= PERFECT_DASH_WINDOW
									then
										triggerPerfectDash(session, floorState, assignedVictim, victimState, now)
									elseif now < victimState.DashIFrameEndTime then
										-- Esquive standard pendant les I-Frames du Dash
									else
										local strikeDx = victimRoot.Position.X - nextX
										local strikeDz = victimRoot.Position.Z - nextZ
										local strikeDist = math.sqrt((strikeDx * strikeDx) + (strikeDz * strikeDz))
										if strikeDist <= (mob.Stats.Range + MELEE_STRIKE_RANGE_TOLERANCE) then
											damagePlayer(assignedVictim, mob.Stats.Damage)
										end
									end
								end
							end
						end
					end
				elseif isAoEBoss then
					if mob.AttackCooldownRemaining <= 0 and playerCount > 0 then
						local chosenVictim = playersOnFloor[rng:NextInteger(1, playerCount)]
						mob.IsTelegraphing = true
						mob.TelegraphRemaining = ENEMY_TELEGRAPH_DURATION
						mob.TelegraphTarget = chosenVictim
						if mob.FlashUntilClock == 0 then
							mob.Part.Color = TELEGRAPH_SERVER_COLOR
						end
						local visualDuration = ENEMY_TELEGRAPH_DURATION / math.max(0.05, session.TimeScale)
						fireEnemyTelegraphToSession(
							floorState.SessionId,
							mob.Part,
							visualDuration,
							mob.Stats.Color.Color
						)
					end
				else
					local updatedDist = Vector3.new(targetPos.X - nextX, 0, targetPos.Z - nextZ).Magnitude
					if updatedDist <= mob.Stats.Range and mob.AttackCooldownRemaining <= 0 then
						mob.IsTelegraphing = true
						mob.TelegraphRemaining = ENEMY_TELEGRAPH_DURATION
						mob.TelegraphTarget = targetPlayer
						if mob.FlashUntilClock == 0 then
							mob.Part.Color = TELEGRAPH_SERVER_COLOR
						end
						local visualDuration = ENEMY_TELEGRAPH_DURATION / math.max(0.05, session.TimeScale)
						fireEnemyTelegraphToSession(
							floorState.SessionId,
							mob.Part,
							visualDuration,
							mob.Stats.Color.Color
						)
					end
				end
			end
		end
	end
end

local function applyDamageToMob(
	mob: MobInstance,
	floorState: SessionFloorState,
	damage: number,
	killerPlayer: Player?
): boolean
	if not mob.Alive or not mob.Part.Parent or damage <= 0 then
		return false
	end

	local deathPos = mob.Part.Position
	mob.HP = math.max(0, mob.HP - damage)

	if mob.HP <= 0 then
		mob.Alive = false
		floorState.Trove:Remove(mob.Trove)

		local shardReward = mob.Stats.ShardReward or SHARDS_PER_KILL
		awardShardsToSessionFloorPlayers(floorState, killerPlayer, shardReward)
		SessionService.NotifyMobKilled(
			killerPlayer,
			floorState.SessionId,
			floorState.TowerId,
			floorState.FloorIndex,
			deathPos
		)

		checkFloorCleared(floorState)
		return true
	end

	updateMobBillboard(mob)
	mob.Part.Color = Color3.fromRGB(255, 255, 255)
	mob.FlashUntilClock = os.clock() + 0.08
	return false
end

local function findClosestEnemy(
	sessionId: string,
	towerId: string,
	floorIndex: number,
	originPos: Vector3
): EnemyTargetInfo?
	if floorIndex <= 0 or towerId == "" then
		return nil
	end

	local runtime = SessionRuntimes[sessionId]
	if not runtime then
		return nil
	end

	local floorState = runtime.ActiveFloors[makeFloorKey(towerId, floorIndex)]
	if not floorState or not floorState.Started or floorState.Cleared then
		return nil
	end

	local bestTarget: EnemyTargetInfo? = nil
	local bestEffectiveDist = math.huge

	for _, mob in floorState.Mobs do
		if mob.Alive and mob.Part.Parent then
			local mobPos = mob.Part.Position
			local dx = mobPos.X - originPos.X
			local dz = mobPos.Z - originPos.Z
			local flatDist = math.sqrt((dx * dx) + (dz * dz))
			local effectiveDist = math.max(0, flatDist - (mob.Stats.Size.X * 0.5))

			if effectiveDist < bestEffectiveDist then
				bestEffectiveDist = effectiveDist
				bestTarget = {
					MobId = mob.Id,
					TowerId = towerId,
					FloorIndex = floorIndex,
					Position = mobPos,
					Size = mob.Stats.Size,
					CenterDistance = flatDist,
					EffectiveDistance = effectiveDist,
				}
			end
		end
	end

	return bestTarget
end

local function damageEnemyFromAlly(
	attackerPlayer: Player,
	sessionId: string,
	towerId: string,
	floorIndex: number,
	mobId: number,
	damage: number
): boolean
	local attackerSession = SessionService.GetSession(attackerPlayer)
	if not attackerSession or attackerSession.SessionId ~= sessionId then
		return false
	end

	local runtime = SessionRuntimes[sessionId]
	if not runtime then
		return false
	end

	local floorState = runtime.ActiveFloors[makeFloorKey(towerId, floorIndex)]
	if not floorState or not floorState.Started or floorState.Cleared then
		return false
	end

	for _, mob in floorState.Mobs do
		if mob.Id == mobId and mob.Alive and mob.Part.Parent then
			applyDamageToMob(mob, floorState, damage, attackerPlayer)
			return true
		end
	end

	return false
end

local function getFloorBounds(towerId: string, floorIndex: number): FloorArenaBounds?
	if floorIndex <= 0 or towerId == "" then
		return nil
	end

	local staticGeom = StaticFloors[makeFloorKey(towerId, floorIndex)]
	if not staticGeom then
		return nil
	end

	return {
		Center = staticGeom.Center,
		Radius = staticGeom.Radius,
		SurfaceY = staticGeom.SurfaceY,
	}
end

local function triggerThunderChainLightning(
	player: Player,
	sessionId: string,
	origin: Vector3,
	primaryPos: Vector3,
	primaryMobId: number,
	floorState: SessionFloorState
): ()
	local chainDamage = SessionService.GetPlayerAttackDamage(player) * TONNERRE_CFG.ChainDamageMultiplier
	local maxRadius = TONNERRE_CFG.ChainRadius

	type ChainCandidate = {
		Mob: MobInstance,
		Position: Vector3,
		Dist: number,
	}

	local candidates: { ChainCandidate } = {}
	for _, mob in floorState.Mobs do
		if mob.Alive and mob.Part.Parent and mob.Id ~= primaryMobId then
			local mobPos = mob.Part.Position
			local dxPrimary = mobPos.X - primaryPos.X
			local dzPrimary = mobPos.Z - primaryPos.Z
			local distFromPrimary = math.sqrt((dxPrimary * dxPrimary) + (dzPrimary * dzPrimary))

			local dxOrigin = mobPos.X - origin.X
			local dzOrigin = mobPos.Z - origin.Z
			local distFromOrigin = math.sqrt((dxOrigin * dxOrigin) + (dzOrigin * dzOrigin))

			local effectiveDist = math.min(distFromPrimary, distFromOrigin) - (mob.Stats.Size.X * 0.5)
			if effectiveDist <= maxRadius then
				table.insert(candidates, {
					Mob = mob,
					Position = mobPos,
					Dist = distFromPrimary,
				})
			end
		end
	end

	table.sort(candidates, function(a: ChainCandidate, b: ChainCandidate): boolean
		return a.Dist < b.Dist
	end)

	local segments: { LightningSegment } = {
		{
			From = origin,
			To = primaryPos,
		},
	}

	local chainCount = math.min(TONNERRE_CFG.ChainMaxTargets, #candidates)
	for i = 1, chainCount do
		local chosen = candidates[i]
		table.insert(segments, {
			From = primaryPos,
			To = chosen.Position,
		})
		applyDamageToMob(chosen.Mob, floorState, chainDamage, player)
	end

	fireLightningToSession(sessionId, segments)
end

local function handleAttackRequest(player: Player, ...: unknown): ()
	-- 1. Rate Limit
	if not RateLimiter.Allow(player, "AttackRequest", 8, 6.0) then
		return
	end

	-- 2. Rejet strict des arguments surnuméraires
	if select("#", ...) > 0 then
		RateLimiter.RecordViolation(player)
		return
	end

	-- 3. Contexte & Cooldown Serveur unique
	local session = SessionService.GetSession(player)
	if not session or session.IsRespawning or session.HP <= 0 then
		return
	end

	local now = os.clock()
	local effectiveCooldown = SessionService.GetEffectiveAttackCooldown(player)
	if (now - session.LastAttackTime) < effectiveCooldown then
		return
	end

	local _, _, rootPart = getAlivePlayerRoot(player)
	if not rootPart then
		return
	end

	session.LastAttackTime = now

	local origin = rootPart.Position
	local look = rootPart.CFrame.LookVector
	local flatLook = Vector3.new(look.X, 0, look.Z)
	local forward = if flatLook.Magnitude > 0.001 then flatLook.Unit else Vector3.new(0, 0, -1)

	if session.CurrentFloor == 0 then
		tryHitHubDpsDummy(player, session, origin, forward, now)
		return
	end

	local runtime = SessionRuntimes[session.SessionId]
	if not runtime then
		return
	end

	local floorState = runtime.ActiveFloors[makeFloorKey(session.CurrentTowerId, session.CurrentFloor)]
	if not floorState or not floorState.Started or floorState.Cleared then
		return
	end

	local hits: { MeleeHitCandidate } = {}

	for _, mob in floorState.Mobs do
		if not mob.Alive or not mob.Part.Parent then
			continue
		end

		local mobPos = mob.Part.Position
		local delta = mobPos - origin
		if math.abs(delta.Y) > 10 then
			continue
		end

		local flatDelta = Vector3.new(delta.X, 0, delta.Z)
		local flatDist = flatDelta.Magnitude
		local effectiveDist = math.max(0, flatDist - (mob.Stats.Size.X * 0.35))

		if effectiveDist <= PLAYER_ATTACK_RANGE then
			local isInFront = if flatDist < 2.6 then true else ((flatDelta / flatDist):Dot(forward) >= 0.05)
			if isInFront then
				table.insert(hits, {
					Mob = mob,
					FloorState = floorState,
					FlatDist = flatDist,
					Position = mobPos,
				})
			end
		end
	end

	if #hits == 0 then
		return
	end

	table.sort(hits, function(a: MeleeHitCandidate, b: MeleeHitCandidate): boolean
		return a.FlatDist < b.FlatDist
	end)

	session.LastCombatClock = now
	local primaryHit = hits[1]
	local playerAttackDmg = SessionService.GetPlayerAttackDamage(player)

	for _, hit in hits do
		applyDamageToMob(hit.Mob, hit.FloorState, playerAttackDmg, player)
	end

	if session.EquippedPassive == "Tonnerre" then
		session.ThunderStacks = math.min(MAX_THUNDER_STACKS, session.ThunderStacks + 1)
		session.ThunderHitCount += 1
		sendPlayerStats(player, session)

		if (session.ThunderHitCount % TONNERRE_CFG.ChainEveryHits) == 0 then
			triggerThunderChainLightning(
				player,
				session.SessionId,
				origin,
				primaryHit.Position,
				primaryHit.Mob.Id,
				primaryHit.FloorState
			)
		end
	end
end

local function handleDashRequest(player: Player, ...: unknown): ()
	-- 1. Rate Limit
	if not RateLimiter.Allow(player, "DashRequest", 4, 2.0) then
		return
	end

	-- 2. Rejet strict des arguments surnuméraires
	if select("#", ...) > 0 then
		RateLimiter.RecordViolation(player)
		return
	end

	-- 3. Contexte & Cooldown Serveur
	local playerState = SessionService.GetSession(player)
	if not playerState or playerState.IsRespawning or playerState.HP <= 0 then
		return
	end

	local now = os.clock()
	if playerState.LastDashTime > 0 and (now - playerState.LastDashTime) < SERVER_DASH_COOLDOWN then
		return
	end

	local _, _, rootPart = getAlivePlayerRoot(player)
	if not rootPart then
		return
	end

	playerState.LastDashTime = now
	playerState.DashIFrameEndTime = now + DASH_IFRAME_DURATION
end

local function handleFastTeleportRequest(player: Player, ...: unknown): ()
	-- 1. Rate Limit
	if not RateLimiter.Allow(player, "FastTeleport", 4, 2.0) then
		return
	end

	-- 2. Forme & Types exacts (2 arguments requis)
	if select("#", ...) ~= 2 then
		RateLimiter.RecordViolation(player)
		return
	end

	local rawTowerId = select(1, ...)
	local rawTargetFloor = select(2, ...)

	-- 3. Validation finitude, intégralité et bornes (bloque NaN, infini, négatifs, décimaux)
	local targetFloor = Guard.AsIntegerInRange(rawTargetFloor, 0, 100)
	if targetFloor == nil then
		RateLimiter.RecordViolation(player)
		return
	end

	-- 4. Contexte joueur
	local session = SessionService.GetSession(player)
	if not session or session.IsRespawning or session.HP <= 0 then
		return
	end

	local now = os.clock()
	if (now - session.LastTeleportTime) < 0.08 then
		return
	end

	local prevTower = session.CurrentTowerId
	local prevFloor = session.CurrentFloor

	if targetFloor == 0 then
		if rawTowerId ~= "" and Guard.AsTowerId(rawTowerId) == nil then
			RateLimiter.RecordViolation(player)
			return
		end

		session.LastTeleportTime = now
		teleportPlayerAndSquadToHub(player, session, "Téléportation rapide -> Hub Central")

		if prevTower ~= "" and prevFloor > 0 then
			local runtime = SessionRuntimes[session.SessionId]
			local prevState = if runtime then runtime.ActiveFloors[makeFloorKey(prevTower, prevFloor)] else nil
			if prevState and #getSessionPlayersOnFloor(prevState) == 0 then
				resetSessionFloorState(prevState)
			end
		end
		return
	end

	local towerId = Guard.AsTowerId(rawTowerId)
	if towerId == nil then
		RateLimiter.RecordViolation(player)
		return
	end

	local def = WorldConfig.GetTowerDefinition(towerId)
	if def.Locked then
		SessionService.SendHubNotification(
			player,
			"Cette tour est verrouillée (Prochainement - MàJ 1).",
			Color3.fromRGB(255, 95, 105)
		)
		return
	end

	local unlocked = SessionService.GetUnlockedFloor(session, towerId)
	if targetFloor < 1 or targetFloor > def.FloorCount or targetFloor > unlocked then
		SessionService.SendHubNotification(
			player,
			string.format("Étage %d non débloqué (Max débloqué : Étage %d).", targetFloor, unlocked),
			Color3.fromRGB(255, 160, 85)
		)
		return
	end

	session.LastTeleportTime = now
	local ok = teleportPlayerAndSquadToFloor(player, session, towerId, targetFloor, false)
	if ok and (prevTower ~= towerId or prevFloor ~= targetFloor) and prevTower ~= "" and prevFloor > 0 then
		local runtime = SessionRuntimes[session.SessionId]
		local prevState = if runtime then runtime.ActiveFloors[makeFloorKey(prevTower, prevFloor)] else nil
		if prevState and #getSessionPlayersOnFloor(prevState) == 0 then
			resetSessionFloorState(prevState)
		end
	end
end

local function handleStelePromptTriggered(player: Player, stelePart: BasePart, maxDistance: number): ()
	if not RateLimiter.Allow(player, "StelePrompt", 4, 2.5) then
		return
	end
	if not stelePart.Parent then
		return
	end

	local _, _, rootPart = getAlivePlayerRoot(player)
	if not rootPart then
		return
	end

	if (rootPart.Position - stelePart.Position).Magnitude > maxDistance then
		RateLimiter.RecordViolation(player)
		return
	end

	local towerId = Guard.AsTowerId(stelePart:GetAttribute("TowerId"))
	if towerId == nil then
		return
	end

	local def = WorldConfig.GetTowerDefinition(towerId)
	if def.Locked then
		SessionService.SendHubNotification(
			player,
			string.format("%s : %s", def.DisplayName, def.LockLabel or "Prochainement - MàJ 1"),
			Color3.fromRGB(255, 95, 105)
		)
		return
	end

	local session = SessionService.EnsureSession(player)
	local unlocked = SessionService.GetUnlockedFloor(session, towerId)

	local payload: TeleportMenuPayload = {
		TowerId = towerId,
		DisplayName = def.DisplayName,
		FloorCount = def.FloorCount,
		IsEndless = def.IsEndless,
		UnlockedFloor = unlocked,
		CurrentTowerId = session.CurrentTowerId,
		CurrentFloor = session.CurrentFloor,
	}
	Remotes.Get().OpenTeleportMenu:FireClient(player, payload)
end

local function bindSteleInstance(steleInst: Instance): ()
	if SteleTroves[steleInst] or not steleInst:IsA("BasePart") then
		return
	end

	local steleTrove = serverTrove:Extend()
	SteleTroves[steleInst] = steleTrove

	local prompt = steleInst:FindFirstChildOfClass("ProximityPrompt")
	if prompt then
		local maxDist = prompt.MaxActivationDistance + STELE_PROMPT_MARGIN
		steleTrove:Add(prompt.Triggered:Connect(function(player: Player)
			handleStelePromptTriggered(player, steleInst, maxDist)
		end))
	end
end

local function unbindSteleInstance(steleInst: Instance): ()
	local steleTrove = SteleTroves[steleInst]
	if steleTrove then
		serverTrove:Remove(steleTrove)
		SteleTroves[steleInst] = nil
	end
end

local function init(): ()
	getOrCreateSessionEntitiesRoot()
	StaticFloors = MapService.GetStaticFloors()
	dpsDummyPart = MapService.GetDpsDummyPart()

	SessionService.RegisterCombatHandlers(findClosestEnemy, damageEnemyFromAlly, getFloorBounds)

	local unregisterSessionChange = SessionService.RegisterSessionChangedListener(
		function(player: Player, oldSessionId: string, newSessionId: string)
			ensureSessionRuntime(newSessionId)
			if not SessionService.HasActivePlayersInSession(oldSessionId, player.UserId) then
				destroySessionRuntime(oldSessionId)
			end
		end
	)
	serverTrove:Add(unregisterSessionChange)
end

local function start(): ()
	for _, stele in CollectionService:GetTagged(WorldConfig.STELE_TAG) do
		bindSteleInstance(stele)
	end
	serverTrove:Add(CollectionService:GetInstanceAddedSignal(WorldConfig.STELE_TAG):Connect(bindSteleInstance))
	serverTrove:Add(CollectionService:GetInstanceRemovedSignal(WorldConfig.STELE_TAG):Connect(unbindSteleInstance))

	local remotes = Remotes.Get()
	serverTrove:Add(remotes.AttackRequest.OnServerEvent:Connect(handleAttackRequest))
	serverTrove:Add(remotes.DashRequest.OnServerEvent:Connect(handleDashRequest))
	serverTrove:Add(remotes.RequestFastTeleport.OnServerEvent:Connect(handleFastTeleportRequest))
	serverTrove:Add(RunService.Heartbeat:Connect(updateWaveAndWorldLoop))
end

local CombatService = table.freeze({
	Init = init,
	Start = start,
	OnPlayerAdded = onPlayerAdded,
	CleanupPlayer = cleanupPlayer,
})

return CombatService
