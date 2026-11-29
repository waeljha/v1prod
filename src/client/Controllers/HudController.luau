--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Guard = require(ReplicatedStorage.Shared.Guard)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local TroveUtil = require(ReplicatedStorage.Shared.TroveUtil)
local Types = require(ReplicatedStorage.Shared.Types)
local UnitsConfig = require(ReplicatedStorage.Shared.UnitsConfig)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)

type Trove = TroveUtil.Trove
type PassiveKey = Types.PassiveKey
type TeleportMenuPayload = Types.TeleportMenuPayload

type SlotWidgets = {
	Frame: Frame,
	Stroke: UIStroke,
	Label: TextLabel,
}

type TeleportModalWidgets = {
	Backdrop: Frame,
	TitleLabel: TextLabel,
	GridFrame: Frame,
	HubButton: TextButton,
	CloseButton: TextButton,
}

type HudRefs = {
	ShardsLabel: TextLabel,
	SummonButton: TextButton,
	PassiveButton: TextButton,
	PassiveStroke: UIStroke,
	ZoneBadge: TextLabel,
	ToastFrame: Frame,
	ToastLabel: TextLabel,
	SlotWidgets: { SlotWidgets },
	TeleportModal: TeleportModalWidgets,
}

local SUMMON_COST = UnitsConfig.Combat.SummonCost
local MAX_SLOTS = UnitsConfig.Combat.MaxAllySlots

local COLOR_PANEL_BG = Color3.fromRGB(18, 20, 28)
local COLOR_PANEL_STROKE = Color3.fromRGB(95, 82, 165)
local COLOR_SLOT_FILLED_BG = Color3.fromRGB(30, 34, 48)
local COLOR_SLOT_EMPTY_BG = Color3.fromRGB(24, 26, 36)
local COLOR_SLOT_EMPTY_STROKE = Color3.fromRGB(62, 66, 82)
local COLOR_BTN_READY = Color3.fromRGB(112, 62, 210)
local COLOR_BTN_DISABLED = Color3.fromRGB(55, 58, 72)

local COLOR_PASSIVE_OMBRES_BG = Color3.fromRGB(56, 32, 96)
local COLOR_PASSIVE_OMBRES_STROKE = Color3.fromRGB(165, 110, 255)
local COLOR_PASSIVE_TONNERRE_BG = Color3.fromRGB(82, 64, 18)
local COLOR_PASSIVE_TONNERRE_STROKE = Color3.fromRGB(255, 215, 65)

local localPlayer = Players.LocalPlayer

local hudTrove: Trove = TroveUtil.new()
local modalButtonsTrove: Trove = hudTrove:Extend()
local cameraTrove: Trove = hudTrove:Extend()
local toastTrove: Trove = hudTrove:Extend()

local hudRefs: HudRefs? = nil

local currentShards = UnitsConfig.Combat.StartingShards
local isSummoning = false
local currentTowerId = ""
local currentFloor = 0
local inAfkZone = false
local equippedPassive: PassiveKey = "Ombres"
local equippedAllies: { [number]: string? } = {
	[1] = "Epeiste",
	[2] = nil,
	[3] = nil,
}

local function addResponsiveTextConstraint(textInstance: GuiObject, minSize: number, maxSize: number): ()
	local constraint = Instance.new("UITextSizeConstraint")
	constraint.MinTextSize = minSize
	constraint.MaxTextSize = maxSize
	constraint.Parent = textInstance
end

local function addHorizontalPadding(parent: Instance, padPixels: number): ()
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, padPixels)
	padding.PaddingRight = UDim.new(0, padPixels)
	padding.Parent = parent
end

