--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local InventoryTypes = require(ReplicatedStorage.Shared.InventoryTypes)
local RateLimiter = require(ReplicatedStorage.Shared.RateLimiter)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local TroveUtil = require(ReplicatedStorage.Shared.TroveUtil)
local Types = require(ReplicatedStorage.Shared.Types)
local UnitsConfig = require(ReplicatedStorage.Shared.UnitsConfig)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)
local CombatBridge = require(ServerScriptService.Server.Services.CombatBridge)
local InventoryService = require(ServerScriptService.Server.Services.InventoryService)
local SessionService = require(ServerScriptService.Server.Services.SessionService)

type Trove = TroveUtil.Trove
type UnitStats = Types.UnitStats
type UnitRole = Types.UnitRole
type SummonAllyResponse = Types.SummonAllyResponse
type EquippedUnitResolved = InventoryTypes.EquippedUnitResolved

type AllyInstance = {
	SlotIndex: number,
	UnitInstanceId: string,
	AllyKey: string,
	Stats: UnitStats,
	EquippedItemName: string?,
	CubeSize: number,
	Part: Part,
	LastActionClock: number,
	PulseUntilClock: number,
	Trove: Trove,
}

type PlayerAllySession = {
	EquippedAllies: { [number]: string? },
	ActiveAllies: { [number]: AllyInstance? },
	LastTowerId: string,
	LastFloor: number,
	LastCharacter: Model?,
	PlayerTrove: Trove,
	SquadTrove: Trove,
}

local MAX_ALLY_SLOTS = UnitsConfig.Combat.MaxAllySlots
local SUMMON_COST = UnitsConfig.Combat.SummonCost
local FALLBACK_SNAP_DISTANCE = 115
local HEAL_SUPPORT_DISTANCE = 6.0

local FORMATION_OFFSETS: { [number]: Vector3 } = table.freeze({
	[1] = Vector3.new(-3.8, 0, 1.0),
	[2] = Vector3.new(3.8, 0, 1.0),
	[3] = Vector3.new(0, 0, 4.2),
})

local ROLE_TEXT_COLORS: { [UnitRole]: Color3 } = table.freeze({
	DPS = Color3.fromRGB(255, 115, 115),
	Tank = Color3.fromRGB(255, 190, 85),
	Heal = Color3.fromRGB(120, 255, 145),
})

local serverTrove: Trove = TroveUtil.new()
local AllySessions: { [number]: PlayerAllySession } = {}
local SummonBusyByUserId: { [number]: boolean } = {}
local rng = Random.new()

local ALLY_POOL_KEYS: { string } = {}
for allyKey in UnitsConfig.Allies do
	table.insert(ALLY_POOL_KEYS, allyKey)
end
table.sort(ALLY_POOL_KEYS)
table.freeze(ALLY_POOL_KEYS)

local alliesFolderRef: Folder? = nil

local function getOrCreateAlliesFolder(): Folder
	if alliesFolderRef and alliesFolderRef.Parent == Workspace then
		return alliesFolderRef
	end

	local existing = Workspace:FindFirstChild("PlayerAllies")
	if existing and existing:IsA("Folder") then
		alliesFolderRef = existing
		return existing
	end

	local folder = Instance.new("Folder")
	folder.Name = "PlayerAllies"
	folder.Parent = Workspace
	serverTrove:Add(folder)
	alliesFolderRef = folder
	return folder
end

local function getCubeSideForStats(stats: UnitStats): number
	if stats.Role == "Tank" then
		return 2.8
	end
	return 2.3
end

local function syncEquippedAttributes(player: Player, allySession: PlayerAllySession): ()
	if player.Parent ~= Players then
		return
	end

	for slotIndex = 1, MAX_ALLY_SLOTS do
		local attrName = string.format("AllySlot%d", slotIndex)
		local allyKey = allySession.EquippedAllies[slotIndex]
		player:SetAttribute(attrName, allyKey or "")
	end
end

