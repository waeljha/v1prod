--!strict

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TroveUtil = require(ReplicatedStorage.Shared.TroveUtil)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)

type Trove = TroveUtil.Trove

type SavedPartState = {
	CanCollide: boolean,
	CanTouch: boolean,
	CanQuery: boolean,
}

type TrackedEntity = {
	Root: Instance,
	Masked: boolean,
	SavedParts: { [BasePart]: SavedPartState },
	SavedBillboards: { [BillboardGui]: boolean },
	SavedSurfaces: { [SurfaceGui]: boolean },
	SavedPrompts: { [ProximityPrompt]: boolean },
	EntityTrove: Trove,
	MaskGuardTrove: Trove,
}

local localPlayer = Players.LocalPlayer
local phasingTrove: Trove = TroveUtil.new()
local TrackedEntities: { [Instance]: TrackedEntity } = {}
local isApplyingMask = false
local localSessionId = ""

local function getLocalSessionId(): string
	local attr = localPlayer:GetAttribute(WorldConfig.SESSION_ID_ATTRIBUTE)
	if typeof(attr) == "string" and attr ~= "" then
		return attr
	end
	return tostring(localPlayer.UserId)
end

local function maskNode(tracked: TrackedEntity, node: Instance): ()
	if node:IsA("BasePart") then
		if tracked.SavedParts[node] == nil then
			tracked.SavedParts[node] = {
				CanCollide = node.CanCollide,
				CanTouch = node.CanTouch,
				CanQuery = node.CanQuery,
			}
		end

		isApplyingMask = true
		node.LocalTransparencyModifier = 1
		node.CanCollide = false
		node.CanTouch = false
		node.CanQuery = false
		isApplyingMask = false

		tracked.MaskGuardTrove:Add(node:GetPropertyChangedSignal("LocalTransparencyModifier"):Connect(function()
			if isApplyingMask or not tracked.Masked then
				return
			end
			if node.LocalTransparencyModifier < 1 then
				isApplyingMask = true
				node.LocalTransparencyModifier = 1
				isApplyingMask = false
			end
		end))

		tracked.MaskGuardTrove:Add(node:GetPropertyChangedSignal("CanCollide"):Connect(function()
			if isApplyingMask or not tracked.Masked then
				return
			end
			if node.CanCollide then
				isApplyingMask = true
				node.CanCollide = false
				isApplyingMask = false
			end
		end))
	elseif node:IsA("BillboardGui") then
		if tracked.SavedBillboards[node] == nil then
			tracked.SavedBillboards[node] = node.Enabled
		end
		isApplyingMask = true
		node.Enabled = false
		isApplyingMask = false

		tracked.MaskGuardTrove:Add(node:GetPropertyChangedSignal("Enabled"):Connect(function()
			if isApplyingMask or not tracked.Masked then
				return
			end
			if node.Enabled then
				isApplyingMask = true
				node.Enabled = false
				isApplyingMask = false
			end
		end))
	elseif node:IsA("SurfaceGui") then
		if tracked.SavedSurfaces[node] == nil then
			tracked.SavedSurfaces[node] = node.Enabled
		end
		isApplyingMask = true
		node.Enabled = false
		isApplyingMask = false
	elseif node:IsA("ProximityPrompt") then
		if tracked.SavedPrompts[node] == nil then
			tracked.SavedPrompts[node] = node.Enabled
		end
		isApplyingMask = true
		node.Enabled = false
		isApplyingMask = false
	end
end

local function unmaskEntity(tracked: TrackedEntity): ()
	tracked.Masked = false
	tracked.MaskGuardTrove:Clean()

	isApplyingMask = true
	for part, state in tracked.SavedParts do
		if part.Parent then
			part.LocalTransparencyModifier = 0
			part.CanCollide = state.CanCollide
			part.CanTouch = state.CanTouch
			part.CanQuery = state.CanQuery
		end
	end

	for bb, enabled in tracked.SavedBillboards do
		if bb.Parent then
			bb.Enabled = enabled
		end
	end

	for sg, enabled in tracked.SavedSurfaces do
		if sg.Parent then
			sg.Enabled = enabled
		end
	end

	for pr, enabled in tracked.SavedPrompts do
		if pr.Parent then
			pr.Enabled = enabled
		end
	end
	isApplyingMask = false

	table.clear(tracked.SavedParts)
	table.clear(tracked.SavedBillboards)
	table.clear(tracked.SavedSurfaces)
	table.clear(tracked.SavedPrompts)
end

local function evaluateEntityVisibility(tracked: TrackedEntity): ()
	local rawSessionId = tracked.Root:GetAttribute(WorldConfig.SESSION_ID_ATTRIBUTE)
	local entitySessionId = if typeof(rawSessionId) == "string" then rawSessionId else ""

	local shouldMask = (entitySessionId == "") or (entitySessionId ~= localSessionId)

	if shouldMask then
		tracked.Masked = true
		tracked.MaskGuardTrove:Clean()
		maskNode(tracked, tracked.Root)
		for _, desc in tracked.Root:GetDescendants() do
			maskNode(tracked, desc)
		end
	elseif tracked.Masked then
		unmaskEntity(tracked)
	end
end

local function trackDynamicEntity(instance: Instance): ()
	if TrackedEntities[instance] then
		return
	end

	local entityTrove = phasingTrove:Extend()
	local maskGuardTrove = entityTrove:Extend()

	local tracked: TrackedEntity = {
		Root = instance,
		Masked = false,
		SavedParts = {},
		SavedBillboards = {},
		SavedSurfaces = {},
		SavedPrompts = {},
		EntityTrove = entityTrove,
		MaskGuardTrove = maskGuardTrove,
	}
	TrackedEntities[instance] = tracked

	entityTrove:Add(instance:GetAttributeChangedSignal(WorldConfig.SESSION_ID_ATTRIBUTE):Connect(function()
		evaluateEntityVisibility(tracked)
	end))

	entityTrove:Add(instance.DescendantAdded:Connect(function(descendant: Instance)
		if tracked.Masked then
			maskNode(tracked, descendant)
		end
	end))

	evaluateEntityVisibility(tracked)
end

local function untrackDynamicEntity(instance: Instance): ()
	local tracked = TrackedEntities[instance]
	if tracked then
		phasingTrove:Remove(tracked.EntityTrove)
		TrackedEntities[instance] = nil
	end
end

local function init(): ()
	localSessionId = getLocalSessionId()
end

local function start(): ()
	phasingTrove:Add(localPlayer:GetAttributeChangedSignal(WorldConfig.SESSION_ID_ATTRIBUTE):Connect(function()
		local updated = getLocalSessionId()
		if updated ~= localSessionId then
			localSessionId = updated
			for _, tracked in TrackedEntities do
				evaluateEntityVisibility(tracked)
			end
		end
	end))

	for _, existing in CollectionService:GetTagged(WorldConfig.DYNAMIC_ENTITY_TAG) do
		trackDynamicEntity(existing)
	end

	phasingTrove:Add(
		CollectionService:GetInstanceAddedSignal(WorldConfig.DYNAMIC_ENTITY_TAG):Connect(trackDynamicEntity)
	)
	phasingTrove:Add(
		CollectionService:GetInstanceRemovedSignal(WorldConfig.DYNAMIC_ENTITY_TAG):Connect(untrackDynamicEntity)
	)
end

local SessionPhasingController = table.freeze({
	Init = init,
	Start = start,
})

return SessionPhasingController