local function createHudGui(playerGui: PlayerGui): HudRefs
	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "ShadowExtractionHud"
	screenGui.ResetOnSpawn = false
	screenGui.IgnoreGuiInset = false
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	local mainPanel = Instance.new("Frame")
	mainPanel.Name = "TopHudPanel"
	mainPanel.AnchorPoint = Vector2.new(0.5, 0)
	mainPanel.Position = UDim2.new(0.5, 0, 0, 6)
	mainPanel.Size = UDim2.new(0.94, 0, 0, 76)
	mainPanel.BackgroundColor3 = COLOR_PANEL_BG
	mainPanel.BackgroundTransparency = 0.16
	mainPanel.BorderSizePixel = 0
	mainPanel.Parent = screenGui

	local sizeConstraint = Instance.new("UISizeConstraint")
	sizeConstraint.MinSize = Vector2.new(290, 72)
	sizeConstraint.MaxSize = Vector2.new(540, 78)
	sizeConstraint.Parent = mainPanel

	local panelCorner = Instance.new("UICorner")
	panelCorner.CornerRadius = UDim.new(0, 10)
	panelCorner.Parent = mainPanel

	local panelStroke = Instance.new("UIStroke")
	panelStroke.Color = COLOR_PANEL_STROKE
	panelStroke.Thickness = 1.5
	panelStroke.Transparency = 0.25
	panelStroke.Parent = mainPanel

	local zoneBadge = Instance.new("TextLabel")
	zoneBadge.Name = "ZoneStatusBadge"
	zoneBadge.AnchorPoint = Vector2.new(0.5, 0)
	zoneBadge.Position = UDim2.new(0.5, 0, 0, 86)
	zoneBadge.Size = UDim2.fromOffset(270, 22)
	zoneBadge.BackgroundColor3 = Color3.fromRGB(20, 24, 34)
	zoneBadge.BackgroundTransparency = 0.22
	zoneBadge.BorderSizePixel = 0
	zoneBadge.Font = Enum.Font.GothamBold
	zoneBadge.TextColor3 = Color3.fromRGB(195, 205, 235)
	zoneBadge.TextScaled = true
	zoneBadge.Text = "Zone : Hub Central"
	zoneBadge.Parent = screenGui
	addHorizontalPadding(zoneBadge, 10)
	addResponsiveTextConstraint(zoneBadge, 9, 12)

	local zoneCorner = Instance.new("UICorner")
	zoneCorner.CornerRadius = UDim.new(0, 6)
	zoneCorner.Parent = zoneBadge

	local toastFrame = Instance.new("Frame")
	toastFrame.Name = "HubToastBanner"
	toastFrame.AnchorPoint = Vector2.new(0.5, 0)
	toastFrame.Position = UDim2.new(0.5, 0, 0, 114)
	toastFrame.Size = UDim2.new(0.88, 0, 0, 30)
	toastFrame.BackgroundColor3 = Color3.fromRGB(20, 22, 32)
	toastFrame.BackgroundTransparency = 0.12
	toastFrame.BorderSizePixel = 0
	toastFrame.Visible = false
	toastFrame.Parent = screenGui

	local toastConstraint = Instance.new("UISizeConstraint")
	toastConstraint.MinSize = Vector2.new(250, 28)
	toastConstraint.MaxSize = Vector2.new(500, 34)
	toastConstraint.Parent = toastFrame

	local toastCorner = Instance.new("UICorner")
	toastCorner.CornerRadius = UDim.new(0, 8)
	toastCorner.Parent = toastFrame

	local toastLabel = Instance.new("TextLabel")
	toastLabel.Name = "ToastLabel"
	toastLabel.Size = UDim2.fromScale(1, 1)
	toastLabel.BackgroundTransparency = 1
	toastLabel.Font = Enum.Font.GothamBold
	toastLabel.TextColor3 = Color3.fromRGB(240, 245, 255)
	toastLabel.TextScaled = true
	toastLabel.Text = ""
	toastLabel.Parent = toastFrame
	addHorizontalPadding(toastLabel, 10)
	addResponsiveTextConstraint(toastLabel, 10, 13)

	local passiveButton = Instance.new("TextButton")
	passiveButton.Name = "SwitchPassiveButton"
	passiveButton.AnchorPoint = Vector2.new(1, 0)
	passiveButton.Position = UDim2.new(1, -12, 0, 6)
	passiveButton.Size = UDim2.fromOffset(186, 32)
	passiveButton.BackgroundColor3 = COLOR_PASSIVE_OMBRES_BG
	passiveButton.BackgroundTransparency = 0.08
	passiveButton.BorderSizePixel = 0
	passiveButton.AutoButtonColor = true
	passiveButton.Font = Enum.Font.GothamBold
	passiveButton.TextColor3 = Color3.fromRGB(255, 255, 255)
	passiveButton.TextScaled = true
	passiveButton.Text = "[Passif Actif : Ombres]"
	passiveButton.Parent = screenGui
	addHorizontalPadding(passiveButton, 8)
	addResponsiveTextConstraint(passiveButton, 10, 13)

	local passiveCorner = Instance.new("UICorner")
	passiveCorner.CornerRadius = UDim.new(0, 8)
	passiveCorner.Parent = passiveButton

	local passiveStroke = Instance.new("UIStroke")
	passiveStroke.Color = COLOR_PASSIVE_OMBRES_STROKE
	passiveStroke.Thickness = 1.5
	passiveStroke.Transparency = 0.15
	passiveStroke.Parent = passiveButton

	local topRow = Instance.new("Frame")
	topRow.Name = "TopRow"
	topRow.Position = UDim2.fromOffset(10, 7)
	topRow.Size = UDim2.new(1, -20, 0, 30)
	topRow.BackgroundTransparency = 1
	topRow.Parent = mainPanel

	local shardsBadge = Instance.new("Frame")
	shardsBadge.Name = "ShardsBadge"
	shardsBadge.Position = UDim2.fromOffset(0, 0)
	shardsBadge.Size = UDim2.new(0.42, -6, 1, 0)
	shardsBadge.BackgroundColor3 = Color3.fromRGB(28, 26, 44)
	shardsBadge.BorderSizePixel = 0
	shardsBadge.Parent = topRow

	local shardsCorner = Instance.new("UICorner")
	shardsCorner.CornerRadius = UDim.new(0, 7)
	shardsCorner.Parent = shardsBadge

	local shardsLabel = Instance.new("TextLabel")
	shardsLabel.Name = "ShardsLabel"
	shardsLabel.Size = UDim2.fromScale(1, 1)
	shardsLabel.BackgroundTransparency = 1
	shardsLabel.Font = Enum.Font.GothamBold
	shardsLabel.TextColor3 = Color3.fromRGB(205, 175, 255)
	shardsLabel.TextScaled = true
	shardsLabel.TextXAlignment = Enum.TextXAlignment.Left
	shardsLabel.Text = string.format("Éclats : %d", currentShards)
	shardsLabel.Parent = shardsBadge
	addHorizontalPadding(shardsLabel, 10)
	addResponsiveTextConstraint(shardsLabel, 10, 15)

	local summonButton = Instance.new("TextButton")
	summonButton.Name = "SummonAllyButton"
	summonButton.AnchorPoint = Vector2.new(1, 0)
	summonButton.Position = UDim2.fromScale(1, 0)
	summonButton.Size = UDim2.new(0.58, 0, 1, 0)
	summonButton.BackgroundColor3 = COLOR_BTN_READY
	summonButton.BorderSizePixel = 0
	summonButton.AutoButtonColor = true
	summonButton.Font = Enum.Font.GothamBold
	summonButton.TextColor3 = Color3.fromRGB(255, 255, 255)
	summonButton.TextScaled = true
	summonButton.Text = string.format("[Extraire Ombre - %d Éclats]", SUMMON_COST)
	summonButton.Parent = topRow
	addHorizontalPadding(summonButton, 8)
	addResponsiveTextConstraint(summonButton, 9, 13)

	local summonCorner = Instance.new("UICorner")
	summonCorner.CornerRadius = UDim.new(0, 7)
	summonCorner.Parent = summonButton

	local slotsRow = Instance.new("Frame")
	slotsRow.Name = "SlotsRow"
	slotsRow.Position = UDim2.fromOffset(10, 43)
	slotsRow.Size = UDim2.new(1, -20, 0, 26)
	slotsRow.BackgroundTransparency = 1
	slotsRow.Parent = mainPanel

	local listLayout = Instance.new("UIListLayout")
	listLayout.FillDirection = Enum.FillDirection.Horizontal
	listLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	listLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Padding = UDim.new(0, 6)
	listLayout.Parent = slotsRow

	local slotWidgetsList: { SlotWidgets } = {}

	for slotIndex = 1, MAX_SLOTS do
		local slotFrame = Instance.new("Frame")
		slotFrame.Name = string.format("Slot_%d", slotIndex)
		slotFrame.LayoutOrder = slotIndex
		slotFrame.Size = UDim2.new(1 / MAX_SLOTS, -4, 1, 0)
		slotFrame.BackgroundColor3 = COLOR_SLOT_EMPTY_BG
		slotFrame.BorderSizePixel = 0
		slotFrame.Parent = slotsRow

		local slotCorner = Instance.new("UICorner")
		slotCorner.CornerRadius = UDim.new(0, 6)
		slotCorner.Parent = slotFrame

		local slotStroke = Instance.new("UIStroke")
		slotStroke.Color = COLOR_SLOT_EMPTY_STROKE
		slotStroke.Thickness = 1
		slotStroke.Transparency = 0.25
		slotStroke.Parent = slotFrame

		local slotLabel = Instance.new("TextLabel")
		slotLabel.Name = "SlotLabel"
		slotLabel.Size = UDim2.fromScale(1, 1)
		slotLabel.BackgroundTransparency = 1
		slotLabel.Font = Enum.Font.GothamMedium
		slotLabel.TextColor3 = Color3.fromRGB(165, 170, 185)
		slotLabel.TextScaled = true
		slotLabel.Text = string.format("[%d: Vide]", slotIndex)
		slotLabel.Parent = slotFrame
		addHorizontalPadding(slotLabel, 6)
		addResponsiveTextConstraint(slotLabel, 9, 13)

		table.insert(slotWidgetsList, {
			Frame = slotFrame,
			Stroke = slotStroke,
			Label = slotLabel,
		})
	end

	local modalBackdrop = Instance.new("Frame")
	modalBackdrop.Name = "FastTeleportModal"
	modalBackdrop.AnchorPoint = Vector2.new(0.5, 0.5)
	modalBackdrop.Position = UDim2.fromScale(0.5, 0.52)
	modalBackdrop.Size = UDim2.fromOffset(370, 290)
	modalBackdrop.BackgroundColor3 = Color3.fromRGB(16, 18, 28)
	modalBackdrop.BackgroundTransparency = 0.06
	modalBackdrop.BorderSizePixel = 0
	modalBackdrop.Visible = false
	modalBackdrop.ZIndex = 10
	modalBackdrop.Parent = screenGui

	local modalCorner = Instance.new("UICorner")
	modalCorner.CornerRadius = UDim.new(0, 12)
	modalCorner.Parent = modalBackdrop

	local modalStroke = Instance.new("UIStroke")
	modalStroke.Color = Color3.fromRGB(125, 110, 235)
	modalStroke.Thickness = 2
	modalStroke.Parent = modalBackdrop

	local modalTitle = Instance.new("TextLabel")
	modalTitle.Name = "ModalTitle"
	modalTitle.Position = UDim2.fromOffset(14, 10)
	modalTitle.Size = UDim2.new(1, -56, 0, 28)
	modalTitle.BackgroundTransparency = 1
	modalTitle.Font = Enum.Font.GothamBold
	modalTitle.TextColor3 = Color3.fromRGB(255, 255, 255)
	modalTitle.TextXAlignment = Enum.TextXAlignment.Left
	modalTitle.TextScaled = true
	modalTitle.Text = "Stèle de Téléportation Rapide"
	modalTitle.ZIndex = 11
	modalTitle.Parent = modalBackdrop
	addResponsiveTextConstraint(modalTitle, 11, 16)

	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "CloseButton"
	closeBtn.AnchorPoint = Vector2.new(1, 0)
	closeBtn.Position = UDim2.new(1, -10, 0, 10)
	closeBtn.Size = UDim2.fromOffset(30, 28)
	closeBtn.BackgroundColor3 = Color3.fromRGB(175, 52, 62)
	closeBtn.BorderSizePixel = 0
	closeBtn.Font = Enum.Font.GothamBold
	closeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	closeBtn.TextSize = 14
	closeBtn.Text = "X"
	closeBtn.ZIndex = 11
	closeBtn.Parent = modalBackdrop

	local closeCorner = Instance.new("UICorner")
	closeCorner.CornerRadius = UDim.new(0, 7)
	closeCorner.Parent = closeBtn

	local hubBtn = Instance.new("TextButton")
	hubBtn.Name = "ReturnHubButton"
	hubBtn.Position = UDim2.fromOffset(14, 46)
	hubBtn.Size = UDim2.new(1, -28, 0, 34)
	hubBtn.BackgroundColor3 = Color3.fromRGB(45, 115, 165)
	hubBtn.BorderSizePixel = 0
	hubBtn.Font = Enum.Font.GothamBold
	hubBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	hubBtn.TextSize = 13
	hubBtn.Text = "Retourner au Hub Central (0,1s)"
	hubBtn.ZIndex = 11
	hubBtn.Parent = modalBackdrop

	local hubBtnCorner = Instance.new("UICorner")
	hubBtnCorner.CornerRadius = UDim.new(0, 8)
	hubBtnCorner.Parent = hubBtn

	local gridFrame = Instance.new("Frame")
	gridFrame.Name = "FloorsGrid"
	gridFrame.Position = UDim2.fromOffset(14, 90)
	gridFrame.Size = UDim2.new(1, -28, 1, -104)
	gridFrame.BackgroundTransparency = 1
	gridFrame.ZIndex = 11
	gridFrame.Parent = modalBackdrop

	local gridLayout = Instance.new("UIGridLayout")
	gridLayout.CellSize = UDim2.new(0.5, -5, 0, 32)
	gridLayout.CellPadding = UDim2.fromOffset(8, 6)
	gridLayout.SortOrder = Enum.SortOrder.LayoutOrder
	gridLayout.Parent = gridFrame

	screenGui.Parent = playerGui
	hudTrove:Add(screenGui)

	return {
		ShardsLabel = shardsLabel,
		SummonButton = summonButton,
		PassiveButton = passiveButton,
		PassiveStroke = passiveStroke,
		ZoneBadge = zoneBadge,
		ToastFrame = toastFrame,
		ToastLabel = toastLabel,
		SlotWidgets = slotWidgetsList,
		TeleportModal = {
			Backdrop = modalBackdrop,
			TitleLabel = modalTitle,
			GridFrame = gridFrame,
			HubButton = hubBtn,
			CloseButton = closeBtn,
		},
	}
