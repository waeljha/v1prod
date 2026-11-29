--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local Guard = require(ReplicatedStorage.Shared.Guard)
local InventoryTypes = require(ReplicatedStorage.Shared.InventoryTypes)
local ItemsConfig = require(ReplicatedStorage.Shared.ItemsConfig)
local RateLimiter = require(ReplicatedStorage.Shared.RateLimiter)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local TroveUtil = require(ReplicatedStorage.Shared.TroveUtil)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)
local SessionService = require(ServerScriptService.Server.Services.SessionService)

type Trove = TroveUtil.Trove
type UpgradeId = InventoryTypes.UpgradeId
type StatBonuses = InventoryTypes.StatBonuses
type UpgradeSyncPayload = InventoryTypes.UpgradeSyncPayload

export type UpgradeChangedListener = (player: Player) -> ()

type PlayerUpgradeState = {
	Levels: { [UpgradeId]: number },
}

local STAND_NAME = "UpgradeMerchantStand"
local PROMPT_NAME = "UpgradeMerchantPrompt"
local PROMPT_MAX_DISTANCE = 12
local SERVER_PURCHASE_MAX_DISTANCE = PROMPT_MAX_DISTANCE + 6.0

local STAND_POSITION = Vector3.new(22, WorldConfig.HUB_SURFACE_Y, 4)
local STAND_LOOK_TARGET = Vector3.new(0, WorldConfig.HUB_SURFACE_Y, 12)

local serverTrove: Trove = TroveUtil.new()
local standTrove: Trove = serverTrove:Extend()

local PlayerUpgrades: { [number]: PlayerUpgradeState } = {}
local PurchaseBusyByUserId: { [number]: boolean } = {}
local upgradeChangedListeners: { UpgradeChangedListener } = {}

local merchantAnchorPart: BasePart? = nil
local merchantPromptRef: ProximityPrompt? = nil

local function ensurePlayerState(player: Player): PlayerUpgradeState
	local existing = PlayerUpgrades[player.UserId]
	if existing then
		return existing
	end

	local created: PlayerUpgradeState = {
		Levels = {
			Luck = 0,
			Damage = 0,
			MaxHP = 0,
			ShardGain = 0,
		},
	}
	PlayerUpgrades[player.UserId] = created
	return created
end

local function buildUpgradeSyncPayload(player: Player): UpgradeSyncPayload
	local state = ensurePlayerState(player)
	local levelsMap: { [string]: number } = {}
	local nextCostsMap: { [string]: number } = {}
	local maxLevelsMap: { [string]: number } = {}

	for _, upgradeId in ItemsConfig.UpgradeOrder do
		local def = ItemsConfig.Upgrades[upgradeId]
		if def then
			local currentLvl = state.Levels[upgradeId] or 0
			levelsMap[upgradeId] = currentLvl
			maxLevelsMap[upgradeId] = def.MaxLevel
			nextCostsMap[upgradeId] = if currentLvl >= def.MaxLevel
				then 0
				else ItemsConfig.ComputeUpgradeCost(def, currentLvl)
		end
	end

	return {
		Levels = levelsMap,
		NextCosts = nextCostsMap,
		MaxLevels = maxLevelsMap,
		Shards = SessionService.GetShards(player),
	}
end

local function syncPlayer(player: Player): ()
	if player.Parent ~= Players then
		return
	end
	Remotes.Get().UpgradeSync:FireClient(player, buildUpgradeSyncPayload(player))
end

local function notifyUpgradeChanged(player: Player): ()
	for _, listener in upgradeChangedListeners do
		listener(player)
	end
	syncPlayer(player)
end

local function createStandPart(name: string, parent: Instance): Part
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