local function cloneEquippedAllies(allySession: PlayerAllySession): { [number]: string? }
	return {
		[1] = allySession.EquippedAllies[1],
		[2] = allySession.EquippedAllies[2],
		[3] = allySession.EquippedAllies[3],
	}
end

local function computeHorizontalPlayerBasis(rootPart: BasePart): (Vector3, Vector3)
	local look = rootPart.CFrame.LookVector
	local flatForward = Vector3.new(look.X, 0, look.Z)
	local forward = if flatForward.Magnitude > 0.001 then flatForward.Unit else Vector3.new(0, 0, -1)
	local right = forward:Cross(Vector3.yAxis).Unit
	return forward, right
end

local function getGroundSurfaceY(playerRoot: BasePart, towerId: string, currentFloor: number): number
	if currentFloor > 0 and towerId ~= "" then
		local bounds = SessionService.GetFloorBounds(towerId, currentFloor)
		if bounds then
			return bounds.SurfaceY
		end
	end
	return math.max(WorldConfig.HUB_SURFACE_Y, playerRoot.Position.Y - 3.0)
end

local function clampPositionToFloor(
	rawPos: Vector3,
	cubeSize: number,
	towerId: string,
	currentFloor: number
): Vector3
	if currentFloor <= 0 or towerId == "" then
		return rawPos
	end

	local bounds = SessionService.GetFloorBounds(towerId, currentFloor)
	if not bounds then
		return rawPos
	end

	local centerDelta = Vector3.new(rawPos.X - bounds.Center.X, 0, rawPos.Z - bounds.Center.Z)
	local maxRadius = bounds.Radius - (cubeSize * 0.5) - 1.2
	local clampedX = rawPos.X
	local clampedZ = rawPos.Z
	if centerDelta.Magnitude > maxRadius and centerDelta.Magnitude > 0.001 then
		local clamped = centerDelta.Unit * maxRadius
		clampedX = bounds.Center.X + clamped.X
		clampedZ = bounds.Center.Z + clamped.Z
	end

	return Vector3.new(clampedX, bounds.SurfaceY + (cubeSize * 0.5), clampedZ)
end

local function computeFormationWorldPos(
	playerRoot: BasePart,
	slotIndex: number,
	cubeSize: number,
	towerId: string,
	currentFloor: number
): (Vector3, Vector3)
	local forward, right = computeHorizontalPlayerBasis(playerRoot)
	local localOffset = FORMATION_OFFSETS[slotIndex] or Vector3.new(0, 0, 4.2)

	local worldHorizontalOffset = (right * localOffset.X) - (forward * localOffset.Z)
	local surfaceY = getGroundSurfaceY(playerRoot, towerId, currentFloor)
	local rawPos = Vector3.new(
		playerRoot.Position.X + worldHorizontalOffset.X,
		surfaceY + (cubeSize * 0.5),
		playerRoot.Position.Z + worldHorizontalOffset.Z
	)

	return clampPositionToFloor(rawPos, cubeSize, towerId, currentFloor), forward
end

local function computeHealSupportPos(
	playerRoot: BasePart,
	slotIndex: number,
	cubeSize: number,
	towerId: string,
	currentFloor: number,
	enemyPos: Vector3?
): (Vector3, Vector3)
	local playerForward, playerRight = computeHorizontalPlayerBasis(playerRoot)
	local backDir = -playerForward
	local sideDir = playerRight

	if enemyPos then
		local awayFromEnemy = Vector3.new(playerRoot.Position.X - enemyPos.X, 0, playerRoot.Position.Z - enemyPos.Z)
		if awayFromEnemy.Magnitude > 0.5 then
			backDir = awayFromEnemy.Unit
			sideDir = (-backDir):Cross(Vector3.yAxis).Unit
		end
	end

	local lateralSpread = (slotIndex - 2) * 1.8
	local offset = (backDir * HEAL_SUPPORT_DISTANCE) + (sideDir * lateralSpread)
	local surfaceY = getGroundSurfaceY(playerRoot, towerId, currentFloor)
	local rawPos = Vector3.new(
		playerRoot.Position.X + offset.X,
		surfaceY + (cubeSize * 0.5),
		playerRoot.Position.Z + offset.Z
	)
	local clampedPos = clampPositionToFloor(rawPos, cubeSize, towerId, currentFloor)

	local toPlayerFlat = Vector3.new(playerRoot.Position.X - clampedPos.X, 0, playerRoot.Position.Z - clampedPos.Z)
	local lookDir = if toPlayerFlat.Magnitude > 0.001 then toPlayerFlat.Unit else playerForward

	return clampedPos, lookDir
