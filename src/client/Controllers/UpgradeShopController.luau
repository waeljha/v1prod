--!strict

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Guard = require(ReplicatedStorage.Shared.Guard)
local InventoryTypes = require(ReplicatedStorage.Shared.InventoryTypes)
local ItemsConfig = require(ReplicatedStorage.Shared.ItemsConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local TroveUtil = require(ReplicatedStorage.Shared.TroveUtil)
local UnitsConfig = require(ReplicatedStorage.Shared.UnitsConfig)

type Trove = TroveUtil.Trove
type UpgradeId = InventoryTypes.UpgradeId
type UpgradeDefinition = InventoryTypes.UpgradeDefinition
type UpgradeSyncPayload = InventoryTypes.UpgradeSyncPayload

type UpgradeRowWidgets = {
	UpgradeId: UpgradeId,
	Definition: UpgradeDefinition,
	LevelLabel: TextLabel,
	BonusLabel: TextLabel,
	BuyButton: TextButton,
}

type ShopGuiRefs = {
	ScreenGui: ScreenGui,
	Backdrop: Frame,
	ShardsLabel: TextLabel,
	CloseButton: TextButton,
	Rows: { UpgradeRowWidgets },
}

local PROMPT_NAME = "UpgradeMerchantPrompt"
local AUTO_CLOSE_DISTANCE = 19.0
local CLICK_DEBOUNCE = 0.12

local COLOR_BG = Color3.fromRGB(16, 18, 28)
local COLOR_CARD_BG = Color3.fromRGB(24, 28, 42)
local COLOR_STROKE = Color3.fromRGB(245, 185, 55)
local COLOR_BTN_DISABLED = Color3.fromRGB(52, 56, 70)
local COLOR_BTN_MAX = Color3.fromRGB(42, 128, 86)

local localPlayer = Players.LocalPlayer

local controllerTrove: Trove = TroveUtil.new()
local openMonitorTrove: Trove = controllerTrove:Extend()

local shopRefs: ShopGuiRefs? = nil
local activeAnchorPart: BasePart? = nil
local lastPurchaseClickClock = 0

local currentShards = UnitsConfig.Combat.StartingShards
local upgradeLevels: { [string]: number } = {
	Damage = 0,
	MaxHP = 0,
	ShardGain = 0,
	Luck = 0,
}
local upgradeNextCosts: { [string]: number } = {}
local upgradeMaxLevels: { [string]: number } = {}

for _, upgId in ItemsConfig.UpgradeOrder do
	local def = ItemsConfig.Upgrades[upgId]
	if def then
		upgradeLevels[upgId] = 0
		upgradeMaxLevels[upgId] = def.MaxLevel
		upgradeNextCosts[upgId] = ItemsConfig.ComputeUpgradeCost(def, 0)
	end
end

local function addTextConstraint(inst: GuiObject, minSize: number, maxSize: number): ()
	local c = Instance.new("UITextSizeConstraint")
	c.MinTextSize = minSize
	c.MaxTextSize = maxSize
	c.Parent = inst
end

local function addHorizontalPadding(inst: Instance, px: number): ()
	local p = Instance.new("UIPadding")
	p.PaddingLeft = UDim.new(0, px)
	p.PaddingRight = UDim.new(0, px)
	p.Parent = inst
end

local function formatCurrentBonus(def: UpgradeDefinition, level: number): string
	local total = level * def.BonusPerLevel
	if def.Id == "Damage" then
		return string.format("Bonus actuel : +%d ATQ", math.round(total))
	elseif def.Id == "MaxHP" then
		return string.format("Bonus actuel : +%d PV Max", math.round(total))
	elseif def.Id == "ShardGain" then
		return string.format("Bonus actuel : +%d%% Éclats", math.round(total * 100))
	else
		return string.format("Bonus actuel : +%d%% Chance", math.round(total * 100))
	end
end

local function refreshShopGui(): ()
	local refs = shopRefs
	if not refs then
		return
	end

	refs.ShardsLabel.Text = string.format("Éclats disponibles : %d", currentShards)

	for _, row in refs.Rows do
		local id = row.UpgradeId
		local def = row.Definition
		local level = upgradeLevels[id] or 0
		local maxLvl = upgradeMaxLevels[id] or def.MaxLevel
		local nextCost = upgradeNextCosts[id]
		if nextCost == nil or (level < maxLvl and nextCost <= 0) then
			nextCost = ItemsConfig.ComputeUpgradeCost(def, level)
		end

		row.LevelLabel.Text = string.format("Niv. %d / %d", level, maxLvl)
		row.BonusLabel.Text = formatCurrentBonus(def, level)

		if level >= maxLvl then
			row.BuyButton.Active = false
			row.BuyButton.AutoButtonColor = false
			row.BuyButton.BackgroundColor3 = COLOR_BTN_MAX
			row.BuyButton.TextColor3 = Color3.fromRGB(225, 255, 235)
			row.BuyButton.Text = "NIVEAU MAX"
		else
			local affordable = currentShards >= nextCost
			row.BuyButton.Active = affordable
			row.BuyButton.AutoButtonColor = affordable
			row.BuyButton.BackgroundColor3 = if affordable then def.AccentColor else COLOR_BTN_DISABLED
			row.BuyButton.TextColor3 = if affordable
				then Color3.fromRGB(16, 18, 26)
				else Color3.fromRGB(165, 170, 185)
			row.BuyButton.Text = string.format("Améliorer (%d Éclats)", nextCost)
		end
	end
end

local function closeShop(): ()
	local refs = shopRefs
	if refs then
		refs.Backdrop.Visible = false
	end
	activeAnchorPart = nil
	openMonitorTrove:Clean()
end

local function openShop(anchorPart: BasePart?): ()
	local refs = shopRefs
	if not refs then
		return
	end

	activeAnchorPart = anchorPart
	refreshShopGui()
	refs.Backdrop.Visible = true

	openMonitorTrove:Clean()
	if anchorPart then
		openMonitorTrove:Add(RunService.Heartbeat:Connect(function()
			if not refs.Backdrop.Visible then
				openMonitorTrove:Clean()
				return
			end
			if not anchorPart.Parent then
				closeShop()
				return
			end
			local character = localPlayer.Character
			local rootPart = if character then character:FindFirstChild("HumanoidRootPart") else nil
			if not rootPart or not rootPart:IsA("BasePart") then
				closeShop()
				return
			end
			if (rootPart.Position - anchorPart.Position).Magnitude > AUTO_CLOSE_DISTANCE then
				closeShop()
			end
		end))
	end
end

local function onPurchaseClicked(upgradeId: UpgradeId): ()
	local now = os.clock()
	if (now - lastPurchaseClickClock) < CLICK_DEBOUNCE then
		return
	end
	lastPurchaseClickClock = now
	Remotes.Get().PurchaseUpgrade:FireServer(upgradeId)
end

local function createShopGui(playerGui: PlayerGui): ShopGuiRefs
	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "UpgradeMerchantGui"
	screenGui.ResetOnSpawn = false
	screenGui.IgnoreGuiInset = false
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.DisplayOrder = 12

	local backdrop = Instance.new("Frame")
	backdrop.Name = "MerchantModal"
	backdrop.AnchorPoint = Vector2.new(0.5, 0.5)
	backdrop.Position = UDim2.fromScale(0.5, 0.52)
	backdrop.Size = UDim2.new(0.92, 0, 0, 356)
	backdrop.BackgroundColor3 = COLOR_BG
	backdrop.BackgroundTransparency = 0.04
	backdrop.BorderSizePixel = 0
	backdrop.Visible = false
	backdrop.ZIndex = 20
	backdrop.Parent = screenGui

	local sizeConstraint = Instance.new("UISizeConstraint")
	sizeConstraint.MinSize = Vector2.new(310, 330)
	sizeConstraint.MaxSize = Vector2.new(500, 375)
	sizeConstraint.Parent = backdrop

	local modalCorner = Instance.new("UICorner")
	modalCorner.CornerRadius = UDim.new(0, 12)
	modalCorner.Parent = backdrop

	local modalStroke = Instance.new("UIStroke")
	modalStroke.Color = COLOR_STROKE
	modalStroke.Thickness = 2
	modalStroke.Parent = backdrop

	local titleLabel = Instance.new("TextLabel")
	titleLabel.Name = "TitleLabel"
	titleLabel.Position = UDim2.fromOffset(16, 10)
	titleLabel.Size = UDim2.new(1, -62, 0, 26)
	titleLabel.BackgroundTransparency = 1
	titleLabel.Font = Enum.Font.GothamBold
	titleLabel.TextColor3 = Color3.fromRGB(255, 225, 125)
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	titleLabel.TextScaled = true
	titleLabel.Text = "Marchand d'Améliorations (V0)"
	titleLabel.ZIndex = 21
	titleLabel.Parent = backdrop
	addTextConstraint(titleLabel, 12, 17)

	local shardsBanner = Instance.new("Frame")
	shardsBanner.Name = "ShardsBanner"
	shardsBanner.Position = UDim2.fromOffset(16, 40)
	shardsBanner.Size = UDim2.new(1, -32, 0, 28)
	shardsBanner.BackgroundColor3 = Color3.fromRGB(28, 24, 46)
	shardsBanner.BorderSizePixel = 0
	shardsBanner.ZIndex = 21
	shardsBanner.Parent = backdrop

	local shardsCorner = Instance.new("UICorner")
	shardsCorner.CornerRadius = UDim.new(0, 7)
	shardsCorner.Parent = shardsBanner

	local shardsLabel = Instance.new("TextLabel")
	shardsLabel.Name = "ShardsLabel"
	shardsLabel.Size = UDim2.fromScale(1, 1)
	shardsLabel.BackgroundTransparency = 1
	shardsLabel.Font = Enum.Font.GothamBold
	shardsLabel.TextColor3 = Color3.fromRGB(215, 185, 255)
	shardsLabel.TextScaled = true
	shardsLabel.TextXAlignment = Enum.TextXAlignment.Left
	shardsLabel.Text = string.format("Éclats disponibles : %d", currentShards)
	shardsLabel.ZIndex = 22
	shardsLabel.Parent = shardsBanner
	addHorizontalPadding(shardsLabel, 10)
	addTextConstraint(shardsLabel, 11, 14)

	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "CloseButton"
	closeBtn.AnchorPoint = Vector2.new(1, 0)
	closeBtn.Position = UDim2.new(1, -12, 0, 10)
	closeBtn.Size = UDim2.fromOffset(32, 26)
	closeBtn.BackgroundColor3 = Color3.fromRGB(175, 52, 62)
	closeBtn.BorderSizePixel = 0
	closeBtn.Font = Enum.Font.GothamBold
	closeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	closeBtn.TextSize = 14
	closeBtn.Text = "X"
	closeBtn.ZIndex = 21
	closeBtn.Parent = backdrop

	local closeCorner = Instance.new("UICorner")
	closeCorner.CornerRadius = UDim.new(0, 7)
	closeCorner.Parent = closeBtn

	local listContainer = Instance.new("Frame")
	listContainer.Name = "UpgradesContainer"
	listContainer.Position = UDim2.fromOffset(16, 76)
	listContainer.Size = UDim2.new(1, -32, 1, -90)
	listContainer.BackgroundTransparency = 1
	listContainer.ZIndex = 21
	listContainer.Parent = backdrop

	local listLayout = Instance.new("UIListLayout")
	listLayout.FillDirection = Enum.FillDirection.Vertical
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Padding = UDim.new(0, 8)
	listLayout.Parent = listContainer

	local rows: { UpgradeRowWidgets } = {}

	for orderIdx, upgId in ItemsConfig.UpgradeOrder do
		local def = ItemsConfig.Upgrades[upgId]
		if def then
			local rowFrame = Instance.new("Frame")
			rowFrame.Name = string.format("Row_%s", upgId)
			rowFrame.LayoutOrder = orderIdx
			rowFrame.Size = UDim2.new(1, 0, 0, 60)
			rowFrame.BackgroundColor3 = COLOR_CARD_BG
			rowFrame.BorderSizePixel = 0
			rowFrame.ZIndex = 21
			rowFrame.Parent = listContainer

			local rowCorner = Instance.new("UICorner")
			rowCorner.CornerRadius = UDim.new(0, 8)
			rowCorner.Parent = rowFrame

			local rowStroke = Instance.new("UIStroke")
			rowStroke.Color = def.AccentColor
			rowStroke.Thickness = 1.2
			rowStroke.Transparency = 0.45
			rowStroke.Parent = rowFrame

			local nameLabel = Instance.new("TextLabel")
			nameLabel.Name = "NameLabel"
			nameLabel.Position = UDim2.fromOffset(10, 5)
			nameLabel.Size = UDim2.new(0.56, -12, 0, 18)
			nameLabel.BackgroundTransparency = 1
			nameLabel.Font = Enum.Font.GothamBold
			nameLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
			nameLabel.TextXAlignment = Enum.TextXAlignment.Left
			nameLabel.TextScaled = true
			nameLabel.Text = string.format("%s (%s)", def.Name, def.Description)
			nameLabel.ZIndex = 22
			nameLabel.Parent = rowFrame
			addTextConstraint(nameLabel, 9, 13)

			local levelLabel = Instance.new("TextLabel")
			levelLabel.Name = "LevelLabel"
			levelLabel.Position = UDim2.fromOffset(10, 24)
			levelLabel.Size = UDim2.new(0.56, -12, 0, 16)
			levelLabel.BackgroundTransparency = 1
			levelLabel.Font = Enum.Font.GothamBold
			levelLabel.TextColor3 = def.AccentColor
			levelLabel.TextXAlignment = Enum.TextXAlignment.Left
			levelLabel.TextScaled = true
			levelLabel.Text = string.format("Niv. 0 / %d", def.MaxLevel)
			levelLabel.ZIndex = 22
			levelLabel.Parent = rowFrame
			addTextConstraint(levelLabel, 9, 12)

			local bonusLabel = Instance.new("TextLabel")
			bonusLabel.Name = "BonusLabel"
			bonusLabel.Position = UDim2.fromOffset(10, 40)
			bonusLabel.Size = UDim2.new(0.56, -12, 0, 15)
			bonusLabel.BackgroundTransparency = 1
			bonusLabel.Font = Enum.Font.GothamMedium
			bonusLabel.TextColor3 = Color3.fromRGB(190, 198, 218)
			bonusLabel.TextXAlignment = Enum.TextXAlignment.Left
			bonusLabel.TextScaled = true
			bonusLabel.Text = formatCurrentBonus(def, 0)
			bonusLabel.ZIndex = 22
			bonusLabel.Parent = rowFrame
			addTextConstraint(bonusLabel, 9, 11)

			local buyBtn = Instance.new("TextButton")
			buyBtn.Name = "BuyButton"
			buyBtn.AnchorPoint = Vector2.new(1, 0.5)
			buyBtn.Position = UDim2.new(1, -10, 0.5, 0)
			buyBtn.Size = UDim2.new(0.42, -4, 0, 40)
			buyBtn.BackgroundColor3 = def.AccentColor
			buyBtn.BorderSizePixel = 0
			buyBtn.Font = Enum.Font.GothamBold
			buyBtn.TextColor3 = Color3.fromRGB(16, 18, 26)
			buyBtn.TextScaled = true
			buyBtn.Text = "Améliorer"
			buyBtn.ZIndex = 22
			buyBtn.Parent = rowFrame
			addHorizontalPadding(buyBtn, 8)
			addTextConstraint(buyBtn, 9, 13)

			local buyCorner = Instance.new("UICorner")
			buyCorner.CornerRadius = UDim.new(0, 7)
			buyCorner.Parent = buyBtn

			local capturedId: UpgradeId = upgId
			controllerTrove:Add(buyBtn.Activated:Connect(function()
				onPurchaseClicked(capturedId)
			end))

			table.insert(rows, {
				UpgradeId = upgId,
				Definition = def,
				LevelLabel = levelLabel,
				BonusLabel = bonusLabel,
				BuyButton = buyBtn,
			})
		end
	end

	screenGui.Parent = playerGui
	controllerTrove:Add(screenGui)

	return {
		ScreenGui = screenGui,
		Backdrop = backdrop,
		ShardsLabel = shardsLabel,
		CloseButton = closeBtn,
		Rows = rows,
	}
end

local function isMerchantPrompt(prompt: ProximityPrompt): boolean
	if prompt.Name == PROMPT_NAME then
		return true
	end
	return prompt:GetAttribute("IsUpgradeMerchantPrompt") == true
end

local function resolvePromptAnchor(prompt: ProximityPrompt): BasePart?
	local parentInst = prompt.Parent
	if parentInst and parentInst:IsA("BasePart") then
		return parentInst
	end
	return nil
end

local function init(): ()
	local initialShards = Guard.AsIntegerInRange(localPlayer:GetAttribute("Shards"), 0, 1000000000)
	if initialShards ~= nil then
		currentShards = initialShards
	end

	local remotes = Remotes.Get()
	controllerTrove:Add(remotes.UpgradeSync.OnClientEvent:Connect(function(rawPayload: unknown)
		local payload: UpgradeSyncPayload? = Guard.AsUpgradeSyncPayload(rawPayload)
		if not payload then
			return
		end

		currentShards = payload.Shards
		for k, v in payload.Levels do
			upgradeLevels[k] = v
		end
		for k, v in payload.NextCosts do
			upgradeNextCosts[k] = v
		end
		for k, v in payload.MaxLevels do
			upgradeMaxLevels[k] = v
		end

		refreshShopGui()
	end))
end

local function start(): ()
	local playerGuiInst = localPlayer:WaitForChild("PlayerGui", 15)
	assert(playerGuiInst ~= nil and playerGuiInst:IsA("PlayerGui"), "[UpgradeShopController] PlayerGui introuvable")

	local refs = createShopGui(playerGuiInst)
	shopRefs = refs
	refreshShopGui()

	local remotes = Remotes.Get()

	controllerTrove:Add(refs.CloseButton.Activated:Connect(closeShop))

	controllerTrove:Add(UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
		if not gameProcessed and input.KeyCode == Enum.KeyCode.Escape and refs.Backdrop.Visible then
			closeShop()
		end
	end))

	controllerTrove:Add(ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, who: Player)
		if who == localPlayer and isMerchantPrompt(prompt) then
			openShop(resolvePromptAnchor(prompt))
		end
	end))

	controllerTrove:Add(remotes.PlayerStatsUpdated.OnClientEvent:Connect(function(rawPayload: unknown)
		local payload = Guard.AsPlayerStatsPayload(rawPayload)
		if payload and payload.Shards ~= currentShards then
			currentShards = payload.Shards
			refreshShopGui()
		end
	end))

	controllerTrove:Add(localPlayer:GetAttributeChangedSignal("Shards"):Connect(function()
		local shardsAttr = Guard.AsIntegerInRange(localPlayer:GetAttribute("Shards"), 0, 1000000000)
		if shardsAttr ~= nil and shardsAttr ~= currentShards then
			currentShards = shardsAttr
			refreshShopGui()
		end
	end))
end

local UpgradeShopController = table.freeze({
	Init = init,
	Start = start,
})

return UpgradeShopController
