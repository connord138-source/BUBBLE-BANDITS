--!strict
-- Server entry point: starts each service once, in order.

local Services = script.Parent.Services

local DataService = require(Services.DataService)

DataService.start()