end

local function createAllyBillboard(
	allyPart: Part,
	stats: UnitStats,
	cubeSize: number,
	equippedItemName: string?
): ()
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "AllyBillboard"
	billboard.Size = UDim2.fromOffset(155, 38)
	billboard.StudsOffset = Vector3.new(0, (cubeSize * 0.5) + 1.6, 0)
	billboard.AlwaysOnTop = true
	billboard.MaxDistance = 100

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Name = "NameLabel"
	nameLabel.Size = UDim2.new(1, 0, 0, 18)
	nameLabel.Position = UDim2.fromOffset(0, 0)
	nameLabel.BackgroundTransparency = 1
	nameLabel.Font = Enum.Font.GothamBold
	nameLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	nameLabel.TextStrokeTransparency = 0.3
	nameLabel.TextSize = 12
	nameLabel.Text = stats.Name
	nameLabel.Parent = billboard

	local roleLabel = Instance.new("TextLabel")
	roleLabel.Name = "RoleLabel"
	roleLabel.Size = UDim2.new(1, 0, 0, 16)
	roleLabel.Position = UDim2.fromOffset(0, 18)
	roleLabel.BackgroundTransparency = 1
	roleLabel.Font = Enum.Font.GothamBold
	roleLabel.TextColor3 = ROLE_TEXT_COLORS[stats.Role] or Color3.fromRGB(220, 220, 220)
	roleLabel.TextStrokeTransparency = 0.35
	roleLabel.TextSize = 10
	roleLabel.Text = if equippedItemName ~= nil and equippedItemName ~= ""
		then string.format("[%s] • %s", stats.Role, equippedItemName)
		else string.format("[%s]", stats.Role)
	roleLabel.Parent = billboard

	billboard.Parent = allyPart
end

local function pulseAllyCube(ally: AllyInstance, highlightColor: Color3, now: number): ()
	if not ally.Part.Parent then
		return
	end
	ally.Part.Color = highlightColor
	ally.PulseUntilClock = now + 0.12
end

local function spawnAllyForSlot(
	player: Player,
	allySession: PlayerAllySession,
	slotIndex: number,
	resolvedUnit: EquippedUnitResolved,
	previousCFrame: CFrame?
): AllyInstance?
	local stats = resolvedUnit.EffectiveStats
	local allyKey = resolvedUnit.UnitId

	local combatSession = SessionService.EnsureSession(player)
	local sessionId = combatSession.SessionId
	local towerId = combatSession.CurrentTowerId
	local currentFloor = combatSession.CurrentFloor

	local unitTrove = allySession.SquadTrove:Extend()
	local cubeSize = getCubeSideForStats(stats)

	local cubePart = Instance.new("Part")
	cubePart.Name = string.format("%s_Slot%d_%s", player.Name, slotIndex, allyKey)
	cubePart.Shape = Enum.PartType.Block
	cubePart.Size = Vector3.new(cubeSize, cubeSize, cubeSize)
	cubePart.BrickColor = stats.Color
	cubePart.Material = Enum.Material.SmoothPlastic
	cubePart.TopSurface = Enum.SurfaceType.Smooth
	cubePart.BottomSurface = Enum.SurfaceType.Smooth
	cubePart.Anchored = true
	cubePart.CanCollide = false
	cubePart.CanTouch = false
	cubePart.CanQuery = false
	cubePart.CastShadow = false

	if previousCFrame ~= nil then
		cubePart.CFrame = previousCFrame
	else
		local _, _, rootPart = SessionService.GetAlivePlayerRoot(player)
		if rootPart then
			local spawnPos, forward = computeFormationWorldPos(rootPart, slotIndex, cubeSize, towerId, currentFloor)
			cubePart.CFrame = CFrame.lookAt(spawnPos, spawnPos + forward)
		else
			local fallbackOffset = FORMATION_OFFSETS[slotIndex] or Vector3.new(0, 0, 4.2)
			cubePart.CFrame = CFrame.new(fallbackOffset.X, WorldConfig.HUB_SURFACE_Y + (cubeSize * 0.5), fallbackOffset.Z)
		end
	end

	createAllyBillboard(cubePart, stats, cubeSize, resolvedUnit.EquippedItemName)
	WorldConfig.TagDynamicSessionEntity(cubePart, sessionId)
	cubePart.Parent = getOrCreateAlliesFolder()
	unitTrove:Add(cubePart)

	local instance: AllyInstance = {
		SlotIndex = slotIndex,
		UnitInstanceId = resolvedUnit.InstanceId,
		AllyKey = allyKey,
		Stats = stats,
		EquippedItemName = resolvedUnit.EquippedItemName,
		CubeSize = cubeSize,
		Part = cubePart,
		LastActionClock = 0,
		PulseUntilClock = 0,
		Trove = unitTrove,
	}

	return instance
