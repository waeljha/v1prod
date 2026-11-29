--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

export type Trackable = Instance | RBXScriptConnection | thread | (() -> ()) | Trove

export type Trove = {
	Extend: (self: Trove) -> Trove,
	Clone: <T>(self: Trove, instance: T & Instance) -> T,
	Add: <T>(self: Trove, object: T & Trackable, cleanupMethod: string?) -> T,
	Remove: <T>(self: Trove, object: T & Trackable) -> boolean,
	Clean: (self: Trove) -> (),
	Destroy: (self: Trove) -> (),
	AttachToInstance: (self: Trove, instance: Instance) -> RBXScriptConnection,
}

type TroveConstructor = {
	new: () -> Trove,
}

local packagesFolder = ReplicatedStorage:WaitForChild("Packages")
local rawTroveModule: unknown = require(packagesFolder:WaitForChild("Trove"))
local TrovePackage = rawTroveModule :: TroveConstructor

local TroveUtil = table.freeze({
	new = function(): Trove
		return TrovePackage.new()
	end,
})

return TroveUtil
