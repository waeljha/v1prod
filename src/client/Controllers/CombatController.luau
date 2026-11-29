--!strict

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Guard = require(ReplicatedStorage.Shared.Guard)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local TroveUtil = require(ReplicatedStorage.Shared.TroveUtil)
local Types = require(ReplicatedStorage.Shared.Types)
local UnitsConfig = require(ReplicatedStorage.Shared.UnitsConfig)

type Trove = TroveUtil.Trove
type LightningSegment = Types.LightningSegment
type EnemyTelegraphPayload = Types.EnemyTelegraphPayload
type DpsDummyUpdatePayload = Types.DpsDummyUpdatePayload

local COMBAT_CFG = UnitsConfig.Combat

local BASE_ATTACK_COOLDOWN = COMBAT_CFG.BaseAttackCooldown
local ATTACK_FLASH_DURATION = 0.10
local ATTACK_BOX_SIZE = Vector3.new(8, 3.5, 10)
local ATTACK_BOX_OFFSET = CFrame.new(0, 0, -6)

local LIGHTNING_VFX_DURATION = 0.15

local DASH_COOLDOWN = COMBAT_CFG.DashCooldown
local DASH_DURATION = COMBAT_CFG.DashDuration
local DASH_SPEED = COMBAT_CFG.DashSpeed

local DEFAULT_CAMERA_FOV = 70
local WITCH_TIME_PEAK_FOV = 82
local WITCH_TIME_IN_DURATION = 0.15
local WITCH_TIME_OUT_DURATION = 0.25
local WITCH_TIME_SATURATION = -0.65
local WITCH_TIME_CONTRAST = 0.15
local WITCH_TIME_TINT = Color3.fromRGB(210, 230, 255)
local NEUTRAL_TINT = Color3.fromRGB(255, 255, 255)
local PERFECT_DASH_CC_NAME = "PerfectDashColorCorrection"

local TELEGRAPH_COLOR_YELLOW = Color3.fromRGB(255, 235, 35)
local TELEGRAPH_COLOR_ORANGE = Color3.fromRGB(255, 125, 20)
local TELEGRAPH_PULSE_HZ = 12

local DUMMY_BASE_COLOR = Color3.fromRGB(215, 72, 58)

local localPlayer = Players.LocalPlayer
local controllerTrove: Trove = TroveUtil.new()
local dummyFlashTrove: Trove = controllerTrove:Extend()

local lastAttackTime = -BASE_ATTACK_COOLDOWN
local lastDashTime = -DASH_COOLDOWN
local attackSpeedBonus = 0
local wasAirborneLastFrame = false
local baseCameraFov = DEFAULT_CAMERA_FOV

local activeDashTrove: Trove? = nil
local activeWitchTimeTrove: Trove? = nil
local activeTelegraphTroves: { [BasePart]: Trove } = {}

local attackButtonRef: TextButton? = nil
local dashButtonRef: TextButton? = nil
local cachedDpsDummyPart: BasePart? = nil
local cachedDpsDummySubtitle: TextLabel? = nil

local function getEffectiveAttackCooldown(): number
	return BASE_ATTACK_COOLDOWN / (1 + math.max(0, attackSpeedBonus))
end

local function readAttackSpeedAttribute(): ()
	local parsed = Guard.AsNumberInRange(localPlayer:GetAttribute("AttackSpeedBonus"), 0, 5.0)
	if parsed ~= nil then
		attackSpeedBonus = parsed
	end
end

local function getAliveCharacterRoot(): (Model?, Humanoid?, BasePart?)
	local character = localPlayer.Character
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

