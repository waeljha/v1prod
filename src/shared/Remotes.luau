--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Types = require(ReplicatedStorage.Shared.Types)
local InventoryTypes = require(ReplicatedStorage.Shared.InventoryTypes)

export type PlayerStatsPayload = Types.PlayerStatsPayload
export type SummonAllyResponse = Types.SummonAllyResponse
export type LightningSegment = Types.LightningSegment
export type TeleportMenuPayload = Types.TeleportMenuPayload
export type HubNotificationPayload = Types.HubNotificationPayload
export type EnemyTelegraphPayload = Types.EnemyTelegraphPayload
export type DpsDummyUpdatePayload = Types.DpsDummyUpdatePayload
export type PlayerInventorySnapshot = InventoryTypes.PlayerInventorySnapshot
export type UpgradeSyncPayload = InventoryTypes.UpgradeSyncPayload

export type RemotesContainer = {
	Folder: Folder,
	AttackRequest: RemoteEvent,
	DashRequest: RemoteEvent,
	EnemyAttackTelegraph: RemoteEvent,
	PerfectDashTriggered: RemoteEvent,
	FloorCleared: RemoteEvent,
	PlayerStatsUpdated: RemoteEvent,
	SwitchPassive: RemoteEvent,
	LightningStrike: RemoteEvent,
	OpenTeleportMenu: RemoteEvent,
	RequestFastTeleport: RemoteEvent,
	HubNotification: RemoteEvent,
	DpsDummyUpdated: RemoteEvent,
	InventorySync: RemoteEvent,
	EquipUnit: RemoteEvent,
	UnequipUnit: RemoteEvent,
	EquipItemToAvatar: RemoteEvent,
	UnequipItemFromAvatar: RemoteEvent,
	EquipItemToUnit: RemoteEvent,
	UnequipItemFromUnit: RemoteEvent,
	PurchaseUpgrade: RemoteEvent,
	UpgradeSync: RemoteEvent,
	SummonAlly: RemoteFunction,
}

local FOLDER_NAME = "Remotes"
local CLIENT_WAIT_TIMEOUT = 15

local cachedContainer: RemotesContainer? = nil

local function createOrGetServerEvent(parent: Folder, remoteName: string): RemoteEvent
	local existing = parent:FindFirstChild(remoteName)
	if existing then
		assert(existing:IsA("RemoteEvent"), string.format("[Remotes] %s existe déjà mais n'est pas un RemoteEvent", remoteName))
		return existing
	end

	local remote = Instance.new("RemoteEvent")
	remote.Name = remoteName
	remote.Parent = parent
	return remote
end

local function createOrGetServerFunction(parent: Folder, remoteName: string): RemoteFunction
	local existing = parent:FindFirstChild(remoteName)
	if existing then
		assert(
			existing:IsA("RemoteFunction"),
			string.format("[Remotes] %s existe déjà mais n'est pas un RemoteFunction", remoteName)
		)
		return existing
	end

	local remote = Instance.new("RemoteFunction")
	remote.Name = remoteName
	remote.Parent = parent
	return remote
end

local function waitClientEvent(parent: Folder, remoteName: string): RemoteEvent
	local inst = parent:WaitForChild(remoteName, CLIENT_WAIT_TIMEOUT)
	assert(inst ~= nil and inst:IsA("RemoteEvent"), string.format("[Remotes] RemoteEvent introuvable : %s", remoteName))
	return inst
end

local function waitClientFunction(parent: Folder, remoteName: string): RemoteFunction
	local inst = parent:WaitForChild(remoteName, CLIENT_WAIT_TIMEOUT)
	assert(
		inst ~= nil and inst:IsA("RemoteFunction"),
		string.format("[Remotes] RemoteFunction introuvable : %s", remoteName)
	)
	return inst
end

