--!strict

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
local SessionService = require(ServerScriptService.Server.Services.SessionService)

type Trove = TroveUtil.Trove
type PassiveKey = Types.PassiveKey

type ShadowSoldier = {
	Id: number,
	TowerId: string,
	FloorIndex: number,
	Part: Part,
	TimerLabel: TextLabel,
	ExpiresAt: number,
	LastDisplayedSec: number,
	LastAttackClock: number,
	PulseUntilClock: number,
	OrbitIndex: number,
	Trove: Trove,
}

type PlayerPassiveState = {
	Shadows: { ShadowSoldier },
	PlayerTrove: Trove,
	ShadowsTrove: Trove,
}

local OMBRES_CFG = UnitsConfig.AvatarPassives.Ombres
local SHADOW_FALLBACK_SNAP_DISTANCE = 115

local serverTrove: Trove = TroveUtil.new()
local PassiveStates: { [number]: PlayerPassiveState } = {}
local rng = Random.new()
local nextShadowId = 0
local shadowsFolderRef: Folder? = nil

local function getOrCreateShadowsFolder(): Folder
	if shadowsFolderRef and shadowsFolderRef.Parent == Workspace then
		return shadowsFolderRef
	end

	local existing = Workspace:FindFirstChild("PassiveShadows")
	if existing and existing:IsA("Folder") then
		shadowsFolderRef = existing
		return existing
	end

	local folder = Instance.new("Folder")
	folder.Name = "PassiveShadows"
	folder.Parent = Workspace
	serverTrove:Add(folder)
	shadowsFolderRef = folder
	return folder
end

local function clampPositionToFloor(pos: Vector3, towerId: string, floorIndex: number, halfWidth: number): Vector3
	if floorIndex <= 0 or towerId == "" then
		return pos
	end

	local bounds = SessionService.GetFloorBounds(towerId, floorIndex)
	if not bounds then
		return pos
	end

	local offset = Vector3.new(pos.X - bounds.Center.X, 0, pos.Z - bounds.Center.Z)
	local maxRadius = bounds.Radius - halfWidth - 1.2
	local clampedX = pos.X
	local clampedZ = pos.Z
	if offset.Magnitude > maxRadius and offset.Magnitude > 0.001 then
		local clamped = offset.Unit * maxRadius
		clampedX = bounds.Center.X + clamped.X
		clampedZ = bounds.Center.Z + clamped.Z
	end

	return Vector3.new(clampedX, bounds.SurfaceY + (OMBRES_CFG.Size.Y * 0.5), clampedZ)
end

local function computeShadowIdlePos(
	playerRoot: BasePart,
	orbitIndex: number,
	towerId: string,
	floorIndex: number
): Vector3
	local angle = ((orbitIndex - 1) * ((math.pi * 2) / 3)) + (math.pi * 0.25)
	local radius = 5.2
	local rawX = playerRoot.Position.X + (math.cos(angle) * radius)
	local rawZ = playerRoot.Position.Z + (math.sin(angle) * radius)

	if floorIndex > 0 and towerId ~= "" then
		return clampPositionToFloor(
			Vector3.new(rawX, playerRoot.Position.Y, rawZ),
			towerId,
			floorIndex,
			OMBRES_CFG.Size.X * 0.5
		)
	end

	local groundY = math.max(WorldConfig.HUB_SURFACE_Y, playerRoot.Position.Y - 3.0)
	return Vector3.new(rawX, groundY + (OMBRES_CFG.Size.Y * 0.5), rawZ)
end

local function createShadowBillboard(part: Part, initialSeconds: number): TextLabel
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "ShadowBillboard"
	billboard.Size = UDim2.fromOffset(130, 22)
	billboard.StudsOffset = Vector3.new(0, (OMBRES_CFG.Size.Y * 0.5) + 1.4, 0)
	billboard.AlwaysOnTop = true
	billboard.MaxDistance = 95

	local label = Instance.new("TextLabel")
	label.Name = "TimerLabel"
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextColor3 = Color3.fromRGB(210, 165, 255)
	label.TextStrokeTransparency = 0.3
	label.TextSize = 11
	label.Text = string.format("Soldat d'Ombre (%ds)", initialSeconds)
	label.Parent = billboard

	billboard.Parent = part
	return label