end

local function showToast(message: string, color: Color3?): ()
	local refs = hudRefs
	if not refs then
		return
	end

	toastTrove:Clean()
	refs.ToastLabel.Text = message
	refs.ToastLabel.TextColor3 = color or Color3.fromRGB(240, 245, 255)
	refs.ToastFrame.Visible = true

	toastTrove:Add(task.delay(3.2, function()
		if refs.ToastFrame.Parent then
			refs.ToastFrame.Visible = false
		end
	end))
end

local function closeTeleportModal(): ()
	local refs = hudRefs
	if refs then
		refs.TeleportModal.Backdrop.Visible = false
	end
	modalButtonsTrove:Clean()
end

local function openTeleportModal(payload: TeleportMenuPayload): ()
	local refs = hudRefs
	if not refs then
		return
	end

	modalButtonsTrove:Clean()

	for _, child in refs.TeleportModal.GridFrame:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end

	refs.TeleportModal.TitleLabel.Text = payload.DisplayName
	local remotes = Remotes.Get()

	for floorIdx = 1, payload.FloorCount do
		local isUnlocked = floorIdx <= payload.UnlockedFloor
		local isCurrent = (payload.CurrentTowerId == payload.TowerId) and (payload.CurrentFloor == floorIdx)

		local btn = Instance.new("TextButton")
		btn.Name = string.format("FloorBtn_%d", floorIdx)
		btn.LayoutOrder = floorIdx
		btn.BorderSizePixel = 0
		btn.Font = Enum.Font.GothamBold
		btn.TextScaled = true
		btn.AutoButtonColor = isUnlocked
		btn.Active = isUnlocked
		btn.ZIndex = 12

		if isCurrent then
			btn.BackgroundColor3 = Color3.fromRGB(48, 155, 95)
			btn.TextColor3 = Color3.fromRGB(255, 255, 255)
			btn.Text = if payload.IsEndless
				then "Arène Sans Fin (Actuel)"
				else string.format("Étage %d (Actuel)", floorIdx)
		elseif isUnlocked then
			btn.BackgroundColor3 = Color3.fromRGB(98, 64, 195)
			btn.TextColor3 = Color3.fromRGB(255, 255, 255)
			btn.Text = if payload.IsEndless
				then "Entrer — Arène Sans Fin"
				else string.format("Étage %d -> Téléporter", floorIdx)
		else
			btn.BackgroundColor3 = Color3.fromRGB(36, 38, 50)
			btn.TextColor3 = Color3.fromRGB(135, 140, 158)
			btn.Text = string.format("🔒 Étage %d", floorIdx)
		end

		addHorizontalPadding(btn, 8)
		addResponsiveTextConstraint(btn, 9, 13)

		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 7)
		corner.Parent = btn

		btn.Parent = refs.TeleportModal.GridFrame

		if isUnlocked then
			local capturedFloor = floorIdx
			modalButtonsTrove:Add(btn.Activated:Connect(function()
				closeTeleportModal()
				remotes.RequestFastTeleport:FireServer(payload.TowerId, capturedFloor)
			end))
		end
	end

	refs.TeleportModal.Backdrop.Visible = true