local function resolveHubDpsDummyWidgets(): (BasePart?, TextLabel?)
	if cachedDpsDummyPart and cachedDpsDummyPart.Parent and cachedDpsDummySubtitle and cachedDpsDummySubtitle.Parent then
		return cachedDpsDummyPart, cachedDpsDummySubtitle
	end

	local greyboxMap = Workspace:FindFirstChild("GreyboxMap")
	local hub = if greyboxMap then greyboxMap:FindFirstChild("Hub") else nil
	local north = if hub then hub:FindFirstChild("NorthZone_TrainingAndBoards") else nil
	local dummy = if north then north:FindFirstChild("DpsDummy") else nil
	if dummy and dummy:IsA("BasePart") then
		cachedDpsDummyPart = dummy
		local bb = dummy:FindFirstChild("ZoneBillboard")
		local container = if bb then bb:FindFirstChild("Container") else nil
		local sub = if container then container:FindFirstChild("SubtitleLabel") else nil
		if sub and sub:IsA("TextLabel") then
			cachedDpsDummySubtitle = sub
		end
	end

	return cachedDpsDummyPart, cachedDpsDummySubtitle
end

local function applyDpsDummyUpdate(payload: DpsDummyUpdatePayload): ()
	local dummyPart, subLabel = resolveHubDpsDummyWidgets()
	if subLabel then
		subLabel.Text = string.format(
			"DPS (5s) : %d  |  Dernier coup : %d",
			math.round(payload.Dps),
			math.round(payload.LastHit)
		)
	end

	if payload.Flash and dummyPart then
		dummyFlashTrove:Clean()
		dummyPart.Color = Color3.fromRGB(255, 255, 255)
		dummyFlashTrove:Add(function()
			if dummyPart.Parent then
				dummyPart.Color = DUMMY_BASE_COLOR
			end
		end)
		dummyFlashTrove:Add(task.delay(0.08, function()
			dummyFlashTrove:Clean()
		end))
	end
end

local function spawnAttackFlash(rootPart: BasePart): ()
	local flashTrove = controllerTrove:Extend()

	local flashPart = Instance.new("Part")
	flashPart.Name = "PlayerAttackFlash"
	flashPart.Size = ATTACK_BOX_SIZE
	flashPart.Anchored = true
	flashPart.CanCollide = false
	flashPart.CanTouch = false
	flashPart.CanQuery = false
	flashPart.CastShadow = false
	flashPart.Material = Enum.Material.SmoothPlastic
	flashPart.Color = if attackSpeedBonus > 0
		then Color3.fromRGB(255, 240, 145)
		else Color3.fromRGB(255, 225, 225)
	flashPart.Transparency = 0.45
	flashPart.CFrame = rootPart.CFrame * ATTACK_BOX_OFFSET
	flashPart.Parent = Workspace
	flashTrove:Add(flashPart)

	local startClock = os.clock()
	flashTrove:Add(RunService.RenderStepped:Connect(function()
		local elapsed = os.clock() - startClock
		if elapsed >= ATTACK_FLASH_DURATION or not rootPart.Parent then
			controllerTrove:Remove(flashTrove)
			return
		end

		local alpha = math.clamp(elapsed / ATTACK_FLASH_DURATION, 0, 1)
		flashPart.CFrame = rootPart.CFrame * ATTACK_BOX_OFFSET
		flashPart.Transparency = 0.45 + (0.35 * alpha)
	end))
end

local function spawnLightningSegments(segments: { LightningSegment }): ()
	local boltTrove = controllerTrove:Extend()
	local boltParts: { Part } = {}

	for _, seg in segments do
		local delta = seg.To - seg.From
		local length = delta.Magnitude
		if length > 0.1 then
			local midpoint = (seg.From + seg.To) * 0.5
			local bolt = Instance.new("Part")
			bolt.Name = "ThunderChainBolt"
			bolt.Shape = Enum.PartType.Block
			bolt.Size = Vector3.new(0.42, 0.42, length)
			bolt.CFrame = CFrame.lookAt(midpoint, seg.To)
			bolt.Anchored = true
			bolt.CanCollide = false
			bolt.CanTouch = false
			bolt.CanQuery = false
			bolt.CastShadow = false
			bolt.Material = Enum.Material.SmoothPlastic
			bolt.Color = Color3.fromRGB(255, 235, 55)
			bolt.Transparency = 0.12
			bolt.Parent = Workspace
			boltTrove:Add(bolt)
			table.insert(boltParts, bolt)
		end
	end

	if #boltParts == 0 then
		controllerTrove:Remove(boltTrove)
		return
	end

	local startClock = os.clock()
	boltTrove:Add(RunService.RenderStepped:Connect(function()
		local elapsed = os.clock() - startClock
		if elapsed >= LIGHTNING_VFX_DURATION then
			controllerTrove:Remove(boltTrove)
			return
		end

		local alpha = math.clamp(elapsed / LIGHTNING_VFX_DURATION, 0, 1)
		for _, bolt in boltParts do
			if bolt.Parent then
				bolt.Transparency = 0.12 + (0.78 * alpha)
			end
		end
	end))