end

local function rebuildPlayerSquad(player: Player, allySession: PlayerAllySession): ()
	local previousPositionsByInstanceId: { [string]: CFrame } = {}
	for slotIndex = 1, MAX_ALLY_SLOTS do
		local prevAlly = allySession.ActiveAllies[slotIndex]
		if prevAlly and prevAlly.Part.Parent then
			previousPositionsByInstanceId[prevAlly.UnitInstanceId] = prevAlly.Part.CFrame
		end
	end

	allySession.SquadTrove:Clean()
	table.clear(allySession.ActiveAllies)
	table.clear(allySession.EquippedAllies)

	local equippedUnits = CombatBridge.GetEquippedUnitsForCombat(player)
	for slotIndex = 1, MAX_ALLY_SLOTS do
		local resolved = equippedUnits[slotIndex]
		if resolved then
			allySession.EquippedAllies[slotIndex] = resolved.UnitId
			local prevCFrame = previousPositionsByInstanceId[resolved.InstanceId]
			allySession.ActiveAllies[slotIndex] = spawnAllyForSlot(player, allySession, slotIndex, resolved, prevCFrame)
		else
			allySession.EquippedAllies[slotIndex] = nil
		end
	end

	syncEquippedAttributes(player, allySession)
end

local function teleportSquadToPlayer(
	allySession: PlayerAllySession,
	playerRoot: BasePart,
	towerId: string,
	currentFloor: number
): ()
	for slotIndex = 1, MAX_ALLY_SLOTS do
		local ally = allySession.ActiveAllies[slotIndex]
		if ally and ally.Part.Parent then
			local targetPos, forward = computeFormationWorldPos(
				playerRoot,
				slotIndex,
				ally.CubeSize,
				towerId,
				currentFloor
			)
			ally.Part.CFrame = CFrame.lookAt(targetPos, targetPos + forward)
		end
	end
end

local function computeSiblingSeparation(allySession: PlayerAllySession, selfAlly: AllyInstance, pos: Vector3): Vector3
	local separation = Vector3.zero
	for otherSlot = 1, MAX_ALLY_SLOTS do
		local other = allySession.ActiveAllies[otherSlot]
		if other and other ~= selfAlly and other.Part.Parent then
			local diff = Vector3.new(pos.X - other.Part.Position.X, 0, pos.Z - other.Part.Position.Z)
			local dist = diff.Magnitude
			local minSpacing = (selfAlly.CubeSize + other.CubeSize) * 0.65
			if dist > 0.001 and dist < minSpacing then
				separation += (diff / dist) * ((minSpacing - dist) / minSpacing)
			elseif dist <= 0.001 and selfAlly.SlotIndex > other.SlotIndex then
				separation += Vector3.new(1, 0, 0)
			end
		end
	end
	return separation
end

