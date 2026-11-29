--!strict

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local RateLimiter = require(ReplicatedStorage.Shared.RateLimiter)
local TroveUtil = require(ReplicatedStorage.Shared.TroveUtil)
local Types = require(ReplicatedStorage.Shared.Types)
local UnitsConfig = require(ReplicatedStorage.Shared.UnitsConfig)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)
local SessionService = require(ServerScriptService.Server.Services.SessionService)

type Trove = TroveUtil.Trove
type TowerId = Types.TowerId
type TowerDefinition = Types.TowerDefinition
type StaticFloorGeometry = Types.StaticFloorGeometry
type PlayerCombatSession = SessionService.PlayerCombatSession

type PromptBinding = {
	AnchorPart: BasePart,
	Prompt: ProximityPrompt,
	MaxDistance: number,
	ActionKey: string,
	Handler: (player: Player) -> (),
}

local WALL_HEIGHT = 18
local WALL_THICKNESS = 1.6
local WALL_SEGMENTS = 36
local PROMPT_DISTANCE_MARGIN = 6.0
local RED_TOWER_COUNTDOWN_DURATION = 2 * 3600

local mapTrove: Trove = TroveUtil.new()
local staticFloors: { [string]: StaticFloorGeometry } = {}
local pendingPromptBindings: { PromptBinding } = {}
local dpsDummyPartRef: BasePart? = nil

local countdownBodyLabelRef: TextLabel? = nil
local lbFloorsBodyRef: TextLabel? = nil
local lbShardsBodyRef: TextLabel? = nil
local afkSubLabelRef: TextLabel? = nil

local function makeFloorKey(towerId: string, floorIndex: number): string
	return string.format("%s:%d", towerId, floorIndex)
end

local function createPart(name: string, parent: Instance): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Material = Enum.Material.SmoothPlastic
	part.Parent = parent
	return part
end

local function createBillboardSign(
	parent: Instance,
	title: string,
	subtitle: string?,
	accentColor: Color3,
	studsOffset: Vector3,
	sizeOffset: Vector2,
	maxDistance: number
): (BillboardGui, TextLabel, TextLabel?)
	local bb = Instance.new("BillboardGui")
	bb.Name = "ZoneBillboard"
	bb.Size = UDim2.fromOffset(sizeOffset.X, sizeOffset.Y)
	bb.StudsOffset = studsOffset
	bb.AlwaysOnTop = false
	bb.MaxDistance = maxDistance

	local frame = Instance.new("Frame")
	frame.Name = "Container"
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = Color3.fromRGB(16, 18, 26)
	frame.BackgroundTransparency = 0.14
	frame.BorderSizePixel = 0
	frame.Parent = bb

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = frame

	local stroke = Instance.new("UIStroke")
	stroke.Color = accentColor
	stroke.Thickness = 2
	stroke.Transparency = 0.15
	stroke.Parent = frame

	local titleLabel = Instance.new("TextLabel")
	titleLabel.Name = "TitleLabel"
	titleLabel.Size = if subtitle then UDim2.new(1, -12, 0.56, 0) else UDim2.new(1, -12, 1, 0)
	titleLabel.Position = UDim2.fromOffset(6, if subtitle then 3 else 0)
	titleLabel.BackgroundTransparency = 1
	titleLabel.Font = Enum.Font.GothamBold
	titleLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	titleLabel.TextScaled = true
	titleLabel.Text = title
	titleLabel.Parent = frame

	local titleConstraint = Instance.new("UITextSizeConstraint")
	titleConstraint.MinTextSize = 10
	titleConstraint.MaxTextSize = 18
	titleConstraint.Parent = titleLabel

	local subLabel: TextLabel? = nil
	if subtitle then
		local lbl = Instance.new("TextLabel")
		lbl.Name = "SubtitleLabel"
		lbl.Size = UDim2.new(1, -12, 0.38, 0)
		lbl.Position = UDim2.new(0, 6, 0.58, 0)
		lbl.BackgroundTransparency = 1
		lbl.Font = Enum.Font.GothamMedium
		lbl.TextColor3 = accentColor
		lbl.TextScaled = true
		lbl.Text = subtitle
		lbl.Parent = frame

		local subConstraint = Instance.new("UITextSizeConstraint")
		subConstraint.MinTextSize = 9
		subConstraint.MaxTextSize = 14
		subConstraint.Parent = lbl
		subLabel = lbl
	end

	bb.Parent = parent
	return bb, titleLabel, subLabel
end

local function attachSurfaceBanner(
	part: BasePart,
	face: Enum.NormalId,
	headerText: string,
	bodyText: string,
	accentColor: Color3
): (TextLabel, TextLabel)
	local sgui = Instance.new("SurfaceGui")
	sgui.Name = "BoardSurfaceGui"
	sgui.Face = face
	sgui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sgui.PixelsPerStud = 36
	sgui.LightInfluence = 0

	local bg = Instance.new("Frame")
	bg.Name = "Bg"
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = Color3.fromRGB(16, 18, 26)
	bg.BorderSizePixel = 0
	bg.Parent = sgui

	local topStripe = Instance.new("Frame")
	topStripe.Name = "AccentBar"
	topStripe.Size = UDim2.new(1, 0, 0.24, 0)
	topStripe.BackgroundColor3 = accentColor
	topStripe.BorderSizePixel = 0
	topStripe.Parent = bg

	local header = Instance.new("TextLabel")
	header.Name = "HeaderLabel"
	header.Size = UDim2.new(0.94, 0, 0.86, 0)
	header.Position = UDim2.fromScale(0.03, 0.07)
	header.BackgroundTransparency = 1
	header.Font = Enum.Font.GothamBold
	header.TextColor3 = Color3.fromRGB(255, 255, 255)
	header.TextStrokeTransparency = 0.45
	header.TextScaled = true
	header.Text = headerText
	header.Parent = topStripe

	local body = Instance.new("TextLabel")
	body.Name = "BodyLabel"
	body.Size = UDim2.new(0.92, 0, 0.68, 0)
	body.Position = UDim2.fromScale(0.04, 0.28)
	body.BackgroundTransparency = 1
	body.Font = Enum.Font.GothamBold
	body.TextColor3 = Color3.fromRGB(235, 238, 248)
	body.TextScaled = true
	body.TextWrapped = true
	body.Text = bodyText
	body.Parent = bg

	sgui.Parent = part
	return header, body
end