end

local function updatePassiveButtonPosition(): ()
	local refs = hudRefs
	if not refs then
		return
	end

	local camera = Workspace.CurrentCamera
	local viewportWidth = if camera then camera.ViewportSize.X else 1280
	if viewportWidth < 940 then
		refs.PassiveButton.Position = UDim2.new(1, -12, 0, 114)
	else
		refs.PassiveButton.Position = UDim2.new(1, -12, 0, 6)
	end
end

local function bindCurrentCameraViewport(): ()
	cameraTrove:Clean()
	updatePassiveButtonPosition()
	local cam = Workspace.CurrentCamera
	if cam then
		cameraTrove:Add(cam:GetPropertyChangedSignal("ViewportSize"):Connect(updatePassiveButtonPosition))
	end
end

local function refreshZoneBadge(): ()
	local refs = hudRefs
	if not refs then
		return
	end

	if currentFloor <= 0 or currentTowerId == "" then
		if inAfkZone then
			refs.ZoneBadge.Text = "Zone : AFK Active (+50% Bonus)"
			refs.ZoneBadge.TextColor3 = Color3.fromRGB(115, 255, 155)
		else
			refs.ZoneBadge.Text = "Zone : Hub Central"
			refs.ZoneBadge.TextColor3 = Color3.fromRGB(195, 205, 235)
		end
		return
	end

	local towerId = Guard.AsTowerId(currentTowerId)
	if towerId ~= nil then
		local def = WorldConfig.GetTowerDefinition(towerId)
		if def.IsEndless then
			refs.ZoneBadge.Text = string.format("%s — Survie", def.ShortName)
		else
			refs.ZoneBadge.Text = string.format("%s — Étage %d/%d", def.ShortName, currentFloor, def.FloorCount)
		end
		refs.ZoneBadge.TextColor3 = def.SecondaryColor
	else
		refs.ZoneBadge.Text = string.format("Étage %d", currentFloor)
		refs.ZoneBadge.TextColor3 = Color3.fromRGB(220, 225, 245)
	end