local function updateSinglePlayerAllies(player: Player, allySession: PlayerAllySession, dt: number, now: number): ()
	local combatSession = SessionService.GetSession(player)
	local character, _, playerRoot = SessionService.GetAlivePlayerRoot(player)
	if not combatSession or not character or not playerRoot then
		return
	end

	local sessionId = combatSession.SessionId
	local towerId = combatSession.CurrentTowerId
	local currentFloor = combatSession.CurrentFloor
	local locationOrCharChanged = (allySession.LastTowerId ~= towerId)
		or (allySession.LastFloor ~= currentFloor)
		or (allySession.LastCharacter ~= character)

	if locationOrCharChanged then
		allySession.LastTowerId = towerId
		allySession.LastFloor = currentFloor
		allySession.LastCharacter = character
		teleportSquadToPlayer(allySession, playerRoot, towerId, currentFloor)
	end

	local floorEnemyRef = if currentFloor > 0 and towerId ~= ""
		then SessionService.FindClosestEnemy(sessionId, towerId, currentFloor, playerRoot.Position)
		else nil

	for slotIndex = 1, MAX_ALLY_SLOTS do
		local ally = allySession.ActiveAllies[slotIndex]
		if not ally or not ally.Part.Parent then
			continue
		end

		if ally.PulseUntilClock > 0 and now >= ally.PulseUntilClock then
			ally.PulseUntilClock = 0
			ally.Part.BrickColor = ally.Stats.Color
		end

		local formationPos, playerForward = computeFormationWorldPos(
			playerRoot,
			slotIndex,
			ally.CubeSize,
			towerId,
			currentFloor
		)
		local currentPos = ally.Part.Position
		local distToPlayer = (currentPos - playerRoot.Position).Magnitude

		if distToPlayer > FALLBACK_SNAP_DISTANCE or math.abs(currentPos.Y - formationPos.Y) > 16 then
			currentPos = formationPos
			ally.Part.CFrame = CFrame.lookAt(formationPos, formationPos + playerForward)
		end

		local desiredPos = formationPos
		local lookDirection = playerForward
		local moveSpeed = math.max(ally.Stats.Speed * 1.5, 22)
		local engageTarget = if (ally.Stats.Role == "DPS" or ally.Stats.Role == "Tank")
				and currentFloor > 0
				and towerId ~= ""
			then SessionService.FindClosestEnemy(sessionId, towerId, currentFloor, currentPos)
			else nil

		if ally.Stats.Role == "Heal" then
			if floorEnemyRef then
				desiredPos, lookDirection = computeHealSupportPos(
					playerRoot,
					slotIndex,
					ally.CubeSize,
					towerId,
					currentFloor,
					floorEnemyRef.Position
				)
				moveSpeed = math.max(ally.Stats.Speed * 1.5, 22)
			end
		elseif engageTarget then
			local toEnemyFlat = Vector3.new(
				engageTarget.Position.X - currentPos.X,
				0,
				engageTarget.Position.Z - currentPos.Z
			)
			local flatDist = toEnemyFlat.Magnitude
			local dirToEnemy = if flatDist > 0.001 then (toEnemyFlat / flatDist) else playerForward
			lookDirection = dirToEnemy

			local minBodyDist = (engageTarget.Size.X * 0.5) + (ally.CubeSize * 0.5) + 0.8
			local stopCenterDist = math.max(minBodyDist, ally.Stats.Range - 1.0)
			local targetY = formationPos.Y

			local basePos: Vector3
			if flatDist > stopCenterDist then
				basePos = Vector3.new(
					engageTarget.Position.X - (dirToEnemy.X * stopCenterDist),
					targetY,
					engageTarget.Position.Z - (dirToEnemy.Z * stopCenterDist)
				)
			elseif flatDist < minBodyDist then
				basePos = Vector3.new(
					engageTarget.Position.X - (dirToEnemy.X * minBodyDist),
					targetY,
					engageTarget.Position.Z - (dirToEnemy.Z * minBodyDist)
				)
			else
				basePos = Vector3.new(currentPos.X, targetY, currentPos.Z)
			end

			local separation = computeSiblingSeparation(allySession, ally, currentPos)
			if separation.Magnitude > 0.01 then
				basePos += separation * 1.6
				local afterToEnemy = Vector3.new(
					basePos.X - engageTarget.Position.X,
					0,
					basePos.Z - engageTarget.Position.Z
				)
				local maxEngageRadius = stopCenterDist + 0.4
				if afterToEnemy.Magnitude > maxEngageRadius and afterToEnemy.Magnitude > 0.001 then
					local clampedFromMob = afterToEnemy.Unit * maxEngageRadius
					basePos = Vector3.new(
						engageTarget.Position.X + clampedFromMob.X,
						targetY,
						engageTarget.Position.Z + clampedFromMob.Z
					)
				end
			end

			desiredPos = clampPositionToFloor(basePos, ally.CubeSize, towerId, currentFloor)
			moveSpeed = math.max(ally.Stats.Speed * 1.75, 26)
		end

		local flatDelta = Vector3.new(desiredPos.X - currentPos.X, 0, desiredPos.Z - currentPos.Z)
		local flatDistToDesired = flatDelta.Magnitude
		local nextX = currentPos.X
		local nextZ = currentPos.Z

		if flatDistToDesired > 0.04 then
			local step = math.min(moveSpeed * dt, flatDistToDesired)
			local moveDir = flatDelta / flatDistToDesired
			nextX += moveDir.X * step
			nextZ += moveDir.Z * step

			if not engageTarget and ally.Stats.Role ~= "Heal" and flatDistToDesired > 1.2 then
				lookDirection = moveDir
			end
		end

		currentPos = Vector3.new(nextX, desiredPos.Y, nextZ)

		if engageTarget then
			local updatedToEnemy = Vector3.new(
				engageTarget.Position.X - currentPos.X,
				0,
				engageTarget.Position.Z - currentPos.Z
			)
			if updatedToEnemy.Magnitude > 0.001 then
				lookDirection = updatedToEnemy.Unit
			end
		end

		ally.Part.CFrame = CFrame.lookAt(currentPos, currentPos + lookDirection)

		if (now - ally.LastActionClock) >= ally.Stats.Cooldown then
			if ally.Stats.Role == "Heal" then
				if combatSession.HP > 0 and combatSession.HP < combatSession.MaxHP then
					local flatDistToPlayer = Vector3.new(
						playerRoot.Position.X - currentPos.X,
						0,
						playerRoot.Position.Z - currentPos.Z
					).Magnitude
					if flatDistToPlayer <= ally.Stats.Range then
						local healed = SessionService.HealPlayer(player, ally.Stats.Damage)
						if healed then
							ally.LastActionClock = now
							pulseAllyCube(ally, Color3.fromRGB(200, 255, 210), now)
						end
					end
				end
			elseif engageTarget and currentFloor > 0 and towerId ~= "" then
				local centerDist = Vector3.new(
					engageTarget.Position.X - currentPos.X,
					0,
					engageTarget.Position.Z - currentPos.Z
				).Magnitude
				local distFromCubeEdge = math.max(
					0,
					centerDist - (engageTarget.Size.X * 0.5) - (ally.CubeSize * 0.5)
				)
				if distFromCubeEdge <= ally.Stats.Range then
					local didHit = SessionService.DamageEnemy(
						player,
						sessionId,
						towerId,
						currentFloor,
						engageTarget.MobId,
						ally.Stats.Damage
					)
					if didHit then
						ally.LastActionClock = now
						pulseAllyCube(ally, Color3.fromRGB(255, 255, 255), now)
					end
				end
			end
		end
	end