local function createInteractivePedestal(
	parent: Instance,
	name: string,
	position: Vector3,
	lookTarget: Vector3,
	pedestalColor: Color3,
	titleText: string,
	actionText: string,
	objectText: string
): (Part, ProximityPrompt)
	local modelFolder = Instance.new("Folder")
	modelFolder.Name = name

	local base = createPart("Base", modelFolder)
	base.Size = Vector3.new(6.5, 1.0, 6.5)
	base.Color = Color3.fromRGB(42, 45, 58)
	base.CFrame = CFrame.lookAt(
		Vector3.new(position.X, position.Y + 0.5, position.Z),
		Vector3.new(lookTarget.X, position.Y + 0.5, lookTarget.Z)
	)

	local pillar = createPart("Pillar", modelFolder)
	pillar.Size = Vector3.new(4.2, 4.4, 2.4)
	pillar.Color = pedestalColor
	pillar.CFrame = CFrame.lookAt(
		Vector3.new(position.X, position.Y + 3.2, position.Z),
		Vector3.new(lookTarget.X, position.Y + 3.2, lookTarget.Z)
	)

	attachSurfaceBanner(pillar, Enum.NormalId.Front, objectText, titleText, pedestalColor)
	createBillboardSign(
		pillar,
		objectText,
		titleText,
		pedestalColor,
		Vector3.new(0, 4.0, 0),
		Vector2.new(175, 42),
		95
	)

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "InteractPrompt"
	prompt.ActionText = actionText
	prompt.ObjectText = objectText
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 11
	prompt.RequiresLineOfSight = false
	prompt.Parent = pillar

	modelFolder.Parent = parent
	return pillar, prompt
end

local function createTeleportStele(
	parent: Instance,
	towerDef: TowerDefinition,
	floorIndex: number,
	position: Vector3,
	lookTarget: Vector3
): Part
	local steleFolder = Instance.new("Folder")
	steleFolder.Name = string.format("Stele_%s_F%d", towerDef.Id, floorIndex)

	local plinth = createPart("StelePlinth", steleFolder)
	plinth.Size = Vector3.new(5.2, 0.8, 5.2)
	plinth.Color = Color3.fromRGB(36, 38, 48)
	plinth.CFrame = CFrame.lookAt(
		Vector3.new(position.X, position.Y + 0.4, position.Z),
		Vector3.new(lookTarget.X, position.Y + 0.4, lookTarget.Z)
	)

	local monolith = createPart("SteleMonolith", steleFolder)
	monolith.Size = Vector3.new(3.0, 7.2, 1.4)
	monolith.Color = towerDef.PrimaryColor
	monolith.CFrame = CFrame.lookAt(
		Vector3.new(position.X, position.Y + 4.4, position.Z),
		Vector3.new(lookTarget.X, position.Y + 4.4, lookTarget.Z)
	)
	monolith:SetAttribute("TowerId", towerDef.Id)
	monolith:SetAttribute("FloorIndex", floorIndex)

	local coreStrip = createPart("SteleCore", steleFolder)
	coreStrip.Size = Vector3.new(1.2, 5.4, 1.55)
	coreStrip.Color = towerDef.SecondaryColor
	coreStrip.CanCollide = false
	coreStrip.CFrame = monolith.CFrame

	local subLabel = if floorIndex == 0
		then "Entrée — Choisir un étage"
		elseif towerDef.IsEndless then "Arène Sans Fin / Retour Hub"
		else string.format("Étage %d — Voyage Rapide (0,1s)", floorIndex)

	attachSurfaceBanner(monolith, Enum.NormalId.Front, "STÈLE RAPIDE", towerDef.ShortName, towerDef.SecondaryColor)
	createBillboardSign(
		monolith,
		"Stèle de Téléportation",
		subLabel,
		towerDef.SecondaryColor,
		Vector3.new(0, 5.2, 0),
		Vector2.new(190, 44),
		105
	)

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "TeleportStelePrompt"
	prompt.ActionText = if towerDef.Locked then "Verrouillé (MàJ 1)" else "Téléportation Rapide"
	prompt.ObjectText = towerDef.ShortName
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = monolith

	CollectionService:AddTag(monolith, WorldConfig.STELE_TAG)
	steleFolder.Parent = parent
	return monolith
end

local function normalizeAngleDiff(a: number, b: number): number
	local diff = (a - b) % (math.pi * 2)
	if diff > math.pi then
		diff -= (math.pi * 2)
	end
	return math.abs(diff)
end

local function createPerimeterWalls(
	parent: Instance,
	center: Vector3,
	radius: number,
	bridgeOpeningAngleRad: number?
): ()
	local wallsFolder = Instance.new("Folder")
	wallsFolder.Name = "InvisibleWalls"

	local angleStep = (math.pi * 2) / WALL_SEGMENTS
	local chordLength = 2 * radius * math.sin(angleStep * 0.5)
	local segmentWidth = chordLength + 1.4
	local wallCenterY = center.Y + (WorldConfig.ARENA_THICKNESS * 0.5) + (WALL_HEIGHT * 0.5)
	local halfOpeningRad = math.asin(math.clamp(12.5 / radius, 0.1, 0.8))

	for i = 0, WALL_SEGMENTS - 1 do
		local angle = i * angleStep
		if bridgeOpeningAngleRad ~= nil then
			if normalizeAngleDiff(angle, bridgeOpeningAngleRad) <= halfOpeningRad then
				continue
			end
		end

		local offsetX = math.sin(angle) * radius
		local offsetZ = math.cos(angle) * radius
		local wallPos = Vector3.new(center.X + offsetX, wallCenterY, center.Z + offsetZ)

		local wall = createPart(string.format("Wall_%02d", i + 1), wallsFolder)
		wall.Size = Vector3.new(segmentWidth, WALL_HEIGHT, WALL_THICKNESS)
		wall.Transparency = 1
		wall.CastShadow = false
		wall.CFrame = CFrame.lookAt(wallPos, Vector3.new(center.X, wallCenterY, center.Z))
	end

	wallsFolder.Parent = parent
end

local function registerSecuredPrompt(
	anchorPart: BasePart,
	prompt: ProximityPrompt,
	actionKey: string,
	handler: (player: Player) -> ()
): ()
	table.insert(pendingPromptBindings, {
		AnchorPart = anchorPart,
		Prompt = prompt,
		MaxDistance = prompt.MaxActivationDistance + PROMPT_DISTANCE_MARGIN,
		ActionKey = actionKey,
		Handler = handler,
	})
end

local function handleLockedTowerPrompt(player: Player): ()
	SessionService.SendHubNotification(
		player,
		"Tour Écarlate (Feu/Sang) verrouillée : Prochainement - MàJ 1 !",
		Color3.fromRGB(255, 95, 105)
	)
end

local function handleGrimoirePrompt(player: Player): ()
	local res = SessionService.InvokeSummonForPlayer(player)
	if res then
		SessionService.SendHubNotification(
			player,
			res.Message,
			if res.Success then Color3.fromRGB(175, 130, 255) else Color3.fromRGB(255, 110, 110)
		)
	end
end

local function handlePacksPrompt(player: Player): ()
	SessionService.SendHubNotification(
		player,
		"Borne Packs : Boutique Robux désactivée en Greybox V0 (Utilisez vos Éclats au Grimoire).",
		Color3.fromRGB(125, 185, 255)
	)
end

local function handleAwakenPrompt(player: Player): ()
	SessionService.InvokeSwitchPassiveForPlayer(player, nil)
	local session = SessionService.GetSession(player)
	local activeName = if session and session.EquippedPassive == "Tonnerre" then "Tonnerre" else "Ombres"
	SessionService.SendHubNotification(
		player,
		string.format("Autel d'Éveil : Passif basculé sur [%s] !", activeName),
		Color3.fromRGB(255, 215, 85)
	)
end