local function ensureMerchantStand(): (BasePart, ProximityPrompt)
	if merchantAnchorPart and merchantAnchorPart.Parent and merchantPromptRef and merchantPromptRef.Parent then
		return merchantAnchorPart, merchantPromptRef
	end

	local greyboxMap = Workspace:FindFirstChild("GreyboxMap")
	local hubFolder = if greyboxMap then greyboxMap:FindFirstChild("Hub") else nil
	local targetParent: Instance = hubFolder or Workspace

	local existingStand = targetParent:FindFirstChild(STAND_NAME)
	if existingStand then
		local existingCounter = existingStand:FindFirstChild("MerchantCounter")
		if existingCounter and existingCounter:IsA("BasePart") then
			local existingPrompt = existingCounter:FindFirstChild(PROMPT_NAME)
			if existingPrompt and existingPrompt:IsA("ProximityPrompt") then
				merchantAnchorPart = existingCounter
				merchantPromptRef = existingPrompt
				return existingCounter, existingPrompt
			end
		end
		existingStand:Destroy()
	end

	standTrove:Clean()

	local standFolder = Instance.new("Folder")
	standFolder.Name = STAND_NAME

	local baseCFrame = CFrame.lookAt(STAND_POSITION, STAND_LOOK_TARGET)
	local accentColor = Color3.fromRGB(245, 185, 55)
	local darkWoodColor = Color3.fromRGB(42, 36, 54)

	local platform = createStandPart("StandPlatform", standFolder)
	platform.Size = Vector3.new(10.5, 0.4, 8.0)
	platform.Color = Color3.fromRGB(54, 48, 72)
	platform.CFrame = baseCFrame * CFrame.new(0, 0.2, 0)

	local counter = createStandPart("MerchantCounter", standFolder)
	counter.Size = Vector3.new(7.6, 3.2, 2.4)
	counter.Color = darkWoodColor
	counter.CFrame = baseCFrame * CFrame.new(0, 2.0, -1.2)
	counter:SetAttribute("IsUpgradeMerchantAnchor", true)

	local counterTrim = createStandPart("CounterGoldTrim", standFolder)
	counterTrim.Size = Vector3.new(7.8, 0.35, 2.6)
	counterTrim.Color = accentColor
	counterTrim.CFrame = baseCFrame * CFrame.new(0, 3.65, -1.2)

	-- Silhouette Marchand Greybox (Zéro Humanoid : Parts ancrées uniquement)
	local npcTorso = createStandPart("MerchantBody", standFolder)
	npcTorso.Size = Vector3.new(2.2, 3.2, 1.3)
	npcTorso.Color = Color3.fromRGB(98, 62, 185)
	npcTorso.CFrame = baseCFrame * CFrame.new(0, 3.8, 1.4)

	local npcHead = createStandPart("MerchantHead", standFolder)
	npcHead.Size = Vector3.new(1.5, 1.5, 1.5)
	npcHead.Color = Color3.fromRGB(235, 215, 185)
	npcHead.CFrame = baseCFrame * CFrame.new(0, 6.25, 1.4)

	for _, sideSign in { -1, 1 } do
		local post = createStandPart(if sideSign < 0 then "CanopyPostL" else "CanopyPostR", standFolder)
		post.Size = Vector3.new(0.65, 7.6, 0.65)
		post.Color = Color3.fromRGB(65, 58, 82)
		post.CFrame = baseCFrame * CFrame.new(sideSign * 4.2, 4.2, 0)
	end

	local canopy = createStandPart("StandCanopy", standFolder)
	canopy.Size = Vector3.new(10.0, 1.1, 6.6)
	canopy.Color = Color3.fromRGB(122, 68, 215)
	canopy.CFrame = baseCFrame * CFrame.new(0, 8.3, 0)

	-- SurfaceGui sur la façade du comptoir
	local sgui = Instance.new("SurfaceGui")
	sgui.Name = "MerchantSurfaceGui"
	sgui.Face = Enum.NormalId.Front
	sgui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sgui.PixelsPerStud = 36
	sgui.LightInfluence = 0

	local sguiFrame = Instance.new("Frame")
	sguiFrame.Size = UDim2.fromScale(1, 1)
	sguiFrame.BackgroundColor3 = Color3.fromRGB(18, 20, 30)
	sguiFrame.BorderSizePixel = 0
	sguiFrame.Parent = sgui

	local sguiLabel = Instance.new("TextLabel")
	sguiLabel.Size = UDim2.new(0.92, 0, 0.84, 0)
	sguiLabel.Position = UDim2.fromScale(0.04, 0.08)
	sguiLabel.BackgroundTransparency = 1
	sguiLabel.Font = Enum.Font.GothamBold
	sguiLabel.TextColor3 = accentColor
	sguiLabel.TextScaled = true
	sguiLabel.Text = "MARCHAND D'ÉCLATS\nATQ • PV • ÉCLATS • CHANCE"
	sguiLabel.Parent = sguiFrame
	sgui.Parent = counter

	-- BillboardGui flottant au-dessus du Stand Marchand
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "MerchantBillboard"
	billboard.Size = UDim2.fromOffset(235, 50)
	billboard.StudsOffset = Vector3.new(0, 8.6, 1.2)
	billboard.AlwaysOnTop = false
	billboard.MaxDistance = 135

	local bbFrame = Instance.new("Frame")
	bbFrame.Name = "Container"
	bbFrame.Size = UDim2.fromScale(1, 1)
	bbFrame.BackgroundColor3 = Color3.fromRGB(16, 18, 26)
	bbFrame.BackgroundTransparency = 0.12
	bbFrame.BorderSizePixel = 0
	bbFrame.Parent = billboard

	local bbCorner = Instance.new("UICorner")
	bbCorner.CornerRadius = UDim.new(0, 8)
	bbCorner.Parent = bbFrame

	local bbStroke = Instance.new("UIStroke")
	bbStroke.Color = accentColor
	bbStroke.Thickness = 2
	bbStroke.Transparency = 0.12
	bbStroke.Parent = bbFrame

	local bbTitle = Instance.new("TextLabel")
	bbTitle.Name = "TitleLabel"
	bbTitle.Size = UDim2.new(1, -12, 0.55, 0)
	bbTitle.Position = UDim2.fromOffset(6, 3)
	bbTitle.BackgroundTransparency = 1
	bbTitle.Font = Enum.Font.GothamBold
	bbTitle.TextColor3 = Color3.fromRGB(255, 255, 255)
	bbTitle.TextScaled = true
	bbTitle.Text = "Stand Marchand — Améliorations"
	bbTitle.Parent = bbFrame

	local bbSub = Instance.new("TextLabel")
	bbSub.Name = "SubtitleLabel"
	bbSub.Size = UDim2.new(1, -12, 0.38, 0)
	bbSub.Position = UDim2.new(0, 6, 0.57, 0)
	bbSub.BackgroundTransparency = 1
	bbSub.Font = Enum.Font.GothamMedium
	bbSub.TextColor3 = accentColor
	bbSub.TextScaled = true
	bbSub.Text = "Dépensez vos Éclats (Stats Permanentes V0)"
	bbSub.Parent = bbFrame

	billboard.Parent = counter

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = PROMPT_NAME
	prompt.ActionText = "Ouvrir la Boutique"
	prompt.ObjectText = "Marchand d'Améliorations"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = PROMPT_MAX_DISTANCE
	prompt.RequiresLineOfSight = false
	prompt:SetAttribute("IsUpgradeMerchantPrompt", true)
	prompt.Parent = counter

	standFolder.Parent = targetParent
	standTrove:Add(standFolder)

	merchantAnchorPart = counter
	merchantPromptRef = prompt
	return counter, prompt