end

local function clearAllTelegraphFlashes(): ()
	local pending: { Trove } = {}
	for _, t in activeTelegraphTroves do
		table.insert(pending, t)
	end
	table.clear(activeTelegraphTroves)
	for _, t in pending do
		controllerTrove:Remove(t)
	end
end

local function playEnemyTelegraphFlash(payload: EnemyTelegraphPayload): ()
	local mobPart = payload.MobPart
	local duration = payload.Duration
	local baseColor = payload.BaseColor
	if not mobPart.Parent then
		return
	end

	local existingTrove = activeTelegraphTroves[mobPart]
	if existingTrove then
		activeTelegraphTroves[mobPart] = nil
		controllerTrove:Remove(existingTrove)
	end

	local telegraphTrove = controllerTrove:Extend()
	activeTelegraphTroves[mobPart] = telegraphTrove

	telegraphTrove:Add(function()
		if activeTelegraphTroves[mobPart] == telegraphTrove then
			activeTelegraphTroves[mobPart] = nil
		end
		if mobPart.Parent then
			mobPart.Color = baseColor
		end
	end)

	local startClock = os.clock()
	mobPart.Color = TELEGRAPH_COLOR_YELLOW

	telegraphTrove:Add(RunService.RenderStepped:Connect(function()
		local elapsed = os.clock() - startClock
		if elapsed >= duration or not mobPart.Parent then
			controllerTrove:Remove(telegraphTrove)
			return
		end

		local wave = 0.5 + (0.5 * math.sin(elapsed * math.pi * 2 * TELEGRAPH_PULSE_HZ))
		mobPart.Color = TELEGRAPH_COLOR_ORANGE:Lerp(TELEGRAPH_COLOR_YELLOW, wave)
	end))
end

local function purgeResidualColorCorrection(): ()
	for _, child in Lighting:GetChildren() do
		if child.Name == PERFECT_DASH_CC_NAME and child:IsA("ColorCorrectionEffect") then
			child:Destroy()
		end
	end
end

local function restoreNominalCameraFov(): ()
	local cam = Workspace.CurrentCamera
	if cam then
		cam.FieldOfView = baseCameraFov
	end
end

local function stopActiveDash(): ()
	if activeDashTrove then
		local prev = activeDashTrove
		activeDashTrove = nil
		controllerTrove:Remove(prev)
	end
end

local function stopWitchTimeEffect(): ()
	if activeWitchTimeTrove then
		local prevTrove = activeWitchTimeTrove
		activeWitchTimeTrove = nil
		controllerTrove:Remove(prevTrove)
	end
	purgeResidualColorCorrection()
	restoreNominalCameraFov()
end