local function handleRecyclePrompt(player: Player): ()
	SessionService.SendHubNotification(
		player,
		"Creuset de Recyclage : Inventaire complet & fusion prévus en Brique 2.",
		Color3.fromRGB(115, 235, 195)
	)
end

local function handleSquadInspectPrompt(player: Player): ()
	local raw1: unknown = player:GetAttribute("AllySlot1")
	local raw2: unknown = player:GetAttribute("AllySlot2")
	local raw3: unknown = player:GetAttribute("AllySlot3")
	local s1 = if typeof(raw1) == "string" then raw1 else ""
	local s2 = if typeof(raw2) == "string" then raw2 else ""
	local s3 = if typeof(raw3) == "string" then raw3 else ""
	local function fmtSlot(key: string): string
		if key == "" then
			return "Vide"
		end
		local st = UnitsConfig.Allies[key]
		return if st then st.Name else key
	end
	SessionService.SendHubNotification(
		player,
		string.format("Escouade active — [1: %s] [2: %s] [3: %s]", fmtSlot(s1), fmtSlot(s2), fmtSlot(s3)),
		Color3.fromRGB(115, 195, 255)
	)
end

local function buildBridgeAndGate(bridgesFolder: Instance, stelesFolder: Instance, towerDef: TowerDefinition): ()
	local geom = WorldConfig.GetBridgeGeometry(towerDef.Id)
	local towerBridgeFolder = Instance.new("Folder")
	towerBridgeFolder.Name = string.format("Bridge_%s", towerDef.Id)

	local guideLen = (
		Vector3.new(geom.StartPos.X, WorldConfig.HUB_SURFACE_Y, geom.StartPos.Z)
		- Vector3.new(0, WorldConfig.HUB_SURFACE_Y, 0)
	).Magnitude - 14
	if guideLen > 10 then
		local guideMid = geom.DirectionFlat * (14 + (guideLen * 0.5))
		local guidePath = createPart("HubGuidePath", towerBridgeFolder)
		guidePath.Size = Vector3.new(8, 0.12, guideLen)
		guidePath.Color = towerDef.PrimaryColor
		guidePath.CanCollide = false
		guidePath.CFrame = CFrame.lookAt(
			Vector3.new(guideMid.X, WorldConfig.HUB_SURFACE_Y + 0.06, guideMid.Z),
			Vector3.new(geom.StartPos.X, WorldConfig.HUB_SURFACE_Y + 0.06, geom.StartPos.Z)
		)
	end

	local deck = createPart("BridgeDeck", towerBridgeFolder)
	deck.Size = Vector3.new(towerDef.BridgeWidth, WorldConfig.BRIDGE_THICKNESS, geom.ActualLength)
	deck.Color = Color3.fromRGB(68, 72, 86)
	deck.CFrame = CFrame.lookAt(geom.Midpoint, geom.EndPos)

	local centerStripe = createPart("BridgeStripe", towerBridgeFolder)
	centerStripe.Size = Vector3.new(3.2, 0.12, geom.ActualLength - 2)
	centerStripe.Color = towerDef.PrimaryColor
	centerStripe.CanCollide = false
	centerStripe.CFrame = deck.CFrame * CFrame.new(0, (WorldConfig.BRIDGE_THICKNESS * 0.5) + 0.06, 0)

	for _, sideSign in { -1, 1 } do
		local curb = createPart(if sideSign < 0 then "CurbLeft" else "CurbRight", towerBridgeFolder)
		curb.Size = Vector3.new(1.2, 1.4, geom.ActualLength)
		curb.Color = towerDef.PrimaryColor
		curb.CFrame = deck.CFrame * CFrame.new(sideSign * ((towerDef.BridgeWidth * 0.5) - 0.6), 1.2, 0)
	end

	local rightFlat = geom.DirectionFlat:Cross(Vector3.yAxis).Unit
	local gateBasePos = Vector3.new(geom.StartPos.X, WorldConfig.HUB_SURFACE_Y, geom.StartPos.Z)
	local archHeight = 16

	for _, sideSign in { -1, 1 } do
		local pillar = createPart("GatePillar", towerBridgeFolder)
		pillar.Size = Vector3.new(2.8, archHeight, 2.8)
		pillar.Color = towerDef.PrimaryColor
		local pPos = gateBasePos + (rightFlat * (sideSign * 9.5)) + Vector3.new(0, archHeight * 0.5, 0)
		pillar.CFrame = CFrame.lookAt(pPos, pPos - geom.DirectionFlat)
	end

	local lintel = createPart("GateHeader", towerBridgeFolder)
	lintel.Size = Vector3.new(22.5, 4.2, 2.6)
	lintel.Color = Color3.fromRGB(26, 28, 38)
	local lintelPos = gateBasePos + Vector3.new(0, archHeight + 1.8, 0)
	lintel.CFrame = CFrame.lookAt(lintelPos, lintelPos - geom.DirectionFlat)

	attachSurfaceBanner(lintel, Enum.NormalId.Front, towerDef.DisplayName, towerDef.Subtitle, towerDef.PrimaryColor)
	createBillboardSign(
		lintel,
		towerDef.DisplayName,
		towerDef.Subtitle,
		towerDef.SecondaryColor,
		Vector3.new(0, 4.5, 0),
		Vector2.new(255, 52),
		280
	)

	if not towerDef.Locked then
		local stelePos = gateBasePos - (geom.DirectionFlat * 4.5) + (rightFlat * 13.0)
		local steleLook = gateBasePos - (geom.DirectionFlat * 10)
		createTeleportStele(stelesFolder, towerDef, 0, stelePos, steleLook)
	else
		local barrierPos = geom.EndPos - (geom.DirectionFlat * 6) + Vector3.new(0, 7.5, 0)
		local barrier = createPart("LockedTowerBarrier", towerBridgeFolder)
		barrier.Size = Vector3.new(towerDef.BridgeWidth + 2, 16, 1.8)
		barrier.Color = Color3.fromRGB(220, 35, 50)
		barrier.Transparency = 0.35
		barrier.CanCollide = true
		barrier.CFrame = CFrame.lookAt(barrierPos, barrierPos - geom.DirectionFlat)

		attachSurfaceBanner(
			barrier,
			Enum.NormalId.Front,
			"ACCÈS VERROUILLÉ",
			"Tour Écarlate (Feu/Sang)\nProchainement - MàJ 1",
			Color3.fromRGB(220, 35, 50)
		)
		createBillboardSign(
			barrier,
			"🔒 Tour Écarlate (Feu/Sang)",
			"Prochainement - MàJ 1",
			Color3.fromRGB(255, 95, 105),
			Vector3.new(0, 10.5, 0),
			Vector2.new(240, 52),
			220
		)

		local lockPrompt = Instance.new("ProximityPrompt")
		lockPrompt.Name = "LockedTowerPrompt"
		lockPrompt.ActionText = "Inspecter le Sceau"
		lockPrompt.ObjectText = "Tour Écarlate"
		lockPrompt.HoldDuration = 0
		lockPrompt.MaxActivationDistance = 14
		lockPrompt.RequiresLineOfSight = false
		lockPrompt.Parent = barrier

		registerSecuredPrompt(barrier, lockPrompt, "HubLockedSeal", handleLockedTowerPrompt)
	end

	towerBridgeFolder.Parent = bridgesFolder