end

local function isPlayerNearMerchant(player: Player): boolean
	local anchor = merchantAnchorPart
	if not anchor or not anchor.Parent then
		return false
	end

	local _, _, rootPart = SessionService.GetAlivePlayerRoot(player)
	if not rootPart then
		return false
	end

	return (rootPart.Position - anchor.Position).Magnitude <= SERVER_PURCHASE_MAX_DISTANCE
end

local function handleMerchantPromptTriggered(player: Player): ()
	if not RateLimiter.Allow(player, "UpgradeMerchantPrompt", 5, 3.0) then
		return
	end
	if not isPlayerNearMerchant(player) then
		RateLimiter.RecordViolation(player)
		return
	end
	syncPlayer(player)
end

local function handlePurchaseUpgrade(player: Player, ...: unknown): ()
	-- 1. Rate Limit en première instruction
	if not RateLimiter.Allow(player, "PurchaseUpgrade", 8, 5.0) then
		return
	end

	-- 2. Forme & type exacts
	if select("#", ...) ~= 1 then
		RateLimiter.RecordViolation(player)
		return
	end

	local rawUpgradeId = select(1, ...)
	local upgradeId = Guard.AsUpgradeId(rawUpgradeId)
	if upgradeId == nil then
		RateLimiter.RecordViolation(player)
		return
	end

	-- 3. Contexte & Distance physique au Stand Marchand
	if player.Parent ~= Players then
		return
	end

	if not isPlayerNearMerchant(player) then
		SessionService.SendHubNotification(
			player,
			"Rapprochez-vous du Stand Marchand dans le Hub pour acheter une amélioration.",
			Color3.fromRGB(255, 145, 95)
		)
		return
	end

	-- 4. Verrouillage synchrone sans yield & transaction Éclats
	local userId = player.UserId
	if PurchaseBusyByUserId[userId] then
		return
	end
	PurchaseBusyByUserId[userId] = true

	local state = ensurePlayerState(player)
	local def = ItemsConfig.Upgrades[upgradeId]
	if not def then
		PurchaseBusyByUserId[userId] = nil
		return
	end

	local currentLvl = state.Levels[upgradeId] or 0
	if currentLvl >= def.MaxLevel then
		PurchaseBusyByUserId[userId] = nil
		syncPlayer(player)
		return
	end

	local cost = ItemsConfig.ComputeUpgradeCost(def, currentLvl)
	local spent, _remaining = SessionService.TrySpendShards(player, cost)
	if not spent then
		PurchaseBusyByUserId[userId] = nil
		SessionService.SendHubNotification(
			player,
			string.format("Éclats insuffisants (%d Éclats requis).", cost),
			Color3.fromRGB(255, 110, 110)
		)
		syncPlayer(player)
		return
	end

	state.Levels[upgradeId] = currentLvl + 1
	PurchaseBusyByUserId[userId] = nil

	notifyUpgradeChanged(player)
	SessionService.SendHubNotification(
		player,
		string.format("%s amélioré au Niv. %d !", def.Name, currentLvl + 1),
		def.AccentColor
	)