local function triggerWitchTimeEffect(duration: number): ()
	stopWitchTimeEffect()

	local witchTrove = controllerTrove:Extend()
	activeWitchTimeTrove = witchTrove

	local colorCorrection = Instance.new("ColorCorrectionEffect")
	colorCorrection.Name = PERFECT_DASH_CC_NAME
	colorCorrection.Enabled = true
	colorCorrection.Saturation = 0
	colorCorrection.Contrast = 0
	colorCorrection.TintColor = NEUTRAL_TINT
	colorCorrection.Parent = Lighting
	witchTrove:Add(colorCorrection)

	local ccInTween = TweenService:Create(
		colorCorrection,
		TweenInfo.new(0.10, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{
			Saturation = WITCH_TIME_SATURATION,
			Contrast = WITCH_TIME_CONTRAST,
			TintColor = WITCH_TIME_TINT,
		}
	)
	witchTrove:Add(function()
		ccInTween:Cancel()
	end)
	ccInTween:Play()

	local initialCamera = Workspace.CurrentCamera
	local fovInTween: Tween? = nil
	if initialCamera then
		local createdFovIn = TweenService:Create(
			initialCamera,
			TweenInfo.new(WITCH_TIME_IN_DURATION, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{
				FieldOfView = WITCH_TIME_PEAK_FOV,
			}
		)
		fovInTween = createdFovIn
		createdFovIn:Play()
	end

	-- Garantie inconditionnelle de restauration du FieldOfView à la destruction du Trove
	witchTrove:Add(function()
		if fovInTween then
			fovInTween:Cancel()
		end
		if initialCamera then
			initialCamera.FieldOfView = baseCameraFov
		end
		restoreNominalCameraFov()
	end)

	local fadeOutStart = math.max(WITCH_TIME_IN_DURATION, duration - WITCH_TIME_OUT_DURATION)
	local fadeDuration = math.max(0.08, duration - fadeOutStart)

	local restoreThread = task.delay(fadeOutStart, function()
		if activeWitchTimeTrove ~= witchTrove then
			return
		end

		ccInTween:Cancel()
		if fovInTween then
			fovInTween:Cancel()
		end

		local ccOutTween = TweenService:Create(
			colorCorrection,
			TweenInfo.new(fadeDuration, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut),
			{
				Saturation = 0,
				Contrast = 0,
				TintColor = NEUTRAL_TINT,
			}
		)
		witchTrove:Add(function()
			ccOutTween:Cancel()
		end)

		local currentCam = Workspace.CurrentCamera
		if currentCam then
			local fovOutTween = TweenService:Create(
				currentCam,
				TweenInfo.new(fadeDuration, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut),
				{
					FieldOfView = baseCameraFov,
				}
			)
			witchTrove:Add(function()
				fovOutTween:Cancel()
			end)
			fovOutTween:Play()
		end

		witchTrove:Add(ccOutTween.Completed:Connect(function()
			if activeWitchTimeTrove == witchTrove then
				activeWitchTimeTrove = nil
				controllerTrove:Remove(witchTrove)
			end
		end))

		ccOutTween:Play()
	end)
	witchTrove:Add(restoreThread)
end

local function performAttack(): ()
	local now = os.clock()
	local effectiveCooldown = getEffectiveAttackCooldown()
	if (now - lastAttackTime) < effectiveCooldown then
		return
	end

	local _, _, rootPart = getAliveCharacterRoot()
	if not rootPart then
		return
	end

	lastAttackTime = now
	Remotes.Get().AttackRequest:FireServer()
	spawnAttackFlash(rootPart)
end

local function performDash(): ()
	local now = os.clock()
	if (now - lastDashTime) < DASH_COOLDOWN then
		return
	end

	local _, _, rootPart = getAliveCharacterRoot()
	if not rootPart then
		return
	end

	lastDashTime = now
	Remotes.Get().DashRequest:FireServer()

	stopActiveDash()

	local dashTrove = controllerTrove:Extend()
	activeDashTrove = dashTrove

	local lookVector = rootPart.CFrame.LookVector
	local flatForward = Vector3.new(lookVector.X, 0, lookVector.Z)
	local dashDirection = if flatForward.Magnitude > 0.001 then flatForward.Unit else Vector3.new(0, 0, -1)

	local attachment = Instance.new("Attachment")
	attachment.Name = "DashAttachment"
	attachment.Parent = rootPart
	dashTrove:Add(attachment)

	local linearVelocity = Instance.new("LinearVelocity")
	linearVelocity.Name = "DashLinearVelocity"
	linearVelocity.Attachment0 = attachment
	linearVelocity.RelativeTo = Enum.ActuatorRelativeTo.World
	linearVelocity.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	linearVelocity.ForceLimitMode = Enum.ForceLimitMode.PerAxis
	linearVelocity.MaxAxesForce = Vector3.new(100000, 40000, 100000)
	linearVelocity.VectorVelocity = dashDirection * DASH_SPEED
	linearVelocity.Parent = rootPart
	dashTrove:Add(linearVelocity)

	local dashStart = os.clock()
	dashTrove:Add(RunService.Heartbeat:Connect(function()
		if (os.clock() - dashStart) < DASH_DURATION then
			return
		end

		if activeDashTrove == dashTrove then
			activeDashTrove = nil
		end
		controllerTrove:Remove(dashTrove)
		if rootPart.Parent then
			local currentVel = rootPart.AssemblyLinearVelocity
			rootPart.AssemblyLinearVelocity = Vector3.new(currentVel.X * 0.35, currentVel.Y, currentVel.Z * 0.35)
		end
	end))
end

local function createCombatButtonsGui(playerGui: PlayerGui): (TextButton, TextButton)
	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "CombatButtonsGui"
	screenGui.ResetOnSpawn = false
	screenGui.IgnoreGuiInset = false

	local container = Instance.new("Frame")
	container.Name = "ButtonsContainer"
	container.Size = UDim2.fromOffset(230, 84)
	container.Position = UDim2.new(1, -20, 1, -20)
	container.AnchorPoint = Vector2.new(1, 1)
	container.BackgroundTransparency = 1
	container.Parent = screenGui

	local attackButton = Instance.new("TextButton")
	attackButton.Name = "AttackButton"
	attackButton.Size = UDim2.fromOffset(110, 80)
	attackButton.Position = UDim2.fromOffset(0, 0)
	attackButton.BackgroundColor3 = Color3.fromRGB(195, 55, 55)
	attackButton.BorderSizePixel = 0
	attackButton.Font = Enum.Font.GothamBold
	attackButton.TextColor3 = Color3.fromRGB(255, 255, 255)
	attackButton.TextSize = 15
	attackButton.Text = "ATTAQUE\n(Clic)"
	attackButton.AutoButtonColor = true
	attackButton.Parent = container

	local attackCorner = Instance.new("UICorner")
	attackCorner.CornerRadius = UDim.new(0, 10)
	attackCorner.Parent = attackButton

	local dashButton = Instance.new("TextButton")
	dashButton.Name = "DashButton"
	dashButton.Size = UDim2.fromOffset(110, 80)
	dashButton.Position = UDim2.fromOffset(120, 0)
	dashButton.BackgroundColor3 = Color3.fromRGB(50, 115, 200)
	dashButton.BorderSizePixel = 0
	dashButton.Font = Enum.Font.GothamBold
	dashButton.TextColor3 = Color3.fromRGB(255, 255, 255)
	dashButton.TextSize = 15
	dashButton.Text = "DASH\n(Q / Shift)"
	dashButton.AutoButtonColor = true
	dashButton.Parent = container

	local dashCorner = Instance.new("UICorner")
	dashCorner.CornerRadius = UDim.new(0, 10)
	dashCorner.Parent = dashButton

	screenGui.Parent = playerGui
	controllerTrove:Add(screenGui)

	controllerTrove:Add(attackButton.Activated:Connect(performAttack))
	controllerTrove:Add(dashButton.Activated:Connect(performDash))

	return attackButton, dashButton
end

local function init(): ()
	purgeResidualColorCorrection()
	local cam = Workspace.CurrentCamera
	if cam and cam.FieldOfView >= 50 and cam.FieldOfView <= 90 then
		baseCameraFov = cam.FieldOfView
	else
		baseCameraFov = DEFAULT_CAMERA_FOV
	end
	readAttackSpeedAttribute()
end

local function start(): ()
	local playerGuiInst = localPlayer:WaitForChild("PlayerGui", 15)
	assert(playerGuiInst ~= nil and playerGuiInst:IsA("PlayerGui"), "[CombatController] PlayerGui introuvable")

	local attackButton, dashButton = createCombatButtonsGui(playerGuiInst)
	attackButtonRef = attackButton
	dashButtonRef = dashButton

	local remotes = Remotes.Get()

	controllerTrove:Add(localPlayer:GetAttributeChangedSignal("AttackSpeedBonus"):Connect(readAttackSpeedAttribute))

	controllerTrove:Add(localPlayer.CharacterRemoving:Connect(function()
		stopActiveDash()
		stopWitchTimeEffect()
		clearAllTelegraphFlashes()
	end))

	controllerTrove:Add(remotes.PlayerStatsUpdated.OnClientEvent:Connect(function(rawPayload: unknown)
		local payload = Guard.AsPlayerStatsPayload(rawPayload)
		if payload then
			attackSpeedBonus = math.clamp(payload.AttackSpeedBonus, 0, 5.0)
		end
	end))

	controllerTrove:Add(remotes.LightningStrike.OnClientEvent:Connect(function(rawSegments: unknown)
		local segments = Guard.AsLightningSegments(rawSegments)
		if segments then
			spawnLightningSegments(segments)
		end
	end))

	controllerTrove:Add(remotes.EnemyAttackTelegraph.OnClientEvent:Connect(function(rawPayload: unknown)
		local payload = Guard.AsEnemyTelegraphPayload(rawPayload)
		if payload then
			playEnemyTelegraphFlash(payload)
		end
	end))

	controllerTrove:Add(remotes.PerfectDashTriggered.OnClientEvent:Connect(function(rawDuration: unknown)
		local duration = Guard.AsNumberInRange(rawDuration, 0.1, 10) or COMBAT_CFG.WitchTimeDuration
		triggerWitchTimeEffect(duration)
	end))

	controllerTrove:Add(remotes.DpsDummyUpdated.OnClientEvent:Connect(function(rawPayload: unknown)
		local payload = Guard.AsDpsDummyUpdatePayload(rawPayload)
		if payload then
			applyDpsDummyUpdate(payload)
		end
	end))

	controllerTrove:Add(RunService.Heartbeat:Connect(function()
		local now = os.clock()

		local _, humanoid, _ = getAliveCharacterRoot()
		if humanoid then
			wasAirborneLastFrame = (humanoid.FloorMaterial == Enum.Material.Air)
		else
			wasAirborneLastFrame = false
		end

		if attackButtonRef then
			local effectiveAttackCooldown = getEffectiveAttackCooldown()
			local attackRemaining = effectiveAttackCooldown - (now - lastAttackTime)
			if attackRemaining > 0 then
				attackButtonRef.BackgroundTransparency = 0.45
				attackButtonRef.Text = string.format("ATTAQUE\n(%.2fs)", attackRemaining)
			else
				attackButtonRef.BackgroundTransparency = 0.1
				if attackSpeedBonus > 0 then
					attackButtonRef.Text = string.format("ATTAQUE\n(+%d%% Vit)", math.round(attackSpeedBonus * 100))
				else
					attackButtonRef.Text = "ATTAQUE\n(Clic)"
				end
			end
		end

		if dashButtonRef then
			local dashRemaining = DASH_COOLDOWN - (now - lastDashTime)
			if dashRemaining > 0 then
				dashButtonRef.BackgroundTransparency = 0.45
				dashButtonRef.Text = string.format("DASH\n(%.1fs)", dashRemaining)
			else
				dashButtonRef.BackgroundTransparency = 0.1
				dashButtonRef.Text = "DASH\n(Q / Shift)"
			end
		end
	end))

	controllerTrove:Add(UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
		if gameProcessed then
			return
		end

		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			performAttack()
			return
		end

		local keyCode = input.KeyCode
		if keyCode == Enum.KeyCode.Q or keyCode == Enum.KeyCode.LeftShift or keyCode == Enum.KeyCode.RightShift then
			performDash()
		elseif keyCode == Enum.KeyCode.Space and wasAirborneLastFrame then
			performDash()
		end
	end))

	controllerTrove:Add(UserInputService.TouchTapInWorld:Connect(function(_position: Vector2, processedByUI: boolean)
		if not processedByUI then
			performAttack()
		end
	end))
end

local CombatController = table.freeze({
	Init = init,
	Start = start,
})

return CombatController