end

local function onPlayerAdded(player: Player): PlayerPassiveState
	local existing = PassiveStates[player.UserId]
	if existing then
		return existing
	end

	SessionService.EnsureSession(player)

	local playerTrove = serverTrove:Extend()
	local shadowsTrove = playerTrove:Extend()

	local created: PlayerPassiveState = {
		Shadows = {},
		PlayerTrove = playerTrove,
		ShadowsTrove = shadowsTrove,
	}
	PassiveStates[player.UserId] = created

	playerTrove:Add(player.CharacterAdded:Connect(function()
		if PassiveStates[player.UserId] ~= created then
			return
		end
		created.ShadowsTrove:Clean()
		table.clear(created.Shadows)
	end))

	return created
end

local function cleanupPlayer(player: Player): ()
	local state = PassiveStates[player.UserId]
	if state then
		serverTrove:Remove(state.PlayerTrove)
		PassiveStates[player.UserId] = nil
	end
end

local function spawnTemporaryShadowSoldier(
	player: Player,
	sessionId: string,
	towerId: string,
	floorIndex: number,
	spawnOrigin: Vector3
): ()
	local state = PassiveStates[player.UserId]
	if not state or #state.Shadows >= OMBRES_CFG.MaxActiveShadows then
		return
	end

	nextShadowId += 1
	local shadowTrove = state.ShadowsTrove:Extend()
	local orbitIndex = (#state.Shadows % OMBRES_CFG.MaxActiveShadows) + 1

	local cube = Instance.new("Part")
	cube.Name = string.format("%s_ShadowSoldier_%d", player.Name, nextShadowId)
	cube.Shape = Enum.PartType.Block
	cube.Size = OMBRES_CFG.Size
	cube.BrickColor = OMBRES_CFG.Color
	cube.Transparency = OMBRES_CFG.Transparency
	cube.Material = Enum.Material.SmoothPlastic
	cube.TopSurface = Enum.SurfaceType.Smooth
	cube.BottomSurface = Enum.SurfaceType.Smooth
	cube.Anchored = true
	cube.CanCollide = false
	cube.CanTouch = false
	cube.CanQuery = false
	cube.CastShadow = false

	local worldPos = clampPositionToFloor(spawnOrigin, towerId, floorIndex, OMBRES_CFG.Size.X * 0.5)
	cube.CFrame = CFrame.new(worldPos)

	local initialSeconds = math.ceil(OMBRES_CFG.Duration)
	local timerLabel = createShadowBillboard(cube, initialSeconds)

	WorldConfig.TagDynamicSessionEntity(cube, sessionId)
	cube.Parent = getOrCreateShadowsFolder()
	shadowTrove:Add(cube)

	local now = os.clock()
	local soldier: ShadowSoldier = {
		Id = nextShadowId,
		TowerId = towerId,
		FloorIndex = floorIndex,
		Part = cube,
		TimerLabel = timerLabel,
		ExpiresAt = now + OMBRES_CFG.Duration,
		LastDisplayedSec = initialSeconds,
		LastAttackClock = 0,
		PulseUntilClock = 0,
		OrbitIndex = orbitIndex,
		Trove = shadowTrove,
	}

	table.insert(state.Shadows, soldier)
end

local function onMobKilled(
	killerPlayer: Player?,
	sessionId: string,
	towerId: string,
	floorIndex: number,
	deathPos: Vector3
): ()
	if not killerPlayer or killerPlayer.Parent ~= Players or floorIndex <= 0 or towerId == "" then
		return
	end

	local session = SessionService.GetSession(killerPlayer)
	if not session or session.SessionId ~= sessionId or session.EquippedPassive ~= "Ombres" then
		return
	end

	local state = onPlayerAdded(killerPlayer)
	if #state.Shadows >= OMBRES_CFG.MaxActiveShadows then
		return
	end

	if rng:NextNumber() <= OMBRES_CFG.SpawnChance then
		spawnTemporaryShadowSoldier(killerPlayer, sessionId, towerId, floorIndex, deathPos)
	end
end

local function applyPassiveSwitch(player: Player, requestedPassive: PassiveKey?): ()
	if player.Parent ~= Players then
		return
	end

	local session = SessionService.EnsureSession(player)
	local state = onPlayerAdded(player)

	local nextPassive: PassiveKey = if requestedPassive ~= nil
		then requestedPassive
		else (if session.EquippedPassive == "Ombres" then "Tonnerre" else "Ombres")

	if session.EquippedPassive == nextPassive then
		SessionService.SyncPlayerStats(player, session)
		return
	end

	session.EquippedPassive = nextPassive
	session.ThunderStacks = 0
	session.ThunderHitCount = 0

	if nextPassive ~= "Ombres" then
		state.ShadowsTrove:Clean()
		table.clear(state.Shadows)
	end

	SessionService.SyncPlayerStats(player, session)
end

local function handleSwitchPassiveRemote(player: Player, ...: unknown): ()
	-- 1. Rate Limit
	if not RateLimiter.Allow(player, "SwitchPassive", 4, 2.5) then
		return
	end

	-- 2. Validation stricte des arguments
	local argCount = select("#", ...)
	if argCount > 1 then
		RateLimiter.RecordViolation(player)
		return
	end

	local requested: PassiveKey? = nil
	if argCount == 1 then
		local rawArg = select(1, ...)
		if rawArg ~= nil then
			local parsed = Guard.AsPassiveKey(rawArg)
			if parsed == nil then
				RateLimiter.RecordViolation(player)
				return
			end
			requested = parsed
		end
	end

	applyPassiveSwitch(player, requested)
end

local function computeShadowSeparation(shadows: { ShadowSoldier }, selfShadow: ShadowSoldier, pos: Vector3): Vector3
	local separation = Vector3.zero
	local minSpacing = OMBRES_CFG.Size.X * 1.35
	for _, other in shadows do
		if other ~= selfShadow and other.Part.Parent then
			local diff = Vector3.new(pos.X - other.Part.Position.X, 0, pos.Z - other.Part.Position.Z)
			local dist = diff.Magnitude
			if dist > 0.001 and dist < minSpacing then
				separation += (diff / dist) * ((minSpacing - dist) / minSpacing)
			elseif dist <= 0.001 and selfShadow.Id > other.Id then
				separation += Vector3.new(1, 0, 0)
			end
		end
	end
	return separation
end

local function updateShadowSoldiers(dt: number): ()
	local now = os.clock()

	for _, player in Players:GetPlayers() do
		local state = PassiveStates[player.UserId]
		if not state or #state.Shadows == 0 then
			continue
		end

		local combatSession = SessionService.GetSession(player)
		local _, _, playerRoot = SessionService.GetAlivePlayerRoot(player)
		local sessionId = if combatSession then combatSession.SessionId else tostring(player.UserId)
		local towerId = if combatSession then combatSession.CurrentTowerId else ""
		local currentFloor = if combatSession then combatSession.CurrentFloor else 0

		for idx = #state.Shadows, 1, -1 do
			local shadow = state.Shadows[idx]
			if now >= shadow.ExpiresAt or not shadow.Part.Parent then
				table.remove(state.Shadows, idx)
				state.ShadowsTrove:Remove(shadow.Trove)
				continue
			end

			local remainingSec = math.max(1, math.ceil(shadow.ExpiresAt - now))
			if remainingSec ~= shadow.LastDisplayedSec then
				shadow.LastDisplayedSec = remainingSec
				shadow.TimerLabel.Text = string.format("Soldat d'Ombre (%ds)", remainingSec)
			end

			if shadow.PulseUntilClock > 0 and now >= shadow.PulseUntilClock then
				shadow.PulseUntilClock = 0
				shadow.Part.BrickColor = OMBRES_CFG.Color
				shadow.Part.Transparency = OMBRES_CFG.Transparency
			end

			local currentPos = shadow.Part.Position
			local idlePos = if playerRoot
				then computeShadowIdlePos(playerRoot, shadow.OrbitIndex, towerId, currentFloor)
				else currentPos

			if
				playerRoot
				and (
					shadow.TowerId ~= towerId
					or shadow.FloorIndex ~= currentFloor
					or (currentPos - playerRoot.Position).Magnitude > SHADOW_FALLBACK_SNAP_DISTANCE
					or math.abs(currentPos.Y - idlePos.Y) > 16
				)
			then
				shadow.TowerId = towerId
				shadow.FloorIndex = currentFloor
				shadow.Part.CFrame = CFrame.new(idlePos)
				currentPos = idlePos
			end

			local desiredPos = currentPos
			local lookDir = Vector3.new(0, 0, -1)
			local target = if currentFloor > 0 and towerId ~= ""
				then SessionService.FindClosestEnemy(sessionId, towerId, currentFloor, currentPos)
				else nil
			local moveSpeed = math.max(OMBRES_CFG.Speed * 1.4, 26)

			if target then
				local toEnemy = Vector3.new(target.Position.X - currentPos.X, 0, target.Position.Z - currentPos.Z)
				local flatDist = toEnemy.Magnitude
				if flatDist > 0.001 then
					lookDir = toEnemy / flatDist
				end

				local minBodyDist = (target.Size.X * 0.5) + (OMBRES_CFG.Size.X * 0.5) + 0.8
				local stopCenterDist = math.max(minBodyDist, OMBRES_CFG.Range - 1.0)

				local basePos: Vector3
				if flatDist > stopCenterDist then
					basePos = Vector3.new(
						target.Position.X - (lookDir.X * stopCenterDist),
						currentPos.Y,
						target.Position.Z - (lookDir.Z * stopCenterDist)
					)
				elseif flatDist < minBodyDist then
					basePos = Vector3.new(
						target.Position.X - (lookDir.X * minBodyDist),
						currentPos.Y,
						target.Position.Z - (lookDir.Z * minBodyDist)
					)
				else
					basePos = currentPos
				end

				local separation = computeShadowSeparation(state.Shadows, shadow, currentPos)
				if separation.Magnitude > 0.01 then
					basePos += separation * 1.5
					local afterToEnemy = Vector3.new(
						basePos.X - target.Position.X,
						0,
						basePos.Z - target.Position.Z
					)
					local maxEngageRadius = stopCenterDist + 0.4
					if afterToEnemy.Magnitude > maxEngageRadius and afterToEnemy.Magnitude > 0.001 then
						local clampedFromMob = afterToEnemy.Unit * maxEngageRadius
						basePos = Vector3.new(
							target.Position.X + clampedFromMob.X,
							currentPos.Y,
							target.Position.Z + clampedFromMob.Z
						)
					end
				end

				desiredPos = clampPositionToFloor(basePos, towerId, currentFloor, OMBRES_CFG.Size.X * 0.5)
				moveSpeed = math.max(OMBRES_CFG.Speed * 1.5, 28)
			elseif playerRoot then
				desiredPos = idlePos
				local pLook = playerRoot.CFrame.LookVector
				local flatLook = Vector3.new(pLook.X, 0, pLook.Z)
				if flatLook.Magnitude > 0.001 then
					lookDir = flatLook.Unit
				end
			end

			local moveDelta = Vector3.new(desiredPos.X - currentPos.X, 0, desiredPos.Z - currentPos.Z)
			local moveDist = moveDelta.Magnitude
			local nextX = currentPos.X
			local nextZ = currentPos.Z
			if moveDist > 0.04 then
				local step = math.min(moveSpeed * dt, moveDist)
				local dir = moveDelta / moveDist
				nextX += dir.X * step
				nextZ += dir.Z * step
				if not target and moveDist > 1.2 then
					lookDir = dir
				end
			end

			local updatedPos = Vector3.new(nextX, desiredPos.Y, nextZ)
			if target then
				local updatedToEnemy = Vector3.new(
					target.Position.X - updatedPos.X,
					0,
					target.Position.Z - updatedPos.Z
				)
				if updatedToEnemy.Magnitude > 0.001 then
					lookDir = updatedToEnemy.Unit
				end
			end

			shadow.Part.CFrame = CFrame.lookAt(updatedPos, updatedPos + lookDir)

			if target and currentFloor > 0 and towerId ~= "" and (now - shadow.LastAttackClock) >= OMBRES_CFG.Cooldown then
				local latestDist = math.max(
					0,
					Vector3.new(target.Position.X - updatedPos.X, 0, target.Position.Z - updatedPos.Z).Magnitude
						- (target.Size.X * 0.5)
						- (OMBRES_CFG.Size.X * 0.5)
				)
				if latestDist <= OMBRES_CFG.Range then
					local hitSuccess = SessionService.DamageEnemy(
						player,
						sessionId,
						towerId,
						currentFloor,
						target.MobId,
						OMBRES_CFG.Damage
					)
					if hitSuccess then
						shadow.LastAttackClock = now
						shadow.PulseUntilClock = now + 0.1
						shadow.Part.Color = Color3.fromRGB(235, 195, 255)
						shadow.Part.Transparency = 0.15
					end
				end
			end
		end
	end
end

local function init(): ()
	getOrCreateShadowsFolder()
	SessionService.RegisterSwitchPassiveHandler(applyPassiveSwitch)

	local unregisterKillListener = SessionService.RegisterMobKilledListener(onMobKilled)
	serverTrove:Add(unregisterKillListener)

	local unregisterSessionChange = SessionService.RegisterSessionChangedListener(
		function(player: Player, _oldSessionId: string, newSessionId: string)
			local state = PassiveStates[player.UserId]
			if not state then
				return
			end
			for _, shadow in state.Shadows do
				if shadow.Part.Parent then
					WorldConfig.TagDynamicSessionEntity(shadow.Part, newSessionId)
				end
			end
		end
	)
	serverTrove:Add(unregisterSessionChange)

	local unregisterTeleport = SessionService.RegisterPlayerTeleportedListener(
		function(player: Player, towerId: string, floorIndex: number)
			local state = PassiveStates[player.UserId]
			if not state then
				return
			end
			local _, _, rootPart = SessionService.GetAlivePlayerRoot(player)
			if not rootPart then
				return
			end
			for _, shadow in state.Shadows do
				if shadow.Part.Parent then
					shadow.TowerId = towerId
					shadow.FloorIndex = floorIndex
					local idlePos = computeShadowIdlePos(rootPart, shadow.OrbitIndex, towerId, floorIndex)
					shadow.Part.CFrame = CFrame.new(idlePos)
				end
			end
		end
	)
	serverTrove:Add(unregisterTeleport)
end

local function start(): ()
	local remotes = Remotes.Get()
	serverTrove:Add(remotes.SwitchPassive.OnServerEvent:Connect(handleSwitchPassiveRemote))
	serverTrove:Add(RunService.Heartbeat:Connect(updateShadowSoldiers))
end

local PassiveService = table.freeze({
	Init = init,
	Start = start,
	OnPlayerAdded = function(player: Player): ()
		onPlayerAdded(player)
	end,
	CleanupPlayer = cleanupPlayer,
})

return PassiveService
