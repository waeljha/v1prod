--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local packagesFolder = ReplicatedStorage:WaitForChild("Packages")
packagesFolder:WaitForChild("Trove")

local sharedFolder = ReplicatedStorage:WaitForChild("Shared")
sharedFolder:WaitForChild("Types")
sharedFolder:WaitForChild("InventoryTypes")
sharedFolder:WaitForChild("ItemsConfig")
sharedFolder:WaitForChild("TroveUtil")
sharedFolder:WaitForChild("Guard")
sharedFolder:WaitForChild("UnitsConfig")
sharedFolder:WaitForChild("WorldConfig")
sharedFolder:WaitForChild("Remotes")

local controllersFolder = script.Parent:WaitForChild("Controllers")
controllersFolder:WaitForChild("SessionPhasingController")
controllersFolder:WaitForChild("CombatController")
controllersFolder:WaitForChild("HudController")
controllersFolder:WaitForChild("UIController")
controllersFolder:WaitForChild("UpgradeShopController")

local Remotes = require(ReplicatedStorage.Shared.Remotes)
Remotes.Get()

local SessionPhasingController = require(script.Parent.Controllers.SessionPhasingController)
local CombatController = require(script.Parent.Controllers.CombatController)
local HudController = require(script.Parent.Controllers.HudController)
local UIController = require(script.Parent.Controllers.UIController)
local UpgradeShopController = require(script.Parent.Controllers.UpgradeShopController)

-- Phase 1 : Init synchrone déterministe
SessionPhasingController.Init()
CombatController.Init()
HudController.Init()
UIController.Init()
UpgradeShopController.Init()

-- Phase 2 : Start déterministe
SessionPhasingController.Start()
CombatController.Start()
HudController.Start()
UIController.Start()
UpgradeShopController.Start()
