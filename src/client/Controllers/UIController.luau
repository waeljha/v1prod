--!strict

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Guard = require(ReplicatedStorage.Shared.Guard)
local InventoryTypes = require(ReplicatedStorage.Shared.InventoryTypes)
local ItemsConfig = require(ReplicatedStorage.Shared.ItemsConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local TroveUtil = require(ReplicatedStorage.Shared.TroveUtil)
local UnitsConfig = require(ReplicatedStorage.Shared.UnitsConfig)

type Trove = TroveUtil.Trove
type OwnedUnit = InventoryTypes.OwnedUnit
type OwnedItem = InventoryTypes.OwnedItem
type ItemRarity = InventoryTypes.ItemRarity
type ItemSlotType = InventoryTypes.ItemSlotType
type ItemDefinition = InventoryTypes.ItemDefinition
type StatBonuses = InventoryTypes.StatBonuses
type PlayerInventorySnapshot = InventoryTypes.PlayerInventorySnapshot

type InventoryTab = "Allies" | "Equipment"
type AvatarSlotKey = "Weapon" | "Armor" | "Relic"

type Palette3 = {
	Top: Color3,
	Bottom: Color3,
	Lip: Color3,
}

type CloneRigState = {
	Model: Model,
	RootPart: BasePart,
	NeckMotor: Motor6D?,
	BaseNeckC0: CFrame,
	WaistMotor: Motor6D?,
	BaseWaistC0: CFrame,
}

type EquipmentSlotWidget = {
	SlotKey: AvatarSlotKey,
	SlotLabel: string,
	Button: TextButton,
	FaceGradient: UIGradient,
	RarityStroke: UIStroke,
	BadgeLabel: TextLabel,
	ItemLabel: TextLabel,
	PopScale: UIScale,
}

type SquadSlotWidget = {
	SlotIndex: number,
	Button: TextButton,
	FaceGradient: UIGradient,
	RarityStroke: UIStroke,
	TitleLabel: TextLabel,
	SubLabel: TextLabel,
	PopScale: UIScale,
}

type TabButtonWidget = {
	Button: TextButton,
	OutlineStroke: UIStroke,
	FaceGradient: UIGradient,
	Label: TextLabel,
	PopScale: UIScale,
}

type UIControllerRefs = {
	BackdropGui: ScreenGui,
	DimmerFrame: Frame,
	MainGui: ScreenGui,
	HudLauncherButton: TextButton,
	WindowRoot: Frame,
	FitScale: UIScale,
	WindowStage: Frame,
	PopScale: UIScale,
	CloseButton: TextButton,
	ViewportFrame: ViewportFrame,
	AvatarStatsLabel: TextLabel,
	EquipmentSlots: { [AvatarSlotKey]: EquipmentSlotWidget },
	SynergyLabel: TextLabel,
	SynergyGradient: UIGradient,
	SquadSlots: { SquadSlotWidget },
	AlliesTab: TabButtonWidget,
	EquipmentTab: TabButtonWidget,
	GridScroll: ScrollingFrame,
}

-- Folk Stud UI constants (folk-stud-ui/SKILL.md & asset-ids.md)
local STUD_IMAGE_ID = "rbxassetid://3014551673"
local FONT_STUD = Font.new("rbxasset://fonts/families/Montserrat.json", Enum.FontWeight.Heavy)
local COLOR_WHITE = Color3.new(1, 1, 1)
local COLOR_BLACK = Color3.new(0, 0, 0)
local COLOR_GOLD = Color3.fromHex("FFE600")
local COLOR_BACKDROP = Color3.fromHex("0B0718")

local PALETTE_LIME: Palette3 = table.freeze({
	Top = Color3.fromHex("8CFF00"),
	Bottom = Color3.fromHex("12E600"),
	Lip = Color3.fromHex("00A81A"),
})

local PALETTE_RED: Palette3 = table.freeze({
	Top = Color3.fromHex("FF1F2A"),
	Bottom = Color3.fromHex("D8000F"),
	Lip = Color3.fromHex("9E0008"),
})

local PALETTE_BLUE: Palette3 = table.freeze({
	Top = Color3.fromHex("00BFFF"),
	Bottom = Color3.fromHex("0062FF"),
	Lip = Color3.fromHex("003BB3"),
})

local PALETTE_PURPLE: Palette3 = table.freeze({
	Top = Color3.fromHex("CC00FF"),
	Bottom = Color3.fromHex("8A00F0"),
	Lip = Color3.fromHex("5E00B0"),
})

local PALETTE_GOLD: Palette3 = table.freeze({
	Top = Color3.fromHex("FFE600"),
	Bottom = Color3.fromHex("FF8A00"),
	Lip = Color3.fromHex("B85A00"),
})

local PALETTE_SLATE: Palette3 = table.freeze({
	Top = Color3.fromHex("6E7899"),
	Bottom = Color3.fromHex("49516E"),
	Lip = Color3.fromHex("2B3045"),
})

local RARITY_PALETTES: { [ItemRarity]: Palette3 } = table.freeze({
	Common = table.freeze({
		Top = Color3.fromHex("A8FF00"),
		Bottom = Color3.fromHex("2BE000"),
		Lip = Color3.fromHex("129E00"),
	}),
	Rare = PALETTE_BLUE,
	Epic = PALETTE_PURPLE,
	Legendary = PALETTE_GOLD,
})

local RARITY_BORDER_COLORS: { [ItemRarity]: Color3 } = table.freeze({
	Common = Color3.fromHex("7CFF00"),
	Rare = Color3.fromHex("00C8FF"),
	Epic = Color3.fromHex("D438FF"),
	Legendary = Color3.fromHex("FFD000"),
})

local RARITY_LABELS_FR: { [ItemRarity]: string } = table.freeze({
	Common = "COMMUN",
	Rare = "RARE",
	Epic = "ÉPIQUE",
	Legendary = "LÉGENDAIRE",
})

local UNIT_RARITY_MAP: { [string]: ItemRarity } = table.freeze({
	Epeiste = "Common" :: ItemRarity,
	TankBouclier = "Rare" :: ItemRarity,
	Soigneur = "Epic" :: ItemRarity,
	ArcherTonnerre = "Legendary" :: ItemRarity,
})

local MAX_TEAM_SLOTS = UnitsConfig.Combat.MaxAllySlots
local ACTION_DEBOUNCE_SECONDS = 0.08

-- Head / Waist cursor tracking constants (Look-At Aim and Head Tracking)
local MAX_TOTAL_YAW = math.rad(48)
local MAX_TOTAL_PITCH = math.rad(30)
local WAIST_YAW_SHARE = 0.35
local WAIST_PITCH_SHARE = 0.25
local MAX_WAIST_YAW = math.rad(18)
local MAX_WAIST_PITCH = math.rad(10)
local MAX_NECK_YAW = math.rad(34)
local MAX_NECK_PITCH = math.rad(24)
local TRACKING_SMOOTH_SPEED = 12.0

local TWEEN_OPEN = TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local TWEEN_CLOSE = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
local TWEEN_DIM_IN = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local TWEEN_DIM_OUT = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
local TWEEN_HOVER = TweenInfo.new(0.10, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local TWEEN_PRESS = TweenInfo.new(0.06, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local TWEEN_RELEASE = TweenInfo.new(0.14, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

local localPlayer = Players.LocalPlayer

local controllerTrove: Trove = TroveUtil.new()
local openSessionTrove: Trove = controllerTrove:Extend()
local clonePropsTrove: Trove = openSessionTrove:Extend()
local gridRenderTrove: Trove = controllerTrove:Extend()
local cameraFitTrove: Trove = controllerTrove:Extend()
local motionTrove: Trove = controllerTrove:Extend()

local uiRefs: UIControllerRefs? = nil
local activeCloneRig: CloneRigState? = nil
local isWindowOpen = false
local activeTab: InventoryTab = "Allies"
local lastActionTimestamp = 0
local smoothedYaw = 0
local smoothedPitch = 0

local snapshot: PlayerInventorySnapshot = {
	Units = {},
	Items = {},
	EquippedTeam = {},
	AvatarEquipment = {
		Weapon = nil,
		Armor = nil,
		Relic = nil,
	},
	MaxUnitCapacity = 50,
	MaxItemCapacity = 50,
}

local function canTriggerAction(): boolean
	local now = os.clock()
	if (now - lastActionTimestamp) < ACTION_DEBOUNCE_SECONDS then
		return false
	end
	lastActionTimestamp = now
	return true
end

local function isReducedMotion(): boolean
	local ok, val = pcall(function(): boolean
		return GuiService.ReducedMotionEnabled
	end)
	return ok and val == true
end

local function applyCorner(parent: Instance, radiusScale: number, minOffsetPx: number?): UICorner
	local corner = Instance.new("UICorner")
	if minOffsetPx ~= nil and radiusScale <= 0 then
		corner.CornerRadius = UDim.new(0, minOffsetPx)
	else
		corner.CornerRadius = UDim.new(radiusScale, 0)
	end
	corner.Parent = parent
	return corner
end

local function applyBorderStroke(parent: Instance, thickness: number, color: Color3?): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.Name = "Outline"
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.LineJoinMode = Enum.LineJoinMode.Round
	stroke.Thickness = thickness
	stroke.Color = color or COLOR_BLACK
	stroke.Parent = parent
	return stroke
end

local function applyStudOverlay(
	parent: Instance,
	tileX: number,
	tileY: number,
	transparency: number,
	cornerScale: number,
	zIndex: number
): ImageLabel
	local studs = Instance.new("ImageLabel")
	studs.Name = "Studs"
	studs.Size = UDim2.fromScale(1, 1)
	studs.BackgroundTransparency = 1
	studs.BorderSizePixel = 0
	studs.Image = STUD_IMAGE_ID
	studs.ScaleType = Enum.ScaleType.Tile
	studs.TileSize = UDim2.fromOffset(tileX, tileY)
	studs.ImageTransparency = transparency
	studs.ZIndex = zIndex
	studs.Active = false
	studs.Parent = parent
	applyCorner(studs, cornerScale)
	return studs
end

local function applyGradient(parent: GuiObject, top: Color3, bottom: Color3): UIGradient
	parent.BackgroundColor3 = COLOR_WHITE
	local grad = Instance.new("UIGradient")
	grad.Rotation = 90
	grad.Color = ColorSequence.new(top, bottom)
	grad.Parent = parent
	return grad
end

local function createStudLabel(
	parent: Instance,
	name: string,
	textStr: string,
	pos: UDim2,
	size: UDim2,
	anchor: Vector2,
	zIndex: number,
	textColor: Color3?,
	strokeThickness: number?,
	minText: number,
	maxText: number,
	xAlign: Enum.TextXAlignment?
): TextLabel
	local lbl = Instance.new("TextLabel")
	lbl.Name = name
	lbl.AnchorPoint = anchor
	lbl.Position = pos
	lbl.Size = size
	lbl.BackgroundTransparency = 1
	lbl.BorderSizePixel = 0
	lbl.FontFace = FONT_STUD
	lbl.Text = textStr
	lbl.TextColor3 = textColor or COLOR_WHITE
	lbl.TextScaled = true
	lbl.TextXAlignment = xAlign or Enum.TextXAlignment.Center
	lbl.TextYAlignment = Enum.TextYAlignment.Center
	lbl.ZIndex = zIndex
	lbl.Parent = parent

	local stroke = Instance.new("UIStroke")
	stroke.Name = "UIStroke"
	stroke.Color = COLOR_BLACK
	stroke.Thickness = strokeThickness or 3.7
	stroke.LineJoinMode = Enum.LineJoinMode.Bevel
	stroke.Parent = lbl

	local constraint = Instance.new("UITextSizeConstraint")
	constraint.MinTextSize = minText
	constraint.MaxTextSize = maxText
	constraint.Parent = lbl

	return lbl
end

local function bindButtonMotion(targetTrove: Trove, button: GuiButton, popScale: UIScale): ()
	targetTrove:Add(button.MouseEnter:Connect(function()
		if isReducedMotion() or not button.Active then
			return
		end
		TweenService:Create(popScale, TWEEN_HOVER, { Scale = 1.05 }):Play()
	end))

	targetTrove:Add(button.MouseLeave:Connect(function()
		if isReducedMotion() then
			popScale.Scale = 1
			return
		end
		TweenService:Create(popScale, TWEEN_HOVER, { Scale = 1.0 }):Play()
	end))

	targetTrove:Add(button.MouseButton1Down:Connect(function()
		if isReducedMotion() or not button.Active then
			return
		end
		TweenService:Create(popScale, TWEEN_PRESS, { Scale = 0.94 }):Play()
	end))

	targetTrove:Add(button.MouseButton1Up:Connect(function()
		if isReducedMotion() or not button.Active then
			popScale.Scale = 1
			return
		end
		TweenService:Create(popScale, TWEEN_RELEASE, { Scale = 1.04 }):Play()
	end))
end

local function createChunkyButton(
	parent: Instance,
	name: string,
	pos: UDim2,
	size: UDim2,
	palette: Palette3,
	cornerScale: number,
	zIndex: number,
	plainNoStuds: boolean
): (TextButton, UIGradient, UIStroke, UIScale, Frame)
	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.AnchorPoint = Vector2.new(0.5, 0.5)
	btn.Position = pos
	btn.Size = size
	btn.BackgroundColor3 = palette.Lip
	btn.BorderSizePixel = 0
	btn.AutoButtonColor = false
	btn.Text = ""
	btn.ZIndex = zIndex
	btn.Parent = parent

	applyCorner(btn, cornerScale)
	local outline = applyBorderStroke(btn, 3.8, COLOR_BLACK)

	local popScale = Instance.new("UIScale")
	popScale.Name = "Pop"
	popScale.Scale = 1
	popScale.Parent = btn

	local face = Instance.new("Frame")
	face.Name = "Face"
	face.Position = UDim2.fromScale(0, 0)
	face.Size = UDim2.fromScale(1, 0.89)
	face.BorderSizePixel = 0
	face.ZIndex = zIndex + 1
	face.Active = false
	face.Parent = btn

	applyCorner(face, cornerScale)
	local grad = applyGradient(face, palette.Top, palette.Bottom)

	if not plainNoStuds then
		applyStudOverlay(face, 48, 48, 0.60, cornerScale, zIndex + 1)
	end

	return btn, grad, outline, popScale, face
end

local function findOwnedUnit(instanceId: string?): OwnedUnit?
	if instanceId == nil or instanceId == "" then
		return nil
	end
	for _, unit in snapshot.Units do
		if unit.InstanceId == instanceId then
			return unit
		end
	end
	return nil
end

local function findOwnedItem(instanceId: string?): OwnedItem?
	if instanceId == nil or instanceId == "" then
		return nil
	end
	for _, item in snapshot.Items do
		if item.InstanceId == instanceId then
			return item
		end
	end
	return nil
end

local function getUnitRarity(unitId: string): ItemRarity
	return UNIT_RARITY_MAP[unitId] or ("Rare" :: ItemRarity)
end

local function getSlotLabelFrench(slotType: ItemSlotType): string
	if slotType == "Weapon" then
		return "ARME"
	elseif slotType == "Armor" then
		return "ARMURE"
	elseif slotType == "Relic" then
		return "RELIQUE"
	end
	return "UNIVERSEL"
end

local function isItemEquippedOnAvatar(instanceId: string): boolean
	return snapshot.AvatarEquipment.Weapon == instanceId
		or snapshot.AvatarEquipment.Armor == instanceId
		or snapshot.AvatarEquipment.Relic == instanceId
end

local function computeSynergySummary(): (string, Palette3)
	local dpsCount = 0
	local tankCount = 0
	local healCount = 0
	local hasThunderUnit = false

	for _, unitInstId in snapshot.EquippedTeam do
		local owned = findOwnedUnit(unitInstId)
		if owned then
			local stats = UnitsConfig.Allies[owned.UnitId]
			if stats then
				if stats.Role == "DPS" then
					dpsCount += 1
				elseif stats.Role == "Tank" then
					tankCount += 1
				elseif stats.Role == "Heal" then
					healCount += 1
				end
			end
			if owned.UnitId == "ArcherTonnerre" then
				hasThunderUnit = true
			end
		end
	end

	local weaponOwned = findOwnedItem(snapshot.AvatarEquipment.Weapon)
	local weaponDef = if weaponOwned then ItemsConfig.Items[weaponOwned.ItemId] else nil
	local weaponPassive = if weaponDef then weaponDef.Passive else nil

	local tags: { string } = {}
	local chosenPalette = PALETTE_SLATE

	if dpsCount >= 1 and tankCount >= 1 and healCount >= 1 then
		table.insert(tags, "TRIADE PARFAITE (+ATQ/SOIN)")
		chosenPalette = PALETTE_GOLD
	else
		if dpsCount >= 2 then
			table.insert(tags, "ASSAUT (2+ DPS)")
			chosenPalette = PALETTE_RED
		end
		if tankCount >= 1 and healCount >= 1 then
			table.insert(tags, "BASTION (TANK+SOIN)")
			chosenPalette = PALETTE_LIME
		elseif tankCount >= 1 and dpsCount >= 1 then
			table.insert(tags, "AVANT-GARDE (TANK+DPS)")
			chosenPalette = PALETTE_BLUE
		end
	end

	if hasThunderUnit and weaponPassive == "Tonnerre" then
		table.insert(tags, "ORAGE")
		chosenPalette = PALETTE_GOLD
	elseif #snapshot.EquippedTeam >= 2 and weaponPassive == "Ombres" then
		table.insert(tags, "LÉGION D'OMBRE")
		if chosenPalette == PALETTE_SLATE then
			chosenPalette = PALETTE_PURPLE
		end
	end

	if #tags == 0 then
		if #snapshot.EquippedTeam > 0 then
			return string.format("SYNERGIE : SOLO (%d/%d)", #snapshot.EquippedTeam, MAX_TEAM_SLOTS), PALETTE_BLUE
		end
		return "SYNERGIE : AUCUNE (0/3)", PALETTE_SLATE
	end

	return "SYNERGIES : " .. table.concat(tags, " • "), chosenPalette
end

local function computeAvatarBonusText(): string
	local totals: StatBonuses = {
		Damage = 0,
		AttackSpeed = 0,
		MaxHP = 0,
		ShardGain = 0,
		Luck = 0,
	}
	local activePassive: string? = nil

	local equippedIds: { string? } = {
		snapshot.AvatarEquipment.Weapon,
		snapshot.AvatarEquipment.Armor,
		snapshot.AvatarEquipment.Relic,
	}

	for _, instId in equippedIds do
		local owned = findOwnedItem(instId)
		local def = if owned then ItemsConfig.Items[owned.ItemId] else nil
		if def then
			local b = def.StatBonuses
			totals.Damage = (totals.Damage or 0) + (b.Damage or 0)
			totals.AttackSpeed = (totals.AttackSpeed or 0) + (b.AttackSpeed or 0)
			totals.MaxHP = (totals.MaxHP or 0) + (b.MaxHP or 0)
			totals.ShardGain = (totals.ShardGain or 0) + (b.ShardGain or 0)
			totals.Luck = (totals.Luck or 0) + (b.Luck or 0)
			if def.Passive ~= nil then
				activePassive = def.Passive
			end
		end
	end

	local formatted = ItemsConfig.FormatStatBonuses(totals)
	if activePassive ~= nil then
		return string.format("%s • Passif %s", formatted, activePassive)
	end
	return formatted
end

-- ============================================================================
-- 3D CHARACTER CLONE + PROCEDURAL EQUIPMENT + MOTOR6D NECK/WAIST CURSOR TRACKING
-- ============================================================================

local function applyCharacterSpaceRotationToMotor(motor: Motor6D, baseC0: CFrame, charRot: CFrame): ()
	local restRotOnly = baseC0 - baseC0.Position
	motor.C0 = baseC0 * (restRotOnly:Inverse() * charRot * restRotOnly)
end

local function buildFallbackPreviewRig(): Model
	local model = Instance.new("Model")
	model.Name = "PreviewAvatarFallback"

	local function makeLimb(name: string, size: Vector3, color: Color3, anchored: boolean): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.Color = color
		p.Material = Enum.Material.SmoothPlastic
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Anchored = anchored
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Massless = not anchored
		p.Parent = model
		return p
	end

	local root = makeLimb("HumanoidRootPart", Vector3.new(2, 2, 1), Color3.fromRGB(60, 65, 85), true)
	root.Transparency = 1
	local lowerTorso = makeLimb("LowerTorso", Vector3.new(1.9, 0.8, 1.0), Color3.fromRGB(36, 42, 68), false)
	local upperTorso = makeLimb("UpperTorso", Vector3.new(2.0, 1.3, 1.0), Color3.fromRGB(52, 68, 128), false)
	local head = makeLimb("Head", Vector3.new(1.25, 1.25, 1.25), Color3.fromRGB(242, 205, 172), false)
	local rightArm = makeLimb("RightUpperArm", Vector3.new(0.85, 1.9, 0.85), Color3.fromRGB(242, 205, 172), false)
	local leftArm = makeLimb("LeftUpperArm", Vector3.new(0.85, 1.9, 0.85), Color3.fromRGB(242, 205, 172), false)
	local rightLeg = makeLimb("RightUpperLeg", Vector3.new(0.9, 1.9, 0.9), Color3.fromRGB(32, 36, 54), false)
	local leftLeg = makeLimb("LeftUpperLeg", Vector3.new(0.9, 1.9, 0.9), Color3.fromRGB(32, 36, 54), false)

	local function join(name: string, p0: BasePart, p1: BasePart, c0: CFrame, c1: CFrame): Motor6D
		local m = Instance.new("Motor6D")
		m.Name = name
		m.Part0 = p0
		m.Part1 = p1
		m.C0 = c0
		m.C1 = c1
		m.Parent = p1
		return m
	end

	join("Root", root, lowerTorso, CFrame.new(0, -0.5, 0), CFrame.identity)
	join("Waist", lowerTorso, upperTorso, CFrame.new(0, 0.4, 0), CFrame.new(0, -0.65, 0))
	join("Neck", upperTorso, head, CFrame.new(0, 0.65, 0), CFrame.new(0, -0.62, 0))
	join("RightShoulder", upperTorso, rightArm, CFrame.new(1.45, 0.45, 0), CFrame.new(0, 0.75, 0))
	join("LeftShoulder", upperTorso, leftArm, CFrame.new(-1.45, 0.45, 0), CFrame.new(0, 0.75, 0))
	join("RightHip", lowerTorso, rightLeg, CFrame.new(0.5, -0.4, 0), CFrame.new(0, 0.95, 0))
	join("LeftHip", lowerTorso, leftLeg, CFrame.new(-0.5, -0.4, 0), CFrame.new(0, 0.95, 0))

	model.PrimaryPart = root
	return model
end

local function applyBodyColorsWithoutHumanoid(rigModel: Model): ()
	local bodyColors = rigModel:FindFirstChildOfClass("BodyColors")
	if not bodyColors then
		return
	end

	for _, desc in rigModel:GetDescendants() do
		if desc:IsA("BasePart") then
			local n = desc.Name
			if n == "Head" then
				desc.Color = bodyColors.HeadColor3
			elseif n == "Torso" or n == "UpperTorso" or n == "LowerTorso" then
				desc.Color = bodyColors.TorsoColor3
			elseif string.find(n, "Left") ~= nil and (string.find(n, "Arm") ~= nil or string.find(n, "Hand") ~= nil) then
				desc.Color = bodyColors.LeftArmColor3
			elseif string.find(n, "Right") ~= nil and (string.find(n, "Arm") ~= nil or string.find(n, "Hand") ~= nil) then
				desc.Color = bodyColors.RightArmColor3
			elseif string.find(n, "Left") ~= nil and (string.find(n, "Leg") ~= nil or string.find(n, "Foot") ~= nil) then
				desc.Color = bodyColors.LeftLegColor3
			elseif string.find(n, "Right") ~= nil and (string.find(n, "Leg") ~= nil or string.find(n, "Foot") ~= nil) then
				desc.Color = bodyColors.RightLegColor3
			end
		end
	end
end

local function convertAnimationConstraintsToMotors(rigModel: Model): ()
	for _, desc in rigModel:GetDescendants() do
		if desc:IsA("AnimationConstraint") then
			local a0 = desc.Attachment0
			local a1 = desc.Attachment1
			local p0 = if a0 then a0.Parent else nil
			local p1 = if a1 then a1.Parent else nil
			if a0 and a1 and p0 and p0:IsA("BasePart") and p1 and p1:IsA("BasePart") then
				local motor = Instance.new("Motor6D")
				if p1.Name == "Head" then
					motor.Name = "Neck"
				elseif p1.Name == "UpperTorso" then
					motor.Name = "Waist"
				else
					motor.Name = desc.Name
				end
				motor.Part0 = p0
				motor.Part1 = p1
				motor.C0 = a0.CFrame
				motor.C1 = a1.CFrame
				motor.Parent = p1
			end
			desc:Destroy()
		end
	end
end

local function isHeadAccessoryType(accType: Enum.AccessoryType): boolean
	return accType == Enum.AccessoryType.Hair
		or accType == Enum.AccessoryType.Hat
		or accType == Enum.AccessoryType.Face
		or accType == Enum.AccessoryType.Eyebrow
		or accType == Enum.AccessoryType.Eyelash
		or accType == Enum.AccessoryType.Neck
end

local function findMatchingRigAttachment(
	rigModel: Model,
	accessoryRoot: Instance,
	attachmentName: string
): (BasePart?, Attachment?)
	for _, desc in rigModel:GetDescendants() do
		if desc:IsA("Attachment") and desc.Name == attachmentName and not desc:IsDescendantOf(accessoryRoot) then
			local parentPart = desc.Parent
			if parentPart and parentPart:IsA("BasePart") then
				return parentPart, desc
			end
		end
	end
	return nil, nil
end

local function bindCloneAccessories(rigModel: Model, headPart: BasePart?): ()
	for _, child in rigModel:GetChildren() do
		if not child:IsA("Accoutrement") then
			continue
		end

		local handleInst = child:FindFirstChild("Handle")
		if not handleInst or not handleInst:IsA("BasePart") then
			continue
		end
		local handle: BasePart = handleInst
		handle.Anchored = false
		handle.CanCollide = false
		handle.CanQuery = false
		handle.CanTouch = false
		handle.Massless = true

		local targetPart: BasePart? = nil
		local hadExistingJoint = false

		-- 1. Inspect existing AccessoryWeld / RigidConstraint / WeldConstraint to preserve exact Avatar offset
		for _, desc in child:GetDescendants() do
			if desc:IsA("JointInstance") then
				local p0 = desc.Part0
				local p1 = desc.Part1
				if p0 == handle and p1 and not p1:IsDescendantOf(child) then
					targetPart = p1
					hadExistingJoint = true
				elseif p1 == handle and p0 and not p0:IsDescendantOf(child) then
					targetPart = p0
					hadExistingJoint = true
				end
				if desc.Parent == handle then
					desc:Destroy()
				end
			elseif desc:IsA("RigidConstraint") then
				local a0 = desc.Attachment0
				local a1 = desc.Attachment1
				local p0 = if a0 then a0.Parent else nil
				local p1 = if a1 then a1.Parent else nil
				if p0 == handle and p1 and p1:IsA("BasePart") and not p1:IsDescendantOf(child) then
					targetPart = p1
					hadExistingJoint = true
				elseif p1 == handle and p0 and p0:IsA("BasePart") and not p0:IsDescendantOf(child) then
					targetPart = p0
					hadExistingJoint = true
				end
				desc:Destroy()
			elseif desc:IsA("WeldConstraint") then
				local p0 = desc.Part0
				local p1 = desc.Part1
				if p0 == handle and p1 and not p1:IsDescendantOf(child) then
					targetPart = p1
					hadExistingJoint = true
				elseif p1 == handle and p0 and not p0:IsDescendantOf(child) then
					targetPart = p0
					hadExistingJoint = true
				end
				if p0 == handle or p1 == handle then
					desc:Destroy()
				end
			end
		end

		-- Force Head for head/hair/hat/face accessories; resolve via Attachment if unattached
		local handleAttachment = handle:FindFirstChildOfClass("Attachment")
		if child:IsA("Accessory") and isHeadAccessoryType(child.AccessoryType) and headPart ~= nil then
			targetPart = headPart
		end

		if targetPart == nil and handleAttachment ~= nil then
			local matchedPart, matchedAtt = findMatchingRigAttachment(rigModel, child, handleAttachment.Name)
			if matchedPart ~= nil then
				targetPart = matchedPart
				if not hadExistingJoint and matchedAtt ~= nil then
					handle.CFrame = matchedPart.CFrame * matchedAtt.CFrame * handleAttachment.CFrame:Inverse()
					hadExistingJoint = true
				end
			end
		end

		if targetPart == nil then
			targetPart = headPart
		end

		if targetPart ~= nil then
			if not hadExistingJoint and handleAttachment ~= nil then
				local matchedAtt = targetPart:FindFirstChild(handleAttachment.Name)
				if matchedAtt and matchedAtt:IsA("Attachment") then
					handle.CFrame = targetPart.CFrame * matchedAtt.CFrame * handleAttachment.CFrame:Inverse()
				end
			end

			local weldConstraint = Instance.new("WeldConstraint")
			weldConstraint.Name = "PreviewAccessoryWeld"
			weldConstraint.Part0 = targetPart
			weldConstraint.Part1 = handle
			weldConstraint.Enabled = true
			weldConstraint.Parent = handle
		end

		-- Ensure any extra decorative BaseParts inside the Accessory are unanchored and welded to Handle
		for _, sub in child:GetDescendants() do
			if sub:IsA("BasePart") and sub ~= handle then
				sub.Anchored = false
				sub.CanCollide = false
				sub.CanQuery = false
				sub.CanTouch = false
				sub.Massless = true

				local subWeld = Instance.new("WeldConstraint")
				subWeld.Name = "PreviewAccessorySubWeld"
				subWeld.Part0 = handle
				subWeld.Part1 = sub
				subWeld.Enabled = true
				subWeld.Parent = sub
			end
		end
	end
end

local function createPropPart(
	parent: Instance,
	name: string,
	size: Vector3,
	color: Color3,
	material: Enum.Material,
	transparency: number?
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Color = color
	part.Material = material
	part.Transparency = transparency or 0
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Anchored = false
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Massless = true
	part.Parent = parent
	clonePropsTrove:Add(part)
	return part
end

local function weldPropToLimb(hostPart: BasePart, propPart: BasePart, offsetCFrame: CFrame): ()
	propPart.CFrame = hostPart.CFrame * offsetCFrame
	local weld = Instance.new("Weld")
	weld.Name = "PreviewEquipWeld"
	weld.Part0 = hostPart
	weld.Part1 = propPart
	weld.C0 = offsetCFrame
	weld.C1 = CFrame.identity
	weld.Parent = propPart
	clonePropsTrove:Add(weld)
end

local function refreshCloneEquipmentVisuals(): ()
	clonePropsTrove:Clean()

	local rig = activeCloneRig
	if not rig or not rig.Model.Parent then
		return
	end

	local rigModel = rig.Model
	local upperTorsoInst = rigModel:FindFirstChild("UpperTorso") or rigModel:FindFirstChild("Torso") or rig.RootPart
	local rightHandInst = rigModel:FindFirstChild("RightHand")
		or rigModel:FindFirstChild("RightLowerArm")
		or rigModel:FindFirstChild("Right Arm")
		or upperTorsoInst
	local leftShoulderInst = rigModel:FindFirstChild("LeftUpperArm")
		or rigModel:FindFirstChild("Left Arm")
		or upperTorsoInst
	local rightShoulderInst = rigModel:FindFirstChild("RightUpperArm")
		or rigModel:FindFirstChild("Right Arm")
		or upperTorsoInst

	local torsoPart: BasePart = if upperTorsoInst and upperTorsoInst:IsA("BasePart")
		then upperTorsoInst
		else rig.RootPart
	local rightHandPart: BasePart = if rightHandInst and rightHandInst:IsA("BasePart") then rightHandInst else torsoPart
	local leftArmPart: BasePart = if leftShoulderInst and leftShoulderInst:IsA("BasePart")
		then leftShoulderInst
		else torsoPart
	local rightArmPart: BasePart = if rightShoulderInst and rightShoulderInst:IsA("BasePart")
		then rightShoulderInst
		else torsoPart

	-- 1. Arme équipée sur la main droite du clone 3D
	local weaponOwned = findOwnedItem(snapshot.AvatarEquipment.Weapon)
	local weaponDef: ItemDefinition? = if weaponOwned then ItemsConfig.Items[weaponOwned.ItemId] else nil
	if weaponDef then
		local isDagger = weaponDef.Id == "ThunderDagger"
		local bladeLength = if isDagger then 2.3 else 3.6
		local handle = createPropPart(
			rigModel,
			"EquippedWeaponHilt",
			Vector3.new(0.22, 0.9, 0.22),
			Color3.fromRGB(32, 34, 48),
			Enum.Material.Metal
		)
		weldPropToLimb(
			rightHandPart,
			handle,
			CFrame.new(0, -0.35, -0.15) * CFrame.Angles(math.rad(-75), 0, 0)
		)

		local guardPart = createPropPart(
			rigModel,
			"EquippedWeaponGuard",
			Vector3.new(0.85, 0.18, 0.30),
			RARITY_BORDER_COLORS[weaponDef.Rarity],
			Enum.Material.Neon
		)
		weldPropToLimb(handle, guardPart, CFrame.new(0, 0.45, 0))

		local blade = createPropPart(
			rigModel,
			"EquippedWeaponBlade",
			Vector3.new(0.14, bladeLength, 0.36),
			weaponDef.Color,
			Enum.Material.Neon
		)
		weldPropToLimb(handle, blade, CFrame.new(0, 0.45 + (bladeLength * 0.5), 0))
	end

	-- 2. Armure équipée sur le torse et les épaules du clone 3D
	local armorOwned = findOwnedItem(snapshot.AvatarEquipment.Armor)
	local armorDef: ItemDefinition? = if armorOwned then ItemsConfig.Items[armorOwned.ItemId] else nil
	if armorDef then
		local chestPlate = createPropPart(
			rigModel,
			"EquippedArmorChest",
			Vector3.new(torsoPart.Size.X + 0.18, torsoPart.Size.Y * 0.82, torsoPart.Size.Z + 0.22),
			Color3.fromRGB(28, 24, 42),
			Enum.Material.Metal
		)
		weldPropToLimb(torsoPart, chestPlate, CFrame.new(0, 0.04, 0))

		local crest = createPropPart(
			rigModel,
			"EquippedArmorCrest",
			Vector3.new(0.65, 0.65, 0.12),
			armorDef.Color,
			Enum.Material.Neon
		)
		weldPropToLimb(
			chestPlate,
			crest,
			CFrame.new(0, 0.08, -(chestPlate.Size.Z * 0.5) - 0.03) * CFrame.Angles(0, 0, math.rad(45))
		)

		local leftPauldron = createPropPart(
			rigModel,
			"EquippedArmorLeftPauldron",
			Vector3.new(1.12, 0.55, 1.12),
			armorDef.Color,
			Enum.Material.SmoothPlastic
		)
		weldPropToLimb(leftArmPart, leftPauldron, CFrame.new(-0.08, 0.55, 0) * CFrame.Angles(0, 0, math.rad(12)))

		local rightPauldron = createPropPart(
			rigModel,
			"EquippedArmorRightPauldron",
			Vector3.new(1.12, 0.55, 1.12),
			armorDef.Color,
			Enum.Material.SmoothPlastic
		)
		weldPropToLimb(rightArmPart, rightPauldron, CFrame.new(0.08, 0.55, 0) * CFrame.Angles(0, 0, math.rad(-12)))
	end

	-- 3. Relique flottante autour de l'épaule gauche du clone 3D
	local relicOwned = findOwnedItem(snapshot.AvatarEquipment.Relic)
	local relicDef: ItemDefinition? = if relicOwned then ItemsConfig.Items[relicOwned.ItemId] else nil
	if relicDef then
		local relicCore = createPropPart(
			rigModel,
			"EquippedRelicCore",
			Vector3.new(0.68, 0.68, 0.68),
			relicDef.Color,
			Enum.Material.Neon,
			0.08
		)
		weldPropToLimb(
			torsoPart,
			relicCore,
			CFrame.new(-1.55, 0.95, -0.35) * CFrame.Angles(math.rad(35), math.rad(45), math.rad(20))
		)
	end
end

local function mountCharacterPreviewClone(viewportFrame: ViewportFrame): ()
	activeCloneRig = nil
	clonePropsTrove:Clean()

	for _, child in viewportFrame:GetChildren() do
		if child:IsA("WorldModel") or child:IsA("Camera") then
			child:Destroy()
		end
	end

	local worldModel = Instance.new("WorldModel")
	worldModel.Name = "PreviewWorldModel"
	worldModel.Parent = viewportFrame
	openSessionTrove:Add(worldModel)

	local camera = Instance.new("Camera")
	camera.Name = "PreviewCamera"
	camera.FieldOfView = 36
	camera.Parent = viewportFrame
	viewportFrame.CurrentCamera = camera
	openSessionTrove:Add(camera)

	local clonedModel: Model? = nil
	local liveCharacter = localPlayer.Character
	if liveCharacter and liveCharacter.Parent ~= nil then
		local wasArchivable = liveCharacter.Archivable
		liveCharacter.Archivable = true
		local rawClone = liveCharacter:Clone()
		liveCharacter.Archivable = wasArchivable
		if rawClone and rawClone:IsA("Model") then
			clonedModel = rawClone
		elseif rawClone then
			rawClone:Destroy()
		end
	end

	local rigModel: Model = clonedModel or buildFallbackPreviewRig()
	rigModel.Name = "AvatarPreviewClone"
	openSessionTrove:Add(rigModel)

	applyBodyColorsWithoutHumanoid(rigModel)
	convertAnimationConstraintsToMotors(rigModel)

	local rootCandidate = rigModel:FindFirstChild("HumanoidRootPart")
		or rigModel.PrimaryPart
		or rigModel:FindFirstChild("LowerTorso")
		or rigModel:FindFirstChild("Torso")
		or rigModel:FindFirstChildWhichIsA("BasePart")

	if not rootCandidate or not rootCandidate:IsA("BasePart") then
		rigModel:Destroy()
		rigModel = buildFallbackPreviewRig()
		openSessionTrove:Add(rigModel)
		rootCandidate = rigModel:FindFirstChild("HumanoidRootPart")
	end

	if not rootCandidate or not rootCandidate:IsA("BasePart") then
		return
	end

	local rootPart: BasePart = rootCandidate
	rigModel.PrimaryPart = rootPart

	local headInst = rigModel:FindFirstChild("Head")
	local headPart: BasePart? = if headInst and headInst:IsA("BasePart") then headInst else nil

	-- 1. All BaseParts of clone & Accessories must have Anchored = false, except HumanoidRootPart (Anchored = true)
	for _, desc in rigModel:GetDescendants() do
		if desc:IsA("BasePart") then
			local isRoot = (desc == rootPart)
			desc.Anchored = isRoot
			desc.CanCollide = false
			desc.CanQuery = false
			desc.CanTouch = false
			desc.Massless = not isRoot
			desc.AssemblyLinearVelocity = Vector3.zero
			desc.AssemblyAngularVelocity = Vector3.zero
		end
	end

	-- Strip Humanoid, scripts, UI tags, sounds and physics transmitters (zero active Humanoid!)
	for _, desc in rigModel:GetDescendants() do
		if
			desc:IsA("Humanoid")
			or desc:IsA("Animator")
			or desc:IsA("AnimationController")
			or desc:IsA("BaseScript")
			or desc:IsA("ModuleScript")
			or desc:IsA("ForceField")
			or desc:IsA("BillboardGui")
			or desc:IsA("SurfaceGui")
			or desc:IsA("Sound")
			or desc:IsA("TouchTransmitter")
			or desc:IsA("Highlight")
		then
			desc:Destroy()
		end
	end

	-- Rigidly pivot whole clone at origin first, then parent into WorldModel so WeldConstraints bind inside WorldRoot
	local rootCFrame = CFrame.new(0, 0, 0)
	rigModel:PivotTo(rootCFrame)
	rigModel.Parent = worldModel

	-- 2. Bind each Accessory Handle to Head (or matched body part) with an active WeldConstraint inside WorldModel
	bindCloneAccessories(rigModel, headPart)

	-- Flush rest pose on all Motor6Ds inside WorldModel so welded limbs & Accessories align cleanly
	for _, desc in rigModel:GetDescendants() do
		if desc:IsA("Motor6D") then
			desc.Transform = CFrame.identity
			desc.C0 = desc.C0
		end
	end

	-- Locate Neck & Waist Motor6Ds (supports R15 and R6)
	local neckMotor: Motor6D? = nil
	local waistMotor: Motor6D? = nil

	for _, desc in rigModel:GetDescendants() do
		if desc:IsA("Motor6D") then
			local p1Name = if desc.Part1 then desc.Part1.Name else ""
			if desc.Name == "Neck" or p1Name == "Head" then
				neckMotor = desc
			elseif desc.Name == "Waist" or p1Name == "UpperTorso" then
				waistMotor = desc
			elseif waistMotor == nil and desc.Name == "RootJoint" then
				waistMotor = desc
			end
		end
	end

	local rigState: CloneRigState = {
		Model = rigModel,
		RootPart = rootPart,
		NeckMotor = neckMotor,
		BaseNeckC0 = if neckMotor then neckMotor.C0 else CFrame.identity,
		WaistMotor = waistMotor,
		BaseWaistC0 = if waistMotor then waistMotor.C0 else CFrame.identity,
	}

	activeCloneRig = rigState
	refreshCloneEquipmentVisuals()

	local _, extents = rigModel:GetBoundingBox()
	local height = math.clamp(extents.Y, 4.2, 7.5)
	local distance = math.max(5.6, height * 1.18)
	local focusY = 0.15
	camera.CFrame = CFrame.lookAt(Vector3.new(0, focusY + 0.25, -distance), Vector3.new(0, focusY, 0))
end

local function bindPreviewCursorTracking(viewportFrame: ViewportFrame): ()
	smoothedYaw = 0
	smoothedPitch = 0

	openSessionTrove:Add(RunService.RenderStepped:Connect(function(dt: number)
		local rig = activeCloneRig
		if not rig or not isWindowOpen or not viewportFrame.Visible then
			return
		end

		local vpSize = viewportFrame.AbsoluteSize
		if vpSize.X <= 4 or vpSize.Y <= 4 then
			return
		end

		local guiInset, _ = GuiService:GetGuiInset()
		local cursorPos = UserInputService:GetMouseLocation() - guiInset
		local vpCenter = viewportFrame.AbsolutePosition + (vpSize * 0.5)

		local normX = math.clamp((cursorPos.X - vpCenter.X) / (vpSize.X * 0.85), -1, 1)
		local normY = math.clamp((cursorPos.Y - vpCenter.Y) / (vpSize.Y * 0.85), -1, 1)

		local targetYaw = math.clamp(normX * MAX_TOTAL_YAW, -MAX_TOTAL_YAW, MAX_TOTAL_YAW)
		local targetPitch = math.clamp(-normY * MAX_TOTAL_PITCH, -MAX_TOTAL_PITCH, MAX_TOTAL_PITCH)

		if isReducedMotion() then
			smoothedYaw = targetYaw
			smoothedPitch = targetPitch
		else
			local alpha = 1 - math.exp(-TRACKING_SMOOTH_SPEED * math.clamp(dt, 0, 0.1))
			smoothedYaw = smoothedYaw + (targetYaw - smoothedYaw) * alpha
			smoothedPitch = smoothedPitch + (targetPitch - smoothedPitch) * alpha
		end

		local waistYaw = math.clamp(smoothedYaw * WAIST_YAW_SHARE, -MAX_WAIST_YAW, MAX_WAIST_YAW)
		local waistPitch = math.clamp(smoothedPitch * WAIST_PITCH_SHARE, -MAX_WAIST_PITCH, MAX_WAIST_PITCH)
		local neckYaw = math.clamp(smoothedYaw - waistYaw, -MAX_NECK_YAW, MAX_NECK_YAW)
		local neckPitch = math.clamp(smoothedPitch - waistPitch, -MAX_NECK_PITCH, MAX_NECK_PITCH)

		-- 3. Animate rotation ONLY via Waist & Neck Motor6D C0 (never via Head.CFrame directly)
		local waistMotor = rig.WaistMotor
		if waistMotor ~= nil then
			local waistRot = CFrame.fromEulerAnglesYXZ(waistPitch, waistYaw, 0)
			applyCharacterSpaceRotationToMotor(waistMotor, rig.BaseWaistC0, waistRot)
		end

		local neckMotor = rig.NeckMotor
		if neckMotor ~= nil then
			local neckRot = CFrame.fromEulerAnglesYXZ(neckPitch, neckYaw, 0)
			applyCharacterSpaceRotationToMotor(neckMotor, rig.BaseNeckC0, neckRot)
		end
	end))
end

-- ============================================================================
-- DYNAMIC STUD-UI RENDERING (LEFT SLOTS + SQUAD + SYNERGIES + RIGHT GRID)
-- ============================================================================

local refreshAllViews: () -> ()

local function clearGridTiles(scroll: ScrollingFrame): ()
	for _, child in scroll:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

local function updateEquipmentSlotWidget(widget: EquipmentSlotWidget, equippedInstanceId: string?): ()
	local owned = findOwnedItem(equippedInstanceId)
	local def: ItemDefinition? = if owned then ItemsConfig.Items[owned.ItemId] else nil

	if owned and def then
		local pal = RARITY_PALETTES[def.Rarity] or PALETTE_BLUE
		widget.Button.BackgroundColor3 = pal.Lip
		widget.FaceGradient.Color = ColorSequence.new(pal.Top, pal.Bottom)
		widget.RarityStroke.Color = RARITY_BORDER_COLORS[def.Rarity] or COLOR_GOLD
		widget.RarityStroke.Transparency = 0
		widget.BadgeLabel.Text = widget.SlotLabel
		widget.BadgeLabel.TextColor3 = COLOR_GOLD
		widget.ItemLabel.Text = def.Name
		widget.ItemLabel.TextColor3 = COLOR_WHITE
	else
		widget.Button.BackgroundColor3 = PALETTE_SLATE.Lip
		widget.FaceGradient.Color = ColorSequence.new(PALETTE_SLATE.Top, PALETTE_SLATE.Bottom)
		widget.RarityStroke.Color = Color3.fromHex("98A2C4")
		widget.RarityStroke.Transparency = 0.35
		widget.BadgeLabel.Text = widget.SlotLabel
		widget.BadgeLabel.TextColor3 = Color3.fromHex("DCE2F7")
		widget.ItemLabel.Text = "VIDE"
		widget.ItemLabel.TextColor3 = Color3.fromHex("D2D8EE")
	end
end

local function renderLeftColumn(refs: UIControllerRefs): ()
	updateEquipmentSlotWidget(refs.EquipmentSlots.Weapon, snapshot.AvatarEquipment.Weapon)
	updateEquipmentSlotWidget(refs.EquipmentSlots.Armor, snapshot.AvatarEquipment.Armor)
	updateEquipmentSlotWidget(refs.EquipmentSlots.Relic, snapshot.AvatarEquipment.Relic)

	refs.AvatarStatsLabel.Text = computeAvatarBonusText()

	local synergyText, synergyPalette = computeSynergySummary()
	refs.SynergyLabel.Text = synergyText
	refs.SynergyGradient.Color = ColorSequence.new(synergyPalette.Top, synergyPalette.Bottom)

	for slotIndex = 1, MAX_TEAM_SLOTS do
		local squadWidget = refs.SquadSlots[slotIndex]
		if not squadWidget then
			continue
		end

		local unitInstId = snapshot.EquippedTeam[slotIndex]
		local ownedUnit = findOwnedUnit(unitInstId)
		if ownedUnit then
			local stats = UnitsConfig.Allies[ownedUnit.UnitId]
			local rarity = getUnitRarity(ownedUnit.UnitId)
			local pal = RARITY_PALETTES[rarity] or PALETTE_BLUE
			local displayName = if stats then stats.Name else ownedUnit.UnitId
			local roleStr = if stats then stats.Role else "Allié"

			squadWidget.Button.BackgroundColor3 = pal.Lip
			squadWidget.FaceGradient.Color = ColorSequence.new(pal.Top, pal.Bottom)
			squadWidget.RarityStroke.Color = RARITY_BORDER_COLORS[rarity] or COLOR_GOLD
			squadWidget.RarityStroke.Transparency = 0
			squadWidget.TitleLabel.Text = displayName
			squadWidget.SubLabel.Text = string.format("#%d • %s", slotIndex, string.upper(roleStr))
			squadWidget.SubLabel.TextColor3 = COLOR_GOLD
		else
			squadWidget.Button.BackgroundColor3 = PALETTE_SLATE.Lip
			squadWidget.FaceGradient.Color = ColorSequence.new(PALETTE_SLATE.Top, PALETTE_SLATE.Bottom)
			squadWidget.RarityStroke.Color = Color3.fromHex("98A2C4")
			squadWidget.RarityStroke.Transparency = 0.4
			squadWidget.TitleLabel.Text = string.format("SLOT #%d", slotIndex)
			squadWidget.SubLabel.Text = "VIDE"
			squadWidget.SubLabel.TextColor3 = Color3.fromHex("D2D8EE")
		end
	end
end

local function createGridTile(
	parent: ScrollingFrame,
	layoutOrder: number,
	rarity: ItemRarity,
	badgeTopText: string,
	titleText: string,
	statText: string,
	isEquipped: boolean,
	actionText: string,
	actionPalette: Palette3,
	actionEnabled: boolean,
	onAction: () -> ()
): ()
	local cardPal = RARITY_PALETTES[rarity] or PALETTE_BLUE
	local rarityBorderColor = RARITY_BORDER_COLORS[rarity] or COLOR_GOLD

	local tileShell = Instance.new("Frame")
	tileShell.Name = string.format("Tile_%d", layoutOrder)
	tileShell.LayoutOrder = layoutOrder
	tileShell.BackgroundColor3 = cardPal.Lip
	tileShell.BorderSizePixel = 0
	tileShell.ZIndex = 24
	tileShell.Parent = parent

	applyCorner(tileShell, 0.10)
	applyBorderStroke(tileShell, 3.6, COLOR_BLACK)

	local face = Instance.new("Frame")
	face.Name = "RarityFace"
	face.Position = UDim2.fromScale(0.03, 0.025)
	face.Size = UDim2.fromScale(0.94, 0.91)
	face.BorderSizePixel = 0
	face.ZIndex = 25
	face.Parent = tileShell

	applyCorner(face, 0.09)
	applyGradient(face, cardPal.Top, cardPal.Bottom)
	local rarityStroke = applyBorderStroke(face, 3.0, rarityBorderColor)
	rarityStroke.Name = "RarityBorder"
	applyStudOverlay(face, 48, 48, 0.68, 0.09, 25)

	createStudLabel(
		face,
		"RarityTag",
		RARITY_LABELS_FR[rarity] or "RARE",
		UDim2.fromScale(0.06, 0.11),
		UDim2.fromScale(0.64, 0.14),
		Vector2.new(0, 0.5),
		27,
		COLOR_WHITE,
		2.8,
		9,
		15,
		Enum.TextXAlignment.Left
	)

	if isEquipped then
		local eqBadge = Instance.new("Frame")
		eqBadge.Name = "EquippedBadge"
		eqBadge.AnchorPoint = Vector2.new(1, 0)
		eqBadge.Position = UDim2.fromScale(0.96, 0.03)
		eqBadge.Size = UDim2.fromScale(0.24, 0.18)
		eqBadge.BorderSizePixel = 0
		eqBadge.ZIndex = 28
		eqBadge.Parent = face
		applyCorner(eqBadge, 0.25)
		applyGradient(eqBadge, PALETTE_LIME.Top, PALETTE_LIME.Bottom)
		applyBorderStroke(eqBadge, 2.5, COLOR_BLACK)

		local eqAspect = Instance.new("UIAspectRatioConstraint")
		eqAspect.AspectRatio = 1.15
		eqAspect.Parent = eqBadge

		createStudLabel(
			eqBadge,
			"ELabel",
			"E",
			UDim2.fromScale(0.5, 0.5),
			UDim2.fromScale(0.85, 0.85),
			Vector2.new(0.5, 0.5),
			29,
			COLOR_WHITE,
			2.6,
			9,
			15
		)
	end

	local roleChip = Instance.new("Frame")
	roleChip.Name = "TypeChip"
	roleChip.AnchorPoint = Vector2.new(0.5, 0.5)
	roleChip.Position = UDim2.fromScale(0.5, 0.30)
	roleChip.Size = UDim2.fromScale(0.84, 0.16)
	roleChip.BackgroundColor3 = Color3.fromHex("16192B")
	roleChip.BackgroundTransparency = 0.22
	roleChip.BorderSizePixel = 0
	roleChip.ZIndex = 26
	roleChip.Parent = face
	applyCorner(roleChip, 0.35)
	applyBorderStroke(roleChip, 2.0, COLOR_BLACK)

	createStudLabel(
		roleChip,
		"ChipText",
		badgeTopText,
		UDim2.fromScale(0.5, 0.5),
		UDim2.fromScale(0.90, 0.86),
		Vector2.new(0.5, 0.5),
		27,
		COLOR_GOLD,
		2.5,
		9,
		14
	)

	createStudLabel(
		face,
		"ItemTitle",
		titleText,
		UDim2.fromScale(0.5, 0.50),
		UDim2.fromScale(0.90, 0.18),
		Vector2.new(0.5, 0.5),
		27,
		COLOR_WHITE,
		3.2,
		10,
		18
	)

	createStudLabel(
		face,
		"StatLine",
		statText,
		UDim2.fromScale(0.5, 0.66),
		UDim2.fromScale(0.90, 0.13),
		Vector2.new(0.5, 0.5),
		27,
		Color3.fromHex("FFF5B8"),
		2.6,
		9,
		14
	)

	local actionBtn, _, _, popScale, _ = createChunkyButton(
		face,
		"ActionButton",
		UDim2.fromScale(0.5, 0.85),
		UDim2.fromScale(0.88, 0.22),
		actionPalette,
		0.24,
		28,
		not actionEnabled
	)
	actionBtn.Active = actionEnabled

	createStudLabel(
		actionBtn,
		"ActionLabel",
		actionText,
		UDim2.fromScale(0.5, 0.45),
		UDim2.fromScale(0.90, 0.80),
		Vector2.new(0.5, 0.5),
		30,
		COLOR_WHITE,
		3.0,
		9,
		16
	)

	bindButtonMotion(gridRenderTrove, actionBtn, popScale)
	if actionEnabled then
		gridRenderTrove:Add(actionBtn.Activated:Connect(onAction))
	end
end

local function renderRightColumn(refs: UIControllerRefs): ()
	gridRenderTrove:Clean()
	clearGridTiles(refs.GridScroll)

	local isAllies = activeTab == "Allies"

	refs.AlliesTab.Label.Text = string.format("ALLIÉS (%d/%d)", #snapshot.Units, snapshot.MaxUnitCapacity)
	refs.EquipmentTab.Label.Text = string.format("ÉQUIPEMENT (%d/%d)", #snapshot.Items, snapshot.MaxItemCapacity)

	local alliesPal = if isAllies then PALETTE_BLUE else PALETTE_SLATE
	refs.AlliesTab.Button.BackgroundColor3 = alliesPal.Lip
	refs.AlliesTab.FaceGradient.Color = ColorSequence.new(alliesPal.Top, alliesPal.Bottom)
	refs.AlliesTab.OutlineStroke.Color = if isAllies then COLOR_GOLD else COLOR_BLACK
	refs.AlliesTab.OutlineStroke.Thickness = if isAllies then 4.6 else 3.6

	local equipPal = if not isAllies then PALETTE_PURPLE else PALETTE_SLATE
	refs.EquipmentTab.Button.BackgroundColor3 = equipPal.Lip
	refs.EquipmentTab.FaceGradient.Color = ColorSequence.new(equipPal.Top, equipPal.Bottom)
	refs.EquipmentTab.OutlineStroke.Color = if not isAllies then COLOR_GOLD else COLOR_BLACK
	refs.EquipmentTab.OutlineStroke.Thickness = if not isAllies then 4.6 else 3.6

	local remotes = Remotes.Get()

	if isAllies then
		for idx, ownedUnit in snapshot.Units do
			local stats = UnitsConfig.Allies[ownedUnit.UnitId]
			local displayName = if stats then stats.Name else ownedUnit.UnitId
			local roleStr = if stats then stats.Role else "Allié"
			local baseDmg = if stats then stats.Damage else 0
			local rarity = getUnitRarity(ownedUnit.UnitId)
			local teamSlot = table.find(snapshot.EquippedTeam, ownedUnit.InstanceId)
			local inTeam = teamSlot ~= nil
			local teamFull = (#snapshot.EquippedTeam >= MAX_TEAM_SLOTS) and not inTeam

			local actionText = if inTeam
				then "DÉSÉQUIPER"
				elseif teamFull then "PLEIN (3/3)"
				else "ÉQUIPER"
			local actionPal = if inTeam
				then PALETTE_RED
				elseif teamFull then PALETTE_SLATE
				else PALETTE_LIME

			local capturedUnitId = ownedUnit.InstanceId
			local order = if teamSlot ~= nil then teamSlot else (100 + idx)

			createGridTile(
				refs.GridScroll,
				order,
				rarity,
				string.format("%s • NIV.%d", string.upper(roleStr), ownedUnit.Level),
				displayName,
				string.format("ATQ %d", baseDmg),
				inTeam,
				actionText,
				actionPal,
				not teamFull,
				function()
					if not canTriggerAction() then
						return
					end
					if inTeam then
						remotes.UnequipUnit:FireServer(capturedUnitId)
					else
						remotes.EquipUnit:FireServer(capturedUnitId)
					end
				end
			)
		end
	else
		for idx, ownedItem in snapshot.Items do
			local def = ItemsConfig.Items[ownedItem.ItemId]
			if not def then
				continue
			end

			local onAvatar = isItemEquippedOnAvatar(ownedItem.InstanceId)
			local actionText = if onAvatar then "DÉSÉQUIPER" else "ÉQUIPER"
			local actionPal = if onAvatar then PALETTE_RED else PALETTE_LIME
			local capturedItemId = ownedItem.InstanceId
			local order = if onAvatar then idx else (100 + idx)

			createGridTile(
				refs.GridScroll,
				order,
				def.Rarity,
				getSlotLabelFrench(def.SlotType),
				def.Name,
				ItemsConfig.FormatStatBonuses(def.StatBonuses),
				onAvatar,
				actionText,
				actionPal,
				true,
				function()
					if not canTriggerAction() then
						return
					end
					if onAvatar then
						remotes.UnequipItemFromAvatar:FireServer(capturedItemId)
					else
						remotes.EquipItemToAvatar:FireServer(capturedItemId)
					end
				end
			)
		end
	end
end

refreshAllViews = function(): ()
	local refs = uiRefs
	if not refs then
		return
	end

	renderLeftColumn(refs)
	if isWindowOpen then
		renderRightColumn(refs)
		refreshCloneEquipmentVisuals()
	end
end

-- ============================================================================
-- OPEN / CLOSE LIFECYCLE WITH DETERMINISTIC TROVE CLEANUP
-- ============================================================================

local function updateResponsiveFit(): ()
	local refs = uiRefs
	if not refs then
		return
	end
	local cam = Workspace.CurrentCamera
	local vp = if cam then cam.ViewportSize else Vector2.new(1280, 720)
	local shortSide = math.min(vp.X, vp.Y)
	-- WindowRoot uses UDim2.fromScale + UIAspectRatioConstraint; FitScale enforces clean touch floor clamp
	local scale = if shortSide < 460 then 0.94 else 1.0
	refs.FitScale.Scale = scale
end

local function closeWindow(): ()
	local refs = uiRefs
	if not refs or not isWindowOpen then
		return
	end

	isWindowOpen = false
	GuiService.SelectedObject = nil

	-- Deterministic cleanup via Trove: disconnects RenderStepped AND destroys 3D clone + WorldModel + Camera
	activeCloneRig = nil
	openSessionTrove:Clean()
	gridRenderTrove:Clean()
	motionTrove:Clean()

	if isReducedMotion() then
		refs.WindowRoot.Visible = false
		refs.DimmerFrame.Visible = false
		refs.PopScale.Scale = 1
		return
	end

	local dimOut = TweenService:Create(refs.DimmerFrame, TWEEN_DIM_OUT, { BackgroundTransparency = 1 })
	local popOut = TweenService:Create(refs.PopScale, TWEEN_CLOSE, { Scale = 0.90 })
	dimOut:Play()
	popOut:Play()

	motionTrove:Add(popOut.Completed:Connect(function(playbackState: Enum.PlaybackState)
		if playbackState == Enum.PlaybackState.Completed and not isWindowOpen then
			refs.WindowRoot.Visible = false
			refs.DimmerFrame.Visible = false
		end
	end))
end

local function openWindow(): ()
	local refs = uiRefs
	if not refs or isWindowOpen then
		return
	end

	isWindowOpen = true
	openSessionTrove:Clean()
	motionTrove:Clean()

	refs.DimmerFrame.Visible = true
	refs.WindowRoot.Visible = true

	mountCharacterPreviewClone(refs.ViewportFrame)
	bindPreviewCursorTracking(refs.ViewportFrame)

	openSessionTrove:Add(localPlayer.CharacterAdded:Connect(function()
		openSessionTrove:Add(task.delay(0.25, function()
			local currentRefs = uiRefs
			if isWindowOpen and currentRefs ~= nil then
				mountCharacterPreviewClone(currentRefs.ViewportFrame)
			end
		end))
	end))

	refreshAllViews()

	if UserInputService.GamepadEnabled then
		GuiService.SelectedObject = refs.AlliesTab.Button
	end

	if isReducedMotion() then
		refs.DimmerFrame.BackgroundTransparency = 0.45
		refs.PopScale.Scale = 1
	else
		refs.DimmerFrame.BackgroundTransparency = 1
		refs.PopScale.Scale = 0.86
		TweenService:Create(refs.DimmerFrame, TWEEN_DIM_IN, { BackgroundTransparency = 0.45 }):Play()
		TweenService:Create(refs.PopScale, TWEEN_OPEN, { Scale = 1.0 }):Play()
	end
end

local function toggleWindow(): ()
	if isWindowOpen then
		closeWindow()
	else
		openWindow()
	end
end

-- ============================================================================
-- PROCEDURAL STUD-UI CONSTRUCTION (100% UDim2.fromScale + UIAspectRatioConstraint)
-- ============================================================================

local function buildEquipmentSlot(
	parent: Instance,
	slotKey: AvatarSlotKey,
	slotLabel: string,
	pos: UDim2
): EquipmentSlotWidget
	local btn, grad, _, popScale, face = createChunkyButton(
		parent,
		"EquipSlot_" .. slotKey,
		pos,
		UDim2.fromScale(0.22, 0.30),
		PALETTE_SLATE,
		0.16,
		15,
		false
	)

	local aspect = Instance.new("UIAspectRatioConstraint")
	aspect.AspectRatio = 1.0
	aspect.Parent = btn

	local rarityFrame = Instance.new("Frame")
	rarityFrame.Name = "RarityInner"
	rarityFrame.AnchorPoint = Vector2.new(0.5, 0.5)
	rarityFrame.Position = UDim2.fromScale(0.5, 0.5)
	rarityFrame.Size = UDim2.fromScale(0.90, 0.88)
	rarityFrame.BackgroundTransparency = 1
	rarityFrame.ZIndex = 17
	rarityFrame.Active = false
	rarityFrame.Parent = face
	applyCorner(rarityFrame, 0.14)
	local rarityStroke = applyBorderStroke(rarityFrame, 2.6, COLOR_GOLD)
	rarityStroke.Name = "RarityBorder"

	local badgeLbl = createStudLabel(
		face,
		"SlotBadge",
		slotLabel,
		UDim2.fromScale(0.5, 0.24),
		UDim2.fromScale(0.88, 0.24),
		Vector2.new(0.5, 0.5),
		18,
		COLOR_GOLD,
		2.6,
		8,
		13
	)

	local itemLbl = createStudLabel(
		face,
		"ItemName",
		"VIDE",
		UDim2.fromScale(0.5, 0.63),
		UDim2.fromScale(0.88, 0.44),
		Vector2.new(0.5, 0.5),
		18,
		COLOR_WHITE,
		2.8,
		8,
		13
	)

	return {
		SlotKey = slotKey,
		SlotLabel = slotLabel,
		Button = btn,
		FaceGradient = grad,
		RarityStroke = rarityStroke,
		BadgeLabel = badgeLbl,
		ItemLabel = itemLbl,
		PopScale = popScale,
	}
end

local function buildSquadSlot(parent: Instance, slotIndex: number, posX: number): SquadSlotWidget
	local btn, grad, _, popScale, face = createChunkyButton(
		parent,
		string.format("SquadSlot_%d", slotIndex),
		UDim2.fromScale(posX, 0.5),
		UDim2.fromScale(0.31, 0.94),
		PALETTE_SLATE,
		0.16,
		15,
		false
	)

	local aspect = Instance.new("UIAspectRatioConstraint")
	aspect.AspectRatio = 1.18
	aspect.Parent = btn

	local rarityFrame = Instance.new("Frame")
	rarityFrame.Name = "RarityInner"
	rarityFrame.AnchorPoint = Vector2.new(0.5, 0.5)
	rarityFrame.Position = UDim2.fromScale(0.5, 0.5)
	rarityFrame.Size = UDim2.fromScale(0.92, 0.88)
	rarityFrame.BackgroundTransparency = 1
	rarityFrame.ZIndex = 17
	rarityFrame.Active = false
	rarityFrame.Parent = face
	applyCorner(rarityFrame, 0.14)
	local rarityStroke = applyBorderStroke(rarityFrame, 2.5, COLOR_GOLD)
	rarityStroke.Name = "RarityBorder"

	local subLbl = createStudLabel(
		face,
		"RoleSubLabel",
		string.format("#%d • VIDE", slotIndex),
		UDim2.fromScale(0.5, 0.25),
		UDim2.fromScale(0.88, 0.25),
		Vector2.new(0.5, 0.5),
		18,
		COLOR_GOLD,
		2.5,
		8,
		12
	)

	local titleLbl = createStudLabel(
		face,
		"UnitNameLabel",
		string.format("SLOT #%d", slotIndex),
		UDim2.fromScale(0.5, 0.64),
		UDim2.fromScale(0.88, 0.38),
		Vector2.new(0.5, 0.5),
		18,
		COLOR_WHITE,
		2.8,
		9,
		14
	)

	return {
		SlotIndex = slotIndex,
		Button = btn,
		FaceGradient = grad,
		RarityStroke = rarityStroke,
		TitleLabel = titleLbl,
		SubLabel = subLbl,
		PopScale = popScale,
	}
end

local function buildTabButton(parent: Instance, name: string, caption: string, posX: number): TabButtonWidget
	local btn, grad, outline, popScale, face = createChunkyButton(
		parent,
		name,
		UDim2.fromScale(posX, 0.5),
		UDim2.fromScale(0.45, 0.90),
		PALETTE_BLUE,
		0.22,
		16,
		false
	)

	local lbl = createStudLabel(
		face,
		"TabCaption",
		caption,
		UDim2.fromScale(0.5, 0.5),
		UDim2.fromScale(0.90, 0.72),
		Vector2.new(0.5, 0.5),
		18,
		COLOR_WHITE,
		3.2,
		10,
		18
	)

	return {
		Button = btn,
		OutlineStroke = outline,
		FaceGradient = grad,
		Label = lbl,
		PopScale = popScale,
	}
end

local function createStudInventoryUi(playerGui: PlayerGui): UIControllerRefs
	-- Layer 1: Edge-to-edge Dimmer (ScreenInsets.None per LihFolk UI Spec)
	local backdropGui = Instance.new("ScreenGui")
	backdropGui.Name = "StudInventoryBackdropGui"
	backdropGui.ResetOnSpawn = false
	backdropGui.ScreenInsets = Enum.ScreenInsets.None
	backdropGui.SafeAreaCompatibility = Enum.SafeAreaCompatibility.None
	backdropGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	backdropGui.DisplayOrder = 38

	local dimmerFrame = Instance.new("Frame")
	dimmerFrame.Name = "ModalDimmer"
	dimmerFrame.Size = UDim2.fromScale(1, 1)
	dimmerFrame.BackgroundColor3 = COLOR_BACKDROP
	dimmerFrame.BackgroundTransparency = 1
	dimmerFrame.BorderSizePixel = 0
	dimmerFrame.Active = false
	dimmerFrame.Visible = false
	dimmerFrame.Parent = backdropGui

	backdropGui.Parent = playerGui
	controllerTrove:Add(backdropGui)

	-- Layer 2: Safe-Area Interactive Stud-UI (CoreUISafeInsets)
	local mainGui = Instance.new("ScreenGui")
	mainGui.Name = "StudInventoryMainGui"
	mainGui.ResetOnSpawn = false
	mainGui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	mainGui.SafeAreaCompatibility = Enum.SafeAreaCompatibility.None
	mainGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	mainGui.DisplayOrder = 39

	-- Left-rail Stud-UI HUD Square Button (Folk Stud UI signature rail)
	local hudBtn, _, _, hudPop, hudFace = createChunkyButton(
		mainGui,
		"StudInventoryLauncher",
		UDim2.fromScale(0.052, 0.50),
		UDim2.fromScale(0.072, 0.125),
		PALETTE_PURPLE,
		0.18,
		5,
		false
	)
	local hudAspect = Instance.new("UIAspectRatioConstraint")
	hudAspect.AspectRatio = 1.0
	hudAspect.Parent = hudBtn

	createStudLabel(
		hudFace,
		"Glyph",
		"⚔️",
		UDim2.fromScale(0.5, 0.36),
		UDim2.fromScale(0.76, 0.46),
		Vector2.new(0.5, 0.5),
		7,
		COLOR_WHITE,
		2.8,
		14,
		28
	)

	createStudLabel(
		hudFace,
		"Caption",
		"SAC [B]",
		UDim2.fromScale(0.5, 0.78),
		UDim2.fromScale(0.90, 0.28),
		Vector2.new(0.5, 0.5),
		7,
		COLOR_WHITE,
		3.0,
		10,
		16
	)

	bindButtonMotion(controllerTrove, hudBtn, hudPop)

	-- Root Window Slot (holds Fit UIScale + UIAspectRatioConstraint)
	local windowRoot = Instance.new("Frame")
	windowRoot.Name = "InventoryWindowRoot"
	windowRoot.AnchorPoint = Vector2.new(0.5, 0.5)
	windowRoot.Position = UDim2.fromScale(0.5, 0.52)
	windowRoot.Size = UDim2.fromScale(0.86, 0.83)
	windowRoot.BackgroundTransparency = 1
	windowRoot.Visible = false
	windowRoot.ZIndex = 10
	windowRoot.Parent = mainGui

	local winAspect = Instance.new("UIAspectRatioConstraint")
	winAspect.AspectRatio = 1.54
	winAspect.AspectType = Enum.AspectType.FitWithinMaxSize
	winAspect.DominantAxis = Enum.DominantAxis.Width
	winAspect.Parent = windowRoot

	local fitScale = Instance.new("UIScale")
	fitScale.Name = "Fit"
	fitScale.Scale = 1
	fitScale.Parent = windowRoot

	-- Stage (holds Pop UIScale separately from Fit per Folk Stud UI rule)
	local windowStage = Instance.new("Frame")
	windowStage.Name = "Stage"
	windowStage.AnchorPoint = Vector2.new(0.5, 0.5)
	windowStage.Position = UDim2.fromScale(0.5, 0.5)
	windowStage.Size = UDim2.fromScale(1, 1)
	windowStage.BackgroundTransparency = 1
	windowStage.ZIndex = 10
	windowStage.Parent = windowRoot

	local popScale = Instance.new("UIScale")
	popScale.Name = "Pop"
	popScale.Scale = 1
	popScale.Parent = windowStage

	-- Hard drop shadow under sheet
	local windowShadow = Instance.new("Frame")
	windowShadow.Name = "WindowShadow"
	windowShadow.Position = UDim2.fromScale(0.006, 0.014)
	windowShadow.Size = UDim2.fromScale(1, 1)
	windowShadow.BackgroundColor3 = COLOR_BLACK
	windowShadow.BackgroundTransparency = 0.52
	windowShadow.BorderSizePixel = 0
	windowShadow.ZIndex = 10
	windowShadow.Parent = windowStage
	applyCorner(windowShadow, 0.032)

	-- Main White Studded Sheet (no title bar!)
	local sheet = Instance.new("Frame")
	sheet.Name = "StudSheet"
	sheet.Size = UDim2.fromScale(1, 1)
	sheet.BackgroundColor3 = COLOR_WHITE
	sheet.BorderSizePixel = 0
	sheet.ZIndex = 11
	sheet.Parent = windowStage
	applyCorner(sheet, 0.03)
	applyBorderStroke(sheet, 4.2, COLOR_BLACK)
	applyStudOverlay(sheet, 50, 46, 0.80, 0.03, 11)

	-- Overhanging Top-Left Sticker Emblem + Border Title (Folk Stud UI signature)
	local cornerBadge = Instance.new("Frame")
	cornerBadge.Name = "CornerSticker"
	cornerBadge.AnchorPoint = Vector2.new(0.5, 0.5)
	cornerBadge.Position = UDim2.fromScale(0.035, 0.005)
	cornerBadge.Size = UDim2.fromScale(0.068, 0.105)
	cornerBadge.Rotation = -8
	cornerBadge.BorderSizePixel = 0
	cornerBadge.ZIndex = 32
	cornerBadge.Parent = windowStage
	applyCorner(cornerBadge, 0.25)
	applyGradient(cornerBadge, PALETTE_GOLD.Top, PALETTE_GOLD.Bottom)
	applyBorderStroke(cornerBadge, 3.6, COLOR_BLACK)

	local badgeAspect = Instance.new("UIAspectRatioConstraint")
	badgeAspect.AspectRatio = 1.0
	badgeAspect.Parent = cornerBadge

	createStudLabel(
		cornerBadge,
		"IconGlyph",
		"⚔️",
		UDim2.fromScale(0.5, 0.5),
		UDim2.fromScale(0.82, 0.82),
		Vector2.new(0.5, 0.5),
		33,
		COLOR_WHITE,
		3.0,
		14,
		32
	)

	createStudLabel(
		windowStage,
		"WindowBorderTitle",
		"INVENTAIRE & ESCOUADE",
		UDim2.fromScale(0.08, 0.0),
		UDim2.fromScale(0.56, 0.085),
		Vector2.new(0, 0.5),
		33,
		COLOR_WHITE,
		3.7,
		14,
		36,
		Enum.TextXAlignment.Left
	)

	-- Overhanging Top-Right Close Button (Plain red, NO studs on the X!)
	local closeBtn, _, _, closePop, closeFace = createChunkyButton(
		windowStage,
		"CloseButton",
		UDim2.fromScale(0.985, 0.01),
		UDim2.fromScale(0.072, 0.112),
		PALETTE_RED,
		0.22,
		34,
		true
	)
	local closeAspect = Instance.new("UIAspectRatioConstraint")
	closeAspect.AspectRatio = 0.95
	closeAspect.Parent = closeBtn

	createStudLabel(
		closeFace,
		"XLabel",
		"X",
		UDim2.fromScale(0.5, 0.5),
		UDim2.fromScale(0.80, 0.84),
		Vector2.new(0.5, 0.5),
		36,
		COLOR_WHITE,
		3.7,
		14,
		36
	)
	bindButtonMotion(controllerTrove, closeBtn, closePop)

	-- ========================================================================
	-- 1. COLONNE GAUCHE (Aperçu Minecraft 3D + Équipement + Escouade & Synergies)
	-- ========================================================================
	local leftCol = Instance.new("Frame")
	leftCol.Name = "LeftColumn"
	leftCol.Position = UDim2.fromScale(0.025, 0.075)
	leftCol.Size = UDim2.fromScale(0.44, 0.89)
	leftCol.BackgroundTransparency = 1
	leftCol.ZIndex = 12
	leftCol.Parent = sheet

	-- Preview Stage (Central ViewportFrame + Square Equipment Slots around it)
	local previewCard = Instance.new("Frame")
	previewCard.Name = "CharacterPreviewSection"
	previewCard.Position = UDim2.fromScale(0, 0)
	previewCard.Size = UDim2.fromScale(1, 0.66)
	previewCard.BackgroundColor3 = Color3.fromHex("EEF1FA")
	previewCard.BorderSizePixel = 0
	previewCard.ZIndex = 13
	previewCard.Parent = leftCol
	applyCorner(previewCard, 0.045)
	applyBorderStroke(previewCard, 3.6, COLOR_BLACK)
	applyStudOverlay(previewCard, 48, 48, 0.78, 0.045, 13)

	-- Central Minecraft-style ViewportFrame Holder
	local vpHolder = Instance.new("Frame")
	vpHolder.Name = "ViewportHolder"
	vpHolder.AnchorPoint = Vector2.new(0.5, 0.46)
	vpHolder.Position = UDim2.fromScale(0.50, 0.45)
	vpHolder.Size = UDim2.fromScale(0.46, 0.80)
	vpHolder.BorderSizePixel = 0
	vpHolder.ZIndex = 14
	vpHolder.Parent = previewCard
	applyCorner(vpHolder, 0.06)
	applyGradient(vpHolder, Color3.fromHex("2D2852"), Color3.fromHex("16122B"))
	applyBorderStroke(vpHolder, 3.6, COLOR_BLACK)

	local vpAspect = Instance.new("UIAspectRatioConstraint")
	vpAspect.AspectRatio = 0.74
	vpAspect.Parent = vpHolder

	local viewportFrame = Instance.new("ViewportFrame")
	viewportFrame.Name = "CharacterViewport"
	viewportFrame.Size = UDim2.fromScale(1, 1)
	viewportFrame.BackgroundTransparency = 1
	viewportFrame.Ambient = Color3.fromRGB(190, 196, 220)
	viewportFrame.LightColor = Color3.fromRGB(255, 250, 238)
	viewportFrame.LightDirection = Vector3.new(-0.8, -1.1, 1.0)
	viewportFrame.ZIndex = 15
	viewportFrame.Parent = vpHolder
	applyCorner(viewportFrame, 0.06)

	-- Avatar Stat Bonus Strip under ViewportFrame
	local statsPlate = Instance.new("Frame")
	statsPlate.Name = "AvatarBonusPlate"
	statsPlate.AnchorPoint = Vector2.new(0.5, 1)
	statsPlate.Position = UDim2.fromScale(0.5, 0.97)
	statsPlate.Size = UDim2.fromScale(0.94, 0.11)
	statsPlate.BackgroundColor3 = Color3.fromHex("1E1B38")
	statsPlate.BorderSizePixel = 0
	statsPlate.ZIndex = 15
	statsPlate.Parent = previewCard
	applyCorner(statsPlate, 0.32)
	applyBorderStroke(statsPlate, 2.6, COLOR_BLACK)

	local avatarStatsLabel = createStudLabel(
		statsPlate,
		"BonusText",
		"Aucun bonus",
		UDim2.fromScale(0.5, 0.5),
		UDim2.fromScale(0.94, 0.84),
		Vector2.new(0.5, 0.5),
		16,
		Color3.fromHex("7BF5A6"),
		2.6,
		8,
		14
	)

	-- 3 Square Equipment Slots around the central ViewportFrame (Arme / Armure / Relique)
	local weaponSlot = buildEquipmentSlot(previewCard, "Weapon", "ARME", UDim2.fromScale(0.13, 0.45))
	local armorSlot = buildEquipmentSlot(previewCard, "Armor", "ARMURE", UDim2.fromScale(0.87, 0.27))
	local relicSlot = buildEquipmentSlot(previewCard, "Relic", "RELIQUE", UDim2.fromScale(0.87, 0.65))

	bindButtonMotion(controllerTrove, weaponSlot.Button, weaponSlot.PopScale)
	bindButtonMotion(controllerTrove, armorSlot.Button, armorSlot.PopScale)
	bindButtonMotion(controllerTrove, relicSlot.Button, relicSlot.PopScale)

	-- Bottom-Left Section: Active Synergies Badge + 3 Active Squad Slots (EquippedTeam)
	local squadSection = Instance.new("Frame")
	squadSection.Name = "ActiveSquadSection"
	squadSection.Position = UDim2.fromScale(0, 0.69)
	squadSection.Size = UDim2.fromScale(1, 0.31)
	squadSection.BackgroundTransparency = 1
	squadSection.ZIndex = 13
	squadSection.Parent = leftCol

	local synergyPlate = Instance.new("Frame")
	synergyPlate.Name = "SynergyBadge"
	synergyPlate.Position = UDim2.fromScale(0, 0)
	synergyPlate.Size = UDim2.fromScale(1, 0.28)
	synergyPlate.BorderSizePixel = 0
	synergyPlate.ZIndex = 14
	synergyPlate.Parent = squadSection
	applyCorner(synergyPlate, 0.30)
	local synergyGradient = applyGradient(synergyPlate, PALETTE_BLUE.Top, PALETTE_BLUE.Bottom)
	applyBorderStroke(synergyPlate, 3.2, COLOR_BLACK)

	local synergyLabel = createStudLabel(
		synergyPlate,
		"SynergyText",
		"SYNERGIE : AUCUNE (0/3)",
		UDim2.fromScale(0.5, 0.5),
		UDim2.fromScale(0.94, 0.82),
		Vector2.new(0.5, 0.5),
		15,
		COLOR_WHITE,
		2.8,
		9,
		15
	)

	local squadSlotsHolder = Instance.new("Frame")
	squadSlotsHolder.Name = "EquippedTeamRow"
	squadSlotsHolder.Position = UDim2.fromScale(0, 0.33)
	squadSlotsHolder.Size = UDim2.fromScale(1, 0.67)
	squadSlotsHolder.BackgroundTransparency = 1
	squadSlotsHolder.ZIndex = 14
	squadSlotsHolder.Parent = squadSection

	local squadWidgets: { SquadSlotWidget } = {
		buildSquadSlot(squadSlotsHolder, 1, 0.165),
		buildSquadSlot(squadSlotsHolder, 2, 0.500),
		buildSquadSlot(squadSlotsHolder, 3, 0.835),
	}

	for _, sq in squadWidgets do
		bindButtonMotion(controllerTrove, sq.Button, sq.PopScale)
	end

	-- ========================================================================
	-- 2. COLONNE DROITE (Onglets Alliés / Équipement + Grille Scrollable)
	-- ========================================================================
	local rightCol = Instance.new("Frame")
	rightCol.Name = "RightColumn"
	rightCol.Position = UDim2.fromScale(0.485, 0.075)
	rightCol.Size = UDim2.fromScale(0.49, 0.89)
	rightCol.BackgroundTransparency = 1
	rightCol.ZIndex = 12
	rightCol.Parent = sheet

	-- Tabs Row (kept clear of top-right overhanging X close button)
	local tabsBar = Instance.new("Frame")
	tabsBar.Name = "TabsRow"
	tabsBar.Position = UDim2.fromScale(0, 0)
	tabsBar.Size = UDim2.fromScale(0.93, 0.115)
	tabsBar.BackgroundTransparency = 1
	tabsBar.ZIndex = 14
	tabsBar.Parent = rightCol

	local alliesTab = buildTabButton(tabsBar, "AlliesTabButton", "ALLIÉS", 0.24)
	local equipmentTab = buildTabButton(tabsBar, "EquipmentTabButton", "ÉQUIPEMENT", 0.74)

	bindButtonMotion(controllerTrove, alliesTab.Button, alliesTab.PopScale)
	bindButtonMotion(controllerTrove, equipmentTab.Button, equipmentTab.PopScale)

	-- Recessed Studded Grid Tray
	local gridTray = Instance.new("Frame")
	gridTray.Name = "InventoryGridTray"
	gridTray.Position = UDim2.fromScale(0, 0.135)
	gridTray.Size = UDim2.fromScale(1, 0.865)
	gridTray.BackgroundColor3 = Color3.fromHex("EAEEF8")
	gridTray.BorderSizePixel = 0
	gridTray.ZIndex = 13
	gridTray.Parent = rightCol
	applyCorner(gridTray, 0.035)
	applyBorderStroke(gridTray, 3.6, COLOR_BLACK)
	applyStudOverlay(gridTray, 48, 48, 0.80, 0.035, 13)

	local gridScroll = Instance.new("ScrollingFrame")
	gridScroll.Name = "InventoryGridScroll"
	gridScroll.AnchorPoint = Vector2.new(0.5, 0.5)
	gridScroll.Position = UDim2.fromScale(0.5, 0.5)
	gridScroll.Size = UDim2.fromScale(0.95, 0.94)
	gridScroll.BackgroundTransparency = 1
	gridScroll.BorderSizePixel = 0
	gridScroll.ScrollBarThickness = 6
	gridScroll.ScrollBarImageColor3 = Color3.fromHex("2D2852")
	gridScroll.ScrollingDirection = Enum.ScrollingDirection.Y
	gridScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	gridScroll.CanvasSize = UDim2.fromScale(0, 0)
	gridScroll.ZIndex = 20
	gridScroll.Parent = gridTray

	local scrollPadding = Instance.new("UIPadding")
	scrollPadding.PaddingTop = UDim.new(0.015, 0)
	scrollPadding.PaddingBottom = UDim.new(0.03, 0)
	scrollPadding.PaddingLeft = UDim.new(0.012, 0)
	scrollPadding.PaddingRight = UDim.new(0.02, 0)
	scrollPadding.Parent = gridScroll

	local gridLayout = Instance.new("UIGridLayout")
	gridLayout.CellSize = UDim2.fromScale(0.31, 0.36)
	gridLayout.CellPadding = UDim2.fromScale(0.024, 0.025)
	gridLayout.SortOrder = Enum.SortOrder.LayoutOrder
	gridLayout.Parent = gridScroll

	local cellAspect = Instance.new("UIAspectRatioConstraint")
	cellAspect.AspectRatio = 0.80
	cellAspect.DominantAxis = Enum.DominantAxis.Width
	cellAspect.AspectType = Enum.AspectType.ScaleWithParentSize
	cellAspect.Parent = gridLayout

	mainGui.Parent = playerGui
	controllerTrove:Add(mainGui)

	return {
		BackdropGui = backdropGui,
		DimmerFrame = dimmerFrame,
		MainGui = mainGui,
		HudLauncherButton = hudBtn,
		WindowRoot = windowRoot,
		FitScale = fitScale,
		WindowStage = windowStage,
		PopScale = popScale,
		CloseButton = closeBtn,
		ViewportFrame = viewportFrame,
		AvatarStatsLabel = avatarStatsLabel,
		EquipmentSlots = {
			Weapon = weaponSlot,
			Armor = armorSlot,
			Relic = relicSlot,
		},
		SynergyLabel = synergyLabel,
		SynergyGradient = synergyGradient,
		SquadSlots = squadWidgets,
		AlliesTab = alliesTab,
		EquipmentTab = equipmentTab,
		GridScroll = gridScroll,
	}
end

-- ============================================================================
-- BOOTSTRAP: INIT() & START()
-- ============================================================================

local isInitialized = false
local isStarted = false

local function init(): ()
	if isInitialized then
		return
	end
	isInitialized = true

	local remotes = Remotes.Get()
	controllerTrove:Add(remotes.InventorySync.OnClientEvent:Connect(function(rawSnapshot: unknown)
		local parsed = Guard.AsPlayerInventorySnapshot(rawSnapshot)
		if not parsed then
			return
		end
		snapshot = parsed
		refreshAllViews()
	end))
end

local function start(): ()
	if isStarted then
		return
	end
	isStarted = true

	local playerGuiInst = localPlayer:WaitForChild("PlayerGui", 15)
	assert(playerGuiInst ~= nil and playerGuiInst:IsA("PlayerGui"), "[UIController] PlayerGui introuvable")

	local refs = createStudInventoryUi(playerGuiInst)
	uiRefs = refs

	local function bindCameraFit(): ()
		cameraFitTrove:Clean()
		updateResponsiveFit()
		local cam = Workspace.CurrentCamera
		if cam then
			cameraFitTrove:Add(cam:GetPropertyChangedSignal("ViewportSize"):Connect(updateResponsiveFit))
		end
	end

	bindCameraFit()
	controllerTrove:Add(Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindCameraFit))

	local remotes = Remotes.Get()

	controllerTrove:Add(refs.HudLauncherButton.Activated:Connect(toggleWindow))
	controllerTrove:Add(refs.CloseButton.Activated:Connect(closeWindow))

	controllerTrove:Add(refs.AlliesTab.Button.Activated:Connect(function()
		if activeTab ~= "Allies" then
			activeTab = "Allies"
			renderRightColumn(refs)
		end
	end))

	controllerTrove:Add(refs.EquipmentTab.Button.Activated:Connect(function()
		if activeTab ~= "Equipment" then
			activeTab = "Equipment"
			renderRightColumn(refs)
		end
	end))

	-- Clicking an occupied Avatar Equipment slot unequips it; clicking an empty one opens the Equipment tab
	local function bindEquipSlotClick(slotKey: AvatarSlotKey, widget: EquipmentSlotWidget): ()
		controllerTrove:Add(widget.Button.Activated:Connect(function()
			local equippedId: string? = if slotKey == "Weapon"
				then snapshot.AvatarEquipment.Weapon
				elseif slotKey == "Armor" then snapshot.AvatarEquipment.Armor
				else snapshot.AvatarEquipment.Relic

			if equippedId ~= nil and equippedId ~= "" then
				if canTriggerAction() then
					remotes.UnequipItemFromAvatar:FireServer(equippedId)
				end
			elseif activeTab ~= "Equipment" then
				activeTab = "Equipment"
				renderRightColumn(refs)
			end
		end))
	end

	bindEquipSlotClick("Weapon", refs.EquipmentSlots.Weapon)
	bindEquipSlotClick("Armor", refs.EquipmentSlots.Armor)
	bindEquipSlotClick("Relic", refs.EquipmentSlots.Relic)

	-- Clicking an occupied Squad slot unequips that unit; clicking an empty one switches to Allies tab
	for _, sqWidget in refs.SquadSlots do
		local capturedIdx = sqWidget.SlotIndex
		controllerTrove:Add(sqWidget.Button.Activated:Connect(function()
			local unitInstId = snapshot.EquippedTeam[capturedIdx]
			if unitInstId ~= nil and unitInstId ~= "" then
				if canTriggerAction() then
					remotes.UnequipUnit:FireServer(unitInstId)
				end
			elseif activeTab ~= "Allies" then
				activeTab = "Allies"
				renderRightColumn(refs)
			end
		end))
	end

	controllerTrove:Add(UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
		if gameProcessed then
			return
		end
		if
			(input.KeyCode == Enum.KeyCode.Escape or input.KeyCode == Enum.KeyCode.ButtonB)
			and isWindowOpen
		then
			closeWindow()
		elseif input.KeyCode == Enum.KeyCode.B or input.KeyCode == Enum.KeyCode.I then
			toggleWindow()
		end
	end))

	renderLeftColumn(refs)
end

local UIController = table.freeze({
	Init = init,
	Start = start,
	Open = openWindow,
	Close = closeWindow,
	Toggle = toggleWindow,
})

return UIController