end

local function refreshPassiveButton(): ()
	local refs = hudRefs
	if not refs then
		return
	end

	local passiveDisplay = if equippedPassive == "Tonnerre"
		then UnitsConfig.AvatarPassives.Tonnerre.DisplayName
		else UnitsConfig.AvatarPassives.Ombres.DisplayName

	refs.PassiveButton.Text = string.format("[Passif Actif : %s]", passiveDisplay)

	if equippedPassive == "Tonnerre" then
		refs.PassiveButton.BackgroundColor3 = COLOR_PASSIVE_TONNERRE_BG
		refs.PassiveStroke.Color = COLOR_PASSIVE_TONNERRE_STROKE
	else
		refs.PassiveButton.BackgroundColor3 = COLOR_PASSIVE_OMBRES_BG
		refs.PassiveStroke.Color = COLOR_PASSIVE_OMBRES_STROKE
	end
end

local function refreshHudDisplay(): ()
	local refs = hudRefs
	if not refs then
		return
	end

	refs.ShardsLabel.Text = string.format("Éclats : %d", currentShards)

	local canAfford = (currentShards >= SUMMON_COST) and not isSummoning
	refs.SummonButton.Active = canAfford
	refs.SummonButton.BackgroundColor3 = if canAfford then COLOR_BTN_READY else COLOR_BTN_DISABLED
	refs.SummonButton.TextColor3 = if canAfford
		then Color3.fromRGB(255, 255, 255)
		else Color3.fromRGB(175, 178, 192)

	if not isSummoning then
		refs.SummonButton.Text = string.format("[Extraire Ombre - %d Éclats]", SUMMON_COST)
	end

	refreshPassiveButton()
	refreshZoneBadge()

	for slotIndex = 1, MAX_SLOTS do
		local widget = refs.SlotWidgets[slotIndex]
		local allyKey = equippedAllies[slotIndex]

		if allyKey ~= nil and allyKey ~= "" then
			local stats = UnitsConfig.Allies[allyKey]
			local displayName = if stats then stats.Name else allyKey
			local roleColor = if stats then stats.Color.Color else Color3.fromRGB(130, 165, 255)

			widget.Frame.BackgroundColor3 = COLOR_SLOT_FILLED_BG
			widget.Stroke.Color = roleColor
			widget.Label.Font = Enum.Font.GothamBold
			widget.Label.TextColor3 = Color3.fromRGB(245, 247, 255)
			widget.Label.Text = string.format("[%d: %s]", slotIndex, displayName)
		else
			widget.Frame.BackgroundColor3 = COLOR_SLOT_EMPTY_BG
			widget.Stroke.Color = COLOR_SLOT_EMPTY_STROKE
			widget.Label.Font = Enum.Font.GothamMedium
			widget.Label.TextColor3 = Color3.fromRGB(155, 160, 175)
			widget.Label.Text = string.format("[%d: Vide]", slotIndex)
		end
	end