end

local function onPlayerAdded(player: Player): ()
	if AllySessions[player.UserId] then
		return
	end

	local combatSession = SessionService.EnsureSession(player)
	local playerTrove = serverTrove:Extend()
	local squadTrove = playerTrove:Extend()

	local allySession: PlayerAllySession = {
		EquippedAllies = {},
		ActiveAllies = {},
		LastTowerId = combatSession.CurrentTowerId,
		LastFloor = combatSession.CurrentFloor,
		LastCharacter = player.Character,
		PlayerTrove = playerTrove,
		SquadTrove = squadTrove,
	}

	AllySessions[player.UserId] = allySession
	rebuildPlayerSquad(player, allySession)

	playerTrove:Add(player.CharacterAdded:Connect(function(character: Model)
		local rootPart = character:WaitForChild("HumanoidRootPart", 10)
		if AllySessions[player.UserId] ~= allySession then
			return
		end

		local latestCombat = SessionService.GetSession(player)
		local towerId = if latestCombat then latestCombat.CurrentTowerId else ""
		local floorIndex = if latestCombat then latestCombat.CurrentFloor else 0
		allySession.LastCharacter = character
		allySession.LastTowerId = towerId
		allySession.LastFloor = floorIndex

		if rootPart and rootPart:IsA("BasePart") then
			teleportSquadToPlayer(allySession, rootPart, towerId, floorIndex)
		end
	end))