local function initServer(): RemotesContainer
	assert(RunService:IsServer(), "[Remotes] InitServer ne peut être appelé que par le serveur")
	if cachedContainer then
		return cachedContainer
	end

	local existingFolder = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
	local folder: Folder
	if existingFolder then
		assert(existingFolder:IsA("Folder"), "[Remotes] ReplicatedStorage.Remotes doit être un Folder")
		folder = existingFolder
	else
		folder = Instance.new("Folder")
		folder.Name = FOLDER_NAME
	end

	local container: RemotesContainer = table.freeze({
		Folder = folder,
		AttackRequest = createOrGetServerEvent(folder, "AttackRequest"),
		DashRequest = createOrGetServerEvent(folder, "DashRequest"),
		EnemyAttackTelegraph = createOrGetServerEvent(folder, "EnemyAttackTelegraph"),
		PerfectDashTriggered = createOrGetServerEvent(folder, "PerfectDashTriggered"),
		FloorCleared = createOrGetServerEvent(folder, "FloorCleared"),
		PlayerStatsUpdated = createOrGetServerEvent(folder, "PlayerStatsUpdated"),
		SwitchPassive = createOrGetServerEvent(folder, "SwitchPassive"),
		LightningStrike = createOrGetServerEvent(folder, "LightningStrike"),
		OpenTeleportMenu = createOrGetServerEvent(folder, "OpenTeleportMenu"),
		RequestFastTeleport = createOrGetServerEvent(folder, "RequestFastTeleport"),
		HubNotification = createOrGetServerEvent(folder, "HubNotification"),
		DpsDummyUpdated = createOrGetServerEvent(folder, "DpsDummyUpdated"),
		InventorySync = createOrGetServerEvent(folder, "InventorySync"),
		EquipUnit = createOrGetServerEvent(folder, "EquipUnit"),
		UnequipUnit = createOrGetServerEvent(folder, "UnequipUnit"),
		EquipItemToAvatar = createOrGetServerEvent(folder, "EquipItemToAvatar"),
		UnequipItemFromAvatar = createOrGetServerEvent(folder, "UnequipItemFromAvatar"),
		EquipItemToUnit = createOrGetServerEvent(folder, "EquipItemToUnit"),
		UnequipItemFromUnit = createOrGetServerEvent(folder, "UnequipItemFromUnit"),
		PurchaseUpgrade = createOrGetServerEvent(folder, "PurchaseUpgrade"),
		UpgradeSync = createOrGetServerEvent(folder, "UpgradeSync"),
		SummonAlly = createOrGetServerFunction(folder, "SummonAlly"),
	})

	if folder.Parent ~= ReplicatedStorage then
		folder.Parent = ReplicatedStorage
	end

	cachedContainer = container
	return container
end

local function get(): RemotesContainer
	if cachedContainer then
		return cachedContainer
	end

	if RunService:IsServer() then
		return initServer()
	end

	local folderInst = ReplicatedStorage:WaitForChild(FOLDER_NAME, CLIENT_WAIT_TIMEOUT)
	assert(folderInst ~= nil and folderInst:IsA("Folder"), "[Remotes] Dossier ReplicatedStorage.Remotes introuvable")

	local container: RemotesContainer = table.freeze({
		Folder = folderInst,
		AttackRequest = waitClientEvent(folderInst, "AttackRequest"),
		DashRequest = waitClientEvent(folderInst, "DashRequest"),
		EnemyAttackTelegraph = waitClientEvent(folderInst, "EnemyAttackTelegraph"),
		PerfectDashTriggered = waitClientEvent(folderInst, "PerfectDashTriggered"),
		FloorCleared = waitClientEvent(folderInst, "FloorCleared"),
		PlayerStatsUpdated = waitClientEvent(folderInst, "PlayerStatsUpdated"),
		SwitchPassive = waitClientEvent(folderInst, "SwitchPassive"),
		LightningStrike = waitClientEvent(folderInst, "LightningStrike"),
		OpenTeleportMenu = waitClientEvent(folderInst, "OpenTeleportMenu"),
		RequestFastTeleport = waitClientEvent(folderInst, "RequestFastTeleport"),
		HubNotification = waitClientEvent(folderInst, "HubNotification"),
		DpsDummyUpdated = waitClientEvent(folderInst, "DpsDummyUpdated"),
		InventorySync = waitClientEvent(folderInst, "InventorySync"),
		EquipUnit = waitClientEvent(folderInst, "EquipUnit"),
		UnequipUnit = waitClientEvent(folderInst, "UnequipUnit"),
		EquipItemToAvatar = waitClientEvent(folderInst, "EquipItemToAvatar"),
		UnequipItemFromAvatar = waitClientEvent(folderInst, "UnequipItemFromAvatar"),
		EquipItemToUnit = waitClientEvent(folderInst, "EquipItemToUnit"),
		UnequipItemFromUnit = waitClientEvent(folderInst, "UnequipItemFromUnit"),
		PurchaseUpgrade = waitClientEvent(folderInst, "PurchaseUpgrade"),
		UpgradeSync = waitClientEvent(folderInst, "UpgradeSync"),
		SummonAlly = waitClientFunction(folderInst, "SummonAlly"),
	})

	cachedContainer = container
	return container
end

local Remotes = table.freeze({
	InitServer = initServer,
	Get = get,
})

return Remotes
