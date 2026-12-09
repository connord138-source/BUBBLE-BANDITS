--!strict
-- Server entry point: builds the world, then starts each service once, in order.

local Services = script.Parent.Services
local World = script.Parent.World

local GrayboxBuilder = require(World.GrayboxBuilder)
local DataService = require(Services.DataService)
local PlotService = require(Services.PlotService)

GrayboxBuilder.build()
DataService.start()
PlotService.start()