end

local function getPlayerStats(player: Player): StatBonuses
	local state = PlayerUpgrades[player.UserId]
	if not state then
		return {
			Damage = 0,
			AttackSpeed = 0,
			MaxHP = 0,
			ShardGain = 0,
			Luck = 0,
		}
	end

	local dmgDef = ItemsConfig.Upgrades.Damage
	local hpDef = ItemsConfig.Upgrades.MaxHP
	local shardDef = ItemsConfig.Upgrades.ShardGain
	local luckDef = ItemsConfig.Upgrades.Luck

	return {
		Damage = (state.Levels.Damage or 0) * dmgDef.BonusPerLevel,
		AttackSpeed = 0,
		MaxHP = (state.Levels.MaxHP or 0) * hpDef.BonusPerLevel,
		ShardGain = (state.Levels.ShardGain or 0) * shardDef.BonusPerLevel,
		Luck = (state.Levels.Luck or 0) * luckDef.BonusPerLevel,
	}
end

local function onPlayerAdded(player: Player): ()
	if player.Parent ~= Players then
		return
	end
	ensurePlayerState(player)
	syncPlayer(player)
end

local function cleanupPlayer(player: Player): ()
	local userId = player.UserId
	PurchaseBusyByUserId[userId] = nil
	PlayerUpgrades[userId] = nil
end

local function registerUpgradeChangedListener(listener: UpgradeChangedListener): () -> ()
	table.insert(upgradeChangedListeners, listener)
	return function()
		local idx = table.find(upgradeChangedListeners, listener)
		if idx then
			table.remove(upgradeChangedListeners, idx)
		end
	end
end

local function init(): ()
	ensureMerchantStand()
end

local function start(): ()
	local _, prompt = ensureMerchantStand()
	serverTrove:Add(prompt.Triggered:Connect(handleMerchantPromptTriggered))
	serverTrove:Add(Remotes.Get().PurchaseUpgrade.OnServerEvent:Connect(handlePurchaseUpgrade))
end

local UpgradeService = table.freeze({
	Init = init,
	Start = start,
	InitPlayer = onPlayerAdded,
	OnPlayerAdded = onPlayerAdded,
	CleanupPlayer = cleanupPlayer,
	GetPlayerStats = getPlayerStats,
	SyncPlayer = syncPlayer,
	RegisterUpgradeChangedListener = registerUpgradeChangedListener,
})

return UpgradeService