end

local function cleanupPlayer(player: Player): ()
	local userId = player.UserId
	SummonBusyByUserId[userId] = nil

	local allySession = AllySessions[userId]
	if allySession then
		serverTrove:Remove(allySession.PlayerTrove)
		AllySessions[userId] = nil
	end
end

local function rollSummonUnitKey(player: Player): string
	local luckBonus = SessionService.GetPlayerLuckBonus(player)
	if luckBonus > 0 and UnitsConfig.Allies.ArcherTonnerre ~= nil and UnitsConfig.Allies.Soigneur ~= nil then
		local rareChance = math.clamp(0.25 + (luckBonus * 0.35), 0.25, 0.75)
		if rng:NextNumber() <= rareChance then
			return if rng:NextNumber() < 0.5 then "ArcherTonnerre" else "Soigneur"
		end
	end
	return ALLY_POOL_KEYS[rng:NextInteger(1, #ALLY_POOL_KEYS)]
end

local function executeSummonAlly(player: Player): SummonAllyResponse
	if player.Parent ~= Players then
		return {
			Success = false,
			Message = "Joueur déconnecté",
			SummonedKey = nil,
			Shards = 0,
			EquippedAllies = {},
		}
	end

	local userId = player.UserId
	if SummonBusyByUserId[userId] then
		return {
			Success = false,
			Message = "Invocation déjà en cours",
			SummonedKey = nil,
			Shards = SessionService.GetShards(player),
			EquippedAllies = {},
		}
	end

	SummonBusyByUserId[userId] = true

	onPlayerAdded(player)
	local allySession = AllySessions[userId]
	if not allySession then
		SummonBusyByUserId[userId] = nil
		return {
			Success = false,
			Message = "Session introuvable",
			SummonedKey = nil,
			Shards = 0,
			EquippedAllies = {},
		}
	end

	if #ALLY_POOL_KEYS == 0 then
		SummonBusyByUserId[userId] = nil
		return {
			Success = false,
			Message = "Aucun allié configuré",
			SummonedKey = nil,
			Shards = SessionService.GetShards(player),
			EquippedAllies = cloneEquippedAllies(allySession),
		}
	end

	if not InventoryService.CanAddUnit(player) then
		SummonBusyByUserId[userId] = nil
		return {
			Success = false,
			Message = "Inventaire d'alliés plein !",
			SummonedKey = nil,
			Shards = SessionService.GetShards(player),
			EquippedAllies = cloneEquippedAllies(allySession),
		}
	end

	local spent, remainingShards = SessionService.TrySpendShards(player, SUMMON_COST)
	if not spent then
		SummonBusyByUserId[userId] = nil
		return {
			Success = false,
			Message = string.format("Éclats insuffisants (%d requis)", SUMMON_COST),
			SummonedKey = nil,
			Shards = remainingShards,
			EquippedAllies = cloneEquippedAllies(allySession),
		}
	end

	local pickedKey = rollSummonUnitKey(player)
	local addedUnit = InventoryService.AddUnit(player, pickedKey)
	rebuildPlayerSquad(player, allySession)
	SummonBusyByUserId[userId] = nil

	local unitStats = UnitsConfig.Allies[pickedKey]
	local displayName = if unitStats then unitStats.Name else pickedKey
	local wasAutoEquipped = false
	if addedUnit then
		for _, resolved in CombatBridge.GetEquippedUnitsForCombat(player) do
			if resolved.InstanceId == addedUnit.InstanceId then
				wasAutoEquipped = true
				break
			end
		end
	end

	local msg = if wasAutoEquipped
		then string.format("Ombre extraite : %s (Équipée dans l'équipe)", displayName)
		else string.format("Ombre extraite : %s (Envoyée dans Équipe & Sac)", displayName)

	return {
		Success = true,
		Message = msg,
		SummonedKey = pickedKey,
		Shards = remainingShards,
		EquippedAllies = cloneEquippedAllies(allySession),
	}
end

local function handleSummonRemote(player: Player, ...: unknown): SummonAllyResponse
	-- 1. Rate Limit en première instruction
	if not RateLimiter.Allow(player, "SummonAlly", 4, 2.0) then
		local allySession = AllySessions[player.UserId]
		return {
			Success = false,
			Message = "Action trop rapide",
			SummonedKey = nil,
			Shards = SessionService.GetShards(player),
			EquippedAllies = if allySession then cloneEquippedAllies(allySession) else {},
		}
	end

	-- 2. Rejet strict des arguments surnuméraires
	if select("#", ...) > 0 then
		RateLimiter.RecordViolation(player)
		local allySession = AllySessions[player.UserId]
		return {
			Success = false,
			Message = "Requête invalide",
			SummonedKey = nil,
			Shards = SessionService.GetShards(player),
			EquippedAllies = if allySession then cloneEquippedAllies(allySession) else {},
		}
	end

	return executeSummonAlly(player)
end

local function init(): ()
	getOrCreateAlliesFolder()
	SessionService.RegisterSummonHandler(executeSummonAlly)

	local unregisterSquadChange = CombatBridge.RegisterSquadChangedListener(function(player: Player)
		local allySession = AllySessions[player.UserId]
		if allySession then
			rebuildPlayerSquad(player, allySession)
		end
	end)
	serverTrove:Add(unregisterSquadChange)

	local unregisterSessionChange = SessionService.RegisterSessionChangedListener(
		function(player: Player, _oldSessionId: string, newSessionId: string)
			local allySession = AllySessions[player.UserId]
			if not allySession then
				return
			end
			for slotIndex = 1, MAX_ALLY_SLOTS do
				local ally = allySession.ActiveAllies[slotIndex]
				if ally and ally.Part.Parent then
					WorldConfig.TagDynamicSessionEntity(ally.Part, newSessionId)
				end
			end
		end
	)
	serverTrove:Add(unregisterSessionChange)

	local unregisterTeleport = SessionService.RegisterPlayerTeleportedListener(
		function(player: Player, towerId: string, floorIndex: number)
			local allySession = AllySessions[player.UserId]
			if not allySession then
				return
			end
			local _, _, rootPart = SessionService.GetAlivePlayerRoot(player)
			if rootPart then
				allySession.LastTowerId = towerId
				allySession.LastFloor = floorIndex
				teleportSquadToPlayer(allySession, rootPart, towerId, floorIndex)
			end
		end
	)
	serverTrove:Add(unregisterTeleport)
end

local function start(): ()
	local remotes = Remotes.Get()
	remotes.SummonAlly.OnServerInvoke = handleSummonRemote

	serverTrove:Add(RunService.Heartbeat:Connect(function(dt: number)
		local now = os.clock()
		for _, player in Players:GetPlayers() do
			local allySession = AllySessions[player.UserId]
			if allySession then
				updateSinglePlayerAllies(player, allySession, dt, now)
			end
		end
	end))
end

local AllyService = table.freeze({
	Init = init,
	Start = start,
	OnPlayerAdded = onPlayerAdded,
	CleanupPlayer = cleanupPlayer,
})

return AllyService