end

local function applyPassiveValue(raw: unknown): boolean
	local parsed = Guard.AsPassiveKey(raw)
	if parsed ~= nil and equippedPassive ~= parsed then
		equippedPassive = parsed
		return true
	end
	return false
end

local function readInitialAttributes(): ()
	local shardsAttr = Guard.AsIntegerInRange(localPlayer:GetAttribute("Shards"), 0, 1000000000)
	if shardsAttr ~= nil then
		currentShards = shardsAttr
	end

	local towerAttr = Guard.AsString(localPlayer:GetAttribute("CurrentTowerId"), 32)
	if towerAttr ~= nil then
		currentTowerId = towerAttr
	end

	local floorAttr = Guard.AsIntegerInRange(localPlayer:GetAttribute("CurrentFloor"), 0, 10000)
	if floorAttr ~= nil then
		currentFloor = floorAttr
	end

	local afkAttr = localPlayer:GetAttribute("InAfkZone")
	if typeof(afkAttr) == "boolean" then
		inAfkZone = afkAttr
	end

	applyPassiveValue(localPlayer:GetAttribute("EquippedPassive"))

	for slotIndex = 1, MAX_SLOTS do
		local attrValue = Guard.AsString(localPlayer:GetAttribute(string.format("AllySlot%d", slotIndex)), 64)
		if attrValue ~= nil then
			equippedAllies[slotIndex] = if attrValue ~= "" then attrValue else nil
		end
	end
