--!strict

local UIController = require(script.Parent.UIController)

local InventoryController = table.freeze({
	Init = UIController.Init,
	Start = UIController.Start,
	Open = UIController.Open,
	Close = UIController.Close,
	Toggle = UIController.Toggle,
})

return InventoryController