end

local function buildTowers(towersRoot: Instance, stelesFolder: Instance): ()
	for _, towerId in WorldConfig.TOWER_ORDER do
		local def = WorldConfig.GetTowerDefinition(towerId)
		local geom = WorldConfig.GetBridgeGeometry(towerId)
		local rightFlat = geom.DirectionFlat:Cross(Vector3.yAxis).Unit

		local towerFolder = Instance.new("Folder")
		towerFolder.Name = def.Id
		towerFolder:SetAttribute("TowerId", def.Id)
		towerFolder:SetAttribute("Locked", def.Locked)

		for floorIndex = 1, def.FloorCount do
			local floorCenter = WorldConfig.GetFloorCenter(towerId, floorIndex)
			local surfaceY = floorCenter.Y + (WorldConfig.ARENA_THICKNESS * 0.5)

			local floorFolder = Instance.new("Folder")
			floorFolder.Name = string.format("Floor_%d", floorIndex)
			floorFolder:SetAttribute("TowerId", def.Id)
			floorFolder:SetAttribute("FloorIndex", floorIndex)
			floorFolder:SetAttribute("CenterPosition", floorCenter)
			floorFolder:SetAttribute("Radius", def.ArenaRadius)

			local arenaPlatform = createPart("ArenaPlatform", floorFolder)
			arenaPlatform.Shape = Enum.PartType.Cylinder
			arenaPlatform.Size = Vector3.new(WorldConfig.ARENA_THICKNESS, def.ArenaRadius * 2, def.ArenaRadius * 2)
			arenaPlatform.CFrame = CFrame.new(floorCenter) * CFrame.Angles(0, 0, math.rad(90))
			arenaPlatform.BrickColor = def.FloorBrickColors[floorIndex]
				or def.FloorBrickColors[#def.FloorBrickColors]
				or BrickColor.new("Medium stone grey")

			local centerRing = createPart("ArenaCenterMark", floorFolder)
			centerRing.Shape = Enum.PartType.Cylinder
			centerRing.Size = Vector3.new(0.12, 12, 12)
			centerRing.Color = def.PrimaryColor
			centerRing.Transparency = 0.45
			centerRing.CanCollide = false
			centerRing.CanQuery = false
			centerRing.CFrame = CFrame.new(floorCenter.X, surfaceY + 0.06, floorCenter.Z)
				* CFrame.Angles(0, 0, math.rad(90))

			local signAnchor = createPart("FloorSignPost", floorFolder)
			signAnchor.Size = Vector3.new(8, 3.6, 1.0)
			signAnchor.Color = Color3.fromRGB(24, 26, 36)
			signAnchor.CanCollide = false
			local signPos = floorCenter + (geom.DirectionFlat * (def.ArenaRadius - 2.2)) + Vector3.new(0, 4.2, 0)
			signAnchor.CFrame = CFrame.lookAt(signPos, Vector3.new(floorCenter.X, signPos.Y, floorCenter.Z))

			local floorTitle = if def.IsEndless
				then "ARÈNE SANS FIN"
				elseif def.Locked then "TOUR ÉCARLATE"
				else string.format("ÉTAGE %d / %d", floorIndex, def.FloorCount)

			attachSurfaceBanner(signAnchor, Enum.NormalId.Front, def.ShortName, floorTitle, def.PrimaryColor)
			createBillboardSign(
				signAnchor,
				string.format("%s — %s", def.ShortName, floorTitle),
				if def.Locked then "Prochainement - MàJ 1" else def.Subtitle,
				def.SecondaryColor,
				Vector3.new(0, 3.2, 0),
				Vector2.new(220, 44),
				170
			)

			local openingAngle: number? = if floorIndex == 1 then geom.InwardAngleRad else nil
			createPerimeterWalls(floorFolder, floorCenter, def.ArenaRadius, openingAngle)

			if not def.Locked then
				local steleEdgeDist = def.ArenaRadius - 5.5
				local steleOffset = (-geom.DirectionFlat * (steleEdgeDist * 0.82)) + (rightFlat * (steleEdgeDist * 0.52))
				local steleWorldPos = Vector3.new(
					floorCenter.X + steleOffset.X,
					surfaceY,
					floorCenter.Z + steleOffset.Z
				)
				createTeleportStele(
					stelesFolder,
					def,
					floorIndex,
					steleWorldPos,
					Vector3.new(floorCenter.X, surfaceY, floorCenter.Z)
				)
			end

			floorFolder.Parent = towerFolder

			staticFloors[makeFloorKey(towerId, floorIndex)] = {
				TowerId = towerId,
				FloorIndex = floorIndex,
				Center = floorCenter,
				Radius = def.ArenaRadius,
				SurfaceY = surfaceY,
				SpawnOffsetDir = -geom.DirectionFlat,
			}
		end

		if def.Locked then
			local baseCenter = WorldConfig.GetFloorCenter(towerId, 1)
			local spire = createPart("ScarletSpireLandmark", towerFolder)
			spire.Size = Vector3.new(18, 195, 18)
			spire.Color = Color3.fromRGB(135, 18, 28)
			spire.Position = Vector3.new(baseCenter.X, baseCenter.Y + 98, baseCenter.Z)
		end

		towerFolder.Parent = towersRoot
	end
end

local function formatCountdownClock(remainingSec: number): string
	local clamped = math.max(0, math.floor(remainingSec))
	local h = clamped // 3600
	local m = (clamped % 3600) // 60
	local s = clamped % 60
	return string.format("%02d:%02d:%02d", h, m, s)
end

local function buildHubZones(hubFolder: Instance): ()
	local surfaceY = WorldConfig.HUB_SURFACE_Y

	local centerDais = createPart("SpawnCenterRing", hubFolder)
	centerDais.Shape = Enum.PartType.Cylinder
	centerDais.Size = Vector3.new(0.24, 26, 26)
	centerDais.Color = Color3.fromRGB(58, 64, 84)
	centerDais.CanCollide = false
	centerDais.CFrame = CFrame.new(0, surfaceY + 0.12, 0) * CFrame.Angles(0, 0, math.rad(90))

	local spawnLocation = Instance.new("SpawnLocation")
	spawnLocation.Name = "SpawnLocation"
	spawnLocation.Size = Vector3.new(12, 0.6, 12)
	spawnLocation.CFrame = CFrame.lookAt(Vector3.new(0, surfaceY + 0.3, 14), Vector3.new(0, surfaceY + 0.3, -20))
	spawnLocation.Anchored = true
	spawnLocation.CanCollide = true
	spawnLocation.Neutral = true
	spawnLocation.BrickColor = BrickColor.new("Institutional white")
	spawnLocation.Material = Enum.Material.SmoothPlastic
	spawnLocation.TopSurface = Enum.SurfaceType.Smooth
	spawnLocation.BottomSurface = Enum.SurfaceType.Smooth
	spawnLocation.Parent = hubFolder

	-- 1. Zone Nord (-Z) : Mannequin DPS + Leaderboards + Compte à rebours Tour Rouge
	local northFolder = Instance.new("Folder")
	northFolder.Name = "NorthZone_TrainingAndBoards"

	local dummyPad = createPart("DpsTrainingPad", northFolder)
	dummyPad.Shape = Enum.PartType.Cylinder
	dummyPad.Size = Vector3.new(0.3, 18, 18)
	dummyPad.Color = Color3.fromRGB(85, 42, 48)
	dummyPad.CanCollide = false
	dummyPad.CFrame = CFrame.new(WorldConfig.DPS_DUMMY_POS.X, surfaceY + 0.15, WorldConfig.DPS_DUMMY_POS.Z)
		* CFrame.Angles(0, 0, math.rad(90))

	local dummyPost = createPart("DummyStand", northFolder)
	dummyPost.Size = Vector3.new(1.6, 2.2, 1.6)
	dummyPost.Color = Color3.fromRGB(55, 55, 62)
	dummyPost.Position = Vector3.new(WorldConfig.DPS_DUMMY_POS.X, surfaceY + 1.1, WorldConfig.DPS_DUMMY_POS.Z)

	local dpsDummy = createPart("DpsDummy", northFolder)
	dpsDummy.Size = Vector3.new(3.8, 5.6, 3.8)
	dpsDummy.Color = Color3.fromRGB(215, 72, 58)
	dpsDummy.CFrame = CFrame.lookAt(
		Vector3.new(WorldConfig.DPS_DUMMY_POS.X, surfaceY + 4.2, WorldConfig.DPS_DUMMY_POS.Z),
		Vector3.new(0, surfaceY + 4.2, 0)
	)
	dpsDummy:SetAttribute("IsDpsDummy", true)
	dpsDummyPartRef = dpsDummy

	createBillboardSign(
		dpsDummy,
		"Mannequin DPS d'Entraînement",
		"DPS (5s) : 0  |  Dernier coup : 0",
		Color3.fromRGB(255, 135, 95),
		Vector3.new(0, 4.8, 0),
		Vector2.new(235, 50),
		120
	)

	local redCountdownBoard = createPart("RedTowerCountdownBoard", northFolder)
	redCountdownBoard.Size = Vector3.new(24, 11, 1.6)
	redCountdownBoard.Color = Color3.fromRGB(32, 16, 22)
	redCountdownBoard.CFrame = CFrame.lookAt(Vector3.new(0, surfaceY + 8.5, -72), Vector3.new(0, surfaceY + 8.5, 0))

	local _, countdownBodyLabel = attachSurfaceBanner(
		redCountdownBoard,
		Enum.NormalId.Front,
		"COMPTE À REBOURS TOUR ROUGE",
		"02:00:00\nApparition Faille Écarlate (MàJ 1)",
		Color3.fromRGB(195, 32, 46)
	)
	countdownBodyLabelRef = countdownBodyLabel

	createBillboardSign(
		redCountdownBoard,
		"Compte à rebours Tour Rouge",
		"Événement Raid Écarlate — MàJ 1",
		Color3.fromRGB(255, 85, 95),
		Vector3.new(0, 7.5, 0),
		Vector2.new(240, 46),
		220
	)

	local lbFloorsPart = createPart("Leaderboard_Progression", northFolder)
	lbFloorsPart.Size = Vector3.new(16, 10, 1.4)
	lbFloorsPart.Color = Color3.fromRGB(24, 28, 42)
	lbFloorsPart.CFrame = CFrame.lookAt(Vector3.new(-24, surfaceY + 7.5, -69), Vector3.new(-10, surfaceY + 7.5, 0))
	local _, lbFloorsBody = attachSurfaceBanner(
		lbFloorsPart,
		Enum.NormalId.Front,
		"LEADERBOARD — ÉTAGES",
		"1. En attente...\n2. -\n3. -",
		Color3.fromRGB(95, 130, 235)
	)
	lbFloorsBodyRef = lbFloorsBody

	createBillboardSign(
		lbFloorsPart,
		"Classement Progression",
		"Étages franchis (Session)",
		Color3.fromRGB(125, 165, 255),
		Vector3.new(0, 6.8, 0),
		Vector2.new(195, 42),
		180
	)

	local lbShardsPart = createPart("Leaderboard_Shards", northFolder)
	lbShardsPart.Size = Vector3.new(16, 10, 1.4)
	lbShardsPart.Color = Color3.fromRGB(24, 28, 42)
	lbShardsPart.CFrame = CFrame.lookAt(Vector3.new(24, surfaceY + 7.5, -69), Vector3.new(10, surfaceY + 7.5, 0))
	local _, lbShardsBody = attachSurfaceBanner(
		lbShardsPart,
		Enum.NormalId.Front,
		"LEADERBOARD — ÉCLATS",
		"1. En attente...\n2. -\n3. -",
		Color3.fromRGB(155, 95, 235)
	)
	lbShardsBodyRef = lbShardsBody

	createBillboardSign(
		lbShardsPart,
		"Classement Richesse",
		"Éclats d'Ombre accumulés",
		Color3.fromRGB(195, 140, 255),
		Vector3.new(0, 6.8, 0),
		Vector2.new(195, 42),
		180
	)

	northFolder.Parent = hubFolder

	-- 2. Zone Ouest (-X) : Packs & Grimoire d'Extraction
	local westFolder = Instance.new("Folder")
	westFolder.Name = "WestZone_PacksAndGrimoire"

	local westPad = createPart("WestZonePad", westFolder)
	westPad.Size = Vector3.new(24, 0.3, 38)
	westPad.Color = Color3.fromRGB(58, 38, 98)
	westPad.Position = Vector3.new(-56, surfaceY + 0.15, 0)

	local westSignArch = createPart("WestZoneHeader", westFolder)
	westSignArch.Size = Vector3.new(1.6, 4.2, 26)
	westSignArch.Color = Color3.fromRGB(28, 22, 46)
	westSignArch.Position = Vector3.new(-66, surfaceY + 11, 0)
	createBillboardSign(
		westSignArch,
		"ZONE OUEST — PACKS & GRIMOIRE",
		"Extraction d'Ombres & Boutique V0",
		Color3.fromRGB(180, 125, 255),
		Vector3.new(0, 3.8, 0),
		Vector2.new(250, 48),
		200
	)

	local grimoirePillar, grimoirePrompt = createInteractivePedestal(
		westFolder,
		"Socle_GrimoireExtraction",
		Vector3.new(-54, surfaceY + 0.3, -9),
		Vector3.new(0, surfaceY + 0.3, -9),
		Color3.fromRGB(122, 68, 225),
		string.format("%d Éclats par Invocation", UnitsConfig.Combat.SummonCost),
		string.format("Extraire une Ombre (%d Éclats)", UnitsConfig.Combat.SummonCost),
		"Grimoire d'Extraction"
	)

	local packsPillar, packsPrompt = createInteractivePedestal(
		westFolder,
		"Socle_PacksBoutique",
		Vector3.new(-54, surfaceY + 0.3, 9),
		Vector3.new(0, surfaceY + 0.3, 9),
		Color3.fromRGB(82, 115, 225),
		"Packs Starter & Bénédictions",
		"Consulter les Packs",
		"Borne Packs"
	)

	registerSecuredPrompt(grimoirePillar, grimoirePrompt, "HubGrimoireSummon", handleGrimoirePrompt)
	registerSecuredPrompt(packsPillar, packsPrompt, "HubPacksInfo", handlePacksPrompt)

	westFolder.Parent = hubFolder

	-- 3. Zone Est (+X) : Autel d'Éveil & Recyclage
	local eastFolder = Instance.new("Folder")
	eastFolder.Name = "EastZone_AwakeningAndRecycle"

	local eastPad = createPart("EastZonePad", eastFolder)
	eastPad.Size = Vector3.new(24, 0.3, 38)
	eastPad.Color = Color3.fromRGB(98, 72, 26)
	eastPad.Position = Vector3.new(56, surfaceY + 0.15, 0)

	local eastSignArch = createPart("EastZoneHeader", eastFolder)
	eastSignArch.Size = Vector3.new(1.6, 4.2, 26)
	eastSignArch.Color = Color3.fromRGB(44, 34, 18)
	eastSignArch.Position = Vector3.new(66, surfaceY + 11, 0)
	createBillboardSign(
		eastSignArch,
		"ZONE EST — AUTEL D'ÉVEIL & RECYCLAGE",
		"Éveil de Passif & Fusion d'Essences",
		Color3.fromRGB(255, 205, 80),
		Vector3.new(0, 3.8, 0),
		Vector2.new(265, 48),
		200
	)

	local awakenPillar, awakenPrompt = createInteractivePedestal(
		eastFolder,
		"Socle_AutelEveil",
		Vector3.new(54, surfaceY + 0.3, -9),
		Vector3.new(0, surfaceY + 0.3, -9),
		Color3.fromRGB(215, 162, 42),
		"Alterner Ombres / Tonnerre",
		"Éveiller / Changer de Passif",
		"Autel d'Éveil"
	)

	local recyclePillar, recyclePrompt = createInteractivePedestal(
		eastFolder,
		"Socle_AutelRecyclage",
		Vector3.new(54, surfaceY + 0.3, 9),
		Vector3.new(0, surfaceY + 0.3, 9),
		Color3.fromRGB(52, 168, 138),
		"Conversion Doublons -> Éclats",
		"Ouvrir le Recyclage",
		"Creuset de Recyclage"
	)

	registerSecuredPrompt(awakenPillar, awakenPrompt, "HubAwakenSwitch", handleAwakenPrompt)
	registerSecuredPrompt(recyclePillar, recyclePrompt, "HubRecycleInfo", handleRecyclePrompt)

	eastFolder.Parent = hubFolder

	-- 4. Zone Sud (+Z) : Gestion d'Escouade + Zone AFK Active
	local southFolder = Instance.new("Folder")
	southFolder.Name = "SouthZone_SquadAndAfk"

	local squadPad = createPart("SquadZonePad", southFolder)
	squadPad.Size = Vector3.new(34, 0.3, 24)
	squadPad.Color = Color3.fromRGB(36, 68, 108)
	squadPad.Position = Vector3.new(-28, surfaceY + 0.15, 54)

	local squadPillar, squadPrompt = createInteractivePedestal(
		southFolder,
		"Socle_GestionEscouade",
		Vector3.new(-28, surfaceY + 0.3, 58),
		Vector3.new(-28, surfaceY + 0.3, 0),
		Color3.fromRGB(62, 135, 215),
		"3 Slots Actifs autour du Joueur",
		"Inspecter l'Escouade",
		"Gestion d'Escouade"
	)

	for slotIdx = 1, UnitsConfig.Combat.MaxAllySlots do
		local slotPreview = createPart(string.format("SquadSlotPedestal_%d", slotIdx), southFolder)
		slotPreview.Shape = Enum.PartType.Cylinder
		slotPreview.Size = Vector3.new(0.5, 4.2, 4.2)
		slotPreview.Color = Color3.fromRGB(82, 155, 235)
		slotPreview.CFrame = CFrame.new(-28 + ((slotIdx - 2) * 7.5), surfaceY + 0.45, 49)
			* CFrame.Angles(0, 0, math.rad(90))
	end

	registerSecuredPrompt(squadPillar, squadPrompt, "HubSquadInspect", handleSquadInspectPrompt)

	local afkPad = createPart("AfkActiveFloor", southFolder)
	afkPad.Size = WorldConfig.AFK_ZONE_SIZE
	afkPad.Color = Color3.fromRGB(32, 118, 72)
	afkPad.Position = WorldConfig.AFK_ZONE_CENTER

	local afkHalfX = WorldConfig.AFK_ZONE_SIZE.X * 0.5
	local afkHalfZ = WorldConfig.AFK_ZONE_SIZE.Z * 0.5
	local borderColor = Color3.fromRGB(95, 245, 145)

	local borderNorth = createPart("AfkBorderN", southFolder)
	borderNorth.Size = Vector3.new(WorldConfig.AFK_ZONE_SIZE.X, 0.45, 0.8)
	borderNorth.Color = borderColor
	borderNorth.CanCollide = false
	borderNorth.Position = WorldConfig.AFK_ZONE_CENTER + Vector3.new(0, 0.15, -afkHalfZ + 0.4)

	local borderSouth = createPart("AfkBorderS", southFolder)
	borderSouth.Size = Vector3.new(WorldConfig.AFK_ZONE_SIZE.X, 0.45, 0.8)
	borderSouth.Color = borderColor
	borderSouth.CanCollide = false
	borderSouth.Position = WorldConfig.AFK_ZONE_CENTER + Vector3.new(0, 0.15, afkHalfZ - 0.4)

	local borderWest = createPart("AfkBorderW", southFolder)
	borderWest.Size = Vector3.new(0.8, 0.45, WorldConfig.AFK_ZONE_SIZE.Z)
	borderWest.Color = borderColor
	borderWest.CanCollide = false
	borderWest.Position = WorldConfig.AFK_ZONE_CENTER + Vector3.new(-afkHalfX + 0.4, 0.15, 0)

	local borderEast = createPart("AfkBorderE", southFolder)
	borderEast.Size = Vector3.new(0.8, 0.45, WorldConfig.AFK_ZONE_SIZE.Z)
	borderEast.Color = borderColor
	borderEast.CanCollide = false
	borderEast.Position = WorldConfig.AFK_ZONE_CENTER + Vector3.new(afkHalfX - 0.4, 0.15, 0)

	attachSurfaceBanner(
		afkPad,
		Enum.NormalId.Top,
		"ZONE AFK ACTIVE",
		"Restez dans ce périmètre\nBonus +50% Récompenses Actif",
		Color3.fromRGB(46, 165, 95)
	)

	local afkBeacon = createPart("AfkSignPost", southFolder)
	afkBeacon.Size = Vector3.new(12, 3.4, 1.0)
	afkBeacon.Color = Color3.fromRGB(22, 42, 30)
	afkBeacon.Position = WorldConfig.AFK_ZONE_CENTER + Vector3.new(0, 5.2, afkHalfZ - 1.2)
	local _, _, afkSubLabel = createBillboardSign(
		afkBeacon,
		"ZONE AFK ACTIVE (+50%)",
		"Joueurs présents : 0",
		borderColor,
		Vector3.new(0, 3.2, 0),
		Vector2.new(235, 48),
		190
	)
	afkSubLabelRef = afkSubLabel

	southFolder.Parent = hubFolder
end

local function resolvePromptAnchorPart(prompt: ProximityPrompt): BasePart?
	local parent = prompt.Parent
	if not parent then
		return nil
	end
	if parent:IsA("BasePart") then
		return parent
	end
	if parent:IsA("Attachment") and parent.Parent and parent.Parent:IsA("BasePart") then
		return parent.Parent
	end
	if parent:IsA("Model") then
		return parent.PrimaryPart or parent:FindFirstChildWhichIsA("BasePart", true)
	end
	return parent:FindFirstChildWhichIsA("BasePart", true)
end

local function hasAncestorNamed(inst: Instance, root: Instance, targetName: string): boolean
	local current = inst.Parent
	while current ~= nil and current ~= root do
		if current.Name == targetName then
			return true
		end
		current = current.Parent
	end
	return false
end

local function findBoardBodyLabel(part: Instance): TextLabel?
	local sgui = part:FindFirstChild("BoardSurfaceGui")
	local bg = if sgui then sgui:FindFirstChild("Bg") else nil
	local body = if bg then bg:FindFirstChild("BodyLabel") else nil
	if body and body:IsA("TextLabel") then
		return body
	end
	return nil
end

local function findBillboardSubtitleLabel(part: Instance): TextLabel?
	local bb = part:FindFirstChild("ZoneBillboard")
	local container = if bb then bb:FindFirstChild("Container") else nil
	local sub = if container then container:FindFirstChild("SubtitleLabel") else nil
	if sub and sub:IsA("TextLabel") then
		return sub
	end
	return nil
end

local function bindExistingGreyboxWorld(existingMap: Instance): ()
	local towersFolder = existingMap:FindFirstChild("Towers")
	for _, towerId in WorldConfig.TOWER_ORDER do
		local def = WorldConfig.GetTowerDefinition(towerId)
		local geom = WorldConfig.GetBridgeGeometry(towerId)
		local towerFolder = if towersFolder
			then towersFolder:FindFirstChild(towerId)
			else existingMap:FindFirstChild(towerId)
		if not towerFolder then
			continue
		end

		for _, floorFolder in towerFolder:GetChildren() do
			local floorIndex: number? = nil
			local matchedIndex = string.match(floorFolder.Name, "^Floor_(%d+)$")
			if matchedIndex then
				floorIndex = tonumber(matchedIndex)
			else
				local attrIndex: unknown = floorFolder:GetAttribute("FloorIndex")
				if
					typeof(attrIndex) == "number"
					and attrIndex == attrIndex
					and attrIndex ~= math.huge
					and attrIndex >= 1
					and attrIndex % 1 == 0
				then
					floorIndex = attrIndex
				end
			end

			if floorIndex == nil then
				continue
			end

			local arenaPlatformInst = floorFolder:FindFirstChild("ArenaPlatform")
			local attrCenter: unknown = floorFolder:GetAttribute("CenterPosition")
			local attrRadius: unknown = floorFolder:GetAttribute("Radius")

			local floorCenter: Vector3
			local radius: number
			local thickness: number = WorldConfig.ARENA_THICKNESS

			if arenaPlatformInst and arenaPlatformInst:IsA("BasePart") then
				floorCenter = arenaPlatformInst.Position
				if arenaPlatformInst:IsA("Part") and arenaPlatformInst.Shape == Enum.PartType.Cylinder then
					radius = math.max(arenaPlatformInst.Size.Y, arenaPlatformInst.Size.Z) * 0.5
					thickness = arenaPlatformInst.Size.X
				else
					radius = math.min(arenaPlatformInst.Size.X, arenaPlatformInst.Size.Z) * 0.5
					thickness = arenaPlatformInst.Size.Y
				end
			elseif arenaPlatformInst and arenaPlatformInst:IsA("Model") then
				local bboxCf, bboxSize = arenaPlatformInst:GetBoundingBox()
				floorCenter = bboxCf.Position
				radius = math.min(bboxSize.X, bboxSize.Z) * 0.5
				thickness = bboxSize.Y
			else
				floorCenter = if typeof(attrCenter) == "Vector3"
					then attrCenter
					else WorldConfig.GetFloorCenter(towerId, floorIndex)
				radius = if typeof(attrRadius) == "number" and attrRadius == attrRadius and attrRadius > 0
					then attrRadius
					else def.ArenaRadius
			end

			staticFloors[makeFloorKey(towerId, floorIndex)] = {
				TowerId = towerId,
				FloorIndex = floorIndex,
				Center = floorCenter,
				Radius = radius,
				SurfaceY = floorCenter.Y + (thickness * 0.5),
				SpawnOffsetDir = -geom.DirectionFlat,
			}
		end
	end

	for _, inst in existingMap:GetDescendants() do
		if inst:IsA("BasePart") and (inst:GetAttribute("IsDpsDummy") == true or inst.Name == "DpsDummy") then
			dpsDummyPartRef = inst
		elseif inst.Name == "RedTowerCountdownBoard" then
			countdownBodyLabelRef = findBoardBodyLabel(inst)
		elseif inst.Name == "Leaderboard_Progression" then
			lbFloorsBodyRef = findBoardBodyLabel(inst)
		elseif inst.Name == "Leaderboard_Shards" then
			lbShardsBodyRef = findBoardBodyLabel(inst)
		elseif inst.Name == "AfkSignPost" then
			afkSubLabelRef = findBillboardSubtitleLabel(inst)
		elseif inst:IsA("ProximityPrompt") then
			local anchorPart = resolvePromptAnchorPart(inst)
			if anchorPart then
				if inst.Name == "TeleportStelePrompt" then
					local rawTowerId: unknown = anchorPart:GetAttribute("TowerId")
					local rawFloorIdx: unknown = anchorPart:GetAttribute("FloorIndex")
					if typeof(rawTowerId) ~= "string" or typeof(rawFloorIdx) ~= "number" then
						local container = anchorPart.Parent
						if container then
							local parsedTower, parsedFloor = string.match(container.Name, "^Stele_(Tour%d+)_F(%d+)$")
							local floorNum = if parsedFloor then tonumber(parsedFloor) else nil
							if parsedTower and WorldConfig.IsValidTowerId(parsedTower) and floorNum ~= nil then
								anchorPart:SetAttribute("TowerId", parsedTower)
								anchorPart:SetAttribute("FloorIndex", floorNum)
							end
						end
					end
					if not CollectionService:HasTag(anchorPart, WorldConfig.STELE_TAG) then
						CollectionService:AddTag(anchorPart, WorldConfig.STELE_TAG)
					end
				elseif inst.Name == "LockedTowerPrompt" or hasAncestorNamed(inst, existingMap, "LockedTowerBarrier") then
					registerSecuredPrompt(anchorPart, inst, "HubLockedSeal", handleLockedTowerPrompt)
				elseif
					hasAncestorNamed(inst, existingMap, "Socle_GrimoireExtraction")
					or inst.ObjectText == "Grimoire d'Extraction"
				then
					registerSecuredPrompt(anchorPart, inst, "HubGrimoireSummon", handleGrimoirePrompt)
				elseif
					hasAncestorNamed(inst, existingMap, "Socle_PacksBoutique")
					or inst.ObjectText == "Borne Packs"
				then
					registerSecuredPrompt(anchorPart, inst, "HubPacksInfo", handlePacksPrompt)
				elseif
					hasAncestorNamed(inst, existingMap, "Socle_AutelEveil")
					or inst.ObjectText == "Autel d'Éveil"
				then
					registerSecuredPrompt(anchorPart, inst, "HubAwakenSwitch", handleAwakenPrompt)
				elseif
					hasAncestorNamed(inst, existingMap, "Socle_AutelRecyclage")
					or inst.ObjectText == "Creuset de Recyclage"
				then
					registerSecuredPrompt(anchorPart, inst, "HubRecycleInfo", handleRecyclePrompt)
				elseif
					hasAncestorNamed(inst, existingMap, "Socle_GestionEscouade")
					or inst.ObjectText == "Gestion d'Escouade"
				then
					registerSecuredPrompt(anchorPart, inst, "HubSquadInspect", handleSquadInspectPrompt)
				end
			end
		end
	end
end

local function buildGreyboxWorld(): ()
	mapTrove:Clean()
	table.clear(staticFloors)
	table.clear(pendingPromptBindings)
	dpsDummyPartRef = nil
	countdownBodyLabelRef = nil
	lbFloorsBodyRef = nil
	lbShardsBodyRef = nil
	afkSubLabelRef = nil

	local existingMap = Workspace:FindFirstChild("GreyboxMap")
	if existingMap then
		bindExistingGreyboxWorld(existingMap)
		return
	end

	local defaultBaseplate = Workspace:FindFirstChild("Baseplate")
	if defaultBaseplate then
		defaultBaseplate:Destroy()
	end

	local defaultSpawn = Workspace:FindFirstChild("SpawnLocation")
	if defaultSpawn and defaultSpawn:IsA("SpawnLocation") then
		defaultSpawn:Destroy()
	end

	local mapFolder = Instance.new("Folder")
	mapFolder.Name = "GreyboxMap"
	mapTrove:Add(mapFolder)

	local hubFolder = Instance.new("Folder")
	hubFolder.Name = "Hub"
	hubFolder.Parent = mapFolder

	local bridgesFolder = Instance.new("Folder")
	bridgesFolder.Name = "Bridges"
	bridgesFolder.Parent = mapFolder

	local towersFolder = Instance.new("Folder")
	towersFolder.Name = "Towers"
	towersFolder.Parent = mapFolder

	local stelesFolder = Instance.new("Folder")
	stelesFolder.Name = "TeleportSteles"
	stelesFolder.Parent = mapFolder

	local hubPlatform = createPart("HubPlatform", hubFolder)
	hubPlatform.Size = WorldConfig.HUB_SIZE
	hubPlatform.Position = WorldConfig.HUB_CENTER
	hubPlatform.BrickColor = BrickColor.new("Medium stone grey")

	buildHubZones(hubFolder)

	for _, towerId in WorldConfig.TOWER_ORDER do
		local def = WorldConfig.GetTowerDefinition(towerId)
		buildBridgeAndGate(bridgesFolder, stelesFolder, def)
	end

	buildTowers(towersFolder, stelesFolder)

	mapFolder.Parent = Workspace
end

local function init(): ()
	buildGreyboxWorld()
end

local function start(): ()
	for _, binding in pendingPromptBindings do
		local captured = binding
		mapTrove:Add(captured.Prompt.Triggered:Connect(function(player: Player)
			if not RateLimiter.Allow(player, captured.ActionKey, 4, 2.5) then
				return
			end
			if not captured.AnchorPart.Parent then
				return
			end
			local _, _, rootPart = SessionService.GetAlivePlayerRoot(player)
			if not rootPart then
				return
			end
			if (rootPart.Position - captured.AnchorPart.Position).Magnitude > captured.MaxDistance then
				RateLimiter.RecordViolation(player)
				return
			end
			captured.Handler(player)
		end))
	end

	local countdownStartClock = os.clock()
	local boardThread = task.spawn(function()
		while true do
			local elapsed = (os.clock() - countdownStartClock) % RED_TOWER_COUNTDOWN_DURATION
			local remaining = RED_TOWER_COUNTDOWN_DURATION - elapsed

			if countdownBodyLabelRef and countdownBodyLabelRef.Parent then
				countdownBodyLabelRef.Text = string.format(
					"%s\nOuverture Tour Écarlate (MàJ 1)",
					formatCountdownClock(remaining)
				)
			end

			local sessions = SessionService.GetAllSessionsList()

			if lbFloorsBodyRef and lbFloorsBodyRef.Parent then
				table.sort(sessions, function(a: PlayerCombatSession, b: PlayerCombatSession): boolean
					if a.TotalFloorsCleared ~= b.TotalFloorsCleared then
						return a.TotalFloorsCleared > b.TotalFloorsCleared
					end
					return a.UserId < b.UserId
				end)
				local floorLines: { string } = {}
				for i = 1, 3 do
					local entry = sessions[i]
					if entry then
						table.insert(
							floorLines,
							string.format("%d. %s — %d étages", i, entry.PlayerName, entry.TotalFloorsCleared)
						)
					else
						table.insert(floorLines, string.format("%d. ---", i))
					end
				end
				lbFloorsBodyRef.Text = table.concat(floorLines, "\n")
			end

			if lbShardsBodyRef and lbShardsBodyRef.Parent then
				table.sort(sessions, function(a: PlayerCombatSession, b: PlayerCombatSession): boolean
					if a.Shards ~= b.Shards then
						return a.Shards > b.Shards
					end
					return a.UserId < b.UserId
				end)
				local shardLines: { string } = {}
				for i = 1, 3 do
					local entry = sessions[i]
					if entry then
						table.insert(shardLines, string.format("%d. %s — %d Éclats", i, entry.PlayerName, entry.Shards))
					else
						table.insert(shardLines, string.format("%d. ---", i))
					end
				end
				lbShardsBodyRef.Text = table.concat(shardLines, "\n")
			end

			if afkSubLabelRef and afkSubLabelRef.Parent then
				local afkCount = 0
				for _, p in Players:GetPlayers() do
					if p:GetAttribute("InAfkZone") == true then
						afkCount += 1
					end
				end
				afkSubLabelRef.Text = string.format("Bonus +50%% prêt — Joueurs présents : %d", afkCount)
			end

			task.wait(1)
		end
	end)
	mapTrove:Add(boardThread)
end

local function getStaticFloors(): { [string]: StaticFloorGeometry }
	return staticFloors
end

local function getDpsDummyPart(): BasePart?
	return dpsDummyPartRef
end

local MapService = table.freeze({
	Init = init,
	Start = start,
	GetStaticFloors = getStaticFloors,
	GetDpsDummyPart = getDpsDummyPart,
})

return MapService