end

local function onSwitchPassiveClicked(): ()
	local nextPassive: PassiveKey = if equippedPassive == "Ombres" then "Tonnerre" else "Ombres"
	equippedPassive = nextPassive
	refreshPassiveButton()
	Remotes.Get().SwitchPassive:FireServer(nextPassive)
end

local function onSummonClicked(): ()
	local refs = hudRefs
	if not refs or isSummoning or currentShards < SUMMON_COST then
		return
	end

	isSummoning = true
	refs.SummonButton.Text = "[Extraction...]"
	refreshHudDisplay()

	local ok, rawResult = pcall(function(): unknown
		return Remotes.Get().SummonAlly:InvokeServer()
	end)

	isSummoning = false

	if ok then
		local response = Guard.AsSummonAllyResponse(rawResult)
		if response then
			currentShards = response.Shards
			for slotIndex = 1, MAX_SLOTS do
				equippedAllies[slotIndex] = response.EquippedAllies[slotIndex]
			end
		end
	end

	refreshHudDisplay()
end

local function init(): ()
	readInitialAttributes()
end

local function start(): ()
	local playerGuiInst = localPlayer:WaitForChild("PlayerGui", 15)
	assert(playerGuiInst ~= nil and playerGuiInst:IsA("PlayerGui"), "[HudController] PlayerGui introuvable")

	local refs = createHudGui(playerGuiInst)
	hudRefs = refs

	bindCurrentCameraViewport()
	refreshHudDisplay()

	local remotes = Remotes.Get()

	hudTrove:Add(Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindCurrentCameraViewport))

	hudTrove:Add(refs.PassiveButton.Activated:Connect(onSwitchPassiveClicked))
	hudTrove:Add(refs.SummonButton.Activated:Connect(onSummonClicked))
	hudTrove:Add(refs.TeleportModal.CloseButton.Activated:Connect(closeTeleportModal))
	hudTrove:Add(refs.TeleportModal.HubButton.Activated:Connect(function()
		closeTeleportModal()
		remotes.RequestFastTeleport:FireServer("", 0)
	end))

	hudTrove:Add(UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
		if not gameProcessed and input.KeyCode == Enum.KeyCode.Escape and refs.TeleportModal.Backdrop.Visible then
			closeTeleportModal()
		end
	end))

	hudTrove:Add(remotes.OpenTeleportMenu.OnClientEvent:Connect(function(rawPayload: unknown)
		local payload = Guard.AsTeleportMenuPayload(rawPayload)
		if payload then
			openTeleportModal(payload)
		end
	end))

	hudTrove:Add(remotes.HubNotification.OnClientEvent:Connect(function(rawPayload: unknown)
		local payload = Guard.AsHubNotificationPayload(rawPayload)
		if payload then
			showToast(payload.Message, payload.Color)
		end
	end))

	hudTrove:Add(remotes.FloorCleared.OnClientEvent:Connect(function(rawFloor: unknown, rawTowerId: unknown)
		local floorNum = Guard.AsIntegerInRange(rawFloor, 1, 10000)
		local towerId = Guard.AsTowerId(rawTowerId)
		if floorNum ~= nil and towerId ~= nil then
			local def = WorldConfig.GetTowerDefinition(towerId)
			if not def.IsEndless then
				showToast(
					string.format("%s — Étage %d conquis !", def.ShortName, floorNum),
					Color3.fromRGB(140, 255, 160)
				)
			end
		end
	end))

	hudTrove:Add(remotes.PlayerStatsUpdated.OnClientEvent:Connect(function(rawPayload: unknown)
		local payload = Guard.AsPlayerStatsPayload(rawPayload)
		if not payload then
			return
		end

		local changed = false
		if payload.Shards ~= currentShards then
			currentShards = payload.Shards
			changed = true
		end
		if payload.CurrentTowerId ~= currentTowerId then
			currentTowerId = payload.CurrentTowerId
			changed = true
		end
		if payload.CurrentFloor ~= currentFloor then
			currentFloor = payload.CurrentFloor
			changed = true
		end
		if payload.InAfkZone ~= inAfkZone then
			inAfkZone = payload.InAfkZone
			changed = true
		end
		if applyPassiveValue(payload.EquippedPassive) then
			changed = true
		end

		if changed then
			refreshHudDisplay()
		end
	end))

	hudTrove:Add(localPlayer:GetAttributeChangedSignal("Shards"):Connect(function()
		local shardsAttr = Guard.AsIntegerInRange(localPlayer:GetAttribute("Shards"), 0, 1000000000)
		if shardsAttr ~= nil then
			currentShards = shardsAttr
			refreshHudDisplay()
		end
	end))

	hudTrove:Add(localPlayer:GetAttributeChangedSignal("CurrentTowerId"):Connect(function()
		local attr = Guard.AsString(localPlayer:GetAttribute("CurrentTowerId"), 32)
		if attr ~= nil then
			currentTowerId = attr
			refreshZoneBadge()
		end
	end))

	hudTrove:Add(localPlayer:GetAttributeChangedSignal("CurrentFloor"):Connect(function()
		local attr = Guard.AsIntegerInRange(localPlayer:GetAttribute("CurrentFloor"), 0, 10000)
		if attr ~= nil then
			currentFloor = attr
			refreshZoneBadge()
		end
	end))

	hudTrove:Add(localPlayer:GetAttributeChangedSignal("InAfkZone"):Connect(function()
		local attr = localPlayer:GetAttribute("InAfkZone")
		if typeof(attr) == "boolean" then
			inAfkZone = attr
			refreshZoneBadge()
		end
	end))

	hudTrove:Add(localPlayer:GetAttributeChangedSignal("EquippedPassive"):Connect(function()
		if applyPassiveValue(localPlayer:GetAttribute("EquippedPassive")) then
			refreshPassiveButton()
		end
	end))

	for slotIndex = 1, MAX_SLOTS do
		local capturedSlot = slotIndex
		local attrName = string.format("AllySlot%d", capturedSlot)
		hudTrove:Add(localPlayer:GetAttributeChangedSignal(attrName):Connect(function()
			local attrVal = Guard.AsString(localPlayer:GetAttribute(attrName), 64)
			if attrVal ~= nil then
				equippedAllies[capturedSlot] = if attrVal ~= "" then attrVal else nil
				refreshHudDisplay()
			end
		end))
	end
end

local HudController = table.freeze({
	Init = init,
	Start = start,
})

return HudController
